import Foundation

/// 风格互搭等级（用户 12-13 互搭表，存放在 Resources/style_mix.json，id 已归一：
/// cityboy→japanese_cityboy、mori→japanese_mori、british→british_classic）。
/// 口径：纯风格 100、安全互搭 90、有主次 80；表里没列的组合按有主次 80；
/// 不建议互搭直接过滤（0）；正式度 4、7 跨两段时取更好的等级，
/// 但任一段判不建议仍过滤；多个辅风格/搭档时取最好等级（由调用方取 max）。
nonisolated struct StyleMix: Codable, Sendable {
    struct Band: Codable, Sendable {
        let safePairs: [[String]]
        let mixedPairs: [[String]]
        let avoidPairs: [[String]]

        enum CodingKeys: String, CodingKey {
            case safePairs = "safe_pairs"
            case mixedPairs = "mixed_pairs"
            case avoidPairs = "avoid_pairs"
        }

        func contains(_ pairs: [[String]], _ a: String, _ b: String) -> Bool {
            pairs.contains { ($0.first == a && $0.last == b) || ($0.first == b && $0.last == a) }
        }
    }

    let bands: [String: Band]

    enum Level: String, Sendable {
        case pure, safe, mixed, avoid
        var score: Int {
            switch self {
            case .pure: return 100
            case .safe: return 90
            case .mixed: return 80
            case .avoid: return 0
            }
        }
    }

    /// 正式度落在哪些分段内：4 同属 1-4 与 4-7，7 同属 4-7 与 7-10。
    static func bandNames(forFormality f: Int) -> [String] {
        var out: [String] = []
        if (1...4).contains(f) { out.append("formality_1_4") }
        if (4...7).contains(f) { out.append("formality_4_7") }
        if (7...10).contains(f) { out.append("formality_7_10") }
        return out
    }

    /// 两个风格在正式度 f 下的互搭等级（顺序无关）。
    func grade(_ a: String, _ b: String, formality f: Int) -> Level {
        if a == b { return .pure }
        var sawSafe = false
        for name in Self.bandNames(forFormality: f) {
            guard let band = bands[name] else { continue }
            if band.contains(band.avoidPairs, a, b) { return .avoid }
            if band.contains(band.safePairs, a, b) { sawSafe = true }
        }
        return sawSafe ? .safe : .mixed
    }

    /// 从 App 内置 style_mix.json 加载；加载失败返回空表（grade 全按表外 80 分处理）。
    static func loadBundled() -> StyleMix {
        guard let url = Bundle.main.url(forResource: "style_mix", withExtension: "json"),
              let data = try? Data(contentsOf: url),
              let decoded = try? JSONDecoder().decode(StyleMix.self, from: data)
        else { return StyleMix(bands: [:]) }
        return decoded
    }
}
