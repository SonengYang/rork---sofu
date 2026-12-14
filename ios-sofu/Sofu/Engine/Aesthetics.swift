import Foundation

/// Rules a stylist applies by eye, written as code: colour schemes, fabric balance and visual weight.
/// All on the phone; every line it returns is plain Chinese the user can read.
nonisolated enum Aesthetics {

    // MARK: - Shared

    static func isClothes(_ i: Item) -> Bool { [.top, .bottom, .outer].contains(i.slot) }

    /// Roughly how much of the body a piece covers when worn, for colour proportions.
    static func area(_ i: Item, in outfit: [Item]) -> Double {
        let hasOuter = outfit.contains { $0.slot == .outer }
        switch i.slot {
        case .outer: return 0.34
        case .top: return i.isOnePiece ? (hasOuter ? 0.36 : 0.6) : (hasOuter ? 0.16 : 0.3)
        case .bottom: return 0.3
        case .shoes: return 0.08
        case .bag: return 0.06
        case .acc:
            switch i.accKind {
            case .scarf: return 0.06
            case .hat: return 0.04
            case .tie: return 0.03
            case .belt: return 0.02
            default: return 0
            }
        }
    }

    /// Black, white, grey and the quiet earth tones (camel, khaki, beige) work as neutrals.
    static func isNeutral(_ l: LabColor) -> Bool {
        if l.chroma < 12 { return true }
        return l.chroma < 26 && (40...95).contains(l.hue) && (30...85).contains(l.l)
    }

    static func hueGap(_ a: Double, _ b: Double) -> Double {
        let d = abs(a - b).truncatingRemainder(dividingBy: 360)
        return d > 180 ? 360 - d : d
    }

    // MARK: - Colour scheme

    struct Scheme {
        var name: String
        var value: Double
        var line: String
    }

    private struct Patch {
        var item: Item
        var lab: LabColor
        var area: Double
    }

    /// Names the outfit's colour scheme and judges it: neutrals, one colour family, neutrals with one accent,
    /// neighbours, complements, or too many colours; then the 60/30/10 balance and the three-colour rule.
    static func scheme(_ outfit: [Item]) -> Scheme {
        let patches = outfit.compactMap { i -> Patch? in
            let a = area(i, in: outfit)
            return a > 0 ? Patch(item: i, lab: ColorScience.lab(hex: i.color), area: a) : nil
        }
        guard patches.count >= 2 else { return Scheme(name: "单色", value: 0.85, line: "一身一色，干净") }
        let total = patches.reduce(0) { $0 + $1.area }

        // Colour families (ΔE00 < 10 reads as the same colour).
        var families: [[Patch]] = []
        for p in patches.sorted(by: { $0.area > $1.area }) {
            if let k = families.firstIndex(where: { ColorScience.ciede2000($0[0].lab, p.lab).e00 < 10 }) {
                families[k].append(p)
            } else {
                families.append([p])
            }
        }
        let familyAreas = families.map { $0.reduce(0) { $0 + $1.area } / total }.sorted(by: >)
        let visibleFamilies = familyAreas.filter { $0 >= 0.05 }.count

        // Hue groups among the chromatic pieces (within 30° = one hue).
        let chromatic = patches.filter { !isNeutral($0.lab) }
        var hues: [[Patch]] = []
        for p in chromatic.sorted(by: { $0.area > $1.area }) {
            if let k = hues.firstIndex(where: { hueGap($0[0].lab.hue, p.lab.hue) < 30 }) {
                hues[k].append(p)
            } else {
                hues.append([p])
            }
        }
        func name(_ group: [Patch]) -> String { group.max(by: { $0.area < $1.area })?.item.colorName ?? "" }
        func share(_ group: [Patch]) -> Double { group.reduce(0) { $0 + $1.area } / total }

        var result: Scheme
        switch hues.count {
        case 0:
            let ls = patches.map(\.lab.l)
            let range = (ls.max() ?? 0) - (ls.min() ?? 0)
            result = range >= 25
                ? Scheme(name: "中性色", value: 0.92, line: "中性色一身，深浅分明，耐看不出错")
                : Scheme(name: "中性色", value: 0.78, line: "中性色深浅太接近，拉开一点明暗会更有精神")
        case 1:
            let g = hues[0]
            let s = share(g)
            if s >= 0.6 {
                let ls = g.map(\.lab.l)
                let range = (ls.max() ?? 0) - (ls.min() ?? 0)
                result = range >= 15
                    ? Scheme(name: "同色系", value: 0.95, line: "同一色系由深到浅，整身统一又有层次")
                    : Scheme(name: "同色系", value: 0.82, line: "同色同深浅，略平，靠面料拉开层次")
            } else if s <= 0.4 {
                result = Scheme(name: "点缀色", value: 0.96, line: "中性色打底，\(name(g))只做点缀，主次分明")
            } else {
                result = Scheme(name: "点缀色", value: 0.86, line: "中性色和\(name(g))各占一半，\(name(g))再少一点会更利落")
            }
        case 2:
            let a = hues[0], b = hues[1]
            let gap = hueGap(a[0].lab.hue, b[0].lab.hue)
            let ca = a.map(\.lab.chroma).max() ?? 0, cb = b.map(\.lab.chroma).max() ?? 0
            let ratio = max(share(a), share(b)) / max(0.01, min(share(a), share(b)))
            if gap <= 60 {
                result = Scheme(name: "邻近色", value: 0.9, line: "\(name(a))和\(name(b))是邻近色，过渡柔和")
            } else if gap >= 150 {
                result = (min(ca, cb) < 30 || ratio >= 2)
                    ? Scheme(name: "互补色", value: 0.86, line: "\(name(a))和\(name(b))互补，一主一次，醒目不刺眼")
                    : Scheme(name: "互补色", value: 0.58, line: "\(name(a))和\(name(b))互补又面积相当，对比太冲")
            } else if min(ca, cb) < 25 {
                result = Scheme(name: "撞色", value: 0.8, line: "\(name(a))和\(name(b))撞色，但一方很柔和，不突兀")
            } else {
                result = Scheme(name: "撞色", value: 0.6, line: "\(name(a))和\(name(b))两种颜色互相抢戏")
            }
        default:
            result = Scheme(name: "多色", value: 0.45, line: "彩色超过两种，整身显杂，留一个就好")
        }

        // Three-colour rule and the 60/30/10 balance.
        if visibleFamilies > 3 {
            result.value -= 0.08 * Double(visibleFamilies - 3)
            if result.value > 0.6 { result.line += "；全身颜色超过三种，略多" }
        }
        if let lead = familyAreas.first {
            if lead >= 0.5 {
                result.value += 0.02
            } else if lead < 0.38 && visibleFamilies >= 3 {
                result.value -= 0.08
                if result.value > 0.6 { result.line += "；几种颜色面积差不多，缺一个主色" }
            }
        }
        result.value = max(0, min(1, result.value))
        return result
    }

    // MARK: - Fabric

    enum Finish: String {
        case sheen, smooth, matte, textured, puffy, sporty

        var label: String {
            switch self {
            case .sheen: "光泽"
            case .smooth: "顺滑"
            case .matte: "哑光"
            case .textured: "肌理"
            case .puffy: "蓬松"
            case .sporty: "运动感"
            }
        }
    }

    struct Fabric {
        var weight: Int        // 1 很轻薄 … 5 很厚重
        var finish: Finish
        var refined: Bool
        var sporty: Bool
        var denim: Bool
        var known: Bool
    }

    /// Ordered: the more specific word first.
    private static let fabricTable: [(words: [String], weight: Int, finish: Finish, refined: Bool, sporty: Bool)] = [
        (["真丝", "丝绸", "桑蚕丝", "缎", "醋酸", "silk", "satin"], 1, .sheen, true, false),
        (["雪纺", "天丝", "莫代尔", "chiffon"], 1, .smooth, true, false),
        (["羽绒", "棉服", "棉衣", "面包服", "down"], 5, .puffy, false, true),
        (["摇粒绒", "抓绒", "羊羔毛", "fleece"], 4, .puffy, false, true),
        (["粗花呢", "花呢", "tweed"], 4, .textured, true, false),
        (["灯芯绒", "corduroy"], 4, .textured, false, false),
        (["麂皮", "suede"], 4, .textured, true, false),
        (["皮革", "真皮", "皮衣", "PU", "leather"], 4, .sheen, false, false),
        (["牛仔", "denim"], 3, .textured, false, false),
        (["卫衣", "毛圈", "hoodie"], 3, .matte, false, true),
        (["冲锋", "防风", "尼龙", "涤纶", "聚酯", "速干", "运动", "nylon"], 2, .sporty, false, true),
        (["粗针", "毛衣", "麻花"], 4, .textured, false, false),
        (["羊绒", "cashmere"], 3, .smooth, true, false),
        (["毛呢", "呢子", "呢", "羊毛", "wool"], 4, .textured, true, false),
        (["精纺", "西装", "西服", "blazer"], 3, .smooth, true, false),
        (["针织", "knit"], 3, .textured, false, false),
        (["亚麻", "麻", "linen"], 2, .textured, false, false),
        (["府绸", "牛津纺", "衬衫"], 2, .smooth, true, false),
        (["棉", "T恤", "T 恤", "cotton"], 2, .matte, false, false),
    ]

    static func fabric(_ i: Item) -> Fabric {
        let text = [i.fabric ?? "", i.name, i.styleName ?? ""].joined(separator: " ")
        var f = Fabric(weight: 3, finish: .matte, refined: false, sporty: false, denim: text.contains("牛仔"), known: false)
        if let hit = fabricTable.first(where: { row in row.words.contains { text.localizedCaseInsensitiveContains($0) } }) {
            f.weight = hit.weight
            f.finish = hit.finish
            f.refined = hit.refined
            f.sporty = hit.sporty
            f.known = true
        }
        if i.tags.contains("hoodie") { f.sporty = true }
        switch i.thickness {
        case "轻薄": f.weight -= 1
        case "厚实": f.weight += 1
        default: break
        }
        if let w = i.warmth, !f.known { f.weight = w }
        f.weight = max(1, min(5, f.weight))
        if i.fabric?.isEmpty == false { f.known = true }
        return f
    }

    struct Judgement {
        var value: Double
        var line: String
        var calibrated: Bool
    }

    /// Light against heavy, sheen against sport, denim on denim, and whether the textures play off each other.
    static func texture(_ outfit: [Item]) -> Judgement {
        let clothes = outfit.filter(isClothes)
        guard clothes.count >= 2 else { return Judgement(value: 0.85, line: "单件成身，面料简单", calibrated: true) }
        let fabrics = clothes.map { ($0, fabric($0)) }
        let known = fabrics.filter { $0.1.known }.count
        guard known >= 2 else { return Judgement(value: 0.75, line: "补充面料后更准", calibrated: false) }

        var value = 0.9
        var line = "面料轻重相当，搭在一起自然"
        func hit(_ v: Double, _ l: String) {
            if v < value { value = v; line = l }
        }

        // Finish variety: one contrast is the point; three or more loud ones is noise.
        let finishes = Set(fabrics.map { $0.1.finish })
        if finishes.count == 1 {
            value = 0.82; line = "几件衣服质感一样，偏平，换一件有肌理或光泽的更出彩"
        } else if finishes.count == 2 {
            let sorted = fabrics.sorted { $0.0.slot.rawValue < $1.0.slot.rawValue }
            if let a = sorted.first, let b = sorted.first(where: { $0.1.finish != a.1.finish }) {
                value = 1
                line = "\(a.0.name)的\(a.1.finish.label)配\(b.0.name)的\(b.1.finish.label)，质感有对比"
            }
        } else if finishes.isSuperset(of: [.sheen, .puffy]) || finishes.count >= 4 {
            hit(0.72, "质感种类太多，略杂")
        } else {
            value = 0.92; line = "几种质感交错，层次丰富"
        }

        // Season weight: very light next to very heavy.
        if let light = fabrics.min(by: { $0.1.weight < $1.1.weight }),
           let heavy = fabrics.max(by: { $0.1.weight < $1.1.weight }),
           heavy.1.weight - light.1.weight >= 3 {
            hit(0.6, "\(light.0.name)很轻薄、\(heavy.0.name)很厚重，季节感不统一")
        }
        // Layer order: the coat should not be lighter than what is under it.
        if let outer = fabrics.first(where: { $0.0.slot == .outer }),
           let top = fabrics.first(where: { $0.0.slot == .top }),
           outer.1.weight < top.1.weight - 1 {
            hit(0.68, "外套比里面那件还轻薄，层次倒置")
        }
        // Refined sheen next to sportswear.
        if let shiny = fabrics.first(where: { $0.1.refined && ($0.1.finish == .sheen || $0.1.finish == .smooth) }),
           let sport = fabrics.first(where: { $0.1.sporty && $0.0.id != shiny.0.id }) {
            hit(0.62, "\(shiny.0.name)的精致和\(sport.0.name)的运动感气质相冲")
        }
        // Denim on denim.
        let denims = fabrics.filter { $0.1.denim }
        if denims.count >= 2 {
            let d = ColorScience.ciede2000(ColorScience.lab(hex: denims[0].0.color), ColorScience.lab(hex: denims[1].0.color))
            if d.e00 < 6 {
                hit(0.66, "上下同色牛仔，像一套工装，深浅分开会更好")
            } else if value >= 0.9 {
                line = "两种深浅的牛仔叠在一起，随性有层次"
            }
        }
        return Judgement(value: value, line: line, calibrated: true)
    }

    // MARK: - Visual weight

    /// Where the eye lands: dark below steadies the figure, one focal point beats two, shoes that carry
    /// the trouser colour lengthen the leg.
    static func visualBalance(_ outfit: [Item]) -> Judgement {
        let upper = outfit.filter { $0.slot == .outer || ($0.slot == .top && !$0.isOnePiece) }
        let lower = outfit.filter { $0.slot == .bottom }
        let shoes = outfit.first { $0.slot == .shoes }

        func meanL(_ list: [Item]) -> Double? {
            let w = list.map { area($0, in: outfit) }
            let sum = w.reduce(0, +)
            guard sum > 0 else { return nil }
            return zip(list, w).reduce(0) { $0 + ColorScience.lab(hex: $1.0.color).l * $1.1 } / sum
        }

        var value = 0.85
        var line = "上下深浅接近，重心居中"
        if let u = meanL(upper), let l = meanL(lower) {
            let diff = u - l   // positive: lighter on top
            if diff > 10 {
                value = 1; line = "上浅下深，重心落在下面，人显得稳"
            } else if diff < -25 {
                if let s = shoes, ColorScience.lab(hex: s.color).l < 35 {
                    value = 0.88; line = "上深下浅，深色鞋把重心压住了"
                } else {
                    value = 0.72; line = "上深下浅，重心偏上，换双深色鞋能压住"
                }
            }
        } else if outfit.contains(where: \.isOnePiece) {
            value = 0.9; line = "一件式从上到下一条线，干净"
        }

        // Focal points: saturated pieces or ones marked as the accent.
        let focal = outfit.filter { i in
            area(i, in: outfit) > 0 && (i.isAccent || ColorScience.lab(hex: i.color).chroma > 42)
        }
        if focal.count >= 2 {
            value = min(value, 0.7); line = "\(focal[0].name)和\(focal[1].name)都抢眼，视线没处落"
        } else if let f = focal.first, f.slot == .top || f.slot == .outer || f.accKind == .scarf || f.accKind == .hat {
            if value >= 0.85 { value = min(1, value + 0.04); line = "亮点在上身，把视线引向脸" }
        }

        // Shoes in the trouser colour.
        if let s = shoes, let b = lower.first {
            let d = ColorScience.ciede2000(ColorScience.lab(hex: s.color), ColorScience.lab(hex: b.color))
            if d.e00 < 10 && value >= 0.85 {
                value = min(1, value + 0.05); line = "鞋和裤子同色相连，腿部线条更长"
            }
        }
        return Judgement(value: value, line: line, calibrated: true)
    }
}
