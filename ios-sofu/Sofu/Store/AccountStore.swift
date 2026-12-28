import Foundation
import Observation

/// 登录状态。登录是可选的：不登录也能用索服的全部功能。
@Observable
final class AccountStore {
    private(set) var user: AccountUser?
    var isSignedIn: Bool { user != nil }

    private static let cachedUserKey = "sofu.account.user"

    /// 刚登录 / 刚退出：衣橱备份在这里接上。
    @ObservationIgnored var onSignIn: ((AccountUser) -> Void)?
    @ObservationIgnored var onSignOut: (() -> Void)?


    init() {
        if SessionKeychain.read() != nil,
           let data = UserDefaults.standard.data(forKey: Self.cachedUserKey),
           let cached = try? JSONDecoder().decode(AccountUser.self, from: data) {
            user = cached
        } else {
            // 钥匙串和缓存对不上（比如重装后残留），当作未登录。
            SessionKeychain.clear()
            UserDefaults.standard.removeObject(forKey: Self.cachedUserKey)
        }
    }

    /// 启动时确认登录还有效；网络不通时保留本地状态，失效（401）才退出。
    func refresh() async {
        guard let token = SessionKeychain.read() else { return }
        do {
            let fresh = try await AccountService.me(token: token)
            guard SessionKeychain.read() == token, user?.id == fresh.id else { return }
            setUser(fresh)
        } catch let e as AccountError where e.status == 401 {
            guard SessionKeychain.read() == token else { return }
            signOutLocally()
        } catch {}
    }

    func requestCode(phone: String) async throws -> Int {
        let r = try await AccountService.requestCode(phone: phone)
        return r.resendAfter
    }

    /// 验证成功即登录；第一次用这个号码就是注册。返回是否新账号。
    @discardableResult
    func verify(phone: String, code: String) async throws -> Bool {
        let reply = try await AccountService.verify(phone: phone, code: code)
        SessionKeychain.save(reply.token)
        setUser(reply.user)
        onSignIn?(reply.user)
        return reply.isNew
    }

    #if DEBUG && SOFU_PRIVATE_PREVIEW
    func loginToPreview(_ credential: String) async throws {
        let reply = try await AccountService.previewLogin(credential)
        SessionKeychain.save(reply.token)
        guard SessionKeychain.read() == reply.token else { throw AccountError.offline }
        setUser(reply.user)
        onSignIn?(reply.user)
    }
    #endif

    func signOut() async {
        if let token = SessionKeychain.read() { await AccountService.logout(token: token) }
        signOutLocally()
    }

    /// 删除服务器上的账号。失败时抛出错误，本地保持登录，让用户知道没删成。
    func deleteAccount() async throws {
        guard let token = SessionKeychain.read() else {
            signOutLocally()
            return
        }
        do {
            try await AccountService.deleteAccount(token: token)
        } catch let e as AccountError where e.status == 401 {
            signOutLocally()
            throw AccountError(code: "signed_out", message: "登录已失效。请重新登录后再删除账号。", retryAfter: nil, status: 401)
        }
        signOutLocally()
    }

    private func setUser(_ u: AccountUser) {
        user = u
        if let data = try? JSONEncoder().encode(u) {
            UserDefaults.standard.set(data, forKey: Self.cachedUserKey)
        }
    }

    private func signOutLocally() {
        SessionKeychain.clear()
        UserDefaults.standard.removeObject(forKey: Self.cachedUserKey)
        let was = user != nil
        user = nil
        if was { onSignOut?() }
    }
}
