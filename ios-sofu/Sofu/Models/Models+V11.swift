import Foundation

/// 11：配饰与细节卡。生成时写进这套穿搭的存档，之后只读不重算。
nonisolated struct AccPack: Codable, Sendable, Hashable {
    /// 决策流挂上的配饰（不含锚点绑定的皮带、领带、礼帽）
    var accIds: [String] = []
    /// 场景文案（有配饰时显示）
    var line: String?
    /// 💡 配饰建议：金属/帽镜
    var note: String?
    /// 💡 穿搭细节：袜类
    var sock: String?
    /// 【穿搭技巧】锚点贴士第一句
    var technique: String?
    /// 任务六：技巧来自技巧库时记下 id 和动作标签（留给冲突引擎用）；来自锚点贴士时为 nil。
    var techniqueId: String?
    var techniqueTag: String?
    /// 疲劳、敏感期、温度等提示
    var hints: [String] = []
    /// 无专属锚点兜底的如实文案（AI 理由前强制保留）
    var relaxNote: String?
    /// 点了【不需要】
    var hidden: Bool?
    /// 计负反馈用的场景（Occasion.rawValue）
    var scene: String?
    /// 减法留白提示（任务二）：命中大面积印花 / 运动场景 / 极简风格时显示，此时 accIds 必为空。
    var blankLine: String?
    /// 任务九：技巧库条目的英文生图修饰词（只在技巧来自技巧库时有）
    var techniquePrompt: String?
    var techniqueAvoid: String?
    /// 任务九：已配配饰 id → 规则库英文生图修饰词
    var accPrompts: [String: String]?
    /// 12-13：🚇 出行考量（通勤方式/时长/户外/湿度/雨天）
    var travel: String?
    /// 12-13 五改：降级保底说明（生成时写死，如“今天天气特殊，为你推荐了基础保暖款。”）
    var degradeNote: String?
    /// 12-13 五改：裤子/鞋平替标注，如“用你的【黑色西裤】平替了锚点里的【阔腿裤】。”
    var subs: [String]?

    init() {}

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        accIds = try c.decodeIfPresent([String].self, forKey: .accIds) ?? []
        line = try c.decodeIfPresent(String.self, forKey: .line)
        note = try c.decodeIfPresent(String.self, forKey: .note)
        sock = try c.decodeIfPresent(String.self, forKey: .sock)
        technique = try c.decodeIfPresent(String.self, forKey: .technique)
        techniqueId = try c.decodeIfPresent(String.self, forKey: .techniqueId)
        techniqueTag = try c.decodeIfPresent(String.self, forKey: .techniqueTag)
        hints = try c.decodeIfPresent([String].self, forKey: .hints) ?? []
        relaxNote = try c.decodeIfPresent(String.self, forKey: .relaxNote)
        hidden = try c.decodeIfPresent(Bool.self, forKey: .hidden)
        scene = try c.decodeIfPresent(String.self, forKey: .scene)
        blankLine = try c.decodeIfPresent(String.self, forKey: .blankLine)
        techniquePrompt = try c.decodeIfPresent(String.self, forKey: .techniquePrompt)
        techniqueAvoid = try c.decodeIfPresent(String.self, forKey: .techniqueAvoid)
        accPrompts = try c.decodeIfPresent([String: String].self, forKey: .accPrompts)
        travel = try c.decodeIfPresent(String.self, forKey: .travel)
        degradeNote = try c.decodeIfPresent(String.self, forKey: .degradeNote)
        subs = try c.decodeIfPresent([String].self, forKey: .subs)
    }

    var showsAccCard: Bool { !accIds.isEmpty && hidden != true }
}

/// 今日输入框解析结果
nonisolated struct TodayInput: Codable, Sendable, Hashable {
    var text: String
    var occasion: Occasion
    var intent: DayIntent?
    var styleGroup: String?      // 复古 / 极简（走明日同一套风格过滤）
    var tempShift: Int = 0       // 冷 -3 / 热 +3
    var byAI: Bool = false

    init(text: String, occasion: Occasion, intent: DayIntent?, styleGroup: String?, tempShift: Int, byAI: Bool) {
        self.text = text; self.occasion = occasion; self.intent = intent
        self.styleGroup = styleGroup; self.tempShift = tempShift; self.byAI = byAI
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        text = try c.decodeIfPresent(String.self, forKey: .text) ?? ""
        occasion = (try? c.decodeIfPresent(Occasion.self, forKey: .occasion)) ?? .casual
        intent = try? c.decodeIfPresent(DayIntent.self, forKey: .intent)
        styleGroup = try c.decodeIfPresent(String.self, forKey: .styleGroup)
        tempShift = try c.decodeIfPresent(Int.self, forKey: .tempShift) ?? 0
        byAI = try c.decodeIfPresent(Bool.self, forKey: .byAI) ?? false
    }
}

/// 每周灵感卡（一周内容不变）
nonisolated struct WeeklyCard: Codable, Sendable, Hashable {
    var week: String             // 该周周一 yyyy-MM-dd
    var category: String         // 缺件池品类键
    var name: String             // 金色极简细项链
    var lead: String             // 💡 本周进阶建议：…
    var why: String              // 为什么推荐：…
    var partners: [String] = []  // 衣橱里能搭的真实单品名（≤3）
    var state: String?           // wish / snoozed
    var collapsed: Bool?
    /// 任务九：配饰规则库的缺件提示（只在首饰类候选命中规则时有）
    var tip: String?

    init(week: String, category: String, name: String, lead: String, why: String, partners: [String]) {
        self.week = week; self.category = category; self.name = name
        self.lead = lead; self.why = why; self.partners = partners
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        week = try c.decodeIfPresent(String.self, forKey: .week) ?? ""
        category = try c.decodeIfPresent(String.self, forKey: .category) ?? ""
        name = try c.decodeIfPresent(String.self, forKey: .name) ?? ""
        lead = try c.decodeIfPresent(String.self, forKey: .lead) ?? ""
        why = try c.decodeIfPresent(String.self, forKey: .why) ?? ""
        partners = try c.decodeIfPresent([String].self, forKey: .partners) ?? []
        state = try c.decodeIfPresent(String.self, forKey: .state)
        collapsed = try c.decodeIfPresent(Bool.self, forKey: .collapsed)
        tip = try c.decodeIfPresent(String.self, forKey: .tip)
    }
}

/// 11 的本地状态，随 AppState 备份（经期除外，见 PeriodStore）。
nonisolated struct V11State: Codable, Sendable, Hashable {
    /// 场景(Occasion.rawValue) -> 点【不需要】的次数
    var accDeclines: [String: Int] = [:]
    /// 日期 -> 整套重来次数（≥3 记为疲劳）
    var fatigue: [String: Int] = [:]
    /// 日期 -> 今天不想穿的单品
    var skipped: [String: [String]] = [:]
    /// 缺件池（品类键），每周重算
    var gapPool: [String] = []
    var gapPoolWeek: String?
    /// 品类键 -> 到这天之前不推
    var snoozed: [String: String] = [:]
    var weekly: WeeklyCard?
    /// 日期 -> 今日输入
    var todayInput: [String: TodayInput] = [:]
    /// 日期 -> (单品 -> 这次加上的脏污值)，撤销“今天穿了”用
    var dirtAdded: [String: [String: Int]] = [:]
    /// 任务六：单品 -> “今天不想穿”累计次数（同一天只计一次）
    var skipCount: [String: Int] = [:]

    init() {}

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        accDeclines = try c.decodeIfPresent([String: Int].self, forKey: .accDeclines) ?? [:]
        fatigue = try c.decodeIfPresent([String: Int].self, forKey: .fatigue) ?? [:]
        skipped = try c.decodeIfPresent([String: [String]].self, forKey: .skipped) ?? [:]
        gapPool = try c.decodeIfPresent([String].self, forKey: .gapPool) ?? []
        gapPoolWeek = try c.decodeIfPresent(String.self, forKey: .gapPoolWeek)
        snoozed = try c.decodeIfPresent([String: String].self, forKey: .snoozed) ?? [:]
        weekly = try? c.decodeIfPresent(WeeklyCard.self, forKey: .weekly)
        todayInput = (try? c.decodeIfPresent([String: TodayInput].self, forKey: .todayInput)) ?? [:]
        dirtAdded = try c.decodeIfPresent([String: [String: Int]].self, forKey: .dirtAdded) ?? [:]
        skipCount = (try? c.decodeIfPresent([String: Int].self, forKey: .skipCount)) ?? [:]
    }
}

/// 经期只存在这台手机的 UserDefaults：不进 AppState，所以不备份、不发给 AI。
nonisolated enum PeriodStore {
    static let startKey = "sofu.period.start"
    static let cycleKey = "sofu.period.cycle"

    static var start: String? {
        get { UserDefaults.standard.string(forKey: startKey) }
        set { UserDefaults.standard.set(newValue, forKey: startKey) }
    }
    static var cycle: Int {
        get { let v = UserDefaults.standard.integer(forKey: cycleKey); return v >= 20 && v <= 45 ? v : 28 }
        set { UserDefaults.standard.set(newValue, forKey: cycleKey) }
    }
    static func clear() {
        UserDefaults.standard.removeObject(forKey: startKey)
        UserDefaults.standard.removeObject(forKey: cycleKey)
    }

    /// 经期前 5 天到经期第 5 天算敏感期。
    static func sensitive(on date: String, start: String?, cycle: Int) -> Bool {
        guard let start, let d = days(from: start, to: date), cycle >= 20 else { return false }
        let m = ((d % cycle) + cycle) % cycle
        return m <= 4 || m >= cycle - 5
    }

    static func sensitive(on date: String) -> Bool { sensitive(on: date, start: start, cycle: cycle) }

    static func days(from a: String, to b: String) -> Int? {
        let f = DateFormatter()
        f.calendar = Calendar(identifier: .gregorian)
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM-dd"
        guard let x = f.date(from: a), let y = f.date(from: b) else { return nil }
        return Calendar(identifier: .gregorian).dateComponents([.day], from: x, to: y).day
    }
}

extension Profile {
    /// Read-only evidence for this snapshot. No persistence or photo freshness claims.
    struct Effective {
        let faceShape: String?
        let manualFace: Bool
        let undertone: String?
        let observedHair: String?
        let selectedStyle: String?
        let observedBody: String?
        let bust: Int?
        let waist: Int?
        let hips: Int?
    }

    private func known(_ raw: String?) -> String? {
        guard let value = raw?.trimmingCharacters(in: .whitespacesAndNewlines),
              !["", "未知", "不确定", "unknown", "unsure"].contains(value.lowercased()) else { return nil }
        return value
    }

    var effective: Effective {
        let manual = known(faceShapeManual)
        // Legacy skin defaults to neutral even in the absence of observations.
        let tones = ["warm", "cool", "neutral"]
        let hasTone = tones.contains(skinTone ?? "") || tones.contains(portraitInfo?.undertone ?? "")
        return Effective(
            faceShape: known(faceShapeResolved) ?? known(portraitInfo?.faceShape),
            manualFace: manual != nil,
            undertone: hasTone ? skin : nil,
            observedHair: known(portraitInfo?.hair),
            selectedStyle: known(styleChoice),
            observedBody: known(portraitInfo?.body),
            bust: measured.contains("bust") && bust > 0 ? bust : nil,
            waist: measured.contains("waist") && waist > 0 ? waist : nil,
            hips: measured.contains("hips") && hips > 0 ? hips : nil
        )
    }

    /// 冷皮 / 暖皮 / 中性皮：用户点选优先，其次画像，老数据“不确定”按中性。
    nonisolated var skin: String {
        if let s = skinTone, s == "warm" || s == "cool" || s == "neutral" { return s }
        if let u = portraitInfo?.undertone, u == "warm" || u == "cool" { return u }
        return "neutral"
    }

    /// A chosen cut is a goal, not a description of the current hair.
    var directionHair: String {
        if let observed = effective.observedHair { return observed }
        let legacy = [known(hairLength), known(hairTexture)].compactMap { $0 }
        return legacy.isEmpty ? "未填" : legacy.joined(separator: "、")
    }

    /// Advice only. Never write corrections into the source-photo observation.
    var directionPortrait: String {
        let facts = effective
        var fields: [String] = []
        if let face = facts.faceShape { fields.append("脸型" + face) }
        if let body = facts.observedBody { fields.append("身形" + body) }
        fields.append("肤色冷暖 " + (facts.undertone ?? "不确定"))
        return fields.joined(separator: "；")
    }

    /// 手选脸型优先，照片分析其次。
    var faceShapeResolved: String? { faceShapeManual ?? portraitInfo?.faceShape }
    var isRoundFace: Bool { (faceShapeResolved ?? "").contains("圆") }
}
