import Foundation

/// Gentle guidance: mirror the user first, then one technique a day, then (rarely) a missing piece.
/// Never comments on looks; never pushes a direction the user turned down twice in 30 days.
enum GapAdvisor {
    enum Stage { case mirror, technique, gap, off }

    static func daysSinceFirstUse(_ state: AppState, today: Date = .now) -> Int {
        guard let first = state.firstUse.flatMap(DateKey.date) else { return 0 }
        return max(0, Calendar.current.dateComponents([.day], from: first, to: today).day ?? 0)
    }

    static func stage(_ state: AppState, today: Date = .now) -> Stage {
        if state.noGuidance { return .off }
        let d = daysSinceFirstUse(state, today: today)
        if d < 14 { return .mirror }
        if d < 42 { return .technique }
        return .gap
    }

    static func silenced(_ direction: String, rejections: [Rejection], times: Int = 2, today: Date = .now) -> Bool {
        let start = Calendar.current.date(byAdding: .day, value: -30, to: today) ?? today
        let n = rejections.filter { r in
            r.direction == direction && (DateKey.date(r.date).map { $0 >= start } ?? false)
        }.count
        return n >= times
    }

    // MARK: Techniques (14 days on)

    struct Technique: Identifiable, Hashable {
        let id: String
        let text: String
    }

    static func technique(for outfit: [Item], state: AppState, date: Date) -> Technique? {
        guard stage(state, today: date) != .mirror, stage(state, today: date) != .off, !outfit.isEmpty else { return nil }
        let key = DateKey.string(date)
        if state.guidanceLog.contains(where: { $0.date == key && $0.kind == "technique" && $0.outcome == "declined" }) { return nil }
        let top = outfit.first { $0.slot == .top }
        let bottom = outfit.first { $0.slot == .bottom }
        let outer = outfit.first { $0.slot == .outer }
        let shoe = outfit.first { $0.slot == .shoes }
        let bag = outfit.first { $0.slot == .bag }
        var list: [Technique] = []
        if let top, bottom != nil, !top.isOnePiece, !top.tags.contains("hoodie"), outer?.formality ?? 0 < 5 {
            list.append(Technique(id: "tuck", text: "上衣前摆塞进裤腰三分之一，腰线清楚，整身更利落。"))
        }
        if outer != nil || outfit.contains(where: Stylist.isShirt) {
            list.append(Technique(id: "cuff", text: "袖口往上挽两折，露出手腕，整身会轻一点。"))
        }
        if let outer, outer.tags.contains("long") || outer.formality <= 4 {
            list.append(Technique(id: "open", text: "外套敞开穿，中间留出一条竖线，比扣满更有走动感。"))
        }
        if let shoe, let bag, Insights.colourDistance(shoe.color, bag.color) > 80 {
            list.append(Technique(id: "shoebag", text: "鞋和包选同一个深浅，上下会被串起来。"))
        }
        if !outfit.contains(where: \.isAccent) {
            list.append(Technique(id: "onepop", text: "想提一点精神，只加一处亮色，围巾或包选一件就够。"))
        }
        if outfit.filter({ $0.tone == .warm && !$0.isAccent }).count >= 2 {
            list.append(Technique(id: "tonal", text: "同一色系拉开三个深浅，比撞色更安静也更耐看。"))
        }
        if let shoe, Stylist.isLeatherShoe(shoe), (bottom?.formality ?? 0) >= 4 {
            list.append(Technique(id: "belt", text: "皮带和皮鞋选同一个颜色，整身会更整齐。"))
        }
        if let bottom, bottom.name.contains("牛仔") {
            list.append(Technique(id: "roll", text: "裤脚往上卷一折，露出脚踝，鞋会更清楚。"))
        }
        if let shoe, shoe.tags.contains("sneakers") {
            list.append(Technique(id: "socks", text: "白鞋配白袜或船袜，脚面会干净。"))
        }
        list = list.filter { !silenced("tech:\($0.id)", rejections: state.rejections, times: 1, today: date) }
        guard !list.isEmpty else { return nil }
        let day = Calendar.current.ordinality(of: .day, in: .year, for: date) ?? 0
        return list[day % list.count]
    }

    // MARK: Missing pieces (42 days on)

    struct Suggestion: Identifiable, Hashable {
        var id: String { item.id }
        let item: Item
        let why: String
        let bridge: Bool
    }

    private struct Archetype {
        let id: String
        let name: String
        let slot: Slot
        let color: String
        let colorName: String
        let tone: ColorTone
        let line: String     // unisex / women / men
        let f: Int
        let temp: ClosedRange<Int>
        let tags: [String]
        let taste: ItemTaste
        let effect: String   // what it does for the wardrobe
    }

    private static func t(_ s: Double, _ f: Double, _ o: Double, _ e: Double, _ c: String, _ tx: String, _ cu: String, _ era: String) -> ItemTaste {
        ItemTaste(silhouette: s, formality: f, ornament: o, energy: e, color: c, texture: tx, culture: cu, era: era)
    }

    private static let catalog: [Archetype] = [
        Archetype(id: "gap_tee_white", name: "白色厚棉T恤", slot: .top, color: "#F3F1EC", colorName: "白色", tone: .neutral, line: "unisex", f: 2, temp: 16...32, tags: ["white"],
                  taste: t(0.1, -0.5, -0.8, 0, "achromatic", "natural", "western", "contemporary"), effect: "单穿、叠在外套里都行，最容易接住其他单品"),
        Archetype(id: "gap_oxford", name: "浅蓝牛津纺衬衫", slot: .top, color: "#BFD0E2", colorName: "浅蓝", tone: .cool, line: "unisex", f: 4, temp: 12...28, tags: [],
                  taste: t(0, 0.4, -0.7, 0.1, "soft", "natural", "western", "classic"), effect: "上班和周末都能穿，比白衬衫更松弛"),
        Archetype(id: "gap_crew_grey", name: "灰色圆领羊毛衫", slot: .top, color: "#8E8D89", colorName: "中灰", tone: .neutral, line: "unisex", f: 3, temp: 0...16, tags: [],
                  taste: t(0, 0.1, -0.8, -0.1, "achromatic", "refined", "western", "classic"), effect: "能叠在衬衫外面，也能单穿，冷天的万能底"),
        Archetype(id: "gap_navy_blazer", name: "藏青单排西装外套", slot: .outer, color: "#2A3348", colorName: "藏青", tone: .cool, line: "unisex", f: 5, temp: 8...22, tags: [],
                  taste: t(-0.2, 0.8, -0.7, 0.5, "achromatic", "refined", "western", "classic"), effect: "搭牛仔裤去吃饭，搭西裤去见人，一件顶两件"),
        Archetype(id: "gap_trench", name: "卡其色风衣", slot: .outer, color: "#BFA27A", colorName: "卡其", tone: .warm, line: "unisex", f: 4, temp: 8...20, tags: ["long"],
                  taste: t(0.2, 0.4, -0.4, 0.2, "earth", "refined", "western", "classic"), effect: "春秋最好用的一层，盖住什么都显得整齐"),
        Archetype(id: "gap_chore", name: "橄榄色工装夹克", slot: .outer, color: "#5E6448", colorName: "橄榄绿", tone: .warm, line: "unisex", f: 2, temp: 8...22, tags: ["short"],
                  taste: t(0.3, -0.4, -0.2, 0.4, "earth", "natural", "street", "contemporary"), effect: "比西装随意、比卫衣精神，周末出门正好"),
        Archetype(id: "gap_shell", name: "黑色防风外套", slot: .outer, color: "#222322", colorName: "黑色", tone: .neutral, line: "unisex", f: 2, temp: 2...18, tags: [],
                  taste: t(0.3, -0.6, -0.3, 0.6, "achromatic", "tech", "street", "contemporary"), effect: "下雨刮风也能出门，套在针织外面刚好"),
        Archetype(id: "gap_cardigan", name: "燕麦色开衫", slot: .outer, color: "#D3C3A8", colorName: "燕麦", tone: .warm, line: "unisex", f: 3, temp: 8...20, tags: [],
                  taste: t(0.3, -0.1, -0.4, -0.5, "earth", "natural", "eastasian", "contemporary"), effect: "空调房和早晚温差的那一层，比外套轻"),
        Archetype(id: "gap_jeans_dark", name: "深色直筒牛仔裤", slot: .bottom, color: "#2E3B55", colorName: "深蓝", tone: .cool, line: "unisex", f: 2, temp: -2...26, tags: [],
                  taste: t(0, -0.3, -0.6, 0.2, "achromatic", "natural", "western", "classic"), effect: "深色比浅蓝更好配，配西装外套也不违和"),
        Archetype(id: "gap_wide_trousers", name: "灰色阔腿西裤", slot: .bottom, color: "#6E6C69", colorName: "炭灰", tone: .neutral, line: "unisex", f: 4, temp: 4...24, tags: [],
                  taste: t(0.5, 0.5, -0.7, 0, "achromatic", "refined", "eastasian", "contemporary"), effect: "正式场合能穿，又不像西裤那么紧绷"),
        Archetype(id: "gap_pleat_skirt", name: "深棕百褶半裙", slot: .bottom, color: "#4E3A2E", colorName: "深棕", tone: .warm, line: "women", f: 3, temp: 6...26, tags: [],
                  taste: t(0.3, 0.1, 0.2, -0.5, "earth", "refined", "western", "classic"), effect: "配针织和衬衫都顺，走起来有动静"),
        Archetype(id: "gap_loafers", name: "深棕乐福鞋", slot: .shoes, color: "#4A2F22", colorName: "深棕", tone: .warm, line: "unisex", f: 4, temp: -2...30, tags: [],
                  taste: t(0, 0.6, -0.5, 0.3, "earth", "refined", "western", "classic"), effect: "比运动鞋正式、比正装鞋好走，配裤配裙都行"),
        Archetype(id: "gap_sneaker_white", name: "白色皮质板鞋", slot: .shoes, color: "#F1F0EC", colorName: "白色", tone: .neutral, line: "unisex", f: 2, temp: -2...30, tags: ["sneakers", "white"],
                  taste: t(0, -0.6, -0.8, 0, "achromatic", "refined", "street", "contemporary"), effect: "让偏正式的衣服也能日常穿"),
        Archetype(id: "gap_chelsea", name: "黑色切尔西靴", slot: .shoes, color: "#1C1B1A", colorName: "黑色", tone: .neutral, line: "unisex", f: 3, temp: -8...16, tags: ["boots"],
                  taste: t(-0.1, 0.3, -0.6, 0.6, "achromatic", "refined", "western", "classic"), effect: "冬天配直筒裤，裤脚盖住靴口就很干净"),
        Archetype(id: "gap_belt_brown", name: "深棕皮带", slot: .acc, color: "#4A2F22", colorName: "深棕", tone: .warm, line: "unisex", f: 4, temp: -20...40, tags: ["belt"],
                  taste: t(0, 0.5, -0.6, 0.3, "earth", "refined", "western", "classic"), effect: "和棕色鞋配成一对，整身立刻整齐"),
        Archetype(id: "gap_scarf_silk", name: "小方巾", slot: .acc, color: "#8C3B3B", colorName: "酒红", tone: .warm, line: "unisex", f: 3, temp: -10...30, tags: [],
                  taste: t(0, 0.2, 0.4, -0.2, "bright", "refined", "western", "vintage"), effect: "一身素色时，用它当唯一的亮点"),
        Archetype(id: "gap_tote", name: "黑色皮质托特", slot: .bag, color: "#1E1D1C", colorName: "黑色", tone: .neutral, line: "unisex", f: 4, temp: -20...40, tags: [],
                  taste: t(0, 0.5, -0.7, 0.2, "achromatic", "refined", "western", "classic"), effect: "装得下电脑，正式和日常都接得住"),
        Archetype(id: "gap_mandarin", name: "米色立领衬衫", slot: .top, color: "#E6DCC8", colorName: "米色", tone: .warm, line: "unisex", f: 3, temp: 14...30, tags: [],
                  taste: t(0.3, 0.1, -0.2, -0.3, "earth", "natural", "chinese", "classic"), effect: "领口有变化，又不张扬，配阔腿裤很安静"),
    ]

    static func suggestion(state: AppState, effective: TasteProfile, today: Date = .now) -> Suggestion? {
        guard stage(state, today: today) == .gap else { return nil }
        let key = DateKey.string(today)
        let todays = state.guidanceLog.filter { $0.kind == "gap" && $0.date == key }
        if todays.contains(where: { $0.outcome != "shown" }) { return nil }
        let start = Calendar.current.date(byAdding: .day, value: -7, to: today) ?? today
        let shownDays = Set(state.guidanceLog.filter { e in
            e.kind == "gap" && e.date != key && (DateKey.date(e.date).map { $0 > start } ?? false)
        }.map(\.date))
        if todays.isEmpty && shownDays.count >= 2 { return nil }

        let owned = state.items.filter(\.owned)
        guard owned.count >= 6 else { return nil }
        let wishNames = Set(state.items.filter { !$0.owned }.map(\.name))
        let wearsW = state.profile.wearsWomen, wearsM = state.profile.wearsMen
        let ranked = catalog.compactMap { a -> (Archetype, Double, Int)? in
            if a.line == "women" && !wearsW { return nil }
            if a.line == "men" && !wearsM { return nil }
            if wishNames.contains(a.name) { return nil }
            if silenced(a.id, rejections: state.rejections, today: today) { return nil }
            let has = owned.contains { o in
                o.slot == a.slot && Insights.colourDistance(o.color, a.color) < 70 && abs(o.formality - a.f) <= 1
            }
            if has { return nil }
            let item = make(a)
            let n = Insights.compatibleOutfits(for: item, owned: owned)
            guard n > 0 else { return nil }
            return (a, TasteEngine.match(effective, a.taste), n)
        }
        // Already shown today: keep the same one.
        if let shown = todays.first, let hit = ranked.first(where: { $0.0.id == shown.key }) {
            return wrap(hit.0, n: hit.2, bridge: hit.1 < 0.68)
        }
        let reinforce = ranked.filter { $0.1 >= 0.68 }.sorted { $0.1 > $1.1 || ($0.1 == $1.1 && $0.0.id < $1.0.id) }
        if let best = reinforce.first { return wrap(best.0, n: best.2, bridge: false) }
        let bridge = ranked.filter { $0.1 >= 0.55 }.sorted { $0.1 > $1.1 || ($0.1 == $1.1 && $0.0.id < $1.0.id) }
        if let best = bridge.first { return wrap(best.0, n: best.2, bridge: true) }
        return nil
    }

    private static func wrap(_ a: Archetype, n: Int, bridge: Bool) -> Suggestion {
        let why = bridge
            ? "离你现在的穿法只差一步：\(a.effect)。和你已有的衣服能配 \(n) 套。"
            : "顺着你常穿的方向补一件：\(a.effect)。和你已有的衣服能配 \(n) 套。"
        return Suggestion(item: make(a), why: why, bridge: bridge)
    }

    private static func make(_ a: Archetype) -> Item {
        Item(id: a.id, name: a.name, slot: a.slot, color: a.color, colorName: a.colorName, tone: a.tone, isAccent: a.taste.color == "bright",
             style: [], tags: a.tags, formality: a.f, minTemp: a.temp.lowerBound, maxTemp: a.temp.upperBound, owned: false,
             img: "symbol:\(a.slot.symbol)", source: "缺件建议", price: nil, line: a.line, fit: nil, taste: a.taste)
    }
}
