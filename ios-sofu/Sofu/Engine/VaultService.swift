import Foundation
import UIKit

/// 账号里的衣橱备份：整份 AppState（JSON）加上它引用的照片。调用索服后台的 /v1/vault 接口。
nonisolated struct VaultMeta: Codable, Sendable, Equatable {
    var version: Int
    var updatedAt: Double
    var deviceId: String
    var bytes: Int
}

nonisolated struct VaultSnapshot: Sendable {
    var meta: VaultMeta
    var data: Data
}

nonisolated enum VaultService {
    enum PutResult: Sendable {
        case saved(VaultMeta)
        case conflict(VaultMeta?)
    }

    private struct MetaReply: Decodable, Sendable { var meta: VaultMeta? }
    private struct NamesReply: Decodable, Sendable { var names: [String] }
    private struct ConflictReply: Decodable, Sendable { var meta: VaultMeta? }

    /// 只有后台认可的照片名才会同步（和 web-sofu-api/vault.ts 的 IMAGE_NAME 一致）。
    static func isSyncable(_ name: String) -> Bool {
        name.wholeMatch(of: /[A-Za-z0-9_-]{1,40}-[A-Za-z0-9-]{8,64}\.jpg/) != nil
    }
    static let maxImageBytes = 1_800_000

    static func meta(token: String) async throws -> VaultMeta? {
        let (data, _) = try await request("GET", "/v1/vault/meta", token: token)
        return try decode(MetaReply.self, data).meta
    }

    /// 没有备份时返回 nil。
    static func readState(token: String) async throws -> VaultSnapshot? {
        let (data, http) = try await request("GET", "/v1/vault/state", token: token, timeout: 60)
        guard let v = http.value(forHTTPHeaderField: "X-Version").flatMap(Int.init) else { return nil }
        let meta = VaultMeta(
            version: v,
            updatedAt: http.value(forHTTPHeaderField: "X-Updated-At").flatMap(Double.init) ?? 0,
            deviceId: http.value(forHTTPHeaderField: "X-Device-Id") ?? "",
            bytes: data.count
        )
        return VaultSnapshot(meta: meta, data: data)
    }

    static func writeState(token: String, data: Data, baseVersion: Int, deviceId: String, force: Bool) async throws -> PutResult {
        var headers = ["X-Base-Version": String(baseVersion), "X-Device-Id": deviceId, "Content-Type": "application/json"]
        if force { headers["X-Force"] = "1" }
        do {
            let (reply, _) = try await request("PUT", "/v1/vault/state", token: token, body: data, headers: headers, timeout: 60)
            guard let meta = try decode(MetaReply.self, reply).meta else { throw AccountError.offline }
            return .saved(meta)
        } catch let e as VaultConflict {
            return .conflict(e.meta)
        }
    }

    static func imageNames(token: String) async throws -> Set<String> {
        let (data, _) = try await request("GET", "/v1/vault/images", token: token)
        return Set(try decode(NamesReply.self, data).names)
    }

    static func putImage(token: String, name: String, data: Data) async throws {
        _ = try await request("PUT", "/v1/vault/images/\(name)", token: token, body: data,
                              headers: ["Content-Type": "image/jpeg"], timeout: 60)
    }

    static func getImage(token: String, name: String) async throws -> Data {
        let (data, _) = try await request("GET", "/v1/vault/images/\(name)", token: token, timeout: 60)
        return data
    }

    /// 删掉云端不再被引用的旧照片（后台只删一小时前上传的）。
    static func prune(token: String, keep: [String]) async {
        guard let body = try? JSONEncoder().encode(["keep": keep]) else { return }
        _ = try? await request("POST", "/v1/vault/prune", token: token, body: body,
                               headers: ["Content-Type": "application/json"])
    }

    /// 照片文件：太大的先缩小，保证在后台的大小上限之内。
    static func uploadData(forFile url: URL) -> Data? {
        guard let data = try? Data(contentsOf: url) else { return nil }
        if data.count <= maxImageBytes, data.starts(with: [0xFF, 0xD8, 0xFF]) { return data }
        guard let image = ImageCache.downsampled(data) else { return nil }
        for edge in [2400.0, 1800, 1400, 1100] {
            if let d = image.jpeg(maxEdge: edge, quality: 0.8), d.count <= maxImageBytes { return d }
        }
        return nil
    }

    // MARK: HTTP

    private struct VaultConflict: Error { var meta: VaultMeta? }

    private static func request(_ method: String, _ path: String, token: String, body: Data? = nil,
                                headers: [String: String] = [:], timeout: TimeInterval = 20) async throws -> (Data, HTTPURLResponse) {
        guard let url = URL(string: Backend.baseURL + path) else { throw AccountError.offline }
        var req = URLRequest(url: url, timeoutInterval: timeout)
        req.httpMethod = method
        req.httpBody = body
        req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        for (k, v) in headers { req.setValue(v, forHTTPHeaderField: k) }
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
        guard let http = response as? HTTPURLResponse else { throw AccountError.offline }
        #if DEBUG
        print("vault_request method=\(method) path=\(path.prefix(40)) status=\(http.statusCode) bytes=\(data.count)")
        #endif
        if http.statusCode == 409 {
            throw VaultConflict(meta: (try? JSONDecoder().decode(ConflictReply.self, from: data))?.meta)
        }
        guard (200..<300).contains(http.statusCode) else {
            struct E: Decodable { var error: String?; var message: String? }
            let e = try? JSONDecoder().decode(E.self, from: data)
            throw AccountError(code: e?.error ?? "http_\(http.statusCode)", message: e?.message ?? "同步出了点问题，稍后再试。",
                               retryAfter: nil, status: http.statusCode)
        }
        return (data, http)
    }

    private static func decode<T: Decodable>(_ type: T.Type, _ data: Data) throws -> T {
        do { return try JSONDecoder().decode(T.self, from: data) } catch {
            throw AccountError(code: "bad_reply", message: "同步出了点问题，稍后再试。", retryAfter: nil, status: 200)
        }
    }
}
