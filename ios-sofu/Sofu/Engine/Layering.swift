import Foundation

/// 8.1: what a body can physically wear at once, and in which order from the skin out.
/// No "one piece per slot" template: any number of layers, as long as they can be put on.
/// Whether it looks good is the stylist's and the critic's job (StyleKnowledge).
nonisolated enum Layering {
    /// Upper-body layer, from the skin out.
    enum Level: Int, Comparable, Sendable {
        case base = 0, dress = 1, mid = 2, jacket = 3, coat = 4
        static func < (a: Level, b: Level) -> Bool { a.rawValue < b.rawValue }
    }

    static func level(_ i: Item) -> Level? {
        switch i.slot {
        case .top:
            if i.isOnePiece { return .dress }
            return Stylist.isLayerOver(i) ? .mid : .base
        case .outer:
            if Warmth.value(i) >= 0.9 || ["羽绒", "大衣", "毛呢", "棉服", "派克", "羊羔"].contains(where: i.name.contains) {
                return .coat
            }
            return .jacket
        default:
            return nil
        }
    }

    static func isTrousers(_ i: Item) -> Bool { ItemAttrs.isPants(i) }

    /// nil when the outfit can be put on; otherwise why not.
    static func problem(_ outfit: [Item]) -> String? {
        let tops = outfit.filter { $0.slot == .top && !$0.isOnePiece }
        let dresses = outfit.filter { $0.slot == .top && $0.isOnePiece }
        let bottoms = outfit.filter { $0.slot == .bottom }
        let outers = outfit.filter { $0.slot == .outer }
        let shoes = outfit.filter { $0.slot == .shoes }
        let bags = outfit.filter { $0.slot == .bag }
        let accs = outfit.filter { $0.slot == .acc }

        // Covered top and bottom. 12-12 男士街头 029/033：只穿一件夹克时外套本身覆盖上身
        // （以前这种组合一律被判“没有上装”，任何已通过的组合都不受影响）。
        if tops.isEmpty && dresses.isEmpty && outers.isEmpty { return "没有上装" }
        if bottoms.isEmpty && dresses.isEmpty { return "没有下装" }
        // One body, one pair of feet.
        if shoes.count > 1 { return "两双鞋" }
        if dresses.count > 1 { return "两件连衣裙" }
        // Lower body: a skirt may go over trousers or a longer skirt; never two trousers or shorts.
        if bottoms.count > 2 { return "下装太多" }
        if bottoms.count == 2 {
            let skirts = bottoms.filter(Stylist.isSkirt)
            if skirts.isEmpty { return "两条裤子" }
            if bottoms.contains(where: ItemAttrs.isShorts) { return "短裤不叠" }
        }
        if dresses.count == 1, bottoms.contains(where: Stylist.isSkirt) { return "连衣裙外不再叠半裙" }
        // Upper body: any layers, but only one bulky knit and one coat.
        if tops.count > 3 { return "上衣叠太多" }
        if outers.count > 2 { return "外套叠太多" }
        if tops.count + outers.count + dresses.count > 5 { return "层数太多" }
        if tops.filter(Warmth.isThick).count > 1 { return "两件厚上衣" }
        if tops.filter(Warmth.isHoodie).count > 1 { return "两件卫衣" }
        if tops.filter({ level($0) == .mid }).count > 2 { return "中间层太多" }
        if tops.filter({ level($0) == .base }).count > 2 { return "打底太多" }
        // 8.3: two tops must have a natural order (thin and collared inside, knit outside).
        for i in tops.indices {
            for j in tops.indices where j > i && Stylist.badTopPair(tops[i], tops[j]) {
                return "\(tops[i].name)和\(tops[j].name)没有自然的里外顺序"
            }
        }
        if outers.count == 2 {
            let sorted = outers.sorted { Warmth.value($0) < Warmth.value($1) }
            if level(sorted[0]) == .coat { return "两件大衣" }
            if Warmth.isThick(sorted[0]) { return "里面那件外套太厚" }
        }
        // Accessories: one bag (a small one may join), a handful of accessories, one of each kind.
        if bags.count > 2 { return "包太多" }
        if accs.count > 4 { return "配饰太多" }
        let kinds = accs.compactMap(\.accKind).filter { $0 != .jewelry }
        if Set(kinds).count != kinds.count { return "同类配饰重复" }
        return nil
    }

    /// Clothes from the skin out, then shoes, bag, accessories. Used for the try-on and the critic.
    static func wearOrder(_ outfit: [Item]) -> [Item] {
        // Only order pieces already selected together. Do not turn a stored
        // kind or a layer marker into permission to generate a layered look.
        func wearLevel(_ item: Item) -> Level? {
            guard item.slot == .top, !item.isOnePiece else { return level(item) }
            if item.tags.contains(where: {
                let tag = $0.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
                return tag == "中间层" || tag == "middle-layer" || tag == "mid-layer"
            }) { return .mid }
            switch item.kind.flatMap(GarmentKind.init(rawValue:)) {
            case .knit, .sweater: return .mid
            case .shirt: return .base
            default: return level(item)
            }
        }
        func rank(_ i: Item) -> Double {
            switch i.slot {
            case .top, .outer:
                // Within one layer, the piece that opens (shirt, cardigan, knit vest) goes over the other.
                return Double(wearLevel(i)?.rawValue ?? 0) * 10 + (Stylist.opensOver(i) ? 5 : 0) + Warmth.value(i)
            case .bottom:
                // Trousers first, a skirt over them.
                return 100 + (Stylist.isSkirt(i) ? 1 : 0)
            case .shoes: return 200
            case .bag: return 300
            case .acc: return 400
            }
        }
        return outfit.sorted { rank($0) < rank($1) }
    }

    /// How a layered look goes on, written by the code from the computed order, e.g.
    /// “从里到外：藏青 polo 衫 → 米色圆领毛衣（polo 领子翻出来）”. Nil with one upper layer.
    static func orderLine(_ outfit: [Item]) -> String? {
        let upper = wearOrder(outfit.filter { $0.slot == .top || $0.slot == .outer })
        guard upper.count > 1, let inner = upper.first else { return nil }
        var line = "从里到外：" + upper.map(\.name).joined(separator: " → ")
        if Stylist.isShirt(inner) || Stylist.isPolo(inner) { line += "（\(Copywriter.shortName(inner))的领子翻出来）" }
        else if Stylist.isTurtleneck(inner) { line += "（高领露出领口）" }
        return line
    }

    /// True when the stylist's own wear text puts an outer piece next to the skin (“毛衣打底…外面套 polo”).
    static func wearContradicts(_ wear: String, outfit: [Item]) -> Bool {
        let upper = wearOrder(outfit.filter { $0.slot == .top || $0.slot == .outer })
        guard upper.count > 1 else { return false }
        let words: (Item) -> [String] = { i in
            [i.name, Copywriter.shortName(i), i.kind ?? ""].filter { $0.count >= 2 }
        }
        // Any piece except the innermost named as the base layer.
        for i in upper.dropFirst() {
            for w in words(i) where wear.contains(w + "打底") || wear.contains("里面穿" + w) || wear.contains("内搭" + w) {
                return true
            }
        }
        // The innermost piece named as the layer that goes on top.
        if let inner = upper.first {
            for w in words(inner) where wear.contains("外面套" + w) || wear.contains("外叠" + w) || wear.contains("罩" + w) {
                return true
            }
        }
        return false
    }

    /// The innermost outer layer and the outermost top: the pair whose fit has to work.
    static func contact(_ outfit: [Item]) -> (outer: Item, top: Item)? {
        guard let outer = outfit.filter({ $0.slot == .outer }).min(by: { Warmth.value($0) < Warmth.value($1) }),
              let top = outfit.filter({ $0.slot == .top && !$0.isOnePiece }).max(by: { (level($0)?.rawValue ?? 0, Warmth.value($0)) < (level($1)?.rawValue ?? 0, Warmth.value($1)) })
        else { return nil }
        return (outer, top)
    }

    /// English layer words for the try-on prompt.
    static func tryOnRole(_ i: Item, in outfit: [Item]) -> String? {
        let tops = outfit.filter { $0.slot == .top || $0.slot == .outer }
        let bottoms = outfit.filter { $0.slot == .bottom }
        switch i.slot {
        case .top, .outer:
            guard tops.count > 1 else { return nil }
            let ordered = wearOrder(tops)
            guard let idx = ordered.firstIndex(where: { $0.id == i.id }) else { return nil }
            if idx == 0 { return "innermost layer, its collar, cuffs or hem visibly peeking out from the layers above" }
            if idx == ordered.count - 1 { return "outermost layer, worn open so the layers beneath show" }
            return "middle layer (layer \(idx + 1) of \(ordered.count) from the skin)"
        case .bottom:
            guard bottoms.count > 1 else { return nil }
            return Stylist.isSkirt(i) ? "worn OVER the trousers, the trouser legs showing below it" : "worn under the skirt, legs visible below the skirt"
        default:
            return nil
        }
    }
}
