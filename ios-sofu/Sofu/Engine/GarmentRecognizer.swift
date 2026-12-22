import Foundation
import UIKit

/// What the AI read from a photo of one garment.
nonisolated struct GarmentGuess: Codable, Sendable, Equatable {
    var isClothing: Bool
    var name: String
    var slot: String
    var colorName: String
    var colorHex: String
    var tone: String
    var isAccent: Bool
    var tags: [String]
    var formality: Int
    var minTemp: Int
    var maxTemp: Int
    var line: String
    var fit: String
    var taste: ItemTaste
    var styleName: String = ""
    var priceTier: String = ""
    var brand: String = ""
    var uncertain: [Uncertain] = []
    var fabric: String = ""
    var collar: String = ""
    var sleeve: String = ""
    var thickness: String = ""
    var seasons: String = ""
    var occasions: String = ""
    /// 1 很薄 … 5 很暖; 0 = not given.
    var warmth: Int = 0
    /// 7.1: the second colour (stripes, trim, print), "" when the piece is one colour.
    var colorHex2: String = ""
    /// 7.7: the second-level kind label (GarmentKind.label), "" for accessories.
    var kind: String = ""
    /// 9.0: fields the six-dimension score reads ("" = not applicable / unsure).
    var waistRise: String = ""
    var legLength: String = ""
    var coatLength: String = ""
    var structure: String = ""
    var sheen: String = ""
    var knit: String = ""
    var neckline: String = ""
    /// 10.0 全字段终审："" = 不适用 / 看不清。
    var silhouette: String = ""
    var sleeveType: String = ""
    var length: String = ""
    var materialFeel: String = ""
    var jewelrySub: String = ""
    var metal: String = ""
    var hatStyle: String = ""
    var glassesStyle: String = ""

    /// A field the AI was unsure about, with a few choices for the user to tap.
    nonisolated struct Uncertain: Codable, Sendable, Equatable {
        var field: String
        var options: [String]
    }

    enum CodingKeys: String, CodingKey {
        case isClothing, name, slot, colorName, colorHex, tone, isAccent, tags, formality, minTemp, maxTemp, line, fit, taste
        case styleName, priceTier, brand, uncertain
        case fabric, collar, sleeve, thickness, seasons, occasions, warmth, colorHex2, kind
        case waistRise, legLength, coatLength, structure, sheen, knit, neckline
        case silhouette, sleeveType, length, materialFeel, jewelrySub, metal, hatStyle, glassesStyle
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        isClothing = try c.decode(Bool.self, forKey: .isClothing)
        name = try c.decode(String.self, forKey: .name)
        slot = try c.decode(String.self, forKey: .slot)
        colorName = try c.decode(String.self, forKey: .colorName)
        colorHex = try c.decode(String.self, forKey: .colorHex)
        tone = try c.decode(String.self, forKey: .tone)
        isAccent = try c.decode(Bool.self, forKey: .isAccent)
        tags = try c.decode([String].self, forKey: .tags)
        formality = try c.decode(Int.self, forKey: .formality)
        minTemp = try c.decode(Int.self, forKey: .minTemp)
        maxTemp = try c.decode(Int.self, forKey: .maxTemp)
        line = try c.decode(String.self, forKey: .line)
        fit = try c.decode(String.self, forKey: .fit)
        taste = try c.decode(ItemTaste.self, forKey: .taste)
        styleName = try c.decodeIfPresent(String.self, forKey: .styleName) ?? ""
        priceTier = try c.decodeIfPresent(String.self, forKey: .priceTier) ?? ""
        brand = try c.decodeIfPresent(String.self, forKey: .brand) ?? ""
        uncertain = try c.decodeIfPresent([Uncertain].self, forKey: .uncertain) ?? []
        fabric = try c.decodeIfPresent(String.self, forKey: .fabric) ?? ""
        collar = try c.decodeIfPresent(String.self, forKey: .collar) ?? ""
        sleeve = try c.decodeIfPresent(String.self, forKey: .sleeve) ?? ""
        thickness = try c.decodeIfPresent(String.self, forKey: .thickness) ?? ""
        seasons = try c.decodeIfPresent(String.self, forKey: .seasons) ?? ""
        occasions = try c.decodeIfPresent(String.self, forKey: .occasions) ?? ""
        warmth = try c.decodeIfPresent(Int.self, forKey: .warmth) ?? 0
        colorHex2 = try c.decodeIfPresent(String.self, forKey: .colorHex2) ?? ""
        kind = try c.decodeIfPresent(String.self, forKey: .kind) ?? ""
        waistRise = try c.decodeIfPresent(String.self, forKey: .waistRise) ?? ""
        legLength = try c.decodeIfPresent(String.self, forKey: .legLength) ?? ""
        coatLength = try c.decodeIfPresent(String.self, forKey: .coatLength) ?? ""
        structure = try c.decodeIfPresent(String.self, forKey: .structure) ?? ""
        sheen = try c.decodeIfPresent(String.self, forKey: .sheen) ?? ""
        knit = try c.decodeIfPresent(String.self, forKey: .knit) ?? ""
        neckline = try c.decodeIfPresent(String.self, forKey: .neckline) ?? ""
        silhouette = try c.decodeIfPresent(String.self, forKey: .silhouette) ?? ""
        sleeveType = try c.decodeIfPresent(String.self, forKey: .sleeveType) ?? ""
        length = try c.decodeIfPresent(String.self, forKey: .length) ?? ""
        materialFeel = try c.decodeIfPresent(String.self, forKey: .materialFeel) ?? ""
        jewelrySub = try c.decodeIfPresent(String.self, forKey: .jewelrySub) ?? ""
        metal = try c.decodeIfPresent(String.self, forKey: .metal) ?? ""
        hatStyle = try c.decodeIfPresent(String.self, forKey: .hatStyle) ?? ""
        glassesStyle = try c.decodeIfPresent(String.self, forKey: .glassesStyle) ?? ""
    }
}

nonisolated enum RecognizeError: LocalizedError {
    case notClothing
    case tooLarge
    case busy
    case unavailable
    case network
    case unreadable
    case notChart

    var errorDescription: String? {
        switch self {
        case .notClothing: "这张照片里好像没有衣服、鞋或包。换个角度，让这件单品占满画面再试试。"
        case .tooLarge: "照片太大了，换一张小一点的再试试。"
        case .busy: "识别的人有点多，等几秒再试。"
        case .unavailable: "识别暂时用不了，可以先手动填写。"
        case .network: "网络不太好，识别没有完成。检查网络后再试。"
        case .unreadable: "没认出来，可以手动填写。"
        case .notChart: "这张图里没找到尺码表。截商品页里写着尺码和厘米数的那张表再试。"
        }
    }
}

nonisolated enum GarmentRecognizer {
    static let tags = ["white", "sneakers", "stiletto", "shorts", "hoodie", "onepiece", "short", "long", "boots", "lowheel", "belt", "tie",
                             "scarf", "watch", "hat", "jewelry", "glasses", "ripped", "highwaist"]

    /// Field rules shared by every prompt that describes a garment.
    static let fieldGuide = """
    - name：简体中文短名，4–8 个字，颜色+特征+品类，比如“驼色短风衣”“奶白细针织”“黑色乐福鞋”“藏青西装外套”。鞋类必须从固定清单里选词：运动鞋、板鞋、德训鞋、帆布鞋、老爹鞋、乐福鞋、德比鞋、牛津鞋、切尔西靴、马丁靴、雪地靴、短靴、长靴、凉鞋、拖鞋、高跟鞋、平底鞋。
    \(shoeGuide)
    - slot：top 上装（含连衣裙、连体衣）、bottom 下装、outer 外套、shoes 鞋、bag 包、acc 配饰（围巾、帽子、首饰、腰带、领带、手表、眼镜）。\(SlotRules.promptRule)
    - kind：细分品类，必须从清单里原样选一个，并和 slot 一致（外套类一律 outer，连衣裙和连体裤是 top）：\(GarmentKind.promptList)。配饰返回空字符串。
    - colorName：常用中文颜色名，2–3 个字，比如 黑色、白色、奶白、中灰、驼色、深棕、牛仔蓝、藏青、墨绿、酒红。
    - colorHex：主色的 #RRGGBB，按真实布料颜色取，不要取阴影。
    - tone：warm 暖、cool 冷、neutral 中性（黑白灰、米色属于 neutral）。
    - isAccent：颜色饱和、适合当一身里唯一亮点时为 true。
    - tags：符合的才选：white 白色单品，sneakers 运动鞋，stiletto 细高跟，shorts 短裤，hoodie 卫衣，onepiece 连衣裙或连体衣，short 短款（短裙、短外套），long 长款，boots 靴子，lowheel 低跟鞋，belt 腰带皮带，tie 领带，scarf 围巾披肩，watch 手表，hat 帽子，jewelry 首饰（项链耳环戒指手链），glasses 眼镜墨镜，ripped 破洞，highwaist 高腰下装。配饰必须选一个类型标签（belt、tie、scarf、watch、hat、jewelry、glasses 之一）。
    - formality：1 很休闲 … 5 很正式（西装、礼服）。
    - minTemp、maxTemp：穿这件舒服的体感温度范围（℃），比如羽绒服 -15 到 5，T 恤 20 到 35，鞋包配饰 -10 到 35。
    - line：women 女装、men 男装、unisex 不分男女（看剪裁，不看谁在穿）。
    - fit：slim 修身、regular 常规、loose 宽松 oversize。看真实剪裁：卫衣、粗针毛衣通常是 loose；收腰、贴身、肩线合体的外套是 slim；外套要判断里面能不能再穿一件厚毛衣，放不下就选 slim。
    - thickness：厚薄，必填：轻薄、适中、厚实。粗针毛衣、加绒卫衣、羽绒、毛呢大衣算厚实；衬衫、T 恤、雪纺、薄针织算轻薄。
    - warmth：保暖程度 1–5：1 很薄（T 恤、短裤、凉鞋）、2 偏薄（衬衫、薄长裤、风衣）、3 适中（薄毛衣、卫衣、牛仔外套、牛仔裤）、4 暖（厚毛衣、毛呢大衣、加绒裤）、5 很暖（羽绒服、棉服、羊羔绒）。鞋包配饰按自身估。
    """

    /// 8.2: how to tell shoes apart, step by step, instead of by overall impression.
    static let shoeGuide = """
    - 鞋子按顺序判断，不要凭整体印象：
      ① 有没有靴筒：鞋口盖过脚踝就是靴。两侧松紧带、无鞋带＝切尔西靴；系带＋明线＋厚橡胶底＝马丁靴；毛绒翻口、圆胖＝雪地靴；筒高到小腿以上＝长靴，其余＝短靴。
      ② 鞋跟：后跟高 5 厘米以上且细＝高跟鞋（tags 加 stiletto）；3–5 厘米的粗跟、猫跟、方跟＝低跟（tags 加 lowheel）。
      ③ 鞋底和鞋面（没有跟的鞋）：网面、飞织、明显缓震厚底＝运动鞋；多层拼接、夸张厚底＝老爹鞋；皮革或麂皮鞋面、T 字形鞋头拼接、浅色生胶底＝德训鞋；平底、鞋面整片皮革或合成革、硬挺板型＝板鞋；帆布鞋面、薄橡胶底、常有橡胶包头＝帆布鞋。
      ④ 皮鞋看开口：无鞋带一脚蹬＝乐福鞋；鞋耳在外、系带开口可以完全打开＝德比鞋；鞋耳缝在鞋面下、开口封闭成 V 形＝牛津鞋；有雕花孔的按开口归德比或牛津。平软无跟、无鞋带＝平底鞋（芭蕾、玛丽珍）。
      ⑤ 露脚趾或后跟＝凉鞋 / 拖鞋。
      ⑥ kind、name、styleName 必须是同一种鞋：板鞋、帆布鞋 kind 选“板鞋帆布鞋”，德训鞋、老爹鞋、跑鞋 kind 选“运动鞋”，乐福、德比、牛津 kind 选“皮鞋”。
      ⑦ 鞋的 tags：运动鞋、德训鞋、老爹鞋、板鞋、帆布鞋加 sneakers；所有靴加 boots。
      ⑧ 照片里看不清鞋跟、鞋底或开口时，把 styleName 放进 uncertain，给 2–3 个最像的鞋名让用户选，不要硬猜。
    """

    /// 8.2: fabric is read from a fixed list, because the stylist builds looks on it.
    static let fabricList = "棉、亚麻、羊毛、羊绒、毛呢、真丝、缎面、雪纺、针织、牛仔、灯芯绒、卡其斜纹、西装面料、皮革、麂皮、漆皮、丝绒、灯笼绒、羽绒、尼龙、涤纶、莫代尔、天丝、帆布、网面、橡胶"

    private static let prompt = """
    你是衣橱整理助手。照片里是一件准备放进衣橱的单品（衣服、鞋、包或配饰）。只看最主要的那一件，不要描述人。返回 JSON：
    - isClothing：照片里没有衣物、鞋、包或配饰时为 false，其余字段随便填。
    \(fieldGuide)
    - styleName：款式名，2–6 个字，比如 双排扣风衣、圆领针织衫、阔腿西裤、切尔西靴。
    - priceTier：按做工面料估价位档：平价、中档、轻奢、奢侈。
    - brand：只有照片里清楚看得见 logo 或标签文字时才填品牌名，否则返回空字符串，不要猜。中国品牌写中文名（波司登、李宁、安踏、太平鸟），外国品牌写官方英文名，大小写照官方（UNIQLO、ZARA、H&M、Nike、adidas、New Balance、MUJI），不要写中文译名。
    - fabric：面料，从这份清单里原样选最像的一个：\(fabricList)。看领标、吊牌上的成分时以成分为准；看不出或无法可靠判断就返回空字符串，并在 uncertain 中加入 fabric 供用户确认；不要硬猜。鞋包按鞋面或包面选（皮革、麂皮、帆布、网面、漆皮、尼龙）。
    - collar：领型，比如 圆领、V 领、翻领、高领、立领、连帽；鞋包配饰返回空字符串。
    - sleeve：袖长：无袖、短袖、五分袖、长袖；鞋包配饰和下装返回空字符串。
    - seasons：适合的季节，用“ / ”分隔，比如 春 / 秋、夏、冬、四季。
    - occasions：适合的场合，1–3 个，用“、”分隔，比如 通勤、约会、休闲、运动、正式。
    - colorHex2：第二种颜色（条纹、拼色、印花、滚边）占这件单品明显面积时填 #RRGGBB；纯色返回空字符串。
    \(attrGuide)
    \(detailGuide)
    - uncertain：真正拿不准的字段（只能是 slot、colorName、styleName、fit、fabric、priceTier、neckline、silhouette、sleeveType、length、materialFeel、jewelrySub、metal 之一），每个给 2–4 个中文短选项（slot 的选项用 kind 清单里的名字，比如 开衫、毛衫）；都有把握时返回空数组。
    \(TasteSchema.guide)
    """

    static var garmentProperties: [String: Any] {
        [
            "name": ["type": "string"],
            // kind 不能用枚举：Google 会拒绝枚举里的空字符串（配饰返回 ""），报 400。
            // 配饰返回空串由提示词约束（fieldGuide 的 kind 一行）。
            "kind": ["type": "string"],
            "slot": ["type": "string", "enum": ["top", "bottom", "outer", "shoes", "bag", "acc"]],
            "colorName": ["type": "string"],
            "colorHex": ["type": "string"],
            "tone": ["type": "string", "enum": ["warm", "cool", "neutral"]],
            "isAccent": ["type": "boolean"],
            "tags": ["type": "array", "items": ["type": "string", "enum": tags]],
            "formality": ["type": "integer"],
            "minTemp": ["type": "integer"],
            "maxTemp": ["type": "integer"],
            "line": ["type": "string", "enum": ["women", "men", "unisex"]],
            "fit": ["type": "string", "enum": ["slim", "regular", "loose"]],
            "thickness": ["type": "string", "enum": ["轻薄", "适中", "厚实"]],
            "warmth": ["type": "integer", "enum": [1, 2, 3, 4, 5]],
            "taste": TasteSchema.object,
        ]
    }

    static let garmentRequired = ["name", "slot", "kind", "colorName", "colorHex", "tone", "isAccent", "tags",
                                  "formality", "minTemp", "maxTemp", "line", "fit", "thickness", "warmth", "taste"]

    static let extraFields = ["fabric", "collar", "sleeve", "seasons", "occasions", "colorHex2"] + attrFields + detailFields

    /// 10.0：录入页全字段终审要回填的细节字段（只影响展示、试穿图和部分评分读法）。
    static let detailFields = ["silhouette", "sleeveType", "length", "materialFeel", "jewelrySub", "metal", "hatStyle", "glassesStyle"]

    static let detailGuide = """
    - 下面 8 个字段不适用或看不清就返回空字符串：
      silhouette 轮廓（衣服）：straight 直筒、a A字型、x 收腰、o 茧型、y 上宽下窄；
      sleeveType 袖型（有袖上衣、外套）：set 正肩、drop 落肩、puff 泡泡袖、flutter 飞飞袖、raglan 插肩袖；
      length 长度（上衣、裙子、连衣裙）：short 及腰、regular 盖臀一半、midi 过膝、long 到脚踝、floor 拖地；
      materialFeel 材质感：crisp 挺括、drape 垂坠、soft 软糯、heavy 厚重、light 轻薄、glossy 光泽感、matte 哑光感；
      jewelrySub（只首饰）：chain_fine 细链项链、chain_thick 粗链项链、pendant 吊坠项链、ear_long 长线条耳饰、ear_stud 耳钉、ear_hoop 耳圈、ring_bold 复杂款戒指、ring_plain 简约素圈、bracelet 手链、bangle 手镯、brooch 胸针；
      metal（首饰、手表）：gold 金色、silver 银色、rose 玫瑰金、platinum 铂金白金、pearl 珍珠、brass 黄铜、gem 彩色宝石；
      hatStyle（只帽子）：baseball 棒球帽、bucket 渔夫帽、beret 贝雷帽、beanie 针织冷帽、wide 宽檐帽；
      glassesStyle（只眼镜）：thin 细框、thick 粗框、round 圆框、square 方框、sun 墨镜。
    - 帽子、眼镜也是单品：slot 选 acc，tags 里分别加 hat、glasses（如果 tags 清单里有）。
    """

    // MARK: 9.0 fields for the six-dimension score

    static let attrFields = ["waistRise", "legLength", "coatLength", "structure", "sheen", "knit", "neckline"]

    /// Values are plain strings (Google rejects "" inside an enum); unknown values are dropped in `applyAttrs`.
    static let attrGuide = """
    - 下面 7 个字段用于评分，不适用或看不清就返回空字符串，不要硬猜：
      waistRise 腰线（下装、连衣裙）：high 高腰（腰头在肚脐或以上）、mid 中腰、low 低腰、none 无腰线（直筒连衣裙、无收腰）；
      legLength 裤长（长裤）：cropped 九分露脚踝、full 刚好碰到鞋面、stacked 裤脚堆积、floor 拖地；
      coatLength 外套长度：short 不过胯、hip 到胯、knee 到膝盖、long 过膝；
      structure：crisp 挺括有型、soft 软塌垂坠；
      sheen：matte 哑光、glossy 有光泽（缎面、漆皮、丝绒）；
      knit（针织类）：chunky 粗针、fine 细针；
      neckline（上衣、连衣裙）：v V 领、crew 圆领、turtle 高领、collar 翻领衬衫领、square 方领、scoop 大 U 领（低圆领）。
    """

    static var attrProperties: [String: Any] {
        Dictionary(uniqueKeysWithValues: attrFields.map { ($0, ["type": "string"] as [String: Any]) })
    }

    /// Copies the recognized fields onto the item, keeping only values the options list knows.
    static func applyAttrs(_ g: GarmentGuess, to item: inout Item) {
        func ok(_ key: String, _ v: String) -> String? {
            let t = v.trimmingCharacters(in: .whitespaces).lowercased()
            return ItemAttrs.options.first { $0.key == key }?.values.contains { $0.0 == t } == true ? t : nil
        }
        if let v = ok("waistRise", g.waistRise) { item.waistRise = v }
        if let v = ok("legLength", g.legLength) { item.legLength = v }
        if let v = ok("coatLength", g.coatLength) { item.coatLength = v }
        if let v = ok("structure", g.structure) { item.structure = v }
        if let v = ok("sheen", g.sheen) { item.sheen = v }
        if let v = ok("knit", g.knit) { item.knit = v }
        if let v = ok("neckline", g.neckline) { item.neckline = v }
        if let v = ok("silhouette", g.silhouette) { item.silhouette = v }
        if let v = ok("sleeveType", g.sleeveType) { item.sleeveType = v }
        if let v = ok("length", g.length) { item.length = v }
        if let v = ok("materialFeel", g.materialFeel) { item.materialFeel = v }
        if let v = ok("jewelrySub", g.jewelrySub) { item.jewelrySub = v }
        if let v = ok("metal", g.metal) { item.metal = v }
        if let v = ok("hatStyle", g.hatStyle) { item.hatStyle = v }
        if let v = ok("glassesStyle", g.glassesStyle) { item.glassesStyle = v }
        item.attrsChecked = true
    }

    /// 9.0 backfill: reads only the score fields from a photo of an item already in the wardrobe.
    static func readAttrs(jpeg: Data, item: Item, actionId: String) async throws -> GarmentGuess {
        let schema: [String: Any] = [
            "type": "object", "additionalProperties": false,
            "required": attrFields, "properties": attrProperties,
        ]
        let text = "照片里是一件衣橱单品：\(item.name)（\(item.slot.label)）。只看这一件，返回 JSON：\n\(attrGuide)"
        let json = try await AIClient.json(name: "garment_attrs", schema: schema,
                                           content: [AIClient.text(text), AIClient.image(jpeg)],
                                           actionId: actionId, maxTokens: 300,
                                           model: AIConfig.fastModel, fallbacks: AIConfig.fastFallbacks)
        guard let attrs = try? JSONDecoder().decode(AttrsOnly.self, from: json) else { throw RecognizeError.unreadable }
        var g = attrs.guess
        g.name = item.name
        return g
    }

    private static var schema: [String: Any] {
        var props = garmentProperties
        props["isClothing"] = ["type": "boolean"]
        props["styleName"] = ["type": "string"]
        props["priceTier"] = ["type": "string", "enum": ["平价", "中档", "轻奢", "奢侈"]]
        props["brand"] = ["type": "string"]
        for k in Self.extraFields { props[k] = ["type": "string"] }
        props["uncertain"] = [
            "type": "array",
            "items": [
                "type": "object",
                "additionalProperties": false,
                "required": ["field", "options"],
                "properties": [
                    "field": ["type": "string", "enum": ["slot", "colorName", "styleName", "fit", "priceTier", "neckline",
                                                         "silhouette", "sleeveType", "length", "materialFeel", "jewelrySub", "metal"]],
                    "options": ["type": "array", "items": ["type": "string"]],
                ] as [String: Any],
            ] as [String: Any],
        ]
        return [
            "type": "object",
            "additionalProperties": false,
            "required": ["isClothing", "styleName", "priceTier", "brand", "uncertain"] + extraFields + garmentRequired,
            "properties": props,
        ]
    }

    /// Sends one photo for recognition. `actionId` stays the same across retries of one tap,
    /// so a retried request is billed once.
    static func recognize(jpeg: Data, actionId: String) async throws -> GarmentGuess {
        let json = try await AIClient.json(name: "garment", schema: schema,
                                           content: [AIClient.text(prompt), AIClient.image(jpeg)],
                                           actionId: actionId, maxTokens: 1000,
                                           model: AIConfig.fastModel, fallbacks: AIConfig.fastFallbacks)
        guard let guess = try? JSONDecoder().decode(GarmentGuess.self, from: json) else { throw RecognizeError.unreadable }
        #if DEBUG
        print("garment_recognized slot=\(guess.slot) kind=\(guess.kind) color=\(guess.colorName) clothing=\(guess.isClothing)")
        #endif
        guard guess.isClothing else { throw RecognizeError.notClothing }
        return normalizeShoes(guess)
    }

    /// 8.2: shoes keep name, kind and tags in agreement; the name (the most specific word) wins.
    static func normalizeShoes(_ g: GarmentGuess) -> GarmentGuess {
        guard g.slot == "shoes" else { return g }
        var out = g
        let text = g.name + " " + g.styleName
        if let k = GarmentKind.infer(name: g.name, style: g.styleName, sleeve: nil, tags: g.tags, slot: .shoes) {
            out.kind = k.label
        }
        var tags = Set(out.tags)
        let kind = GarmentKind.from(label: out.kind)
        if kind == .boots || text.contains("靴") { tags.insert("boots"); tags.remove("sneakers") }
        if kind == .sneakers || kind == .skate { tags.insert("sneakers") }
        if kind == .leather || kind == .flats || kind == .sandals { tags.remove("sneakers") }
        if kind == .heels, !["猫跟", "粗跟", "方跟", "低跟"].contains(where: text.contains) { tags.insert("stiletto") }
        if ["猫跟", "粗跟", "方跟", "低跟"].contains(where: text.contains) { tags.insert("lowheel"); tags.remove("stiletto") }
        out.tags = tags10(tags, order: g.tags)
        return out
    }

    private static func tags10(_ set: Set<String>, order: [String]) -> [String] {
        order.filter(set.contains) + set.subtracting(order).sorted()
    }
}

extension UIImage {
    /// JPEG small enough for the 4.5 MB request limit (base64 adds a third).
    func jpegForUpload(maxBytes: Int = 3_000_000) -> Data? {
        let ladder: [(CGFloat, CGFloat)] = [(1280, 0.82), (1024, 0.78), (832, 0.74), (640, 0.70), (512, 0.65)]
        for (edge, quality) in ladder {
            let scale = min(1, edge / max(size.width, size.height))
            let target = CGSize(width: (size.width * scale).rounded(), height: (size.height * scale).rounded())
            let format = UIGraphicsImageRendererFormat.default()
            format.scale = 1
            let resized = UIGraphicsImageRenderer(size: target, format: format).image { _ in
                draw(in: CGRect(origin: .zero, size: target))
            }
            if let data = resized.jpegData(compressionQuality: quality), data.count <= maxBytes { return data }
        }
        return nil
    }
}


/// Decodes the backfill answer without needing the full GarmentGuess.
private nonisolated struct AttrsOnly: Decodable {
    var waistRise = "", legLength = "", coatLength = "", structure = "", sheen = "", knit = "", neckline = ""
    enum CodingKeys: String, CodingKey { case waistRise, legLength, coatLength, structure, sheen, knit, neckline }
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        waistRise = try c.decodeIfPresent(String.self, forKey: .waistRise) ?? ""
        legLength = try c.decodeIfPresent(String.self, forKey: .legLength) ?? ""
        coatLength = try c.decodeIfPresent(String.self, forKey: .coatLength) ?? ""
        structure = try c.decodeIfPresent(String.self, forKey: .structure) ?? ""
        sheen = try c.decodeIfPresent(String.self, forKey: .sheen) ?? ""
        knit = try c.decodeIfPresent(String.self, forKey: .knit) ?? ""
        neckline = try c.decodeIfPresent(String.self, forKey: .neckline) ?? ""
    }
    var guess: GarmentGuess {
        GarmentGuess(waistRise: waistRise, legLength: legLength, coatLength: coatLength, structure: structure,
                     sheen: sheen, knit: knit, neckline: neckline)
    }
}

extension GarmentGuess {
    /// An empty guess carrying only the score fields (backfill).
    nonisolated init(waistRise: String, legLength: String, coatLength: String, structure: String,
                     sheen: String, knit: String, neckline: String) {
        isClothing = true; name = ""; slot = ""; colorName = ""; colorHex = ""; tone = "neutral"; isAccent = false
        tags = []; formality = 3; minTemp = 0; maxTemp = 30; line = "unisex"; fit = "regular"
        taste = ItemTaste(silhouette: 0, formality: 0, ornament: 0, energy: 0, color: "", texture: "", culture: "", era: "")
        self.waistRise = waistRise; self.legLength = legLength; self.coatLength = coatLength; self.structure = structure
        self.sheen = sheen; self.knit = knit; self.neckline = neckline
    }
}
