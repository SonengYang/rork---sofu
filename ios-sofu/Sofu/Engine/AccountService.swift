import Foundation
import Security

/// 手机号账号：调用索服后台的 /v1/auth 接口。
nonisolated struct AccountUser: Codable, Sendable, Equatable {
    var id: String
    /// 后台已打码，比如 138****1234。
    var phone: String
    var createdAt: Double
}

nonisolated struct AccountError: Error, Sendable {
    var code: String
    var message: String
    var retryAfter: Int?
    var status: Int

    static let offline = AccountError(code: "offline", message: "网络好像不通，稍后再试。", retryAfter: nil, status: 0)
}

nonisolated enum AccountService {
    struct VerifyReply: Decodable, Sendable {
        var token: String
        var isNew: Bool
        var user: AccountUser
    }

    struct CodeReply: Decodable, Sendable {
        var resendAfter: Int

        enum CodingKeys: String, CodingKey { case resendAfter }
        init(from d: Decoder) throws {
            let c = try d.container(keyedBy: CodingKeys.self)
            resendAfter = (try? c.decodeIfPresent(Int.self, forKey: .resendAfter)) ?? 60
        }
    }
    private struct MeReply: Decodable, Sendable { var user: AccountUser }
    private struct ErrorReply: Decodable, Sendable {
        var error: String?
        var message: String?
        var retryAfter: Int?
    }

    /// 发验证码；返回多少秒后可以重发。
    static func requestCode(phone: String) async throws -> CodeReply {
        try await send("POST", "/v1/auth/code", body: ["phone": phone])
    }

    static func verify(phone: String, code: String) async throws -> VerifyReply {
        try await send("POST", "/v1/auth/verify", body: ["phone": phone, "code": code])
    }

    #if DEBUG && SOFU_PRIVATE_PREVIEW
    static func previewLogin(_ credential: String) async throws -> VerifyReply {
        guard let slot = Backend.previewSlot else { throw AccountError.offline }
        let reply: VerifyReply = try await send("POST", "/v1/auth/private",
                                                body: ["slot": slot, "credential": credential])
        guard reply.token.hasPrefix("pt_" + slot + "_"), reply.user.id.hasPrefix("preview_") else {
            throw AccountError(code: "invalid", message: "测试身份不匹配。", retryAfter: nil, status: 401)
        }
        return reply
    }
    #endif

    static func me(token: String) async throws -> AccountUser {
        let r: MeReply = try await send("GET", "/v1/auth/me", token: token)
        return r.user
    }

    static func logout(token: String) async {
        struct Ok: Decodable {}
        _ = try? await send("POST", "/v1/auth/logout", token: token) as Ok
    }

    static func deleteAccount(token: String) async throws {
        struct Deleted: Decodable { var deleted: Bool }
        let r: Deleted = try await send("DELETE", "/v1/auth/account", token: token)
        if !r.deleted { throw AccountError(code: "not_deleted", message: "删除没有成功，稍后再试。", retryAfter: nil, status: 500) }
    }

    private static func send<T: Decodable>(_ method: String, _ path: String, body: [String: String]? = nil, token: String? = nil) async throws -> T {
        guard let url = URL(string: Backend.baseURL + path) else { throw AccountError.offline }
        var req = URLRequest(url: url, timeoutInterval: 20)
        req.httpMethod = method
        if let body {
            req.setValue("application/json", forHTTPHeaderField: "Content-Type")
            req.httpBody = try? JSONEncoder().encode(body)
        }
        if let token { req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization") }

        let data: Data
        let response: URLResponse
        do {
            #if DEBUG && SOFU_PRIVATE_PREVIEW
            (data, response) = try await URLSession.shared.data(for: req, delegate: Backend.NoRedirect())
            #else
            (data, response) = try await URLSession.shared.data(for: req)
            #endif
        } catch {
            throw AccountError.offline
        }
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        #if DEBUG
        print("account_request path=\(path) status=\(status)")
        #endif
        guard (200..<300).contains(status) else {
            #if DEBUG && SOFU_PRIVATE_PREVIEW
            if status == 404 {
                throw AccountError(code: "not_deployed", message: "当前后台尚未提供私有测试登录。", retryAfter: nil, status: status)
            }
            #endif
            let e = try? JSONDecoder().decode(ErrorReply.self, from: data)
            throw AccountError(
                code: e?.error ?? "http_\(status)",
                message: e?.message ?? "出了点问题，稍后再试。",
                retryAfter: e?.retryAfter,
                status: status
            )
        }
        do {
            return try JSONDecoder().decode(T.self, from: data)
        } catch {
            throw AccountError(code: "bad_reply", message: "出了点问题，稍后再试。", retryAfter: nil, status: status)
        }
    }
}

/// 登录令牌只存在钥匙串里，只在本机可用。
nonisolated enum SessionKeychain {
    #if DEBUG && SOFU_PRIVATE_PREVIEW
    private static let service = "app.sofu.preview." + (Backend.previewSlot ?? "disabled")
    #else
    private static let service = "app.sofu.account"
    #endif
    private static let account = "session"

    private static var query: [String: Any] {
        [kSecClass as String: kSecClassGenericPassword,
         kSecAttrService as String: service,
         kSecAttrAccount as String: account]
    }

    static func read() -> String? {
        var q = query
        q[kSecReturnData as String] = true
        q[kSecMatchLimit as String] = kSecMatchLimitOne
        var out: AnyObject?
        guard SecItemCopyMatching(q as CFDictionary, &out) == errSecSuccess,
              let data = out as? Data else { return nil }
        return String(data: data, encoding: .utf8)
    }

    static func save(_ token: String) {
        SecItemDelete(query as CFDictionary)
        var q = query
        q[kSecValueData as String] = Data(token.utf8)
        q[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        SecItemAdd(q as CFDictionary, nil)
    }

    static func clear() {
        SecItemDelete(query as CFDictionary)
    }
}
