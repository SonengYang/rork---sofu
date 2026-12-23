import Foundation

enum Slot: String { case top, bottom, outer, shoes, bag, acc }
enum ClothingStatus { case clean, dirty, washing, stored }
enum ColorTone: String { case warm, cool, neutral }
struct Item: Sendable {
    var id: String; var name: String; var slot: Slot; var color: String; var colorName: String
    var source: String? = nil; var line: String? = nil
    var tone: ColorTone; var isAccent: Bool; var style: [String]; var tags: [String]
    var formality: Int; var minTemp: Int; var maxTemp: Int; var owned: Bool; var img: String
    var fit: String? = nil; var fitFeedback: String? = nil; var styleName: String? = nil; var kind: String? = nil
    var fabric: String? = nil; var material: String? = nil; var materialFeel: String? = nil
    var collar: String? = nil; var sleeve: String? = nil; var sleeveType: String? = nil; var neckline: String? = nil
    var thickness: String? = nil; var waistRise: String? = nil; var structure: String? = nil; var sheen: String? = nil
    var knit: String? = nil; var ripped: Bool? = nil; var jewelrySub: String? = nil; var metal: String? = nil
    var hatStyle: String? = nil; var glassesStyle: String? = nil
    var warmth: Int? = nil; var color2: String? = nil; var seasons: String? = nil; var occasions: String? = nil; var taste: ItemTaste? = nil
    var legLength: String? = nil; var coatLength: String? = nil; var length: String? = nil
    var silhouette: String? = nil; var fitExtreme: String? = nil; var userDisliked: Bool? = nil; var unconfirmedAttributes: [String]? = nil
    var laundry: Bool? = nil; var inHamper: Bool? = nil; var stowed: Bool? = nil
    var isOnePiece: Bool { tags.contains("onepiece") }
    var status: ClothingStatus {
        get { stowed == true ? .stored : (laundry == true ? .washing : (inHamper == true ? .dirty : .clean)) }
        set {
            stowed = newValue == .stored ? true : nil
            laundry = newValue == .washing ? true : nil
            inHamper = newValue == .dirty ? true : nil
        }
    }
    var materialText: String? { material ?? fabric }
}
enum Occasion: String { case commute = "通勤", casual = "休闲", interview = "面试", client = "见客户", business = "商务正装", date = "约会", party = "聚会", wedding = "婚礼" }
enum DayIntent: String { case sharp = "干练", relaxed = "松弛", gentle = "温柔", lively = "有精神", lowkey = "低调", bold = "出挑" }
struct City {
    var sky: String; var feelsLike: Int; var humidity: Int?; var wind: Int; var isUnknown: Bool
    static let unknown = City(sky: "", feelsLike: 0, humidity: nil, wind: 0, isUnknown: true)
}
struct SixContext { var occasion: Occasion; var intent: DayIntent?; var height: Int?; var bust: Int?; var waist: Int?; var hips: Int?; var coldest: Int? }
struct FiveInput {
    var items: [Item]; var occasion: Occasion; var intent: DayIntent?; var city: City; var ctx: SixContext
    var anchors: [InspirationAnchor]; var dateKey: String; var excluding: Set<[String]> = []; var recentOutfits: Set<[String]> = []
    var isMale = false; var styleGroup: String? = nil; var lockedItemId: String? = nil; var avoid: Set<String> = []
    var occasionText: String? = nil; var styleTrack: StyleTrack? = nil
}
struct Profile {
    var bodyPains: [String]? = nil; var preferredStyleTags: [StyleTagEvidence]? = nil
    var height: Int? = nil; var legLengthCm: Int? = nil; var armLengthCm: Int? = nil
    var shoulder: Int? = nil; var hips: Int = 90; var measured: Set<String> = []; var gender: String? = nil
}
struct StyleTagSet { var styles: [String]; var colors: [String]; var fits: [String]; var materials: [String] = [] }
struct StyleTagEvidence { var tags: StyleTagSet }
struct StyleTrack {
    var kind: String = "workday"
    var styles: [String: Double]; var colors: [String: Double]; var fits: [String: Double]
    var materials: [String: Double] = [:]
    static func top(_ values: [String: Double], _ count: Int) -> [String] {
        values.filter { $0.value >= 0.2 && $0.value.isFinite }
            .sorted { $0.value != $1.value ? $0.value > $1.value : $0.key < $1.key }
            .prefix(count).map(\.key)
    }
}
struct StyleTracks {
    var workday: StyleTrack
    var weekend: StyleTrack
    func track(for dateKey: String) -> StyleTrack {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.timeZone = TimeZone(secondsFromGMT: 0)
        formatter.dateFormat = "yyyy-MM-dd"
        guard let date = formatter.date(from: dateKey) else { return workday }
        let weekday = Calendar(identifier: .gregorian).component(.weekday, from: date)
        return weekday == 1 || weekday == 7 ? weekend : workday
    }
}
struct ItemTaste: Codable, Sendable, Hashable {
    var silhouette: Double
    var formality: Double
    var ornament: Double
    var energy: Double
    var color: String
    var texture: String
    var culture: String
    var era: String
}
struct TasteProfile: Codable, Sendable, Hashable {
    var scalars: [String: Double] = [:]
    var cats: [String: [String: Double]] = [:]
    var signals: Double = 0
}
struct FamilyWeight: Codable, Sendable, Hashable { var id: String; var weight: Double }
struct StyleEvidenceSource: Codable, Sendable, Hashable {
    var kind: String; var count: Int; var updated: String
}
struct StyleDNA: Codable, Sendable, Hashable {
    var summary: [String]; var signatures: [String]; var keep: [String]; var never: [String]
    var likedDirections: [String]? = nil
    var palette: [String]; var families: [FamilyWeight]; var growth: [String]; var updated: String; var sources: Int?
    var sourceBreakdown: [StyleEvidenceSource]? = nil
}
struct BodyProportion { var legMeasured = false; var legStatus = "standard"; var legRatio: Double? = nil; var armMeasured = false; var armStatus = "standard"; var shape: String? = nil }
enum ProportionCalculator {
    static func from(_ p: Profile) -> BodyProportion {
        var result = BodyProportion()
        if let h = p.height, h > 0, let leg = p.legLengthCm, leg > 0 {
            let ratio = Double(leg) / Double(h)
            if (0.45...0.72).contains(ratio) { result.legMeasured = true; result.legRatio = ratio; result.legStatus = ratio < 0.58 ? "short" : (ratio > 0.62 ? "long" : "standard") }
        }
        if let h = p.height, h > 0, let arm = p.armLengthCm, arm > 0 {
            let ratio = Double(arm) / Double(h)
            if (0.24...0.42).contains(ratio) { result.armMeasured = true; result.armStatus = ratio < 0.31 ? "short" : (ratio > 0.35 ? "long" : "standard") }
        }
        if ["bust", "waist", "hips"].allSatisfy(p.measured.contains) { result.shape = "measured" }
        return result
    }
}
struct AnchorSlot { var slot: String; var type: String; var color: String; var fit: String }
struct InspirationAnchor {
    var id: String; var anchorHash: String? = nil; var gender: String? = nil; var category: String
    var scene: [String] = []; var bodyType: [String]? = nil; var designParams: [String: String]
    var slots: [AnchorSlot]; var tips: String
}
