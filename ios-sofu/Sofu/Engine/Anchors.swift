import Foundation

/// 锚点里的一格：位置（top / bottom / dress / outer / shoes / bag / accessory）+ 类型 + 颜色 + 合身程度。
nonisolated struct AnchorSlot: Codable, Sendable, Hashable {
    let slot: String
    let type: String
    let color: String
    let fit: String
}

/// 灵感锚点（任务一新结构）。旧格式（style + items 字符串）不再读取。
nonisolated struct InspirationAnchor: Codable, Sendable, Hashable, Identifiable {
    let id: String
    let anchorHash: String?
    let gender: String?
    let category: String
    let scene: [String]
    let bodyType: [String]?
    let designParams: [String: String]
    let slots: [AnchorSlot]
    let tips: String

    /// 风格名就是分类名（旧代码里叫 style）。
    var style: String { category }

    /// 由 slots 拼出的单品串，只给文案检查和冷热词扣分用；slot 自带的“+”换成顿号，免得被拆开。
    var items: String {
        slots.map { ($0.color + $0.type).replacingOccurrences(of: "+", with: "、") }.joined(separator: "+")
    }

    /// 局部细节锚点：拼不成整套（既没有连衣裙，也没有上装加下装），只当细节规则用。
    /// 连衣裙可能写在 top 槽里（anchor_f02），下装按类型里的裤/裙也认。
    var isDetail: Bool {
        let kinds = Set(slots.map { $0.slot.lowercased() })
        if kinds.contains("dress") || slots.contains(where: { $0.type.contains("连衣") }) { return false }
        let hasBottom = kinds.contains("bottom")
            || slots.contains { $0.slot.lowercased() != "accessory" && !($0.type.contains("连衣")) && ($0.type.contains("裤") || $0.type.contains("裙")) }
        // 12-13 日常休闲批 JR_M_01：只有外套没有内搭上衣时按整套算（外套在 pieces 里升为主上衣，内搭从衣橱配）；旧 72 条无此写法，结果不变。
        return !((kinds.contains("top") || kinds.contains("outer")) && hasBottom)
    }

    /// 12-13：首页“风格”下拉的大类，和锚点分类名一一对应（每个锚点按分类名里的关键词归到一个或几个大类）。
    static let styleFamilies = ["干练", "温柔", "慵懒", "复古", "极简", "街头"]
    static let familyWords: [String: [String]] = [
        "干练": ["通勤", "精英", "商务", "老钱", "静奢", "知识", "雅痞", "英伦", "轻熟"],
        "温柔": ["温柔", "法式", "甜美", "浪漫", "韩系"],
        "慵懒": ["慵懒", "松弛", "宽松", "休闲", "度假", "阳光", "健康", "户外", "cityboy"],
        "复古": ["复古", "学院", "文艺", "英伦"],
        "极简": ["极简", "老钱", "静奢", "知识"],
        "街头": ["街头", "高街", "工装", "潮流"],
    ]

    /// 这个锚点属于哪些风格大类：分类名命中关键词就只按分类名归；分类名一个词都不中（以后的新锚点）才按单品和设计参数推。
    var families: [String] {
        let cat = category.lowercased()
        let byName = Self.styleFamilies.filter { f in (Self.familyWords[f] ?? []).contains(where: cat.contains) }
        if !byName.isEmpty { return byName }
        return Self.styleFamilies.filter { legacyInStyleGroup($0) }
    }

    /// 12-13 二改：风格标签。分类名按词表拆开，例如“日系休闲”→ 日系 + 休闲，“复古学院”→ 复古 + 学院。
    /// 地域流派（日系、意式…）和风格词分开排；“男士、周末、国际、游艇、高级、传承、秋冬、风”这类不是风格的字不成标签。
    /// 分类名一个词都不中（以后的新锚点）时整个分类名当一个标签。首页“风格”下拉用的就是这些标签。
    static let regionTags = ["日系", "韩系", "法式", "意式", "英伦", "德系", "南欧", "加州", "澳洲"]
    static let styleWords = ["极简", "通勤", "精英", "老钱", "静奢", "知识", "轻熟", "雅痞", "温柔", "甜美", "浪漫", "清新",
                             "慵懒", "松弛", "宽松", "休闲", "度假", "阳光", "健康", "户外", "复古", "学院", "文艺",
                             "工装", "街头", "高街", "暗黑"]
    static let tagVocabulary = regionTags + styleWords

    var styleTags: [String] {
        let cat = category
        let hits = Self.tagVocabulary.compactMap { w -> (String, String.Index)? in
            cat.range(of: w).map { (w, $0.lowerBound) }
        }.sorted { $0.1 < $1.1 }.map(\.0)
        if !hits.isEmpty { return hits }
        let name = cat.trimmingCharacters(in: .whitespaces)
        return name.isEmpty ? [] : [name]
    }

    /// 首页“风格”选的是标签：按标签硬过滤；传进来的是旧大类名（只剩画像等内部用）才按大类。
    func inStyleGroup(_ group: String) -> Bool {
        if Self.tagVocabulary.contains(group) { return styleTags.contains(group) }
        if Self.styleFamilies.contains(group) { return families.contains(group) }
        return styleTags.contains(group)
    }

    /// 风格大类（画像偏好加分等内部用）。
    func inFamily(_ group: String) -> Bool {
        guard Self.styleFamilies.contains(group) else { return true }
        return families.contains(group)
    }

    /// 旧归类（按风格名+单品+参数），只给分类名不含任何关键词的新锚点兜底。
    func legacyInStyleGroup(_ group: String) -> Bool {
        let names: [String]
        switch group {
        case "干练": names = ["轻熟通勤","知识分子","老钱静奢","老钱风"]
        case "温柔": names = ["温柔气质","韩系温柔","法式浪漫"]
        case "慵懒": names = ["极简松弛","日系Cityboy","日系cityboy"]
        case "复古": names = ["复古学院"]
        case "极简": names = ["极简松弛","老钱静奢","知识分子","老钱风"]
        case "街头": names = []
        default: return true
        }
        if names.contains(category) { return true }
        let hay = category + slots.map(\.type).joined()
        switch group {
        case "干练": return hay.contains("衬衫")||hay.contains("西装")||hay.contains("西裤")||["linear", "formal", "smart_casual"].contains(designParams["formality"] ?? "")
        case "极简": return hay.contains("极简")||designParams["colorStrategy"]=="monochrome"
        case "复古": return hay.contains("学院")||hay.contains("复古")
        case "温柔": return hay.contains("温柔")||hay.contains("法式")||hay.contains("甜美")||designParams["formality"]=="curved"
        case "慵懒": return hay.contains("松弛")||hay.contains("慵懒")||hay.contains("休闲")||hay.contains("度假")||hay.contains("宽松")||["organic", "relaxed"].contains(designParams["formality"] ?? "")
        case "街头": return hay.contains("街头")||hay.contains("工装")||hay.contains("卫衣")
        default: return false
        }
    }
    func genderOK(male: Bool) -> Bool {
        guard let g = gender?.lowercased(), !g.isEmpty, g != "unisex", !g.contains("通用") else { return true }
        if g.contains("female")||g.contains("女") { return !male }
        if g.contains("male")||g.contains("男") { return male }
        return true
    }
}

/// 锚点表：后台拉取，每天一次；拉不到用缓存，再不行用 App 内置文件（任务一后为空表）。
/// 缓存文件名和时间键换成 v2：旧版本留下的 26 条旧格式缓存不再被读取，并在启动时删除。
nonisolated enum AnchorLibrary {
    private static let fetchedKey = "sofu.anchors.v2.fetched"
    private static let legacyFetchedKey = "sofu.anchors.fetched"

    static var cacheURL: URL {
        URL.applicationSupportDirectory.appending(path: "anchors_v2.json")
    }
    static var legacyCacheURL: URL {
        URL.applicationSupportDirectory.appending(path: "anchors.json")
    }

    static func bundled() -> [InspirationAnchor] {
        guard let url = Bundle.main.url(forResource: "anchors", withExtension: "json"),
              let data = try? Data(contentsOf: url) else { return [] }
        return decode(data)
    }

    /// Tolerant decoding: a malformed (or old-format) entry is skipped, never the whole table.
    static func decode(_ data: Data) -> [InspirationAnchor] {
        if let all = try? JSONDecoder().decode([InspirationAnchor].self, from: data) { return all }
        guard let raw = try? JSONSerialization.jsonObject(with: data) as? [Any] else { return [] }
        return raw.compactMap { entry in
            guard let d = try? JSONSerialization.data(withJSONObject: entry) else { return nil }
            return try? JSONDecoder().decode(InspirationAnchor.self, from: d)
        }
    }

    static func clearLegacyCache() {
        try? FileManager.default.removeItem(at: legacyCacheURL)
        UserDefaults.standard.removeObject(forKey: legacyFetchedKey)
    }

    static func current() -> [InspirationAnchor] {
        if let data = try? Data(contentsOf: cacheURL) {
            let cached = decode(data)
            if !cached.isEmpty { return cached }
        }
        return bundled()
    }

    static func refreshIfNeeded() async {
        clearLegacyCache()
        let last = UserDefaults.standard.double(forKey: fetchedKey)
        if last > 0, Date().timeIntervalSince1970 - last < 86_400 { return }
        guard let url = URL(string: "\(Backend.baseURL)/v1/anchors") else { return }
        var request = URLRequest(url: url)
        request.timeoutInterval = 12
        guard let (data, response) = try? await URLSession.shared.data(for: request),
              (response as? HTTPURLResponse)?.statusCode == 200 else { return }
        let list = decode(data)
        UserDefaults.standard.set(Date().timeIntervalSince1970, forKey: fetchedKey)
        if list.isEmpty {
            // 线上表清空了：本地缓存也清掉，不再沿用旧锚点。
            try? FileManager.default.removeItem(at: cacheURL)
            return
        }
        try? FileManager.default.createDirectory(at: cacheURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        if let clean = try? JSONEncoder().encode(list) { try? clean.write(to: cacheURL, options: .atomic) }
    }
}

// MARK: - 拆解

nonisolated enum PieceFamily: String, Sendable {
    case dress, top, outer, pants, skirt, shoes, bag, acc
}

/// 锚点里的一件单品，拆成品类、颜色、材质。
nonisolated struct AnchorPiece: Sendable, Hashable {
    var raw: String
    var family: PieceFamily
    /// Words that narrow the kind ("阔腿", "乐福"); matched against the item's text.
    var subtype: [[String]]
    var colourName: String?
    var colourHex: String?
    var materials: [String]
    var fit: String?
    var waistHigh: Bool
    var accKind: AccKind?
    var isMain = false

    var summary: String {
        var parts = [familyLabel]
        if let c = colourName { parts.append(c) }
        parts.append(contentsOf: materials)
        return parts.joined(separator: "·")
    }

    var familyLabel: String {
        switch family {
        case .dress: "连衣裙"
        case .top: "上衣"
        case .outer: "外套"
        case .pants: "裤子"
        case .skirt: "半裙"
        case .shoes: "鞋"
        case .bag: "包"
        case .acc: accKind?.label ?? "配饰"
        }
    }
}

nonisolated enum AnchorParser {
    /// Longest first, so 深棕 wins over 棕.
    static let colours: [(String, String)] = [
        ("海军蓝", "#1F2A44"), ("橄榄绿", "#5B6236"), ("浅卡其", "#D6C3A0"), ("沙白", "#E9E2D2"),
        // 12-12 女士 8 条：薄荷绿、墨绿、米黄、藏青、咖色系
        ("薄荷绿", "#A8D5BA"), ("棕咖", "#6B4A35"), ("深咖", "#4A3426"), ("墨绿", "#2F4A3A"),
        ("米黄", "#E6D3A3"), ("藏青", "#1F2A44"), ("浅灰", "#C8C8C8"),
        // 12-12 男士 Cityboy 6 条：蓝灰、炭灰、水洗蓝、亮蓝、红棕、亮绿（深蓝旧锚点已有，不加）
        ("蓝灰", "#7A8A99"), ("炭灰", "#3A3A3C"), ("水洗蓝", "#8AA8C8"), ("亮蓝", "#4A90D9"),
        ("红棕", "#8B3A2A"), ("亮绿", "#7FB069"),
        // 12-12 男士街头 6 条：复合色不被单字黑/白抢先（旧锚点里没有这三个词）
        ("红黑", "#2A2323"), ("黑灰", "#3A3A3A"), ("灰黑", "#3A3A3A"),
        ("深棕", "#4A2E1F"), ("米白", "#EEE7D8"), ("米色", "#DDCFB4"), ("卡其", "#C3A57A"),
        // 12-13 女士秋冬批：焦糖、灰褐（旧锚点单品串里没有，排在单字色之前）
        ("焦糖", "#C98A4B"), ("灰褐", "#8A7A68"),
        // 12-13 女士日常批：灰绿（旧锚点没有，排在灰之前）
        ("灰绿", "#7D8A7A"),
        // 12-13 日常休闲批：雾蓝、浅绿（旧锚点没有，排在单字色之前）
        ("雾蓝", "#A8C3CF"), ("浅绿", "#B5D3A8"),
        // 12-13 周末出游批新颜色：奶杏（旧锚点没有，排在单字色之前）
        ("奶杏", "#F1E3C2"),
        // 12-13 社交聚会批新颜色：奶油白、奶白（旧锚点没有，排在单字色之前）
        ("奶油白", "#F3EAD8"), ("奶白", "#F5EFE0"),
        // 12-13 社交聚会批第二轮：象牙白、裸色（旧锚点没有，排在单字色之前）
        ("象牙白", "#F4EFE3"), ("裸色", "#E8C4A8"),
        // 12-13 社交聚会批第三轮：靛蓝（旧锚点没有，排在单字色之前）
        ("靛蓝", "#30415E"),
        ("浅蓝", "#A7C0DC"), ("军绿", "#4B5A2E"), ("藏蓝", "#1E2A45"), ("银灰", "#B9BBBE"),
        ("深灰", "#4B4B4D"), ("酒红", "#6E1F2B"), ("驼色", "#B08A60"), ("燕麦", "#D8CBB0"),
        ("白", "#F4F4F0"), ("黑", "#1C1C1C"), ("棕", "#7B5236"), ("蓝", "#3E5F8A"),
        ("灰", "#8E8E90"), ("银", "#C4C6C8"), ("红", "#B3262E"), ("绿", "#4E7A4A"),
        ("粉", "#E8B4BC"), ("黄", "#E2C044"), ("米", "#DDCFB4"), ("咖", "#6F4E37"),
    ]

    /// (keywords in the anchor, family, subtype words to look for in the wardrobe)
    static let families: [([String], PieceFamily, [[String]])] = [
        (["连衣"], .dress, []),
        // 12-12 男士 Cityboy：工装马甲叠穿算外层（没有这条整件会被丢掉）
        (["马甲"], .outer, [["马甲"]]),
        (["皮夹克", "夹克", "皮衣"], .outer, [["夹克", "皮衣"]]),
        (["风衣"], .outer, [["风衣"]]),
        (["大衣"], .outer, [["大衣"]]),
        (["西装外套", "西服"], .outer, [["西装", "西服"]]),
        // 12-12 男士意式：“无领单排扣西装”（不用泛词“西装”，免得“西装裤”被认成外套）
        (["单排扣西装"], .outer, [["西装", "西服"]]),
        // 12-12：冲锋衣、连帽外套、翻领外套这类泛称外套
        (["冲锋衣", "外套"], .outer, [["外套", "冲锋衣", "夹克"]]),
        // 12-13 女士秋冬批：羽绒服算外套（旧锚点单品串里没有“羽绒”）
        (["羽绒服", "羽绒"], .outer, [["羽绒服", "羽绒"]]),
        // 12-13 社交聚会批第四轮：棉服算外套（旧锚点里没有“棉服”）
        (["棉服"], .outer, [["棉服", "外套", "夹克"]]),
        (["开衫"], .top, [["开衫"]]),
        // 12-12 男士街头/休闲：条纹长袖、印花长袖这类长袖上衣（旧锚点里没有“长袖”）
        (["长袖"], .top, [["长袖", "衬衫", "针织", "T恤"]]),
        (["卫衣"], .top, [["卫衣"]]),
        (["T恤", "t恤"], .top, [["T恤", "t恤", "短袖"]]),
        (["衬衫"], .top, [["衬衫"]]),
        (["针织", "毛衣"], .top, [["针织", "毛衣", "羊毛", "羊绒"]]),
        // 12-13 日常休闲批：运动背心（旧锚点没有“背心”）
        (["背心"], .top, [["背心"]]),
        // 12-13 周末出游批新品类：罩衫（旧锚点没有；排在背心之后、打底之前，不抢旧词）
        (["罩衫"], .top, [["罩衫", "衬衫", "针织"]]),
        (["打底", "内搭"], .top, [["打底", "内搭", "背心", "T恤", "t恤"]]),
        // 12-12 男士意式：“紧身白T”（排在衬衫、内搭之后，旧锚点结果不变）
        (["白T"], .top, [["T恤", "t恤", "短袖"]]),
        // 12-13 男士面试：“浅色Polo衫”（旧锚点单品串里没有 Polo）
        (["Polo", "polo", "POLO"], .top, [["Polo", "polo", "POLO"]]),
        // 12-13 日常休闲批：U领短袖这类纯短袖（排在 T恤/衬衫/针织之后，旧锚点的“短袖针织衫”仍先认针织）
        (["短袖"], .top, [["短袖", "T恤"]]),
        // 12-13 社交聚会批：丝绒上衣、羊绒衫这类泛称（排在具体上衣之后，旧针织衫等仍先认针织，不抢旧词）
        (["上衣", "衫"], .top, []),
        // 12-13 社交聚会批第三轮：“中裙”（旧锚点没有；不加整件下装会被丢掉）
        (["皮裙", "半裙", "短裙", "百褶", "长裙", "中裙", "直筒裙"], .skirt, []),
        (["裤"], .pants, []),
        // 12-13 男士面试：单独的“黑色西装”算外套；排在“裤”之后，“西装裤”“与西装同色系西裤”仍先认作裤
        (["西装"], .outer, [["西装", "西服"]]),
        // 12-13 周末出游批新品类：拖鞋（旧锚点没有；须排在泛称“鞋”之前，才能记下拖鞋子类）
        (["拖鞋"], .shoes, [["拖鞋"]]),
        (["鞋", "靴"], .shoes, []),
        (["包"], .bag, []),
        (["手表", "腕表"], .acc, []),
        (["帽"], .acc, []),
        (["丝巾", "围巾"], .acc, []),
        // 12-13 社交聚会批：珍珠发夹、皮质手环（旧锚点没有）
        (["项链", "耳环", "首饰", "戒指", "手链", "手镯", "耳钉", "胸针", "皮带", "发夹", "手环", "锁骨链", "袖扣"], .acc, []),
        (["腰带"], .acc, []),
        (["领带"], .acc, []),
        (["墨镜", "眼镜"], .acc, []),
        (["袜"], .acc, []),
    ]

    /// Kind words worth matching inside a family.
    static let subtypeWords: [String: [String]] = [
        "阔腿": ["阔腿"], "西裤": ["西裤", "西装裤"], "西装裤": ["西裤", "西装裤"], "牛仔": ["牛仔"],
        "工装": ["工装"], "束脚": ["束脚", "运动裤", "卫裤"], "运动": ["运动"], "直筒": ["直筒"],
        "百褶": ["百褶"], "皮裙": ["皮裙", "皮革"], "缎面": ["缎", "丝"],
        "尖头": ["尖头"], "低跟": ["低跟", "单鞋", "中跟"], "乐福": ["乐福"], "玛丽珍": ["玛丽珍"],
        "短靴": ["短靴", "切尔西", "靴"], "马丁靴": ["马丁", "靴"], "帆布": ["帆布"],
        "腋下": ["腋下"], "链条": ["链条"], "挎包": ["斜挎", "挎包"], "斜挎": ["斜挎", "挎包"], "草编": ["草编"],
        "高领": ["高领"], "半拉链": ["半拉链", "拉链"], "V领": ["V领", "v领"], "条纹": ["条纹"],
        "碎花": ["碎花", "印花"], "修身": ["修身", "紧身"], "工装衬衫": ["工装"],
        "西装阔腿": ["西裤", "西装裤"], "微喇": ["微喇", "喇叭"], "德训": ["德训"], "高帮": ["高帮"],
        "格纹": ["格纹", "格子"], "提花": ["提花"], "马海毛": ["马海毛"],
        "麻花": ["麻花", "绞花"], "粗棒": ["粗棒", "粗针"],
        // 12-12 男士 Cityboy 6 条
        "面包鞋": ["面包鞋", "板鞋"], "袋鼠鞋": ["袋鼠鞋"], "飞行员": ["飞行员", "夹克"], "水洗": ["水洗"],
        // 12-13 周末出游批
        "罩衫": ["罩衫", "衬衫", "针织"], "拖鞋": ["拖鞋", "凉鞋"],
        // 12-13 社交聚会批
        "穆勒": ["穆勒"], "锥形": ["锥形"], "羊绒": ["羊绒", "羊毛"], "丝绒": ["丝绒", "缎"],
        "吊带": ["吊带", "背心", "打底"],
        // 12-13 社交聚会批第三轮
        "芭蕾": ["芭蕾", "平底鞋", "单鞋"],
    ]

    static let materialWords: [String: [String]] = [
        "挺括": ["挺括", "西装", "府绸", "棉"], "亚麻": ["亚麻", "麻"], "麂皮": ["麂皮", "翻毛"],
        "针织": ["针织", "毛衣", "羊毛", "羊绒"], "缎面": ["缎", "真丝", "丝"], "牛仔": ["牛仔"],
        "皮": ["皮"], "帆布": ["帆布"], "草编": ["草编", "草"],
    ]

    static func pieces(_ anchor: InspirationAnchor) -> [AnchorPiece] {
        var out: [AnchorPiece] = []
        for slot in anchor.slots {
            // 斜杠二选一取第一个能识别的品类（12-13 办公批：“卡其色/浅粉色半身长裙”首段只有颜色）；颜色写在前面，合身程度写在后面，和旧单品串的读法一致。
            let colour = slot.color.components(separatedBy: "/").first ?? slot.color
            var raw = ""
            for seg in slot.type.components(separatedBy: "/") {
                // 12-13：品类里已带同一个颜色（“卡其色”+“卡其色衬衫”）时不再重复，免得平替说明里出现“卡其色卡其色衬衫”。
                var candidate = (seg.hasPrefix(colour) ? "" : colour) + seg + " " + slot.fit
                // 去掉括号注释：（披肩搭法）
                for (open, close) in [("（", "）"), ("(", ")")] {
                    while let a = candidate.range(of: open), let b = candidate.range(of: close, range: a.upperBound..<candidate.endIndex) {
                        candidate.removeSubrange(a.lowerBound..<b.upperBound)
                    }
                }
                candidate = candidate.trimmingCharacters(in: .whitespacesAndNewlines)
                if raw.isEmpty { raw = candidate }
                if parse(candidate) != nil { raw = candidate; break }
            }
            guard !raw.isEmpty, var piece = parse(raw) else { continue }
            // accessory 槽以槽位为准：颜色串里的“鞋/包”等词不能把它拆成鞋或包（如 m01 的“与皮鞋同色”）。
            // 槽内第一选是包时仍按包处理（找不到就直接省略，配饰那条规则同样适用）。
            if slot.slot.lowercased() == "accessory", piece.family != .bag {
                piece.family = .acc
                if raw.contains("表") { piece.accKind = .watch }
                else if raw.contains("帽") { piece.accKind = .hat }
                else if raw.contains("丝巾") || raw.contains("围巾") { piece.accKind = .scarf }
                else if raw.contains("皮带") || raw.contains("腰带") { piece.accKind = .belt }
                else if raw.contains("领带") { piece.accKind = .tie }
                else if raw.contains("墨镜") || raw.contains("眼镜") { piece.accKind = .glasses }
                else if ["项链", "耳环", "首饰", "戒指", "手链", "手镯", "耳钉", "胸针"].contains(where: raw.contains) { piece.accKind = .jewelry }
            }
            out.append(piece)
        }
        // 主件：第一件上衣或连衣裙、第一件下装、鞋。
        if let i = out.firstIndex(where: { $0.family == .dress }) ?? out.firstIndex(where: { $0.family == .top }) { out[i].isMain = true }
        if !out.contains(where: { $0.family == .dress }),
           let i = out.firstIndex(where: { $0.family == .pants || $0.family == .skirt }) { out[i].isMain = true }
        if let i = out.firstIndex(where: { $0.family == .shoes }) { out[i].isMain = true }
        // 12-12 男士街头 029/033：整套只有一件夹克当上衣、没有内搭上衣时，夹克本身当主上衣
        // （旧 27 条没有这种写法，不影响旧锚点；只穿夹克的组合在 Layering 和 belongs 里同步放行）。
        if !out.contains(where: { $0.family == .top || $0.family == .dress }),
           let i = out.firstIndex(where: { $0.family == .outer }) {
            out[i].family = .top
            out[i].isMain = true
        }
        return out
    }

    static func parse(_ raw: String) -> AnchorPiece? {
        guard let fam = families.first(where: { $0.0.contains(where: raw.contains) }) else { return nil }
        var subtype = fam.2
        for (k, words) in subtypeWords where raw.contains(k) { subtype.append(words) }
        let colour = colours.first { raw.contains($0.0) }
        // "皮" only as a material for leather pieces, not 麂皮 / 皮夹克 confusion.
        let mats = materialWords.keys.filter { raw.contains($0) && !($0 == "皮" && raw.contains("麂皮")) }.sorted()
        var fit: String?
        if raw.contains("宽松") || raw.contains("阔腿") || raw.contains("落肩") { fit = "loose" }
        if raw.contains("修身") || raw.contains("紧身") { fit = "slim" }
        var acc: AccKind?
        if fam.1 == .acc {
            if raw.contains("表") { acc = .watch }
            else if raw.contains("帽") { acc = .hat }
            else if raw.contains("丝巾") || raw.contains("围巾") { acc = .scarf }
            else if raw.contains("腰带") || raw.contains("皮带") { acc = .belt }
            else if raw.contains("领带") { acc = .tie }
            else if raw.contains("墨镜") || raw.contains("眼镜") { acc = .glasses }
            else if ["项链", "耳环", "首饰", "戒指", "手链", "手镯", "耳钉", "胸针"].contains(where: raw.contains) { acc = .jewelry }
        }
        return AnchorPiece(raw: raw, family: fam.1, subtype: subtype, colourName: colour?.0, colourHex: colour?.1,
                           materials: mats, fit: fit, waistHigh: raw.contains("高腰"), accKind: acc)
    }
}

// MARK: - 排序

nonisolated enum AnchorRanker {
    /// 场景词 → 场景。不认识的词不参与匹配。
    static func occasions(for word: String) -> [Occasion] {
        switch word {
        case "通勤", "会议", "逛展", "看展", "上班", "办公", "办公室", "正式通勤", "休闲办公", "行政", "互联网", "日常通勤": [.commute]
        case "高级商务": [.client, .business, .interview]
        case "商务", "商务正装": [.business]
        case "见客户": [.client]
        case "面试": [.interview]
        case "晚宴", "出街", "聚会", "派对", "社交", "潮流": [.party]
        case "婚礼": [.wedding]
        case "约会": [.date]
        case "出游", "咖啡店", "咖啡小坐", "周末约会", "咖啡": [.date, .casual]
        case "日常", "上课", "旅行", "周末", "逛街", "运动", "休闲", "度假", "海边", "户外", "出行", "文艺", "校园", "见朋友", "城市漫步", "城市散步", "轻松出门", "冬日出门": [.casual]
        default: []
        }
    }

    /// 意图 → 设计参数。
    static func params(for intent: DayIntent) -> [(String, String)] {
        switch intent {
        case .sharp: [("formality", "linear"), ("formality", "smart_casual"), ("materialTendency", "structured"), ("materialTendency", "crisp")]
        case .gentle: [("formality", "curved"), ("materialTendency", "drapey"), ("materialTendency", "soft")]
        case .relaxed: [("formality", "organic"), ("formality", "relaxed"), ("materialTendency", "matte"), ("materialTendency", "natural")]
        case .lowkey: [("colorStrategy", "monochrome"), ("colorStrategy", "low_saturation")]
        case .bold, .lively: [("colorStrategy", "contrast"), ("materialTendency", "glossy"), ("formality", "geometric")]
        }
    }

    static let warmOnly = ["短裙", "亚麻", "草编", "凉鞋", "短裤", "背心"]
    static let coldOnly = ["风衣", "皮夹克", "毛衣", "针织", "卫衣", "高领", "靴", "大衣"]

    struct Ranked: Sendable {
        var anchor: InspirationAnchor
        var score: Double
        var why: [String]
    }

    static func rank(_ anchors: [InspirationAnchor], occasion: Occasion, intent: DayIntent?,
                     coldest: Int?, warmest: Int?, dateKey: String, limit: Int = 8,
                     style: StyleTrack? = nil, locked: Item? = nil, secondary: [DayIntent] = []) -> [Ranked] {
        let formal = occasion == .interview || OccasionBook.rule(occasion).formality >= 4
        // 12-13 四改：锁定单品时用全部锚点，不限前 8 条。
        let limit = locked == nil ? limit : max(limit, anchors.count)
        let ranked = anchors.map { a -> Ranked in
            var s = 0.0
            var why: [String] = []
            if a.scene.contains(where: { occasions(for: $0).contains(occasion) }) {
                s += 3; why.append("场景对上 +3")
            }
            if formal, ["linear", "formal"].contains(a.designParams["formality"] ?? "") {
                s += 1.5; why.append("正式场合要利落线条 +1.5")
            }
            if let intent {
                let hits = params(for: intent).filter { a.designParams[$0.0] == $0.1 }.count
                if hits > 0 { s += Double(hits); why.append("合「\(intent.rawValue)」+\(hits)") }
            }
            if let c = coldest, c <= 12, warmOnly.contains(where: a.items.contains) {
                s -= 1.5; why.append("天冷有暖天单品 -1.5")
            }
            if let w = warmest, w >= 26, coldOnly.contains(where: a.items.contains) {
                s -= 1.5; why.append("天热有厚单品 -1.5")
            }
            // 任务五：画像偏好的风格小幅加分；正式场合只给本来就对得上的锚点加
            if let style, !(formal && s <= 0) {
                let b = StyleProfileEngine.anchorBonus(a, track: style)
                if b > 0 { s += b; why.append("合你的\(style.kind == "workday" ? "工作日" : "周末")偏好 +\(String(format: "%.1f", b))") }
            }
            // 12-13 四改：锚点按和锁定单品的契合度加分；放不下它的锚点沉底。
            if let l = locked {
                let pieces = AnchorParser.pieces(a)
                if let k = FivePipeline.lockSlot(l, pieces: pieces, anchor: a) {
                    let c = FivePipeline.closeness(l, pieces[k], anchor: a)
                    let b = 2 + max(0, c - 3) * 0.4
                    s += b; why.append("能围绕「\(l.name)」+\(String(format: "%.1f", b))")
                } else {
                    s -= 6; why.append("放不下「\(l.name)」-6")
                }
            }
            return Ranked(anchor: a, score: s, why: why)
        }
        // 其他目的只在同分时打破平局，不改变分值、正式度门槛或单品锁定。
        let preferences = secondary.map { params(for: $0) }
        func matches(_ a: InspirationAnchor) -> Int {
            preferences.filter { terms in terms.contains { a.designParams[$0.0] == $0.1 } }.count
        }
        return ranked.sorted {
            if $0.score != $1.score { return $0.score > $1.score }
            if !preferences.isEmpty {
                let left = matches($0.anchor), right = matches($1.anchor)
                if left != right { return left > right }
            }
            return rotation(dateKey, $0.anchor.id) < rotation(dateKey, $1.anchor.id)
        }
        .prefix(limit).map { $0 }
    }

    /// Stable per-day order for ties.
    static func rotation(_ day: String, _ id: String) -> UInt64 {
        var h: UInt64 = 1469598103934665603
        for b in (day + id).utf8 { h = (h ^ UInt64(b)) &* 1099511628211 }
        return h
    }
}
