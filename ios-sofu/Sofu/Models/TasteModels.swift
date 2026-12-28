import Foundation

/// Taste coordinates of one garment. Scalars run -1…1.
nonisolated struct ItemTaste: Codable, Sendable, Hashable {
    var silhouette: Double   // fitted … oversized
    var formality: Double    // casual … formal
    var ornament: Double     // plain … decorated
    var energy: Double       // soft … strong
    var color: String        // achromatic / earth / soft / bright
    var texture: String      // refined / natural / worn / tech
    var culture: String      // western / eastasian / chinese / street
    var era: String          // classic / contemporary / vintage / y2k
}

extension ItemTaste {
    nonisolated init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        silhouette = try c.decodeIfPresent(Double.self, forKey: .silhouette) ?? 0
        formality = try c.decodeIfPresent(Double.self, forKey: .formality) ?? 0
        ornament = try c.decodeIfPresent(Double.self, forKey: .ornament) ?? 0
        energy = try c.decodeIfPresent(Double.self, forKey: .energy) ?? 0
        color = try c.decodeIfPresent(String.self, forKey: .color) ?? ""
        texture = try c.decodeIfPresent(String.self, forKey: .texture) ?? ""
        culture = try c.decodeIfPresent(String.self, forKey: .culture) ?? ""
        era = try c.decodeIfPresent(String.self, forKey: .era) ?? ""
    }
}

/// The user's taste, learned on this phone only. Never shown as a label.
nonisolated struct TasteProfile: Codable, Sendable, Hashable {
    var scalars: [String: Double] = [:]
    var cats: [String: [String: Double]] = [:]
    var signals: Double = 0
}

extension TasteProfile {
    nonisolated init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        scalars = try c.decodeIfPresent([String: Double].self, forKey: .scalars) ?? [:]
        cats = try c.decodeIfPresent([String: [String: Double]].self, forKey: .cats) ?? [:]
        signals = try c.decodeIfPresent(Double.self, forKey: .signals) ?? 0
    }
}

/// "不需要" / "不是我的风格" on a direction; 2 within 30 days silences it.
nonisolated struct Rejection: Codable, Sendable, Hashable {
    var date: String
    var direction: String
}

nonisolated struct GuidanceEvent: Codable, Sendable, Hashable {
    var date: String
    var kind: String        // technique / gap
    var key: String
    var outcome: String     // shown / accepted / declined
}

nonisolated struct FinishingTip: Codable, Sendable, Hashable, Identifiable {
    var kind: String        // makeup / hair / beard / acc
    var text: String
    var id: String { kind + text }

    var label: String {
        switch kind {
        case "makeup": "妆"
        case "hair": "发型"
        case "beard": "胡子"
        default: "配饰"
        }
    }
}

/// The final pick for one day + occasion (AI curator or rules).
nonisolated struct Curation: Codable, Sendable, Hashable {
    var ids: [String] {
        didSet { if ids != oldValue { stylingScore = nil } }
    }
    var stylingScore: Double? = nil
    var reason: String
    var finishing: [FinishingTip]
    var byAI: Bool
    /// 7.9: the look that takes one small step past how the user usually dresses.
    var isStep: Bool? = nil
    /// 8.0: what is not ordinary about this look.
    var highlight: String? = nil
    /// 8.0: a specific word of recognition; empty when nothing deserves it.
    var praise: String? = nil
    /// 8.1: how it is put on, from the skin out.
    var wear: String? = nil
    /// 8.3: the reference the stylist translated (magazine, blogger, art movement) and the move it borrowed.
    var reference: String? = nil
    /// 9.0: the colour scheme and the art principle fused in ("配色 … · 艺术 …").
    var fusion: String? = nil
    /// 9.0: the inspiration anchor this look was mapped from, and its six-dimension total.
    var anchorId: String? = nil
    var anchorStyle: String? = nil
    var sixTotal: Double? = nil
    /// 10.0: 配饰缺件建议，生成时写死。
    var gapAdvice: String? = nil
    var styleRelaxed: Bool? = nil
    /// 11: 配饰与细节卡
    var pack: AccPack? = nil
}

nonisolated struct SizeAdvice: Codable, Sendable, Hashable {
    var size: String
    var confidence: String  // high / medium / reference
    var reason: String
    var between: String?
    var note: String?

    var confidenceLabel: String {
        switch confidence {
        case "high": "把握 高"
        case "medium": "把握 中"
        default: "仅供参考"
        }
    }
}

/// What the user actually bought and how it fit. Personal, on this phone only.
nonisolated struct SizeRecord: Codable, Sendable, Hashable, Identifiable {
    var id: String
    var brandId: String?
    var brandName: String
    var category: String    // top / shirt / suit / dress / bottom / shoes
    var line: String        // women / men
    var size: String
    var feeling: String     // small / fit / large
    var date: String

    var feelingLabel: String {
        switch feeling {
        case "small": "偏小"
        case "large": "偏大"
        default: "合身"
        }
    }
}
