import Foundation

/// 色彩和谐（0–100），只用 LAB：色相差 35%、明度差 25%、饱和度比 20%、色温一致 20%。
/// 材质、图案不算进来；肤色适配单独计算，不进这个分。
extension OutfitScorer {

    struct ColourParts {
        var hue: Double
        var light: Double
        var chroma: Double
        var temp: Double
        var basic: Bool
    }

    /// 主色 85%、辅色 15%。
    func mixedLab(_ i: Item) -> LabColor {
        let main = ColorScience.lab(hex: i.color)
        guard let c2 = i.color2, ColorScience.isValidHex(c2) else { return main }
        let s = ColorScience.lab(hex: c2)
        return LabColor(l: 0.85 * main.l + 0.15 * s.l, a: 0.85 * main.a + 0.15 * s.a, b: 0.85 * main.b + 0.15 * s.b)
    }

    /// 黑、白、灰、米、驼、卡其、牛仔蓝算中性色，可以做冷暖过渡。
    func isNeutralPiece(_ i: Item) -> Bool {
        if i.name.contains("牛仔") || (i.fabric ?? "").contains("牛仔") || i.colorName.contains("牛仔") { return true }
        return Aesthetics.isNeutral(mixedLab(i))
    }

    /// 上装 vs 下装（主）；有外套时外套也和上下比；连衣裙比外套和鞋。
    func colourPairs(_ outfit: [Item]) -> [(Item, Item, Double)] {
        let top = outfit.first { $0.slot == .top }
        let bottom = outfit.first { $0.slot == .bottom }
        let outer = outfit.first { $0.slot == .outer }
        let shoes = outfit.first { $0.slot == .shoes }
        var pairs: [(Item, Item, Double)] = []
        if let top, top.isOnePiece {
            if let outer { pairs.append((top, outer, 1)) }
            if let shoes { pairs.append((top, shoes, outer == nil ? 1 : 0.6)) }
        } else {
            if let top, let bottom { pairs.append((top, bottom, 1)) }
            if let outer, let bottom { pairs.append((outer, bottom, 0.8)) }
            if let outer, let top { pairs.append((outer, top, 0.5)) }
        }
        if pairs.isEmpty {
            let parts = outfit.filter { Aesthetics.isClothes($0) || $0.slot == .shoes }
            if parts.count >= 2 { pairs.append((parts[0], parts[1], 1)) }
        }
        return pairs
    }

    // MARK: Sub-scores, 0–100

    static func hueScore(_ dh: Double, achromatic: Bool, neutralBridge: Bool) -> Double {
        if achromatic { return 92 }
        switch dh {
        case ..<10: return 100 - dh
        case ..<30: return 85 - (dh - 10) * 0.75
        case ..<120: return 70 - (dh - 30) * 20 / 90
        default:
            let s = 50 - (dh - 120) / 3
            return neutralBridge ? min(50, s + 8) : s
        }
    }

    static func lightScore(_ dl: Double) -> Double {
        switch dl {
        case ..<10: return 60 + dl * 1.5
        case ..<15: return 75 + (dl - 10) * 2
        case ...40: return 100 - abs(dl - 27.5) * 15 / 12.5
        case ...60: return 85 - (dl - 40) * 1.25
        default: return max(40, 60 - (dl - 60) * 0.5)
        }
    }

    // MARK: Dimension

    func colour(_ outfit: [Item]) -> DimensionScore {
        let w = ctx.weights
        let pairs = colourPairs(outfit)
        guard !pairs.isEmpty else {
            return DimensionScore(dimension: .colour, value: 0.85, weight: 0, status: nil, note: "一身一个颜色，简洁统一。")
        }
        let clothes = outfit.filter { Aesthetics.isClothes($0) || $0.slot == .shoes }
        let hasNeutral = clothes.contains(where: isNeutralPiece)
        // 降级：颜色数据不全时只用色相差 + 明度差。
        let basic = outfit.filter { Aesthetics.isClothes($0) }.contains { !ColorScience.isValidHex($0.color) }

        // A 色相差 + B 明度差：按配对加权
        var hue = 0.0, light = 0.0, sumW = 0.0
        for (x, y, pw) in pairs {
            let lx = mixedLab(x), ly = mixedLab(y)
            let achromatic = lx.chroma < 10 || ly.chroma < 10
            let dh = Aesthetics.hueGap(lx.hue, ly.hue)
            let bridge = clothes.contains { $0.id != x.id && $0.id != y.id && isNeutralPiece($0) }
            hue += pw * Self.hueScore(dh, achromatic: achromatic, neutralBridge: bridge)
            light += pw * Self.lightScore(abs(lx.l - ly.l))
            sumW += pw
        }
        hue /= sumW; light /= sumW

        // C 饱和度比：主次分明最好
        let big = outfit.filter(Aesthetics.isClothes)
        let small = outfit.filter { !Aesthetics.isClothes($0) && Aesthetics.area($0, in: outfit) > 0 }
        let highBig = big.filter { mixedLab($0).chroma >= 40 }
        var chroma: Double
        var accentSmall = false
        if highBig.isEmpty {
            if small.contains(where: { mixedLab($0).chroma >= 40 }) { chroma = 95; accentSmall = true }
            else if big.allSatisfy({ mixedLab($0).chroma < 20 }) { chroma = 80 }
            else { chroma = 78 }
        } else if highBig.count == 1 {
            let h = highBig[0]
            let othersLow = big.filter { $0.id != h.id }.allSatisfy { mixedLab($0).chroma < 25 }
            let smaller = Aesthetics.area(h, in: outfit) < big.filter { $0.id != h.id }.reduce(0) { $0 + Aesthetics.area($1, in: outfit) }
            chroma = othersLow ? (smaller ? 96 : 88) : 68
            accentSmall = othersLow && smaller
        } else {
            let gap = Aesthetics.hueGap(mixedLab(highBig[0]).hue, mixedLab(highBig[1]).hue)
            chroma = gap < 15 ? 60 : 48
        }

        // D 色温一致：b* 显著为正偏暖，显著为负偏冷；中性色不计冷暖，只做过渡
        let tempParts = outfit.filter { (Aesthetics.isClothes($0) || $0.slot == .shoes || $0.slot == .bag || $0.accKind == .scarf) && !isNeutralPiece($0) }
        let warm = tempParts.filter { mixedLab($0).b > 10 }
        let cool = tempParts.filter { mixedLab($0).b < -5 }
        let temp: Double = warm.isEmpty || cool.isEmpty ? 92 : (hasNeutral ? 70 : 40)

        let total: Double
        if basic {
            total = (w.colourHue * hue + w.colourLight * light) / (w.colourHue + w.colourLight)
        } else {
            total = w.colourHue * hue + w.colourLight * light + w.colourChroma * chroma + w.colourTemp * temp
        }
        let parts = ColourParts(hue: hue, light: light, chroma: chroma, temp: temp, basic: basic)
        let note = colourNote(outfit, parts: parts, total: total, pairs: pairs, highBig: highBig,
                              warm: warm, cool: cool, hasNeutral: hasNeutral, accentSmall: accentSmall)
        return DimensionScore(dimension: .colour, value: max(0, min(1, total / 100)), weight: 0, status: nil, note: note)
    }

    // MARK: Explanation

    private func colourNote(_ outfit: [Item], parts p: ColourParts, total: Double, pairs: [(Item, Item, Double)],
                            highBig: [Item], warm: [Item], cool: [Item], hasNeutral: Bool, accentSmall: Bool) -> String {
        let main = pairs[0]
        let lx = mixedLab(main.0), ly = mixedLab(main.1)
        let achromatic = lx.chroma < 10 || ly.chroma < 10
        let dh = Aesthetics.hueGap(lx.hue, ly.hue)
        let dl = abs(lx.l - ly.l)

        if total < 60 {
            // 指出最低的子项和具体怎么改
            var subs: [(String, Double)] = [("hue", p.hue), ("light", p.light)]
            if !p.basic { subs += [("chroma", p.chroma), ("temp", p.temp)] }
            let worst = subs.min { $0.1 < $1.1 }?.0 ?? "hue"
            var reason: String
            var swapOut: Item = main.1
            switch worst {
            case "light":
                reason = dl < 10 ? "\(main.0.colorName)和\(main.1.colorName)明度太接近，层次弱"
                                 : "\(main.0.colorName)和\(main.1.colorName)明暗对比太强，有割裂感"
            case "chroma" where highBig.count >= 2:
                reason = "\(highBig[0].colorName)和\(highBig[1].colorName)饱和度都偏高、面积差不多，互相抢"
                swapOut = highBig.first { $0.slot == .bottom } ?? highBig[1]
            case "temp" where !warm.isEmpty && !cool.isEmpty:
                reason = "\(warm[0].colorName)偏暖、\(cool[0].colorName)偏冷，中间没有中性色过渡"
                swapOut = [warm[0], cool[0]].first { $0.slot == .bottom } ?? cool[0]
            default:
                reason = "\(main.0.colorName)和\(main.1.colorName)色相差很大" + (hasNeutral ? "" : "，中间没有中性色过渡")
            }
            return "色彩偏弱，因为\(reason)。如果想调整，可以\(swapSuggestion(for: swapOut, in: outfit))。"
        }

        var lines: [String] = []
        if p.hue >= 85 {
            lines.append(achromatic ? "中性色打底，和其他颜色都不冲突。" : "上下装的色相接近，形成了稳定的类似色协调。")
        } else if p.hue >= 70 && dh < 30 {
            lines.append("上下装是相邻色，过渡自然。")
        }
        if p.light >= 85 { lines.append("明度有层次，视觉上不刺眼也不平淡。") }
        if !p.basic {
            if accentSmall { lines.append("高饱和色只做了小面积点缀，整体不抢。") }
            if !warm.isEmpty && !cool.isEmpty && hasNeutral { lines.append("冷暖色调之间用了中性色过渡，没有直接冲突。") }
            else if p.temp >= 85 && lines.count < 2 && (!warm.isEmpty || !cool.isEmpty) { lines.append("冷暖倾向一致，整体统一。") }
        }
        if lines.isEmpty {
            // 60–72 之间：说清楚哪里弱
            if dl < 10 { return "明度接近，层次感弱一些，可以加一件深色或浅色单品拉开。" }
            if dl > 60 { return "明暗对比偏强，加一件中间色调的单品会更顺。" }
            if !p.basic && p.chroma < 70 { return "两件颜色都比较鲜艳，留一件做主角会更清楚。" }
            if dh >= 30 && !achromatic { return "上下是对比色，控制一边的面积或饱和度会更稳。" }
            return "颜色关系平稳。"
        }
        return lines.prefix(2).joined()
    }

    /// A real piece from the user's wardrobe that would fix the colour, else a plain direction.
    private func swapSuggestion(for piece: Item, in outfit: [Item]) -> String {
        let inOutfit = Set(outfit.map(\.id))
        let candidate = ctx.wardrobe
            .filter { $0.slot == piece.slot && !inOutfit.contains($0.id) && $0.owned && $0.isOnePiece == piece.isOnePiece }
            .filter { abs($0.formality - piece.formality) <= 1 && isNeutralPiece($0) }
            .first
        if let candidate { return "换上你的\(candidate.name)" }
        switch piece.slot {
        case .bottom: return "换一条米白或浅卡其下装"
        case .top: return piece.isOnePiece ? "外面加一件米白或驼色外套" : "换一件白色或浅灰上衣"
        case .outer: return "换一件驼色、灰色或黑色外套"
        case .shoes: return "换一双黑色、白色或棕色的鞋"
        default: return "换成中性色"
        }
    }
}
