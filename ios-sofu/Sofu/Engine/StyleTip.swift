import Foundation

/// 任务六：独立穿搭技巧。数据在 Resources/style_tips.json，代码里不再写死技巧文案。
/// triggerConditions 之间是“且”；单个条件里用 “|” 表示“或”，例如 ["衬衫|T恤", "裤"]。
nonisolated struct StyleTip: Codable, Identifiable, Sendable, Hashable {
    var id: String
    var triggerConditions: [String]
    var actionTag: String       // TUCK_IN / CUFF / OPEN ...
    var visualLevel: String     // top / bottom / outer / shoes / bag / acc
    /// 12-12：文案里明确写了性别的技巧（如“三角身材男生看过来”）只给对应性别；为空不限。
    var gender: String?
    /// 12-12：场景限定的技巧（如色彩心理那批）只在这些场合出现，存 Occasion 的 rawValue；为空不限。
    var occasions: [String]?
    /// 任务九：同一技巧的多种说法；生成穿搭时按种子抽一条存进存档，之后不再变。
    var tipTexts: [String]
    /// 英文生图词：只在这条技巧被选中、手动生成试穿图时拼进提示词。
    var imagePromptModifier: String?
    /// 英文反向词：提示词末尾写成 “Avoid: …”（生图模型没有反向参数）。
    var avoidPrompt: String?

    /// 第一条说法（旧的单条字段）
    var tipText: String { tipTexts.first ?? "" }

    init(id: String, triggerConditions: [String], actionTag: String, visualLevel: String,
         tipTexts: [String], imagePromptModifier: String? = nil, avoidPrompt: String? = nil, gender: String? = nil,
         occasions: [String]? = nil) {
        self.id = id; self.triggerConditions = triggerConditions; self.actionTag = actionTag
        self.visualLevel = visualLevel; self.tipTexts = tipTexts; self.gender = gender; self.occasions = occasions
        self.imagePromptModifier = imagePromptModifier; self.avoidPrompt = avoidPrompt
    }

    init(id: String, triggerConditions: [String], actionTag: String, visualLevel: String, tipText: String) {
        self.init(id: id, triggerConditions: triggerConditions, actionTag: actionTag, visualLevel: visualLevel, tipTexts: [tipText])
    }

    private enum CodingKeys: String, CodingKey {
        case id, triggerConditions, actionTag, visualLevel, tipTexts, tipText, imagePromptModifier, avoidPrompt, gender, occasions
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        triggerConditions = try c.decodeIfPresent([String].self, forKey: .triggerConditions) ?? []
        actionTag = try c.decodeIfPresent(String.self, forKey: .actionTag) ?? ""
        visualLevel = try c.decodeIfPresent(String.self, forKey: .visualLevel) ?? ""
        var texts = (try c.decodeIfPresent([String].self, forKey: .tipTexts) ?? []).filter { !$0.isEmpty }
        if texts.isEmpty, let one = try c.decodeIfPresent(String.self, forKey: .tipText), !one.isEmpty { texts = [one] }
        tipTexts = texts
        gender = (try c.decodeIfPresent(String.self, forKey: .gender)).flatMap { $0.isEmpty ? nil : $0 }
        occasions = (try c.decodeIfPresent([String].self, forKey: .occasions))?.filter { !$0.isEmpty }
        if occasions?.isEmpty == true { occasions = nil }
        imagePromptModifier = (try c.decodeIfPresent(String.self, forKey: .imagePromptModifier)).flatMap { $0.isEmpty ? nil : $0 }
        avoidPrompt = (try c.decodeIfPresent(String.self, forKey: .avoidPrompt)).flatMap { $0.isEmpty ? nil : $0 }
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(id, forKey: .id)
        try c.encode(triggerConditions, forKey: .triggerConditions)
        try c.encode(actionTag, forKey: .actionTag)
        try c.encode(visualLevel, forKey: .visualLevel)
        try c.encode(tipTexts, forKey: .tipTexts)
        try c.encodeIfPresent(gender, forKey: .gender)
        try c.encodeIfPresent(occasions, forKey: .occasions)
        try c.encodeIfPresent(imagePromptModifier, forKey: .imagePromptModifier)
        try c.encodeIfPresent(avoidPrompt, forKey: .avoidPrompt)
    }

    /// 按种子确定性抽一条说法（同一种子永远同一条）
    func text(seed key: String) -> String {
        guard !tipTexts.isEmpty else { return "" }
        return tipTexts[StyleTipLibrary.seed(key + "#" + id) % tipTexts.count]
    }

    /// 动作标签的中文短名（今日小贴士标题用）
    var actionLabel: String { StyleTipLibrary.actionLabels[actionTag] ?? "穿搭检查点" }
}

nonisolated enum StyleTipLibrary {
    static let all: [StyleTip] = load(from: .main)

    static func load(from bundle: Bundle) -> [StyleTip] {
        guard let url = bundle.url(forResource: "style_tips", withExtension: "json"),
              let data = try? Data(contentsOf: url),
              let tips = try? JSONDecoder().decode([StyleTip].self, from: data) else { return [] }
        return tips
    }

    static let actionLabels: [String: String] = [
        "TUCK_IN": "衣摆塞一角", "HALF_TUCK": "下摆扎一半", "UNTUCKED": "下摆放出来",
        "LAYER_COLLAR": "领口露一指", "CUFF": "袖口卷一道", "FOLD_COLLAR": "脖子留白",
        "LONG_NECKLACE": "V领配长项链", "ROLL_HEM": "裤脚挽一折", "OPEN": "外套敞着穿",
        "COLOR_MATCH": "鞋跟下装同色", "SHORTEN_STRAP": "包带短一截", "SCARF_ON_BAG": "丝巾系在包上",
        "UNBUTTON_TOP": "衬衫扣到第二颗", "GAP_SKIN": "裙摆靴筒留空", "LAYER_OUTER": "加一件外搭",
        "LIGHT_INNER": "深外浅内", "SHOW_HEM": "露一点下摆", "MID_SOCK": "乐福配中筒袜",
        "SHOW_BELT": "皮带露出来", "MIDDLE_BUTTON": "开衫扣中间", "WHITE_SHOES": "牛仔配白鞋",
        "TEXTURE_MIX": "软硬面料对撞", "PLAIN_BOTTOM": "下装选纯色", "SOFTEN_SHOES": "西装配乐福",
        "LOOSE_SCARF": "围巾松绕一圈", "HIGH_WAIST": "短上衣配高腰", "SHOW_LEGS": "长外套配短下装",
        "PROPORTION": "一松一紧",
        "FIT_BALANCE_TRIANGLE": "三角身材平衡", "FIT_BALANCE_PEAR": "梨形身材平衡", "FIT_BALANCE_H": "H型廓形",
        "LAYER_SANDWICH": "三明治叠穿", "ILLUSION_SHERMAN": "内深外浅", "ILLUSION_MULLER_LYER": "V领拉颈线",
        "COLOR_RULE_3": "颜色不超过3种", "FABRIC_QUALITY": "面料先行",
        "VISUAL_BALANCE_SHOULDER": "肩膀平衡", "ACCESSORY_LIMIT_3": "配饰不超过3件",
        "COLOR_PSYCHOLOGY_BLACK": "黑色显气场", "COLOR_PSYCHOLOGY_GREEN": "绿色显放松",
        "COLOR_PSYCHOLOGY_CHARCOAL": "炭灰显专业", "COLOR_PSYCHOLOGY_RED": "酒红提气色",
        "VEST_SLIMMING_RULES": "马甲显瘦", "VEST_LAYER_COAT": "大衣叠马甲", "VEST_BLAZER_STYLE": "西装叠马甲",
        "VEST_DENIM_RETRO": "马甲复古风", "VEST_RELAXED_LAYER": "马甲松弛感", "VEST_ACADEMIC_STYLE": "马甲学院风",
        "SWEATSHIRT_TAILORED": "卫衣配西装裤", "SWEATSHIRT_DENIM": "卫衣配牛仔裤", "SWEATSHIRT_SKIRT": "卫衣配半身裙",
        "SWEATSHIRT_LONG_COAT": "卫衣叠大衣", "SWEATSHIRT_LEATHER": "卫衣配皮夹克", "SWEATSHIRT_SHIRT_LAYER": "卫衣叠衬衫",
        "SWEATSHIRT_ADVANCED_RULES": "卫衣高级感", "SWEATSHIRT_SHOE_MATCH": "卫衣选鞋",
        "RETRO_SPORTY_STYLE": "复古运动风", "MINIMAL_CITYBOY_TUCK": "极简塞衣角", "LEATHER_SHOES_CASUAL_MIX": "阔腿裤配皮鞋",
        "ACCENT_COLOR_POP": "亮色点睛", "MULTI_LAYER_CITYBOY": "Cityboy叠穿",
    ]

    /// 单品的可匹配文本：名称、标签等原文，加上由字段派生的属性词（宽松、高领、外套、鞋……）。
    static func words(_ i: Item) -> String {
        var t = [ItemAttrs.text(i), i.tags.joined(separator: " ")]
        switch i.slot {
        case .top: t.append(i.isOnePiece ? "连衣裙 裙" : "上衣")
        case .bottom: t.append("下装")
        case .outer: t.append("外套")
        case .shoes: t.append("鞋")
        case .bag: t.append("包")
        case .acc: t.append("配饰")
        }
        switch i.fit {
        case "loose": t.append("宽松")
        case "slim": t.append("修身")
        default: break
        }
        if i.fitExtreme == "oversize" { t.append("宽松 Oversize") }
        switch i.neckline {
        case "turtle": t.append("高领")
        case "v": t.append("V领")
        case "square": t.append("方领")
        case "collar": t.append("衬衫领")
        case "scoop": t.append("U领")
        default: break
        }
        return t.joined(separator: " ")
    }

    static func conditionHolds(_ cond: String, in texts: [String]) -> Bool {
        let alts = cond.split(separator: "|").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        guard !alts.isEmpty else { return true }
        return alts.contains { a in texts.contains { $0.contains(a) } }
    }

    /// 性别限定：male 只给男士、female 只给女士；male 为 nil（未知）时不限。
    static func visible(_ tip: StyleTip, male: Bool?) -> Bool {
        guard let male, let g = tip.gender else { return true }
        if g == "male" { return male }
        if g == "female" { return !male }
        return true
    }

    /// 场景限定：设了 occasions 的技巧只在对应场合出现；没传场合（nil）时不出现这批。
    static func occasionOK(_ tip: StyleTip, occasion: Occasion?) -> Bool {
        guard let list = tip.occasions, !list.isEmpty else { return true }
        guard let occasion else { return false }
        return list.contains(occasion.rawValue)
    }

    /// 12-13：用户真实的身形（只来自亲手填的三围）。传 nil 表示不按身形过滤（旧调用、测试）。
    nonisolated struct Body: Sendable {
        var shape: String?
        var bust: Int?
        var hips: Int?
        var male: Bool
        init(shape: String?, bust: Int?, hips: Int?, male: Bool) {
            self.shape = shape; self.bust = bust; self.hips = hips; self.male = male
        }
        init(_ c: SixContext, male: Bool) { self.init(shape: c.shape, bust: c.bust, hips: c.hips, male: male) }
    }

    /// 12-13：文案直接写了“你是三角身材 / 梨形身材 / H型身材”的技巧，只给身形真对得上的人；
    /// 没量三围或对不上一律不出，免得对人乱贴身材标签。
    static func bodyOK(_ tip: StyleTip, body: Body?) -> Bool {
        guard let body else { return true }
        switch tip.actionTag {
        case "FIT_BALANCE_PEAR": return body.shape == "pear"
        case "FIT_BALANCE_H": return body.shape == "straight"
        case "FIT_BALANCE_TRIANGLE":
            guard body.male, body.shape != nil, let b = body.bust, let h = body.hips else { return false }
            return b - h >= 6
        default: return true
        }
    }

    /// 所有条件都成立的技巧，条件越多（越具体）越靠前。
    static func matching(_ items: [Item], in tips: [StyleTip] = all, male: Bool? = nil, occasion: Occasion? = nil, body: Body? = nil) -> [StyleTip] {
        let texts = items.map(words)
        return tips.filter { tip in
            visible(tip, male: male) && occasionOK(tip, occasion: occasion) && bodyOK(tip, body: body)
                && !tip.triggerConditions.isEmpty && tip.triggerConditions.allSatisfy { conditionHolds($0, in: texts) }
        }
        .sorted { $0.triggerConditions.count > $1.triggerConditions.count }
    }

    /// 稳定的字符串种子（hashValue 每次启动会变，不能用）
    static func seed(_ s: String) -> Int {
        s.unicodeScalars.reduce(0) { ($0 &* 31 &+ Int($1.value)) & 0x7FFF_FFFF }
    }

    /// 给一套穿搭挑一条技巧：在最具体的那一档里按种子确定性地选，同一天同一套结果不变。
    /// prefer：优先的动作标签（如臂身比偏短时的 CUFF），对得上就先在这些里挑。
    static func pick(for items: [Item], seed key: String, prefer: String? = nil, in tips: [StyleTip] = all, male: Bool? = nil, occasion: Occasion? = nil, body: Body? = nil) -> StyleTip? {
        var m = matching(items, in: tips, male: male, occasion: occasion, body: body)
        if let prefer {
            let preferred = m.filter { $0.actionTag == prefer }
            if !preferred.isEmpty { m = preferred }
        }
        guard let top = m.first?.triggerConditions.count else { return nil }
        let best = m.filter { $0.triggerConditions.count == top }
        return best[seed(key) % best.count]
    }
}
