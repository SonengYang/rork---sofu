import Foundation

// MARK: - Colour science (sRGB → CIELAB, CIEDE2000)

nonisolated struct LabColor: Hashable, Sendable {
    var l: Double
    var a: Double
    var b: Double

    var chroma: Double { (a * a + b * b).squareRoot() }
    var hue: Double {
        var h = atan2(b, a) * 180 / .pi
        if h < 0 { h += 360 }
        return h
    }
}

nonisolated enum ColorScience {
    /// "#RRGGBB" exactly.
    static func isValidHex(_ hex: String) -> Bool {
        let s = hex.trimmingCharacters(in: .whitespacesAndNewlines)
        guard s.hasPrefix("#"), s.count == 7 else { return false }
        return s.dropFirst().allSatisfy { $0.isHexDigit }
    }

    /// sRGB hex (D65) → CIELAB.
    static func lab(hex: String) -> LabColor {
        var s = hex.trimmingCharacters(in: .whitespacesAndNewlines)
        if s.hasPrefix("#") { s.removeFirst() }
        guard s.count >= 6, let v = UInt32(s.prefix(6), radix: 16) else { return LabColor(l: 50, a: 0, b: 0) }
        let r = Double((v >> 16) & 0xFF) / 255
        let g = Double((v >> 8) & 0xFF) / 255
        let bl = Double(v & 0xFF) / 255
        func lin(_ c: Double) -> Double { c <= 0.04045 ? c / 12.92 : pow((c + 0.055) / 1.055, 2.4) }
        let R = lin(r), G = lin(g), B = lin(bl)
        let x = (R * 0.4124564 + G * 0.3575761 + B * 0.1804375) / 0.95047
        let y = (R * 0.2126729 + G * 0.7151522 + B * 0.0721750)
        let z = (R * 0.0193339 + G * 0.1191920 + B * 0.9503041) / 1.08883
        func f(_ t: Double) -> Double { t > 216.0 / 24389 ? cbrt(t) : (24389.0 / 27 * t + 16) / 116 }
        let fx = f(x), fy = f(y), fz = f(z)
        return LabColor(l: 116 * fy - 16, a: 500 * (fx - fy), b: 200 * (fy - fz))
    }

    struct Delta: Sendable {
        var e00: Double   // ΔE00
        var dL: Double    // ΔL'
        var dC: Double    // ΔC'
        var dH: Double    // ΔH'
        var dh: Double    // hue angle difference in degrees
    }

    /// CIEDE2000 (Sharma, Wu & Dalal formulation), kL = kC = kH = 1.
    static func ciede2000(_ c1: LabColor, _ c2: LabColor) -> Delta {
        let rad = Double.pi / 180
        let p25: Double = 6_103_515_625 // 25^7
        let C1 = c1.chroma, C2 = c2.chroma
        let cBar7 = pow((C1 + C2) / 2, 7.0)
        let G = 0.5 * (1 - (cBar7 / (cBar7 + p25)).squareRoot())
        let a1p = (1 + G) * c1.a, a2p = (1 + G) * c2.a
        let C1p = (a1p * a1p + c1.b * c1.b).squareRoot()
        let C2p = (a2p * a2p + c2.b * c2.b).squareRoot()
        func hp(_ b: Double, _ a: Double) -> Double {
            if a == 0 && b == 0 { return 0 }
            var h = atan2(b, a) / rad
            if h < 0 { h += 360 }
            return h
        }
        let h1p = hp(c1.b, a1p), h2p = hp(c2.b, a2p)
        let dLp = c2.l - c1.l
        let dCp = C2p - C1p
        var dhp = 0.0
        if C1p * C2p != 0 {
            dhp = h2p - h1p
            if dhp > 180 { dhp -= 360 } else if dhp < -180 { dhp += 360 }
        }
        let dHp = 2 * (C1p * C2p).squareRoot() * sin(dhp / 2 * rad)
        let lBarp = (c1.l + c2.l) / 2
        let cBarp = (C1p + C2p) / 2
        var hBarp = h1p + h2p
        if C1p * C2p != 0 {
            if abs(h1p - h2p) > 180 {
                hBarp = (h1p + h2p < 360) ? (h1p + h2p + 360) / 2 : (h1p + h2p - 360) / 2
            } else {
                hBarp = (h1p + h2p) / 2
            }
        }
        let T = 1 - 0.17 * cos((hBarp - 30) * rad) + 0.24 * cos(2 * hBarp * rad)
            + 0.32 * cos((3 * hBarp + 6) * rad) - 0.20 * cos((4 * hBarp - 63) * rad)
        let dTheta = 30 * exp(-pow((hBarp - 275) / 25, 2.0))
        let cBarp7 = pow(cBarp, 7.0)
        let RC = 2 * (cBarp7 / (cBarp7 + p25)).squareRoot()
        let l50 = pow(lBarp - 50, 2.0)
        let SL = 1 + 0.015 * l50 / (20 + l50).squareRoot()
        let SC = 1 + 0.045 * cBarp
        let SH = 1 + 0.015 * cBarp * T
        let RT = -sin(2 * dTheta * rad) * RC
        let l = dLp / SL, c = dCp / SC, h = dHp / SH
        let e = max(0, l * l + c * c + h * h + RT * c * h).squareRoot()
        return Delta(e00: e, dL: dLp, dC: dCp, dH: dHp, dh: abs(dhp))
    }
}

// MARK: - Dimensions

enum StyleDimension: String, CaseIterable, Identifiable {
    case silhouette, colour, occasion, proportion, skin, style

    var id: String { rawValue }

    var label: String {
        switch self {
        case .silhouette: "廓形"
        case .colour: "色彩"
        case .occasion: "场景"
        case .proportion: "比例"
        case .skin: "肤色"
        case .style: "风格"
        }
    }

    /// 通俗说明，不出现学术来源。
    var basis: String {
        switch self {
        case .silhouette: "基于廓形结构、松紧与面料轻重"
        case .colour: "基于色相、明度、饱和度与冷暖的协调度"
        case .occasion: "基于着装场景规范的正式度匹配"
        case .proportion: "基于分割比例、视觉重心与身体比例"
        case .skin: "基于个人色彩分析的色调倾向参考"
        case .style: "基于你的历史穿着反馈"
        }
    }
}

struct DimensionScore: Hashable, Identifiable {
    var dimension: StyleDimension
    /// 0…1
    var value: Double
    var weight: Double
    /// "未校准" / "学习中"，正常时为 nil。
    var status: String?
    var note: String

    var id: String { dimension.rawValue }
    var points: Int { Int((value * 100).rounded()) }
    /// 程度词，代替分数给用户看。
    var level: String { status ?? Self.level(value) }

    static func level(_ v: Double) -> String {
        switch v {
        case 0.85...: "很协调"
        case 0.72..<0.85: "协调"
        case 0.6..<0.72: "一般"
        default: "可调整"
        }
    }
}

struct OutfitScore: Hashable {
    /// 0…100
    var total: Double
    var dims: [DimensionScore]
    /// 命中场景禁止项时的原因；有值即被剔除。
    var veto: String?
    /// 为什么这样搭：两三句好在哪里。
    var reasons: [String] = []
    /// 最值得改的一处，没有就是 nil。
    var tip: String?
    /// 配色方案名：同色系、点缀色、邻近色…
    var scheme: String?
    /// 8.2: "本套灵感：…" and one plain sentence under the radar.
    var inspiration: String?
    var inspirationNote: String?

    var points: Int { Int(total.rounded()) }
    func dim(_ d: StyleDimension) -> DimensionScore? { dims.first { $0.dimension == d } }
}

/// 可调权重。
struct ScoringWeights {
    var silhouette = 0.20
    var colour = 0.30
    var occasion = 0.20
    var proportion = 0.14
    /// 肤色适配只做低权重参考（5%–10%）。
    var skin = 0.07
    /// 色彩四子项：色相差始终最高。
    var colourHue = 0.35
    var colourLight = 0.25
    var colourChroma = 0.20
    var colourTemp = 0.20
    var styleCold = 0.05
    var styleWarm = 0.20
    var styleRampFeedback = 30.0
    /// 正式场景（正式度 ≥ 4）时场景维度额外加权。
    var formalOccasionBoost = 0.12
    /// 未校准的维度权重打折。
    var uncalibratedFactor = 0.5

    // 廓形内部
    var fit = 0.4
    var shape = 0.3
    var length = 0.3
    // 肤色内部
    var skinHue = 0.5
    var skinLightness = 0.3
    var skinChroma = 0.2

    static let standard = ScoringWeights()
}

/// Everything the scorer knows about the person and the day.
struct ScoringContext {
    var rule: OccasionRule
    var profile: Profile?
    var taste: TasteProfile?
    /// 记过的穿着 + 换掉的搭配次数。
    var feedbackCount: Int = 0
    /// "a|b" (sorted ids) → times worn together.
    var pairWorn: [String: Int] = [:]
    /// "a|b" → times in an outfit the user swapped away.
    var pairRejected: [String: Int] = [:]
    /// id → days since last worn; missing = never worn.
    var daysSinceWorn: [String: Int] = [:]
    var weights: ScoringWeights = .standard
    /// The user's own clothes, for concrete swap suggestions when colour is weak.
    var wardrobe: [Item] = []
    /// 8.2: the design-language preference (today's intent already layered in); nil = neutral.
    var design: DesignLanguage.Profile? = nil
    var designChosen: [String] = []

    static func pairKey(_ a: String, _ b: String) -> String { a < b ? "\(a)|\(b)" : "\(b)|\(a)" }

    /// Builds the feedback tables from wear logs and swapped-away outfits.
    static func feedback(logs: [WearLog], rejected: [[String]], date: Date) -> (worn: [String: Int], rejected: [String: Int], since: [String: Int]) {
        var worn: [String: Int] = [:]
        var rej: [String: Int] = [:]
        var last: [String: Date] = [:]
        for log in logs {
            let ids = log.itemIds
            for i in ids.indices {
                for j in ids.indices where j > i { worn[pairKey(ids[i], ids[j]), default: 0] += 1 }
            }
            if let d = DateKey.date(log.date) {
                for id in ids where (last[id] ?? .distantPast) < d { last[id] = d }
            }
        }
        for ids in rejected {
            for i in ids.indices {
                for j in ids.indices where j > i { rej[pairKey(ids[i], ids[j]), default: 0] += 1 }
            }
        }
        let cal = Calendar.current
        var since: [String: Int] = [:]
        for (id, d) in last { since[id] = max(0, cal.dateComponents([.day], from: d, to: date).day ?? 0) }
        return (worn, rej, since)
    }
}

// MARK: - Scorer

final class OutfitScorer {
    let ctx: ScoringContext
    private var labCache: [String: LabColor] = [:]

    init(_ ctx: ScoringContext) { self.ctx = ctx }

    private func lab(_ item: Item) -> LabColor {
        if let l = labCache[item.color] { return l }
        let l = ColorScience.lab(hex: item.color)
        labCache[item.color] = l
        return l
    }

    nonisolated private static func isClothes(_ i: Item) -> Bool { [.top, .bottom, .outer].contains(i.slot) }

    // MARK: Hard constraints (scene)

    func veto(_ outfit: [Item]) -> String? {
        let rule = ctx.rule
        for item in outfit {
            if let idx = rule.taboos.firstIndex(where: { item.tags.contains($0) }) {
                let label = idx < rule.tabooLabels.count ? rule.tabooLabels[idx] : "不合适"
                return "\(rule.occasion.rawValue)\(label)"
            }
            if rule.formality >= 4 {
                if item.tags.contains("ripped") || item.name.contains("破洞") { return "\(rule.occasion.rawValue)不穿破洞单品" }
                if item.tags.contains("shorts") { return "\(rule.occasion.rawValue)不穿短裤" }
                if item.tags.contains("hoodie") { return "\(rule.occasion.rawValue)不穿卫衣" }
            }
        }
        if let reason = Self.layeringVeto(outfit) { return reason }
        if rule.taboos.contains("allwhite") {
            let clothes = outfit.filter(Self.isClothes)
            if !clothes.isEmpty && clothes.allSatisfy({ $0.tags.contains("white") || $0.colorName.contains("白") }) {
                return "\(rule.occasion.rawValue)不碰全白"
            }
        }
        return nil
    }

    /// What goes under a coat has to fit under it.
    static func layeringVeto(_ outfit: [Item]) -> String? {
        // 8.1: with several layers, the pair that touches is the innermost coat over the outermost top.
        guard let (outer, top) = Layering.contact(outfit) else { return nil }
        let outerFit = fitValue(outer)
        let topLoose = fitValue(top) == 1
        let topThick = Warmth.isThick(top)
        let hoodie = Warmth.isHoodie(top)
        if outerFit == -1 && (topLoose || topThick || hoodie) {
            return "收身外套里塞不下\(hoodie ? "卫衣" : topLoose ? "宽松上衣" : "厚毛衣")"
        }
        // Knit worn as the coat (cardigan, hoodie-jacket) is itself the knit layer:
        // under it goes a shirt or tee, never another knit.
        let knitOuter = Warmth.isCardigan(outer) || outer.name.contains("卫衣")
        if knitOuter && (Warmth.isSweater(top) || hoodie || topThick) {
            if Warmth.isCardigan(outer), Warmth.isCardigan(top) { return "两件开衫不叠着穿，开衫里面换衬衫或 T 恤" }
            return "针织外套里不塞\(hoodie ? "卫衣" : "毛衣")，内搭换衬衫或 T 恤"
        }
        if Warmth.isBlazer(outer) && outerFit < 1 && hoodie { return "西装里不配卫衣" }
        if outerFit == 0 && topLoose && (topThick || hoodie) { return "常规外套里塞宽松厚上衣会鼓起来" }
        if Warmth.thickLevel(outer) == 1 && outerFit < 1 && topThick && topLoose { return "薄外套罩不住宽松厚毛衣" }
        return nil
    }

    /// 0…1 penalty when the inner layer is roomier than the coat (not a veto).
    static func layeringStrain(_ outfit: [Item]) -> Double {
        guard let (outer, top) = Layering.contact(outfit) else { return 0 }
        let topBulk = fitValue(top) + (Warmth.isThick(top) ? 1 : 0) + (Warmth.isHoodie(top) ? 1 : 0)
        let room = fitValue(outer) + 1
        return max(0, min(1, Double(topBulk - room) * 0.5))
    }

    // MARK: Total

    func score(_ outfit: [Item]) -> OutfitScore {
        guard !outfit.isEmpty else { return OutfitScore(total: 0, dims: [], veto: nil) }
        if let reason = veto(outfit) { return OutfitScore(total: 0, dims: [], veto: reason) }
        let w = ctx.weights
        let scheme = Aesthetics.scheme(outfit)
        var dims = [silhouette(outfit), colour(outfit), occasion(outfit),
                    proportion(outfit), skin(outfit), style(outfit)]
        let ramp = min(1, Double(ctx.feedbackCount) / w.styleRampFeedback)
        for i in dims.indices {
            var weight: Double
            switch dims[i].dimension {
            case .silhouette: weight = w.silhouette
            case .colour: weight = w.colour
            case .occasion: weight = w.occasion + (ctx.rule.formality >= 4 ? w.formalOccasionBoost : 0)
            case .proportion: weight = w.proportion
            case .skin: weight = dims[i].status == "未校准" ? 0 : w.skin   // 未校准：不加不扣
            case .style: weight = w.styleCold + (w.styleWarm - w.styleCold) * ramp
            }
            if dims[i].status == "未校准" { weight *= w.uncalibratedFactor }
            dims[i].weight = weight
        }
        let sumW = dims.reduce(0) { $0 + $1.weight }
        let total = sumW > 0 ? dims.reduce(0) { $0 + $1.value * $1.weight } / sumW * 100 : 0
        let (reasons, tip) = Self.explain(dims)
        var result = OutfitScore(total: total, dims: dims, veto: nil, reasons: reasons, tip: tip, scheme: scheme.name)
        if let ex = DesignLanguage.explain(outfit, pref: ctx.design, chosen: ctx.designChosen) {
            result.inspiration = ex.label
            result.inspirationNote = ex.note
        }
        return result
    }

    /// The two or three strongest points, and the one weakest worth fixing.
    static func explain(_ dims: [DimensionScore]) -> (reasons: [String], tip: String?) {
        let solid = dims.filter { $0.status == nil && $0.value >= 0.82 && $0.dimension != .style }
            .sorted { $0.value * $0.weight > $1.value * $1.weight }
        var reasons: [String] = []
        for d in solid where !reasons.contains(d.note) {
            reasons.append(d.note)
            if reasons.count == 3 { break }
        }
        // Only when something is clearly weak, and never as a push to change.
        let weak = dims.filter { $0.status == nil && $0.value < 0.6 }.min { $0.value < $1.value }
        let tip = weak.map { $0.note.contains("如果想调整") ? $0.note : "如果想调整：\($0.note)" }
        return (reasons, tip)
    }

    // MARK: 廓形

    static func fitValue(_ i: Item) -> Int {
        switch i.fit {
        case "slim": return -1
        case "loose": return 1
        case "regular": return 0
        default:
            if ["阔腿", "宽松", "oversize", "廓形", "茧型", "A 字", "A字"].contains(where: { i.name.contains($0) || (i.styleName ?? "").contains($0) }) { return 1 }
            if ["修身", "紧身", "铅笔", "小脚", "直筒"].contains(where: { i.name.contains($0) || (i.styleName ?? "").contains($0) }) { return -1 }
            return 0
        }
    }

    func silhouette(_ outfit: [Item]) -> DimensionScore {
        let w = ctx.weights
        let top = outfit.first { $0.slot == .top }
        let bottom = outfit.first { $0.slot == .bottom }
        let outer = outfit.first { $0.slot == .outer }
        var note = "版型彼此协调"

        // 合身度：松紧对比优于同向极端
        var fit = 0.85
        if let top, top.isOnePiece {
            fit = 0.9
        } else if let top, let bottom {
            let t = Self.fitValue(top), b = Self.fitValue(bottom)
            switch (t, b) {
            case (-1, 1): fit = 1; note = "上身利落、下身放松，有收有放"
            case (1, -1): fit = 1; note = "上松下紧，轮廓干净"
            case (1, 1): fit = 0.5; note = "上下都宽松，体积偏大"
            case (-1, -1): fit = 0.7; note = "上下都贴身，可以加一件宽松外套"
            case (0, 0): fit = 0.8
            default: fit = 0.88
            }
        }

        // 廓形一致：外套体量不小于内搭，各件正式度不打架
        var outerPart = 0.9
        if let outer, let top {
            let strain = Self.layeringStrain(outfit)
            outerPart = Self.fitValue(outer) >= Self.fitValue(top) && strain == 0 ? 1 : max(0.3, 0.6 - strain * 0.3)
            if outerPart < 1 { note = "里面那件比外套更占体积，穿上会挤" }
        }
        let clothes = outfit.filter(Self.isClothes)
        let fs = clothes.map(\.formality)
        let spread = (fs.max() ?? 0) - (fs.min() ?? 0)
        let spreadPart = spread <= 1 ? 1 : (spread == 2 ? 0.75 : 0.45)
        if spread >= 3 { note = "几件衣服一件很正式一件很随意，风格不统一" }
        let shape = (outerPart + spreadPart) / 2

        // 长度比例
        var length = 0.85
        let topShort = top?.tags.contains("short") ?? false
        let topLong = top?.tags.contains("long") ?? false
        let bottomShort = bottom.map { $0.tags.contains("short") || $0.tags.contains("shorts") } ?? false
        let outerLong = outer?.tags.contains("long") ?? false
        if top?.isOnePiece == true {
            length = 0.9
        } else if topShort && !bottomShort {
            length = 1; if fit < 1 { note = "短上衣配长下装，比例拉长" }
        } else if topLong && bottomShort {
            length = 0.75
        } else if outerLong && bottomShort {
            length = 0.7
        } else if topLong && outer == nil {
            length = 0.75
        }

        var value = w.fit * fit + w.shape * shape + w.length * length
        // 面料轻重与质感并入廓形：只在已知面料时参与。
        let tex = Aesthetics.texture(outfit)
        if tex.calibrated {
            if tex.value < 0.7 && tex.value < value - 0.1 { note = tex.line }
            value = 0.8 * value + 0.2 * tex.value
        }
        return DimensionScore(dimension: .silhouette, value: value, weight: 0, status: nil, note: note)
    }

    // MARK: 场景

    static func formalityClass(_ f: Int) -> String { f >= 5 ? "正式" : (f == 4 ? "半正式" : "非正式") }

    func occasion(_ outfit: [Item]) -> DimensionScore {
        let target = Double(ctx.rule.formality)
        var sum = 0.0, sumW = 0.0, signed = 0.0
        for i in outfit {
            let w = Self.isClothes(i) ? 1.0 : (i.slot == .shoes ? 0.8 : 0.4)
            let d = abs(Double(i.formality) - target)
            let s = d <= 0.5 ? 1 : max(0, 1 - (d - 0.5) / 3)
            sum += s * w; sumW += w
            signed += (Double(i.formality) - target) * w
        }
        var value = sumW > 0 ? sum / sumW : 0.7
        let lean = sumW > 0 ? signed / sumW : 0
        let name = ctx.rule.occasion.rawValue
        let cls = Self.formalityClass(ctx.rule.formality)
        let note: String
        if lean < -0.8 { note = "比「\(name)」需要的\(cls)略休闲" }
        else if lean > 0.8 { note = "对「\(name)」来说稍正式了些" }
        else { note = "符合「\(name)」的\(cls)要求" }
        // 8.2: 衣服价位和场合的匹配只是一个很小的参考（约会可以穿轻奢、奢侈），最多影响这一维的一成，
        // 好看永远在第一位。价位没记录时不参与。
        var valueNote = ""
        let vTarget = Double(OccasionBook.valueTarget(ctx.rule.occasion))
        var vSum = 0.0, vW = 0.0, topTier = 0
        for i in outfit {
            guard let t = Self.tierValue(i.priceTier) else { continue }
            let w = Self.isClothes(i) ? 1.0 : (i.slot == .shoes ? 0.8 : 0.4)
            vSum += Double(t) * w; vW += w
            topTier = max(topTier, t)
        }
        if vW > 0 {
            let fit = max(0, 1 - abs(vSum / vW - vTarget) * 0.18)
            value = 0.88 * value + 0.12 * fit
            if fit >= 0.92 && topTier >= 3 && vTarget >= 3 { valueNote = "价位档也撑得住这个场合" }
        }
        return DimensionScore(dimension: .occasion, value: value, weight: 0, status: nil,
                              note: valueNote.isEmpty ? note : "\(note)，\(valueNote)")
    }

    /// 8.2: 平价=1 … 奢侈=4；没记录时返回 nil。
    static func tierValue(_ tier: String?) -> Int? {
        switch tier {
        case "平价": return 1
        case "中档": return 2
        case "轻奢": return 3
        case "奢侈": return 4
        default: return nil
        }
    }

    // MARK: 比例

    func proportion(_ outfit: [Item]) -> DimensionScore {
        let split = splitScore(outfit)
        let balance = Aesthetics.visualBalance(outfit)
        let v = max(0, min(1, 0.55 * split.value + 0.45 * balance.value))
        // The weaker of the two speaks; when both are good, the more specific one.
        let note: String
        if balance.value < split.value - 0.05 { note = balance.line }
        else if split.value < balance.value - 0.05 { note = split.note }
        else { note = balance.value >= 0.95 ? balance.line : split.note }
        return DimensionScore(dimension: .proportion, value: v, weight: 0, status: nil, note: note)
    }

    /// Where the outfit splits the body, adjusted for the person's own proportions when known.
    private func splitScore(_ outfit: [Item]) -> (value: Double, note: String) {
        let height = ctx.profile?.height ?? 0
        let top = outfit.first { $0.slot == .top }
        let bottom = outfit.first { $0.slot == .bottom }
        let outer = outfit.first { $0.slot == .outer }
        let topShort = top?.tags.contains("short") ?? false
        let topLong = top?.tags.contains("long") ?? false
        let highWaist = bottom.map { $0.tags.contains("highwaist") || $0.name.contains("高腰") } ?? false
        let belt = outfit.contains { $0.accKind == .belt }
        let outerLong = outer?.tags.contains("long") ?? false

        // 三分法则：上 1/3、下 2/3
        var v: Double
        var note: String
        if topShort || highWaist || (top?.isOnePiece == true && belt) || (bottom != nil && belt) {
            v = 1; note = "上下分割接近三七，腿部线条更长"
        } else if topLong && outer == nil {
            v = 0.7; note = "上下接近对半分，上衣塞进去一角会更好"
        } else if outerLong {
            v = 0.85; note = "长外套拉出纵向线条"
        } else {
            v = 0.8; note = "分割位置适中"
        }

        guard let p = ctx.profile, height > 0 else { return (v, note) }
        // 腿长比偏短：高腰加分，长上衣减分
        if let inseam = p.inseam, inseam > 0 {
            let ratio = Double(inseam) / Double(height)
            if ratio < 0.45 {
                if highWaist || topShort { v += 0.1 }
                if topLong { v -= 0.1 }
            }
        }
        // 肩臀比：偏离时避开会放大差异的版型
        if let shoulder = p.shoulder, shoulder > 0, p.hips > 0 {
            let r = Double(shoulder) * 2.35 / Double(p.hips)
            if r > 1.08 {
                if let top, Self.fitValue(top) == 1 { v -= 0.08 }
                if let bottom, Self.fitValue(bottom) == 1 { v += 0.06 }
            } else if r < 0.92 {
                if let bottom, Self.fitValue(bottom) == -1 { v -= 0.06 }
                if outer != nil { v += 0.04 }
            }
        }
        return (max(0, min(1, v)), note)
    }

    // MARK: 肤色

    func skin(_ outfit: [Item]) -> DimensionScore {
        let w = ctx.weights
        // 用户自己选的冷暖优先，其次照片识别
        let chosen = ctx.profile?.skinTone
        let raw = (chosen == "warm" || chosen == "cool") ? chosen : ctx.profile?.portraitInfo?.undertone
        guard let u = raw, ["warm", "cool", "neutral"].contains(u) else {
            return DimensionScore(dimension: .skin, value: 0.75, weight: 0, status: "未校准",
                                  note: "肤色适配尚未校准，填写肤色倾向可解锁这一项参考。")
        }
        let nearFace = outfit.filter { $0.slot == .top || $0.slot == .outer || $0.accKind == .scarf }
        guard !nearFace.isEmpty else {
            return DimensionScore(dimension: .skin, value: 0.8, weight: 0, status: nil, note: "靠近脸的颜色不多，这一项影响很小。")
        }
        var total = 0.0
        var match = 0, clash = 0, dark = 0
        for i in nearFace {
            let l = mixedLab(i)
            let neutral = isNeutralPiece(i)
            let toneS: Double
            if u == "neutral" { toneS = 82 }
            else if (u == "warm" && l.b > 5) || (u == "cool" && l.b < -3) { toneS = 92; if !neutral { match += 1 } }
            else if neutral { toneS = 80 }
            else { toneS = 50; clash += 1 }
            let lightS: Double
            if l.l < 45 { lightS = 90; dark += 1 }
            else if l.l > 80 { lightS = 70 }
            else if l.l >= 60 && l.chroma < 25 { lightS = 72 }
            else { lightS = 82 }
            let chromaS: Double = l.chroma > 75 ? 70 : 90
            total += w.skinHue * toneS + w.skinLightness * lightS + w.skinChroma * chromaS
        }
        let sumW = w.skinHue + w.skinLightness + w.skinChroma
        // 只做轻度参考，不一票否决
        let value = max(0.5, total / sumW / Double(nearFace.count) / 100)
        let warmWord = u == "warm" ? "暖" : "冷"
        let note: String
        if u == "neutral" { note = "肤色冷暖适中，这套靠近脸的颜色可能更衬你。" }
        else if clash > 0 { note = "靠近脸的颜色偏\(u == "warm" ? "冷" : "暖")，加一条偏\(warmWord)的围巾过渡可能更衬你。" }
        else if match > 0 { note = "这种偏\(warmWord)的色调，在研究中被发现可能让肤色看起来更均匀。" }
        else if dark > 0 { note = "靠近脸的深色在研究中被发现可能让肤色看起来更均匀。" }
        else { note = "靠近脸的是中性色，可能更衬你。" }
        return DimensionScore(dimension: .skin, value: value, weight: 0, status: nil, note: note)
    }

    // MARK: 风格

    func style(_ outfit: [Item]) -> DimensionScore {
        let userItem = ctx.taste.map { TasteEngine.match($0, outfit: outfit) } ?? 0.6
        let parts = outfit.filter { $0.slot != .acc }
        var pairSum = 0.0, pairs = 0.0
        var together = 0
        for i in parts.indices {
            for j in parts.indices where j > i {
                let key = ScoringContext.pairKey(parts[i].id, parts[j].id)
                let worn = Double(ctx.pairWorn[key] ?? 0)
                let rej = Double(ctx.pairRejected[key] ?? 0)
                if worn > 0 { together += 1 }
                pairSum += 0.6 + min(0.4, 0.13 * worn) - min(0.5, 0.25 * rej)
                pairs += 1
            }
        }
        let itemItem = pairs > 0 ? pairSum / pairs : 0.6

        // 衣橱利用率：用上被遗忘的单品
        var util = 0.6
        var forgotten: Item?
        if ctx.feedbackCount > 0 {
            for i in parts {
                let days = ctx.daysSinceWorn[i.id]
                if (days ?? 999) >= 30 {
                    util += 0.2
                    if forgotten == nil { forgotten = i }
                }
            }
        }
        util = min(1, util)
        // 8.2: history 40% + taste 25% + wardrobe use 20% + design language 15% (a soft signal only).
        let design = DesignLanguage.match(DesignLanguage.read(outfit), ctx.design) / 100
        let value = max(0, min(1, 0.40 * itemItem + 0.25 * userItem + 0.20 * util + 0.15 * design
                                + DesignLanguage.broochBonus(outfit)))

        let learning = ctx.feedbackCount < 5
        let note: String
        if let forgotten, ctx.daysSinceWorn[forgotten.id] != nil {
            note = "用上了好久没穿的\(forgotten.name)"
        } else if together >= 2 {
            note = "这几件你以前常一起穿"
        } else if learning {
            note = "多记几次穿着，会更懂你"
        } else {
            note = "接近你平时的穿法"
        }
        return DimensionScore(dimension: .style, value: value, weight: 0, status: learning ? "学习中" : nil, note: note)
    }
}
