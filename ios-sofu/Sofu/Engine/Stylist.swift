import Foundation

/// Occasion dictionary: keyword recognition with formality and taboos.
nonisolated enum OccasionBook {
    static let rules: [OccasionRule] = [
        OccasionRule(occasion: .wedding, formality: 4, taboos: ["allwhite", "sneakers", "stiletto"],
                     tabooLabels: ["不碰全白", "不穿运动鞋", "草坪不踩细高跟"],
                     keywords: ["婚礼", "婚宴", "喜酒", "结婚", "伴娘", "伴郎", "订婚", "新娘", "新郎"]),
        OccasionRule(occasion: .business, formality: 5, taboos: ["shorts", "hoodie", "sneakers"],
                     tabooLabels: ["不穿短裤", "不穿卫衣", "不穿运动鞋"],
                     keywords: ["正装", "商务", "晚宴", "年会", "答辩", "典礼", "颁奖", "酒会"]),
        OccasionRule(occasion: .client, formality: 4, taboos: ["shorts", "hoodie"],
                     tabooLabels: ["不穿短裤", "不穿卫衣"],
                     keywords: ["客户", "谈判", "提案", "甲方", "汇报", "签约", "路演", "投资人", "领导"]),
        OccasionRule(occasion: .interview, formality: 4,
                     taboos: ["shorts", "hoodie", "sneakers", "ripped", "slippers", "sweatpants"],
                     tabooLabels: ["不穿破洞", "不穿运动裤", "不穿拖鞋", "不穿短裤", "不穿卫衣"],
                     keywords: ["面试", "复试", "终面", "求职", "应聘"]),
        OccasionRule(occasion: .date, formality: 3, taboos: [], tabooLabels: [],
                     keywords: ["约会", "相亲", "纪念日", "看电影", "见面", "表白", "情人节"]),
        OccasionRule(occasion: .party, formality: 3, taboos: [], tabooLabels: [],
                     keywords: ["聚会", "朋友", "聚餐", "生日", "派对", "吃饭", "看展", "逛街", "喝酒", "火锅", "同学"]),
        OccasionRule(occasion: .commute, formality: 3, taboos: [], tabooLabels: [],
                     keywords: ["上班", "通勤", "办公室", "开会", "公司", "加班", "工作", "出差"]),
        OccasionRule(occasion: .casual, formality: 2, taboos: [], tabooLabels: [],
                     keywords: ["休闲", "周末", "在家", "遛弯", "散步", "上课", "旅行", "旅游", "运动", "爬山", "宅"]),
    ]

    static func rule(_ occasion: Occasion) -> OccasionRule {
        rules.first { $0.occasion == occasion } ?? rules[rules.count - 1]
    }

    /// 8.2: how much garment value (价位档) the occasion welcomes, 1 平价 … 4 奢侈.
    /// A small reference only; looking good always comes first.
    static func valueTarget(_ occasion: Occasion) -> Int {
        switch occasion {
        case .date, .wedding, .business, .client, .interview: return 3
        case .party, .commute, .casual: return 2
        }
    }

    /// One line for the stylist: what value tier fits the occasion.
    static func valueLine(_ occasion: Occasion) -> String {
        switch occasion {
        case .date: "约会可以放心用轻奢、奢侈档的单品撑气氛"
        case .wedding, .business, .client, .interview: "这种场合用轻奢、奢侈档的单品更压得住"
        case .party, .commute, .casual: "中档就很好，衣橱里有轻奢、奢侈的单品想用也可以"
        }
    }

    /// Returns the recognised rule, or nil when nothing matched (falls back to 通勤).
    static func recognise(_ text: String) -> OccasionRule? {
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty else { return nil }
        return rules.first { rule in rule.keywords.contains { t.contains($0) } }
    }

    static func readback(_ rule: OccasionRule) -> String {
        var parts = ["识别到「\(rule.occasion.rawValue)」", "正式度 \(rule.formality)/5"]
        if let first = rule.tabooLabels.first { parts.append(first) }
        return parts.joined(separator: " · ")
    }

    static let fallbackLine = "我先按日常配，你随时改"
}

enum LuckyColor {
    /// Index = day of year mod 7.
    static let names = ["驼色", "雾蓝", "奶白", "酒红", "橄榄绿", "炭灰", "松石绿"]

    nonisolated static func of(_ date: Date) -> String {
        let day = Calendar.current.ordinality(of: .day, in: .year, for: date) ?? 1
        return names[day % names.count]
    }
}

struct Recommendation: Hashable {
    var itemIds: [String]
    var score: Double
}

/// Weighted, deterministic outfit recommendation.
struct Stylist {
    let items: [Item]
    let logs: [WearLog]
    let city: City
    let date: Date
    /// Learned taste; nil when personalization is off.
    var taste: TasteProfile? = nil
    /// Body numbers and undertone for the proportion and skin dimensions.
    var profile: Profile? = nil
    /// 8.2: design-language preference and the chosen art styles.
    var design: DesignLanguage.Profile? = nil
    var designChosen: [String] = []

    // MARK: Wear stats

    nonisolated static func wearCounts(logs: [WearLog], until date: Date = DateKey.tomorrow) -> [String: Int] {
        let cal = Calendar.current
        let start = cal.date(byAdding: .day, value: -30, to: date) ?? date
        var counts: [String: Int] = [:]
        for log in logs {
            guard let d = DateKey.date(log.date), d > start, d <= date else { continue }
            for id in log.itemIds { counts[id, default: 0] += 1 }
        }
        return counts
    }

    // MARK: Item kinds the rules look for

    nonisolated static func isBelt(_ i: Item) -> Bool { i.accKind == .belt }
    nonisolated static func isTie(_ i: Item) -> Bool { i.accKind == .tie }
    nonisolated static func isSkirt(_ i: Item) -> Bool { i.isOnePiece || i.name.contains("裙") }
    nonisolated static func isLeatherShoe(_ i: Item) -> Bool {
        i.slot == .shoes && ["皮鞋", "乐福", "牛津", "德比", "靴", "布洛克", "孟克"].contains { i.name.contains($0) }
    }
    nonisolated static func isShirt(_ i: Item) -> Bool {
        i.slot == .top && (i.name.contains("衬衫") || i.name.contains("衬衣")) && !i.name.lowercased().contains("polo")
    }

    // MARK: Layering (8.1)

    private nonisolated static func text(_ i: Item) -> String {
        [i.name, i.kind ?? "", i.collar ?? "", i.styleName ?? ""].joined(separator: " ")
    }
    nonisolated static func isPolo(_ i: Item) -> Bool {
        i.slot == .top && text(i).lowercased().contains("polo")
    }
    nonisolated static func isTurtleneck(_ i: Item) -> Bool { i.slot == .top && text(i).contains("高领") }
    nonisolated static func isHooded(_ i: Item) -> Bool { i.slot == .top && (text(i).contains("连帽") || text(i).contains("帽衫")) }
    nonisolated static func isCardigan(_ i: Item) -> Bool { i.slot == .top && text(i).contains("开衫") }
    nonisolated static func isKnitVest(_ i: Item) -> Bool {
        i.slot == .top && (text(i).contains("马甲") || (text(i).contains("背心") && text(i).contains("针织")))
    }
    nonisolated static func isTee(_ i: Item) -> Bool {
        i.slot == .top && !isShirt(i) && !isPolo(i) && ["T恤", "T 恤", "t恤", "短袖"].contains { text(i).contains($0) }
    }
    nonisolated static func isCami(_ i: Item) -> Bool {
        i.slot == .top && !isKnitVest(i) && ["吊带", "背心"].contains { text(i).contains($0) }
    }

    /// 8.3 (rewritten): one principle instead of a list of banned pairs. Where a top sits is decided by how it
    /// is made, the way every editor dresses: thin, close, collared pieces (tee, cami, shirt, polo, thin
    /// turtleneck) sit next to the skin; knits and sweatshirts (sweater, cardigan, knit vest, hoodie, fleece)
    /// sit over them. So a polo goes under a crew-neck sweater or a hoodie with its collar out, and a sweater
    /// can never end up under a polo: the order is computed from the pieces, never chosen.
    nonisolated static func isKnitLayer(_ i: Item) -> Bool {
        guard i.slot == .top, !i.isOnePiece else { return false }
        let t = text(i)
        // A heavy knitted polo counts as a knit; a plain polo is a skin layer.
        if isPolo(i) { return Warmth.isThick(i) }
        if isTurtleneck(i) && !Warmth.isThick(i) && !["毛衣", "粗针"].contains(where: t.contains) { return false }
        return ["毛衣", "针织", "开衫", "卫衣", "马甲", "套头", "摇粒绒", "帽衫"].contains { t.contains($0) }
    }

    /// 0 = next to the skin, 1 = knit layer over it.
    nonisolated static func layerPosition(_ i: Item) -> Int { isKnitLayer(i) ? 1 : 0 }

    /// A piece that can be worn open or has no sleeves, so a second piece of the same layer shows beneath it.
    nonisolated static func opensOver(_ i: Item) -> Bool { isShirt(i) || isCardigan(i) || isKnitVest(i) }

    /// A skin-layer piece, and a knit worn over one.
    nonisolated static func isLayerBase(_ i: Item) -> Bool { i.slot == .top && !i.isOnePiece && layerPosition(i) == 0 }
    nonisolated static func isLayerOver(_ i: Item) -> Bool { i.slot == .top && !i.isOnePiece && layerPosition(i) == 1 }

    /// Whether `base` can be worn under `over` the way people actually dress.
    nonisolated static func canLayer(base: Item, over: Item) -> Bool {
        guard base.id != over.id, base.slot == .top, over.slot == .top, !base.isOnePiece, !over.isOnePiece else { return false }
        let pb = layerPosition(base), po = layerPosition(over)
        if pb > po { return false }   // never a knit under a shirt, a polo or a tee
        if pb < po { return true }    // any skin piece under any knit: polo, shirt, tee, turtleneck in a sweater or hoodie
        if pb == 0 {
            // Two skin pieces: only an open shirt over something collarless (tee, cami, thin turtleneck).
            return isShirt(over) && !isShirt(base) && !isPolo(base)
        }
        // Two knits: the outer one opens or has no sleeves (cardigan, knit vest) and only one is thick.
        guard opensOver(over), !opensOver(base) || isCardigan(over) && isKnitVest(base) else { return false }
        return !(Warmth.isThick(base) && Warmth.isThick(over))
    }

    /// Two tops that cannot be worn together in either order.
    nonisolated static func badTopPair(_ a: Item, _ b: Item) -> Bool {
        !(canLayer(base: a, over: b) || canLayer(base: b, over: a))
    }

    // MARK: Filters

    func passesHardFilter(_ item: Item, rule: OccasionRule) -> Bool {
        guard item.inRecPool, item.userDisliked != true else { return false }
        let floor = rule.formality >= 4 ? rule.formality - 1 : rule.formality - 2
        if item.formality < floor { return false }
        // No season or per-item temperature limits: anything can be layered (a summer dress under a
        // cardigan and a coat). The whole outfit's warmth decides. Only the extremes stay out.
        if !city.isUnknown {
            switch item.slot {
            case .outer:
                if city.coldest >= 18 && Warmth.value(item) >= 1.1 { return false }
            case .shoes:
                if city.coldest <= 8 && (item.name.contains("凉鞋") || item.name.contains("拖鞋")) { return false }
            default:
                break
            }
        }
        if item.tags.contains(where: { rule.taboos.contains($0) }) { return false }
        // Only when the wardrobe has a skirt: short skirts stay out of formal occasions.
        if rule.formality >= 4, Self.isSkirt(item), item.tags.contains("short") { return false }
        // Only when the wardrobe has a tie: ties only for formal occasions.
        if Self.isTie(item), rule.formality < 4 { return false }
        return true
    }

    func candidates(_ slot: Slot, rule: OccasionRule) -> [Item] {
        items.filter { $0.slot == slot && passesHardFilter($0, rule: rule) }
    }

    /// Tops and bottoms are worn indoors too: judge them by the daytime average. The rest by the cold end.
    func slotTemp(_ item: Item) -> Int {
        switch item.slot {
        case .top, .bottom: city.daytime
        default: city.feelsLike
        }
    }

    var needsOuter: Bool { !city.isUnknown && city.coldest < 16 }

    private var tasteWeight: Double {
        guard let taste else { return 0 }
        return 20 * TasteEngine.confidence(taste)
    }

    // MARK: Six-dimension scorer

    func makeScorer(_ rule: OccasionRule) -> OutfitScorer {
        // Wear counts and recency still use logs. Only opted-in co-wear is style evidence.
        // A day's rejected signatures stay in rank(excluding:), never in pair preferences.
        let learnedLogs = taste == nil ? [] : logs
        let fb = ScoringContext.feedback(logs: learnedLogs, rejected: [], date: date)
        var ctx = ScoringContext(rule: rule, profile: profile, taste: taste,
                                 feedbackCount: learnedLogs.count,
                                 pairWorn: fb.worn, pairRejected: fb.rejected, daysSinceWorn: fb.since,
                                 wardrobe: items.filter(\.owned))
        ctx.design = design
        ctx.designChosen = designChosen
        return OutfitScorer(ctx)
    }

    /// The six-dimension breakdown shown to the user.
    func breakdown(_ outfit: [Item], occasion: Occasion) -> OutfitScore {
        makeScorer(OccasionBook.rule(occasion)).score(outfit)
    }

    // MARK: Scoring

    /// Six-dimension total (0–100) plus the day's small extras and streaks. nil = hard constraint hit.
    /// Weather is a gate, not a score: too cold or too hot is vetoed; it only ranks in the fallback pass.
    func score(_ outfit: [Item], rule: OccasionRule, scorer: OutfitScorer, lucky: String, recent: [[String]],
               strictWarmth: Bool = true) -> Double? {
        guard !outfit.isEmpty else { return 0 }
        let six = scorer.score(outfit)
        if six.veto != nil { return nil }
        if strictWarmth, Warmth.veto(outfit, city: city) != nil { return nil }

        // Fallback pass only (nothing in the wardrobe passes the gate): the closest warmth wins.
        var weatherScore = 0.0
        if !strictWarmth && !city.isUnknown {
            var weather = Warmth.match(outfit, city: city)
            if needsOuter && !outfit.contains(where: { $0.slot == .outer }) { weather *= 0.5 }
            weatherScore = 30 * weather
        }

        // Lucky colour: a small tie-breaker only.
        let luckyScore = outfit.contains { $0.colorName == lucky } ? 2.0 : 0

        // Rules that only exist when the wardrobe has the piece.
        var rules = 0.0
        if let belt = outfit.first(where: Self.isBelt), let shoe = outfit.first(where: Self.isLeatherShoe),
           Insights.colourDistance(belt.color, shoe.color) > 90 {
            rules -= rule.formality >= 4 ? 10 : 5
        }
        if outfit.contains(where: Self.isTie) {
            if !outfit.contains(where: Self.isShirt) { rules -= 15 }
            let clothes = outfit.filter { $0.slot != .acc && $0.slot != .bag }
            if clothes.contains(where: { $0.formality < 4 }) { rules -= 8 }
        }

        // Worn the two days before → third day in a row: down-weight, never forbid.
        var streakPenalty = 0.0
        if recent.count >= 2 {
            for it in outfit where recent[0].contains(it.id) && recent[1].contains(it.id) { streakPenalty += 8 }
        }

        // Outfits that land on an editor's formula look put-together, not picked at random.
        let formulaScore = 14 * (OutfitFormulas.best(outfit, among: activeFormulas(rule))?.score ?? 0)

        return six.total + weatherScore + luckyScore + rules + formulaScore - streakPenalty
    }

    func activeFormulas(_ rule: OccasionRule) -> [OutfitFormula] {
        OutfitFormulas.active(formality: rule.formality, cold: city.isUnknown ? nil : city.coldest)
    }

    /// Checks an outfit someone else put together (the AI stylist). Since 8.1 there is no
    /// one-piece-per-slot template: any layers the body can physically wear (Layering), plus the
    /// occasion's hard rules and the warmth gate. Returns its score, nil when it fails.
    func validate(_ outfit: [Item], occasion: Occasion) -> Double? {
        let rule = OccasionBook.rule(occasion)
        guard outfit.allSatisfy({ passesHardFilter($0, rule: rule) }) else { return nil }
        if let why = Layering.problem(outfit) {
            #if DEBUG
            print("validate_layering \(why)")
            #endif
            return nil
        }
        if !outfit.contains(where: { $0.slot == .shoes }) && !candidates(.shoes, rule: rule).isEmpty { return nil }
        if needsOuter && !outfit.contains(where: { $0.slot == .outer }) && !candidates(.outer, rule: rule).isEmpty { return nil }
        let accs = outfit.filter { $0.slot == .acc }
        for a in accs where !accessoryFits(a, outfit: outfit, rule: rule) { return nil }
        return score(outfit, rule: rule, scorer: makeScorer(rule), lucky: LuckyColor.of(date), recent: [])
    }

    // MARK: Accessories

    /// Whether an accessory kind belongs in this outfit today.
    func accessoryFits(_ acc: Item, outfit: [Item], rule: OccasionRule) -> Bool {
        switch acc.accKind {
        case .scarf: return city.coldest <= 10
        case .belt: return outfit.contains { $0.slot == .bottom } || outfit.contains(where: \.isOnePiece)
        case .watch: return true
        case .tie: return rule.formality >= 4 && outfit.contains(where: Self.isShirt)
        case .jewelry: return [.date, .party, .wedding].contains(rule.occasion) || rule.formality >= 4
        case .hat: return rule.formality <= 3
        case .glasses: return rule.formality <= 3 && city.sky.contains("晴")
        case nil: return rule.formality <= 3
        }
    }

    /// Adds at most one accessory per kind (three in all) when it fits the day and does not hurt the score.
    func dressAccessories(_ outfit: [Item], score base: Double, accs: [Item], rule: OccasionRule,
                          scorer: OutfitScorer, lucky: String, recent: [[String]],
                          strictWarmth: Bool = true) -> (items: [Item], score: Double) {
        var current = outfit
        var s = base
        let order: [AccKind?] = [.tie, .belt, .scarf, .watch, .jewelry, .hat, .glasses, nil]
        for kind in order {
            guard current.filter({ $0.slot == .acc }).count < 3 else { break }
            var best: (Item, Double)?
            for acc in accs where acc.accKind == kind && accessoryFits(acc, outfit: current, rule: rule) {
                guard let with = score(current + [acc], rule: rule, scorer: scorer, lucky: lucky, recent: recent,
                                       strictWarmth: strictWarmth) else { continue }
                // Weather-led pieces (scarf, belt) may cost a little; the rest must not lower the score.
                let slack = (kind == .scarf || kind == .belt || kind == .tie) ? 1.5 : 0.0
                if with >= s - slack, with > (best?.1 ?? -.infinity) { best = (acc, with) }
            }
            if let best { current.append(best.0); s = best.1 }
        }
        return (current, s)
    }

    /// Per-item score used to prune each slot before combining.
    private func single(_ item: Item, rule: OccasionRule, counts: [String: Int]) -> Double {
        var s = 0.0
        let d = abs(Double(item.formality - rule.formality))
        s += 25 * (d <= 0.5 ? 1 : max(0, 1 - (d - 0.5) / 3))
        s += 15 * (1 - Double(min(counts[item.id] ?? 0, 12)) / 12)
        if let taste { s += tasteWeight * TasteEngine.match(taste, TasteEngine.tag(item)) }
        return s
    }

    private func pruned(_ list: [Item], rule: OccasionRule, counts: [String: Int], keep: Int) -> [Item] {
        guard list.count > keep else { return list }
        let scored: [(item: Item, score: Double)] = list.map { item in
            (item: item, score: single(item, rule: rule, counts: counts))
        }
        let sorted = scored.sorted { a, b in
            if a.score != b.score { return a.score > b.score }
            return a.item.id < b.item.id
        }
        var kept = sorted.prefix(keep).map { $0.item }
        // Keep the warmest and the lightest pieces too, so layering can reach the day's warmth either way.
        if !city.isUnknown {
            let rest = sorted.dropFirst(keep).map { $0.item }.sorted { Warmth.value($0) > Warmth.value($1) }
            for extra in rest.prefix(2) + rest.suffix(1) where !kept.contains(where: { $0.id == extra.id }) {
                kept.append(extra)
            }
        }
        return kept
    }

    /// What the AI stylist sees of one slot: everything when the slot is small, otherwise at most `keep`
    /// pieces, so a 980-piece wardrobe never becomes a prompt of a thousand lines. `prefer` (neglected,
    /// favourite, pieces like today's references, pieces in the best rule outfits) goes in first, then one
    /// of each colour so colour harmony has room, then the best by fit, plus the warmest and lightest.
    func shortlist(_ slot: Slot, rule: OccasionRule, counts: [String: Int], keep: Int, prefer: Set<String>) -> [Item] {
        let list = candidates(slot, rule: rule)
        guard list.count > keep else { return list }
        let sorted = list.map { (item: $0, score: single($0, rule: rule, counts: counts)) }
            .sorted { a, b in a.score != b.score ? a.score > b.score : a.item.id < b.item.id }
            .map(\.item)
        var kept: [Item] = []
        var ids = Set<String>()
        func add(_ item: Item) { if kept.count < keep, ids.insert(item.id).inserted { kept.append(item) } }
        for item in sorted where prefer.contains(item.id) && kept.count < keep * 3 / 5 { add(item) }
        var colours = Set(kept.map(\.colorName))
        for item in sorted where !colours.contains(item.colorName) { colours.insert(item.colorName); add(item) }
        for item in sorted { add(item) }
        if !city.isUnknown {
            let byWarmth = list.sorted { Warmth.value($0) > Warmth.value($1) }
            for extra in byWarmth.prefix(2) + byWarmth.suffix(1) where ids.insert(extra.id).inserted { kept.append(extra) }
        }
        return kept
    }

    static func signature(_ ids: [String], items: [String: Item]) -> [String] {
        ids.filter { items[$0]?.slot != .acc }.sorted()
    }

    /// Top outfits for the day, best first. `excluding` holds signatures marked "不是我的风格".
    func rank(_ occasion: Occasion, limit: Int = 1, excluding: [[String]] = []) -> [Recommendation] {
        let rule = OccasionBook.rule(occasion)
        let lucky = LuckyColor.of(date)
        let counts = Self.wearCounts(logs: logs, until: date)
        let cal = Calendar.current
        let recent: [[String]] = (1...2).map { back in
            let d = cal.date(byAdding: .day, value: -back, to: date) ?? date
            let key = DateKey.string(d)
            return logs.filter { $0.date == key }.flatMap(\.itemIds)
        }

        // A large wardrobe must not explode the search (98 pieces once froze the app at launch):
        // each slot is pruned first, layered variants are capped, and the bag is added afterwards
        // like the accessories instead of multiplying every combination.
        let tops = pruned(candidates(.top, rule: rule), rule: rule, counts: counts, keep: 7)
        let bottoms = pruned(candidates(.bottom, rule: rule), rule: rule, counts: counts, keep: 6)
        // 8.1: layered variants — a collared piece under a knit first (its collar shows), then the rest.
        var layered: [[Item]] = []
        for t in tops where !t.isOnePiece {
            for o in tops where Self.canLayer(base: t, over: o) { layered.append([t, o]) }
        }
        layered.sort { a, b in
            let ca = Self.isShirt(a[0]) || Self.isPolo(a[0]) || Self.isTurtleneck(a[0])
            let cb = Self.isShirt(b[0]) || Self.isPolo(b[0]) || Self.isTurtleneck(b[0])
            return ca && !cb
        }
        let topVariants: [[Item]] = tops.map { [$0] } + Array(layered.prefix(8))
        let outerList = pruned(candidates(.outer, rule: rule), rule: rule, counts: counts, keep: 4)
        let outers: [Item?] = needsOuter && !outerList.isEmpty ? outerList.map { $0 } : [nil] + outerList.map { $0 }
        let shoes = pruned(candidates(.shoes, rule: rule), rule: rule, counts: counts, keep: 4)
        // 不背包也要成立：包只是一个加分项，不是必需品。
        let bagList = pruned(candidates(.bag, rule: rule), rule: rule, counts: counts, keep: 4)
        let accs = candidates(.acc, rule: rule)
        let excluded = Set(excluding.map { $0.joined(separator: "|") })
        let scorer = makeScorer(rule)

        var strict = true
        var results: [Recommendation] = []
        for pass in 0..<2 {
        if pass == 1 {
            // Nothing in the wardrobe is warm (or light) enough: fall back to the closest fit.
            guard results.isEmpty, !city.isUnknown else { break }
            strict = false
        }
        for variant in topVariants {
            let top = variant[0]
            let bottomChoices: [Item?] = top.isOnePiece ? [nil] : bottoms.map { $0 }
            for bottom in bottomChoices {
                if !top.isOnePiece && bottom == nil { continue }
                for outer in outers {
                    for shoe in (shoes.isEmpty ? [nil] : shoes.map { Optional($0) }) {
                        var outfit = variant
                        if let bottom { outfit.append(bottom) }
                        if let outer { outfit.append(outer) }
                        if let shoe { outfit.append(shoe) }
                        let sig = outfit.map(\.id).sorted().joined(separator: "|")
                        if excluded.contains(sig) { continue }
                        // Hard constraints first: a vetoed outfit is dropped, never just down-weighted.
                        guard let s = score(outfit, rule: rule, scorer: scorer, lucky: lucky, recent: recent,
                                            strictWarmth: strict) else { continue }
                        results.append(Recommendation(itemIds: outfit.map(\.id), score: s))
                    }
                }
            }
        }
        }
        // Deterministic order: score, then ids.
        let order: (Recommendation, Recommendation) -> Bool = { a, b in
            abs(a.score - b.score) > 0.0001 ? a.score > b.score : a.itemIds.joined() < b.itemIds.joined()
        }
        results.sort(by: order)
        // Bag and accessories for the leading outfits only (keeps it fast), then re-rank.
        guard !accs.isEmpty || !bagList.isEmpty else { return Array(results.prefix(limit)) }
        let byId = Dictionary(items.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        var dressed: [Recommendation] = results.prefix(max(limit * 6, 30)).map { rec in
            var base = rec.itemIds.compactMap { byId[$0] }
            var s = rec.score
            var bestBag: (Item, Double)?
            for bag in bagList {
                guard let with = score(base + [bag], rule: rule, scorer: scorer, lucky: lucky, recent: recent,
                                       strictWarmth: strict) else { continue }
                if with > s, with > (bestBag?.1 ?? -.infinity) { bestBag = (bag, with) }
            }
            if let bestBag { base.append(bestBag.0); s = bestBag.1 }
            let d = accs.isEmpty ? (items: base, score: s)
                : dressAccessories(base, score: s, accs: accs, rule: rule, scorer: scorer, lucky: lucky,
                                   recent: recent, strictWarmth: strict)
            return Recommendation(itemIds: d.items.map(\.id), score: d.score)
        }
        dressed.sort(by: order)
        return Array(dressed.prefix(limit))
    }

    /// The single main recommendation for the day.
    func recommend(_ occasion: Occasion, excluding: [[String]] = []) -> Recommendation {
        rank(occasion, limit: 1, excluding: excluding).first ?? Recommendation(itemIds: [], score: 0)
    }
}
