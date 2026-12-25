import Foundation

enum Slot: String { case top, bottom, outer, shoes, bag, acc }
enum ClothingStatus { case clean, dirty, washing, stored }
enum ColorTone { case warm, cool, neutral }
struct Item: Sendable {
    enum Accessory { case scarf, hat }
    var accKind: Accessory? = nil
    var decidedAccessory = false
    var source: String? = nil
    var unconfirmedAttributes: [String]?
    var formalityMayBeDefault: Bool? = nil
    var id: String; var name: String; var slot: Slot; var color: String; var colorName: String
    var tone: ColorTone; var isAccent: Bool; var style: [String]; var tags: [String]
    var formality: Int; var minTemp: Int; var maxTemp: Int; var owned: Bool; var img: String
    var fit: String? = nil; var fitFeedback: String? = nil; var styleName: String? = nil; var kind: String? = nil
    var fabric: String? = nil; var material: String? = nil; var materialFeel: String? = nil
    var structure: String? = nil; var thickness: String? = nil
    var inRecPool: Bool { owned && status == .clean }
    var warmth: Int? = nil; var color2: String? = nil; var seasons: String? = nil; var occasions: String? = nil
    var waistRise: String? = nil
    var legLength: String? = nil; var coatLength: String? = nil; var length: String? = nil
    var silhouette: String? = nil; var fitExtreme: String? = nil; var userDisliked: Bool? = nil
    var laundry: Bool? = nil; var inHamper: Bool? = nil; var stowed: Bool? = nil
    var isOnePiece: Bool { tags.contains("onepiece") }
    var status: ClothingStatus { stowed == true ? .stored : (laundry == true ? .washing : (inHamper == true ? .dirty : .clean)) }
    var materialText: String? { material ?? fabric }
}
enum Occasion: String { case commute = "通勤", casual = "休闲", interview = "面试", client = "见客户", business = "商务正装", date = "约会", party = "聚会", wedding = "婚礼" }
enum DayIntent: String { case sharp = "干练", relaxed = "松弛", gentle = "温柔", lively = "有精神", lowkey = "低调", bold = "出挑" }
enum ItemAttrs {
    static func isPants(_ i: Item) -> Bool {
        guard i.slot == .bottom, !i.isOnePiece else { return false }
        switch i.kind {
        case "skirt", "miniSkirt", "longSkirt", "shorts": return false
        case "jeans", "trousers", "casualPants", "sweatpants", "leggings": return true
        default: return !Stylist.isSkirt(i) && !isShorts(i)
        }
    }
    static func isShorts(_ i: Item) -> Bool { i.slot == .bottom && (i.tags.contains("shorts") || i.name.contains("短裤")) }
}
enum Stylist { static func isSkirt(_ i: Item) -> Bool { i.isOnePiece || i.name.contains("裙") } }
struct City {
    var forDate: String? = nil
    var coldest: Int { feelsLike }
    var warmest: Int { feelsLike }
    var sky: String; var feelsLike: Int; var humidity: Int?; var wind: Int; var isUnknown: Bool
    static let unknown = City(sky: "", feelsLike: 0, humidity: nil, wind: 0, isUnknown: true)
}
struct SixContext { var occasion: Occasion; var intent: DayIntent?; var height: Int?; var bust: Int?; var waist: Int?; var hips: Int?; var coldest: Int? }
struct AccContext { var sunny: Bool; var warmest: Int? }
struct FiveInput {
    var acc: AccContext? = nil
    var items: [Item]; var occasion: Occasion; var intent: DayIntent?; var city: City; var ctx: SixContext
    var anchors: [InspirationAnchor]; var dateKey: String; var excluding: Set<[String]> = []; var salt = 0; var recentOutfits: Set<[String]> = []
    var isMale = false; var styleGroup: String? = nil; var lockedItemId: String? = nil; var avoid: Set<String> = []
    var occasionText: String? = nil; var styleTrack: StyleTrack? = nil
    var wornPenalty: [String: Double] = [:]
    var commuteMode: String? = nil
}
struct Profile { var bodyPains: [String]? = nil; var preferredStyleTags: [StyleTagEvidence]? = nil }
struct StyleTagSet { var styles: [String]; var colors: [String]; var fits: [String] }
struct StyleTagEvidence { var tags: StyleTagSet }
struct StyleTrack { var kind: String = "weekend"; var styles: [String: Double]; var stylesBeforePrior: [String: Double]? = nil; var colorsBeforePrior: [String: Double]? = nil; var fitsBeforePrior: [String: Double]? = nil; var colors: [String: Double]; var materials: [String: Double] = [:]; var fits: [String: Double]
    // Match StyleProfileEngine.swift including the evidence threshold and tie order.
    static func top(_ d: [String: Double], _ n: Int) -> [String] {
        d.filter { $0.value >= 0.2 }.sorted { $0.value != $1.value ? $0.value > $1.value : $0.key < $1.key }.prefix(n).map(\.key)
    }
}
struct AnchorSlot { var slot: String; var type: String; var color: String; var fit: String }
struct InspirationAnchor {
    var id: String; var anchorHash: String? = nil; var gender: String? = nil; var category: String
    var scene: [String] = []; var bodyType: [String]? = nil; var designParams: [String: String]
    var slots: [AnchorSlot]; var tips: String
}

// The real app classifies accessories in AccessoryMount. Fixtures inject that decision.
enum Jewelry {
    static func isDecided(_ item: Item) -> Bool { item.decidedAccessory }
}
