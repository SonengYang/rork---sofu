import Foundation

/// 12-13：首页“去哪 → 风格 → 特别想穿”三级联动。选项全部从锚点推出：
/// 只列有整套锚点的场合；选了场合只列这个场合下有锚点的风格大类；单品只列能放进这些锚点的。
nonisolated enum DressChain {
    // 首页沿用已有场合和意图值，旧细分场合仍可在高级需求中选择。
    static let homeScenes: [(label: String, key: String)] = [
        ("日常休闲", "日常休闲"), ("工作通勤", "通勤"), ("社交聚会", "聚会"),
        ("约会见面", "约会"), ("正式场合", "商务"), ("运动户外", "运动")
    ]
    static let homeGoals: [(label: String, intent: DayIntent)] = [
        ("舒适自然", .relaxed), ("得体专业", .sharp), ("精致有品位", .lowkey),
        ("个性出众", .bold), ("亲和有魅力", .gentle), ("拍照出片", .lively)
    ]

    static let purposeOrder: [Occasion] = [.commute, .casual, .date, .business, .party, .client, .interview, .wedding]

    static func label(_ o: Occasion) -> String {
        switch o {
        case .business: "商务"
        case .party: "出街聚会"
        default: o.rawValue
        }
    }

    static func fits(_ a: InspirationAnchor, _ o: Occasion) -> Bool {
        a.scene.contains { AnchorRanker.occasions(for: $0).contains(o) }
    }

    static func pool(_ anchors: [InspirationAnchor], isMale: Bool) -> [InspirationAnchor] {
        anchors.filter { $0.genderOK(male: isMale) && !$0.isDetail }
    }

    /// 12-13 四改：去哪下拉固定，不再从锚点推，也不混入风格词（如“休闲”）。
    static let places = ["通勤", "约会", "逛街", "旅行", "聚会", "见客户", "面试", "商务", "婚礼", "运动"]

    /// 旧版存下的去哪值 → 新列表里的值；对不上的返回 nil（置为不限）。
    static func migratePlace(_ s: String) -> String? {
        if places.contains(s) { return s }
        switch s {
        case "出街聚会": return "聚会"
        case "商务正装": return "商务"
        default: return nil
        }
    }

    static func purposes(anchors: [InspirationAnchor], isMale: Bool) -> [String] { places }

    static func styles(anchors: [InspirationAnchor], isMale: Bool, occasion: Occasion?, tried: [String: Int] = [:]) -> [String] {
        let p = pool(anchors, isMale: isMale).filter { a in occasion.map { fits(a, $0) } ?? true }
        // 试过的风格（选定/穿过的锚点标签）排最前，按次数；其余地域流派在前，再按锚点数。
        let tags = p.flatMap(\.styleTags)
        var count: [String: Int] = [:]
        for t in tags { count[t, default: 0] += 1 }
        let isRegion = { (t: String) in InspirationAnchor.regionTags.contains(t) }
        var seen = Set<String>()
        let uniq = tags.filter { seen.insert($0).inserted }
        return uniq.enumerated().sorted { a, b in
            let ta = tried[a.element] ?? 0, tb = tried[b.element] ?? 0
            if ta != tb { return ta > tb }
            if isRegion(a.element) != isRegion(b.element) { return isRegion(a.element) }
            if count[a.element]! != count[b.element]! { return count[a.element]! > count[b.element]! }
            return a.offset < b.offset
        }.map(\.element)
    }

    static func anchors(_ anchors: [InspirationAnchor], isMale: Bool, occasion: Occasion?, style: String?) -> [InspirationAnchor] {
        pool(anchors, isMale: isMale).filter { a in
            (occasion.map { fits(a, $0) } ?? true) && (style.map { a.styleTags.contains($0) } ?? true)
        }
    }

    /// 只选了风格、没选去哪：默认场合有这个风格的锚点就用它，否则用这个风格锚点的第一个场景。
    static func occasion(forStyle style: String, preferred: Occasion, anchors: [InspirationAnchor], isMale: Bool) -> Occasion {
        let p = Self.anchors(anchors, isMale: isMale, occasion: nil, style: style)
        if p.isEmpty || p.contains(where: { fits($0, preferred) }) { return preferred }
        for o in purposeOrder where p.contains(where: { fits($0, o) }) { return o }
        return preferred
    }

    /// 能放进这些锚点主件格（上衣/连衣裙/外套/裤/裙）的单品；场合禁止或不够正式的去掉。
    static func locks(items: [Item], anchors: [InspirationAnchor], occasion: Occasion?, city: City) -> [Item] {
        // For these families belongs(_:to:) only reads raw for tops (e.g. a jacket as top).
        var seen = Set<String>()
        let pieces = anchors.flatMap { AnchorParser.pieces($0) }.filter { piece in
            guard [.top, .dress, .outer, .pants, .skirt].contains(piece.family) else { return false }
            let key = piece.family == .top ? "top:" + piece.raw : piece.family.rawValue
            return seen.insert(key).inserted
        }
        let rule = occasion.map { OccasionBook.rule($0) }
        return items.filter { i in
            guard pieces.contains(where: { FivePipeline.belongs(i, to: $0) }) else { return false }
            if let rule, let why = FivePipeline.reject(i, rule: rule, city: city),
               why.contains("场景禁止") || why.contains("不够正式") { return false }
            return true
        }
    }

    /// 12-13 三改：这条锚点要按哪个场合来搭。选了去哪就用它；没选时默认场合对得上就用默认，否则取锚点第一个场景。
    static func occasion(for a: InspirationAnchor, chosen: Occasion?, preferred: Occasion) -> Occasion {
        if let chosen { return chosen }
        if fits(a, preferred) { return preferred }
        return purposeOrder.first { fits(a, $0) } ?? preferred
    }

    /// 12-13 三改：衣橱真能搭出来的锚点。每条锚点照生成时的硬过滤（在衣橱、没被嫌弃、场合和温度）
    /// 跑一次映射，能出一套不被判死的才算。base 只取 items、city、anchors、dateKey、isMale、avoid。
    static func buildable(base: FiveInput, chosen: Occasion?, preferred: Occasion,
                          ctx: [Occasion: SixContext], keep: ((InspirationAnchor) -> Bool)? = nil) -> [InspirationAnchor] {
        let candidates = pool(base.anchors, isMale: base.isMale).filter { a in
            (chosen.map { fits(a, $0) } ?? true) && (keep?(a) ?? true)
        }
        var pools: [Occasion: [Item]] = [:]
        return candidates.filter { a in
            let occ = occasion(for: a, chosen: chosen, preferred: preferred)
            guard let c = ctx[occ] else { return false }
            if pools[occ] == nil {
                let rule = OccasionBook.rule(occ)
                pools[occ] = base.items.filter { i in
                    !base.avoid.contains(i.id) && i.userDisliked != true
                        && FivePipeline.reject(i, rule: rule, city: base.city) == nil
                }
            }
            var input = base
            input.occasion = occ
            input.ctx = c
            input.styleGroup = nil
            input.lockedItemId = nil
            input.excluding = []
            return FivePipeline.map(a, pool: pools[occ]!, input: input, anyOK: true).0 != nil
        }
    }
}
