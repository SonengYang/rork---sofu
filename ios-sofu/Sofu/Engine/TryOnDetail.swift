import Foundation

/// 手动生成试穿图时拼的细节控制词：配饰看得见、叠穿/塞衣角、材质词。只按这套里真实的单品写，不改识别和评分。
nonisolated enum TryOnDetail {

    static func lines(_ items: [Item]) -> [String] {
        var out: [String] = []
        if let acc = accessoryLine(items) { out.append(acc) }
        if let layer = layeringLine(items) { out.append(layer) }
        if let tuck = tuckLine(items) { out.append(tuck) }
        if let mat = materialLine(items) { out.append(mat) }
        return out
    }

    static func text(_ items: [Item]) -> String? {
        let l = lines(items)
        return l.isEmpty ? nil : l.joined(separator: "\n")
    }

    /// 任务九：存档里的技巧修饰词 + 已配且这套里真有的配饰修饰词（点了【不需要】就不拼）。
    static func packLines(_ items: [Item], pack: AccPack?) -> [String] {
        guard let pack else { return [] }
        var out: [String] = []
        if let t = pack.techniquePrompt?.trimmingCharacters(in: .whitespacesAndNewlines), !t.isEmpty, pack.techniqueId != nil {
            out.append("Styling technique: \(t).")
        }
        // 复查（12-12）：袋子建议也画进上身图（袋子不入库，不受【不需要】影响）。
        if let s = pack.selectedSock, let p = sockPrompt(s, items: items) { out.append(p) }
        if pack.hidden != true, let prompts = pack.accPrompts {
            let ids = Set(items.map(\.id))
            for id in pack.accIds where ids.contains(id) {
                if let m = prompts[id]?.trimmingCharacters(in: .whitespacesAndNewlines), !m.isEmpty {
                    out.append("Accessory detail: \(m).")
                }
            }
        }
        return out
    }

    static func text(_ items: [Item], pack: AccPack?) -> String? {
        let l = lines(items) + packLines(items, pack: pack)
        return l.isEmpty ? nil : l.joined(separator: "\n")
    }

    /// 把存档里的中文袋子建议转成英文生图词；老存档同样适用。没有鞋就不写。
    static func sockPrompt(_ advice: String, items: [Item]) -> String? {
        guard items.contains(where: { $0.slot == .shoes }) else { return nil }
        // 试穿只呈现首选，旧存档没有分隔符时仍使用原建议。
        let advice = advice.components(separatedBy: "；备选")[0]
        let socks: String
        if advice.contains("隐形") { socks = "no-show invisible socks, ankles bare between the hem and the shoes" }
        else if advice.contains("低帮短袜") { socks = "low ankle socks matching the shoes" }
        else if advice.contains("裤同色及膝袜") { socks = "knee-high socks matching the trousers" }
        else if advice.contains("下装同色连裤厚打底袜") { socks = "thick opaque tights matching the bottoms" }
        else if advice.contains("下装同色中筒袜") { socks = "mid-calf socks matching the bottoms" }
        else if advice.contains("米色中筒袜") { socks = "cream mid-calf socks" }
        else if advice.contains("黑色中筒袜") { socks = "black mid-calf socks" }
        else if advice.contains("克莱因蓝中筒袜") { socks = "Klein blue mid-calf socks" }
        else if advice.contains("打底袜") { socks = advice.contains("鞋同色") ? "thick opaque tights matching the shoes" : "thick opaque tights covering the legs" }
        else if advice.contains("裸色丝袜") && !advice.contains("黑丝") { socks = "sheer nude stockings" }
        else if advice.contains("黑丝") { socks = "sheer black stockings" }
        else if advice.contains("酒红中筒袜") { socks = "burgundy mid-calf socks" }
        else if advice.contains("深灰中筒袜") { socks = "dark grey mid-calf socks" }
        else if advice.contains("白色中筒袜") { socks = "white mid-calf socks" }
        else if advice.contains("鞋同色中筒袜") { socks = "mid-calf socks matching the shoes, covering the ankles" }
        else if advice.contains("上衣同色的中筒袜") { socks = "mid-calf socks matching the top" }
        else if advice.contains("包同色的中筒袜") { socks = "mid-calf socks matching the bag" }
        else if advice.contains("彩色袜") { socks = "colourful crew socks (burgundy or klein blue) peeking above the shoes as an accent" }
        else if advice.contains("中筒袜") { socks = "mid-calf crew socks in a colour echoing the top or bag, visible above the shoes" }
        else if advice.contains("黑色或深灰") { socks = "black or dark grey socks" }
        else if advice.contains("白色或米色") { socks = "white or cream socks" }
        else { socks = "socks in the same colour as the shoes" }
        return "Socks / legwear: \(socks)."
    }

    static func avoid(_ pack: AccPack?) -> String? {
        guard let pack, pack.techniqueId != nil,
              let a = pack.techniqueAvoid?.trimmingCharacters(in: .whitespacesAndNewlines), !a.isEmpty else { return nil }
        return a
    }

    // MARK: 配饰

    static func accessoryWord(_ i: Item) -> String? {
        guard i.slot == .acc else { return nil }
        let metal: String = switch Jewelry.metal(i) {
        case "gold": "gold "
        case "silver", "platinum": "silver "
        case "rose": "rose-gold "
        case "pearl": "pearl "
        case "brass": "brass "
        default: ""
        }
        switch Jewelry.sub(i) {
        case "chain_fine": return "a delicate fine \(metal)necklace"
        case "chain_thick": return "a chunky \(metal)chain necklace"
        case "pendant": return "a long \(metal)pendant necklace"
        case "ear_long": return "statement long drop \(metal)earrings"
        case "ear_stud": return "small \(metal)stud earrings"
        case "ear_hoop": return "\(metal)hoop earrings"
        case "ring_bold", "ring_plain": return "a \(metal)ring on the hand"
        case "bracelet", "bangle": return "a \(metal)bracelet on the wrist"
        case "brooch": return "a \(metal)brooch"
        default: break
        }
        switch i.accKind {
        case .glasses:
            let t = i.name + (i.glassesStyle ?? "")
            if t.contains("墨镜") || i.glassesStyle == "sun" { return "sunglasses" }
            if t.contains("复古") || t.contains("圆框") || i.glassesStyle == "round" { return "retro round glasses" }
            return "glasses"
        case .hat: return "the hat"
        case .watch: return "a \(metal)wristwatch"
        case .scarf: return "the scarf"
        case .belt: return "the belt at the waist"
        case .tie: return "the tie"
        default: return i.accKind == .jewelry ? "the \(metal)jewellery" : nil
        }
    }

    static func accessoryLine(_ items: [Item]) -> String? {
        let words = items.compactMap(accessoryWord)
        guard !words.isEmpty else { return nil }
        return "Accessories must be clearly visible in the photo: \(words.joined(separator: ", "))."
    }

    // MARK: 叠穿与塞衣角

    static func layeringLine(_ items: [Item]) -> String? {
        let tops = items.filter { $0.slot == .top && !$0.isOnePiece }
        guard tops.count >= 2 else { return nil }
        let ordered = Layering.wearOrder(tops)
        guard let inner = ordered.first, let outer = ordered.last, inner.id != outer.id else { return nil }
        return "Layered look: the collar of the inner \(inner.name) shows above the \(outer.name)."
    }

    static func tuckLine(_ items: [Item]) -> String? {
        guard let bottom = items.first(where: { $0.slot == .bottom }) else { return nil }
        let high = ItemAttrs.resolve(bottom).waistRise == "high"
        let tuckTop = items.first { $0.slot == .top && !$0.isOnePiece && SixScore.isTuckable($0) }
        guard high || tuckTop != nil else { return nil }
        if high && tuckTop != nil { return "Top tucked into the waistband, high-waisted bottoms, a clearly defined waistline." }
        if high { return "High-waisted bottoms with a clearly defined waistline." }
        return "Top tucked into the waistband, a clearly defined waistline."
    }

    // MARK: 材质

    static func materialLine(_ items: [Item]) -> String? {
        var words: [String] = []
        for i in items where [.top, .bottom, .outer].contains(i.slot) {
            let t = ItemAttrs.text(i)
            if ["粗花呢", "灯芯绒", "粗棒", "呢子"].contains(where: t.contains) || i.materialFeel == "heavy" {
                words.append("\(i.name): heavy textured fabric")
            } else if i.materialFeel == "drape" || i.materialFeel == "soft" || ItemAttrs.resolve(i).structure == "soft" {
                words.append("\(i.name): soft fluid drape")
            } else if i.materialFeel == "crisp" || ItemAttrs.resolve(i).structure == "crisp" {
                words.append("\(i.name): crisp sharp tailoring")
            }
        }
        guard !words.isEmpty else { return nil }
        return "Fabric feel: " + words.joined(separator: "; ") + "."
    }
}
