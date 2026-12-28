import Foundation

/// 9.0 新六维评分，完全按用户给的规格。
/// 每一维从 60 分起算，加分按满额比例推向 100，扣分直接扣，限定在 0–100；总分 = 各维 × 权重之和。
/// 任何“直接不及格”项触发，整套作废（`fail` 不为空）。字段缺失的规则不加不扣。
nonisolated enum SixDim: String, CaseIterable, Identifiable, Sendable {
    case proportion, colour, silhouette, scene, body, detail

    var id: String { rawValue }

    var label: String {
        switch self {
        case .proportion: "比例与合身"
        case .colour: "色彩策略"
        case .silhouette: "廓形与量感"
        case .scene: "场景适配"
        case .body: "身材修饰"
        case .detail: "细节与配饰"
        }
    }

    var short: String {
        switch self {
        case .proportion: "比例"
        case .colour: "色彩"
        case .silhouette: "廓形"
        case .scene: "场景"
        case .body: "身材"
        case .detail: "细节"
        }
    }

    var weight: Double {
        switch self {
        case .proportion: 0.25
        case .colour: 0.25
        case .silhouette: 0.20
        case .scene: 0.15
        case .body: 0.10
        case .detail: 0.05
        }
    }
}

nonisolated struct SixLine: Sendable, Hashable, Codable {
    var text: String
    var delta: Int
}

nonisolated struct SixDimScore: Sendable, Hashable {
    var dim: SixDim
    var score: Double
    var lines: [SixLine]
    var plusMax: Int
    var note: String?
}

nonisolated struct SixResult: Sendable, Hashable {
    var dims: [SixDimScore]
    var fail: String?

    var total: Double { dims.reduce(0) { $0 + $1.score * $1.dim.weight } }
    var points: Int { Int(total.rounded()) }
    var passed: Bool { fail == nil }

    func dim(_ d: SixDim) -> SixDimScore { dims.first { $0.dim == d } ?? SixDimScore(dim: d, score: 60, lines: [], plusMax: 0) }

    /// "比例 88：塞衣角 +10，九分露踝 +10，外套到胯 -10"
    func line(_ d: SixDim) -> String {
        let s = dim(d)
        let parts = s.lines.map { "\($0.text) \($0.delta > 0 ? "+" : "")\($0.delta)" }
        return "\(d.short) \(Int(s.score.rounded()))" + (parts.isEmpty ? "" : "：" + parts.joined(separator: "，"))
    }

    /// The best and the weakest dimension, for the reason.
    var best: SixDimScore? { dims.filter { !$0.lines.isEmpty }.max { $0.score < $1.score } }
    var weakest: SixDimScore? { dims.min { $0.score < $1.score } }
}

nonisolated struct SixContext: Sendable {
    var occasion: Occasion
    var intent: DayIntent?
    var height: Int?
    var bust: Int?
    var waist: Int?
    var hips: Int?
    var coldest: Int?
    /// 用户勾的体型痛点（petite / legs / shoulders / belly / pear / apple），和尺寸推断合在一起用。
    var pains: [String] = []
    /// 任务七：由客观数字推算的比例与身形，只在后台用，界面不显示。
    var legStatus: String = "standard"
    var armStatus: String = "standard"
    var shape: String?

    var formality: Int { OccasionBook.rule(occasion).formality }
    var isFormal: Bool { occasion == .interview || formality >= 4 }

    var isPear: Bool {
        if pains.contains("pear") || shape == "pear" { return true }
        if let h = hips, let b = bust { return h - b >= 6 } else { return false }
    }
    var isApple: Bool {
        if pains.contains("apple") || pains.contains("belly") || shape == "apple" { return true }
        guard let w = waist, let h = hips, h > 0 else { return false }
        return Double(w) / Double(h) >= 0.85
    }
    var isPetite: Bool { pains.contains("petite") || (height ?? 999) < 160 }
    var wideShoulders: Bool { pains.contains("shoulders") }
    var legsNotStraight: Bool { pains.contains("legs") }
    var hasShapeData: Bool { !pains.isEmpty || shape != nil || height != nil || (bust != nil && hips != nil) || (waist != nil && hips != nil) }
}

nonisolated enum SixScore {

    // MARK: Helpers

    private static func has(_ i: Item, _ words: [String]) -> Bool {
        let t = ItemAttrs.text(i)
        return words.contains { t.contains($0) }
    }

    static func lab(_ i: Item) -> LabColor { ColorScience.lab(hex: i.color) }
    static func dE(_ a: Item, _ b: Item) -> Double { ColorScience.ciede2000(lab(a), lab(b)).e00 }

    static func garments(_ o: [Item]) -> [Item] { o.filter { [.top, .bottom, .outer].contains($0.slot) } }

    /// Visible upper piece: the coat, else the outermost top.
    static func upper(_ o: [Item]) -> Item? {
        if let outer = o.first(where: { $0.slot == .outer }) { return outer }
        let tops = o.filter { $0.slot == .top }
        return tops.first(where: Stylist.isLayerOver) ?? tops.last
    }

    /// short（无袖、短袖）/ mid（五分、七分、中袖）/ long；认不出返回 nil。
    static func sleeveLength(_ i: Item) -> String? {
        let t = (i.sleeve ?? "") + " " + i.name
        if ["七分", "五分", "中袖", "九分袖"].contains(where: t.contains) { return "mid" }
        if ["无袖", "短袖", "吊带", "背心"].contains(where: t.contains) { return "short" }
        if t.contains("长袖") { return "long" }
        if i.slot == .outer || Stylist.isShirt(i) { return "long" }
        return nil
    }

    static func isTuckable(_ i: Item) -> Bool {
        guard i.slot == .top, !i.isOnePiece else { return false }
        if i.tags.contains("short") || has(i, ["短款", "露脐", "短上衣"]) { return true }
        if Warmth.isHoodie(i) || Warmth.isThick(i) { return false }
        if ItemAttrs.resolve(i).fit == "loose" && !Stylist.isShirt(i) { return false }
        return Stylist.isShirt(i) || Stylist.isTee(i) || Stylist.isCami(i) || Stylist.isCardigan(i)
            || ItemAttrs.resolve(i).knit == "fine" || has(i, ["针织衫", "打底", "上衣"])
    }

    private static func finish(_ dim: SixDim, plus: Int, plusMax: Int, minus: Int, lines: [SixLine], note: String? = nil) -> SixDimScore {
        let ratio = plusMax > 0 ? Double(min(plus, plusMax)) / Double(plusMax) : 0
        let s = max(0, min(100, 60 + 40 * ratio - Double(minus)))
        return SixDimScore(dim: dim, score: s, lines: lines, plusMax: plusMax, note: note)
    }

    // MARK: Score

    // Only these two dimensions can veto a look. Both paths use the same checks, in order.
    static func eligibility(_ outfit: [Item], _ ctx: SixContext) -> (proportion: SixDimScore, scene: SixDimScore, fail: String?) {
        var fail: String?
        let p = proportion(outfit, ctx, fail: &fail)
        let sc = scene(outfit, ctx, fail: &fail)
        return (p, sc, fail)
    }

    static func score(_ outfit: [Item], _ ctx: SixContext) -> SixResult {
        let (p, sc, fail) = eligibility(outfit, ctx)
        let c = colour(outfit)
        let s = silhouette(outfit, ctx)
        let b = body(outfit, ctx)
        let d = detail(outfit)
        return SixResult(dims: [p, c, s, sc, b, d], fail: fail)
    }

    // MARK: 比例与合身 25%

    static func proportion(_ o: [Item], _ ctx: SixContext, fail: inout String?) -> SixDimScore {
        var plus = 0, plusMax = 0, minus = 0
        var lines: [SixLine] = []
        let bottom = o.first { $0.slot == .bottom }
        let dress = o.first { $0.isOnePiece }
        let hasBelt = o.contains(where: Stylist.isBelt)

        // 腰线
        plusMax += 10
        if let bottom {
            let a = ItemAttrs.resolve(bottom)
            if a.waistRise == "low" {
                minus += 15
                lines.append(SixLine(text: "低腰下装", delta: -15))
                fail = fail ?? "低腰下装，没有腰线"
            } else if a.waistRise == "high" {
                let tops = o.filter { $0.slot == .top }
                let visibleTop = tops.first(where: Stylist.isLayerOver) ?? tops.last
                if let t = visibleTop, isTuckable(t) {
                    plus += 10
                    lines.append(SixLine(text: t.tags.contains("short") ? "高腰配短上衣" : "高腰下装配塞衣角", delta: 10))
                }
            }
        } else if let dress {
            let a = ItemAttrs.resolve(dress)
            if a.waistRise == "none" && !hasBelt {
                minus += 15
                lines.append(SixLine(text: "连衣裙没有腰线", delta: -15))
                fail = fail ?? "连衣裙没有腰线，也没有腰带"
            } else if a.waistRise == "high" || (a.waistRise == "none" && hasBelt) {
                plus += 10
                lines.append(SixLine(text: hasBelt && a.waistRise == "none" ? "腰带系出腰线" : "收腰连衣裙", delta: 10))
            }
        }

        // 裤长
        if let bottom, ItemAttrs.isPants(bottom) {
            plusMax += 10
            switch ItemAttrs.resolve(bottom).legLength {
            case "cropped": plus += 10; lines.append(SixLine(text: "九分露踝", delta: 10))
            case "full": plus += 10; lines.append(SixLine(text: "裤长轻触鞋面", delta: 10))
            case "stacked": minus += 15; lines.append(SixLine(text: "裤脚堆积", delta: -15))
            case "floor": minus += 15; lines.append(SixLine(text: "裤长拖地", delta: -15))
            default: break
            }
        }

        // 外套长度
        if let outer = o.first(where: { $0.slot == .outer }) {
            plusMax += 5
            switch ItemAttrs.resolve(outer).coatLength {
            case "short": plus += 5; lines.append(SixLine(text: "短外套不过胯", delta: 5))
            case "long": plus += 5; lines.append(SixLine(text: "长外套过膝", delta: 5))
            case "hip": minus += 10; lines.append(SixLine(text: "外套卡在胯部", delta: -10))
            case "knee": minus += 10; lines.append(SixLine(text: "外套卡在膝盖", delta: -10))
            default: break
            }
        }

        // 任务七：腿身比偏短时，高腰版型优先（低腰上面已直接不及格）。文案只说衣服带来的效果。
        if ctx.legStatus == "short" {
            plusMax += 10
            let highWaist = (bottom.map { ItemAttrs.resolve($0).waistRise == "high" } ?? false)
                || (bottom == nil && dress.map { ItemAttrs.resolve($0).waistRise == "high" } ?? false)
            if highWaist {
                plus += 10
                lines.append(SixLine(text: "高腰版型完美优化了你的上下身比例，视觉拉长5公分", delta: 10))
            }
        }
        // 任务七：臂身比偏短时，中袖、七分袖露出手腕更轻盈；长袖交给“卷起袖口”技巧。
        if ctx.armStatus == "short", let up = upper(o), let sleeve = sleeveLength(up), sleeve != "short" {
            plusMax += 5
            if sleeve == "mid" {
                plus += 5
                lines.append(SixLine(text: "七分袖露出手腕，整体线条更轻盈利落", delta: 5))
            }
        }
        return finish(.proportion, plus: plus, plusMax: plusMax, minus: minus, lines: lines)
    }

    // MARK: 色彩策略 25%

    /// Colour groups: pieces within ΔE00 12 count as one colour.
    static func clusters(_ o: [Item]) -> [[Item]] {
        var groups: [[Item]] = []
        for i in o {
            if let idx = groups.firstIndex(where: { g in g.contains { dE($0, i) < 12 } }) {
                groups[idx].append(i)
            } else {
                groups.append([i])
            }
        }
        return groups
    }

    /// Rough share of the body each piece covers.
    static func area(_ i: Item, in o: [Item]) -> Double {
        let hasOuter = o.contains { $0.slot == .outer }
        switch i.slot {
        case .outer: return ItemAttrs.resolve(i).coatLength == "long" ? 0.5 : 0.4
        case .top:
            if i.isOnePiece { return hasOuter ? 0.35 : 0.6 }
            let tops = o.filter { $0.slot == .top && !$0.isOnePiece }
            if tops.count > 1, Stylist.isLayerBase(i) { return 0.05 }
            return hasOuter ? 0.15 : 0.3
        case .bottom: return Warmth.wearsShortSkirt([i]) ? 0.2 : 0.3
        case .shoes: return 0.06
        case .bag: return 0.05
        case .acc: return 0.02
        }
    }

    static func colour(_ o: [Item]) -> SixDimScore {
        var plus = 0, minus = 0
        var lines: [SixLine] = []
        let plusMax = 35
        let groups = clusters(o)

        // 三色原则
        if groups.count <= 3 {
            plus += 10
            lines.append(SixLine(text: "全身 \(groups.count) 种颜色", delta: 10))
        } else {
            minus += 15
            lines.append(SixLine(text: "全身 \(groups.count) 种颜色，杂乱", delta: -15))
        }

        // 6:3:1
        let total = o.reduce(0) { $0 + area($1, in: o) }
        if total > 0, groups.count >= 3 {
            let shares = groups.map { g in g.reduce(0) { $0 + area($1, in: o) } / total }.sorted(by: >)
            let rest = shares.dropFirst(2).reduce(0, +)
            if (0.45...0.78).contains(shares[0]), (0.15...0.42).contains(shares[1]), (0.02...0.2).contains(rest) {
                plus += 10
                lines.append(SixLine(text: "主辅点缀约 6:3:1", delta: 10))
            }
        }

        // 同色系层次
        let g = garments(o)
        if g.count >= 2 {
            var maxE = 0.0, maxL = 0.0
            for a in 0..<g.count { for b in (a + 1)..<g.count {
                let d = ColorScience.ciede2000(lab(g[a]), lab(g[b]))
                maxE = max(maxE, d.e00); maxL = max(maxL, abs(d.dL))
            } }
            if maxE < 22 {
                let attrs = g.map(ItemAttrs.resolve)
                let materialGap = Set(attrs.compactMap(\.sheen)).count > 1 || Set(attrs.compactMap(\.structure)).count > 1
                    || Set(g.compactMap { $0.fabric?.prefix(2) }).count > 1 || attrs.contains { $0.knit != nil } && attrs.contains { $0.knit == nil }
                if maxL >= 12 || materialGap {
                    plus += 10
                    lines.append(SixLine(text: maxL >= 12 ? "同色系靠深浅拉开层次" : "同色系靠材质拉开层次", delta: 10))
                } else if maxE < 8 {
                    minus += 5
                    lines.append(SixLine(text: "纯同色没有层次", delta: -5))
                }
            }
        }

        // 色彩呼应
        let hasOuter = o.contains { $0.slot == .outer }
        let echoPool = o.filter { [.shoes, .bag, .acc].contains($0.slot) || (hasOuter && $0.slot == .top && !$0.isOnePiece) }
        var echoed = false
        outer: for a in 0..<echoPool.count {
            for b in (a + 1)..<echoPool.count where echoPool[a].slot != echoPool[b].slot && dE(echoPool[a], echoPool[b]) < 10 {
                echoed = true
                lines.append(SixLine(text: "\(echoPool[a].slot.label)和\(echoPool[b].slot.label)颜色呼应", delta: 5))
                break outer
            }
        }
        if echoed { plus += 5 }
        return finish(.colour, plus: plus, plusMax: plusMax, minus: minus, lines: lines)
    }

    // MARK: 廓形与量感 20%

    static func silhouette(_ o: [Item], _ ctx: SixContext) -> SixDimScore {
        var plus = 0, plusMax = 0, minus = 0
        var lines: [SixLine] = []

        // 松紧平衡
        if let bottom = o.first(where: { $0.slot == .bottom }), let up = upper(o) {
            plusMax += 10
            let uf = ItemAttrs.resolve(up).fit, lf = ItemAttrs.resolve(bottom).fit
            if uf == "loose" && lf == "slim" { plus += 10; lines.append(SixLine(text: "上松下紧", delta: 10)) }
            else if uf == "slim" && lf == "loose" { plus += 10; lines.append(SixLine(text: "上紧下松", delta: 10)) }
            else if uf == "slim" && lf == "slim" { minus += 10; lines.append(SixLine(text: "上下都紧", delta: -10)) }
            else if uf == "loose" && lf == "loose" { minus += 10; lines.append(SixLine(text: "上下都宽松", delta: -10)) }
        }

        // 内薄外挺
        if let outer = o.first(where: { $0.slot == .outer }) {
            plusMax += 10
            let inner = o.filter { $0.slot == .top }
            let oa = ItemAttrs.resolve(outer)
            if inner.contains(where: Warmth.isThick), oa.fit == "slim" {
                minus += 10; lines.append(SixLine(text: "内搭厚、外套紧身", delta: -10))
            } else if !inner.isEmpty, !inner.contains(where: Warmth.isThick), oa.structure == "crisp" {
                plus += 10; lines.append(SixLine(text: "内薄外挺", delta: 10))
            }
        }

        // 领口留白
        let tops = o.filter { $0.slot == .top }
        if !tops.isEmpty {
            plusMax += 5
            let necks = tops.map { ItemAttrs.resolve($0).neckline }
            if necks.contains("turtle") { minus += 5; lines.append(SixLine(text: "高领堵住脖子", delta: -5)) }
            else if necks.contains("v") { plus += 5; lines.append(SixLine(text: "V 领留白", delta: 5)) }
            else if necks.contains("collar") { plus += 5; lines.append(SixLine(text: "翻领解开两颗扣", delta: 5)) }
        }
        return finish(.silhouette, plus: plus, plusMax: plusMax, minus: minus, lines: lines)
    }

    // MARK: 场景适配 15%

    static func isSlipper(_ i: Item) -> Bool { i.slot == .shoes && (i.tags.contains("slippers") || has(i, ["拖鞋", "人字拖", "洞洞鞋"])) }
    static func isSporty(_ i: Item) -> Bool {
        Warmth.isHoodie(i) || has(i, ["运动裤", "卫裤", "瑜伽裤", "束脚裤"]) || i.tags.contains("sweatpants")
    }
    static func isChunkySneaker(_ i: Item) -> Bool {
        i.slot == .shoes && (i.tags.contains("sneakers") || has(i, ["运动鞋", "老爹鞋", "跑鞋", "球鞋", "板鞋"]))
    }
    static func isExposed(_ o: [Item]) -> Bool {
        let tops = o.filter { $0.slot == .top }
        let covered = o.contains { $0.slot == .outer } || tops.count > 1
        if !covered, tops.contains(where: Stylist.isCami) { return true }
        return o.contains { has($0, ["露背", "露脐", "超短", "镂空", "透视"]) }
    }

    static func scene(_ o: [Item], _ ctx: SixContext, fail: inout String?) -> SixDimScore {
        var plus = 0, minus = 0
        var lines: [SixLine] = []
        let plusMax = 20
        let clothes = o.filter { [.top, .bottom, .outer].contains($0.slot) }

        // 硬性禁止
        if ctx.isFormal {
            var why: String?
            if o.contains(where: ItemAttrs.isShorts) { why = "短裤" }
            else if o.contains(where: isSlipper) { why = "拖鞋" }
            else if o.contains(where: { ItemAttrs.resolve($0).ripped }) { why = "破洞" }
            else if isExposed(o) { why = "过度暴露" }
            if let why {
                lines.append(SixLine(text: "\(ctx.occasion.rawValue)出现\(why)", delta: -20))
                minus += 20
                fail = fail ?? "\(ctx.occasion.rawValue)不能有\(why)"
            }
        }

        // 风格一致
        let avg = clothes.isEmpty ? Double(ctx.formality) : Double(clothes.reduce(0) { $0 + $1.formality }) / Double(clothes.count)
        switch ctx.occasion {
        case .commute, .client, .business, .interview:
            let formalPieces = o.filter { Stylist.isShirt($0) || Warmth.isBlazer($0) || has($0, ["西裤", "铅笔裙"]) || Stylist.isLeatherShoe($0) || ($0.slot != .acc && $0.formality >= 4) }
            if o.contains(where: isSporty) {
                minus += 10; lines.append(SixLine(text: "运动单品不合\(ctx.occasion.rawValue)", delta: -10))
            } else if formalPieces.count >= (ctx.occasion == .commute ? 1 : 2) {
                plus += 10; lines.append(SixLine(text: "有\(formalPieces.prefix(2).map(shortName).joined(separator: "、"))，合\(ctx.occasion.rawValue)", delta: 10))
            }
        case .date:
            let soft = o.filter { Stylist.isSkirt($0) || ItemAttrs.resolve($0).structure == "soft" || ItemAttrs.resolve($0).sheen == "glossy" || $0.accKind == .jewelry || ItemAttrs.resolve($0).knit == "fine" }
            if o.contains(where: isSporty) {
                minus += 10; lines.append(SixLine(text: "运动单品不够柔和", delta: -10))
            } else if soft.count >= 2 {
                plus += 10; lines.append(SixLine(text: "柔软有曲线，合约会", delta: 10))
            }
        case .party, .wedding, .casual:
            let d = abs(avg - Double(ctx.formality))
            if d <= 1 { plus += 10; lines.append(SixLine(text: "正式度合\(ctx.occasion.rawValue)", delta: 10)) }
            else if d >= 2 { minus += 10; lines.append(SixLine(text: "正式度和\(ctx.occasion.rawValue)差太多", delta: -10)) }
        }

        // 鞋包定调
        let tone = o.filter { $0.slot == .shoes || $0.slot == .bag }
        if !tone.isEmpty, !clothes.isEmpty {
            let gap = tone.map { abs(Double($0.formality) - avg) }.max() ?? 0
            let suitSneaker = o.contains(where: Warmth.isBlazer) && o.contains(where: isChunkySneaker)
            if gap >= 2 || suitSneaker {
                if ctx.intent == .bold {
                    lines.append(SixLine(text: "混搭鞋包（选了出挑，放行）", delta: 0))
                } else {
                    minus += 10; lines.append(SixLine(text: suitSneaker ? "西装配运动鞋" : "鞋包和衣服调性不一", delta: -10))
                }
            } else if gap <= 1 {
                plus += 10; lines.append(SixLine(text: "鞋包和衣服一个调性", delta: 10))
            }
        }
        return finish(.scene, plus: plus, plusMax: plusMax, minus: minus, lines: lines)
    }

    private static func shortName(_ i: Item) -> String {
        if Stylist.isShirt(i) { return "衬衫" }
        if Warmth.isBlazer(i) { return "西装" }
        if Stylist.isLeatherShoe(i) { return "皮鞋" }
        if i.name.contains("西裤") { return "西裤" }
        return i.name.count <= 6 ? i.name : String(i.name.suffix(4))
    }

    // MARK: 身材修饰 10%

    static func body(_ o: [Item], _ ctx: SixContext) -> SixDimScore {
        guard ctx.hasShapeData else {
            return finish(.body, plus: 0, plusMax: 0, minus: 0, lines: [], note: "身形数据没填，这一维按 60 计")
        }
        var plus = 0, plusMax = 0, minus = 0
        var lines: [SixLine] = []
        let bottom = o.first { $0.slot == .bottom }
        let up = upper(o)
        let tops = o.filter { $0.slot == .top }
        let outer = o.first { $0.slot == .outer }

        if ctx.isPear {
            plusMax += 5
            var good: String?
            if let up, let bottom, lab(up).l - lab(bottom).l >= 10 { good = "上浅下深，视觉重心自然上移" }
            else if let bottom, has(bottom, ["A字", "a字", "伞裙"]) { good = "A 字裙摆轻盈，下半身线条更流畅" }
            else if let bottom, has(bottom, ["阔腿"]) { good = "阔腿裤垂感好，腿部线条更流畅" }
            if let good { plus += 5; lines.append(SixLine(text: good, delta: 5)) }
            if let bottom, has(bottom, ["包臀", "铅笔裙"]) || (ItemAttrs.resolve(bottom).fit == "slim" && lab(bottom).l > 70) {
                minus += 10; lines.append(SixLine(text: "紧身包臀或浅色紧身款，线条不如有垂感的版型利落", delta: -10))
            }
        }
        if ctx.isApple {
            plusMax += 5
            let necks = tops.map { ItemAttrs.resolve($0).neckline }
            if necks.contains("v") || tops.contains(where: { ItemAttrs.resolve($0).knit == "fine" })
                || (outer.map { ItemAttrs.resolve($0).structure == "crisp" && ItemAttrs.resolve($0).fit != "slim" } ?? false) {
                plus += 5; lines.append(SixLine(text: "V 领、细针织或挺括外套，上身线条更舒展", delta: 5))
            }
            if necks.contains("turtle") || tops.contains(where: { ItemAttrs.resolve($0).knit == "chunky" })
                || tops.contains(where: { $0.tags.contains("short") && ItemAttrs.resolve($0).fit == "slim" }) {
                minus += 10; lines.append(SixLine(text: "高领、粗针织或紧身短上衣，上身显得厚重", delta: -10))
            }
        }
        if ctx.isPetite {
            plusMax += 5
            let coat = outer.map { ItemAttrs.resolve($0).coatLength }
            let highWaist = (bottom.map { ItemAttrs.resolve($0).waistRise == "high" } ?? false)
                || (o.first(where: \.isOnePiece).map { ItemAttrs.resolve($0).waistRise == "high" } ?? false)
            if coat == "short" { plus += 5; lines.append(SixLine(text: "短外套让比例更利落", delta: 5)) }
            else if highWaist { plus += 5; lines.append(SixLine(text: "高腰线拉长下身比例", delta: 5)) }
            else if let up, ItemAttrs.resolve(up).structure == "crisp" { plus += 5; lines.append(SixLine(text: "利落线条显得精神挺拔", delta: 5)) }
            let floorPants = bottom.map { ItemAttrs.resolve($0).legLength == "floor" } ?? false
            if (coat == "long" && !highWaist) || floorPants || o.contains(where: { has($0, ["大翻领"]) }) {
                minus += 10; lines.append(SixLine(text: floorPants ? "拖地裤长压低比例" : "超长无腰线或大翻领压低比例", delta: -10))
            }
        }
        if ctx.wideShoulders {
            plusMax += 5
            let necks = tops.map { ItemAttrs.resolve($0).neckline }
            if necks.contains("v") || o.contains(where: { has($0, ["插肩", "落肩"]) }) {
                plus += 5; lines.append(SixLine(text: "V 领或插肩、落肩，肩线更柔和", delta: 5))
            }
            if o.contains(where: { has($0, ["泡泡袖", "垫肩", "一字肩", "飞飞袖"]) }) {
                minus += 10; lines.append(SixLine(text: "泡泡袖、垫肩或一字肩把重点放在了肩部", delta: -10))
            }
        }
        if ctx.legsNotStraight, let bottom, !bottom.isOnePiece {
            plusMax += 5
            if has(bottom, ["阔腿", "直筒", "A字", "a字", "伞裙", "长裙"]) {
                plus += 5; lines.append(SixLine(text: "阔腿、直筒或长裙，腿部线条更流畅", delta: 5))
            }
            if ItemAttrs.resolve(bottom).fit == "slim" && has(bottom, ["紧身", "铅笔", "打底", "小脚"]) {
                minus += 10; lines.append(SixLine(text: "紧身小脚裤线条不如直筒利落", delta: -10))
            }
        }
        if plusMax == 0 {
            return finish(.body, plus: 0, plusMax: 0, minus: 0, lines: [], note: "你的比例很均衡，这一维按 60 计")
        }
        return finish(.body, plus: plus, plusMax: plusMax, minus: minus, lines: lines)
    }

    // MARK: 细节与配饰 5%

    static func isPatterned(_ i: Item) -> Bool { has(i, ["印花", "格纹", "格子", "条纹", "碎花", "波点", "豹纹", "图案"]) }

    static func detail(_ o: [Item]) -> SixDimScore {
        var plus = 0, minus = 0
        var lines: [SixLine] = []
        let g = garments(o)
        let basics = g.allSatisfy { !$0.isAccent && !isPatterned($0) }
        let finishing = o.filter { [.scarf, .jewelry, .belt].contains($0.accKind) }
        if basics, let f = finishing.first {
            plus += 5; lines.append(SixLine(text: "基础款加\(f.accKind?.label ?? "配饰")点缀", delta: 5))
        }
        let accents = o.filter(\.isAccent).count
        if accents >= 3 {
            minus += 5; lines.append(SixLine(text: "亮色到处都是", delta: -5))
        } else if accents == 0, !o.contains(where: { $0.slot == .acc }), !g.contains(where: isPatterned),
                  g.allSatisfy({ lab($0).chroma < 12 }) {
            minus += 5; lines.append(SixLine(text: "全身没有焦点", delta: -5))
        }
        return finish(.detail, plus: plus, plusMax: 5, minus: minus, lines: lines)
    }
}
