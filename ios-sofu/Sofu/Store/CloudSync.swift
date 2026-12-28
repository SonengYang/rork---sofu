import CryptoKit
import Foundation
import Observation
import UIKit

/// 登录后，衣橱、记录、偏好和照片自动备份到账号；在另一台手机登录同一个号码就能找回。
/// 整份状态一个快照，带版本号：两台手机同时改时，以账号里较新的那份为准。
@Observable
final class CloudSync {
    nonisolated struct ImageRequest: Sendable {
        let token: String
        let name: String
    }

    nonisolated protocol ImageDownloading: Sendable {
        func download(_ request: ImageRequest) async throws -> Data
    }

    nonisolated struct VaultDownloader: ImageDownloading {
        func download(_ request: ImageRequest) async throws -> Data {
            try await VaultService.getImage(token: request.token, name: request.name)
        }
    }

    struct Side: Equatable {
        var items: Int
        var logs: Int
        var updated: Date?
    }

    enum Phase: Equatable {
        case idle
        case syncing
        /// 第一次在这台手机找回衣橱：先下照片，再换上衣橱。
        case restoring(done: Int, total: Int)
        /// 账号里和这台手机上都有衣橱，让用户选留哪份。
        case choosing(local: Side, cloud: Side)
    }

    private(set) var phase: Phase = .idle
    private(set) var lastSynced: Date?
    private(set) var lastError: String?

    @ObservationIgnored private let store: SofuStore
    @ObservationIgnored private let account: AccountStore
    @ObservationIgnored private let imageDownloader: any ImageDownloading
    @ObservationIgnored private var pushTask: Task<Void, Never>?
    @ObservationIgnored private var applying = false
    @ObservationIgnored private var busy = false
    @ObservationIgnored private var pendingCloud: VaultSnapshot?
    @ObservationIgnored private var editSeq = 0

    init(
        store: SofuStore,
        account: AccountStore,
        imageDownloader: any ImageDownloading = VaultDownloader()
    ) {
        self.store = store
        self.account = account
        self.imageDownloader = imageDownloader
        if let uid = account.user?.id { lastSynced = Self.syncedAt(uid) }
        store.onSave = { [weak self] in self?.stateChanged() }
        account.onSignIn = { [weak self] user in
            guard let self else { return }
            self.lastSynced = Self.syncedAt(user.id)
            Task { await self.refresh() }
        }
        account.onSignOut = { [weak self] in self?.signedOut() }
    }

    var isChoosing: Bool { if case .choosing = phase { true } else { false } }
    var isRestoring: Bool { if case .restoring = phase { true } else { false } }

    // Local files survive sign-out. Per-account versions alone cannot prove who owns them.
    private static let ownerKey = "sofu.sync.localOwner"
    private var owner: String? { UserDefaults.standard.string(forKey: Self.ownerKey) }
    private(set) var awaitingOwner: String?

    func confirmOwner(_ uid: String) async {
        guard awaitingOwner == uid, owner == nil, account.user?.id == uid,
              SessionKeychain.read() != nil, !busy else { return }
        // A legacy version might describe another copy. Compare both snapshots first.
        UserDefaults.standard.removeObject(forKey: "sofu.sync.\(uid).version")
        UserDefaults.standard.set(uid, forKey: Self.ownerKey)
        awaitingOwner = nil
        lastError = nil
        await refresh()
    }

    private func current(_ uid: String, _ token: String) -> Bool {
        owner == uid && account.user?.id == uid && SessionKeychain.read() == token
    }

    // MARK: Triggers

    /// 启动、回到前台、刚登录：账号里有更新的就拉下来，这台手机有没传的就传上去。
    func refresh() async {
        guard let uid = account.user?.id, let token = SessionKeychain.read(), !busy, phase == .idle else { return }
        if owner == nil {
            let legacy = UserDefaults.standard.dictionaryRepresentation().keys.contains {
                $0.hasPrefix("sofu.sync.") && $0.hasSuffix(".version")
            }
            if legacy || Self.hasContent(store.state) {
                awaitingOwner = uid
                lastSynced = nil
                lastError = "备份已暂停。请在账号页确认本机资料归属。"
                return
            }
            UserDefaults.standard.set(uid, forKey: Self.ownerKey)
        }
        guard owner == uid else {
            lastSynced = nil
            lastError = "本机衣橱已关联其他账号，未同步。请退出并登录原账号。"
            return
        }
        guard let known = Self.version(uid) else {
            await reconcile(uid: uid, token: token)
            return
        }
        do {
            let meta = try await VaultService.meta(token: token)
            guard current(uid, token), !busy, phase == .idle else { return }
            if let meta, meta.version > known {
                busy = true
                phase = .syncing
                defer { busy = false; if phase == .syncing { phase = .idle } }
                if let snap = try await VaultService.readState(token: token) {
                    try await apply(snap, uid: uid, token: token, showProgress: false, requireSession: true)
                }
            } else {
                if meta == nil, known != 0 { Self.setVersion(0, uid) }
                await push()
            }
        } catch {
            if current(uid, token) { await handle(error) }
        }
    }

    /// 改了衣橱：停 4 秒没有新改动就备份。
    private func stateChanged() {
        guard !applying, account.isSignedIn else { return }
        editSeq += 1
        schedulePush(after: 4)
    }

    private func schedulePush(after seconds: Double) {
        pushTask?.cancel()
        pushTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(seconds))
            guard !Task.isCancelled else { return }
            await self?.push()
        }
    }

    /// 切到后台：马上把没备份的传上去。
    func flush() {
        guard account.isSignedIn, pushTask != nil else { return }
        pushTask?.cancel()
        pushTask = nil
        let app = UIApplication.shared
        var bg = UIBackgroundTaskIdentifier.invalid
        bg = app.beginBackgroundTask(withName: "sofu.sync") { app.endBackgroundTask(bg) }
        Task {
            await push()
            app.endBackgroundTask(bg)
        }
    }

    private func signedOut() {
        pushTask?.cancel()
        pushTask = nil
        awaitingOwner = nil
        pendingCloud = nil
        phase = .idle
        lastSynced = nil
        lastError = nil
    }

    // MARK: First sign-in on this phone

    private func reconcile(uid: String, token: String) async {
        busy = true
        phase = .syncing
        defer { busy = false; if phase == .syncing || isRestoring { phase = .idle } }
        do {
            let snapshot = try await VaultService.readState(token: token)
            guard current(uid, token) else { return }
            guard let snap = snapshot else {
                // 账号里还没有衣橱：这台手机有就传上去。
                Self.setVersion(0, uid)
                Self.setHash(nil, uid)
                if Self.hasContent(store.state) { busy = false; phase = .idle; await push() }
                return
            }
            let cloud = try JSONDecoder().decode(AppState.self, from: snap.data)
            if !Self.hasContent(store.state) {
                try await apply(snap, uid: uid, token: token, showProgress: true, requireSession: true)
                return
            }
            if Self.digest(Self.encode(store.state)) == Self.digest(Self.encode(cloud)) {
                Self.setVersion(snap.meta.version, uid)
                Self.setHash(Self.digest(Self.encode(store.state)), uid)
                markSynced(uid)
                return
            }
            pendingCloud = snap
            phase = .choosing(
                local: Side(items: store.state.items.filter(\.owned).count, logs: store.state.logs.count, updated: nil),
                cloud: Side(items: cloud.items.filter(\.owned).count, logs: cloud.logs.count,
                            updated: snap.meta.updatedAt > 0 ? Date(timeIntervalSince1970: snap.meta.updatedAt / 1000) : nil)
            )
        } catch {
            if current(uid, token) { await handle(error) }
        }
    }

    /// 用户选了留哪份。
    func choose(useCloud: Bool) async {
        guard case .choosing = phase, let snap = pendingCloud, let uid = account.user?.id,
              let token = SessionKeychain.read() else { return }
        guard current(uid, token) else { return }
        pendingCloud = nil
        if useCloud {
            busy = true
            defer { busy = false }
            do {
                try await apply(snap, uid: uid, token: token, showProgress: true, requireSession: true)
            } catch {
                phase = .idle
                if current(uid, token) { await handle(error) }
            }
        } else {
            phase = .idle
            Self.setVersion(snap.meta.version, uid)
            Self.setHash(nil, uid)
            await push(force: true)
        }
    }

    // MARK: Push

    private func push(force: Bool = false) async {
        guard let uid = account.user?.id, let token = SessionKeychain.read(), !busy,
              phase == .idle, current(uid, token), let base = Self.version(uid) else { return }
        let data = Self.encode(store.state)
        guard !data.isEmpty else { lastError = "本机资料无法读取，未备份。"; return }
        let hash = Self.digest(data)
        guard force || hash != Self.hash(uid) else { return }
        busy = true
        phase = .syncing
        let seq = editSeq
        defer { busy = false; if phase == .syncing { phase = .idle } }
        do {
            let names = Self.imageNames(in: data)
            let remote = try await VaultService.imageNames(token: token)
            for name in names where !remote.contains(name) {
                let url = URL.documentsDirectory.appending(path: name)
                // 文件已经不在了就跳过（不然永远备份不了）；文件还在却读不出才中止。
                guard FileManager.default.fileExists(atPath: url.path(percentEncoded: false)) else { continue }
                // 照片读不出来/压缩超限时中止本次推送：不能先写状态再把缺图标记成已同步，
                // 否则其他设备恢复时会永久丢这张照片且本地不再重试上传。
                guard let jpeg = await Task.detached(operation: { VaultService.uploadData(forFile: url) }).value else {
                    throw AccountError(code: "image_unreadable", message: "有照片读不出来，这次备份先停下，稍后再试。", retryAfter: nil, status: 500)
                }
                guard current(uid, token) else { return }
                try await VaultService.putImage(token: token, name: name, data: jpeg)
            }
            guard current(uid, token) else { return }
            switch try await VaultService.writeState(token: token, data: data, baseVersion: base,
                                                     deviceId: Self.deviceId, force: force) {
            case .saved(let meta):
                guard current(uid, token) else { return }
                Self.setVersion(meta.version, uid)
                Self.setHash(hash, uid)
                markSynced(uid)
                #if DEBUG
                print("sync_pushed version=\(meta.version) bytes=\(data.count) images=\(names.count)")
                #endif
                await VaultService.prune(token: token, keep: names.sorted())
                if editSeq != seq { schedulePush(after: 2) }
            case .conflict:
                // 另一台手机刚改过：以账号里的为准。
                #if DEBUG
                print("sync_conflict base=\(base)")
                #endif
                if let snap = try await VaultService.readState(token: token) {
                    try await apply(snap, uid: uid, token: token, showProgress: false, requireSession: true)
                }
            }
        } catch {
            if current(uid, token) { await handle(error) }
        }
    }

    // MARK: Apply a snapshot from the account

    func apply(_ snap: VaultSnapshot, uid: String, token: String, showProgress: Bool, requireSession: Bool = false) async throws {
        guard !requireSession || current(uid, token) else { return }
        guard var cloud = try? JSONDecoder().decode(AppState.self, from: snap.data) else {
            throw AccountError(code: "bad_state", message: "账号里的衣橱读不出来，稍后再试。", retryAfter: nil, status: 200)
        }
        let names = Self.imageNames(in: snap.data)
        let missing = names.filter { !FileManager.default.fileExists(atPath: URL.documentsDirectory.appending(path: $0).path()) }
        if showProgress { phase = .restoring(done: 0, total: missing.count) }
        var done = 0
        for name in missing {
            do {
                let data = try await imageDownloader.download(ImageRequest(token: token, name: name))
                guard !requireSession || current(uid, token) else { return }
                try data.write(to: URL.documentsDirectory.appending(path: name), options: .atomic)
            } catch let e as AccountError where e.status == 404 {
                // 这张照片当时没传成功：跳过，不影响其他。
            }
            guard !requireSession || current(uid, token) else { return }
            done += 1
            if showProgress { phase = .restoring(done: done, total: missing.count) }
        }
        // 通知权限跟着手机走：换到新手机先关掉，需要时用户再开。
        if snap.meta.deviceId != Self.deviceId { cloud.profile.reminderOn = false }
        // 10.0 按天合并：同一天两边都有记录时，保留最后一次操作的那条（writeLog 时间戳）。
        Self.mergePlans(local: store.state, into: &cloud)
        applying = true
        store.state = cloud
        store.migrateLoaded()
        store.ensurePlan()
        applying = false
        Self.setVersion(snap.meta.version, uid)
        Self.setHash(Self.digest(Self.encode(store.state)), uid)
        markSynced(uid)
        phase = .idle
        if showProgress { Task { await store.startup() } }
        #if DEBUG
        print("sync_applied version=\(snap.meta.version) images=\(missing.count) progress=\(showProgress)")
        #endif
    }

    private func handle(_ error: Error) async {
        if let e = error as? AccountError {
            if e.status == 401 {
                await account.refresh()
                return
            }
            lastError = e.status == 0 ? "网络不通，联网后会自动备份。" : e.message
        } else {
            lastError = "备份没有完成，稍后会再试。"
        }
        #if DEBUG
        print("sync_failed \(error)")
        #endif
    }

    private func markSynced(_ uid: String) {
        lastSynced = .now
        lastError = nil
        UserDefaults.standard.set(Date.now.timeIntervalSince1970, forKey: "sofu.sync.\(uid).at")
    }

    // MARK: Helpers

    static func mergePlans(local: AppState, into cloud: inout AppState) {
        func lastWrite(_ log: [String], _ date: String) -> Int {
            log.filter { $0.contains(" \(date)") }.compactMap { Int($0.split(separator: " ").first.map(String.init) ?? "") }.max() ?? 0
        }
        var plans = cloud.plans
        var curations = cloud.curations
        var choiceSets = cloud.choiceSets
        for (date, lp) in local.plans {
            guard let cp = plans[date] else { plans[date] = lp; continue }
            // 本机最后一次写这天比云端晚，才留本机；否则用云端（另一台手机的最后操作）
            if lastWrite(local.writeLog, date) > lastWrite(cloud.writeLog, date) {
                plans[date] = lp
                for (k2, v) in local.curations where k2.hasPrefix(date + "|") { curations[k2] = v }
                for (k2, v) in local.choiceSets where k2.hasPrefix(date + "|") { choiceSets[k2] = v }
            }
        }
        cloud.plans = plans; cloud.curations = curations; cloud.choiceSets = choiceSets
        cloud.writeLog = Array((cloud.writeLog + local.writeLog).sorted().suffix(200))
    }

    static func hasContent(_ s: AppState) -> Bool {
        if !s.items.isEmpty || !s.logs.isEmpty || !s.journal.isEmpty || !s.plans.isEmpty { return true }
        // Even a wardrobe without items may hold personal preferences or photos.
        // migrateLoaded advances this counter on a fresh installation.
        var empty = AppState()
        empty.slotRulesVersion = s.slotRulesVersion
        let data = encode(s)
        return data.isEmpty || data != encode(empty)
    }

    static func encode(_ s: AppState) -> Data {
        let enc = JSONEncoder()
        enc.outputFormatting = .sortedKeys
        return (try? enc.encode(s)) ?? Data()
    }

    static func digest(_ data: Data) -> String {
        SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }

    /// 状态里引用的照片文件名（"file:item-<UUID>.jpg"）。
    static func imageNames(in data: Data) -> [String] {
        let text = String(decoding: data, as: UTF8.self)
        var out = Set<String>()
        for m in text.matches(of: /file:([A-Za-z0-9_\-]+\.jpg)/) {
            let name = String(m.output.1)
            if VaultService.isSyncable(name) { out.insert(name) }
        }
        return Array(out)
    }

    static var deviceId: String {
        let key = "sofu.sync.device"
        if let id = UserDefaults.standard.string(forKey: key) { return id }
        let id = UUID().uuidString
        UserDefaults.standard.set(id, forKey: key)
        return id
    }

    private static func version(_ uid: String) -> Int? {
        UserDefaults.standard.object(forKey: "sofu.sync.\(uid).version") as? Int
    }
    private static func setVersion(_ v: Int, _ uid: String) {
        UserDefaults.standard.set(v, forKey: "sofu.sync.\(uid).version")
    }
    private static func hash(_ uid: String) -> String? {
        UserDefaults.standard.string(forKey: "sofu.sync.\(uid).hash")
    }
    private static func setHash(_ h: String?, _ uid: String) {
        UserDefaults.standard.set(h, forKey: "sofu.sync.\(uid).hash")
    }
    private static func syncedAt(_ uid: String) -> Date? {
        (UserDefaults.standard.object(forKey: "sofu.sync.\(uid).at") as? Double).map { Date(timeIntervalSince1970: $0) }
    }
}
