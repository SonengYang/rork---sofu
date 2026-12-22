import Foundation

/// Fixed rules for which slot a garment belongs to, so the same kind of piece always lands in the same place
/// no matter what the AI guessed: every cardigan (anything that opens down the front) is outerwear,
/// a pullover is a top. Since 7.7 the slot follows the piece's kind (GarmentKind).
nonisolated enum SlotRules {
    /// Words that make a piece outerwear.
    static let outerWords = ["开衫", "开襟", "针织外套", "外套", "夹克", "风衣", "大衣", "羽绒", "棉服", "棉衣", "皮衣",
                             "冲锋衣", "派克", "西装外套", "西服外套", "拉链卫衣", "卫衣外套", "衬衫外套", "罩衫", "斗篷", "棒球"]
    /// Words that make a piece a top when nothing above says outerwear.
    static let topWords = ["T恤", "t恤", "衬衫", "毛衣", "针织衫", "卫衣", "打底", "背心", "吊带", "Polo", "POLO", "polo",
                           "套头", "高领", "衬衣", "上衣", "短袖", "长袖"]

    static func text(_ name: String, _ style: String?) -> String { name + " " + (style ?? "") }

    static func isOuter(_ text: String) -> Bool {
        if ["裤", "裙"].contains(where: text.contains) { return false }
        if outerWords.contains(where: text.contains) { return true }
        // A blazer ("西装", "西服") is outerwear; suit trousers and skirts are not.
        if text.contains("西装") || text.contains("西服") { return true }
        return false
    }

    /// The slot the rules give a top or outer piece; other slots are left as they are.
    static func slot(for slot: Slot, name: String, style: String?, onePiece: Bool) -> Slot {
        guard slot == .top || slot == .outer, !onePiece else { return slot }
        let t = text(name, style)
        if isOuter(t) { return .outer }
        if slot == .outer, topWords.contains(where: t.contains) { return .top }
        return slot
    }

    /// Existing pieces (migration): the slot rule only.
    static func normalize(_ item: inout Item) {
        let fixed = slot(for: item.slot, name: item.name, style: item.styleName, onePiece: item.isOnePiece)
        guard fixed != item.slot else { return }
        #if DEBUG
        print("slot_rule \(item.name) \(item.slot.rawValue)->\(fixed.rawValue)")
        #endif
        item.slot = fixed
    }

    /// New pieces: picks the kind (the AI's answer, unless the name clearly says outerwear and the AI did not),
    /// then the slot follows the kind. Without a kind the slot rule alone applies.
    static func classify(_ item: inout Item, aiKind: String?) {
        let byAI = aiKind.flatMap(GarmentKind.from(label:))
        let byName = GarmentKind.infer(item, keepSlot: false)
        if item.slot == .acc && byAI == nil {
            item.kind = nil
            return
        }
        var chosen = byAI ?? byName
        if let n = byName, n.isOuter, !(byAI?.isOuter ?? false), n.group == (byAI?.group ?? n.group) { chosen = n }
        if let chosen {
            #if DEBUG
            print("kind_rule \(item.name) ai=\(byAI?.rawValue ?? "-") name=\(byName?.rawValue ?? "-") -> \(chosen.rawValue)")
            #endif
            item.setKind(chosen)
        } else {
            normalize(&item)
        }
    }

    /// Line added to every recognition prompt so the AI follows the same rule.
    static let promptRule = """
    部位判断固定规则（必须遵守）：前面能打开的（开衫、针织开襟衫、拉链卫衣、衬衫外套、西装外套、夹克、棒球衫）一律 outer，不管薄厚；\
    套头的（毛衣、毛衫、卫衣、T 恤、衬衫）一律 top。
    """
}
