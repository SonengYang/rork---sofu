import Foundation

/// 索服审美手册: our own rules, distilled from what magazine editors, stylists and makeup artists agree on.
/// Every AI prompt that picks, swaps or finishes an outfit reads it first. Never shown in the interface.
nonisolated enum StyleBook {
    static let rules = """
    【配色】
    - 一身最多三个颜色，一个主色占六成以上；亮色只出现一处，放在离脸近的地方最提气色。
    - 同色系深浅叠穿（燕麦、驼、深棕）最不容易出错；黑白灰藏青可以接住任何一个亮色。
    - 鞋和包同一深浅，或者鞋跟裤子同色，腿会显得更长。
    - 暖色（驼、橄榄、砖红、奶油）放一起，冷色（藏青、雾蓝、冰灰、酒红）放一起；跨冷暖时用白、黑、灰过渡。
    - 金属件统一：包扣、腰带扣、首饰、表同一个金属色。
    【比例与层次】
    - 上松下紧或上紧下松，避免上下都宽松又都长。
    - 短上衣配高腰下装，长外套里面的上衣塞进去，腰线定在身高的 0.4 左右。
    - 外套长度要么盖过臀部，要么停在腰线，停在胯最宽处最显乱。
    - 叠穿时里短外长，领口、袖口、下摆各露一点里层，层次就出来了。
    - 九分裤或裤脚盖住半个鞋面，露脚踝在冬天以外的季节更轻快。
    【面料】
    - 一身里有一件有肌理的（粗针织、灯芯绒、粗花呢、麂皮），其余光面，最有质感。
    - 挺括配柔软：西装配针织、风衣配真丝、牛仔配羊绒，比同类面料堆在一起好看。
    - 闪光面料（缎面、亮片、漆皮）一身一件。
    - 天冷时羊毛、羊绒优先于化纤；下雨天避开麂皮和浅色帆布鞋。
    【场合】
    - 见客户、面试：深色或中性色为主，领口规整，鞋干净，配饰少而精。
    - 约会、见家长：柔和颜色、有一点细节（领口、面料），干净比隆重重要。
    - 婚礼：不穿全白和全黑，不抢新人，鞋要能站一整天。
    - 海边、户外：浅色、透气、平底，带一件能挡风的薄外套。
    - 通勤：能走路、能坐一整天，一件有记忆点的单品就够。
    【脸型与发型】
    - 圆脸：头顶有一点高度、两侧收，侧分或长过下巴的层次。
    - 方脸：柔和的弧度和卷度，避开齐下颌的直线。
    - 长脸：两侧有蓬松度，刘海或齐肩，避免头顶太高。
    - 心形脸：下半部分有量感，锁骨发、内扣。
    - 鹅蛋脸：大多数发型都行，按场合选利落或松弛。
    - 短发：发蜡抓纹理，正式场合收干净鬓角；长发：正式时低盘或低马尾，休闲时松散编发。
    【冷暖皮与妆容色号】
    - 暖皮：唇用珊瑚、砖红、暖棕豆沙；腮红桃色、杏色；眼影大地色；金色首饰。
    - 冷皮：唇用玫瑰、莓果、正红偏蓝调；腮红粉调；眼影灰棕、玫瑰棕；银色、白金首饰。
    - 中性皮：豆沙、裸粉、正红都可以，跟衣服的冷暖走。
    - 衣服里有亮色时，妆容收住，只保留一个重点（唇或眼）。
    - 男士或不化妆的人：保湿、防晒、眉毛理顺、唇部润唇膏，胡子修整齐也是妆容。
    【配饰轻重】
    - 衣服越简单，配饰可以越有分量；衣服有图案或细节，配饰收到最少。
    - 一处重点：大耳环就不戴项链，围巾显眼就不戴帽子。
    - 正式场合：手表、细链、皮带；休闲场合：帽子、帆布包、彩色袜子。
    【男女混穿】
    - 男装西装外套、衬衫、针织开衫在任何人身上都成立，关键是肩线合身、袖长到虎口。
    - 女装的柔软面料、珍珠、细链也适合所有人，一身里出现一处就够。
    - 尺码按身体数字选，不按标签上的性别：男装肩宽、女装腰线更窄，按需要的部位挑。
    """

    static func season(_ date: Date) -> String {
        switch Calendar.current.component(.month, from: date) {
        case 3...5: "春季"
        case 6...8: "夏季"
        case 9...11: "秋季"
        default: "冬季"
        }
    }
}

/// Weekly "当季趋势": web search over public fashion media, summarised by the AI into a few points.
nonisolated enum TrendService {
    nonisolated private struct Result: Codable, Sendable { var points: [String] }

    static func fetch(date: Date = .now) async throws -> [String] {
        let year = Calendar.current.component(.year, from: date)
        let season = StyleBook.season(date)
        let en = ["春季": "spring", "夏季": "summer", "秋季": "fall", "冬季": "winter"][season] ?? "winter"
        async let zh = AIClient.search("\(year)年\(season) 流行趋势 颜色 单品 妆容 发型", count: 5)
        async let world = AIClient.search("\(en) \(year) fashion trends colors key pieces makeup hair", count: 5)
        let hits = ((try? await zh) ?? []) + ((try? await world) ?? [])
        guard !hits.isEmpty else { throw RecognizeError.network }
        let corpus = hits.prefix(8).map { "《\($0.title)》\n\($0.text.prefix(1200))" }.joined(separator: "\n\n")
        let prompt = """
        下面是公开时尚媒体关于\(year)年\(season)的文章摘录。总结 5 条当季要点，覆盖颜色、单品、面料、妆容或发型。
        每条不超过 28 个字，用自己的话写，只说具体的颜色、单品、做法；不出现任何风格名称（如“老钱风”“静奢”“多巴胺”），不出现品牌和人名。

        \(corpus)
        """
        let schema: [String: Any] = [
            "type": "object", "additionalProperties": false, "required": ["points"],
            "properties": ["points": ["type": "array", "items": ["type": "string"]]],
        ]
        let json = try await AIClient.json(name: "trends", schema: schema, content: [AIClient.text(prompt)],
                                           actionId: UUID().uuidString, maxTokens: 600,
                                           model: AIConfig.fastModel, fallbacks: AIConfig.fastFallbacks)
        let points = (try JSONDecoder().decode(Result.self, from: json)).points
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
        #if DEBUG
        print("trends_loaded count=\(points.count)")
        #endif
        return Array(points.prefix(6))
    }

    /// Weekly outfit formulas from fashion editors and outfit bloggers (public articles only),
    /// rewritten as "单品 + 单品 + 单品：为什么好看".
    /// `focus`: search words of the style families closest to the user (never any user data),
    /// so the week's ideas fit how they already dress.
    static func fetchInspirations(date: Date = .now, focus: [String] = []) async throws -> [String] {
        let year = Calendar.current.component(.year, from: date)
        let season = StyleBook.season(date)
        let en = ["春季": "spring", "夏季": "summer", "秋季": "fall", "冬季": "winter"][season] ?? "winter"
        async let zh = AIClient.search("\(year)年\(season) 穿搭公式 时尚编辑 博主 怎么搭", count: 5)
        async let world = AIClient.search("\(en) \(year) outfit formulas editors stylists swear by", count: 5)
        async let men = AIClient.search("\(en) \(year) menswear outfit formulas GQ", count: 3)
        var focused: [(title: String, url: String, text: String)] = []
        for words in focus.prefix(2) {
            focused += (try? await AIClient.search("\(year)年\(season) \(words) 怎么搭 提升", count: 4)) ?? []
        }
        let hits = focused + ((try? await zh) ?? []) + ((try? await world) ?? []) + ((try? await men) ?? [])
        guard !hits.isEmpty else { throw RecognizeError.network }
        let corpus = hits.prefix(12).map { "《\($0.title)》\n\($0.text.prefix(1200))" }.joined(separator: "\n\n")
        let prompt = """
        下面是公开时尚媒体和穿搭博主关于\(year)年\(season)怎么搭的文章摘录。提炼 8 条具体的穿搭公式，男装女装都要有。\(focus.isEmpty ? "" : "其中至少一半来自关于“" + focus.joined(separator: "”“") + "”的文章。")
        每条格式：“单品 + 单品 + 单品：为什么好看”，单品写品类和颜色（如“藏青V领毛衣 + 浅蓝直筒牛仔裤 + 棕色乐福鞋：一深一浅一正一松”），不超过 40 个字。
        用自己的话写，不出现风格名称、品牌和人名。

        \(corpus)
        """
        let schema: [String: Any] = [
            "type": "object", "additionalProperties": false, "required": ["points"],
            "properties": ["points": ["type": "array", "items": ["type": "string"]]],
        ]
        let json = try await AIClient.json(name: "inspirations", schema: schema, content: [AIClient.text(prompt)],
                                           actionId: UUID().uuidString, maxTokens: 800,
                                           model: AIConfig.fastModel, fallbacks: AIConfig.fastFallbacks)
        let points = (try JSONDecoder().decode(Result.self, from: json)).points
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
        #if DEBUG
        print("inspirations_loaded count=\(points.count)")
        #endif
        return Array(points.prefix(10))
    }
}

/// Tomorrow's hair, makeup and accessories, a lucky colour and one small detail. Text only.
nonisolated enum DailyStyler {
    struct Input: Sendable {
        var outfit: [String]
        var occasion: String
        var weather: String
        var gender: String
        var portrait: PortraitInfo?
        var trends: [String]
        var luckyHint: String
        var avoid: [String] = []
        var reuse: [String] = []
    }

    nonisolated private struct Result: Codable, Sendable {
        var hair: String
        var makeup: String
        var accessory: String
        var luckyName: String
        var luckyHex: String
        var detail: String
    }

    static func style(_ input: Input) async throws -> DailyStyle {
        let p = input.portrait
        let portrait = p.map { "脸型\($0.faceShape)；发型\($0.hair)；身形\($0.body)；肤色冷暖 \($0.undertone)" } ?? "未知"
        let prompt = """
        你是一位克制、懂行的造型师，给读者写明天出门的收尾建议。先按下面的审美手册判断，再结合读者的情况。

        审美手册：
        \(StyleBook.rules)

        当季要点：\(input.trends.isEmpty ? "无" : input.trends.joined(separator: "；"))

        读者：\(input.gender)；\(portrait)
        明天：\(input.occasion)，\(input.weather)
        这身：\(input.outfit.joined(separator: "；"))

        返回 JSON，每条都是具体动作，不超过 26 个字：
        - hair：发型，贴合读者现在的发长和脸型，配这身和场合。
        - makeup：妆容；读者是男性或很可能不化妆时，写护肤、眉毛、胡子的打理。带一个具体色号描述（如“砖红豆沙唇”）。
        - accessory：配饰，按“配饰轻重”和金属统一来定。
        - luckyName：明天的幸运色，2–4 个字，和这身能搭（可参考：\(input.luckyHint)）。
        - luckyHex：幸运色的 #RRGGBB。
        - detail：一个用幸运色或小细节的点缀做法，比如“袜口露一截酒红”“表带换成橄榄绿”，不超过 20 字。
        不出现风格名称，不评价长相身材，不说“显瘦”“遮肉”“显脸小”。
        \(input.avoid.isEmpty ? "" : "这周已经用过两次、这次不要再用的发型或妆容：\(input.avoid.joined(separator: "；"))")
        \(input.reuse.isEmpty ? "" : "这周用过一次的写法（适合这身时可以原样照写，一字不改）：\(input.reuse.joined(separator: "；"))")
        """
        let schema: [String: Any] = [
            "type": "object", "additionalProperties": false,
            "required": ["hair", "makeup", "accessory", "luckyName", "luckyHex", "detail"],
            "properties": [
                "hair": ["type": "string"], "makeup": ["type": "string"], "accessory": ["type": "string"],
                "luckyName": ["type": "string"], "luckyHex": ["type": "string"], "detail": ["type": "string"],
            ] as [String: Any],
        ]
        let json = try await AIClient.json(name: "daily_style", schema: schema, content: [AIClient.text(prompt)],
                                           actionId: UUID().uuidString, maxTokens: 600,
                                           model: AIConfig.fastModel, fallbacks: AIConfig.fastFallbacks, temperature: 0.4)
        let r = try JSONDecoder().decode(Result.self, from: json)
        func clean(_ s: String, _ n: Int) -> String { Copywriter.clamp(s.trimmingCharacters(in: .whitespacesAndNewlines), n) }
        let hex = r.luckyHex.hasPrefix("#") && r.luckyHex.count == 7 ? r.luckyHex : "#2F4A3F"
        return DailyStyle(hair: clean(r.hair, 30), makeup: clean(r.makeup, 30), accessory: clean(r.accessory, 30),
                          luckyName: clean(r.luckyName, 5), luckyHex: hex, detail: clean(r.detail, 24), byAI: true)
    }

    /// Offline / no-consent version from the rules.
    static func rules(outfit: [Item], occasion: Occasion, profile: Profile, date: Date) -> DailyStyle {
        let formal = OccasionBook.rule(occasion).formality >= 4
        let male = profile.gender == "male"
        let length = profile.portraitInfo?.hairLength ?? profile.hairLength ?? "medium"
        let hair: String = switch (length, formal) {
        case ("long", true): "低马尾或低盘发，碎发收干净"
        case ("long", false): "松散低扎，留两缕碎发"
        case ("short", true): "鬓角收干净，哑光发蜡往后梳"
        case ("short", false): "发尾抓一点纹理，别抹太亮"
        default: formal ? "吹顺收到耳后，发尾别翘" : "自然吹干，侧分一点"
        }
        let undertone = profile.portraitInfo?.undertone ?? profile.skinTone ?? "neutral"
        let makeup: String
        if male {
            makeup = formal ? "保湿防晒，眉毛理顺，胡子修到同一长度" : "保湿加润唇膏，眉毛用眉刷顺一遍"
        } else {
            makeup = switch (undertone, formal) {
            case ("warm", true): "薄底妆，砖红豆沙唇，眼妆收住"
            case ("cool", true): "薄底妆，玫瑰豆沙唇，眉形修顺"
            case ("warm", false): "润色乳加杏色腮红，有色润唇"
            case ("cool", false): "润色乳加粉调腮红，莓果色唇膏薄涂"
            default: formal ? "薄底妆，裸粉唇，眉形修顺" : "只做底妆和润唇，眉毛理顺"
            }
        }
        let metal = undertone == "warm" ? "金色" : undertone == "cool" ? "银色" : "和包扣同色的"
        let busy = outfit.contains { $0.isAccent }
        let accessory = busy ? "\(metal)细链或小耳钉，配饰收到最少" : "\(metal)\(formal ? "手表加一条细链" : "耳环或戒指选一件有分量的")"
        let lucky = LuckyColor.of(date)
        let hex = ["驼色": "#B8946A", "雾蓝": "#8FA3B8", "奶白": "#EFE6D6", "酒红": "#6E2A33", "橄榄绿": "#6B6B3A",
                   "炭灰": "#4A4A4C", "松石绿": "#4E9A92"][lucky] ?? "#2F4A3F"
        return DailyStyle(hair: hair, makeup: makeup, accessory: accessory, luckyName: lucky, luckyHex: hex,
                          detail: "袜口或内搭露一截\(lucky)", byAI: false)
    }
}

/// "周五见客户" "周末去三亚" → occasion, place and day.
nonisolated enum TripPlanner {
    nonisolated struct Intent: Codable, Sendable {
        var occasion: String
        var place: String
        var dayOffset: Int
        var note: String
    }

    static func parse(_ text: String, today: Date = .now) async throws -> Intent {
        let f = DateFormatter()
        f.locale = Locale(identifier: "zh_CN")
        f.dateFormat = "yyyy年M月d日 EEEE"
        let prompt = """
        今天是\(f.string(from: today))。读者写了一句出门的目的：「\(text)」
        返回 JSON：
        - occasion：最接近的场合，只能是 通勤、见客户、商务正装、约会、聚会、婚礼 之一（见家长、面试归见客户；海边、旅行、户外、逛街归聚会）。
        - place：提到的城市或地点（如“三亚”“东京”“莫干山”）；没提到就返回空字符串。
        - dayOffset：距今天几天（明天 1，周五按最近的周五算，周末按最近的周六算，没说就 1），0–14。
        - note：一句提醒，不超过 20 字，针对这个目的的穿着要点（如“海边风大，带件薄外套”），不出现风格名称。
        """
        let schema: [String: Any] = [
            "type": "object", "additionalProperties": false, "required": ["occasion", "place", "dayOffset", "note"],
            "properties": [
                "occasion": ["type": "string", "enum": Occasion.allCases.map(\.rawValue)],
                "place": ["type": "string"], "dayOffset": ["type": "integer"], "note": ["type": "string"],
            ] as [String: Any],
        ]
        let json = try await AIClient.json(name: "trip", schema: schema, content: [AIClient.text(prompt)],
                                           actionId: UUID().uuidString, maxTokens: 300,
                                           model: AIConfig.fastModel, fallbacks: AIConfig.fastFallbacks)
        var intent = try JSONDecoder().decode(Intent.self, from: json)
        intent.dayOffset = min(14, max(0, intent.dayOffset))
        return intent
    }
}
