import Foundation

nonisolated enum Slot: String, Codable, CaseIterable, Identifiable {
    case top, bottom, outer, shoes, bag, acc

    var id: String { rawValue }

    var label: String {
        switch self {
        case .top: "上装"
        case .bottom: "下装"
        case .outer: "外套"
        case .shoes: "鞋"
        case .bag: "包"
        case .acc: "配饰"
        }
    }

    var symbol: String {
        switch self {
        case .top: "tshirt"
        case .bottom: "rectangle.split.2x1"
        case .outer: "coat"
        case .shoes: "shoeprints.fill"
        case .bag: "handbag"
        case .acc: "sparkle"
        }
    }

    /// The five slots the "改一件" panel offers.
    static let swappable: [Slot] = [.top, .bottom, .outer, .shoes, .bag]
}

/// 配饰细分。存在 Item.tags 里，旧数据按名称推断，不需要迁移。
nonisolated enum AccKind: String, CaseIterable, Identifiable, Sendable {
    case scarf, belt, watch, hat, jewelry, glasses, tie

    var id: String { rawValue }

    var label: String {
        switch self {
        case .scarf: "围巾"
        case .belt: "皮带"
        case .watch: "手表"
        case .hat: "帽子"
        case .jewelry: "首饰"
        case .glasses: "眼镜"
        case .tie: "领带"
        }
    }

    var keywords: [String] {
        switch self {
        case .scarf: ["围巾", "披肩", "丝巾", "围脖"]
        case .belt: ["皮带", "腰带", "腰封"]
        case .watch: ["手表", "腕表", "表盘"]
        case .hat: ["帽"]
        case .jewelry: ["项链", "耳环", "耳钉", "戒指", "手链", "手镯", "胸针", "首饰", "吊坠"]
        case .glasses: ["眼镜", "墨镜"]
        case .tie: ["领带", "领结"]
        }
    }

    static func of(_ item: Item) -> AccKind? {
        guard item.slot == .acc else { return nil }
        if let tagged = allCases.first(where: { item.tags.contains($0.rawValue) }) { return tagged }
        return allCases.first { kind in kind.keywords.contains { item.name.contains($0) } }
    }
}

nonisolated enum ColorTone: String, Codable {
    case warm, cool, neutral
}

nonisolated struct Item: Codable, Identifiable, Hashable, Sendable {
    var id: String
    var name: String
    var slot: Slot
    var color: String          // hex
    var colorName: String      // 驼色、松石绿…
    var tone: ColorTone
    var isAccent: Bool         // saturated colour that should be the single highlight
    var style: [String]
    var tags: [String]         // white, sneakers, stiletto, shorts, hoodie, onepiece, short, long
    var formality: Int         // 1–5
    var minTemp: Int           // comfort range, ℃ (feels-like)
    var maxTemp: Int
    var owned: Bool
    var img: String            // asset name or "file:<name>"
    var source: String?
    var price: Int?
    // 2.0 — all optional so older saved wardrobes decode unchanged.
    var line: String?          // women / men / unisex
    var fit: String?           // slim / regular / loose
    var brand: String?
    var size: String?          // size the user owns or bought
    var fitFeedback: String?   // small / fit / large
    var link: String?
    var taste: ItemTaste?
    var sizeAdvice: SizeAdvice?
    // 3.0
    var styleName: String?     // 款式：双排扣、A 字、阔腿…
    var priceTier: String?     // 平价 / 中档 / 轻奢 / 奢侈
    // 4.0
    var flatImg: String?       // AI 展开铺平图 "file:<name>"
    var originalImg: String?   // 原始照片
    var fabric: String?
    var collar: String?
    var sleeve: String?
    var thickness: String?
    var seasons: String?
    var occasions: String?
    var addedDate: String?
    var backImg: String?       // 可选：用户补拍的背面
    // 6.0
    var warmth: Int?           // 1 很薄 … 5 很暖（识别给出，可改）
    // 7.1
    var color2: String?        // 辅色 #RRGGBB，色彩计算时主色 85%、辅色 15%
    // 7.7
    var kind: String?          // GarmentKind.rawValue：衣橱第二层细分（羽绒服、开衫、短袖…）
    // 9.0 — 六维评分需要的版型信息（空着时按名称推断，见 ItemAttrs）
    var waistRise: String?     // high / mid / low / none
    var legLength: String?     // cropped / full / stacked / floor
    var coatLength: String?    // short / hip / knee / long
    var structure: String?     // crisp / soft
    var sheen: String?         // matte / glossy
    var knit: String?          // chunky / fine
    var neckline: String?      // v / crew / turtle / collar / square / scoop
    var ripped: Bool?
    var laundry: Bool?         // 洗护中：不参与推荐
    var attrsChecked: Bool?    // 已用照片补过一次字段
    // 11（10.0 追加）：录入页全字段终审，全部可空，老衣服照旧推断
    var silhouette: String?    // straight / a / x / o / y
    var sleeveType: String?    // set / drop / puff / flutter / raglan
    var length: String?        // short / regular / midi / long / floor（上衣、裙、连衣裙）
    var materialFeel: String?  // crisp / drape / soft / heavy / light / glossy / matte
    var jewelrySub: String?    // chain_fine / chain_thick / pendant / ear_long / ear_stud / ear_hoop / ring_bold / ring_plain / bracelet / bangle / brooch
    var metal: String?         // gold / silver / rose / platinum / pearl / brass / gem
    var hatStyle: String?      // baseball / bucket / beret / beanie / wide
    var glassesStyle: String?  // thin / thick / round / square / sun
    var fitExtreme: String?    // tight / oversize（只影响试穿图）
    var dirt: Int?             // 脏污值 0–100
    var stowed: Bool?          // 换季收纳：不进推荐
    var templateAdded: Bool?   // 冷启动模板添加
    // 任务一：衣物新字段（可空，老衣橱照常解码）
    var material: String?      // 材质，如 棉 / 羊毛 / 真丝；空着时读 fabric
    var inHamper: Bool?        // 脏衣篓：穿过待洗，不进推荐
    // 任务四：开始洗护的时间（Unix 秒），满 48 小时提醒检查，确认干燥后可穿
    var washStartTime: Double?
    // 任务六：“今天不想穿”累计 3 次 → 不再推荐（详情页可恢复）
    var userDisliked: Bool?
    /// Only a user action establishes this restriction. Nil also covers older wardrobes.
    var underlayerOnly: Bool?
    var isUnderlayerOnly: Bool {
        get { underlayerOnly == true }
        set { underlayerOnly = newValue ? true : nil }
    }
    /// AI-recognized fields still awaiting user confirmation; optional for old wardrobe records.
    var unconfirmedAttributes: [String]?

    /// The picture to show: the flat lay once it is ready, else the cut-out.
    var shownImg: String { flatImg ?? img }

    var isOnePiece: Bool { tags.contains("onepiece") }
    var accKind: AccKind? { AccKind.of(self) }
    var isPlaceholderImage: Bool { img.hasPrefix("symbol:") }

    /// 品类：上装 top / 下装 bottom / 连衣裙 dress / 外套 outer / 鞋 shoes / 包 bag / 配饰 acc。
    var category: String { isOnePiece ? "dress" : slot.rawValue }

    /// 材质：用户或识别填的 material，没有就用原有的面料字段。
    var materialText: String? { material ?? fabric }

    /// 衣物状态，由已有的洗护、收纳字段和新的脏衣篓字段合成；写入时只改这几格。
    var status: ClothingStatus {
        get {
            if stowed == true { return .stored }
            if laundry == true { return .washing }
            if inHamper == true { return .dirty }
            return .clean
        }
        set {
            let old = status
            stowed = newValue == .stored ? true : nil
            laundry = newValue == .washing ? true : nil
            inHamper = newValue == .dirty ? true : nil
            if newValue != .washing { washStartTime = nil }
            // 送去洗或洗完回来才清零；「还能再穿」保留脏污值。
            if newValue == .washing || (newValue == .clean && old == .washing) { dirt = 0 }
        }
    }

    /// 洗护冷却：48 小时。
    static let washCooldown: TimeInterval = 48 * 3600

    /// 物理过滤：只有干净且已拥有的衣服能进推荐池（脏衣篓、洗护中、收纳一律拦截）。
    var inRecPool: Bool { owned && status == .clean && !isUnderlayerOnly }

    /// 洗护中还剩多少秒；不在洗护或没有开始时间时为 nil。
    func washRemaining(at now: Date = .now) -> TimeInterval? {
        guard status == .washing, let t = washStartTime else { return nil }
        return max(0, Self.washCooldown - (now.timeIntervalSince1970 - t))
    }
}

/// 衣物状态：干净 / 脏衣篓 / 洗护中 / 已收纳。
nonisolated enum ClothingStatus: String, Codable, CaseIterable, Sendable {
    case clean, dirty, washing, stored

    var label: String {
        switch self {
        case .clean: "干净"
        case .dirty: "脏衣篓"
        case .washing: "洗护中"
        case .stored: "已收纳"
        }
    }
}

nonisolated enum Occasion: String, Codable, CaseIterable, Identifiable, Sendable {
    case commute = "通勤"
    case casual = "休闲"
    case interview = "面试"
    case client = "见客户"
    case business = "商务正装"
    case date = "约会"
    case party = "聚会"
    case wedding = "婚礼"

    var id: String { rawValue }
}

/// 9.0 第 1 步：今天想给人的感觉。可以不选。
nonisolated enum DayIntent: String, Codable, CaseIterable, Identifiable, Sendable {
    case sharp = "干练"
    case relaxed = "松弛"
    case gentle = "温柔"
    case lively = "有精神"
    case lowkey = "低调"
    case bold = "出挑"

    var id: String { rawValue }

    var keywords: [String] {
        switch self {
        case .sharp: ["干练", "利落", "精干", "专业", "气场", "精英"]
        case .relaxed: ["松弛", "舒服", "随意", "放松", "慵懒", "自在", "舒适"]
        case .gentle: ["温柔", "柔和", "优雅", "淑女", "甜美", "温婉"]
        case .lively: ["有精神", "精神", "活力", "元气", "阳光", "气色"]
        case .lowkey: ["低调", "不显眼", "安静", "朴素", "简单点"]
        case .bold: ["出挑", "亮眼", "吸睛", "抢眼", "出彩", "个性", "惊艳"]
        }
    }

    /// 从安排文字里读出意图，读不出返回 nil。
    static func read(_ text: String?) -> DayIntent? {
        guard let t = text, !t.isEmpty else { return nil }
        return allCases.first { $0.keywords.contains(where: t.contains) }
    }
}

nonisolated struct OccasionRule: Sendable {
    let occasion: Occasion
    let formality: Int
    let taboos: [String]          // item tags to exclude
    let tabooLabels: [String]     // shown to the user
    let keywords: [String]
}

struct WearLog: Codable, Hashable {
    var date: String              // yyyy-MM-dd
    var itemIds: [String]
    var unchanged: Bool = false   // wore the recommendation without any swap
}

extension WearLog {
    // 老数据没有后来新增的字段时用默认值解码，不能整份状态跟着解不出来。
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        date = try c.decodeIfPresent(String.self, forKey: .date) ?? ""
        itemIds = try c.decodeIfPresent([String].self, forKey: .itemIds) ?? []
        unchanged = try c.decodeIfPresent(Bool.self, forKey: .unchanged) ?? false
    }
}

struct MakeupLook: Codable, Identifiable, Hashable {
    var id: String
    var name: String
    var img: String
    var steps: String
    var minutes: Int
    var lipColor: String
    var intensity: Int            // 0 bare … 3 bold
}

struct DayPlan: Codable, Hashable {
    var date: String
    var occasion: Occasion
    var occasionText: String?
    var baseItemIds: [String]
    var overrides: [String: String] = [:]   // Slot.rawValue -> itemId
    var makeupId: String?
    var worn: Bool = false
    /// Outfits marked "不是我的风格" that day (sorted ids, accessories excluded).
    var rejected: [[String]]?
    /// 3.0: a second outfit for a trip or purpose the user typed.
    var trip: TripPlan?
    /// 7.2: one piece the user especially wants to wear that day.
    var favoriteItemId: String?
    /// 7.6: the user chose one of the day's two outfits (the try-on image waits for this).
    var picked: Bool?
    /// 9.0: the intent the user tapped (wins over one read from the text).
    var intent: DayIntent?
    // 10.0: 穿搭固化。除非用户点按钮，否则这条记录不改写。
    var solid: Bool?
    var source: String?          // routine / tomorrow / swap / pick
    var lockedItemId: String?    // 明日方案里特别想穿的那件，两套必出且不可换
    var gapAdvice: String?       // 配饰缺件建议（生成时写死，读时不重算）
    var styleRelaxed: Bool?      // 明日方案放宽风格时为真
    var pack: AccPack?           // 配饰与细节卡（生成时写死）
    var genSets: [[String]]?     // 今天已生成过的整套（主件 id），再点生成时排除保证换新

    /// Tapped intent first, else one read from the day's text.
    var effectiveIntent: DayIntent? { intent ?? DayIntent.read(occasionText) }

    func itemIds(slots: [Slot]) -> [String] { baseItemIds }
}

extension DayPlan {
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        date = try c.decodeIfPresent(String.self, forKey: .date) ?? ""
        occasion = try c.decodeIfPresent(Occasion.self, forKey: .occasion) ?? .commute
        occasionText = try c.decodeIfPresent(String.self, forKey: .occasionText)
        baseItemIds = try c.decodeIfPresent([String].self, forKey: .baseItemIds) ?? []
        overrides = try c.decodeIfPresent([String: String].self, forKey: .overrides) ?? [:]
        makeupId = try c.decodeIfPresent(String.self, forKey: .makeupId)
        worn = try c.decodeIfPresent(Bool.self, forKey: .worn) ?? false
        rejected = try c.decodeIfPresent([[String]].self, forKey: .rejected)
        trip = try c.decodeIfPresent(TripPlan.self, forKey: .trip)
        favoriteItemId = try c.decodeIfPresent(String.self, forKey: .favoriteItemId)
        picked = try c.decodeIfPresent(Bool.self, forKey: .picked)
        intent = try? c.decodeIfPresent(DayIntent.self, forKey: .intent)
        solid = try c.decodeIfPresent(Bool.self, forKey: .solid)
        source = try c.decodeIfPresent(String.self, forKey: .source)
        lockedItemId = try c.decodeIfPresent(String.self, forKey: .lockedItemId)
        gapAdvice = try c.decodeIfPresent(String.self, forKey: .gapAdvice)
        styleRelaxed = try c.decodeIfPresent(Bool.self, forKey: .styleRelaxed)
        pack = try? c.decodeIfPresent(AccPack.self, forKey: .pack)
        genSets = try c.decodeIfPresent([[String]].self, forKey: .genSets)
    }
}

struct TripPlan: Codable, Hashable {
    var text: String
    var occasion: Occasion
    var place: String
    var weatherLine: String
    var itemIds: [String]
    var note: String
}

/// What the AI read from the user's own photos. Kept only on this phone, never shown as a judgement.
nonisolated struct PortraitInfo: Codable, Hashable, Sendable {
    var faceShape: String
    var hair: String
    var hairLength: String      // short / medium / long
    var body: String
    var undertone: String       // warm / cool / neutral
    var facialHair: String?     // 无胡须 / 短胡茬 / 有胡子（简短描述）
    /// Provenance for the AI-only free-text body observation; measured values remain in Profile.
    var bodySource: String? = nil       // ai / manual
    var bodyConfidence: Double? = nil   // 0...1
    var bodyUserConfirmed: Bool? = nil
    var bodyUpdatedAt: String? = nil
}

/// Tomorrow's finishing touches: always hair, makeup (or grooming) and accessories, plus a lucky colour and one small detail.
nonisolated struct DailyStyle: Codable, Hashable, Sendable {
    var hair: String
    var makeup: String
    var accessory: String
    var luckyName: String
    var luckyHex: String
    var detail: String
    var byAI: Bool = false
}

extension DailyStyle {
    nonisolated init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        hair = try c.decodeIfPresent(String.self, forKey: .hair) ?? ""
        makeup = try c.decodeIfPresent(String.self, forKey: .makeup) ?? ""
        accessory = try c.decodeIfPresent(String.self, forKey: .accessory) ?? ""
        luckyName = try c.decodeIfPresent(String.self, forKey: .luckyName) ?? ""
        luckyHex = try c.decodeIfPresent(String.self, forKey: .luckyHex) ?? ""
        detail = try c.decodeIfPresent(String.self, forKey: .detail) ?? ""
        byAI = try c.decodeIfPresent(Bool.self, forKey: .byAI) ?? false
    }
}

struct JournalEntry: Codable, Identifiable, Hashable {
    var id: String
    var date: String
    var img: String
    var toonImg: String?
    /// 任务五：图鉴里收藏的一天，计入风格画像
    var liked: Bool?
}

/// What the user noted about a past day.
struct DayNote: Codable, Hashable {
    var comfort: String?     // 舒服 / 一般 / 不舒服
    var place: String?
}

/// A day ahead the user planned for (“周六和朋友去郊外徒步”).
struct FuturePlan: Codable, Hashable, Identifiable {
    var id: String
    var date: String
    var text: String
    var occasion: Occasion
    var tag: String?
    var outfits: [[String]] = []
    var tryOns: [String?] = []
    var weatherLine: String?
    var chosen: Int?
    /// The day the outfits were last tuned to the forecast.
    var tunedOn: String?
    var goals: [DayIntent]?
    var lockedItemId: String?
}

extension FuturePlan {
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decodeIfPresent(String.self, forKey: .id) ?? ""
        date = try c.decodeIfPresent(String.self, forKey: .date) ?? ""
        text = try c.decodeIfPresent(String.self, forKey: .text) ?? ""
        occasion = try c.decodeIfPresent(Occasion.self, forKey: .occasion) ?? .commute
        tag = try c.decodeIfPresent(String.self, forKey: .tag)
        outfits = try c.decodeIfPresent([[String]].self, forKey: .outfits) ?? []
        tryOns = try c.decodeIfPresent([String?].self, forKey: .tryOns) ?? []
        weatherLine = try c.decodeIfPresent(String.self, forKey: .weatherLine)
        chosen = try c.decodeIfPresent(Int.self, forKey: .chosen)
        tunedOn = try c.decodeIfPresent(String.self, forKey: .tunedOn)
        goals = try c.decodeIfPresent([DayIntent].self, forKey: .goals)
        lockedItemId = try c.decodeIfPresent(String.self, forKey: .lockedItemId)
    }
}

struct MilestoneEntry: Codable, Hashable, Identifiable {
    var id: String
    var date: String
    var note: String?
}

/// A year's numbers, kept so earlier years stay readable.
struct YearRecap: Codable, Hashable {
    var year: Int
    var days: Int
    var items: Int
    var firstColors: [String]
    var colorHexes: [String]
    var topItemId: String?
    var topItemName: String?
    var topItemImg: String?
    var topItemCount: Int
    var milestones: [String]
}

struct Profile: Codable, Hashable {
    var portrait: String = ""
    var height: Int?
    var weight: Int?
    var bust: Int = 84          // 胸围（男女通用）
    var waist: Int = 66
    var hips: Int = 90
    var shoulder: Int?
    var neck: Int?
    var arm: Int?
    var inseam: Int?
    /// Keys the user measured themselves (bust, waist, hips, shoulder, neck, arm, inseam).
    var measured: Set<String> = []
    var topSize: String = "M"       // women's
    var bottomSize: String = "27"
    var shoeSize: String = "37"
    var wearsWomen: Bool = true
    var wearsMen: Bool = false
    var menTopSize: String = "L"
    var menBottomSize: String = "31"
    var menShoeSize: String = "42"
    var reminderOn: Bool = false
    /// Finishing touches the user wants advice on: makeup, hair, beard, acc.
    var finishing: Set<String> = []
    var hairLength: String?     // short / medium / long
    var hairTexture: String?    // straight / wavy / curly
    var skinTone: String?       // warm / cool / unsure
    var glasses: Bool?
    // 3.0
    var gender: String?            // female / male / other
    var bodyPhotos: [String] = []  // full-body photo first, then 2–5 everyday photos
    var portraitInfo: PortraitInfo?
    var portraitVersion: Int = 0
    // 4.0: two portraits drawn from the photos (light retouch only).
    var portraitFace: String?
    var portraitBody: String?
    var portraitDate: String?
    /// 7.2: a hairstyle / grooming the user accepted from a suggestion, shown in later try-ons.
    var styleChoice: String?
    // 11
    var faceShapeManual: String?   // 圆脸 / 方脸 / 长脸 / 瓜子脸 / 菱形脸 / 鹅蛋脸
    var bodyPains: [String]?       // petite / legs / shoulders / belly / pear / apple
    /// 任务五：建档穿搭照读出的风格标签（带日期和场景，用于双轨画像）
    var preferredStyleTags: [StyleTagEvidence]?
    /// 任务七：肚脐量到脚底（cm），选填
    var legLengthCm: Int?
    /// 任务七：肩膀外侧量到手腕骨（cm），选填
    var armLengthCm: Int?
    /// Provenance for the free-text AI body observation; numeric measurements stay authoritative in Profile.
    var bodyDescription: String? = nil
    var bodyDescriptionSource: String? = nil       // ai / manual
    var bodyDescriptionConfidence: Double? = nil   // 0...1
    var bodyDescriptionConfirmed: Bool? = nil
    var bodyDescriptionUpdatedAt: String? = nil
    var measurementsUpdatedAt: String? = nil
    /// Per-field provenance; legacy confirmed fields are inferred as selfMeasured during resolution.
    var bodyEvidence: [String: BodyFieldEvidence] = [:]

    init() {}

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let d = Profile()
        portrait = try c.decodeIfPresent(String.self, forKey: .portrait) ?? d.portrait
        height = try c.decodeIfPresent(Int.self, forKey: .height)
        weight = try c.decodeIfPresent(Int.self, forKey: .weight)
        bust = try c.decodeIfPresent(Int.self, forKey: .bust) ?? d.bust
        waist = try c.decodeIfPresent(Int.self, forKey: .waist) ?? d.waist
        hips = try c.decodeIfPresent(Int.self, forKey: .hips) ?? d.hips
        shoulder = try c.decodeIfPresent(Int.self, forKey: .shoulder)
        neck = try c.decodeIfPresent(Int.self, forKey: .neck)
        arm = try c.decodeIfPresent(Int.self, forKey: .arm)
        inseam = try c.decodeIfPresent(Int.self, forKey: .inseam)
        // Legacy records without explicit provenance are only considered measured when
        // all three numeric fields were actually present in the stored payload.
        if let stored = try c.decodeIfPresent(Set<String>.self, forKey: .measured) {
            measured = stored
        } else {
            // Legacy default values (84/66/90) were serialized too. Recover only fields whose
            // stored values differ from the historical defaults; never infer all three from one edit.
            var recovered = Set<String>()
            if c.contains(.bust), (try c.decodeIfPresent(Int.self, forKey: .bust) ?? 84) != 84 { recovered.insert("bust") }
            if c.contains(.waist), (try c.decodeIfPresent(Int.self, forKey: .waist) ?? 66) != 66 { recovered.insert("waist") }
            if c.contains(.hips), (try c.decodeIfPresent(Int.self, forKey: .hips) ?? 90) != 90 { recovered.insert("hips") }
            measured = recovered
        }
        topSize = try c.decodeIfPresent(String.self, forKey: .topSize) ?? d.topSize
        bottomSize = try c.decodeIfPresent(String.self, forKey: .bottomSize) ?? d.bottomSize
        shoeSize = try c.decodeIfPresent(String.self, forKey: .shoeSize) ?? d.shoeSize
        wearsWomen = try c.decodeIfPresent(Bool.self, forKey: .wearsWomen) ?? true
        wearsMen = try c.decodeIfPresent(Bool.self, forKey: .wearsMen) ?? false
        menTopSize = try c.decodeIfPresent(String.self, forKey: .menTopSize) ?? d.menTopSize
        menBottomSize = try c.decodeIfPresent(String.self, forKey: .menBottomSize) ?? d.menBottomSize
        menShoeSize = try c.decodeIfPresent(String.self, forKey: .menShoeSize) ?? d.menShoeSize
        reminderOn = try c.decodeIfPresent(Bool.self, forKey: .reminderOn) ?? false
        // 1.0 always showed makeup, so keep it for existing users.
        finishing = try c.decodeIfPresent(Set<String>.self, forKey: .finishing) ?? ["makeup"]
        hairLength = try c.decodeIfPresent(String.self, forKey: .hairLength)
        hairTexture = try c.decodeIfPresent(String.self, forKey: .hairTexture)
        skinTone = try c.decodeIfPresent(String.self, forKey: .skinTone)
        glasses = try c.decodeIfPresent(Bool.self, forKey: .glasses)
        gender = try c.decodeIfPresent(String.self, forKey: .gender)
        bodyPhotos = try c.decodeIfPresent([String].self, forKey: .bodyPhotos) ?? []
        portraitInfo = try c.decodeIfPresent(PortraitInfo.self, forKey: .portraitInfo)
        portraitVersion = try c.decodeIfPresent(Int.self, forKey: .portraitVersion) ?? 0
        portraitFace = try c.decodeIfPresent(String.self, forKey: .portraitFace)
        portraitBody = try c.decodeIfPresent(String.self, forKey: .portraitBody)
        portraitDate = try c.decodeIfPresent(String.self, forKey: .portraitDate)
        styleChoice = try c.decodeIfPresent(String.self, forKey: .styleChoice)
        faceShapeManual = try c.decodeIfPresent(String.self, forKey: .faceShapeManual)
        bodyPains = try c.decodeIfPresent([String].self, forKey: .bodyPains)
        preferredStyleTags = try c.decodeIfPresent([StyleTagEvidence].self, forKey: .preferredStyleTags)
        legLengthCm = try c.decodeIfPresent(Int.self, forKey: .legLengthCm)
        armLengthCm = try c.decodeIfPresent(Int.self, forKey: .armLengthCm)
        bodyDescription = try c.decodeIfPresent(String.self, forKey: .bodyDescription)
        bodyDescriptionSource = try c.decodeIfPresent(String.self, forKey: .bodyDescriptionSource)
        bodyDescriptionConfidence = try c.decodeIfPresent(Double.self, forKey: .bodyDescriptionConfidence)
        bodyDescriptionConfirmed = try c.decodeIfPresent(Bool.self, forKey: .bodyDescriptionConfirmed)
        bodyDescriptionUpdatedAt = try c.decodeIfPresent(String.self, forKey: .bodyDescriptionUpdatedAt)
        measurementsUpdatedAt = try c.decodeIfPresent(String.self, forKey: .measurementsUpdatedAt)
        bodyEvidence = try c.decodeIfPresent([String: BodyFieldEvidence].self, forKey: .bodyEvidence) ?? [:]
        if portrait.hasPrefix("makeup_") { portrait = "" }
    }
}

nonisolated struct City: Codable, Hashable, Identifiable, Sendable {
    var id: String { name + district }
    var name: String
    var district: String
    var low: Int
    var high: Int
    var sky: String
    var wind: Int
    var lat: Double? = nil
    var lon: Double? = nil
    /// The day this forecast is for (yyyy-MM-dd); nil for sample cities.
    var forDate: String? = nil
    /// Feels-like range over 7:00–21:00 (wind and humidity included).
    var feelsLow: Int? = nil
    var feelsHigh: Int? = nil
    /// Right now; only on today's forecast.
    var nowTemp: Int? = nil
    var nowFeels: Int? = nil
    var nowSky: String? = nil
    /// 白天平均相对湿度 %
    var humidity: Int? = nil

    /// The temperature to dress for: leans to the coldest part of the day,
    /// because a layer can come off but cannot be added.
    var feelsLike: Int {
        guard let lo = feelsLow, let hi = feelsHigh else { return (low * 2 + high) / 3 }
        return Int((Double(lo) * 0.65 + Double(hi) * 0.35).rounded())
    }
    /// Coldest moment out of the house.
    var coldest: Int { feelsLow ?? low }
    /// Warmest moment out of the house.
    var warmest: Int { feelsHigh ?? high }
    /// Midday average, used for the layers worn indoors (top, bottom).
    var daytime: Int { (coldest + warmest) / 2 }
    var label: String { district.isEmpty ? name : "\(name) · \(district)" }
    /// No location yet: weather unknown.
    var isUnknown: Bool { sky.isEmpty }
    static let unknown = City(name: "未定位", district: "", low: 12, high: 20, sky: "", wind: 0)
    var weatherLine: String { "\(low)–\(high)℃ \(sky) · 风 \(wind) 级" }
}

/// 只撤回当天可核对的穿着信号，不从旧日志倒推偏好。
struct WearTasteUndo: Codable {
    let log: WearLog
    var withoutWear: TasteProfile
    let priorFeedback: StyleEvidenceSource?
    let recordedFeedback: Bool
}

struct AppState: Codable {
    var packingTrips: [PackingTrip] = []
    var onboarded = false
    var items: [Item] = []
    var logs: [WearLog] = []
    var plans: [String: DayPlan] = [:]
    var journal: [JournalEntry] = []
    var profile = Profile()
    var cityIndex = 0
    /// nil: never asked. true: may send garment photos to the AI for recognition.
    var aiConsent: Bool?

    // 2.0
    /// Taste coordinates, computed and kept only on this phone.
    var taste = TasteProfile()
    var wearTasteUndo: WearTasteUndo?
    var firstUse: String?
    /// Learn taste from what the user does. Off = rules only, nothing learned.
    var personalization = true
    /// nil: never asked. true: may send a text description of the wardrobe to the AI to pick the final outfit.
    var curatorConsent: Bool?
    /// nil: never asked. true: may send outfit photos to the AI to read the clothes (never the face).
    var photoConsent: Bool?
    /// nil: never asked. true: may send journal photos to the AI for outfit notes (never the face).
    var journalConsent: Bool?
    /// "只按我的风格，不要引导"
    var noGuidance = false
    var rejections: [Rejection] = []
    var guidanceLog: [GuidanceEvent] = []
    var curations: [String: Curation] = [:]
    /// 7.6: the day's two outfits to choose from, keyed like curations.
    var choiceSets: [String: [Curation]] = [:]
    /// 7.6: garment slots checked against the slot rules (cardigans are always outerwear).
    var slotRulesVersion = 0
    var sizeRecords: [SizeRecord] = []

    // 3.0
    /// nil: never asked. true: may send the user's own photos to the AI for the portrait and try-on images.
    var portraitConsent: Bool?
    /// Try-on cache: outfit key -> "file:<name>".
    var tryOns: [String: String] = [:]
    var liveCity: City?
    /// The user picked a city by hand (location denied or overridden).
    var manualCity = false
    var trends: [String] = []
    var trendsDate: String?
    /// Weekly outfit formulas from editors and outfit bloggers.
    var inspirations: [String] = []
    var inspirationsDate: String?
    var dailyStyles: [String: DailyStyle] = [:]
    /// A portrait change the AI noticed in a journal photo, waiting for the user's yes.
    var pendingPortrait: PortraitInfo?
    var pendingPortraitPhoto: String?
    /// Journal entry that produced the pending portrait-change suggestion; prevents stale acceptance after photo replacement.
    var pendingPortraitJournalEntryId: String?

    // 4.0
    var forecast: [City] = []
    var futurePlans: [FuturePlan] = []
    var dayNotes: [String: DayNote] = [:]
    var milestones: [MilestoneEntry] = []
    /// date -> tip id shown that day
    var tipsSeen: [String: String] = [:]
    var recaps: [Int: YearRecap] = [:]
    /// 360° images: outfit key -> refs by angle index (nil until drawn)
    var spins: [String: [String]] = [:]
    /// Makeup / hair close-ups: key -> ref
    var closeups: [String: String] = [:]
    /// Milestones reached but not yet shown.
    var pendingMilestone: String?

    // 7.9
    /// User-deleted inferred DNA lines. Persisted so later photo reads cannot silently restore them.
    var removedStyleDNALines: [String] = []
    /// Explicit user-confirmed hard boundaries; never inferred from photos.
    var userStyleBoundaries: [String] = []
    /// The user's own way of dressing, read from their photos. Only on this phone.
    var styleDNA: StyleDNA?
    /// Outfits the user likes (screenshots welcome): refs.
    var likePhotos: [String]?
    /// 0…1: how far the "one small step" look may go; learnt from picks.
    var stretch: Double?
    /// The style families the weekly inspiration was searched for.
    var inspirationsFocus: String?

    // 8.0
    var v8: V8State?
    // 10.0 明日模式三栏的选择（只记偏好，不触发重跑）
    var tomorrowPurpose: String?
    var tomorrowStyle: String?
    var tomorrowLockedId: String?
    var writeLog: [String] = []
    var v11: V11State?
    // 12-13 出行因素（nil = 不限）
    var commuteMode: String?
    var commuteLength: String?
    var outdoorTime: String?

    init() {}

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        packingTrips = (try? c.decode([PackingTrip].self, forKey: .packingTrips)) ?? []
        onboarded = try c.decodeIfPresent(Bool.self, forKey: .onboarded) ?? false
        items = try c.decodeIfPresent([Item].self, forKey: .items) ?? []
        logs = try c.decodeIfPresent([WearLog].self, forKey: .logs) ?? []
        plans = try c.decodeIfPresent([String: DayPlan].self, forKey: .plans) ?? [:]
        journal = try c.decodeIfPresent([JournalEntry].self, forKey: .journal) ?? []
        profile = try c.decodeIfPresent(Profile.self, forKey: .profile) ?? Profile()
        cityIndex = try c.decodeIfPresent(Int.self, forKey: .cityIndex) ?? 0
        aiConsent = try c.decodeIfPresent(Bool.self, forKey: .aiConsent)
        taste = try c.decodeIfPresent(TasteProfile.self, forKey: .taste) ?? TasteProfile()
        wearTasteUndo = try c.decodeIfPresent(WearTasteUndo.self, forKey: .wearTasteUndo)
        firstUse = try c.decodeIfPresent(String.self, forKey: .firstUse)
        personalization = try c.decodeIfPresent(Bool.self, forKey: .personalization) ?? true
        curatorConsent = try c.decodeIfPresent(Bool.self, forKey: .curatorConsent)
        photoConsent = try c.decodeIfPresent(Bool.self, forKey: .photoConsent)
        journalConsent = try c.decodeIfPresent(Bool.self, forKey: .journalConsent)
        noGuidance = try c.decodeIfPresent(Bool.self, forKey: .noGuidance) ?? false
        rejections = try c.decodeIfPresent([Rejection].self, forKey: .rejections) ?? []
        guidanceLog = try c.decodeIfPresent([GuidanceEvent].self, forKey: .guidanceLog) ?? []
        curations = try c.decodeIfPresent([String: Curation].self, forKey: .curations) ?? [:]
        choiceSets = try c.decodeIfPresent([String: [Curation]].self, forKey: .choiceSets) ?? [:]
        slotRulesVersion = try c.decodeIfPresent(Int.self, forKey: .slotRulesVersion) ?? 0
        sizeRecords = try c.decodeIfPresent([SizeRecord].self, forKey: .sizeRecords) ?? []
        portraitConsent = try c.decodeIfPresent(Bool.self, forKey: .portraitConsent)
        tryOns = try c.decodeIfPresent([String: String].self, forKey: .tryOns) ?? [:]
        liveCity = try c.decodeIfPresent(City.self, forKey: .liveCity)
        manualCity = try c.decodeIfPresent(Bool.self, forKey: .manualCity) ?? false
        trends = try c.decodeIfPresent([String].self, forKey: .trends) ?? []
        trendsDate = try c.decodeIfPresent(String.self, forKey: .trendsDate)
        inspirations = try c.decodeIfPresent([String].self, forKey: .inspirations) ?? []
        inspirationsDate = try c.decodeIfPresent(String.self, forKey: .inspirationsDate)
        dailyStyles = try c.decodeIfPresent([String: DailyStyle].self, forKey: .dailyStyles) ?? [:]
        pendingPortrait = try c.decodeIfPresent(PortraitInfo.self, forKey: .pendingPortrait)
        pendingPortraitPhoto = try c.decodeIfPresent(String.self, forKey: .pendingPortraitPhoto)
        pendingPortraitJournalEntryId = try c.decodeIfPresent(String.self, forKey: .pendingPortraitJournalEntryId)
        forecast = try c.decodeIfPresent([City].self, forKey: .forecast) ?? []
        futurePlans = try c.decodeIfPresent([FuturePlan].self, forKey: .futurePlans) ?? []
        dayNotes = try c.decodeIfPresent([String: DayNote].self, forKey: .dayNotes) ?? [:]
        milestones = try c.decodeIfPresent([MilestoneEntry].self, forKey: .milestones) ?? []
        tipsSeen = try c.decodeIfPresent([String: String].self, forKey: .tipsSeen) ?? [:]
        recaps = try c.decodeIfPresent([Int: YearRecap].self, forKey: .recaps) ?? [:]
        spins = try c.decodeIfPresent([String: [String]].self, forKey: .spins) ?? [:]
        closeups = try c.decodeIfPresent([String: String].self, forKey: .closeups) ?? [:]
        pendingMilestone = try c.decodeIfPresent(String.self, forKey: .pendingMilestone)
        styleDNA = try? c.decodeIfPresent(StyleDNA.self, forKey: .styleDNA)
        removedStyleDNALines = try c.decodeIfPresent([String].self, forKey: .removedStyleDNALines) ?? []
        userStyleBoundaries = try c.decodeIfPresent([String].self, forKey: .userStyleBoundaries) ?? []
        likePhotos = try c.decodeIfPresent([String].self, forKey: .likePhotos)
        stretch = try c.decodeIfPresent(Double.self, forKey: .stretch)
        inspirationsFocus = try c.decodeIfPresent(String.self, forKey: .inspirationsFocus)
        v8 = try? c.decodeIfPresent(V8State.self, forKey: .v8)
        tomorrowPurpose = try c.decodeIfPresent(String.self, forKey: .tomorrowPurpose)
        tomorrowStyle = try c.decodeIfPresent(String.self, forKey: .tomorrowStyle)
        tomorrowLockedId = try c.decodeIfPresent(String.self, forKey: .tomorrowLockedId)
        writeLog = try c.decodeIfPresent([String].self, forKey: .writeLog) ?? []
        v11 = try? c.decodeIfPresent(V11State.self, forKey: .v11)
        commuteMode = try c.decodeIfPresent(String.self, forKey: .commuteMode)
        commuteLength = try c.decodeIfPresent(String.self, forKey: .commuteLength)
        outdoorTime = try c.decodeIfPresent(String.self, forKey: .outdoorTime)
        // Sample cities are gone: a hand-picked city no longer applies.
        manualCity = false
    }
}
