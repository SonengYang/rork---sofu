import Foundation

/// How warm an outfit is, in rough clo-like units, against how warm the day needs it to be.
/// Everything here runs on the phone.
nonisolated enum Warmth {
    /// What the thermal base layer adds: 秋衣 + 秋裤.
    static let thermalTop = 0.2
    static let thermalBottom = 0.15

    static func has(_ i: Item, _ words: [String]) -> Bool {
        let text = i.name + (i.styleName ?? "") + (i.fabric ?? "")
        return words.contains { text.contains($0) }
    }

    /// 1 轻薄 · 2 适中 · 3 厚实, or nil when unknown.
    static func thickLevel(_ i: Item) -> Int? {
        switch i.thickness ?? "" {
        case let t where t.contains("薄"): return 1
        case let t where t.contains("厚") || t.contains("加绒"): return 3
        case let t where t.contains("适中") || t.contains("中"): return 2
        default: return nil
        }
    }

    static func isThick(_ i: Item) -> Bool {
        if let l = thickLevel(i) { return l >= 3 }
        if let w = i.warmth { return w >= 4 }
        return has(i, ["粗针", "粗棒针", "加绒", "加厚", "羊羔", "摇粒绒", "抓绒"]) || (i.slot == .top && i.minTemp <= 0)
    }

    static func isHoodie(_ i: Item) -> Bool { i.tags.contains("hoodie") || has(i, ["卫衣", "连帽"]) }
    static func isSweater(_ i: Item) -> Bool { has(i, ["毛衣", "针织", "羊毛衫", "羊绒衫", "开衫"]) }
    static func isCardigan(_ i: Item) -> Bool { has(i, ["开衫"]) }
    static func isBlazer(_ i: Item) -> Bool { has(i, ["西装", "西服", "blazer", "Blazer"]) }

    /// Warmth of one piece.
    static func value(_ i: Item) -> Double {
        let fleece = has(i, ["加绒", "抓绒", "摇粒绒", "羊羔"]) ? 0.15 : 0
        // The AI's 1–5 rating comes first.
        if let w = i.warmth, (1...5).contains(w) {
            switch i.slot {
            case .top: return [0.1, 0.25, 0.4, 0.55, 0.7][w - 1]
            case .outer: return [0.3, 0.5, 0.75, 1.05, 1.45][w - 1]
            case .bottom: return [0.05, 0.15, 0.25, 0.35, 0.45][w - 1]
            case .shoes: return w >= 4 ? 0.08 : 0.04
            case .acc: return i.accKind == .scarf ? 0.06 + 0.02 * Double(w) : (i.accKind == .hat ? 0.05 : 0)
            case .bag: return 0
            }
        }
        let level = thickLevel(i)
        switch i.slot {
        case .top:
            if i.isOnePiece {
                if i.tags.contains("short") || has(i, ["吊带", "无袖"]) { return 0.15 }
                return [0.2, 0.3, 0.45][(level ?? 2) - 1] + fleece
            }
            if has(i, ["背心", "吊带", "无袖"]) { return 0.05 }
            if has(i, ["T恤", "T 恤", "短袖", "Polo", "POLO"]) && level != 3 { return 0.1 }
            if isHoodie(i) { return (level == 1 ? 0.3 : level == 3 ? 0.5 : 0.4) + fleece }
            if isSweater(i) {
                if has(i, ["粗针", "粗棒针"]) { return 0.6 }
                return [0.35, 0.5, 0.6][(level ?? 2) - 1] + fleece
            }
            if has(i, ["衬衫", "长袖"]) { return (level == 3 ? 0.4 : 0.25) + fleece }
            if let level { return [0.15, 0.3, 0.5][level - 1] + fleece }
            return fromRange(i, lo: 0.1, hi: 0.6)
        case .outer:
            if has(i, ["羽绒"]) { return i.tags.contains("long") || has(i, ["长款"]) ? 1.6 : 1.4 }
            if has(i, ["棉服", "棉衣", "派克", "冲锋衣内胆"]) { return 1.15 }
            if has(i, ["大衣", "毛呢", "呢子"]) {
                if level == 1 { return 0.75 }
                return level == 3 || i.tags.contains("long") ? 1.05 : 0.95
            }
            if has(i, ["羊羔", "皮毛一体"]) { return 1.0 }
            if has(i, ["风衣"]) { return level == 3 ? 0.6 : 0.4 }
            if isBlazer(i) { return level == 3 ? 0.5 : 0.35 }
            if has(i, ["皮衣", "皮夹克"]) { return 0.55 }
            if has(i, ["开衫"]) { return 0.35 }
            if has(i, ["冲锋衣"]) { return 0.6 }
            if has(i, ["牛仔外套", "牛仔夹克", "夹克", "飞行员", "棒球服"]) { return (level == 3 ? 0.7 : 0.5) + fleece }
            if let level { return [0.3, 0.6, 0.95][level - 1] + fleece }
            return fromRange(i, lo: 0.3, hi: 1.4)
        case .bottom:
            if i.tags.contains("shorts") || has(i, ["短裤"]) { return 0.05 }
            if Stylist.isSkirt(i) {
                if i.tags.contains("short") || has(i, ["短裙", "迷你"]) { return 0.06 }
                return [0.1, 0.15, 0.25][(level ?? 2) - 1]
            }
            if let level { return [0.15, 0.25, 0.38][level - 1] + fleece }
            if has(i, ["牛仔"]) { return 0.25 + fleece }
            return fromRange(i, lo: 0.1, hi: 0.4)
        case .shoes:
            if i.tags.contains("boots") || has(i, ["靴", "雪地"]) { return 0.08 }
            if has(i, ["凉鞋", "拖鞋"]) { return 0.0 }
            return 0.04
        case .acc:
            switch i.accKind {
            case .scarf: return 0.12
            case .hat: return 0.05
            default: return 0
            }
        case .bag: return 0
        }
    }

    /// Fallback for older items with nothing else to go on: the colder the comfort floor, the warmer.
    private static func fromRange(_ i: Item, lo: Double, hi: Double) -> Double {
        let t = Double(max(-15, min(25, i.minTemp)))
        return lo + (hi - lo) * (25 - t) / 40
    }

    /// Total warmth an outfit gives.
    static func total(_ outfit: [Item]) -> Double { outfit.reduce(0) { $0 + value($1) } }

    /// Warmth the body needs at a feels-like temperature (moving about outdoors, light activity).
    static func needed(_ feels: Int) -> Double {
        max(0.25, min(3.0, 0.3 + (26 - Double(feels)) * 0.075))
    }

    /// Below this a skirt or thin trousers alone leave the legs cold.
    static func legsNeeded(_ feels: Int) -> Double {
        max(0, min(0.55, 0.12 + (18 - Double(feels)) * 0.025))
    }

    nonisolated struct Fit: Equatable, Sendable {
        var needed: Double
        var have: Double
        var thermalTop: Bool
        var thermalBottom: Bool
        /// Still short of warmth even with the base layer.
        var deficit: Double
        /// More than the day needs.
        var excess: Double
    }

    /// How an outfit meets the day's coldest out-of-home moment.
    static func fit(_ outfit: [Item], city: City) -> Fit {
        let need = needed(city.coldest)
        let have = total(outfit)
        let legs = outfit.filter { $0.slot == .bottom || ($0.slot == .top && $0.isOnePiece) }
            .reduce(0.0) { $0 + (($1.slot == .bottom) ? value($1) : value($1) * 0.4) }
            + outfit.filter { $0.slot == .shoes }.reduce(0.0) { $0 + value($1) }
        var tTop = false
        var tBottom = false
        var gap = need - have
        // Legs first: thin trousers on a cold day want long johns even if the coat is warm.
        if city.coldest <= 10, legs < legsNeeded(city.coldest), !wearsShortSkirt(outfit) {
            tBottom = true
            gap -= thermalBottom
        }
        if gap > 0.05 {
            tTop = true
            gap -= thermalTop
        }
        if gap > 0.05 && !tBottom && city.coldest <= 12 && !wearsShortSkirt(outfit) {
            tBottom = true
            gap -= thermalBottom
        }
        // Too warm: either the whole outfit at the coldest moment, or what is left once the coat comes off.
        let inner = total(outfit.filter { $0.slot != .outer && !($0.slot == .acc && $0.accKind == .scarf) })
        let over = max(have - (need + 0.45), inner - (needed(city.warmest) + 0.3))
        return Fit(needed: need, have: have, thermalTop: tTop, thermalBottom: tBottom,
                   deficit: max(0, gap), excess: max(0, over))
    }

    static func wearsShortSkirt(_ outfit: [Item]) -> Bool {
        outfit.contains { Stylist.isSkirt($0) && ($0.tags.contains("short") || $0.name.contains("短裙") || $0.name.contains("迷你")) }
            || outfit.contains { $0.slot == .bottom && $0.tags.contains("shorts") }
    }

    /// nil when the outfit is fine for the day, else why not.
    static func veto(_ outfit: [Item], city: City) -> String? {
        guard !city.isUnknown else { return nil }
        let f = fit(outfit, city: city)
        if f.deficit > 0.12 { return "今天体感 \(city.coldest)°，这身不够暖" }
        if city.coldest <= 8 && wearsShortSkirt(outfit) { return "体感 \(city.coldest)°，短裙短裤太冷" }
        if f.excess > 0.6 { return "今天最高体感 \(city.warmest)°，这身太热" }
        return nil
    }

    /// 0…1: how well the warmth matches. 1 = just right.
    static func match(_ outfit: [Item], city: City) -> Double {
        let f = fit(outfit, city: city)
        var s = 1.0
        s -= min(0.6, f.deficit * 2)
        s -= min(0.4, f.excess * 0.6)
        if f.thermalTop { s -= 0.04 }
        if f.thermalBottom { s -= 0.04 }
        return max(0, s)
    }

    /// One line for the weather card: what to put on under the outfit today.
    static func advice(_ outfit: [Item], city: City) -> String {
        guard !city.isUnknown else { return "" }
        let f = fit(outfit, city: city)
        let cold = city.coldest
        var parts: [String] = []
        if f.thermalTop && f.thermalBottom { parts.append("建议穿秋衣秋裤") }
        else if f.thermalBottom { parts.append("建议加条秋裤") }
        else if f.thermalTop { parts.append("里面加件秋衣") }
        if f.deficit > 0.05 { parts.append("衣橱里这身还偏薄，出门加件厚外套") }
        if parts.isEmpty {
            if outfit.isEmpty { return generic(city) }
            if f.excess > 0.2 { return "午后体感 \(city.warmest)°，外套可以脱下拿着" }
            return cold <= 10 ? "早晚体感 \(cold)°，这身够暖，不用秋衣秋裤" : "这身厚薄刚好"
        }
        return "早晚体感 \(cold)°，" + parts.joined(separator: "，")
    }

    /// Advice when there is no outfit yet.
    static func generic(_ city: City) -> String {
        let t = city.coldest
        switch t {
        case ..<0: return "体感零下，羽绒服配秋衣秋裤"
        case 0..<6: return "早晚体感 \(t)°，厚外套，建议穿秋衣秋裤"
        case 6..<11: return "早晚体感 \(t)°，大衣或厚夹克，怕冷加秋裤"
        case 11..<16: return "早晚体感 \(t)°，带件外套"
        case 16..<22: return "体感 \(t)°，薄外套或长袖"
        default: return "体感 \(t)°，短袖就够"
        }
    }

    /// Layering line for the AI final review.
    static func describe(_ outfit: [Item], city: City) -> String {
        let f = fit(outfit, city: city)
        var s = String(format: "保暖 %.2f / 需要 %.2f", f.have, f.needed)
        if f.thermalTop || f.thermalBottom { s += "（含\(f.thermalTop && f.thermalBottom ? "秋衣秋裤" : f.thermalTop ? "秋衣" : "秋裤")）" }
        return s
    }
}
