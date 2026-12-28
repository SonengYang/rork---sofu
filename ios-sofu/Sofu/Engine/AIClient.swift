import Foundation

/// Shared JSON chat call through Rork's AI gateway, with retry rules:
/// max 2 retries, honours Retry-After, never retries 401/402/413.
nonisolated enum AIClient {
    static var configured: Bool {
        let key = AIConfig.secretKey
        guard let url = URLComponents(string: AIConfig.toolkitURL),
              url.scheme == "https", url.host?.isEmpty == false,
              url.user == nil, url.password == nil, url.query == nil, url.fragment == nil,
              !key.isEmpty, !["empty", "null", "undefined"].contains(key.lowercased()) else { return false }
        return key.range(of: #"\A[A-Za-z0-9._~+/-]+=*\z"#, options: .regularExpression) != nil
    }

    /// Sends one request whose answer must match `schema`. Returns the JSON object's bytes.
    /// `content` is an OpenAI-style content array (text and image parts).
    static func json(name: String, schema: [String: Any], content: [[String: Any]],
                     actionId: String, maxTokens: Int = 1600, model: String = AIConfig.visionModel,
                     fallbacks: [String] = AIConfig.visionFallbacks, temperature: Double = 0) async throws -> Data {
        guard let url = URL(string: "\(AIConfig.toolkitURL)/v2/vercel/v1/chat/completions") else {
            throw RecognizeError.unavailable
        }
        let body: [String: Any] = [
            "model": model,
            "max_tokens": maxTokens,
            "temperature": temperature,
            "providerOptions": ["gateway": ["models": [model] + fallbacks.filter { $0 != model }]],
            "response_format": [
                "type": "json_schema",
                "json_schema": ["name": name, "strict": true, "schema": schema] as [String: Any],
            ],
            "messages": [["role": "user", "content": content] as [String: Any]],
        ]
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.timeoutInterval = 60
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue(actionId, forHTTPHeaderField: "idempotency-key")
        request.httpBody = try JSONSerialization.data(withJSONObject: body)

        let data = try await send(request, kind: "json")
        guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let choices = root["choices"] as? [[String: Any]],
              let message = choices.first?["message"] as? [String: Any],
              let text = message["content"] as? String,
              let json = extractJSON(text).data(using: .utf8)
        else { throw RecognizeError.unreadable }
        return json
    }

    /// Image generation through an image-output chat model. Returns the first image's bytes.
    static func generateImage(prompt: String, images: [Data], actionId: String) async throws -> Data {
        guard let url = URL(string: "\(AIConfig.toolkitURL)/v2/vercel/v1/chat/completions") else {
            throw RecognizeError.unavailable
        }
        let content: [[String: Any]] = [text(prompt)] + images.map(image)
        let body: [String: Any] = [
            "model": AIConfig.imageModel,
            "modalities": ["text", "image"],
            "providerOptions": ["gateway": ["models": [AIConfig.imageModel] + AIConfig.imageFallbacks]],
            "messages": [["role": "user", "content": content] as [String: Any]],
        ]
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.timeoutInterval = 120
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue(actionId, forHTTPHeaderField: "idempotency-key")
        request.httpBody = try JSONSerialization.data(withJSONObject: body)
        guard request.httpBody?.count ?? 0 < 4_400_000 else { throw RecognizeError.tooLarge }

        let data = try await send(request, kind: "image")
        guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let choices = root["choices"] as? [[String: Any]],
              let message = choices.first?["message"] as? [String: Any],
              let imgs = message["images"] as? [[String: Any]],
              let first = imgs.first,
              let urlObj = first["image_url"] as? [String: Any],
              let dataURL = urlObj["url"] as? String,
              let comma = dataURL.firstIndex(of: ","),
              let bytes = Data(base64Encoded: String(dataURL[dataURL.index(after: comma)...]))
        else { throw RecognizeError.unreadable }
        return bytes
    }

    /// Exa web search through the toolkit proxy. Returns (title, url, text) hits.
    static func search(_ query: String, count: Int = 5) async throws -> [(title: String, url: String, text: String)] {
        guard let url = URL(string: "\(AIConfig.toolkitURL)/v2/exa/search") else { throw RecognizeError.unavailable }
        let body: [String: Any] = [
            "query": query, "type": "lite", "numResults": count,
            "contents": ["text": ["maxCharacters": 1500]],
        ]
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.timeoutInterval = 30
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue(UUID().uuidString, forHTTPHeaderField: "idempotency-key")
        request.httpBody = try JSONSerialization.data(withJSONObject: body)
        let data = try await send(request, kind: "search")
        guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let results = root["results"] as? [[String: Any]] else { throw RecognizeError.unreadable }
        return results.map { r in
            ((r["title"] as? String) ?? "", (r["url"] as? String) ?? "", (r["text"] as? String) ?? "")
        }
    }

    static func image(_ jpeg: Data) -> [String: Any] {
        ["type": "image_url", "image_url": ["url": "data:image/jpeg;base64,\(jpeg.base64EncodedString())"]]
    }

    static func text(_ s: String) -> [String: Any] { ["type": "text", "text": s] }

    static func extractJSON(_ text: String) -> String {
        guard let start = text.firstIndex(of: "{"), let end = text.lastIndex(of: "}") else { return text }
        return String(text[start...end])
    }

    enum BridgeFailure: String, LocalizedError {
        case login = "此版本未配置直连 AI，请先登录索服或重新登录。"
        case sessionChanged = "登录状态已改变，本次结果未使用。请确认当前账号后重试。"
        case unavailable = "当前服务器尚未部署 AI 接口。"
        case disabled = "服务器暂未启用 AI 服务。"
        case configuration = "服务器尚未配置完整的 AI 服务。"
        case forbidden = "此账号或登录方式未获 AI 使用授权。"
        case limit = "今日 AI 调用额度已用完。"
        case duplicate = "此请求已受理，请勿重复提交。"
        case invalid = "此请求不符合服务限制。"
        case provider = "AI 服务暂时不可用。"
        var errorDescription: String? { rawValue }
    }

    private final class NoRedirect: NSObject, URLSessionTaskDelegate {
        func urlSession(_ session: URLSession, task: URLSessionTask,
                        willPerformHTTPRedirection response: HTTPURLResponse,
                        newRequest request: URLRequest,
                        completionHandler: @escaping @Sendable (URLRequest?) -> Void) {
            completionHandler(nil)
        }
    }

    private static func send(_ original: URLRequest, kind: String) async throws -> Data {
        if configured {
            var direct = original
            direct.setValue("Bearer \(AIConfig.secretKey)", forHTTPHeaderField: "Authorization")
            return try await sendWithRetry(direct)
        }
        guard AIConfig.secretKey.isEmpty else { throw BridgeFailure.configuration }
        guard let token = SessionKeychain.read(), !token.isEmpty else { throw BridgeFailure.login }
        let base = Backend.baseURL + "/v1/ai/"
        guard let status = URL(string: base + "status"), status.scheme == "https",
              let url = URL(string: base + kind) else { throw BridgeFailure.configuration }
        var probe = URLRequest(url: status, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 10)
        probe.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        let ready = try await bridgeData(probe)
        guard let reply = try? JSONSerialization.jsonObject(with: ready) as? [String: Bool],
              reply["ready"] == true else { throw BridgeFailure.unavailable }
        try Task.checkCancellation()
        guard SessionKeychain.read() == token else { throw BridgeFailure.sessionChanged }
        var request = original
        request.url = url
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        let response = try await bridgeData(request)
        // A previous session's result must not enter the current account's drafts or caches.
        try Task.checkCancellation()
        guard SessionKeychain.read() == token else { throw BridgeFailure.sessionChanged }
        return response
    }

    private static func bridgeData(_ request: URLRequest) async throws -> Data {
        let (data, response) = try await URLSession.shared.data(for: request, delegate: NoRedirect())
        guard let http = response as? HTTPURLResponse else { throw RecognizeError.network }
        switch http.statusCode {
        case 200: return data
        case 401: throw BridgeFailure.login
        case 403: throw BridgeFailure.forbidden
        case 404, 405: throw BridgeFailure.unavailable
        case 409: throw BridgeFailure.duplicate
        case 413: throw RecognizeError.tooLarge
        case 429: throw BridgeFailure.limit
        case 400: throw BridgeFailure.invalid
        case 503:
            let body = try? JSONSerialization.jsonObject(with: data) as? [String: String]
            if body?["error"] == "disabled" { throw BridgeFailure.disabled }
            if body?["error"] == "unconfigured" { throw BridgeFailure.configuration }
            fallthrough
        default: throw BridgeFailure.provider
        }
    }

    private static func sendWithRetry(_ request: URLRequest, maxAttempts: Int = 3) async throws -> Data {
        for attempt in 0..<maxAttempts {
            let last = attempt == maxAttempts - 1
            let data: Data
            let http: HTTPURLResponse
            do {
                let (d, r) = try await URLSession.shared.data(for: request)
                guard let h = r as? HTTPURLResponse else { throw RecognizeError.network }
                data = d
                http = h
            } catch {
                if last { throw RecognizeError.network }
                try await Task.sleep(for: .seconds(backoff(attempt)))
                continue
            }
            switch http.statusCode {
            case 200...299:
                return data
            case 401, 402:
                throw RecognizeError.unavailable
            case 413:
                throw RecognizeError.tooLarge
            case 429, 500...599:
                if last { throw http.statusCode == 429 ? RecognizeError.busy : RecognizeError.unavailable }
                try await Task.sleep(for: .seconds(retryAfter(http) ?? backoff(attempt)))
            default:
                #if DEBUG
                print("ai_request_failed status=\(http.statusCode)")
                #endif
                throw RecognizeError.unavailable
            }
        }
        throw RecognizeError.unavailable
    }

    private static func backoff(_ attempt: Int) -> Double {
        pow(2.0, Double(attempt)) + Double.random(in: 0...0.5)
    }

    private static func retryAfter(_ response: HTTPURLResponse) -> Double? {
        guard let value = response.value(forHTTPHeaderField: "Retry-After") else { return nil }
        if let seconds = Double(value.trimmingCharacters(in: .whitespaces)) { return max(0, seconds) }
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = TimeZone(identifier: "GMT")
        f.dateFormat = "EEE, dd MMM yyyy HH:mm:ss zzz"
        return f.date(from: value).map { max(0, $0.timeIntervalSinceNow) }
    }
}

/// Shared JSON-schema fragment for the 8 taste coordinates, used by every AI call that reads clothes.
nonisolated enum TasteSchema {
    static let colors = ["achromatic", "earth", "soft", "bright"]
    static let textures = ["refined", "natural", "worn", "tech"]
    static let cultures = ["western", "eastasian", "chinese", "street"]
    static let eras = ["classic", "contemporary", "vintage", "y2k"]

    static var object: [String: Any] {
        [
            "type": "object",
            "additionalProperties": false,
            "required": ["silhouette", "formality", "ornament", "energy", "color", "texture", "culture", "era"],
            "properties": [
                "silhouette": ["type": "number"],
                "formality": ["type": "number"],
                "ornament": ["type": "number"],
                "energy": ["type": "number"],
                "color": ["type": "string", "enum": colors],
                "texture": ["type": "string", "enum": textures],
                "culture": ["type": "string", "enum": cultures],
                "era": ["type": "string", "enum": eras],
            ] as [String: Any],
        ]
    }

    static let guide = """
    taste 是这件衣服的审美坐标：
    - silhouette：-1 贴身利落 … 1 宽松廓形；formality：-1 很休闲 … 1 很正式；ornament：-1 毫无装饰 … 1 印花刺绣褶皱多；energy：-1 柔和 … 1 硬朗。
    - color：achromatic 黑白灰藏青，earth 驼棕米卡其橄榄，soft 低饱和柔和色，bright 高饱和亮色。
    - texture：refined 挺括细腻（羊毛、真丝、精纺），natural 棉麻针织，worn 做旧水洗，tech 功能面料。
    - culture：western 欧美经典，eastasian 日韩，chinese 中式元素，street 街头。
    - era：classic 经典不过时，contemporary 当下，vintage 复古，y2k 千禧。
    """
}
