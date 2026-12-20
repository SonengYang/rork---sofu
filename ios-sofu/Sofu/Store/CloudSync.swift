import CryptoKit
import Foundation
import Observation
import UIKit

/// 登录后，衣橱、记录、偏好和照片自动备份到账号；在另一台手机登录同一个号码就能找回。
/// 整份状态一个快照，带版本号：两台手机同时改时，以账号里较新的那份为准。
@Observable
final class CloudSync {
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
    @ObservationIgnored private var pushTask: Task<Void, Never>?
    @ObservationIgnored private var applying = false
    @ObservationIgnored private var busy = false
    @ObservationIgnored private var pendingCloud: VaultSnapshot?
    @ObservationIgnored private var editSeq = 0

    init(store: SofuStore, account: AccountStore) {
        self.store = store
        self.account = account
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

    // MARK: Triggers

    /// 启动、回到前台、刚登录：账号里有更新的就拉下来，这台手机有没传的就传上去。
    func refresh() async {
        guard let uid = account.user?.id, let token = SessionKeychain.read(), !busy, phase == .idle else { return }
        guard let known = Self.version(uid) else {
            await reconcile(uid: uid, token: token)
            return
        }
        do {
            let meta = try await VaultService.meta(token: token)
            if let meta, meta.version > known {
                busy = true
                phase = .syncing
                defer { busy = false; if phase == .syncing { phase = .idle } }
                if let snap = try await VaultService.readState(token: token) {
                    try await apply(snap, uid: uid, token: token, showProgress: false)
                }
            } else {
                if meta == nil, known != 0 { Self.setVersion(0, uid) }
                await push()
            }
        } catch {
            await handle(error)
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
        pendingCloud = nil
        choiceWarning = nil
        phase = .idle
        lastSynced = nil
        lastError = nil
    }

    private static func carriesPortrait(_ state: AppState) -> Bool {
        let p = state.profile
        return state.portraitConsent == true || !p.bodyPhotos.isEmpty ||
            p.portraitFace != nil || p.portraitBody != nil || state.pendingPortraitPhoto != nil ||
            !state.tryOns.isEmpty || !state.closeups.isEmpty || state.spins.values.contains { !$0.isEmpty }
    }

    private(set) var choiceWarning: String?

    func deferChoice() {
        guard case .choosing = phase, choiceWarning != nil, !busy else { return }
        pendingCloud = nil
        choiceWarning = nil
        phase = .idle
    }

    // MARK: First sign-in on this phone

    private func reconcile(uid: String, token: String) async {
        busy = true
        phase = .syncing
        defer { busy = false; if phase == .syncing { phase = .idle } }
        do {
            let snapshot = try await VaultService.readState(token: token)
            let decoded = try snapshot.map { try JSONDecoder().decode(AppState.self, from: $0.data) }
            // 即使账号没有衣物或穿着记录，明确撤回也不能被首次自动上传覆盖。
            let conflict = decoded?.portraitConsent == false && Self.carriesPortrait(store.state)
            guard let snap = snapshot, let cloud = decoded, Self.hasContent(cloud) || conflict else {
                // 账号里还没有衣橱：这台手机有就传上去。
                let meta = try await VaultService.meta(token: token)
                if Self.carriesPortrait(store.state),
                   meta?.version != snapshot?.meta.version ||
                   decoded?.portraitConsent == false {
                    lastError = "账号备份已变化，未上传。请重新打开后再同步。"
                    return
                }
                Self.setVersion(meta?.version ?? 0, uid)
                Self.setHash(nil, uid)
                if Self.hasContent(store.state) { busy = false; phase = .idle; await push() }
                return
            }
            if !conflict && !Self.hasContent(store.state) {
                try await apply(snap, uid: uid, token: token, showProgress: true)
                return
            }
            if Self.digest(Self.encode(store.state)) == Self.digest(Self.encode(cloud)) {
                Self.setVersion(snap.meta.version, uid)
                Self.setHash(Self.digest(Self.encode(store.state)), uid)
                markSynced(uid)
                return
            }
            choiceWarning = nil
            pendingCloud = snap
            phase = .choosing(
                local: Side(items: store.state.items.filter(\.owned).count, logs: store.state.logs.count, updated: nil),
                cloud: Side(items: cloud.items.filter(\.owned).count, logs: cloud.logs.count,
                            updated: snap.meta.updatedAt > 0 ? Date(timeIntervalSince1970: snap.meta.updatedAt / 1000) : nil)
            )
        } catch {
            await handle(error)
        }
    }

    /// 用户选了留哪份。
    func choose(useCloud: Bool) async {
        guard case .choosing = phase, let snap = pendingCloud, let uid = account.user?.id,
              let token = SessionKeychain.read() else { return }
        guard !busy else { return }
        if !useCloud && Self.carriesPortrait(store.state) {
            guard let cloud = try? JSONDecoder().decode(AppState.self, from: snap.data) else {
                choiceWarning = "无法读取账号备份，未上传。请暂不同步，稍后重试。"
                return
            }
            if cloud.portraitConsent == false {
                choiceWarning = "账号已撤回本人照片授权，未上传。可暂不同步保留本机资料，或确认用账号里的衣橱替换本机后，重新授权并添加新照片。"
                return
            }
        }
        if Self.carriesPortrait(store.state) || choiceWarning != nil {
            // 选择页停留期间另一台设备可能已撤回。版本变化时重新选择。
            busy = true
            let latest = try? await VaultService.meta(token: token)
            busy = false
            guard account.user?.id == uid, case .choosing = phase else { return }
            guard latest?.version == snap.meta.version else {
                choiceWarning = "账号备份已变化或无法核实，未上传。请暂不同步，重新打开后再选择。"
                return
            }
        }
        choiceWarning = nil
        pendingCloud = nil
        if useCloud {
            busy = true
            defer { busy = false }
            do {
                try await apply(snap, uid: uid, token: token, showProgress: true)
            } catch {
                phase = .idle
                await handle(error)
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
              phase == .idle, let base = Self.version(uid) else { return }
        let data = Self.encode(store.state)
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
                try await VaultService.putImage(token: token, name: name, data: jpeg)
            }
            switch try await VaultService.writeState(token: token, data: data, baseVersion: base,
                                                     deviceId: Self.deviceId, force: force) {
            case .saved(let meta):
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
                    try await apply(snap, uid: uid, token: token, showProgress: false)
                }
            }
        } catch {
            await handle(error)
        }
    }

    // MARK: Apply a snapshot from the account

    private func apply(_ snap: VaultSnapshot, uid: String, token: String, showProgress: Bool) async throws {
        guard var cloud = try? JSONDecoder().decode(AppState.self, from: snap.data) else {
            throw AccountError(code: "bad_state", message: "账号里的衣橱读不出来，稍后再试。", retryAfter: nil, status: 200)
        }
        let names = Self.imageNames(in: snap.data)
        let missing = names.filter { !FileManager.default.fileExists(atPath: URL.documentsDirectory.appending(path: $0).path()) }
        if showProgress { phase = .restoring(done: 0, total: missing.count) }
        var done = 0
        for name in missing {
            do {
                let data = try await VaultService.getImage(token: token, name: name)
                try data.write(to: URL.documentsDirectory.appending(path: name), options: .atomic)
            } catch let e as AccountError where e.status == 404 {
                // 这张照片当时没传成功：跳过，不影响其他。
            }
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
        // Silent refresh skips startup. Reconcile an explicit calendar pick with the merged day.
        if !showProgress, store.futurePlan(on: store.todayKey)?.chosen != nil {
            store.applyChosenFuturePlan()
        }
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
        let recordedDays = Set(cloud.logs.map(\.date))
        for (date, lp) in local.plans {
            // apply restores logs and taste (including undo) from the snapshot.
            // A later plan timestamp cannot date two wear confirmations or split that pair.
            if recordedDays.contains(date), plans[date]?.worn == true { continue }
            // A newer planning action cannot replace an actual wear record.
            if !lp.worn && (plans[date]?.worn == true || recordedDays.contains(date)) { continue }
            guard let remote = plans[date] else {
                plans[date] = lp
                // Keep only the selected reason with a local-only adoption.
                // The Store checks its stamp against the merged inputs on read.
                if lp.date == date, lp.source == "inspiration", lp.picked == true {
                    let key = SofuStore.planCurationKey(lp)
                    if let choice = local.curations[key], choice.ids == lp.baseItemIds {
                        curations[key] = choice
                    }
                }
                continue
            }
            let localTime = lastWrite(local.writeLog, date)
            let cloudTime = lastWrite(cloud.writeLog, date)
            // 合并过的日志已经排序，不能用同秒条目的排列推断跨设备先后。
            // 仅明确选定对纯自动方案时打破平局，其余同秒或无时间记录仍取云端。
            func confirmedOverAutomatic() -> Bool {
                guard localTime > 0, localTime == cloudTime, lp.date == date, remote.date == date,
                      lp.picked == true, !lp.worn, remote.picked != true,
                      remote.source == "routine" || remote.source == "auto",
                      remote.lockedItemId == nil, remote.favoriteItemId == nil,
                      remote.overrides.isEmpty, remote.rejected?.isEmpty != false else { return false }
                func actions(_ log: [String]) -> Set<String> {
                    Set(log.compactMap { line in
                        let fields = line.split(separator: " ", maxSplits: 3)
                        guard fields.count >= 3, fields[2] == date, Int(fields[0]) == localTime else { return nil }
                        return String(fields[1])
                    })
                }
                let localActions = actions(local.writeLog)
                let cloudActions = actions(cloud.writeLog)
                return (localActions.contains("pick") || (lp.source == "inspiration" && localActions.contains("adopt")))
                    && !cloudActions.isEmpty && cloudActions.isSubset(of: ["routine", "auto"])
            }
            if localTime > cloudTime || confirmedOverAutomatic() {
                plans[date] = lp
                // The active key counts skips, not their identities. Respect a
                // local invalidation even if the other device has a cache hit.
                let active = SofuStore.planCurationKey(lp)
                if lp.date == date {
                    curations[active] = local.curations[active]
                    choiceSets[active] = local.choiceSets[active]
                }
                for (k2, v) in local.curations where k2.hasPrefix(date + "|") { curations[k2] = v }
                for (k2, v) in local.choiceSets where k2.hasPrefix(date + "|") { choiceSets[k2] = v }
            }
        }
        cloud.plans = plans; cloud.curations = curations; cloud.choiceSets = choiceSets
        // 表单随云端快照恢复。本机另一份表单的操作不能给它补日期或使其失效。
        let localEvents = local.writeLog.filter { line in
            line.split(separator: " ", maxSplits: 2).dropFirst().first != "pref_style"
        }
        // 稳定排序保留同一份表单在同秒内的点击顺序，不按风格名称排序。
        let events = (cloud.writeLog + localEvents).sorted {
            $0.prefix { $0 != " " } < $1.prefix { $0 != " " }
        }
        cloud.writeLog = SofuStore.boundedWriteLog(events, style: cloud.tomorrowStyle)
    }

    static func hasContent(_ s: AppState) -> Bool {
        (s.onboarded && !s.items.isEmpty) || !s.logs.isEmpty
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
