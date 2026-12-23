import Foundation

/// All advice copy. Rules: reason ≤ 28 chars and names a technique; no body judgements;
/// praise is falsifiable (numbers, item names); every suggestion carries a risk.
enum Copywriter {
    nonisolated static func clamp(_ s: String, _ limit: Int = 28) -> String {
        s.count <= limit ? s : String(s.prefix(limit - 1)) + "。"
    }

    static func reason(outfit: [Item], occasion: Occasion, city: City, lucky: String) -> (why: String, risk: String) {
        let outer = outfit.first { $0.slot == .outer }
        let top = outfit.first { $0.slot == .top }
        let accent = outfit.first { $0.isAccent }
        let warm = outfit.filter { $0.tone == .warm && !$0.isAccent }

        let risk: String = {
            if let outer, outer.tags.contains("short") { return "短外套敞开穿，里外两层的比例更松弛" }
            if let outer, outer.tags.contains("long") { return "长大衣配平底时，裤脚盖住鞋面一半" }
            if let outer, outer.formality >= 5 { return "西装外套别扣满，坐下时肩线会顶起" }
            if top?.isOnePiece == true { return "裙摆过膝，上下台阶记得提一下" }
            return "早晚温差 \(city.high - city.low)℃，多带一件薄外搭"
        }()

        // 8.3: a line only this outfit can claim comes first, whatever the occasion.
        if let line = specific(outfit) { return (clamp(line, 32), risk) }
        let why: String
        switch occasion {
        case .wedding:
            why = top?.isOnePiece == true ? "\(top!.colorName)托住浅色，低跟踩草坪不陷。" : "整身不出全白，亮色只留一处。"
        case .client, .interview:
            why = "深浅两色压住全身，只在领口留一道亮。"
        case .business:
            why = outfit.contains(where: Stylist.isTie) ? "领带压住衣领，皮带和鞋同色。" : "整身一个深色，衣领是唯一的亮。"
        case .date:
            if let accent {
                why = "只留\(accent.colorName)一处亮，其余收干净。"
            } else {
                why = "一处柔软的材质，其余全部收干净。"
            }
        case .party, .casual:
            if warm.count >= 3 {
                why = "同色三阶：\(warm.prefix(3).map(\.colorName).joined(separator: "、"))由浅到深。"
            } else {
                why = "上松下直，坐一晚上也不起褶。"
            }
        case .commute:
            if let accent {
                why = "一个亮点其余做标点：只让\(accent.colorName)出声。"
            } else if warm.count >= 3 {
                why = "同色三阶：\(warm.prefix(3).map(\.colorName).joined(separator: "、"))由浅到深。"
            } else {
                why = "上下同一深浅，线条利落，一眼不乱。"
            }
        }
        return (clamp(why), risk)
    }

    /// 8.3: one observation that only this outfit can claim, naming the pieces (never a line that fits any outfit).
    static func specific(_ outfit: [Item]) -> String? {
        let clothes = outfit.filter { [.top, .bottom, .outer].contains($0.slot) }
        let all = outfit.filter { $0.slot != .acc || $0.accKind == .scarf }
        let tops = outfit.filter { $0.slot == .top && !$0.isOnePiece }
        // 1. A visible layer, in the order the pieces are actually worn.
        let upper = Layering.wearOrder(outfit.filter { $0.slot == .top || $0.slot == .outer })
        if upper.count >= 2 {
            let inner = upper[0], next = upper[1]
            if Stylist.isShirt(inner) || Stylist.isPolo(inner), Stylist.canLayer(base: inner, over: next) {
                return "\(shortName(inner))的领子翻在\(shortName(next))外，层次落在领口。"
            }
            if Stylist.isTurtleneck(inner) {
                return "\(shortName(inner))从\(shortName(next))领口露出一截，颈间多一层。"
            }
            if Stylist.opensOver(next) && !Stylist.isPolo(inner) && (Stylist.isTee(inner) || Stylist.isCami(inner)) {
                return "\(shortName(next))敞开穿，露出里面的\(inner.colorName)\(shortName(inner))。"
            }
        }
        // 2. A colour that appears twice, in two different places.
        for i in all.indices {
            for j in all.indices where j > i && all[i].slot != all[j].slot {
                let a = all[i], b = all[j]
                guard !a.colorName.isEmpty, a.tone != .neutral || a.isAccent || b.isAccent else { continue }
                let d = ColorScience.ciede2000(ColorScience.lab(hex: a.color), ColorScience.lab(hex: b.color)).e00
                if d < 10 { return "\(shortName(a))和\(shortName(b))同是\(a.colorName)，上下连成一体。" }
            }
        }
        // 3. One saturated piece against neutrals.
        let accents = outfit.filter(\.isAccent)
        if accents.count == 1, let a = accents.first {
            return "只让\(shortName(a))的\(a.colorName)出声，其余做底。"
        }
        // 4. Fit contrast between top and bottom.
        if let top = tops.last, let bottom = outfit.first(where: { $0.slot == .bottom }) {
            let t = OutfitScorer.fitValue(top), b = OutfitScorer.fitValue(bottom)
            if t == -1 && b == 1 { return "\(shortName(top))利落、\(shortName(bottom))放松，有收有放。" }
            if t == 1 && b == -1 { return "\(shortName(top))宽、\(shortName(bottom))窄，轮廓干净。" }
        }
        // 5. Texture contrast.
        let fabrics = clothes.compactMap { i in i.fabric.flatMap { $0.isEmpty ? nil : (i, $0) } }
        if fabrics.count >= 2, let a = fabrics.first, let b = fabrics.first(where: { $0.1 != a.1 }) {
            return "\(a.1)的\(shortName(a.0))配\(b.1)的\(shortName(b.0))，质感拉开了。"
        }
        // 6. Shoes setting the tone.
        if let shoe = outfit.first(where: { $0.slot == .shoes }), let bottom = outfit.first(where: { $0.slot == .bottom }),
           abs(shoe.formality - bottom.formality) >= 2 {
            return shoe.formality > bottom.formality
                ? "\(shortName(bottom))配\(shortName(shoe))，一松一正刚好。"
                : "\(shortName(bottom))配\(shortName(shoe))，正式里带点松弛。"
        }
        return nil
    }

    static func luckyLine(lucky: String, outfit: [Item]) -> String {
        if let hit = outfit.first(where: { $0.colorName == lucky }) {
            return "今日幸运色 \(lucky) · 已落在\(shortName(hit))上"
        }
        return "今日幸运色 \(lucky) · 这身没用上，不必硬凑"
    }

    nonisolated static func shortName(_ item: Item) -> String {
        let suffixes = ["围巾", "风衣", "大衣", "外套", "针织", "衬衫", "裤", "裙", "鞋", "包", "托特", "开衫", "靴", "毛衣", "卫衣"]
        return suffixes.first { item.name.hasSuffix($0) } ?? item.name
    }

    /// One line explaining a swap candidate relative to the current piece.
    static func swapReason(candidate c: Item, current: Item?, outfit: [Item]) -> String {
        guard let cur = current else { return "补上这一件，整身更完整" }
        if c.tags.contains("long") && cur.tags.contains("short") { return "比短款更显线条利落" }
        if c.formality > cur.formality {
            let outerName = outfit.first { $0.slot == .outer }.map { shortName($0) } ?? "外套"
            return "比\(shortName(cur))利落，配\(outerName)像去谈事"
        }
        if c.formality < cur.formality { return "比\(shortName(cur))松弛，下班直接去吃饭" }
        if c.minTemp < cur.minTemp - 3 { return "更厚一档，早晚温差也扛得住" }
        let dominant = outfit.filter { $0.tone == .warm }.count >= outfit.filter { $0.tone == .cool }.count ? ColorTone.warm : .cool
        if c.tone == dominant { return "和这身同一色调，整身更安静" }
        if c.tone == .neutral { return "\(c.colorName)不抢戏，亮点留给配饰" }
        return "换成\(c.colorName)，记得只留这一处亮"
    }

    // MARK: Makeup

    static func suggestedLook(for occasion: Occasion) -> String {
        switch occasion {
        case .commute, .client, .business, .interview: "commute"
        case .party, .wedding, .date, .casual: "date"
        }
    }

    static func makeupHint(_ look: MakeupLook) -> String {
        switch look.id {
        case "none": "什么都不画，保湿防晒就够"
        case "commute": "眉毛顺一顺就够，唇别太冷"
        case "date": "腮红往上提，唇用豆沙"
        case "redlip": "其余全部收住，只留红唇"
        default: "润色乳就够，别上粉底"
        }
    }

    /// Steps adapted to the outfit's palette and occasion. Describes actions, never the face.
    static func makeupSteps(_ look: MakeupLook, outfit: [Item], occasion: Occasion) -> String {
        var lines = [look.steps]
        let accent = outfit.first { $0.isAccent }
        let lowSaturation = outfit.filter(\.isAccent).isEmpty || outfit.filter(\.isAccent).count == 1 && accent?.slot == .acc

        if occasion == .wedding && look.id == "redlip" {
            lines.append("婚礼上正红容易和新娘的唇色撞上，建议退一档，用玫瑰豆沙。")
        } else if look.id == "redlip" && lowSaturation {
            lines.append("这身整体低饱和，正红会单独跳出来，换豆沙更稳。")
        }
        if let accent, look.intensity >= 2, look.id != "redlip" {
            lines.append("\(shortName(accent))已经是\(accent.colorName)，唇色收在豆沙，别跟它抢。")
        } else if let accent, look.id == "redlip" {
            lines.append("\(accent.colorName)\(shortName(accent))和正红同时出现会互相抢，二选一。")
        }
        if (occasion == .commute || occasion == .client || occasion == .business) && look.intensity >= 1 && look.intensity < 3 {
            lines.append("办公室顶灯偏黄，冷调唇色在灯下会发灰。")
        }
        return lines.joined(separator: "")
    }
}
