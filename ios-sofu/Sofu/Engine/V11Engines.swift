import Foundation

// 11（10.0 第三到第六批追加）：脏污值、缺件池、今日输入解析、冷启动模板。全部是纯函数，方便测试。

// MARK: - 脏污值

nonisolated enum DirtEngine {
    enum Layer: Sendable { case skin, mid, outer, none }

    static func text(_ i: Item) -> String { i.name + " " + (i.kind ?? "") + " " + i.tags.joined(separator: " ") }

    static func isThickKnit(_ i: Item) -> Bool {
        let t = text(i)
        guard t.contains("毛衣") || t.contains("针织") else { return false }
        return (i.warmth ?? 0) >= 4 || (i.thickness ?? "").contains("厚") || i.knit == "chunky" || t.contains("粗棒")
    }

    /// 贴身层 +40；中间层 +20；外套、裤子、裙子、厚毛衣 +10；鞋包配饰不计。
    static func layer(_ i: Item) -> Layer {
        switch i.slot {
        case .shoes, .bag, .acc: return .none
        case .outer, .bottom: return .outer
        case .top:
            if i.isOnePiece { return .skin }
            let t = text(i)
            if isThickKnit(i) { return .outer }
            if ["T恤", "t恤", "Tee", "打底", "背心", "吊带", "运动", "短袖", "卫衣"].contains(where: t.contains) { return .skin }
            if ["衬衫", "针织", "毛衣", "Polo", "POLO", "polo", "开衫", "雪纺"].contains(where: t.contains) { return .mid }
            return Layering.level(i) == .mid ? .mid : .skin
        }
    }

    static func base(_ l: Layer) -> Int {
        switch l {
        case .skin: 40
        case .mid: 20
        case .outer: 10
        case .none: 0
        }
    }

    static let sportWords = ["运动", "健身", "跑步", "户外", "徒步", "爬山", "骑行", "球"]
    static let acWords = ["空调", "办公室", "写字楼"]
    static let driveWords = ["开车", "自驾", "驾车"]

    /// 点“今天穿了”时每件加多少。text 是当天安排或今日输入那句话。
    static func settle(items: [Item], warmest: Int?, humidity: Int?, text: String) -> [String: Int] {
        let hot = (warmest ?? 0) > 28 || (humidity ?? 0) > 70
        let sport = sportWords.contains(where: text.contains)
        let half = acWords.contains(where: text.contains) && driveWords.contains(where: text.contains)
        var out: [String: Int] = [:]
        for i in items {
            // 只估算护理时机。环境不代表实际出汗，未知细类继续使用原分层。
            if let step = careStep(i, hot: hot, active: sport, sheltered: half) {
                out[i.id] = step
                continue
            }
            let l = layer(i)
            guard l != .none else { continue }
            var v = base(l)
            if l == .skin {
                if sport { out[i.id] = 100; continue }
                if hot { v += 30 }
            }
            if half { v = v / 2 }
            out[i.id] = v
        }
        return out
    }

    static func careStep(_ i: Item, hot: Bool, active: Bool, sheltered: Bool) -> Int? {
        guard i.slot != .shoes, i.slot != .bag else { return nil }
        let kind = i.unconfirmedAttributes?.contains("kind") == true ? nil : i.kind
        if ["袜子","内裤","运动衣","运动内衣","运动文胸"].contains(where:i.name.hasSuffix) { return 100 }
        if i.name.hasSuffix("文胸") { return hot || active ? 34 : 25 }
        if i.isUnderlayerOnly { return active ? 100 : hot ? 50 : 34 }
        let exposed = hot && !sheltered
        switch (i.slot, kind ?? "") {
        case (.bottom,"sweatpants"): return 100
        case (.top,"shirt"), (.top,"polo"): return active ? 100 : exposed ? 50 : 34
        case (.bottom,"jeans"): return active || exposed ? 25 : 10
        case (.top,"knit"), (.top,"sweater"), (.outer,"cardigan"), (.top,"cardigan"):
            let wool = i.materialText?.contains("羊") == true
            return active ? 25 : exposed ? 20 : wool || isThickKnit(i) ? 10 : 15
        case (.top,"hoodie"), (.outer,"zipHoodie"), (.bottom,"trousers"), (.bottom,"casualPants"),
             (.bottom,"shorts"), (.bottom,"skirt"), (.bottom,"miniSkirt"), (.bottom,"longSkirt"), (.top,"dress"):
            return active ? 50 : exposed ? 34 : 20
        default: return nil
        }
    }

    static func careHint(_ i: Item) -> String {
        let material = i.materialText ?? ""
        if i.slot == .outer || ["真丝","皮革","羊绒","羽绒"].contains(where:material.contains) { return "先通风，按洗标和实际状况护理" }
        if i.kind == "jeans" { return "小块污渍可先局部清洁，遵循洗标" }
        if ["knit","sweater","cardigan"].contains(i.kind ?? "") { return "针织先通风，按材质和洗标护理" }
        return "按穿着和环境估计，出汗或有污渍时及时按洗标处理"
    }

    /// 外套和毛衣 ≥70 出通风角标（仍可推荐）。
    static func needsAir(_ i: Item) -> Bool {
        guard (i.dirt ?? 0) >= 70, (i.dirt ?? 0) < 100 else { return false }
        return i.slot == .outer || text(i).contains("毛衣") || text(i).contains("针织")
    }

    static let airBadge = "💨 建议通风/晾晒"
}

// MARK: - 缺件池与百搭度

nonisolated enum GapPool {
    struct Candidate: Sendable, Hashable {
        let key: String
        let name: String
        let slot: Slot
        let color: String
        let colorName: String
        let tone: ColorTone
        let tags: [String]
        let formality: Int
        let temp: ClosedRange<Int>
        let lead: String
        let effect: String
    }

    struct Eval: Sendable {
        let cand: Candidate
        let sets: Int
        let ratio: Double
        let partners: [Item]
    }

    /// 两条都要满足：能配 ≥3 套，且能配上相关单品的 60% 以上。
    static func qualifies(sets: Int, ratio: Double) -> Bool { sets >= 3 && ratio >= 0.6 }

    static let jewelryLead = "💡 本周进阶建议：尝试加点小首饰换换风格吧。"

    /// 暖皮推金、冷皮推银，中性皮按衣橱冷暖。
    static func prefersGold(skin: String, wardrobe: [Item]) -> Bool {
        if skin == "warm" { return true }
        if skin == "cool" { return false }
        let warm = wardrobe.filter { $0.tone == .warm }.count
        let cool = wardrobe.filter { $0.tone == .cool }.count
        return warm > cool
    }

    static func candidates(male: Bool, skin: String, wardrobe: [Item]) -> [Candidate] {
        let gold = prefersGold(skin: skin, wardrobe: wardrobe)
        var list: [Candidate] = []
        list.append(gold
            ? Candidate(key: "neck", name: "金色极简细项链", slot: .acc, color: "#C9A45C", colorName: "金色", tone: .warm,
                        tags: ["jewelry", "gap:neck"], formality: 3, temp: -30...45, lead: jewelryLead,
                        effect: "加上它，能让普通的纯色穿搭立刻提升精致感。")
            : Candidate(key: "neck", name: "银色细项链", slot: .acc, color: "#C0C4C8", colorName: "银色", tone: .cool,
                        tags: ["jewelry", "gap:neck"], formality: 3, temp: -30...45, lead: jewelryLead,
                        effect: "加上它，能让普通的纯色穿搭立刻提升精致感。"))
        if !male {
            list.append(Candidate(key: "ear", name: "珍珠耳钉", slot: .acc, color: "#F1ECE2", colorName: "珍珠白", tone: .neutral,
                                  tags: ["jewelry", "gap:ear"], formality: 3, temp: -30...45, lead: jewelryLead,
                                  effect: "加上它，脸旁多一点柔和的光泽，整个人会更有精神。"))
        }
        list.append(Candidate(key: "light_inner", name: "白色高领打底", slot: .top, color: "#F4F2EE", colorName: "白色", tone: .neutral,
                              tags: ["base", "gap:light_inner"], formality: 3, temp: -5...18,
                              lead: "💡 本周进阶建议：试试一件浅色内搭。",
                              effect: "加上它，深色外套里多了一层亮色，整身会更有呼吸感。"))
        list.append(Candidate(key: "knit", name: "米色圆领针织", slot: .top, color: "#E6D8C3", colorName: "米色", tone: .warm,
                              tags: ["knit", "gap:knit"], formality: 3, temp: 5...20,
                              lead: "💡 本周进阶建议：添一件柔和的针织。",
                              effect: "加上它，通勤和周末都能穿得更柔和。"))
        list.append(Candidate(key: "outer", name: male ? "藏青色西装外套" : "卡其色风衣", slot: .outer,
                              color: male ? "#26324A" : "#C2A27C", colorName: male ? "藏青色" : "卡其色", tone: male ? .cool : .warm,
                              tags: ["gap:outer"], formality: 4, temp: 8...22,
                              lead: "💡 本周进阶建议：补一件能叠穿的外套。",
                              effect: "加上它，同样的上衣能穿出更利落的轮廓。"))
        list.append(Candidate(key: "shoes", name: "小白鞋", slot: .shoes, color: "#F5F5F2", colorName: "白色", tone: .neutral,
                              tags: ["sneakers", "gap:shoes"], formality: 2, temp: -10...35,
                              lead: "💡 本周进阶建议：补一双百搭鞋。",
                              effect: "加上它，从通勤到周末一双就能接住。"))
        return list
    }

    static func chroma(_ i: Item) -> Double {
        let lab = ColorScience.lab(hex: i.color)
        return (lab.a * lab.a + lab.b * lab.b).squareRoot()
    }
    static func lightness(_ i: Item) -> Double { ColorScience.lab(hex: i.color).l }

    static func isTop(_ i: Item) -> Bool { i.slot == .top }

    /// 衣橱里已有同类：这个品类不推。
    static func has(_ key: String, wardrobe: [Item]) -> Bool {
        switch key {
        case "neck": return wardrobe.contains { $0.slot == .acc && AccessoryMount.isNecklace($0) }
        case "ear": return wardrobe.contains { $0.slot == .acc && AccessoryMount.isEarrings($0) }
        case "light_inner":
            return wardrobe.contains { i in
                i.slot == .top && !i.isOnePiece && lightness(i) > 80 && chroma(i) < 15
                    && (ItemAttrs.resolve(i).neckline == "turtle" || i.name.contains("打底") || i.name.contains("高领"))
            }
        case "knit":
            return wardrobe.contains { i in
                i.slot == .top && (i.name.contains("针织") || i.name.contains("毛衣")) && lightness(i) > 65 && chroma(i) < 25
            }
        case "outer": return wardrobe.contains { $0.slot == .outer }
        case "shoes": return wardrobe.contains { $0.slot == .shoes && chroma($0) < 15 && $0.formality <= 4 }
        default: return false
        }
    }

    /// 新录入的单品满足了哪个品类。
    static func keysSatisfied(by item: Item) -> [String] {
        ["neck", "ear", "light_inner", "knit", "outer", "shoes"].filter { has($0, wardrobe: [item]) }
    }

    static func evaluate(_ c: Candidate, wardrobe: [Item]) -> Eval {
        let tops = wardrobe.filter(isTop)
        let bottoms = wardrobe.filter { $0.slot == .bottom }
        let shoes = wardrobe.filter { $0.slot == .shoes }
        func topSets(_ ps: [Item]) -> Int { ps.reduce(0) { $0 + ($1.isOnePiece ? 1 : max(1, bottoms.count)) } }
        var relevant: [Item] = []
        var partners: [Item] = []
        var sets = 0
        switch c.key {
        case "neck":
            relevant = tops
            partners = tops.filter { t in
                let n = ItemAttrs.resolve(t).neckline
                let open = n == "v" || n == "square" || n == "scoop"
                let plain = chroma(t) < 15 && !AccessoryMount.isComplexTop(t)
                return (open || plain) && !AccessoryMount.isComplexTop(t)
            }
            sets = topSets(partners)
        case "ear":
            relevant = tops
            partners = tops.filter { !AccessoryMount.isComplexTop($0) }
            sets = topSets(partners)
        case "light_inner":
            relevant = wardrobe.filter { $0.slot == .outer || ($0.slot == .top && Layering.level($0) == .mid) }
            partners = relevant.filter { lightness($0) < 65 }
            sets = partners.count * max(1, bottoms.count)
        case "knit":
            relevant = bottoms
            partners = bottoms.filter { chroma($0) < 25 }
            sets = partners.count * max(1, shoes.count)
        case "outer":
            relevant = tops
            partners = tops.filter { !$0.tags.contains("hoodie") && (Warmth.value($0) < 0.9) }
            sets = topSets(partners)
        case "shoes":
            relevant = bottoms
            partners = bottoms.filter { $0.formality <= 4 }
            sets = partners.count * max(1, tops.filter { !$0.isOnePiece }.count)
        default: break
        }
        let ratio = relevant.isEmpty ? 0 : Double(partners.count) / Double(relevant.count)
        return Eval(cand: c, sets: sets, ratio: ratio, partners: partners)
    }

    /// 缺件池：衣橱缺的、百搭门槛两条都过的、心愿单里没有的、没被暂缓的；最百搭的在前。
    static func pool(wardrobe: [Item], wishlist: [Item], snoozed: [String: String], today: String,
                     male: Bool, skin: String) -> [Eval] {
        candidates(male: male, skin: skin, wardrobe: wardrobe).compactMap { c in
            if has(c.key, wardrobe: wardrobe) { return nil }
            if wishlist.contains(where: { $0.tags.contains("gap:\(c.key)") || $0.name == c.name }) { return nil }
            if let until = snoozed[c.key], until > today { return nil }
            let e = evaluate(c, wardrobe: wardrobe)
            return qualifies(sets: e.sets, ratio: e.ratio) ? e : nil
        }
        .sorted { $0.sets != $1.sets ? $0.sets > $1.sets : $0.cand.key < $1.cand.key }
    }

    static func label(_ i: Item) -> String { i.name.contains(i.colorName) ? i.name : i.colorName + i.name }

    /// 任务九：首饰类候选（neck/ear）从配饰规则库挑一条缺件提示；规则上下文按搭档上衣推，不带场景。
    static func ruleEffect(_ e: Eval, week: String, skin: String?, male: Bool, rules: [AccessoryRule]) -> String? {
        guard let skin, e.cand.key == "neck" || e.cand.key == "ear" else { return nil }
        func suits(_ type: String) -> Bool {
            if type.contains("饰品") { return true }
            if e.cand.key == "neck" { return type.contains("项链") || type.hasSuffix("链") }
            return type.contains("耳")
        }
        let tops = e.partners.isEmpty ? [[Item]()] : e.partners.map { [$0] }
        for t in tops {
            let ctx = AccessoryRuleLibrary.context(items: t, scene: nil, skinTone: skin, gender: male ? "male" : nil)
            if let r = AccessoryRuleLibrary.matching(ctx, in: rules).first(where: { suits($0.suggestedType) && !$0.absenceTips.isEmpty }) {
                let text = r.absenceText(seed: week + e.cand.key)
                return text.isEmpty ? nil : text
            }
        }
        return nil
    }

    static func card(_ e: Eval, week: String, skin: String? = nil, male: Bool = false,
                     rules: [AccessoryRule] = AccessoryRuleLibrary.all) -> WeeklyCard {
        let ruleTip = ruleEffect(e, week: week, skin: skin, male: male, rules: rules)
            .map { AccessoryMount.sanitize($0, fallback: e.cand.effect) }
        let effect = ruleTip ?? e.cand.effect
        let names = Array(e.partners.prefix(3)).map(label)
        let list: String
        switch names.count {
        case 0: list = ""
        case 1: list = "【\(names[0])】"
        default: list = names.dropLast().map { "【\($0)】" }.joined(separator: "、") + "和【\(names.last!)】"
        }
        let why = "为什么推荐：它非常百搭，能搭配你衣橱里的\(list)。\(effect)"
        var card = WeeklyCard(week: week, category: e.cand.key, name: e.cand.name, lead: e.cand.lead,
                              why: AccessoryMount.sanitize(why, fallback: why), partners: names)
        card.tip = ruleTip
        return card
    }

    static func item(_ c: Candidate) -> Item {
        Item(id: "gap-\(c.key)-\(UUID().uuidString.prefix(6))", name: c.name, slot: c.slot, color: c.color, colorName: c.colorName,
             tone: c.tone, isAccent: false, style: [], tags: c.tags, formality: c.formality,
             minTemp: c.temp.lowerBound, maxTemp: c.temp.upperBound, owned: false, img: "symbol:\(c.slot.symbol)",
             source: "缺件建议", price: nil, line: "unisex")
    }

    /// 本周的周一（yyyy-MM-dd）。
    static func monday(_ date: Date) -> String {
        var cal = Calendar(identifier: .gregorian)
        cal.firstWeekday = 2
        let start = cal.dateInterval(of: .weekOfYear, for: date)?.start ?? date
        return DateKey.string(start)
    }
}

// MARK: - 今日输入解析（本地兜底）

nonisolated enum TodayParser {
    static let coldWords = ["好冷", "很冷", "怕冷", "太冷", "冷死", "降温", "冷"]
    static let hotWords = ["好热", "很热", "怕热", "太热", "热死", "闷热", "热"]
    static let relaxedExtra = ["随性", "慵懒", "随便", "休闲点"]
    static let sportWords = ["运动", "健身", "跑步"]

    static func styleGroup(_ t: String) -> String? {
        if t.contains("复古") { return "复古" }
        if t.contains("极简") || t.contains("简约") { return "极简" }
        return nil
    }

    static func tempShift(_ t: String) -> Int {
        if coldWords.contains(where: t.contains) { return -3 }
        if hotWords.contains(where: t.contains) { return 3 }
        return 0
    }

    static func local(_ text: String) -> TodayInput {
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        var occasion: Occasion = OccasionBook.recognise(t)?.occasion ?? .casual
        if sportWords.contains(where: t.contains) { occasion = .casual }
        // 场合词库把“逛街”归到聚会；今日输入里单纯逛街、购物按休闲走
        if occasion == .party, ["逛街", "购物", "商场"].contains(where: t.contains),
           !["聚会", "派对", "生日", "聚餐", "喝酒", "朋友"].contains(where: t.contains) { occasion = .casual }
        var intent = DayIntent.read(t)
        if intent == nil, relaxedExtra.contains(where: t.contains) { intent = .relaxed }
        return TodayInput(text: t, occasion: occasion, intent: intent, styleGroup: styleGroup(t),
                          tempShift: tempShift(t), byAI: false)
    }

    /// AI 返回的 JSON 套进 App 现有的场合和意图；读不出的部分用本地结果。
    static func merge(ai: [String: Any], text: String) -> TodayInput {
        var r = local(text)
        if let o = ai["occasion"] as? String, let occ = Occasion.allCases.first(where: { $0.rawValue == o }) { r.occasion = occ }
        if let s = ai["style"] as? String {
            if let i = DayIntent.allCases.first(where: { $0.rawValue == s }) { r.intent = i }
            else if s == "慵懒" || s == "随性" { r.intent = .relaxed }
            else if s == "复古" || s == "极简" { r.styleGroup = s }
        }
        if let g = ai["styleGroup"] as? String, g == "复古" || g == "极简" { r.styleGroup = g }
        if let shift = ai["temp"] as? String { r.tempShift = shift == "cold" ? -3 : shift == "hot" ? 3 : 0 }
        if sportWords.contains(where: text.contains) { r.occasion = .casual }
        r.byAI = true
        return r
    }

    static let schema: [String: Any] = [
        "type": "object",
        "additionalProperties": false,
        "required": ["occasion", "style", "styleGroup", "temp"],
        "properties": [
            "occasion": ["type": "string", "enum": Occasion.allCases.map(\.rawValue)] as [String: Any],
            "style": ["type": "string", "enum": DayIntent.allCases.map(\.rawValue) + ["无"]] as [String: Any],
            "styleGroup": ["type": "string", "enum": ["复古", "极简", "无"]] as [String: Any],
            "temp": ["type": "string", "enum": ["cold", "hot", "none"]] as [String: Any],
        ] as [String: Any],
    ]

    static func parseAI(_ text: String, actionId: String) async throws -> TodayInput {
        let prompt = """
        把用户今天的一句话解析成穿搭条件。只输出 JSON。
        occasion 从 \(Occasion.allCases.map(\.rawValue).joined(separator: "/")) 里选；运动、健身、跑步、周末、逛街、看展、空话都选“休闲”；开会、上班选“通勤”。
        style 从 \(DayIntent.allCases.map(\.rawValue).joined(separator: "/")) 里选，“慵懒”“随性”选“松弛”，读不出选“无”。
        styleGroup：提到复古选“复古”，提到极简或简约选“极简”，否则“无”。
        temp：说冷/怕冷选 cold，说热/怕热选 hot，否则 none。
        用户的话：\(text)
        """
        let json = try await AIClient.json(name: "today_input", schema: schema, content: [AIClient.text(prompt)],
                                           actionId: actionId, maxTokens: 120, temperature: 0)
        guard let obj = try? JSONSerialization.jsonObject(with: json) as? [String: Any] else { throw RecognizeError.unreadable }
        return merge(ai: obj, text: text)
    }
}

// MARK: - 冷启动模板

nonisolated enum ColdStart {
    struct Option: Sendable, Hashable, Identifiable {
        let id: String
        let name: String
        let slot: Slot
        let color: String
        let colorName: String
        let tone: ColorTone
        let tags: [String]
        let formality: Int
        let temp: ClosedRange<Int>
    }

    struct Cell: Sendable, Identifiable {
        let id: String
        let title: String
        let options: [Option]
    }

    static let cells: [Cell] = [
        Cell(id: "top1", title: "上装 1", options: [
            Option(id: "white_tee", name: "白色T恤", slot: .top, color: "#F5F5F2", colorName: "白色", tone: .neutral, tags: ["tee"], formality: 2, temp: 18...35),
            Option(id: "white_shirt", name: "白衬衫", slot: .top, color: "#F7F7F5", colorName: "白色", tone: .neutral, tags: ["shirt"], formality: 4, temp: 12...30),
            Option(id: "grey_knit", name: "灰色针织衫", slot: .top, color: "#9A9A98", colorName: "灰色", tone: .neutral, tags: ["knit"], formality: 3, temp: 5...20),
        ]),
        Cell(id: "top2", title: "上装 2", options: [
            Option(id: "black_tee", name: "黑色T恤", slot: .top, color: "#1E1E1E", colorName: "黑色", tone: .neutral, tags: ["tee"], formality: 2, temp: 18...35),
            Option(id: "blue_shirt", name: "浅蓝衬衫", slot: .top, color: "#B8CCE4", colorName: "浅蓝", tone: .cool, tags: ["shirt"], formality: 4, temp: 12...30),
            Option(id: "black_turtle", name: "黑色高领毛衣", slot: .top, color: "#202020", colorName: "黑色", tone: .neutral, tags: ["knit"], formality: 3, temp: -5...15),
        ]),
        Cell(id: "bottom1", title: "下装 1", options: [
            Option(id: "jeans", name: "蓝色牛仔裤", slot: .bottom, color: "#3D5A80", colorName: "蓝色", tone: .cool, tags: ["jeans"], formality: 2, temp: -5...30),
            Option(id: "black_jeans", name: "黑色直筒裤", slot: .bottom, color: "#1F1F1F", colorName: "黑色", tone: .neutral, tags: [], formality: 3, temp: -5...30),
        ]),
        Cell(id: "bottom2", title: "下装 2", options: [
            Option(id: "trousers", name: "黑色西裤", slot: .bottom, color: "#232323", colorName: "黑色", tone: .neutral, tags: ["trousers"], formality: 4, temp: 0...30),
            Option(id: "khaki", name: "卡其休闲裤", slot: .bottom, color: "#BFA882", colorName: "卡其", tone: .warm, tags: [], formality: 3, temp: 5...30),
            Option(id: "skirt", name: "黑色半身裙", slot: .bottom, color: "#222222", colorName: "黑色", tone: .neutral, tags: ["skirt"], formality: 3, temp: 12...32),
        ]),
        Cell(id: "outer", title: "外套", options: [
            Option(id: "trench", name: "卡其风衣", slot: .outer, color: "#C2A27C", colorName: "卡其", tone: .warm, tags: ["long"], formality: 4, temp: 8...20),
            Option(id: "blazer", name: "黑色西装外套", slot: .outer, color: "#1F1F22", colorName: "黑色", tone: .neutral, tags: ["blazer"], formality: 4, temp: 10...24),
            Option(id: "down", name: "黑色羽绒服", slot: .outer, color: "#1C1C1C", colorName: "黑色", tone: .neutral, tags: ["down"], formality: 2, temp: -20...8),
        ]),
        Cell(id: "shoes", title: "鞋", options: [
            Option(id: "sneakers", name: "小白鞋", slot: .shoes, color: "#F5F5F2", colorName: "白色", tone: .neutral, tags: ["sneakers"], formality: 2, temp: -10...35),
            Option(id: "loafers", name: "黑色乐福鞋", slot: .shoes, color: "#1A1A1A", colorName: "黑色", tone: .neutral, tags: ["leather"], formality: 4, temp: -5...32),
        ]),
    ]

    static func item(_ o: Option) -> Item {
        var i = Item(id: "tpl-\(o.id)-\(UUID().uuidString.prefix(6))", name: o.name, slot: o.slot, color: o.color, colorName: o.colorName,
                     tone: o.tone, isAccent: false, style: [], tags: o.tags, formality: o.formality,
                     minTemp: o.temp.lowerBound, maxTemp: o.temp.upperBound, owned: true, img: "symbol:\(o.slot.symbol)",
                     source: "模板添加", price: nil, line: "unisex")
        i.templateAdded = true
        if o.tags.contains("skirt"), !i.name.contains("裙") { i.name += "裙" }
        return i
    }

    /// 衣服（不算鞋包配饰）少于 5 件时出冷启动卡。
    static func needed(_ owned: [Item]) -> Bool {
        owned.filter { $0.slot == .top || $0.slot == .bottom || $0.slot == .outer }.count < 5
    }
}
