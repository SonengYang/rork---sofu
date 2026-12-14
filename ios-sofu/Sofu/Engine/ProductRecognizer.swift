import Foundation

/// A pasted share text from a shopping app, split into link, title and platform.
nonisolated struct SharedProduct: Sendable, Equatable {
    var url: URL?
    var title: String
    var platform: String

    var platformLabel: String {
        switch platform {
        case "taobao": "淘宝 / 天猫"
        case "jd": "京东"
        case "pdd": "拼多多"
        case "xhs": "小红书"
        case "dewu": "得物"
        case "vip": "唯品会"
        default: "网页"
        }
    }
}

nonisolated enum ShareParser {
    static func parse(_ text: String) -> SharedProduct {
        let raw = text.trimmingCharacters(in: .whitespacesAndNewlines)
        var url: URL?
        if let detector = try? NSDataDetector(types: NSTextCheckingResult.CheckingType.link.rawValue) {
            let range = NSRange(raw.startIndex..., in: raw)
            url = detector.matches(in: raw, range: range).compactMap(\.url).first { $0.scheme?.hasPrefix("http") == true }
        }
        var title = bracketed(raw, "「", "」") ?? bracketed(raw, "【", "】") ?? ""
        if title.isEmpty || title.count < 3 {
            var rest = raw
            if let url { rest = rest.replacingOccurrences(of: url.absoluteString, with: " ") }
            rest = rest.replacingOccurrences(of: #"https?://\S+"#, with: " ", options: .regularExpression)
            // Drop share boilerplate such as "复制本条信息" and password tokens like ￥AbC123￥.
            rest = rest.replacingOccurrences(of: #"[￥$€¥][A-Za-z0-9]{6,}[￥$€¥]"#, with: " ", options: .regularExpression)
            for junk in ["复制本条信息", "打开淘宝", "打开手机淘宝", "打开京东", "打开【", "去看看", "快来看看", "点击链接", "直接打开", "复制这条信息", "打开App"] {
                rest = rest.replacingOccurrences(of: junk, with: " ")
            }
            title = rest.split(whereSeparator: { $0.isWhitespace || $0 == "," || $0 == "，" })
                .map(String.init).filter { $0.count >= 2 }.max { $0.count < $1.count } ?? ""
        }
        return SharedProduct(url: url, title: String(title.prefix(80)), platform: platform(url))
    }

    /// Every http(s) link in a pasted text, in order.
    static func allLinks(_ text: String) -> [URL] {
        guard let detector = try? NSDataDetector(types: NSTextCheckingResult.CheckingType.link.rawValue) else { return [] }
        let range = NSRange(text.startIndex..., in: text)
        return detector.matches(in: text, range: range).compactMap(\.url).filter { $0.scheme?.hasPrefix("http") == true }
    }

    private static func bracketed(_ s: String, _ open: Character, _ close: Character) -> String? {
        guard let a = s.firstIndex(of: open), let b = s[a...].firstIndex(of: close), s.index(after: a) < b else { return nil }
        let inner = String(s[s.index(after: a)..<b]).trimmingCharacters(in: .whitespaces)
        // "【淘宝】" style platform tags are not product titles.
        if ["淘宝", "天猫", "京东", "拼多多", "小红书", "得物"].contains(inner) {
            return bracketed(String(s[s.index(after: b)...]), open, close)
        }
        return inner
    }

    static func platform(_ url: URL?) -> String {
        guard let host = url?.host()?.lowercased() else { return "web" }
        if host.contains("tb.cn") || host.contains("taobao") || host.contains("tmall") { return "taobao" }
        if host.contains("jd.com") || host.hasSuffix("3.cn") { return "jd" }
        if host.contains("yangkeduo") || host.contains("pinduoduo") { return "pdd" }
        if host.contains("xhslink") || host.contains("xiaohongshu") { return "xhs" }
        if host.contains("dewu") || host.contains("poizon") { return "dewu" }
        if host.contains("vip.com") { return "vip" }
        return "web"
    }

    /// Best-effort page title, for links shared without one (JD often does this).
    static func fetchTitle(_ url: URL) async -> String? {
        var request = URLRequest(url: url)
        request.timeoutInterval = 8
        request.setValue("Mozilla/5.0 (iPhone; CPU iPhone OS 18_0 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.0 Mobile/15E148 Safari/604.1",
                         forHTTPHeaderField: "User-Agent")
        guard let (data, _) = try? await URLSession.shared.data(for: request) else { return nil }
        let html = String(decoding: data.prefix(200_000), as: UTF8.self)
        guard let r = html.range(of: #"<title[^>]*>([^<]{2,200})</title>"#, options: [.regularExpression, .caseInsensitive]) else { return nil }
        var t = String(html[r]).replacingOccurrences(of: #"<[^>]+>"#, with: "", options: .regularExpression)
        for cut in ["-京东", "- 京东", "_京东", "【行情 报价 价格 评测】", "-淘宝网", "-tmall.com天猫"] {
            if let range = t.range(of: cut) { t = String(t[..<range.lowerBound]) }
        }
        t = t.replacingOccurrences(of: "&amp;", with: "&").trimmingCharacters(in: .whitespacesAndNewlines)
        let generic = ["京东", "淘宝", "天猫", "登录", "安全验证", "页面不存在"]
        return t.count >= 4 && !generic.contains(where: { t == $0 || t.hasPrefix($0) && t.count < 8 }) ? t : nil
    }
}

/// What the AI read from a product title.
nonisolated struct ProductGuess: Codable, Sendable, Equatable {
    var isClothing: Bool
    var brand: String
    var name: String
    var slot: String
    var colorName: String
    var colorHex: String
    var tone: String
    var isAccent: Bool
    var tags: [String]
    var formality: Int
    var minTemp: Int
    var maxTemp: Int
    var line: String
    var fit: String
    var taste: ItemTaste
    var kind: String?
}

/// One garment the AI saw in an outfit photo.
nonisolated struct OutfitPiece: Codable, Sendable, Equatable {
    var name: String
    var slot: String
    var colorName: String
    var colorHex: String
    var tone: String
    var isAccent: Bool
    var tags: [String]
    var formality: Int
    var minTemp: Int
    var maxTemp: Int
    var line: String
    var fit: String
    var taste: ItemTaste
    var kind: String?
}

nonisolated enum ProductRecognizer {
    // MARK: Title → item (text only)

    private static var titleSchema: [String: Any] {
        var props = GarmentRecognizer.garmentProperties
        props["isClothing"] = ["type": "boolean"]
        props["brand"] = ["type": "string"]
        return [
            "type": "object",
            "additionalProperties": false,
            "required": ["isClothing", "brand"] + GarmentRecognizer.garmentRequired,
            "properties": props,
        ]
    }

    static func fromTitle(_ title: String, actionId: String) async throws -> ProductGuess {
        let prompt = """
        下面是一条购物 App 里的商品标题。判断它是什么单品，返回 JSON：
        - isClothing：不是衣服、鞋、包或配饰时为 false，其余字段随便填。
        - brand：标题里的品牌名，原样照抄（英文保留大小写）；看不出品牌就返回空字符串。
        \(GarmentRecognizer.fieldGuide)
        - 标题里没写颜色时，colorName 用这类商品最常见的颜色，colorHex 对应。
        \(TasteSchema.guide)

        商品标题：\(title)
        """
        let json = try await AIClient.json(name: "product", schema: titleSchema, content: [AIClient.text(prompt)],
                                           actionId: actionId, maxTokens: 900,
                                           model: AIConfig.fastModel, fallbacks: AIConfig.fastFallbacks)
        guard let g = try? JSONDecoder().decode(ProductGuess.self, from: json) else { throw RecognizeError.unreadable }
        #if DEBUG
        print("product_recognized slot=\(g.slot) brand=\(g.brand) clothing=\(g.isClothing)")
        #endif
        guard g.isClothing else { throw RecognizeError.notClothing }
        return g
    }

    // MARK: Size-chart screenshot

    private nonisolated struct ChartAnswer: Codable, Sendable {
        nonisolated struct Row: Codable, Sendable {
            var size: String
            var chest: [Double]
            var waist: [Double]
            var hips: [Double]
            var shoulder: [Double]
            var neck: [Double]
            var foot: [Double]
        }
        var isChart: Bool
        var kind: String
        var rows: [Row]
    }

    private static var chartSchema: [String: Any] {
        let range: [String: Any] = ["type": "array", "items": ["type": "number"]]
        return [
            "type": "object",
            "additionalProperties": false,
            "required": ["isChart", "kind", "rows"],
            "properties": [
                "isChart": ["type": "boolean"],
                "kind": ["type": "string", "enum": ["body", "garment"]],
                "rows": [
                    "type": "array",
                    "items": [
                        "type": "object",
                        "additionalProperties": false,
                        "required": ["size", "chest", "waist", "hips", "shoulder", "neck", "foot"],
                        "properties": ["size": ["type": "string"], "chest": range, "waist": range, "hips": range,
                                       "shoulder": range, "neck": range, "foot": range] as [String: Any],
                    ] as [String: Any],
                ] as [String: Any],
            ] as [String: Any],
        ]
    }

    static func readSizeChart(jpeg: Data, actionId: String) async throws -> ScreenChart {
        let prompt = """
        这是一张商品详情页里的尺码表截图。把表读成 JSON：
        - isChart：图里没有尺码表时为 false，rows 返回空数组。
        - kind：表里写的是人体尺寸（适合身高、胸围范围）选 body；写的是衣服平铺或成衣尺寸（衣长、胸围、肩宽是衣服的尺寸）选 garment。拿不准时选 garment。
        - rows：每个尺码一行，从小到大。size 照抄表里的尺码名（S、M、L 或 165/88A、27、38 等）。
        - chest 胸围、waist 腰围、hips 臀围、shoulder 肩宽、neck 领围、foot 脚长，单位 cm：
          给范围就写 [最小, 最大]，只有一个数就写 [数, 数]，表里没有这一项就写 []。
          表里是“半胸围 / 胸宽 / 平铺胸围”这类单面数值时，乘以 2 再写。英寸先换成 cm（× 2.54）。
          鞋的表只填 foot（脚长 cm，或 mm ÷ 10），其余写 []。
        """
        let json = try await AIClient.json(name: "sizechart", schema: chartSchema,
                                           content: [AIClient.text(prompt), AIClient.image(jpeg)],
                                           actionId: actionId, maxTokens: 1600)
        guard let a = try? JSONDecoder().decode(ChartAnswer.self, from: json) else { throw RecognizeError.unreadable }
        guard a.isChart, a.rows.count >= 2 else { throw RecognizeError.notChart }
        func r(_ x: [Double]) -> [Double]? {
            guard let lo = x.first, let hi = x.last, lo > 0 else { return nil }
            return [min(lo, hi), max(lo, hi)]
        }
        let rows = a.rows.map { row in
            SizeRow(size: row.size, labels: nil, chest: r(row.chest), waist: r(row.waist), hips: r(row.hips),
                    shoulder: r(row.shoulder), neck: r(row.neck), foot: r(row.foot))
        }
        #if DEBUG
        print("sizechart_read kind=\(a.kind) rows=\(rows.count)")
        #endif
        return ScreenChart(kind: a.kind, rows: rows)
    }
}

/// Reads the clothes in an outfit photo (onboarding). Never describes the person.
nonisolated enum OutfitReader {
    private nonisolated struct Answer: Codable, Sendable {
        var hasClothes: Bool
        var pieces: [OutfitPiece]
    }

    private static var schema: [String: Any] {
        [
            "type": "object",
            "additionalProperties": false,
            "required": ["hasClothes", "pieces"],
            "properties": [
                "hasClothes": ["type": "boolean"],
                "pieces": [
                    "type": "array",
                    "items": [
                        "type": "object",
                        "additionalProperties": false,
                        "required": GarmentRecognizer.garmentRequired,
                        "properties": GarmentRecognizer.garmentProperties,
                    ] as [String: Any],
                ] as [String: Any],
            ] as [String: Any],
        ]
    }

    static func read(jpeg: Data, actionId: String) async throws -> [OutfitPiece] {
        let prompt = """
        这是一张穿搭照片。只看衣服、鞋、包和配饰，不要描述、评价或推断人的长相、脸、身材、年龄和性别。
        把看得清的每一件单品列出来（最多 6 件，看不清的不要猜），返回 JSON：
        - hasClothes：照片里看不到衣物时为 false，pieces 返回空数组。
        - pieces：每件单品一项：
        \(GarmentRecognizer.fieldGuide)
        \(TasteSchema.guide)
        """
        let json = try await AIClient.json(name: "outfit", schema: schema,
                                           content: [AIClient.text(prompt), AIClient.image(jpeg)],
                                           actionId: actionId, maxTokens: 2400)
        guard let a = try? JSONDecoder().decode(Answer.self, from: json) else { throw RecognizeError.unreadable }
        #if DEBUG
        print("outfit_read pieces=\(a.pieces.count)")
        #endif
        guard a.hasClothes, !a.pieces.isEmpty else { throw RecognizeError.notClothing }
        return Array(a.pieces.prefix(6))
    }
}
