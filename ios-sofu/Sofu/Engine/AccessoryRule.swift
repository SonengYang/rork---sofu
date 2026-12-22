import Foundation

/// 任务六：独立配饰规则。数据在 Resources/accessory_rules.json。
/// triggerCondition 的所有键都要成立；值里用 “|” 表示“或”。priorityLevel 越大越优先。
nonisolated struct AccessoryRule: Codable, Identifiable, Sendable, Hashable {
    var id: String
    var triggerCondition: [String: String]   // 如 ["neckline": "高领", "scene": "通勤"]
    var suggestedType: String                 // 如 "长吊坠项链"
    var priorityLevel: Int
    /// 缺件提示的多种说法（只进缺件池/每周卡，不上每日卡片）
    var absenceTips: [String]
    /// 英文生图词：只在衣橱里真有、并且已配上这件配饰时才拼进试穿提示词。
    var imagePromptModifier: String?

    var absenceTip: String { absenceTips.first ?? "" }

    init(id: String, triggerCondition: [String: String], suggestedType: String, priorityLevel: Int,
         absenceTips: [String], imagePromptModifier: String? = nil) {
        self.id = id; self.triggerCondition = triggerCondition; self.suggestedType = suggestedType
        self.priorityLevel = priorityLevel; self.absenceTips = absenceTips; self.imagePromptModifier = imagePromptModifier
    }

    private enum CodingKeys: String, CodingKey {
        case id, triggerCondition, suggestedType, priorityLevel, absenceTips, absenceTip, imagePromptModifier
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        triggerCondition = try c.decodeIfPresent([String: String].self, forKey: .triggerCondition) ?? [:]
        suggestedType = try c.decodeIfPresent(String.self, forKey: .suggestedType) ?? ""
        priorityLevel = try c.decodeIfPresent(Int.self, forKey: .priorityLevel) ?? 0
        var tips = (try c.decodeIfPresent([String].self, forKey: .absenceTips) ?? []).filter { !$0.isEmpty }
        if tips.isEmpty, let one = try c.decodeIfPresent(String.self, forKey: .absenceTip), !one.isEmpty { tips = [one] }
        absenceTips = tips
        imagePromptModifier = (try c.decodeIfPresent(String.self, forKey: .imagePromptModifier)).flatMap { $0.isEmpty ? nil : $0 }
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(id, forKey: .id)
        try c.encode(triggerCondition, forKey: .triggerCondition)
        try c.encode(suggestedType, forKey: .suggestedType)
        try c.encode(priorityLevel, forKey: .priorityLevel)
        try c.encode(absenceTips, forKey: .absenceTips)
        try c.encodeIfPresent(imagePromptModifier, forKey: .imagePromptModifier)
    }

    func absenceText(seed key: String) -> String {
        guard !absenceTips.isEmpty else { return "" }
        return absenceTips[StyleTipLibrary.seed(key + "#" + id) % absenceTips.count]
    }
}

nonisolated enum AccessoryRuleLibrary {
    static let all: [AccessoryRule] = load(from: .main)

    static func load(from bundle: Bundle) -> [AccessoryRule] {
        guard let url = bundle.url(forResource: "accessory_rules", withExtension: "json"),
              let data = try? Data(contentsOf: url),
              let rules = try? JSONDecoder().decode([AccessoryRule].self, from: data) else { return [] }
        return rules
    }

    /// 由一套主件和当天条件推出规则匹配用的上下文。
    static func context(items: [Item], scene: String?, style: String? = nil,
                        skinTone: String? = nil, gender: String? = nil) -> [String: String] {
        var c: [String: String] = [:]
        if let s = scene, !s.isEmpty { c["scene"] = s }
        if let s = style, !s.isEmpty { c["style"] = s }
        switch skinTone {
        case "warm": c["skin"] = "暖皮"
        case "cool": c["skin"] = "冷皮"
        default: c["skin"] = "中性皮"
        }
        c["gender"] = gender == "male" ? "男" : "女"
        guard let top = items.first(where: { $0.slot == .top }) else { return c }
        let t = ItemAttrs.text(top) + " " + top.tags.joined(separator: " ")
        switch top.neckline {
        case "v": c["neckline"] = "V领"
        case "square": c["neckline"] = "方领"
        case "scoop": c["neckline"] = "U领"
        case "turtle": c["neckline"] = "高领"
        case "collar": c["neckline"] = "衬衫领"
        case "crew": c["neckline"] = "圆领"
        default:
            if t.contains("高领") { c["neckline"] = "高领" }
            else if t.contains("V领") || t.contains("v领") { c["neckline"] = "V领" }
            else if t.contains("方领") { c["neckline"] = "方领" }
            else if t.contains("U领") || t.contains("大圆领") { c["neckline"] = "U领" }
        }
        let busy = ["印花", "碎花", "荷叶边", "刺绣", "亮片"]
        c["pattern"] = busy.contains(where: t.contains) ? "印花" : "纯色"
        if ["牛仔", "粗棒", "粗针", "皮衣", "粗花呢", "工装"].contains(where: t.contains) { c["fabric"] = "粗犷" }
        else if ["丝", "缎"].contains(where: t.contains) { c["fabric"] = "丝缎" }
        return c
    }

    static func holds(_ rule: AccessoryRule, _ ctx: [String: String]) -> Bool {
        rule.triggerCondition.allSatisfy { key, value in
            guard let v = ctx[key] else { return false }
            return value.split(separator: "|").contains { $0.trimmingCharacters(in: .whitespaces) == v }
        }
    }

    /// 命中的规则，优先级从高到低；同级按 id 排，结果稳定。
    static func matching(_ ctx: [String: String], in rules: [AccessoryRule] = all) -> [AccessoryRule] {
        rules.filter { !$0.triggerCondition.isEmpty && holds($0, ctx) }
            .sorted { $0.priorityLevel != $1.priorityLevel ? $0.priorityLevel > $1.priorityLevel : $0.id < $1.id }
    }
}
