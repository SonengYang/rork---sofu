import Foundation

/// 9.0: the garment facts the six-dimension score needs. The stored field wins; when it is empty the value
/// is read from the name, style, kind, collar and fabric. Nothing found stays nil, and the scorer then neither
/// adds nor deducts for that rule.
nonisolated struct GarmentAttrs: Sendable, Equatable {
    var waistRise: String?
    var legLength: String?
    var coatLength: String?
    var structure: String?
    var sheen: String?
    var knit: String?
    var neckline: String?
    var ripped: Bool
    var fit: String?          // slim / regular / loose
}

nonisolated enum ItemAttrs {
    static func text(_ i: Item) -> String {
        [i.name, i.styleName ?? "", i.kind ?? "", i.collar ?? "", i.fabric ?? "", i.style.joined(separator: " "),
         extraText(i)]
            .joined(separator: " ")
    }

    /// 录入页新字段的中文标签，进评分的文字判断（落肩按宽松、插肩拉肩线等）。
    static func extraText(_ i: Item) -> String {
        var t: [String] = []
        if let v = label("silhouette", i.silhouette) { t.append(v) }
        if let v = label("sleeveType", i.sleeveType) { t.append(v) }
        if let v = label("jewelrySub", i.jewelrySub) { t.append(v) }
        if let v = label("metal", i.metal) { t.append(v) }
        if let v = label("hatStyle", i.hatStyle) { t.append(v) }
        if let v = label("glassesStyle", i.glassesStyle) { t.append(v) }
        return t.joined(separator: " ")
    }

    private static func has(_ t: String, _ words: [String]) -> Bool { words.contains { t.contains($0) } }

    // Category edits retain names and tags. Only a stored, slot-compatible kind overrides them.
    static func bottomKind(_ i: Item) -> GarmentKind? {
        guard i.slot == .bottom, !i.isOnePiece,
              let kind = i.kind.flatMap(GarmentKind.init(rawValue:)), kind.slot == .bottom else { return nil }
        return kind
    }
    static func matchesTabooTag(_ i: Item, _ taboo: String) -> Bool {
        if taboo == "shorts", let kind = bottomKind(i) { return kind == .shorts }
        return i.tags.contains(taboo)
    }
    static func isPants(_ i: Item) -> Bool {
        i.slot == .bottom && !Stylist.isSkirt(i) && !isShorts(i)
    }
    static func isShorts(_ i: Item) -> Bool { bottomKind(i).map { $0 == .shorts } ?? (i.slot == .bottom && (i.tags.contains("shorts") || i.name.contains("短裤"))) }

    static func resolve(_ i: Item) -> GarmentAttrs {
        let t = text(i)
        let lower = t.lowercased()
        return GarmentAttrs(
            waistRise: i.waistRise ?? (i.silhouette == "x" ? "high" : nil) ?? waist(i, t),
            legLength: i.legLength ?? leg(i, t),
            coatLength: i.coatLength ?? coat(i, t),
            structure: feelStructure(i) ?? i.structure ?? structure(i, t),
            sheen: feelSheen(i) ?? i.sheen ?? sheen(i, t),
            knit: i.knit ?? knit(i, t),
            neckline: i.neckline ?? neckline(i, t, lower),
            ripped: i.ripped ?? (i.tags.contains("ripped") || has(t, ["破洞", "做旧破", "磨破"])),
            fit: i.fit ?? fit(i, t, lower)
        )
    }

    /// 材质感（用户选的）优先：挺括→硬挺，垂坠/软糯→柔软；光泽感/哑光感→光泽。
    static func feelStructure(_ i: Item) -> String? {
        switch i.materialFeel { case "crisp": "crisp"; case "drape", "soft": "soft"; default: nil }
    }
    static func feelSheen(_ i: Item) -> String? {
        switch i.materialFeel { case "glossy": "glossy"; case "matte": "matte"; default: nil }
    }

    static func waist(_ i: Item, _ t: String) -> String? {
        if i.slot == .bottom {
            if has(t, ["高腰", "超高腰"]) { return "high" }
            if has(t, ["低腰", "胯裤"]) { return "low" }
            if has(t, ["中腰"]) { return "mid" }
            if has(t, ["西裤", "阔腿", "A字", "a字", "半裙", "百褶", "伞裙", "铅笔裙", "妈妈裤", "直筒裤"]) { return "high" }
            return nil
        }
        if i.isOnePiece {
            if has(t, ["收腰", "腰带", "系带", "高腰", "A字", "a字", "裹身", "X型", "x型", "伞"]) { return "high" }
            if has(t, ["直筒", "宽松", "茧型", "H型", "h型", "oversize", "Oversize", "廓形"]) { return "none" }
        }
        return nil
    }

    static func leg(_ i: Item, _ t: String) -> String? {
        guard isPants(i) else { return nil }
        if has(t, ["拖地"]) { return "floor" }
        if has(t, ["堆堆", "堆积"]) { return "stacked" }
        if has(t, ["九分", "八分", "七分", "露踝", "烟管", "卷边"]) { return "cropped" }
        if has(t, ["西裤", "直筒", "阔腿", "长裤", "牛仔裤", "休闲裤"]) { return "full" }
        return nil
    }

    static func coat(_ i: Item, _ t: String) -> String? {
        guard i.slot == .outer else { return nil }
        if has(t, ["过膝", "长款", "及踝"]) || i.tags.contains("long") { return "long" }
        if has(t, ["中长"]) { return "knee" }
        if has(t, ["短款", "短外套", "夹克", "皮衣", "机车", "飞行员", "棒球服", "牛仔外套", "小香风"]) || i.tags.contains("short") { return "short" }
        if has(t, ["风衣"]) { return "long" }
        if has(t, ["西装", "西服", "开衫"]) { return "hip" }
        return nil
    }

    static func structure(_ i: Item, _ t: String) -> String? {
        if has(t, ["挺括", "西装", "西服", "风衣", "大衣", "毛呢", "皮衣", "皮夹克", "牛仔外套", "工装", "府绸", "斜纹", "硬挺", "廓形西"]) { return "crisp" }
        if has(t, ["垂坠", "雪纺", "真丝", "缎面", "针织", "莫代尔", "软糯", "飘逸", "开衫", "卫衣"]) { return "soft" }
        return nil
    }

    static func sheen(_ i: Item, _ t: String) -> String? {
        if has(t, ["缎面", "真丝", "丝绸", "漆皮", "亮片", "光泽", "金属", "醋酸", "珠光"]) { return "glossy" }
        if has(t, ["棉", "麻", "羊毛", "毛呢", "针织", "灯芯绒", "麂皮", "牛仔", "哑光"]) { return "matte" }
        return nil
    }

    static func knit(_ i: Item, _ t: String) -> String? {
        if has(t, ["粗针", "粗棒针", "麻花", "粗线"]) { return "chunky" }
        if has(t, ["细针", "精纺", "羊绒衫", "薄针织", "针织衫", "打底针织"]) { return "fine" }
        return nil
    }

    static func neckline(_ i: Item, _ t: String, _ lower: String) -> String? {
        guard i.slot == .top else { return nil }
        if has(t, ["V领", "v领", "深V", "V 领", "交叉领", "裹身"]) { return "v" }
        if has(t, ["方领"]) { return "square" }
        if has(t, ["大U领", "U领", "大圆领"]) { return "scoop" }
        if has(t, ["高领", "堆堆领", "半高领"]) { return "turtle" }
        if Stylist.isShirt(i) || has(t, ["翻领", "衬衫领", "polo", "Polo", "POLO", "西装领"]) { return "collar" }
        if has(t, ["圆领", "T恤", "t恤", "卫衣", "一字领"]) { return "crew" }
        return nil
    }

    static func fit(_ i: Item, _ t: String, _ lower: String) -> String? {
        if has(t, ["阔腿", "宽松", "落肩", "廓形", "茧型", "伞裙", "A字", "a字", "百褶"]) || lower.contains("oversize") { return "loose" }
        if has(t, ["修身", "紧身", "铅笔", "包臀", "打底", "小脚", "烟管", "收腰", "贴身", "鱼尾"]) { return "slim" }
        if has(t, ["直筒", "常规"]) { return "regular" }
        return nil
    }

    /// Fields that still need a photo read: nothing stored and nothing read from the words.
    static func missing(_ i: Item) -> Bool {
        guard i.attrsChecked != true else { return false }
        let a = resolve(i)
        switch i.slot {
        case .bottom: return isPants(i) ? (a.waistRise == nil || a.legLength == nil) : a.waistRise == nil
        case .outer: return a.coatLength == nil || a.structure == nil
        case .top: return a.neckline == nil || (i.isOnePiece && a.waistRise == nil)
        default: return false
        }
    }

    // MARK: Labels for the detail page

    static let options: [(key: String, label: String, values: [(String, String)])] = [
        ("waistRise", "腰线", [("high", "高腰"), ("mid", "中腰"), ("low", "低腰"), ("none", "无腰线")]),
        ("legLength", "裤长", [("cropped", "九分露踝"), ("full", "刚好触鞋"), ("stacked", "堆积"), ("floor", "拖地")]),
        ("coatLength", "外套长度", [("short", "不过胯"), ("hip", "到胯"), ("knee", "到膝中"), ("long", "过膝")]),
        ("structure", "质感", [("crisp", "挺括"), ("soft", "软塌")]),
        ("sheen", "光泽", [("matte", "哑光"), ("glossy", "光泽")]),
        ("knit", "针织", [("chunky", "粗针"), ("fine", "细针")]),
        ("neckline", "领型", [("v", "V 领"), ("crew", "圆领"), ("turtle", "高领"), ("collar", "翻领"), ("square", "方领"), ("scoop", "大 U 领")]),
        ("silhouette", "轮廓", [("straight", "直筒"), ("a", "A字型"), ("x", "收腰（X型）"), ("o", "茧型（O型）"), ("y", "上宽下窄（Y型）")]),
        ("sleeveType", "袖型", [("set", "正肩"), ("drop", "落肩"), ("puff", "泡泡袖"), ("flutter", "飞飞袖"), ("raglan", "插肩袖")]),
        ("length", "长度", [("short", "短款（及腰）"), ("regular", "常规款（盖臀一半）"), ("midi", "中长款（过膝）"), ("long", "长款（脚踝）"), ("floor", "拖地款")]),
        ("materialFeel", "材质", [("crisp", "挺括"), ("drape", "垂坠"), ("soft", "软糯"), ("heavy", "厚重"), ("light", "轻薄"), ("glossy", "光泽感"), ("matte", "哑光感")]),
        ("jewelrySub", "首饰子类", [("chain_fine", "细链项链"), ("chain_thick", "粗链项链"), ("pendant", "吊坠项链"), ("ear_long", "长线条耳饰"), ("ear_stud", "耳钉"), ("ear_hoop", "耳圈"), ("ring_bold", "复杂款戒指"), ("ring_plain", "简约素圈"), ("bracelet", "手链"), ("bangle", "手镯"), ("brooch", "胸针")]),
        ("metal", "金属色", [("gold", "金色"), ("silver", "银色"), ("rose", "玫瑰金"), ("platinum", "铂金/白金"), ("pearl", "珍珠"), ("brass", "黄铜"), ("gem", "彩色宝石")]),
        ("hatStyle", "帽子款式", [("baseball", "棒球帽"), ("bucket", "渔夫帽"), ("beret", "贝雷帽"), ("beanie", "针织冷帽"), ("wide", "宽檐帽")]),
        ("glassesStyle", "眼镜款式", [("thin", "细框"), ("thick", "粗框"), ("round", "圆框"), ("square", "方框"), ("sun", "墨镜")]),
    ]

    /// 存着的值（用户或识别写入的）。
    static func stored(_ i: Item, _ key: String) -> String? {
        switch key {
        case "waistRise": i.waistRise
        case "legLength": i.legLength
        case "coatLength": i.coatLength
        case "structure": i.structure
        case "sheen": i.sheen
        case "knit": i.knit
        case "neckline": i.neckline
        case "silhouette": i.silhouette
        case "sleeveType": i.sleeveType
        case "length": i.length
        case "materialFeel": i.materialFeel
        case "jewelrySub": i.jewelrySub
        case "metal": i.metal
        case "hatStyle": i.hatStyle
        case "glassesStyle": i.glassesStyle
        default: nil
        }
    }

    /// 推断值（没存时显示灰色）。
    static func resolved(_ i: Item, _ key: String) -> String? {
        let a = resolve(i)
        switch key {
        case "waistRise": return a.waistRise
        case "legLength": return a.legLength
        case "coatLength": return a.coatLength
        case "structure": return a.structure
        case "sheen": return a.sheen
        case "knit": return a.knit
        case "neckline": return a.neckline
        case "jewelrySub": return Jewelry.sub(i)
        case "metal": return Jewelry.metal(i)
        case "hatStyle": return Jewelry.hat(i)
        case "glassesStyle": return Jewelry.glasses(i)
        default: return stored(i, key)
        }
    }

    static func set(_ i: inout Item, _ key: String, _ value: String?) {
        switch key {
        case "waistRise": i.waistRise = value
        case "legLength": i.legLength = value
        case "coatLength": i.coatLength = value
        case "structure": i.structure = value
        case "sheen": i.sheen = value
        case "knit": i.knit = value
        case "neckline": i.neckline = value
        case "silhouette": i.silhouette = value
        case "sleeveType": i.sleeveType = value
        case "length": i.length = value
        case "materialFeel": i.materialFeel = value
        case "jewelrySub": i.jewelrySub = value
        case "metal": i.metal = value
        case "hatStyle": i.hatStyle = value
        case "glassesStyle": i.glassesStyle = value
        case "fit": i.fit = value
        case "ripped": i.ripped = value.map { $0 == "yes" }
        default: break
        }
    }

    static func label(_ key: String, _ value: String?) -> String? {
        guard let value else { return nil }
        return options.first { $0.key == key }?.values.first { $0.0 == value }?.1
    }

    /// Which detail rows apply to a slot.
    static func keys(for i: Item) -> [String] {
        switch i.slot {
        case .bottom: return isPants(i) ? ["waistRise", "legLength", "silhouette", "materialFeel", "structure", "sheen"]
            : ["waistRise", "length", "silhouette", "materialFeel", "structure", "sheen"]
        case .outer: return ["coatLength", "silhouette", "sleeveType", "materialFeel", "structure", "sheen"]
        case .top: return i.isOnePiece ? ["waistRise", "neckline", "length", "silhouette", "sleeveType", "materialFeel", "structure", "sheen", "knit"]
            : ["neckline", "length", "silhouette", "sleeveType", "materialFeel", "structure", "sheen", "knit"]
        case .acc:
            switch i.accKind {
            case .jewelry: return ["jewelrySub", "metal"]
            case .hat: return ["hatStyle"]
            case .glasses: return ["glassesStyle"]
            case .watch: return ["metal"]
            default: return []
            }
        default: return []
        }
    }
}
