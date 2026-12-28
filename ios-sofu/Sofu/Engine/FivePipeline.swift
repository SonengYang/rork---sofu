import Foundation

/// 9.0 每日推荐五步流程：场景与意图 → 硬过滤 → 匹配锚点 → 衣橱映射 + 六维评分 → 输出最多 3 套。
/// 纯计算，不碰界面，放在后台跑；每一步写一行日志，测试里能打印出来看。
nonisolated struct FiveInput: Sendable {
    var items: [Item]
    var occasion: Occasion
    var intent: DayIntent?
    var secondaryIntents: [DayIntent] = []
    var city: City
    var ctx: SixContext
    var anchors: [InspirationAnchor]
    var dateKey: String
    /// Outfits the user turned down today (sorted ids): never offered again.
    var excluding: Set<[String]> = []
    /// 再点一次生成的轮换盐：0=当天首次（取最高分），>0=在近优解里轮换，结果同盐固定。
    var salt: Int = 0
    /// 最近 14 天穿过/选过的整套（排序后 id，只含主件）：命中整套重罚，只调排序不硬禁。
    var recentOutfits: Set<[String]> = []
    /// 单件最近穿过降权：itemId -> 罚分。
    var wornPenalty: [String: Double] = [:]
    /// 10.0 明日模式：风格硬过滤组、锁定单品满足的目的检验在 Store 层做；这里只做锚点性别过滤。
    var isMale = false
    var styleGroup: String? = nil
    var lockedItemId: String? = nil
    /// 11：配饰决策流；nil 时不挂配饰（主件结果与有配饰时完全一样）
    var acc: AccContext? = nil
    /// 今天不想穿 / 其他临时排除
    var avoid: Set<String> = []
    /// 同日整套重来 ≥3：过滤高跟、紧身、三层叠穿，舒适加分
    var fatigue = false
    /// 敏感期（仅女士）：深色、宽松、保暖加分
    var sensitive = false
    /// 内部：无专属锚点兜底时的风格元素加权
    var relaxStyle: String? = nil
    /// 显示用的场景名（如“运动”），默认 occasion
    var occasionText: String? = nil
    /// 任务五：按星期取的风格画像；nil 时排序与没有画像时完全一样
    var styleTrack: StyleTrack? = nil
    /// 12-13 五改：降级层级。0 正常；1 只放宽风格保场景正式度；2 再放宽正式度/禁忌硬过滤保保暖温度（只在内部递进）。
    var degrade = 0
}

nonisolated struct FiveLook: Sendable, Hashable {
    var anchor: InspirationAnchor?
    var items: [Item]
    var result: SixResult
    /// "上衣·白·挺括 → 白色府绸衬衫"
    var mapping: [String]
    /// 第 3 步锚点排序分：场景或意图对得上时大于 0。
    var fit: Double = 0
    /// 10.0 配饰缺件建议（生成时写死）
    var gapAdvice: String? = nil
    var styleRelaxed: Bool = false
    /// 11：舒适/敏感期加分，只调排序，门槛仍按 total
    var bonus: Double = 0
    var rank: Double { result.total + bonus }
    /// 锚点里写的首饰/手表/帽镜原文，只当决策流提示
    var hints: [String] = []
    var pack: AccPack? = nil
    /// 任务六：锚点匹配度 0–1（主件和外套逐件比颜色与子类，场景对不上 ×0.85）
    var match: Double = 1
    /// 任务六：无锚点自由拼接出来的套
    var free = false
    /// 12-13 五改：降级保底说明（通过硬过滤凑不出套时生成）
    var degradeNote: String? = nil
    /// 12-13 五改：裤子/裙子/鞋大类平替标注
    var subs: [String] = []

    var ids: [String] { items.map(\.id).sorted() }
}

nonisolated struct FiveRun: Sendable {
    var looks: [FiveLook]
    /// Nothing reached 75: only the best one is offered, with its deductions.
    var belowBar: Bool
    var log: [String]
    var styleRelaxed: Bool = false
}

/// 并行试穿的结果槽：每个下标只写一次，加锁保证安全。
nonisolated final class MapBox: @unchecked Sendable {
    private var slots: [(FiveLook?, String)]
    private let lock = NSLock()
    init(count: Int) { slots = Array(repeating: (nil, ""), count: count) }
    func set(_ i: Int, _ v: (FiveLook?, String)) { lock.lock(); slots[i] = v; lock.unlock() }
    var values: [(FiveLook?, String)] { lock.lock(); defer { lock.unlock() }; return slots }
}

nonisolated enum FivePipeline {
    static let bar = 75.0

    // MARK: 第 2 步：硬过滤

    static func tabooHit(_ i: Item, _ taboo: String) -> Bool {
        if i.tags.contains(taboo) { return true }
        switch taboo {
        case "shorts": return ItemAttrs.isShorts(i)
        case "hoodie": return i.slot == .top && Warmth.isHoodie(i)
        case "sneakers": return SixScore.isChunkySneaker(i)
        case "ripped": return ItemAttrs.resolve(i).ripped
        case "slippers": return SixScore.isSlipper(i)
        case "sweatpants": return i.slot == .bottom && SixScore.isSporty(i)
        default: return false
        }
    }

    /// nil when the item may be used today, else why not.
    static func reject(_ i: Item, rule: OccasionRule, city: City) -> String? {
        if !i.owned { return "不在衣橱" }
        switch i.status {
        case .dirty: return "在脏衣篓"
        case .washing: return "洗护中"
        case .stored: return "已收纳"
        case .clean: break
        }
        if i.isUnderlayerOnly { return "仅作贴身内衣" }
        var floor = rule.formality >= 4 ? rule.formality - 1 : rule.formality - 2
        // 12-13 四改：正式场合遇上冷天，风衣、大衣和细针织这类保暖层放宽一档，不然西装套装没法补暖。
        if rule.formality >= 4, !city.isUnknown, city.coldest <= 12, warmLayer(i) { floor = rule.formality - 2 }
        if i.formality < floor && i.slot != .acc { return "不够正式" }
        if !city.isUnknown {
            if i.slot == .outer, city.coldest >= 18, Warmth.value(i) >= 1.1 { return "太热" }
            // 12-13 四改：明显偏冬的外套（羽绒服这类）在暖一些的天不进池，避免羽绒服配乐福鞋。
            if i.slot == .outer, i.maxTemp < city.coldest, i.maxTemp + 4 < city.warmest { return "太热" }
            if i.slot == .shoes, city.coldest <= 8, i.name.contains("凉鞋") || i.name.contains("拖鞋") { return "太冷" }
            if i.slot == .bottom, city.coldest <= 5, ItemAttrs.isShorts(i) { return "太冷" }
        }
        if let t = rule.taboos.first(where: { tabooHit(i, $0) }) {
            return "场景禁止（\(rule.tabooLabels.first ?? t)）"
        }
        if rule.formality >= 4, Stylist.isSkirt(i), i.tags.contains("short") { return "正式场合不穿短裙" }
        if i.accKind == .tie, rule.formality < 4 { return "领带只配正式场合" }
        return nil
    }

    /// 12-13 五改：降级第 2 层用的宽松硬过滤。只拦不在衣橱/脏污状态和明显穿反季节的，
    /// 正式度下限和场景禁忌先放宽；保暖与否仍由 wearable 和六维把关。
    static func rejectBasic(_ i: Item, city: City) -> String? {
        if !i.owned { return "不在衣橱" }
        switch i.status {
        case .dirty: return "在脏衣篓"
        case .washing: return "洗护中"
        case .stored: return "已收纳"
        case .clean: break
        }
        if i.isUnderlayerOnly { return "仅作贴身内衣" }
        if !city.isUnknown {
            if i.slot == .outer, city.coldest >= 18, Warmth.value(i) >= 1.1 { return "太热" }
            if i.slot == .outer, i.maxTemp < city.coldest, i.maxTemp + 4 < city.warmest { return "太热" }
            if i.slot == .shoes, city.coldest <= 8, i.name.contains("凉鞋") || i.name.contains("拖鞋") { return "太冷" }
            if i.slot == .bottom, city.coldest <= 5, ItemAttrs.isShorts(i) { return "太冷" }
        }
        return nil
    }

    /// 12-13 五改：降级保底说明。按天气和场合如实写，不编造。
    static func degradeNoteText(_ input: FiveInput) -> String {
        let rule = OccasionBook.rule(input.occasion)
        if !input.city.isUnknown, input.city.coldest <= 10 {
            return "今天天气特殊，为你推荐了基础保暖款：正式度要求先放宽一档，保暖优先。"
        }
        if rule.formality >= 4 {
            return "今天按所选要求暂时凑不出完整搭配，为你推荐了基础通勤款：先保正式感，细节放宽。"
        }
        return "今天按所选要求暂时凑不出完整搭配，为你推荐了基础款。"
    }

    /// 12-13 五改：给降级跑出来的每套打上说明（卡片理由里原样保留）。
    static func annotateDegraded(_ r: FiveRun, note: String) -> FiveRun {
        var r = r
        if r.looks.isEmpty { return r }
        r.looks = r.looks.map { l in
            var l = l
            if l.degradeNote == nil { l.degradeNote = note }
            if l.pack?.degradeNote == nil {
                var pack = l.pack ?? AccPack()
                pack.degradeNote = note
                l.pack = pack
            }
            return l
        }
        r.belowBar = true
        return r
    }

    // MARK: 第 4 步：映射

    static func belongs(_ i: Item, to p: AnchorPiece) -> Bool {
        switch p.family {
        case .dress: return i.isOnePiece
        case .top:
            // 12-12 男士街头 029/033：被提为主上衣的夹克只对衣橱里的夹克（outer 位），不对普通上衣。
            if ["夹克", "外套", "大衣", "风衣", "马甲"].contains(where: p.raw.contains) { return i.slot == .outer }
            if i.slot == .top && !i.isOnePiece { return true }
            // A cardigan in the anchor may be filed as an outer in the wardrobe.
            if i.slot == .outer && p.raw.contains("开衫") && Warmth.isCardigan(i) { return true }
            // 12-12 男士街头 029/033：只有一件夹克当主上衣时，衣橱里的夹克（outer 位）就是这件主件。
            return i.slot == .outer && ["夹克", "外套", "大衣", "风衣", "马甲"].contains(where: p.raw.contains)
        case .outer: return i.slot == .outer
        case .pants: return ItemAttrs.isPants(i)
        case .skirt: return i.slot == .bottom && Stylist.isSkirt(i) && !i.isOnePiece
        case .shoes: return i.slot == .shoes
        case .bag: return i.slot == .bag
        case .acc:
            guard i.slot == .acc else { return false }
            if let k = p.accKind { return i.accKind == k }
            return ItemAttrs.text(i).contains("袜") && p.raw.contains("袜")
        }
    }

    /// 12-13 五改：大类平替。锚点要裤子时裙子也可（反过来同样），要鞋时任意鞋位都可。
    /// 只在严格匹配无货时用；外套和锁定单品永不走这一路。温度/正式度靠池子硬过滤和六维把关。
    static func belongsLoose(_ i: Item, to p: AnchorPiece) -> Bool {
        switch p.family {
        case .pants, .skirt: return i.slot == .bottom && !i.isOnePiece
        case .shoes: return i.slot == .shoes
        default: return belongs(i, to: p)
        }
    }

    /// 这件衣橱单品是否算“平替”：大类平替，或锚点写了子类（阔腿、乐福鞋…）而这件没沾边。
    /// 锚点没写细类时随便哪件同大类都不算平替，不标注。
    static func isSubstitute(_ i: Item, to p: AnchorPiece) -> Bool {
        switch p.family {
        case .pants:
            if !(ItemAttrs.isPants(i)) { return true } // 裤位用了裙子
        case .skirt:
            if !(i.slot == .bottom && Stylist.isSkirt(i) && !i.isOnePiece) { return true } // 裙位用了裤子
        case .shoes: break
        default: return false
        }
        if p.subtype.isEmpty { return false }
        let t = ItemAttrs.text(i)
        return !p.subtype.contains(where: { $0.contains(where: t.contains) })
    }

    static func targetFormality(_ a: InspirationAnchor?) -> Double {
        switch a?.designParams["formality"] {
        case "formal": 4
        case "linear", "structured": 3.5
        case "curved", "smart_casual": 3
        default: 2.5
        }
    }

    /// How close a wardrobe item is to the anchor piece. Kind first, then colour, then material and cut.
    static func closeness(_ i: Item, _ p: AnchorPiece, anchor: InspirationAnchor, boost: String? = nil) -> Double {
        lazy var t = ItemAttrs.text(i)
        var s = 3.0
        if let g = boost, StyleElements.has(i, g) { s += 1.5 }
        for words in p.subtype where words.contains(where: t.contains) { s += 2 }
        if let hex = p.colourHex {
            let d = ColorScience.ciede2000(ColorScience.lab(hex: hex), ColorScience.lab(hex: i.color)).e00
            s += max(0, 3 - d / 10)
        } else {
            s += 1
        }
        lazy var a = ItemAttrs.resolve(i)
        for m in p.materials {
            let hit: Bool
            switch m {
            case "挺括": hit = a.structure == "crisp"
            case "针织": hit = a.knit != nil || Warmth.isSweater(i)
            case "缎面": hit = a.sheen == "glossy" || (AnchorParser.materialWords[m] ?? []).contains(where: t.contains)
            default: hit = (AnchorParser.materialWords[m] ?? [m]).contains(where: t.contains)
            }
            if hit { s += 1 }
        }
        if let f = p.fit, a.fit == f { s += 1 }
        if p.waistHigh, a.waistRise == "high" { s += 1 }
        if p.family == .shoes || p.family == .bag {
            s -= abs(Double(i.formality) - targetFormality(anchor)) * 0.7
        }
        return s
    }

    static func matches(_ p: AnchorPiece, in pool: [Item], anchor: InspirationAnchor, take: Int, boost: String? = nil,
                        around: Item? = nil, loose: Bool = false) -> [(Item, Double)] {
        pool.filter { loose ? belongsLoose($0, to: p) : belongs($0, to: p) }
            .map { i in (i, closeness(i, p, anchor: anchor, boost: boost) + (around.map { harmony(i, with: $0) } ?? 0)) }
            .sorted { $0.1 > $1.1 }
            .prefix(take).map { $0 }
    }

    /// 12-13 四改：围绕锁定单品搭时，候选和锁定件的协调分：配色（中性色百搭、同色系要有深浅、
    /// 撞色扣分）、上下松紧平衡、正式度接近。
    static func harmony(_ i: Item, with l: Item) -> Double {
        let a = ColorScience.lab(hex: i.color), b = ColorScience.lab(hex: l.color)
        let d = ColorScience.ciede2000(a, b)
        var s = 0.0
        if Aesthetics.isNeutral(a) || Aesthetics.isNeutral(b) {
            s += 1.5
            if d.e00 < 6, i.slot != .shoes, i.slot != .bag { s -= 1 }
        } else {
            let gap = Aesthetics.hueGap(a.hue, b.hue)
            if gap < 30 { s += abs(d.dL) >= 12 ? 1.5 : 0.5 }
            else if gap < 150 { s -= 1.5 }
        }
        let upper: (Item) -> Bool = { ($0.slot == .top || $0.slot == .outer) && !$0.isOnePiece }
        if (upper(i) && l.slot == .bottom) || (upper(l) && i.slot == .bottom) {
            let fi = ItemAttrs.resolve(i).fit, fl = ItemAttrs.resolve(l).fit
            if fi == "loose" && fl == "loose" || fi == "slim" && fl == "slim" { s -= 1 }
            else if (fi == "loose" && fl == "slim") || (fi == "slim" && fl == "loose") { s += 0.8 }
        }
        if i.slot != .acc { s -= Double(abs(i.formality - l.formality)) * 0.5 }
        return s
    }

    /// 锁定单品在这条锚点里该放哪一格（主件或外套中最接近的一格）；放不下返回 nil。
    static func lockSlot(_ l: Item, pieces: [AnchorPiece], anchor: InspirationAnchor) -> Int? {
        pieces.indices.filter { k in
            let p = pieces[k]
            return !Jewelry.isDecided(p) && (p.isMain || p.family == .outer) && belongs(l, to: p)
        }.max { closeness(l, pieces[$0], anchor: anchor) < closeness(l, pieces[$1], anchor: anchor) }
    }

    /// 冷天能在正式场合当保暖层的单品：风衣/大衣类外套、细针织；卫衣、运动款、羽绒服不算。
    static func warmLayer(_ i: Item) -> Bool {
        if Warmth.isHoodie(i) || SixScore.isSporty(i) { return false }
        switch i.slot {
        case .outer: return Warmth.has(i, ["风衣", "大衣", "毛呢", "呢子"])
        case .top: return !i.isOnePiece && Warmth.isSweater(i) && !Warmth.has(i, ["粗针", "粗棒针"])
        default: return false
        }
    }

    /// Warm and wearable; adds the warmest-fitting coat when the anchor has none and the day needs one.
    static func wearable(_ base: [Item], pool: [Item], city: City, anchorColour: String?, locked: String? = nil) -> [Item]? {
        guard Layering.problem(base) == nil else { return nil }
        guard let why = Warmth.veto(base, city: city) else { return base }
        // 10.0：锁定单品不合温度时照样用，尽量叠穿补暖（卡片另有提醒）；太热的锁定件也不换掉。
        let lockedIn = locked.map { lid in base.contains { $0.id == lid } } ?? false
        guard why.contains("不够暖") else { return lockedIn ? base : nil }
        let ref = ColorScience.lab(hex: anchorColour ?? base.first(where: { $0.slot == .top })?.color ?? "#808080")
        if let coat = base.first(where: { $0.slot == .outer }) {
            // 12-13 修：锁定的外套绝不被“换更暖的外套”挤掉，只在里面加针织。
            if coat.id == locked {
                return warmer(base, coat: coat, pool: pool, city: city, ref: ref, keepCoat: true) ?? base
            }
            return warmer(base, coat: coat, pool: pool, city: city, ref: ref)
        }
        let coats = nearest(pool.filter { $0.slot == .outer }, to: ref)
        for c in coats {
            let o = base + [c]
            if Layering.problem(o) == nil, Warmth.veto(o, city: city) == nil { return o }
        }
        // 外套还不够暖：里面再加一件针织（衬衫 + 针织 + 外套）。
        guard base.contains(where: { $0.slot == .top && !$0.isOnePiece }) else { return nil }
        let knits = nearest(pool.filter { $0.slot == .top && !$0.isOnePiece && Warmth.isSweater($0) && !base.contains($0) }, to: ref)
        for c in coats.prefix(8) {
            for k in knits.prefix(6) {
                let o = base + [k, c]
                if Layering.problem(o) == nil, Warmth.veto(o, city: city) == nil { return o }
            }
        }
        return nil
    }

    /// 12-13 四改：锚点自带的外套不够暖时，先在里面加一件针织；还不够，再换一件更暖、颜色接近的外套（可同时加针织）。
    static func warmer(_ base: [Item], coat: Item, pool: [Item], city: City, ref: LabColor, keepCoat: Bool = false) -> [Item]? {
        let hasKnit = base.contains { $0.slot == .top && Warmth.isSweater($0) }
        let knits = hasKnit ? [] : nearest(pool.filter { $0.slot == .top && !$0.isOnePiece && Warmth.isSweater($0) && !base.contains($0) }, to: ref)
        for k in knits.prefix(6) {
            let o = base + [k]
            if Layering.problem(o) == nil, Warmth.veto(o, city: city) == nil { return o }
        }
        if keepCoat {
            // 锁定外套：加一件针织能叠就叠上（即使还不够暖），否则原样。
            return knits.prefix(6).map { base + [$0] }.first { Layering.problem($0) == nil }
        }
        let rest = base.filter { $0.id != coat.id }
        let coats = nearest(pool.filter { $0.slot == .outer && $0.id != coat.id && Warmth.value($0) > Warmth.value(coat) && !Warmth.isCardigan($0) }, to: ref)
        for c in coats.prefix(8) {
            let o = rest + [c]
            if Layering.problem(o) == nil, Warmth.veto(o, city: city) == nil { return o }
            for k in knits.prefix(6) {
                let o2 = rest + [k, c]
                if Layering.problem(o2) == nil, Warmth.veto(o2, city: city) == nil { return o2 }
            }
        }
        return nil
    }

    // Compute each distance once. Sorting remains stable for equally close pieces.
    static func nearest(_ items: [Item], to ref: LabColor) -> [Item] {
        guard items.count > 1 else { return items }
        return items.map { ($0, ColorScience.ciede2000(ColorScience.lab(hex: $0.color), ref).e00) }
            .sorted { $0.1 < $1.1 }.map { $0.0 }
    }

    /// One anchor → its best passing look, or why it was dropped.
    static func map(_ anchor: InspirationAnchor, pool: [Item], input: FiveInput, anyOK: Bool = false) -> (FiveLook?, String) {
        let result = resolve(anchor, pool: pool, input: input, anyOK: anyOK, probe: false)
        return (result.look, result.message)
    }

    // Style menu needs only existence. Share every combination and eligibility check with map.
    static func canMap(_ anchor: InspirationAnchor, pool: [Item], input: FiveInput) -> Bool {
        resolve(anchor, pool: pool, input: input, anyOK: true, probe: true).eligible
    }

    private static func resolve(_ anchor: InspirationAnchor, pool: [Item], input: FiveInput,
                                anyOK: Bool, probe: Bool) -> (look: FiveLook?, message: String, eligible: Bool) {
        let pieces = AnchorParser.pieces(anchor)
        var mains: [(AnchorPiece, [(Item, Double)])] = []
        var optional: [(AnchorPiece, Item)] = []
        var hints: [String] = []
        let boost = input.relaxStyle
        // 12-13 四改：锁定单品先放进它那一格，其余单品围绕它挑（加配色/松紧/正式度协调分），不再先独立配好再替换。
        let lockedItem: Item? = input.lockedItemId.flatMap { lid in
            pool.first { $0.id == lid } ?? input.items.first { $0.id == lid }
        }
        var lockIdx: Int?
        if let l = lockedItem {
            lockIdx = lockSlot(l, pieces: pieces, anchor: anchor)
            if lockIdx == nil { return (nil, "放不下锁定单品「\(l.name)」", false) }
        }
        let restPool = lockedItem.map { l in pool.filter { $0.id != l.id } } ?? pool
        let take = lockedItem == nil ? 2 : 3
        for (k, p) in pieces.enumerated() {
            // 11 解耦：常规首饰、手表、帽镜不进组合，只当提示；皮带、领带、礼帽、围巾照旧绑定。
            if Jewelry.isDecided(p) { hints.append(p.raw); continue }
            if k == lockIdx, let l = lockedItem {
                mains.append((p, [(l, closeness(l, p, anchor: anchor))]))
            } else if p.isMain {
                var m = matches(p, in: restPool, anchor: anchor, take: take, boost: boost, around: lockedItem)
                // 12-13 五改：裤子/裙子/鞋严格无货时走大类平替（外套、锁定件不放宽），卡片会标注。
                if m.isEmpty, p.family == .pants || p.family == .skirt || p.family == .shoes {
                    m = matches(p, in: restPool, anchor: anchor, take: take, boost: boost, around: lockedItem, loose: true)
                }
                if m.isEmpty { return (nil, "主件「\(p.raw)」衣橱里换不上，放弃", false) }
                mains.append((p, m))
            } else if p.family == .outer {
                let m = matches(p, in: restPool, anchor: anchor, take: take, boost: boost, around: lockedItem)
                if !m.isEmpty { mains.append((p, m)) }
            } else if let best = matches(p, in: restPool.filter { !Jewelry.isDecided($0) }, anchor: anchor, take: 1, boost: boost, around: lockedItem).first {
                optional.append((p, best.0))
            }
        }
        // 每个主件取最接近的两件，组合出多个变体。
        var combos: [[(AnchorPiece, Item)]] = [[]]
        for (p, list) in mains {
            combos = combos.flatMap { c in list.map { c + [(p, $0.0)] } }
        }
        let mainColour = pieces.first(where: { $0.isMain })?.colourHex
        var best: FiveLook?
        var cands: [FiveLook] = []
        var lastFail: String?
        var lastDrop: String?
        var tried = 0
        for combo in combos {
            var chosen = combo + optional
            // 同一件衣服不能用两次。
            var seen = Set<String>()
            chosen = chosen.filter { seen.insert($0.1.id).inserted }
            var outfit = chosen.map(\.1)
            // 10.0 锁定单品：必须出现，占它品类的位置；放不下则这条锚点跳过。
            if let lid = input.lockedItemId, let locked = pool.first(where: { $0.id == lid }) ?? input.items.first(where: { $0.id == lid }) {
                if !outfit.contains(where: { $0.id == lid }) {
                    let targetIdx = chosen.firstIndex { belongs(locked, to: $0.0) }
                    guard let ti = targetIdx else { lastDrop = "放不下锁定单品「\(locked.name)」"; continue }
                    _ = ti
                    var newChosen = chosen
                    newChosen[ti] = (newChosen[ti].0, locked)
                    // 去掉别处重复的锁定件
                    newChosen = newChosen.enumerated().compactMap { i, c in (i == ti || c.1.id != lid) ? c : nil }
                    chosen = newChosen
                    outfit = chosen.map(\.1)
                }
            }
            // 12-13 四改：两件厚外套（夹克 + 羽绒服）不同时穿；开衫、马甲不算。
            let heavyOuters = outfit.filter { $0.slot == .outer && !Warmth.isCardigan($0) && !ItemAttrs.text($0).contains("马甲") }
            if heavyOuters.count >= 2 { lastDrop = "两件外套叠在一起"; continue }
            if Layering.problem(outfit) != nil {
                // Drop the optional layers first.
                let optIds = Set(optional.map(\.1.id))
                outfit = outfit.filter { !optIds.contains($0.id) || [.shoes, .bag, .acc].contains($0.slot) }
                chosen = chosen.filter { outfit.map(\.id).contains($0.1.id) }
            }
            guard let worn = wearable(outfit, pool: pool, city: input.city, anchorColour: mainColour, locked: input.lockedItemId) else {
                lastDrop = Layering.problem(outfit) ?? Warmth.veto(outfit, city: input.city) ?? "叠穿不成立"
                continue
            }
            let wornSorted = worn.map(\.id).sorted()
            if input.excluding.contains(wornSorted) || input.excluding.contains(where: { Set(wornSorted).isSubset(of: $0) }) { continue }
            tried += 1
            if input.fatigue, tiring(worn) { lastDrop = "今天想舒服点，跳过高跟/紧身/多层"; continue }
            // 11：配饰不再在这里挂，select 之后单独走决策流。
            if probe {
                if SixScore.eligibility(worn, input.ctx).fail == nil { return (nil, "", true) }
                continue
            }
            let worn2 = worn
            let r = SixScore.score(worn, input.ctx)
            if let f = r.fail { lastFail = f; continue }
            var bonus = comfortBonus(worn, input: input)
            bonus -= worn.reduce(0) { $0 + (input.wornPenalty[$1.id] ?? 0) }
            if input.recentOutfits.contains(worn.map(\.id).sorted()) { bonus -= 25 }
            var lines = chosen.map { "\($0.0.raw) → \($0.1.name)" }
            for extra in worn2 where !chosen.contains(where: { $0.1.id == extra.id }) {
                lines.append("（天冷补\(extra.slot == .outer ? "外套" : "一层")）→ \(extra.name)")
            }
            var look = FiveLook(anchor: anchor, items: worn2, result: r, mapping: lines)
            // 12-13 五改：裤子/裙子/鞋的实际单品若没对上锚点子类（或裤位用了裙子），记一句平替说明。
            // 锁定单品永不算平替（它是用户点名要穿的）。
            let lockedIdNow = input.lockedItemId
            var subs: [String] = []
            for (p, item) in chosen where item.id != lockedIdNow {
                if isSubstitute(item, to: p) {
                    let s = "用你的【\(item.name)】平替了锚点里的【\(p.raw)】。"
                    if !subs.contains(s) { subs.append(s) }
                }
            }
            look.subs = subs
            look.bonus = bonus
            look.hints = hints
            look.match = matchDegree(chosen, anchor: anchor, occasion: input.occasion)
            cands.append(look)
            if anyOK { return (look, "能搭出", true) }
            if best == nil || look.rank > best!.rank { best = look }
        }
        // 只推高分：降权/冷门加分只在过线的变体之间调排序，不会让不到 75 分的变体压过过线的。
        let passing = cands.filter { $0.result.total > bar }
        if !passing.isEmpty { best = passing.max { $0.rank < $1.rank } }
        if let best {
            // 再点一次生成（salt>0）：在离最高分不远的变体里轮换一个，同盐结果固定。
            let pool2 = passing.isEmpty ? cands : passing
            if input.salt > 0, pool2.count > 1 {
                let sortedC = pool2.sorted { $0.rank > $1.rank }
                let near = Array(sortedC.filter { $0.result.total >= sortedC[0].result.total - 6 }.prefix(3))
                if near.count > 1 {
                    let idx = Int(AnchorRanker.rotation(input.dateKey + "#" + String(input.salt), anchor.id) % UInt64(near.count))
                    return (near[idx], "试了 \(tried) 个变体，轮换取第 \(idx + 1) 名（\(near[idx].result.points) 分）", true)
                }
            }
            return (best, "试了 \(tried) 个变体，最高 \(best.result.points) 分", true)
        }
        if let lastFail { return (nil, "变体全部不及格：\(lastFail)", false) }
        return (nil, "变体都穿不上：\(lastDrop ?? "温度不合适")", false)
    }

    /// 任务六：锚点匹配度。主件和外套逐件：0.4 + 0.35×颜色分 + 0.25×子类分；取平均，场景对不上 ×0.85。
    /// 颜色分 = max(0, 1 − ΔE/30)，锚点没写颜色记 1；子类分：命中或锚点没写子类记 1，否则 0。
    static func matchDegree(_ chosen: [(AnchorPiece, Item)], anchor: InspirationAnchor, occasion: Occasion) -> Double {
        let core = chosen.filter { $0.0.isMain || $0.0.family == .outer }
        guard !core.isEmpty else { return 0 }
        let scores = core.map { pair -> Double in
            let (p, i) = pair
            let colour = p.colourHex.map {
                max(0, 1 - ColorScience.ciede2000(ColorScience.lab(hex: $0), ColorScience.lab(hex: i.color)).e00 / 30)
            } ?? 1
            let t = ItemAttrs.text(i)
            let sub: Double = p.subtype.isEmpty || p.subtype.contains(where: { $0.contains(where: t.contains) }) ? 1 : 0
            return 0.4 + 0.35 * colour + 0.25 * sub
        }
        var m = scores.reduce(0, +) / Double(scores.count)
        if !anchor.scene.contains(where: { AnchorRanker.occasions(for: $0).contains(occasion) }) { m *= 0.85 }
        return m
    }

    // MARK: 第 5 步：挑选

    static func dominantColour(_ l: FiveLook) -> LabColor? {
        let g = SixScore.garments(l.items)
        let biggest = g.max { SixScore.area($0, in: l.items) < SixScore.area($1, in: l.items) }
        return biggest.map(SixScore.lab)
    }

    /// 任务三：首页两个按钮都必须给 2 套。锚点只凑出 0–1 套（或两套差别不明显）时，
    /// 从兜底候选里补一套：和已有的下装/外套/主色明显不同，主色差尽量大；锁定单品必须在里面。
    static func fillToTwo(_ run: FiveRun, fallback: [FiveLook], lockedId: String?) -> FiveRun {
        var out = run
        if out.looks.count >= 2, !distinct(out.looks[0], out.looks[1]) { out.looks = [out.looks[0]] }
        // 任务三：两个按钮都只给 2 套（select 最多挑 3 套，按排名取前两套）。
        if out.looks.count > 2 { out.looks = Array(out.looks.prefix(2)) }
        guard out.looks.count < 2 else { return out }
        let usedAnchors = Set(out.looks.compactMap { $0.anchor?.id })
        var pool = fallback.filter { f in
            (lockedId == nil || f.items.contains { $0.id == lockedId })
                && (f.anchor.map { !usedAnchors.contains($0.id) } ?? true)
                && !out.looks.contains { !distinct($0, f) }
        }
        while out.looks.count < 2, !pool.isEmpty {
            let c0 = out.looks.first.flatMap(dominantColour)
            func gain(_ l: FiveLook) -> Double {
                let gap = c0.flatMap { c in dominantColour(l).map { ColorScience.ciede2000(c, $0).e00 } } ?? 0
                return gap + l.result.total * 0.2
            }
            guard let pick = pool.max(by: { gain($0) < gain($1) }) else { break }
            out.looks.append(pick)
            out.log.append("⑥ 补足第 \(out.looks.count) 套（\(pick.anchor?.style ?? "衣橱兜底，无锚点")）")
            pool.removeAll { !distinct($0, pick) }
        }
        return out
    }

    /// Bottom, coat or main colour clearly different.
    static func distinct(_ a: FiveLook, _ b: FiveLook) -> Bool {
        let bottomA = a.items.first { $0.slot == .bottom || $0.isOnePiece }?.id
        let bottomB = b.items.first { $0.slot == .bottom || $0.isOnePiece }?.id
        if bottomA != bottomB { return true }
        let outerA = a.items.first { $0.slot == .outer }?.id
        let outerB = b.items.first { $0.slot == .outer }?.id
        if outerA != outerB { return true }
        if let ca = dominantColour(a), let cb = dominantColour(b), ColorScience.ciede2000(ca, cb).e00 > 15 { return true }
        return false
    }

    static func select(_ looks: [FiveLook], max count: Int = 3) -> (looks: [FiveLook], belowBar: Bool) {
        let sorted = looks.sorted { $0.rank > $1.rank }
        let above = sorted.filter { $0.result.total > bar }
        guard !above.isEmpty else { return (Array(sorted.prefix(2)), true) }
        // 场景或意图对得上的锚点先选，不够再用其余的补。
        let ordered = above.filter { $0.fit > 0 } + above.filter { $0.fit <= 0 }
        var out: [FiveLook] = []
        for l in ordered where out.count < count {
            if out.contains(where: { $0.anchor?.id != nil && $0.anchor?.id == l.anchor?.id }) { continue }
            if out.contains(where: { !distinct($0, l) }) { continue }
            out.append(l)
        }
        return (out.sorted { $0.rank > $1.rank }, false)
    }

    // MARK: 11：疲劳 / 敏感期

    static func isHeel(_ i: Item) -> Bool {
        i.slot == .shoes && (i.tags.contains("stiletto") || ["高跟", "细跟", "尖头高"].contains(where: i.name.contains))
    }
    static func isTight(_ i: Item) -> Bool {
        guard i.slot == .bottom else { return false }
        return i.fitExtreme == "tight" || ["紧身", "打底裤", "瑜伽裤", "鲨鱼裤", "legging"].contains(where: ItemAttrs.text(i).contains)
    }
    /// 三层以上叠穿
    static func tiring(_ items: [Item]) -> Bool {
        items.filter { ($0.slot == .top && !$0.isOnePiece) || $0.slot == .outer }.count >= 3
    }
    static func comfortBonus(_ items: [Item], input: FiveInput) -> Double {
        var b = 0.0
        if let t = input.styleTrack { b += StyleProfileEngine.lookBonus(items, track: t) }
        if input.fatigue {
            if let s = items.first(where: { $0.slot == .shoes }), !isHeel(s) { b += 1.5 }
            b += Double(items.filter { $0.slot != .acc && ItemAttrs.resolve($0).fit == "loose" }.count) * 0.7
        }
        if input.sensitive {
            if let bottom = items.first(where: { $0.slot == .bottom || $0.isOnePiece }), ColorScience.lab(hex: bottom.color).l < 35 { b += 1.5 }
            b += Double(items.filter { $0.slot != .acc && ItemAttrs.resolve($0).fit == "loose" }.count) * 0.7
            b += items.filter { $0.slot == .top || $0.slot == .outer }.map(Warmth.value).reduce(0, +) * 0.3
        }
        return b
    }

    // MARK: 11：配饰决策 + 细节卡

    static func decorate(_ look: FiveLook, pool: [Item], input: FiveInput) -> FiveLook {
        var l = look
        var pack = AccPack()
        if var acc = input.acc {
            acc.hints += look.hints
            let (items, p) = AccessoryMount.decide(items: look.items, pool: pool, ctx: acc, six: input.ctx, anchor: look.anchor)
            pack = p
            if items.count != look.items.count {
                l.items = items
                l.result = SixScore.score(items, input.ctx)
            }
            pack.sock = SockAdvisor.advise(items: l.items, occasion: input.occasion, male: input.isMale,
                                           warmest: input.city.isUnknown ? nil : input.city.warmest,
                                           sporty: ["运动", "健身", "跑步"].contains(where: acc.text.contains))
        }
        pack.scene = input.occasion.rawValue
        // 任务六：技巧优先取技巧库里和这套单品对得上的一条，库里没有再用锚点贴士第一句。
        let tipKey = input.dateKey + (look.anchor?.id ?? "")
        if let tip = StyleTipLibrary.pick(for: l.items, seed: tipKey,
                                             prefer: input.ctx.armStatus == "short" ? "CUFF" : nil, male: input.isMale,
                                             occasion: input.occasion,
                                             body: .init(input.ctx, male: input.isMale)) {
            // 任务九：文案数组里按种子抽一条，生成时定下，随存档固化。
            pack.technique = tip.text(seed: tipKey)
            pack.techniqueId = tip.id
            pack.techniqueTag = tip.actionTag
            pack.techniquePrompt = tip.imagePromptModifier
            pack.techniqueAvoid = tip.avoidPrompt
        } else {
            pack.technique = AccessoryMount.technique(look.anchor)
        }
        if input.fatigue { pack.hints.append("今天不如穿得舒服一点，给身体放个假。") }
        if input.sensitive { pack.hints.append("这几天身体可能比较敏感，为你推荐了最舒适安心的搭配。") }
        if look.styleRelaxed, let g = input.styleGroup {
            pack.relaxNote = StyleElements.note(group: g, occasion: input.occasion, occasionText: input.occasionText,
                                                used: StyleElements.used(l.items, g),
                                                wardrobeHas: pool.contains { StyleElements.has($0, g) })
        }
        if let n = look.degradeNote, pack.degradeNote == nil { pack.degradeNote = n }
        if !look.subs.isEmpty, pack.subs == nil { pack.subs = look.subs }
        l.pack = pack
        return l
    }

    // MARK: Run

    /// 并行试穿一批锚点，结果按输入顺序返回（map 是纯函数，同输入同输出）。
    static func parallelMap(_ ranked: [AnchorRanker.Ranked], pool: [Item], input: FiveInput) -> [(FiveLook?, String)] {
        if ranked.count < 4 { return ranked.map { map($0.anchor, pool: pool, input: input) } }
        let box = MapBox(count: ranked.count)
        DispatchQueue.concurrentPerform(iterations: ranked.count) { i in
            box.set(i, map(ranked[i].anchor, pool: pool, input: input))
        }
        return box.values
    }

    static func run(_ input: FiveInput) -> FiveRun {
        // Explicit locks can bypass temperature filters, never the user's underwear restriction.
        if let id = input.lockedItemId, input.items.contains(where: { $0.id == id && $0.isUnderlayerOnly }) {
            return FiveRun(looks: [], belowBar: false, log: ["锁定单品仅作贴身内衣，请重新选择"])
        }
        var log: [String] = []
        let rule = OccasionBook.rule(input.occasion)
        log.append("① 场景：\(input.occasion.rawValue)（正式度 \(rule.formality)），意图：\(input.intent?.rawValue ?? "未选")，体感 \(input.city.isUnknown ? "未知" : "\(input.city.coldest)–\(input.city.warmest)°")")

        var pool: [Item] = []
        var removed: [String: Int] = [:]
        for i in input.items {
            if input.avoid.contains(i.id) && i.id != input.lockedItemId { removed["今天不想穿", default: 0] += 1; continue }
            if input.fatigue && (isHeel(i) || isTight(i)) && i.id != input.lockedItemId { removed["今天想舒服点", default: 0] += 1; continue }
            if i.userDisliked == true && i.id != input.lockedItemId { removed["多次不想穿", default: 0] += 1; continue }
            let why = input.degrade >= 2 ? rejectBasic(i, city: input.city) : reject(i, rule: rule, city: input.city)
            if let why { removed[why, default: 0] += 1 } else { pool.append(i) }
        }
        let removedText = removed.sorted { $0.value > $1.value }.map { "\($0.key) \($0.value)" }.joined(separator: "，")
        log.append("② 硬过滤：\(input.items.count) 件 → 可用 \(pool.count) 件" + (removedText.isEmpty ? "" : "（剔除：\(removedText)）"))

        // 10.0：锁定单品若只因温度被剔，仍放回池子（卡片提醒）；场景/正式不合适由 Store 在生成前拦下。
        if let lid = input.lockedItemId, let locked = input.items.first(where: { $0.id == lid }), !pool.contains(where: { $0.id == lid }) {
            if let why = reject(locked, rule: rule, city: input.city), !why.contains("场景禁止"), !why.contains("不够正式"), why != "洗护中", why != "不在衣橱" {
                pool.append(locked)
                log.append("   锁定单品「\(locked.name)」不合温度（\(why)），仍放入")
            }
        }
        // 10.0 第二批：性别过滤 + 局部细节锚点不进推荐池
        let male = input.isMale
        let gendered = input.anchors.filter { $0.genderOK(male: male) && !$0.isDetail }
        var styleRelaxed = false
        var anchorPool = gendered
        var mapInput = input
        if let g = input.styleGroup {
            let hard = gendered.filter { a in a.inStyleGroup(g) && a.scene.contains(where: { AnchorRanker.occasions(for: $0).contains(input.occasion) }) }
            if !hard.isEmpty {
                // 硬条件优先；不足时在 ranked 里仍会排序，这里只在硬集为空时放宽风格保目的
                anchorPool = hard
            } else {
                let purposeOnly = gendered.filter { $0.scene.contains(where: { AnchorRanker.occasions(for: $0).contains(input.occasion) }) }
                anchorPool = purposeOnly.isEmpty ? gendered : purposeOnly
                styleRelaxed = true
                mapInput.relaxStyle = g
                log.append("   风格「\(g)」凑不到对目的的锚点，放宽风格保目的")
            }
        }
        let lockedForRank = input.lockedItemId.flatMap { lid in input.items.first { $0.id == lid } }
        // 12-13 男士休闲批：锚点变多后只看前 8 条会把能提供第二套的锚点顶掉，管线改看全部候选，
        // 排序不变，只在前几条套路雷同时往后找差别明显的第二套。
        let ranked = AnchorRanker.rank(anchorPool, occasion: input.occasion, intent: input.intent,
                                       coldest: input.city.isUnknown ? nil : input.city.coldest,
                                       warmest: input.city.isUnknown ? nil : input.city.warmest,
                                       dateKey: input.dateKey, limit: anchorPool.count, style: input.styleTrack, locked: lockedForRank, secondary: input.secondaryIntents)
        log.append("③ 锚点前 \(ranked.count)：" + ranked.map { "\($0.anchor.style) \(String(format: "%.1f", $0.score))" }.joined(separator: "，"))

        var looks: [FiveLook] = []
        // 正式场合只用对得上的锚点，不拿运动、街头去凑。
        let formal = input.occasion == .interview || rule.formality >= 4
        let usable = formal && ranked.contains(where: { $0.score > 0 }) ? ranked.filter { $0.score > 0 } : ranked
        if usable.count < ranked.count { log.append("   正式场合只用对得上的 \(usable.count) 个锚点") }
        // 12-13 提速（结果不变）：select 先在对得上场景/意图（score>0）的锚点里挑满 3 套，
        // 已经挑满时后面 score≤0 的锚点不可能进结果，不再逐条试穿。
        // 每条锚点的试穿互不依赖，分层并行算好，再按原顺序逐条收，日志和结果与串行一致。
        let cut = usable.firstIndex { $0.score <= 0 } ?? usable.count
        var mapped = parallelMap(Array(usable[..<cut]), pool: pool, input: mapInput)
        for (ri, r) in usable.enumerated() {
            if ri == cut {
                let (p, b) = select(looks)
                if !b, p.count >= 3 {
                    log.append("   对得上的锚点已凑够 3 套，其余 \(usable.count - ri) 条不再试穿")
                    break
                }
                mapped += parallelMap(Array(usable[cut...]), pool: pool, input: mapInput)
            }
            let (look, note) = mapped[ri]
            log.append("④ \(r.anchor.style)：\(note)")
            if var look {
                look.fit = r.score
                if styleRelaxed { look.styleRelaxed = true }
                looks.append(look)
                log.append("   " + look.mapping.joined(separator: "；"))
                log.append("   " + SixDim.allCases.map { look.result.line($0) }.joined(separator: " | "))
            }
        }
        var (picked, below) = select(looks)
        // 无专属锚点兜底：风格锚点凑不够两套时，只用对得上目的的锚点补，并加风格元素权重。
        if let g = input.styleGroup, !styleRelaxed, picked.count < 2 {
            let used = Set(looks.compactMap { $0.anchor?.id })
            let extra = gendered.filter { a in !used.contains(a.id) && !a.inStyleGroup(g)
                && a.scene.contains(where: { AnchorRanker.occasions(for: $0).contains(input.occasion) }) }
            var relaxInput = input; relaxInput.relaxStyle = g
            let extraRanked = AnchorRanker.rank(extra, occasion: input.occasion, intent: input.intent,
                                                coldest: input.city.isUnknown ? nil : input.city.coldest,
                                                warmest: input.city.isUnknown ? nil : input.city.warmest,
                                                dateKey: input.dateKey, limit: extra.count, style: input.styleTrack, locked: lockedForRank, secondary: input.secondaryIntents)
            var more = looks
            for r in extraRanked {
                let (look, note) = map(r.anchor, pool: pool, input: relaxInput)
                log.append("④' \(r.anchor.style)（保目的）：\(note)")
                if var look { look.fit = r.score; look.styleRelaxed = true; more.append(look) }
            }
            if picked.isEmpty {
                let (p2, b2) = select(more)
                if !p2.isEmpty { picked = p2; below = b2; styleRelaxed = true }
            } else {
                // 12-13 三改：风格套已有时它始终排第一，只拿保目的的套补在后面；
                // 放宽标记只打在补上的那套上，风格套不写“没找到完全匹配”。
                let (pe, _) = select(Array(more.dropFirst(looks.count)))
                if let add = pe.first(where: { e in picked.allSatisfy { $0.anchor?.id != e.anchor?.id && distinct($0, e) } }) {
                    picked.append(add)
                    log.append("   风格套只有 \(picked.count - 1) 套，补一套保目的的：\(add.anchor?.style ?? "")")
                }
            }
        }
        // 疲劳时正式场合凑不出：退回正常推荐。
        if picked.isEmpty && input.fatigue {
            var normal = input; normal.fatigue = false
            log.append("   疲劳过滤后凑不出，退回正常推荐")
            var r = run(normal)
            r.log = log + r.log
            return r
        }
        picked = picked.map { decorate($0, pool: pool, input: input) }
        if picked.isEmpty {
            log.append("⑤ 没有一套能通过，交给兜底")
        } else if below {
            log.append("⑤ 都不到 \(Int(bar)) 分，只给最高的一套：\(picked[0].anchor?.style ?? "") \(picked[0].result.points) 分")
        } else {
            log.append("⑤ 输出 \(picked.count) 套：" + picked.map { "\($0.anchor?.style ?? "") \($0.result.points)" }.joined(separator: "，"))
        }
        if picked.isEmpty, !input.excluding.isEmpty {
            var retry = input; retry.excluding = []
            log.append("   今天已生成过的整套都排除后没有新组合，退回重新推荐")
            var r = run(retry)
            r.log = log + r.log
            return r
        }
        // 12-13 五改：降级安全阀。凑不出套时先只放宽风格保场景正式度，再放宽正式度/禁忌保保暖，
        // 每降一级都如实标注；递进到第 2 层仍为空才算真凑不出（衣橱本身缺成套单品），交给 Store 说明。
        if picked.isEmpty, input.degrade < 2 {
            if input.degrade == 0, input.styleGroup != nil {
                var n = input; n.styleGroup = nil; n.degrade = 1
                log.append("⑥ 降级第 1 层：放宽风格，只保场景正式度重跑")
                var r = run(n)
                r.log = log + r.log
                if !r.looks.isEmpty {
                    return annotateDegraded(r, note: "按场景为你保底搭配（所选风格暂时凑不出，已放宽）。")
                }
                picked = []
            }
            if input.degrade <= 1 {
                var n = input; n.styleGroup = nil; n.degrade = 2
                log.append("⑥ 降级第 2 层：放宽正式度与禁忌，只保保暖温度重跑")
                var r = run(n)
                r.log = log + r.log
                if !r.looks.isEmpty {
                    return annotateDegraded(r, note: degradeNoteText(input))
                }
            }
        }
        return FiveRun(looks: picked, belowBar: below, log: log, styleRelaxed: styleRelaxed)
    }

    /// Fallback when no anchor maps: the old ranker's candidates, scored and chosen by the new rules.
    static func scoreFallback(_ outfits: [[Item]], ctx: SixContext, input: FiveInput? = nil) -> FiveRun {
        let looks = outfits.compactMap { o -> FiveLook? in
            guard !o.contains(where: { $0.isUnderlayerOnly }) else { return nil }
            // 兜底也先剥掉决策流管的配饰，再统一决策。
            let base = input?.acc != nil ? o.filter { !Jewelry.isDecided($0) } : o
            let r = SixScore.score(base, ctx)
            return r.fail == nil ? FiveLook(anchor: nil, items: base, result: r, mapping: []) : nil
        }
        func done(_ ls: [FiveLook]) -> [FiveLook] {
            guard let input else { return ls }
            let pool = input.items.filter { $0.inRecPool && $0.userDisliked != true && !input.avoid.contains($0.id) }
            return ls.map { decorate($0, pool: pool, input: input) }
        }
        // No anchor: still keep the picks distinct.
        let sorted = looks.sorted { $0.result.total > $1.result.total }
        let above = sorted.filter { $0.result.total > bar }
        if above.isEmpty { return FiveRun(looks: done(Array(sorted.prefix(2))), belowBar: true, log: ["⑤ 兜底：都不到 75 分"]) }
        var out: [FiveLook] = []
        for l in above where out.count < 3 && !out.contains(where: { !distinct($0, l) }) { out.append(l) }
        return FiveRun(looks: done(out), belowBar: false, log: ["⑤ 兜底：输出 \(out.count) 套"])
    }

    /// 规则引擎给推荐理由：最高分和最低分的一维。
    static func ruleReason(_ look: FiveLook, belowBar: Bool) -> String {
        let r = look.result
        var parts: [String] = []
        if let best = r.best, let top = best.lines.filter({ $0.delta > 0 }).max(by: { $0.delta < $1.delta }) {
            parts.append("\(best.dim.short)最出彩：\(top.text)")
        }
        if let weak = r.weakest, let worst = weak.lines.filter({ $0.delta < 0 }).min(by: { $0.delta < $1.delta }) {
            parts.append("\(weak.dim.short)弱一些：\(worst.text)" + (fixHint(worst.text).map { "，\($0)" } ?? ""))
        }
        if belowBar {
            parts.insert("今天衣橱里没有超过 75 分的组合，这是最高的一套（\(r.points) 分）", at: 0)
        }
        return parts.isEmpty ? "各项都在及格线上，没有明显短板。" : parts.joined(separator: "；") + "。"
    }

    static func fixHint(_ text: String) -> String? {
        if text.contains("颜色") && text.contains("杂乱") { return "换一件和主色同色系的单品会更干净" }
        if text.contains("上下都宽松") { return "换一条修身的下装或把上衣塞进去" }
        if text.contains("上下都紧") { return "换一条阔腿或直筒下装" }
        if text.contains("堆积") || text.contains("拖地") { return "裤脚挽一折会利落很多" }
        if text.contains("胯") || text.contains("膝盖") { return "换一件更短或过膝的外套" }
        if text.contains("高领") { return "领口可以翻下来或换圆领" }
        if text.contains("没有层次") { return "换一件深浅或材质不同的单品" }
        if text.contains("调性") || text.contains("运动鞋") { return "换一双和衣服同样正式的鞋" }
        if text.contains("焦点") { return "加一条丝巾或项链做焦点" }
        return nil
    }
}
