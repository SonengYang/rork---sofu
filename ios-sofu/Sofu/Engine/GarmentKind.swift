import Foundation

/// 衣橱第一层：上衣（含外套）、裤子、裙子、鞋子、包、配饰。
nonisolated enum WardrobeGroup: String, CaseIterable, Identifiable, Sendable {
    case tops, pants, skirts, shoes, bags, acc

    var id: String { rawValue }

    var label: String {
        switch self {
        case .tops: "上衣"
        case .pants: "裤子"
        case .skirts: "裙子"
        case .shoes: "鞋子"
        case .bags: "包"
        case .acc: "配饰"
        }
    }

    /// The slot a piece gets when only the group is known.
    var defaultSlot: Slot {
        switch self {
        case .tops: .top
        case .pants, .skirts: .bottom
        case .shoes: .shoes
        case .bags: .bag
        case .acc: .acc
        }
    }

    var kinds: [GarmentKind] { GarmentKind.allCases.filter { $0.group == self } }

    static func of(_ item: Item) -> WardrobeGroup {
        if let k = item.garmentKind { return k.group }
        switch item.slot {
        case .top: return item.isOnePiece && item.name.contains("裙") ? .skirts : .tops
        case .outer: return .tops
        case .bottom: return item.name.contains("裙") || (item.styleName ?? "").contains("裙") ? .skirts : .pants
        case .shoes: return .shoes
        case .bag: return .bags
        case .acc: return .acc
        }
    }
}

/// 衣橱第二层：具体品类。它决定部位（开衫、西装、夹克一律外套），所以同一种衣服永远落在同一处。
/// 存在 Item.kind（rawValue）；老数据按名称推断。
nonisolated enum GarmentKind: String, CaseIterable, Identifiable, Codable, Sendable {
    // 上衣 · 外套（从厚到薄）
    case down, padded, coat, trench, blazer, jacket, baseball, zipHoodie, cardigan, vest
    // 上衣 · 内搭
    case hoodie, sweater, knit, shirt, polo, longTee, tee, tank
    // 裤子
    case jeans, trousers, casualPants, sweatpants, shorts, leggings, jumpsuit
    // 裙子
    case dress, skirt, miniSkirt, longSkirt
    // 鞋子
    case sneakers, skate, leather, boots, heels, flats, sandals
    // 包
    case tote, crossbody, shoulder, handbag, backpack, clutch, waistBag

    var id: String { rawValue }

    var label: String {
        switch self {
        case .down: "羽绒服"
        case .padded: "棉服"
        case .coat: "大衣"
        case .trench: "风衣"
        case .blazer: "西装外套"
        case .jacket: "夹克"
        case .baseball: "棒球衫"
        case .zipHoodie: "拉链卫衣"
        case .cardigan: "开衫"
        case .vest: "马甲"
        case .hoodie: "卫衣"
        case .sweater: "毛衣"
        case .knit: "毛衫"
        case .shirt: "衬衫"
        case .polo: "Polo 衫"
        case .longTee: "长袖 T 恤"
        case .tee: "短袖"
        case .tank: "背心吊带"
        case .jeans: "牛仔裤"
        case .trousers: "西裤"
        case .casualPants: "休闲裤"
        case .sweatpants: "运动裤"
        case .shorts: "短裤"
        case .leggings: "打底裤"
        case .jumpsuit: "连体裤"
        case .dress: "连衣裙"
        case .skirt: "半身裙"
        case .miniSkirt: "短裙"
        case .longSkirt: "长裙"
        case .sneakers: "运动鞋"
        case .skate: "板鞋帆布鞋"
        case .leather: "皮鞋"
        case .boots: "靴子"
        case .heels: "高跟鞋"
        case .flats: "平底鞋"
        case .sandals: "凉鞋拖鞋"
        case .tote: "托特包"
        case .crossbody: "斜挎包"
        case .shoulder: "单肩包"
        case .handbag: "手提包"
        case .backpack: "双肩包"
        case .clutch: "手拿包"
        case .waistBag: "腰包胸包"
        }
    }

    var group: WardrobeGroup {
        switch self {
        case .down, .padded, .coat, .trench, .blazer, .jacket, .baseball, .zipHoodie, .cardigan, .vest,
             .hoodie, .sweater, .knit, .shirt, .polo, .longTee, .tee, .tank: .tops
        case .jeans, .trousers, .casualPants, .sweatpants, .shorts, .leggings, .jumpsuit: .pants
        case .dress, .skirt, .miniSkirt, .longSkirt: .skirts
        case .sneakers, .skate, .leather, .boots, .heels, .flats, .sandals: .shoes
        case .tote, .crossbody, .shoulder, .handbag, .backpack, .clutch, .waistBag: .bags
        }
    }

    var isOuter: Bool {
        [.down, .padded, .coat, .trench, .blazer, .jacket, .baseball, .zipHoodie, .cardigan, .vest].contains(self)
    }

    var isOnePiece: Bool { self == .dress || self == .jumpsuit }

    /// The slot this kind always takes.
    var slot: Slot {
        if isOuter { return .outer }
        if isOnePiece { return .top }
        switch group {
        case .tops: return .top
        case .pants, .skirts: return .bottom
        case .shoes: return .shoes
        case .bags: return .bag
        case .acc: return .acc
        }
    }

    var keywords: [String] {
        switch self {
        case .down: ["羽绒"]
        case .padded: ["棉服", "棉衣", "棉袄", "派克", "冲锋衣内胆"]
        case .coat: ["大衣", "毛呢外套", "呢子", "呢外套"]
        case .trench: ["风衣"]
        case .blazer: ["西装外套", "西服外套", "西装", "西服", "西装上衣"]
        case .jacket: ["夹克", "皮衣", "机车", "冲锋衣", "飞行员", "工装外套", "牛仔外套", "衬衫外套", "防晒衣", "外套"]
        case .baseball: ["棒球"]
        case .zipHoodie: ["拉链卫衣", "卫衣外套", "连帽外套", "开衫卫衣"]
        case .cardigan: ["开衫", "开襟", "针织外套", "毛衣外套"]
        case .vest: ["马甲", "背心外套"]
        case .hoodie: ["卫衣"]
        case .sweater: ["毛衣", "粗针", "粗棒针"]
        case .knit: ["毛衫", "针织衫", "羊绒衫", "羊毛衫", "细针", "针织上衣", "针织"]
        case .shirt: ["衬衫", "衬衣"]
        case .polo: ["polo"]
        case .longTee: ["长袖t恤", "长袖t", "长袖", "打底衫", "秋衣"]
        case .tee: ["短袖", "短t", "t恤", "tee"]
        case .tank: ["背心", "吊带", "无袖"]
        case .jeans: ["牛仔裤"]
        case .trousers: ["西裤", "西装裤", "正装裤", "西服裤"]
        case .casualPants: ["休闲裤", "工装裤", "阔腿裤", "直筒裤", "卡其裤", "灯芯绒裤", "裤"]
        case .sweatpants: ["运动裤", "卫裤", "束脚裤", "瑜伽裤", "慢跑裤"]
        case .shorts: ["短裤", "五分裤"]
        case .leggings: ["打底裤", "秋裤", "紧身裤", "legging"]
        case .jumpsuit: ["连体", "工装连身"]
        case .dress: ["连衣裙", "衬衫裙", "吊带裙", "针织裙", "毛衣裙", "卫衣裙", "礼服裙"]
        case .skirt: ["半身裙", "裙"]
        case .miniSkirt: ["短裙", "迷你裙", "超短裙"]
        case .longSkirt: ["长裙", "半身长裙", "及踝裙"]
        case .sneakers: ["运动鞋", "老爹鞋", "跑鞋", "德训", "球鞋", "训练鞋"]
        case .skate: ["板鞋", "帆布鞋", "小白鞋"]
        case .leather: ["乐福", "德比", "牛津", "皮鞋", "布洛克", "孟克"]
        case .boots: ["靴"]
        case .heels: ["高跟", "细跟", "猫跟"]
        case .flats: ["平底", "芭蕾", "玛丽珍", "单鞋"]
        case .sandals: ["凉鞋", "拖鞋", "洞洞", "人字", "勃肯"]
        case .tote: ["托特", "购物袋", "大容量"]
        case .crossbody: ["斜挎", "邮差", "相机包"]
        case .shoulder: ["单肩", "腋下", "法棍", "流浪"]
        case .handbag: ["手提", "公文"]
        case .backpack: ["双肩", "背包"]
        case .clutch: ["手拿", "晚宴"]
        case .waistBag: ["腰包", "胸包"]
        }
    }

    /// Match order: one-pieces, skirts and trousers first (so "西装裤" and "吊带裙" never read as tops),
    /// then outerwear before tops (so "针织开衫" and "拉链卫衣" are outerwear), specific words before generic ones.
    static let matchOrder: [GarmentKind] = [
        .jumpsuit, .dress,
        .miniSkirt, .longSkirt, .skirt,
        .shorts, .jeans, .trousers, .sweatpants, .leggings, .casualPants,
        .down, .padded, .zipHoodie, .cardigan, .vest, .baseball, .blazer, .trench, .coat, .jacket,
        .hoodie, .sweater, .knit, .polo, .shirt, .tank, .longTee, .tee,
        .boots, .heels, .sandals, .sneakers, .skate, .leather, .flats,
        .backpack, .waistBag, .clutch, .tote, .crossbody, .shoulder, .handbag,
    ]

    static func from(label: String) -> GarmentKind? {
        let t = label.trimmingCharacters(in: .whitespaces)
        guard !t.isEmpty else { return nil }
        return allCases.first { $0.label == t || $0.rawValue == t }
            ?? allCases.first { $0.label.replacingOccurrences(of: " ", with: "") == t.replacingOccurrences(of: " ", with: "") }
    }

    /// The kind the name says. `slot` limits the answer to kinds that fit it (used for existing pieces, so a
    /// piece the user filed by hand never changes place); nil lets the words decide everything.
    static func infer(name: String, style: String?, sleeve: String?, tags: [String], slot: Slot?) -> GarmentKind? {
        if slot == .acc { return nil }
        let text = (name + " " + (style ?? "")).lowercased()
        let onePiece = tags.contains("onepiece")
        func allowed(_ k: GarmentKind) -> Bool {
            guard let slot else { return true }
            if k.isOnePiece { return slot == .top && onePiece }
            return k.slot == slot
        }
        // One-piece pieces: a dress or a jumpsuit, whatever else the name says.
        if onePiece, slot == nil || slot == .top {
            if text.contains("裙") { return .dress }
            if text.contains("连体") || text.contains("连身") || text.contains("裤") { return .jumpsuit }
        }
        for k in matchOrder where allowed(k) {
            if k.keywords.contains(where: { text.contains($0) }) {
                // "T恤" alone: the sleeve decides.
                if k == .tee, !text.contains("短"), (sleeve ?? "").contains("长") { return allowed(.longTee) ? .longTee : k }
                return k
            }
        }
        // Tags the recogniser gave.
        let byTag: [(String, GarmentKind)] = [("shorts", .shorts), ("hoodie", .hoodie), ("boots", .boots),
                                             ("sneakers", .sneakers), ("stiletto", .heels)]
        for (tag, k) in byTag where tags.contains(tag) && allowed(k) { return k }
        return nil
    }

    static func infer(_ item: Item, keepSlot: Bool) -> GarmentKind? {
        infer(name: item.name, style: item.styleName, sleeve: item.sleeve, tags: item.tags, slot: keepSlot ? item.slot : nil)
    }

    /// Line for recognition prompts: every kind label, grouped.
    static var promptList: String {
        WardrobeGroup.allCases.filter { $0 != .acc }.map { g in
            "\(g.label)：" + g.kinds.map(\.label).joined(separator: "、")
        }.joined(separator: "；")
    }
}

extension Item {
    /// The stored kind, else the one the name gives (within the piece's own slot).
    nonisolated var garmentKind: GarmentKind? {
        if let k = kind.flatMap(GarmentKind.init(rawValue:)) { return k }
        return GarmentKind.infer(self, keepSlot: true)
    }

    nonisolated var group: WardrobeGroup { WardrobeGroup.of(self) }

    /// "上衣 · 开衫"; the slot label when the kind is unknown.
    nonisolated var kindLabel: String {
        if let a = accKind { return "配饰 · \(a.label)" }
        guard let k = garmentKind else { return group.label }
        return "\(k.group.label) · \(k.label)"
    }

    /// For the AI stylist: the slot (its role in the outfit) plus the kind, e.g. "外套·开衫".
    nonisolated var engineLabel: String {
        if let a = accKind { return "\(slot.label)·\(a.label)" }
        guard let k = garmentKind else { return slot.label }
        return "\(slot.label)·\(k.label)"
    }

    /// Moves the piece to another group: the kind the name gives inside that group, else the group's first kind.
    nonisolated mutating func setGroup(_ g: WardrobeGroup) {
        guard g != group else { return }
        if g == .acc {
            kind = nil
            slot = .acc
            tags.removeAll { $0 == "onepiece" }
            return
        }
        let byName = GarmentKind.infer(self, keepSlot: false)
        setKind(byName?.group == g ? byName : g.kinds.first)
    }

    /// Files the piece under a kind: the slot and the one-piece tag follow it.
    nonisolated mutating func setKind(_ k: GarmentKind?) {
        kind = k?.rawValue
        guard let k else { return }
        slot = k.slot
        tags.removeAll { $0 == "onepiece" }
        if k.isOnePiece { tags.append("onepiece") }
    }
}
