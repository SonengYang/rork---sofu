import Foundation

enum Occasion: String, Codable { case commute, casual }
struct TripPlan: Codable, Hashable { var text: String }
extension Data { func jpeg(maxEdge: CGFloat, quality: Double) -> Data { self } }
enum Layering {
    // TRY_ON_ROLE
    // WEAR_ORDER
}
enum Copywriter {
    static func suggestedLook(for occasion: Occasion) -> String? { nil }
    struct Text { let why = "fresh" }
    static func reason(outfit: [Item], occasion: Occasion, city: Int, lucky: Int) -> Text { Text() }
}
enum FinishingAdvisor {
    static func rules(outfit: [Item], occasion: Occasion, profile: Profile, look: Int) -> [String] { [] }
}
typealias AccPack = String
enum Slot: String { case top, bottom, shoes, bag, acc, outer }
extension Slot { var label: String { rawValue } }

enum ClothingStatus { case clean, dirty, washing, stored }
enum BrandNames { static func canonical(_ value: String?, known: [String]) -> String? { value } }
struct Item: Hashable {
    var flatImg: String?, kind: String?, fabric: String?, collar: String?, sleeve: String?
    enum Tone { case warm, neutral, cool }
    var tone = Tone.neutral, taste: ItemTaste?
    var tags = [String]()
    var isPlaceholderImage: Bool { img.hasPrefix("symbol:") }
    var name = "单品", color = "#ffffff", colorName = "白色", img = ""
    var color2: String?, brand: String?, styleName: String?, material: String?, materialFeel: String?, thickness: String?
    var materialText: String? { material ?? fabric }
    var silhouette: String?, fit: String?, fitExtreme: String?, fitFeedback: String?
    var length: String?, legLength: String?, coatLength: String?, waistRise: String?
    var seasons: String?, occasions: String?, warmth: Int?
    var isAccent = false, owned = true, style: [String] = []
    var source: String? = nil
    var unconfirmedAttributes: [String]?
    var formalityMayBeDefault: Bool? = nil
    var formality = 3, minTemp = 10, maxTemp = 26
    var status = ClothingStatus.clean
    let id: String
    let slot: Slot
    // REC_POOL
    var isOnePiece = false
    var userDisliked: Bool?
}
typealias FinishingTip = String

enum StyleDNAReader { static let defaultStretch = 0.5 }
// MODELS
typealias SofuStore = Store
typealias AppState = State
// This probe only uses recorded materials, never the legacy inference path.
enum ItemAttrs {
    static func text(_ item: Item) -> String { item.name }
    static func structure(_ item: Item, _ text: String) -> String { fatalError() }
}


struct Stylist {
    // SIGNATURE
    // SKIRT
    let itemIds = ["recomputed"]
    func recommend(_ occasion: Occasion, excluding: [[String]]) -> Self { self }
}
struct JournalEntry { let date: String; var liked: Bool? }
struct State {
    var portraitConsent: Bool? = true
    var writeLog: [String] = []
    var slotRulesVersion = 0
    var liveCity: City?
    var forecast: [City] = []
    var futurePlans: [FuturePlan] = []
    var journal: [JournalEntry] = []
    var profile: Profile = { var p = Profile(); p.bodyPhotos = ["fixture"]; return p }()
    var commuteMode: String?, commuteLength: String?, outdoorTime: String?
    var personalization = true, noGuidance = false
    var tomorrowPurpose: String?
    var tomorrowLockedId: String?
    var tomorrowStyle: String?
    var taste = TasteProfile()
    var wearTasteUndo: WearTasteUndo?
    var styleDNA: String?
    var stretch: Double?
    var plans: [String:DayPlan] = [:]
    var curations: [String:Curation] = [:]
    var choiceSets: [String:[Curation]] = [:]
    var tryOns: [String:String] = [:]
    var logs: [WearLog] = []
    var items = [Item(id: "shirt", slot: .top), Item(id: "pants", slot: .bottom), Item(id: "shoe", slot: .shoes)]
}
// Spy on the legacy scoring boundary without inventing a numeric result.
typealias SixResult = [String]
enum SixScore {
    static func score(_ items: [Item], _ context: Occasion) -> SixResult { items.map(\.id) }
}
final class Store {
    var chainOccasion: Occasion?
    static var tryOnDirectory: URL { FileManager.default.temporaryDirectory }
    private var derived: [String: Any] = [:]
    func sixContext(occasion: Occasion, intent: DayIntent?) -> Occasion { occasion }
    var owned: [Item] { state.items.filter(\.owned) }
    var needsColdStart: Bool { ColdStart.needed(owned) } // Onboarded fixture.
    var offersPlannerInHeader: Bool {
        guard let plan else { return false }
        let store = self
        let items = store.items()
        // HOME_ROUTE
    }
    var offersDailyInput: Bool {
        let store = self
        let items = store.items()
        // HOME_INPUT
            return true
        }
        return false
    }
    func homePanel(_ plan: DayPlan) -> SixResult? {
        let store = self
        let items = store.items(plan)
        // HOME_SCORE
            return score
        }
        return nil
    }
    func ensurePlan() {} // Fixture already has a plan.
    let stylist = Stylist()
    var curateFailed = Set<String>()
    func noteRedo(_ key: String) {}
    func decorated(_ items: [Item], plan: DayPlan) -> ([Item], AccPack?) { (items, nil) }
    // READY
    // Stand in for UIKit/ImageIO: only the fixture token represents a decodable file.
    static func loadImage(_ ref: String, maxEdge: CGFloat) -> Data? {
        if ref.hasPrefix("coat-") { return Data(ref.utf8) }
        if !ref.hasPrefix("file:") { return ref == "fixture" ? Data([1]) : nil }
        let bytes = try? Data(contentsOf: tryOnDirectory.appending(path: String(ref.dropFirst(5))))
        return bytes == Data([1]) ? bytes : nil
    }
    var previewCalls = 0
    var previewImage: String?
    var duringPreview: (@MainActor () -> Void)?
    @MainActor func generateTryOn(items: [Item], key: String, occasion: Occasion, preview: @MainActor (String) -> Void) async {
        previewCalls += 1
        duringPreview?()
        if let previewImage { preview(previewImage) }
    }
    func clearV8Learning() {}
    var state = State() { didSet { derived.removeAll(keepingCapacity: true) } }
    var instant = ISO8601DateFormatter().date(from: "2026-12-18T19:59:00+08:00")!
    var todayKey: String { DateKey.string(instant) }
    var plan: DayPlan? { state.plans[displayKey] }
    var itemsById: [String:Item] { Dictionary(uniqueKeysWithValues: state.items.map { ($0.id, $0) }) }
    let displayCity = 0, lucky = 0, look = 0
    var requested: [[String]] = []
    var beforeResult: ((Store) -> Void)?
    var requestedDate: String?
    @MainActor func generateTryOn(items: [Item], key: String, occasion: Occasion, plannedDate: Date, stillCurrent: @MainActor () -> Bool) async {
        guard stillCurrent(), availableTryOn(key) == nil else { return }
        requestedDate = DateKey.string(plannedDate)
        requested.append(items.map(\.id))
        beforeResult?(self)
        guard stillCurrent() else { return }
        state.tryOns[key] = "fixture-only"
    }
    func releaseWashed() {} // No timers in this probe.
    func plannedIDs(_ key: String) -> [String]? {
        guard let plan = journalInspiration(on: key) else { return nil }
        return journalInspirationContents(plan).pieces.map(\.id)
    }

    struct InputShift { var tempShift: Int }
    struct V11 { var todayInput: [String:InputShift] = [:]; var skipped: [String:[String]] = [:] }
    var v11 = V11()
    func notePick(_ choice: Curation, among sets: [Curation]) { picks += 1 }
    var picks = 0
    func noteSwap(_ slot: Slot) {}
    var learning = 0, dirt = 0, milestones = 0
    func journalIDs(_ key: String) -> [String] {
        let store = self
        // JOURNAL_READS
        return items.map(\.id)
    }

    func settleDirt(_ key: String, plan: DayPlan, worn: Bool) { dirt += 1 }

    func checkMilestones() { milestones += 1 }
    // STORE
}
struct StylingPreviewResults {
    struct Look { let ids: [String]; var reasons = ["实测理由"] }
    var looks: [Look]
}
struct Input {
    var items: [Item]
    let dateKey: String
    let occasion = Occasion.casual
    var intent: DayIntent? = .sharp
    var lockedItemId: String?
}
@main final class Screen {
    let store = Store()
    var path: [JournalRoute] = []
    var addingDate: Date?
    // OPEN_DAY
    var displayedInput: Input?
    var displayedPlan: DayPlan?
    var shadow: StylingPreviewResults?
    var planDate = "", context = ""
    var session = StylingPreviewSession()
    var displayedLock: String?, displayedOccasion: Occasion?
    var names: [String: String] = [:]
    var availableLocks: [String] = []
    var legacy: StylingPreviewResults?
    private var displayedRequest: Request?
    private var proposedTryOn: TryOnSelection?, requestedTryOn: TryOnSelection?
    var confirmTryOn = false
    var tryOnFailure: (ids: [String], message: String)?
    private var previewResult: (selection: TryOnSelection, image: String)?
    var recoveryDate: String?
    var compareLegacy = false, confirmAdoption = false
    var adoptionMessage = "", refreshID = UUID()
    private var proposal: Adoption?
    var finishHome: ((String?) -> Void)?
    private enum AnchorLibrary { @MainActor static var lastFetch = 0.0 }
    var starts = 0, interrupted = false
    // VIEW
    static func editedShoe() {
        let store = Store()
        var boot = Item(fabric: "麂皮", name: "棕色短靴", color: "#6B4A35", colorName: "棕色", img: "fixture",
                        id: "shoe", slot: .shoes)
        let other = Item(fabric: "牛皮", name: boot.name, color: boot.color, colorName: boot.colorName,
                         img: "fixture", id: "other-boot", slot: .shoes)
        store.state.items.append(other)
        ItemReviewForm.setColor(ItemReviewForm.colorTiers.first { $0.name == "藏青" }!, bright: false, on: &boot)
        store.updateItem(boot)
        let saved = store.itemsById["shoe"]!
        func describe(_ item: Item) -> String { Store.tryOnPiece(item, in: [item]).line }
        precondition(store.itemsById[other.id] == other && describe(other).contains("#6B4A35"))
        let projected = LegacyItemAdapter.project(saved)
        precondition(projected.name == other.name && projected.fabric == "麂皮")
        precondition(projected.colorHex == "#2C3550" && projected.colorFamily == "藏青")
        let line = describe(saved)
        precondition(saved.name == other.name && saved.img == other.img && saved.color == "#2C3550")
        precondition(line.contains("藏青 短靴") && !line.contains("棕色") && line.contains("#2C3550") && line.contains("麂皮"), line)
        var old = other
        old.colorName = "藏蓝"
        old.color = "#223344"
        precondition(describe(old).contains("藏蓝 短靴"))
        old.colorName = ""
        precondition(describe(old).contains(other.name))
        old.colorName = "未知"
        precondition(describe(old).contains(other.name))
        old.colorName = "藏青"
        old.color = "bad"
        precondition(describe(old).contains(other.name))
        boot.color2 = "#6B4A35"
        precondition(describe(boot).contains(other.name) && describe(boot).contains("secondary colour exactly #6B4A35"))
        boot.color2 = nil
        for name in ["棕色拼白短靴", "复古棕色短靴", "短靴", "棕色故事联名款"] {
            boot.name = name
            precondition(describe(boot).contains(name))
        }
        print("PASS: edited shoe", line)
    }
    static func datedSwap() {
        let home = Store()
        let today = home.displayKey, tomorrow = "2026-12-19"
        let ids = ["shirt", "pants", "shoe"]
        home.state.items[2].fabric = "麂皮"
        let pieces = home.state.items
        let replacement = Item(name: "雨鞋", id: "boots", slot: .shoes)
        home.state.items.append(replacement)
        home.state.forecast = [City(name: "测试", district: "", low: 15, high: 23, sky: "小雨", wind: 1, forDate: today),
                               City(name: "测试", district: "", low: 18, high: 25, sky: "晴", wind: 1, forDate: tomorrow)]
        precondition(home.weather(on: today)?.sky == "小雨")
        precondition(home.adoptInspiration(date: today, expected: nil, occasion: .commute, intent: nil,
            lock: nil, pieces: pieces, reasons: ["小雨，麂皮留意沾水"]) == nil)
        let rain = home.plan!
        let rainKey = home.tryOnKey(ids)
        precondition(home.curation?.reason.contains("沾水") == true)
        home.instant.addTimeInterval(60)
        precondition(home.displayKey == tomorrow && home.weather(on: tomorrow)?.sky == "晴")
        precondition(home.adoptInspiration(date: tomorrow, expected: nil, occasion: .casual, intent: nil,
            lock: "shoe", pieces: pieces, reasons: ["晴天休闲"], updateLock: true) == nil)
        let clear = home.plan!
        let clearKey = home.tryOnKey(ids)
        precondition(clearKey != rainKey && home.plannedIDs(today) == ids && home.plannedIDs(tomorrow) == ids)
        precondition(home.weatherPieces(clear).map(\.id) == ids)
        let original = home.state
        for deleted in [false, true] {
            home.state.items[2].status = .washing
            if deleted { home.state.items.remove(at: 2) }
            precondition(home.curation == nil && home.plan == clear && home.state.logs.isEmpty)
            precondition(home.weatherPieces(clear).isEmpty, "invalid plan still drives outfit warmth")
            precondition(!home.currentDayTryOn(clearKey), "stale Home try-on accepted after losing locked shoe")
            home.state = original
            precondition(home.currentDayTryOn(clearKey))
        }
        home.tapSwap(rain, replacement)
        precondition(home.plan == clear && home.learning == 0, "stale tap: overrides=\(home.plan!.overrides), learning=\(home.learning)")
        precondition(home.curation?.reason == "晴天休闲" && home.plannedIDs(tomorrow) == ids)
        precondition(home.tryOnKey(home.items().map(\.id)) == clearKey)
        home.instant.addTimeInterval(-60)
        home.tapSwap(rain, replacement)
        precondition(home.items().contains { $0.id == replacement.id } && home.learning == 1)
        let swapped = home.plan!
        home.instant.addTimeInterval(60)
        home.state.items.append(Item(id: "other", slot: .top))
        home.state.plans[tomorrow]?.overrides["top"] = "other"
        let before = home.plan
        home.tapRestore(swapped, replacement)
        precondition(home.plan == before)
        home.instant.addTimeInterval(-60)
        home.tapRestore(swapped, replacement)
        precondition(home.plan == rain && home.state.logs.isEmpty)
        print("PASS: dated Home swap and restore; rain → clear, shared shoe stays locked, only current tap learns")
    }
    static func lateWear() {
        let screen = Screen()
        let store = screen.store
        store.state.personalization = false
        store.instant.addTimeInterval(60)
        screen.syncPlanDate()
        let day = store.displayKey
        let ids = ["pants", "shirt", "shoe"]
        store.state.plans[store.todayKey] = DayPlan(date: store.todayKey, occasion: .casual, baseItemIds: ids)
        store.state.items.append(Item(id: "other", slot: .top))
        screen.changeLock("shoe")
        screen.session.skip(["pants", "other", "shoe"])
        let look = StylingPreviewResults.Look(ids: ids)
        screen.displayedInput = Input(items: store.state.items, dateKey: day, lockedItemId: "shoe")
        screen.displayedRequest = screen.request
        screen.shadow = .init(looks: [look])
        screen.offerAdoption(look)
        let stale = screen.proposal!
        precondition(store.wearInputs(key: day).0.isEmpty)
        store.state.logs.append(WearLog(date: "2000-01-01", itemIds: ids))
        precondition(screen.isCurrent(stale.request))
        store.toggleWear(store.todayKey)
        precondition(store.wearInputs(key: day).0.contains(ids))
        let history = store.state.logs
        let current = screen.isCurrent(stale.request)
        screen.adopt(stale)
        precondition(!current && store.plan == nil, "recent repeat: current=\(current) adopted=\(store.plan != nil)")
        precondition(screen.request.effectiveLock == "shoe" && screen.session.skipped.contains(["other","pants","shoe"]))
        screen.displayedRequest = screen.request
        let fresh = StylingPreviewResults.Look(ids: ids, reasons: ["更新后的理由"])
        screen.shadow = .init(looks: [fresh])
        screen.offerAdoption(fresh)
        screen.adopt(screen.proposal!)
        precondition(store.plan?.lockedItemId == "shoe" && store.curation?.reason == "更新后的理由")
        precondition(store.state.logs == history)
        print("PASS: late wear invalidates tomorrow's pending repeat; lock, skip, explicit retry and logs preserved")
    }
    static func eveningUndo() {
        let screen = Screen()
        let store = screen.store
        store.instant.addTimeInterval(60)
        screen.syncPlanDate()
        let today = store.todayKey, next = store.displayKey
        let ids = ["pants", "shirt", "shoe"]
        store.state.personalization = false
        store.state.plans[today] = DayPlan(date: today, occasion: .commute, baseItemIds: ids)
        store.state.items.append(Item(id: "other", slot: .top))
        store.toggleWear(today)
        screen.changeLock("shoe")
        screen.session.skip(["other", "pants", "shoe"])
        let look = StylingPreviewResults.Look(ids: ids)
        screen.displayedInput = Input(items: store.state.items, dateKey: next, lockedItemId: "shoe")
        screen.displayedRequest = screen.request
        screen.shadow = .init(looks: [look])
        screen.offerAdoption(look)
        let pending = screen.proposal!
        precondition(store.plannerWearInputs(on: next).0.contains(ids))
        guard let worn = store.eveningWearPlan else { fatalError("evening undo unreachable") }
        let logs = store.state.logs
        store.state.logs = [WearLog(date: today, itemIds: ["other", "pants", "shoe"])]
        precondition(store.eveningWearPlan == nil)
        store.state.logs = logs
        store.tapEveningWear(worn)
        precondition(store.state.logs.isEmpty && store.plannerWearInputs(on: next).0.isEmpty)
        screen.adopt(pending)
        precondition(!screen.isCurrent(pending.request) && store.plan == nil)
        precondition(screen.request.effectiveLock == "shoe" && screen.session.skipped.contains(["other","pants","shoe"]))
        store.tapEveningWear(worn)
        precondition(store.state.logs.isEmpty && store.eveningWearPlan?.worn == false)
        print("PASS: evening undo retires pending repeat, keeps shoe and skip, ignores stale second tap")
    }
    static func removedWear() {
        let s = Store()
        s.instant.addTimeInterval(60)
        let day = s.todayKey, next = s.displayKey
        let ids = ["shirt", "pants", "shoe"]
        let prior = WearLog(date: "2026-12-17", itemIds: ["shirt"])
        let tomorrow = DayPlan(date: next, occasion: .casual, baseItemIds: ["other"])
        s.state.items.append(Item(id: "other", slot: .top))
        s.state.logs = [prior]
        s.state.plans[next] = tomorrow
        s.state.plans[day] = DayPlan(date: day, occasion: .commute, baseItemIds: ids)
        s.toggleWear(day)
        s.state.items[2].status = .washing
        precondition(s.eveningWearPlan != nil)
        s.state.items.removeAll { $0.id == "shirt" }
        guard let worn = s.eveningWearPlan else { fatalError("deleted shirt hides matching wear") }
        s.state.logs[1].itemIds = ["different", "pants", "shoe"]
        precondition(s.eveningWearPlan == nil)
        s.state.logs[1].itemIds = ids
        s.tapEveningWear(worn)
        precondition(s.state.logs == [prior] && s.plan == tomorrow && s.state.plans[day]?.worn == false)
        precondition(s.itemsById["shoe"]?.status == .washing && s.itemsById["shirt"] == nil)
        print("PASS: removed shirt, washing shoe, conflicting log, prior day and tomorrow preserved")
    }
    static func layeredTryOn() {
        let shirt = Item(kind: "shirt", name: "轻衬衫", warmth: 1, id: "shirt", slot: .top)
        let coat = Item(name: "外套", fit: "loose", warmth: 4, id: "coat", slot: .outer)
        let pants = Item(name: "直筒裤", warmth: 4, id: "trousers", slot: .bottom)
        let shoes = Item(name: "平底鞋", warmth: 4, id: "shoes", slot: .shoes)
        var mid = Item(name: "针织衫", warmth: 3, id: "knit", slot: .top)
        let legacy = Layering.wearOrder([coat, mid, shirt])
        precondition(legacy.map(\.id) == ["shirt", "knit", "coat"])
        mid.name = "上衣 A"
        // No recorded role: preserve the existing same-level opening order.
        precondition(Layering.wearOrder([shirt, mid]).first?.id == mid.id)
        for marker in ["kind", "中间层", " middle-layer ", "mid-layer"] {
            mid.kind = marker == "kind" ? "knit" : nil
            mid.tags = marker == "kind" ? [] : [marker]
            let store = Store()
            let selected = [coat, mid, shirt, shoes, pants]
            store.state.items = selected
            store.state.forecast = [City(name: "样本", district: "", low: 6, high: 8, sky: "晴", wind: 1, forDate: store.displayKey)]
            precondition(store.adoptInspiration(date: store.displayKey, expected: nil, occasion: .commute,
                intent: nil, lock: shoes.id, pieces: selected, reasons: ["整套保暖量够用"], updateLock: true) == nil)
            precondition(store.plan?.lockedItemId == shoes.id && store.plan?.baseItemIds == selected.map(\.id))
            let ordered = Layering.wearOrder(store.items())
            precondition(ordered.map(\.id) == ["shirt", "knit", "coat", "trousers", "shoes"], "wrong order for \(marker): \(ordered.map(\.id))")
            precondition(Store.tryOnPiece(mid, in: ordered).line.contains("middle layer"))
            precondition(Store.tryOnPiece(shirt, in: ordered).line.contains("innermost"))
            precondition(Store.tryOnPiece(coat, in: ordered).line.contains("outermost"))
            if marker == "中间层" {
                precondition(store.curation?.reason == "整套保暖量够用")
                store.state.forecast[0].low = 5
                precondition(store.state.forecast[0].feelsLike == 6)
                precondition(store.curation?.reason != "整套保暖量够用", "coldest changed but layered claim survived")
                store.state.forecast[0].low = 6
                store.state.items[4].unconfirmedAttributes = ["warmth"]
                precondition(store.curation?.reason != "整套保暖量够用" && store.plan?.lockedItemId == shoes.id)
            }
            store.state.items[1].status = .washing
            precondition(store.inspirationIssue(store.plan!, pieces: store.items()) != nil)
        }
        print("PASS: saved shirt, renamed middle and coat preserve try-on roles and locked shoes")
    }

    static func main() async throws {
        layeredTryOn()
        removedWear()
        eveningUndo()
        lateWear()
        datedSwap()
        editedShoe()
        do {
            let screen = Screen()
            screen.store.state.items = [Item(id: "top", slot: .top), Item(id: "pants", slot: .bottom),
                                        Item(id: "shoe", slot: .shoes)] +
                (0..<397).map { Item(id: "other-\($0)", slot: .top) }
            screen.syncPlanDate()
            await screen.compare(screen.request)
            screen.session.occasion = .casual
            await screen.compare(screen.request)
            screen.changeLock("shoe")
            await screen.compare(screen.request)
            screen.session.skip(["other-0", "pants", "shoe"])
            await screen.compare(screen.request)
            let choices = screen.starts
            await screen.compare(screen.request)
            await screen.compare(screen.request)
            precondition(choices == 4 && screen.starts == choices,
                         "400 items: initial + edits=\(choices), unchanged returns=\(screen.starts - choices)")
            screen.refreshID = UUID()
            screen.interrupted = true
            await screen.compare(screen.request)
            screen.interrupted = false
            await screen.compare(screen.request)
            precondition(screen.starts == 6 && screen.shadow != nil)
            screen.store.state.items[0].status = .washing
            await screen.compare(screen.request)
            precondition(screen.starts == 7 && screen.request.effectiveLock == "shoe")
            AnchorLibrary.lastFetch += 1
            await screen.compare(screen.request)
            precondition(screen.starts == 8)
            print("PASS: 400 items, initial + scene/lock/skip 4, unchanged returns 0, interrupted + resume 2, laundry 1, anchors 1")
        }
        let wardrobe = Store()
        do {
            for (id, length, stale, color, expected) in [
                ("coat-A", "short", "long", "#FFFFFF", "short length, no lower than the hip"),
                ("coat-B", "long", "short", "#112244", "below-knee length"),
                ("coat-C", "hip", "long", "#334455", "hip length"),
                ("coat-D", "knee", "short", "#668899", "knee length")
            ] {
                var coat = Item(id: id, slot: .outer)
                coat.name = "外套"
                coat.img = id
                coat.colorName = ""
                coat.color = color
                coat.coatLength = length
                coat.tags = [stale]
                let ordered = [wardrobe.state.items[0], coat] + wardrobe.state.items.dropFirst()
                let piece = Store.tryOnPiece(coat, in: Array(ordered))
                precondition(piece.image == Data(id.utf8) && piece.line.contains(color) && piece.line.contains("outermost layer"))
                precondition(piece.line.contains(expected) && !piece.line.contains(stale == "long" ? "long length" : "short / cropped length"), "coat evidence: \(piece.line)")
                coat.coatLength = nil
                precondition(TryOnGenerator.describe(coat, in: [coat]).contains(stale == "long" ? "long length" : "short / cropped length"))
                coat.tags = ["long", "short"]
                precondition(!TryOnGenerator.describe(coat, in: [coat]).contains("length"))
                coat.tags = []
                coat.color = ""
                let unknown = TryOnGenerator.describe(coat, in: [coat])
                precondition(!unknown.contains("length") && !unknown.contains("colour exactly"))
            }
            print("PASS: coat evidence follows the selected image, recorded length and layer, legacy tags and unknowns")
        }
        do {
            var top = Item(id: "fit-top", slot: .top)
            top.fitFeedback = "large"
            for (label, recorded, description) in [
                ("Oversize（大廓形）", "Oversize", "oversized fit"), ("紧身", "紧身", "tight fit"),
                ("修身", "修身", "slim fit"), ("微宽松", "微宽松", "loose fit"), ("合身", "合身", "regular fit")
            ] {
                ItemReviewForm.setFit(label, on: &top)
                let garment = LegacyItemAdapter.project(top)
                let line = Store.tryOnPiece(top, in: [top]).line
                precondition(garment.recordedFitTag == recorded && garment.fitObservation == .tooLarge)
                precondition(line.contains(description), "fit evidence: \(recorded) vs \(line)")
            }
            top.fit = "loose"
            top.fitExtreme = "tight"
            precondition(Store.tryOnPiece(top, in: [top]).line.contains("tight fit"))
            top.fitExtreme = nil
            for missing in [nil, "", "unknown"] as [String?] {
                top.fit = missing
                precondition(LegacyItemAdapter.project(top).recordedFitTag == nil)
                precondition(!Store.tryOnPiece(top, in: [top]).line.contains(" fit"))
            }
            print("PASS: fit evidence survives review and try-on independently of size feedback")
        }
        var draft = wardrobe.state.items[0]
        draft.styleName = "双排扣"
        draft.silhouette = "straight"
        draft.materialFeel = "drape"
        draft.setGarmentStyle("双排扣", selected: true)
        precondition(LegacyItemAdapter.project(draft).styleCues.isEmpty)
        draft.style = ["日系"]
        let legacyDraft = draft
        draft.setGarmentStyle("干练", selected: true)
        draft.setGarmentStyle("干练", selected: true)
        precondition(wardrobe.state.items[0].style.isEmpty && draft.style == ["日系", "干练"])
        wardrobe.updateItem(draft)
        let savedItem = wardrobe.state.items[0]
        precondition(Set(LegacyItemAdapter.project(savedItem).styleCues) == ["日系", "干练"])
        precondition(StyleProfileEngine.tags(of: [savedItem], recordedMaterialsOnly: true).styles == ["干练"])
        draft.setGarmentStyle("干练", selected: false)
        wardrobe.updateItem(draft)
        precondition(wardrobe.state.items[0] == legacyDraft)
        print("PASS: optional draft style, legacy tag, no cut inference, Store edit, projection and removal")
        let setup = Screen()
        do {
            let s = Store()
            let outfit = Curation(ids: ["shirt","pants","shoe"], reason: "today", finishing: [], byAI: false)
            var other = outfit
            other.ids[0] = "other"
            s.state.items.append(Item(id: "other", slot: .top))
            let shown = DayPlan(date: s.displayKey, occasion: .casual, baseItemIds: outfit.ids)
            s.state.plans[shown.date] = shown
            s.state.choiceSets[s.curationKey(shown)] = [outfit]
            s.instant.addTimeInterval(120)
            var tomorrow = shown
            tomorrow.date = s.displayKey
            precondition(shown.date != tomorrow.date)
            s.state.plans[tomorrow.date] = tomorrow
            s.state.choiceSets[s.curationKey(tomorrow)] = [other]
            precondition(!s.pickChoice(0, expected: shown, choice: outfit, displayed: outfit.ids.compactMap { s.itemsById[$0] }))
            precondition(s.plan == tomorrow && s.learning == 0 && s.picks == 0, "late try-on picked tomorrow's other outfit")
            precondition(!s.pickChoice(0, expected: tomorrow, choice: outfit, displayed: outfit.ids.compactMap { s.itemsById[$0] }))
            s.state.items[1].status = .washing
            precondition(!s.pickChoice(0, expected: tomorrow, choice: other, displayed: other.ids.compactMap { s.itemsById[$0] }))
            s.state.items[1].status = .clean
            precondition(s.pickChoice(0, expected: tomorrow, choice: other, displayed: other.ids.compactMap { s.itemsById[$0] }))
            precondition(s.plan?.baseItemIds == other.ids && s.learning == 1 && s.picks == 1 && s.state.logs.isEmpty)
            print("PASS: delayed Home pick across cutoff, replaced index, laundry and restored explicit choice")
        }
        setup.syncPlanDate()
        let date = setup.store.displayKey
        let newShoe = setup.store.state.items.removeLast()
        var manual = DayPlan(date: date, occasion: .casual, baseItemIds: ["shirt", "pants"])
        manual.picked = true
        setup.store.state.plans[date] = manual
        do {
            let home = Store()
            var routine = manual
            routine.picked = false
            home.state.plans[date] = routine
            let initial = home.pendingDress(key: date, daily: true)
            home.state.tomorrowLockedId = "shirt"
            let newLock = initial() != nil
            let pinned = home.pendingDress()
            precondition(pinned() == nil)
            home.state.tomorrowLockedId = nil
            let unlock = pinned() != nil
            let fromHome = home.pendingDress()
            let explicit = home.pendingDress(key: date)
            home.instant.addTimeInterval(60)
            let cutoff = fromHome() != nil
            precondition(newLock && unlock && cutoff,
                         "stale Home blocked: lock=\(newLock) unlock=\(unlock) cutoff=\(cutoff)")
            precondition(explicit() == nil)
            precondition(home.state.plans[date] == routine && home.state.logs.isEmpty)
            print("PASS: Home lock, unlock and 20:00 invalidate stale requests, explicit date retained")
        }
        do {
            var missed: [String] = []
            for change in ["color", "category", "material", "laundry", "purpose", "rain", "commute", "thumbnail", "hour"] {
                let h = Store()
                h.state.plans[date] = manual
                h.state.forecast = [City(name: "测试", district: "", low: 15, high: 23, sky: "晴", wind: 1, forDate: date)]
                let finish = h.pendingDress()
                switch change {
                case "color": h.state.items[0].color = "#112233"
                case "category": h.state.items[0] = Item(id: "shirt", slot: .outer)
                case "material": h.state.items[0].material = "羊毛"
                case "laundry": h.state.items[2].status = .washing
                case "purpose": h.state.tomorrowPurpose = "面试"
                case "rain": h.state.forecast[0].sky = "雨"
                case "commute": h.state.commuteMode = "骑行"
                case "thumbnail": h.state.items[0].flatImg = "file:generated"
                default: h.state.forecast[0].nowTemp = 19
                }
                if (finish() == nil) != ["thumbnail", "hour"].contains(change) { missed.append(change) }
                precondition(h.plan == manual && h.state.logs.isEmpty)
            }
            precondition(missed.isEmpty, "Home stale input mismatches: \(missed)")
            print("PASS: Home garment, laundry, form, commute and rain changes vs thumbnail and hourly updates")
        }
        let partialRequest = setup.request
        precondition(setup.store.starterPlannerTitle?.contains("未含鞋") == true)
        setup.store.addTemplates([newShoe])
        precondition(setup.store.starterPlannerTitle == "用现有衣物搭配" && !setup.isCurrent(partialRequest))
        precondition(setup.store.plan == manual, "adding a shoe discarded the confirmed plan")
        precondition(setup.store.state.logs.isEmpty && setup.store.previewCalls == 0 && setup.proposal == nil)
        let fullRequest = setup.request
        var washedShoe = newShoe
        washedShoe.status = .washing
        setup.store.updateItem(washedShoe)
        precondition(!setup.isCurrent(fullRequest) && setup.store.starterPlannerTitle?.contains("未含鞋") == true)
        setup.store.updateItem(newShoe)
        precondition(setup.store.starterPlannerTitle == "用现有衣物搭配" && setup.store.plan == manual)
        let starterRoutine = Store()
        starterRoutine.state.items.removeLast()
        starterRoutine.state.plans[date] = DayPlan(date: date, occasion: .commute, baseItemIds: ["shirt", "pants"])
        starterRoutine.addTemplates([newShoe])
        precondition(starterRoutine.plan == nil) // Unpicked starterRoutine is cleared for ensurePlan (stubbed).
        print("PASS: starter shoe addition and restoration refresh request without replacing explicit plan")
        let returning = Screen()
        returning.syncPlanDate()
        let home = returning.store
        home.state.items = [Item(id: "shirt", slot: .top)]
        let emptyRoutine = DayPlan(date: date, occasion: .casual, baseItemIds: [])
        home.state.plans[date] = emptyRoutine
        precondition(!home.offersDailyInput)
        home.state.items += [Item(id: "pants", slot: .bottom), newShoe,
                             Item(id: "coat1", slot: .outer), Item(id: "coat2", slot: .outer),
                             Item(id: "coat3", slot: .outer)]
        precondition(!home.needsColdStart && home.canDress && home.items().isEmpty)
        home.state.items[1].status = .washing
        precondition(!home.offersDailyInput && home.starterPlannerTitle == nil)
        home.state.items[1].status = .clean
        precondition(home.offersDailyInput, "completed wardrobe stranded behind empty daily plan")
        do {
            let first = Screen()
            first.syncPlanDate()
            let store = first.store
            store.state = home.state
            precondition(!store.offersPlannerInHeader && store.starterPlannerTitle != nil)
            store.state.items.append(Item(id: "other", slot: .top))
            let original = ["shirt", "pants", "shoe"]
            store.state.plans[date] = DayPlan(date: date, occasion: .commute, baseItemIds: original)
            for source in ["routine", "daily", "auto", "tomorrow"] {
                store.state.plans[date]?.source = source
                precondition(store.offersPlannerInHeader)
            }
            store.state.plans[date]?.source = "routine"
            let daily = store.pendingDress(key: date, daily: true)
            first.runDress(auto: true)
            precondition(first.generatingTomorrow)
            let finish = first.finishHome!
            first.session.occasion = .casual
            first.changeLock("shoe")
            first.session.skip(original)
            let next = StylingPreviewResults.Look(ids: ["other", "pants", "shoe"])
            first.displayedPlan = store.plan
            first.displayedInput = Input(items: store.state.items, dateKey: date, lockedItemId: first.request.effectiveLock)
            first.displayedRequest = first.request
            first.shadow = .init(looks: [next])
            first.offerAdoption(next)
            precondition(store.plan?.baseItemIds == original && first.proposal?.lock == "shoe")
            first.adopt(first.proposal!)
            precondition(store.plan?.baseItemIds == next.ids && store.plan?.lockedItemId == "shoe")
            precondition(store.plan?.occasion == .casual && store.state.logs.isEmpty)
            let hidden = first.generatingTomorrow
            finish("过期的衣橱不足提示")
            precondition(!hidden && first.tomorrowError == nil, "adopted card hidden=\(hidden), stale alert=\(first.tomorrowError != nil)")
            first.runDress(auto: false)
            first.finishHome!("当前提示")
            precondition(first.tomorrowError == "当前提示" && !first.generatingTomorrow)
            store.toggleWear()
            let worn = store.plan
            precondition(worn?.worn == true && daily() != nil && store.plan == worn)
            print("PASS: adoption retires Home spinner and alert; late daily cannot replace worn plan")
            print("PASS: populated routine and daily Home expose planner, scene and shoe lock survive swap and explicit adoption")
        }
        let styled = Screen()
        styled.store.state = home.state
        styled.store.setPersonalization(false)
        styled.store.state.items[0].style = ["极简"]
        styled.store.state.tomorrowStyle = "极简"
        styled.store.logWrite("pref_style \(date) 极简")
        styled.syncPlanDate()
        styled.changeLock("shoe")
        precondition(styled.previewStyle() == "极简")
        styled.session.occasion = .commute
        precondition(styled.previewStyle() == nil)
        styled.session.occasion = .casual
        styled.refreshID = UUID()
        precondition(styled.previewStyle() == "极简", "same scene lost the dated manual style")
        precondition(styled.request.effectiveLock == "shoe")
        styled.displayedPlan = styled.store.plan
        styled.displayedInput = Input(items: styled.store.state.items, dateKey: date, intent: nil, lockedItemId: "shoe")
        styled.displayedRequest = styled.request
        let selectedStyle = StylingPreviewResults.Look(ids: ["shirt", "pants", "shoe"], reasons: ["极简"])
        styled.shadow = .init(looks: [selectedStyle])
        styled.offerAdoption(selectedStyle)
        styled.adopt(styled.proposal!)
        precondition(styled.store.plan?.lockedItemId == "shoe" && styled.store.curation?.reason == "极简")
        precondition(styled.store.state.logs.isEmpty)
        styled.store.instant.addTimeInterval(60)
        styled.syncPlanDate()
        styled.store.state.plans[styled.store.displayKey] = DayPlan(date: styled.store.displayKey, occasion: .casual, baseItemIds: [])
        precondition(styled.previewStyle() == nil)
        print("PASS: dated style follows scene reselect and refresh with learning off, no next-day carry")
        let chosen = StylingPreviewResults.Look(ids: ["shirt", "pants", "shoe"])
        returning.displayedInput = Input(items: home.state.items, dateKey: date)
        returning.displayedPlan = home.plan
        returning.displayedRequest = returning.request
        returning.shadow = .init(looks: [chosen])
        returning.offerAdoption(chosen)
        precondition(home.plan == emptyRoutine && returning.proposal?.date == date)
        returning.adopt(returning.proposal!)
        precondition(home.items().map(\.id) == chosen.ids && home.plan?.date == date && home.state.logs.isEmpty)
        home.instant.addTimeInterval(60)
        returning.syncPlanDate()
        precondition(returning.request.date == home.displayKey && home.displayKey != date)
        precondition(home.state.plans[date]?.baseItemIds == chosen.ids && home.state.logs.isEmpty)
        print("PASS: completed wardrobe with empty routine exposes Home input, exact dated adoption without wear")
        let starter = Store()
        precondition(ColdStart.needed(starter.state.items) && starter.starterPlannerTitle == "用现有衣物搭配")
        starter.state.items[2].status = .washing
        precondition(starter.starterPlannerTitle?.contains("未含鞋") == true)
        starter.v11.skipped[starter.displayKey] = ["pants"]
        precondition(starter.starterPlannerTitle == nil)
        starter.state.items[0].isOnePiece = true
        precondition(starter.starterPlannerTitle?.contains("未含鞋") == true)
        starter.state.items[0].status = .stored
        starter.state.items[2].status = .clean
        starter.state.items[2].isOnePiece = true
        precondition(starter.starterPlannerTitle == nil && starter.state.plans.isEmpty && starter.state.logs.isEmpty)
        print("PASS: small wardrobe direct planner entry, missing shoes, skip, dress and stale shoe tag")
        let ui = Screen(), key = ui.store.displayKey
        ui.syncPlanDate()
        ui.displayedRequest = ui.request
        let s = ui.store
        let original = DayPlan(date: key, occasion: .commute, baseItemIds: ["old"], overrides: ["top":"swap"])
        s.state.plans[key] = original
        let look = StylingPreviewResults.Look(ids: ["pants", "shirt", "shoe"])
        ui.shadow = .init(looks: [look])
        let agendaScreen = Screen()
        agendaScreen.syncPlanDate()
        agendaScreen.store.state.profile.height = 165
        agendaScreen.store.state.profile.legLengthCm = 90
        agendaScreen.store.state.items[1].waistRise = "high"
        agendaScreen.store.state.items.append(Item(id: "old", slot: .bottom))
        let agendaPlan = DayPlan(date: key, occasion: .casual, occasionText: "聚会想穿得出挑",
                                 baseItemIds: ["shirt", "old", "shoe"])
        agendaScreen.store.state.plans[key] = agendaPlan
        agendaScreen.session.occasion = .casual
        agendaScreen.changeLock("shirt")
        agendaScreen.session.skip(agendaPlan.baseItemIds)
        let preview = agendaScreen.session.apply(to: agendaPlan)
        agendaScreen.displayedPlan = agendaPlan
        agendaScreen.displayedInput = Input(items: agendaScreen.store.state.items, dateKey: key,
                                        intent: preview.effectiveIntent, lockedItemId: preview.lockedItemId)
        agendaScreen.shadow = .init(looks: [look])
        agendaScreen.displayedRequest = agendaScreen.request
        agendaScreen.offerAdoption(look)
        agendaScreen.adopt(agendaScreen.proposal!)
        let reopened = Screen()
        reopened.store.state = agendaScreen.store.state
        reopened.store.state.items.reverse()
        reopened.store.state.plans[key] = try JSONDecoder().decode(DayPlan.self, from: JSONEncoder().encode(agendaScreen.store.plan!))
        reopened.syncPlanDate()
        precondition(preview.effectiveIntent == .bold && reopened.request.effectiveIntent == preview.effectiveIntent,
                     "preview=\(String(describing: preview.effectiveIntent)), reopened=\(String(describing: reopened.request.effectiveIntent))")
        precondition(reopened.request.effectiveLock == "shirt" && reopened.store.plan?.baseItemIds == look.ids)
        precondition(reopened.store.items().map(\.id) == ["shirt", "pants", "shoe"])
        precondition(reopened.store.curation?.reason == "实测理由" && reopened.store.state.logs.isEmpty)
        agendaScreen.session.occasion = .commute
        precondition(agendaScreen.session.apply(to: agendaPlan).effectiveIntent == nil)
        agendaScreen.session.intent = .gentle
        precondition(agendaScreen.session.apply(to: agendaPlan).effectiveIntent == .gentle)
        print("PASS: calendar intent, lock and adoption survive same-scene selection and reversed closet restore")
        let switched = Screen()
        switched.syncPlanDate()
        var savedLock = DayPlan(date: key, occasion: .commute, baseItemIds: ["old", "pants", "shoe"])
        savedLock.lockedItemId = "old"
        savedLock.favoriteItemId = "old"
        switched.store.state.items.append(Item(id: "old", slot: .top))
        switched.store.state.plans[key] = savedLock
        switched.store.state.items[0].name = "衬衫"
        switched.store.state.items[3].name = "衬衫"
        switched.store.state.items[3].colorName = "蓝色"
        switched.changeLock("shirt")
        switched.session.occasion = .casual
        switched.session.skip(savedLock.baseItemIds)
        switched.displayedPlan = savedLock
        switched.displayedInput = Input(items: switched.store.state.items, dateKey: key, lockedItemId: switched.request.effectiveLock)
        switched.names = Screen.displayNames(switched.displayedInput!.items)
        precondition(switched.names == Screen.displayNames(switched.store.state.items.reversed()))
        precondition(switched.names["pants"] != switched.names["shoe"])
        precondition(switched.names["shirt"] != switched.names["old"], "duplicate lock labels: \(switched.names)")
        switched.shadow = .init(looks: [look])
        switched.displayedRequest = switched.request
        switched.offerAdoption(look)
        precondition(switched.store.plan == savedLock && switched.proposal?.lock == "shirt")
        precondition(switched.proposal!.lockChange.contains("锁定") && switched.proposal!.lockChange.contains("白色"))
        precondition(switched.proposal!.pieceNames.contains("白色") && !switched.proposal!.pieceNames.contains("蓝色"))
        print("PASS: duplicate lock labels distinguish shirts through swap and adoption confirmation")
        let pendingLock = switched.proposal!
        switched.store.state.plans[key]?.lockedItemId = nil
        switched.adopt(pendingLock)
        precondition(switched.store.plan?.lockedItemId == nil && switched.store.plan?.baseItemIds == savedLock.baseItemIds)
        switched.store.state.plans[key] = savedLock
        switched.displayedRequest = switched.request
        switched.offerAdoption(look)
        switched.adopt(switched.proposal!)
        precondition(switched.store.plan?.baseItemIds == look.ids, "explicit lock replacement blocked: \(switched.adoptionMessage)")
        precondition(switched.store.plan?.occasion == .casual && switched.store.plan?.lockedItemId == "shirt")
        precondition(switched.store.plan?.favoriteItemId == nil && switched.store.plannedIDs(key)?.sorted() == look.ids.sorted())
        switched.displayedPlan = switched.store.plan
        switched.changeLock(nil)
        switched.displayedInput?.lockedItemId = nil
        switched.displayedRequest = switched.request
        switched.offerAdoption(look)
        precondition(switched.proposal != nil && switched.store.plan?.lockedItemId == "shirt")
        switched.adopt(switched.proposal!)
        precondition(switched.store.plan?.lockedItemId == nil && switched.store.plan?.baseItemIds == look.ids)
        precondition(switched.store.state.logs.isEmpty && switched.store.learning == 0 && switched.store.plan?.worn == false)
        print("PASS: change scene and replace lock on confirmation, unlock same look, no skipped wear")
        ui.displayedInput = Input(items: s.state.items, dateKey: key)
        ui.displayedPlan = original
        ui.compareLegacy = true
        ui.offerAdoption(look)
        precondition(ui.proposal == nil)
        ui.compareLegacy = false
        ui.offerAdoption(look)
        precondition(ui.confirmAdoption && s.state.plans[key] == original && s.state.curations.isEmpty)
        ui.proposal = nil
        ui.offerAdoption(look)
        let proposal = ui.proposal!
        let recovery = Screen()
        recovery.syncPlanDate()
        recovery.session = StylingPreviewSession(occasion: .casual, lockID: "shirt", useSavedLock: false)
        let heldSession = recovery.session
        let file = Store.tryOnDirectory.appending(path: UUID().uuidString + ".jpg")
        let ref = "file:" + file.lastPathComponent
        recovery.store.state.profile.bodyPhotos = [ref]
        recovery.displayedRequest = recovery.request
        recovery.displayedOccasion = .casual
        recovery.store.state.portraitConsent = false
        recovery.offerTryOn(look.ids)
        precondition(!recovery.confirmTryOn)
        recovery.store.state.portraitConsent = true
        recovery.offerTryOn(look.ids)
        precondition(!recovery.confirmTryOn && recovery.proposedTryOn == nil, "missing local photo still opens paid confirmation")
        precondition(recovery.tryOnFailure?.message.contains("本机") == true)
        try Data().write(to: file)
        defer { try? FileManager.default.removeItem(at: file) }
        recovery.offerTryOn(look.ids)
        precondition(!recovery.confirmTryOn && recovery.proposedTryOn == nil, "empty source offered confirmation")
        try Data([0, 0]).write(to: file)
        recovery.store.state.profile.bodyPhotos = [ref, "symbol:person", "missing-asset", "fixture"]
        recovery.displayedRequest = recovery.request
        recovery.offerTryOn(look.ids)
        precondition(!recovery.confirmTryOn && recovery.store.previewCalls == 0)
        recovery.store.state.profile.bodyPhotos = [ref, "fixture"]
        recovery.displayedRequest = recovery.request
        recovery.offerTryOn(look.ids)
        precondition(recovery.confirmTryOn && recovery.tryOnFailure == nil && recovery.store.previewCalls == 0)
        recovery.clearTryOn()
        recovery.store.state.profile.bodyPhotos = [ref]
        recovery.displayedRequest = recovery.request
        try Data([1]).write(to: file)
        recovery.offerTryOn(look.ids)
        precondition(recovery.confirmTryOn && recovery.tryOnFailure == nil && recovery.store.previewCalls == 0)
        let firstTry = recovery.proposedTryOn!
        try Data([0, 0]).write(to: file)
        recovery.requestedTryOn = firstTry
        await recovery.renderTryOn(firstTry)
        precondition(recovery.store.previewCalls == 0 && recovery.requestedTryOn == nil && !recovery.confirmTryOn)
        try Data([1]).write(to: file)
        recovery.offerTryOn(look.ids)
        let removedTry = recovery.proposedTryOn!
        try FileManager.default.removeItem(at: file)
        recovery.requestedTryOn = removedTry
        await recovery.renderTryOn(removedTry)
        precondition(recovery.store.previewCalls == 0 && recovery.requestedTryOn == nil && !recovery.confirmTryOn)
        try Data([1]).write(to: file)
        recovery.offerTryOn(look.ids)
        let restoredTry = recovery.proposedTryOn!
        recovery.requestedTryOn = restoredTry
        await recovery.renderTryOn(restoredTry)
        precondition(recovery.tryOnFailure?.message.contains("重试") == true && recovery.requestedTryOn == nil)
        recovery.store.previewImage = "synthetic"
        recovery.offerTryOn(look.ids)
        let retry = recovery.proposedTryOn!
        recovery.requestedTryOn = retry
        await recovery.renderTryOn(retry)
        precondition(recovery.previewResult?.image == "synthetic" && recovery.store.previewCalls == 2)
        precondition(recovery.session == heldSession && recovery.store.state.plans.isEmpty)
        print("PASS: consent, missing/undecodable source, alternate in first three, explicit restore retry, transient failure, original lock retained")
        // Old service returns empty after the user switches away and back.
        // Same inputs, distinct confirmation. Do not rely on cancellation timing.
        recovery.clearTryOn()
        recovery.store.previewImage = nil
        recovery.offerTryOn(look.ids)
        let oldPreview = recovery.proposedTryOn!
        recovery.requestedTryOn = oldPreview
        recovery.store.duringPreview = {
            recovery.session.occasion = .commute
            recovery.changeLock(nil)
            recovery.session.skip(look.ids)
            recovery.clearTryOn()
            precondition(!recovery.matches(oldPreview))
            recovery.session = heldSession
            recovery.offerTryOn(look.ids)
            recovery.requestedTryOn = recovery.proposedTryOn!
        }
        await recovery.renderTryOn(oldPreview)
        recovery.store.duringPreview = nil
        let newPreview = recovery.requestedTryOn!
        precondition(newPreview != oldPreview && recovery.matches(oldPreview))
        precondition(recovery.tryOnFailure == nil, "old failure attached to a fresh confirmation")
        recovery.store.previewImage = "new result"
        await recovery.renderTryOn(newPreview)
        precondition(recovery.previewResult?.image == "new result" && recovery.requestedTryOn == nil)
        precondition(recovery.session == heldSession && recovery.store.state.plans.isEmpty)
        print("PASS: superseded failure cannot affect a fresh same-input try-on")
        let clock = Screen()
        clock.syncPlanDate()
        clock.session = StylingPreviewSession(occasion: .casual, lockID: "shirt", useSavedLock: false)
        clock.session.skip(["pants", "other"])
        clock.session.occasion = .commute
        clock.changeLock(nil)
        precondition(clock.request.rejected.contains(["other", "pants"]) && clock.request.effectiveLock == nil)
        precondition(clock.store.state.plans.isEmpty && clock.store.learning == 0)
        clock.session.occasion = .casual
        clock.changeLock("shirt")
        let before = clock.request
        clock.displayedRequest = before
        clock.displayedOccasion = .casual
        clock.displayedInput = ui.displayedInput
        clock.shadow = ui.shadow
        clock.offerAdoption(look)
        clock.offerTryOn(look.ids)
        let trial = clock.proposedTryOn!
        clock.requestedTryOn = trial
        clock.previewResult = (trial, "old")
        precondition(clock.matches(trial) && clock.confirmAdoption && clock.confirmTryOn)
        clock.syncPlanDate()
        precondition(clock.request == before && clock.matches(trial))
        let sync = Screen()
        sync.syncPlanDate()
        sync.session = clock.session
        sync.displayedRequest = sync.request
        sync.displayedInput = ui.displayedInput
        sync.displayedOccasion = .casual
        sync.shadow = ui.shadow
        sync.offerAdoption(look)
        sync.offerTryOn(look.ids)
        let savedChoice = sync.proposal!, savedTrial = sync.proposedTryOn!
        let sources = sync.store.state.profile
        sync.store.state.profile.reminderOn.toggle()
        precondition(sync.isCurrent(savedChoice.request) && sync.matches(savedTrial),
                     "reminder toggle invalidated a pending look")
        sync.store.state.profile.portraitDate = key
        sync.store.state.profile.portraitFace = "synthetic-face"
        sync.store.state.profile.faceStamp = .init(day: key, output: "synthetic-face", sources: sources.bodyPhotos)
        sync.store.state.profile.portraitBody = "synthetic-drawing"
        sync.store.state.profile.bodyStamp = .init(day: key, output: "synthetic-drawing", sources: sources.bodyPhotos)
        precondition(sync.isCurrent(savedChoice.request) && sync.matches(savedTrial),
                     "generated portraits invalidated an unchanged source")
        precondition(sync.store.state.profile.reminderOn != sources.reminderOn &&
                     sync.store.state.profile.portraitFace == "synthetic-face")
        do {
            let editor = Screen()
            editor.syncPlanDate()
            editor.store.state.profile.height = 165
            editor.store.state.profile.legLengthCm = 90
            editor.store.state.profile.armLengthCm = 54
            let original = editor.request
            func enter(_ raw: String) throws {
                MeasurementEntry.saveLength(raw, leg: true, profile: &editor.store.state.profile)
                let data = try JSONEncoder().encode(editor.store.state.profile)
                editor.store.state.profile = try JSONDecoder().decode(Profile.self, from: data)
            }
            try enter("-90")
            precondition(editor.store.state.profile.legLengthCm == 90 && editor.isCurrent(original),
                         "invalid edit erased saved leg measurement")
            try enter("9")
            precondition(editor.isCurrent(original))
            MeasurementEntry.saveLength("55", leg: false, profile: &editor.store.state.profile)
            MeasurementEntry.saveLength("-54", leg: false, profile: &editor.store.state.profile)
            try enter("101")
            precondition(!editor.isCurrent(original) && editor.store.state.profile.legLengthCm == 101)
            precondition(ProportionCalculator.from(editor.store.state.profile).legStatus == "standard")
            let corrected = editor.request
            try enter("")
            precondition(!editor.isCurrent(corrected) && editor.store.state.profile.legLengthCm == nil)
            precondition(editor.store.state.profile.armLengthCm == 55 && editor.store.state.logs.isEmpty)
            print("PASS: invalid leg edit retained, correction and deliberate clear survive profile round-trip")
        }
        let unchangedInputs = sync.store.state.profile
        sync.store.state.profile.height = 165
        sync.store.state.profile.legLengthCm = 70
        precondition(!sync.isCurrent(savedChoice.request) && !sync.matches(savedTrial))
        sync.store.state.profile = unchangedInputs
        sync.store.state.profile.bodyPhotos = ["replacement-source"]
        precondition(!sync.matches(savedTrial) && !sync.isCurrent(savedChoice.request))
        sync.store.state.profile = sources
        precondition(sync.store.state.plans.isEmpty && sync.store.previewCalls == 0)
        print("PASS: reminder and drawing outputs preserve pending actions; measurements and source changes invalidate")
        let form = Screen()
        // Round-trip just the two AppState form fields through the production codec.
        let busyForm = Store()
        busyForm.state.tomorrowStyle = "复古"
        busyForm.logWrite("pref_style \(key) 复古")
        let atSelection = busyForm.state
        for i in 1...205 { busyForm.logWrite("pick 2026-12-17 piece-\(i)") }
        let activity = busyForm.state.writeLog
        func reopenForm(_ saved: State) throws -> Store {
            var form = StoredForm()
            form.tomorrowStyle = saved.tomorrowStyle
            form.writeLog = saved.writeLog
            let restored = try JSONDecoder().decode(StoredForm.self, from: CloudSync.encode(form))
            let store = Store()
            store.state.tomorrowStyle = restored.tomorrowStyle
            store.state.writeLog = restored.writeLog
            return store
        }
        var incomingForm = atSelection
        var busyPeer = State()
        busyPeer.writeLog = activity.filter { $0.contains(" pick ") }
        busyPeer.writeLog.append("9999999999 pick 2026-12-17 last")
        CloudSync.mergePlans(local: busyPeer, into: &incomingForm)
        let localChoice = try reopenForm(busyForm.state).inspirationFormStyle(on: key, occasion: .casual)
        let mergedChoice = try reopenForm(incomingForm).inspirationFormStyle(on: key, occasion: .casual)
        precondition(localChoice == "复古" && mergedChoice == "复古", "local=\(String(describing: localChoice)) merged=\(String(describing: mergedChoice))")
        precondition(activity.count == 200 && activity.last?.hasSuffix("piece-205") == true && incomingForm.writeLog.count == 200)
        busyForm.state.tomorrowStyle = nil
        busyForm.logWrite("pref_style \(key) 不限")
        CloudSync.mergePlans(local: atSelection, into: &busyForm.state)
        let cleared = try reopenForm(busyForm.state)
        precondition(cleared.inspirationFormStyle(on: key, occasion: .casual) == nil)
        print("PASS: bounded log keeps dated manual choice on reopen and restore, clear remains clear")
        form.syncPlanDate()
        form.store.setPersonalization(false)
        form.store.state.profile.preferredStyleTags = [StyleTagEvidence(date: key, source: "photo", scene: "work", tags: StyleTagSet(styles: ["复古"]))]
        form.store.chainOccasion = .commute
        let otherDay = form.store.inspirationContext(date: "2099-01-01", occasion: .casual)
        form.store.state.tomorrowStyle = "极简"
        precondition(form.store.inspirationFormStyle(on: key, occasion: .commute) == nil)
        form.store.logWrite("pref_style \(key) 极简")
        precondition(otherDay == form.store.inspirationContext(date: "2099-01-01", occasion: .casual), "different day")
        precondition(form.store.inspirationFormStyle(on: key, occasion: .commute) == "极简")
        precondition(form.store.inspirationFormStyle(on: key, occasion: .casual) == nil)
        form.store.chainOccasion = nil
        form.store.state.plans[key] = original
        form.displayedPlan = original
        form.displayedInput = Input(items: form.store.state.items, dateKey: key)
        form.displayedRequest = form.request
        let formReason = "这套参考的风格包含当前表单里的「极简」。"
        let formLook = StylingPreviewResults.Look(ids: look.ids, reasons: [formReason])
        form.shadow = .init(looks: [formLook])
        form.offerAdoption(formLook)
        let pendingForm = form.proposal!
        form.store.state.tomorrowStyle = "复古"
        form.store.logWrite("pref_style \(key) 复古")
        form.adopt(pendingForm)
        let rejectedOldForm = form.store.plan == original && form.store.state.curations.isEmpty
        form.store.state.tomorrowStyle = "极简"
        form.store.logWrite("pref_style \(key) 极简")
        form.displayedRequest = form.request
        form.displayedPlan = form.store.plan
        form.offerAdoption(formLook)
        if let fresh = form.proposal { form.adopt(fresh) }
        let chosenForm = form.store.plan
        precondition(form.store.curation?.reason == formReason)
        form.store.state.tomorrowStyle = "复古"
        form.store.logWrite("pref_style \(key) 复古")
        precondition(form.store.curation?.reason != formReason)
        form.store.state.tomorrowStyle = nil
        let clearedOldReason = form.store.curation?.reason != formReason
        precondition(rejectedOldForm && clearedOldReason, "stale form rejected=\(rejectedOldForm), cleared reason=\(clearedOldReason)")
        precondition(form.store.plan == chosenForm && form.store.state.logs.isEmpty)
        print("PASS: explicit form change expires pending adoption and stale reason with learning off")
        let live = Screen()
        live.syncPlanDate()
        let syncedPlanDate = live.store.displayKey
        var changedPlan = DayPlan(date: syncedPlanDate, occasion: .commute, baseItemIds: look.ids)
        live.store.state.plans[syncedPlanDate] = changedPlan
        live.displayedRequest = live.request
        live.displayedOccasion = .commute
        live.offerTryOn(look.ids)
        let pending = live.proposedTryOn!
        live.displayedInput = Input(items: live.store.state.items, dateKey: syncedPlanDate)
        live.displayedPlan = changedPlan
        live.shadow = .init(looks: [look])
        live.store.v11.skipped["2099-10-02"] = ["shirt"]
        precondition(live.matches(pending))
        live.store.v11.skipped[syncedPlanDate] = ["shirt"]
        live.offerAdoption(look)
        precondition(!live.matches(pending) && live.proposal == nil && !live.isCurrent(pending.request),
                     "same-day item skip left stale try-on or adoption available")
        let filteredRequest = live.request
        live.store.v11.skipped[syncedPlanDate] = ["shirt", "shirt"]
        precondition(live.isCurrent(filteredRequest))
        live.store.v11.skipped.removeAll()
        precondition(!live.isCurrent(filteredRequest) && live.matches(pending))
        print("PASS: same-day item skip invalidates pending result, try-on and adoption; other date and duplicates ignored")
        changedPlan.lockedItemId = "other"
        live.store.state.plans[syncedPlanDate] = changedPlan
        let lockExpired = !live.matches(pending)
        let pinned = live.request
        changedPlan.intent = .sharp
        live.store.state.plans[syncedPlanDate] = changedPlan
        let intentExpired = !live.isCurrent(pinned)
        live.session = clock.session
        let overridden = live.request
        changedPlan.lockedItemId = nil
        live.store.state.plans[syncedPlanDate] = changedPlan
        precondition(live.isCurrent(overridden))
        changedPlan.recordSkip(look.ids.sorted())
        live.store.state.plans[syncedPlanDate] = changedPlan
        let skipExpired = !live.isCurrent(overridden)
        precondition(lockExpired && intentExpired && skipExpired,
                     "expired: lock=\(lockExpired) intent=\(intentExpired) skip=\(skipExpired)")
        precondition(live.session == clock.session && live.store.state.logs.isEmpty)
        print("PASS: same-date saved lock, intent, skip, pending try-on and local lock override")
        let current = sync.request
        let initial = sync.store.state
        var cloud = initial
        cloud.logs = [WearLog(date: "2001-01-01", itemIds: ["unrelated"])]
        sync.store.state = cloud
        precondition(sync.isCurrent(current) && sync.matches(savedTrial))
        cloud.items.removeLast()
        sync.store.state = cloud
        let removed = !sync.isCurrent(current) && !sync.matches(savedTrial)
        sync.store.state = initial
        sync.store.state.items[0].status = .dirty
        let poolChanged = !sync.isCurrent(current)
        sync.store.state = initial
        sync.store.setPersonalization(false)
        let stopped = !sync.isCurrent(current) && !sync.matches(savedTrial)
        sync.adopt(savedChoice)
        print("removed=\(removed) changed=\(poolChanged) stopped=\(stopped)")
        precondition(removed && poolChanged && stopped && sync.store.state.plans.isEmpty, "stale wardrobe or learning request")
        precondition(sync.session == clock.session)
        sync.store.state = initial
        sync.store.state.profile.portraitVersion += 1
        precondition(!sync.isCurrent(current))
        let weather = Screen()
        weather.syncPlanDate()
        weather.session = clock.session
        weather.store.state.plans[key] = original
        let unknown = weather.request
        var day = City(name: "测试", district: "", low: 18, high: 24, sky: "晴", wind: 1, forDate: key)
        weather.store.state.forecast = [day]
        let dry = weather.request
        weather.displayedRequest = dry
        weather.displayedInput = ui.displayedInput
        weather.displayedOccasion = .casual
        weather.shadow = ui.shadow
        weather.offerAdoption(look)
        weather.offerTryOn(look.ids)
        let oldChoice = weather.proposal!, oldTrial = weather.proposedTryOn!
        day.nowTemp = 21
        day.humidity = 101
        var other = day
        other.forDate = "2026-12-19"
        other.sky = "雨"
        weather.store.state.forecast = [other, day]
        precondition(weather.isCurrent(dry))
        day.sky = "雷阵雨"
        weather.store.state.forecast = [day]
        precondition(!weather.isCurrent(dry), "dry result still accepted after rain")
        precondition(unknown != dry && !weather.matches(oldTrial))
        weather.adopt(oldChoice)
        precondition(weather.store.state.plans[key] == original && weather.session == clock.session)
        let wet = weather.request
        day.humidity = 80
        weather.store.state.forecast = [day]
        precondition(!weather.isCurrent(wet))
        weather.store.state.forecast = [other]
        precondition(weather.request == unknown)
        print("PASS: effective forecast, unchanged metadata, other day, stale adoption and try-on")
        clock.store.instant.addTimeInterval(60)
        // A late result can arrive before the foreground or timeline callback.
        precondition(!clock.isCurrent(before) && !clock.matches(trial))
        clock.syncPlanDate()
        precondition(clock.request.date == "2026-12-19" && !clock.isCurrent(before))
        precondition(clock.session.skipped.isEmpty && clock.session.useSavedLock && clock.session.lockID == nil)
        precondition(clock.shadow == nil && clock.displayedInput == nil && clock.proposal == nil)
        precondition(!clock.confirmAdoption && !clock.confirmTryOn && clock.previewResult == nil && clock.requestedTryOn == nil)
        clock.session.lockID = "shoe"
        clock.session.useSavedLock = false
        clock.session.skip(look.ids)
        let tomorrowRequest = clock.request
        // The cloud supplies the form. An unrelated local plan log cannot date that form.
        let restoredForm = Screen()
        restoredForm.store.instant = clock.store.instant
        restoredForm.syncPlanDate()
        let nextKey = restoredForm.store.displayKey
        var savedForm = restoredForm.store.state
        savedForm.tomorrowStyle = "复古"
        var peerForm = savedForm
        peerForm.writeLog = ["100 pref_style \(nextKey) 复古"]
        var legacyForm = savedForm
        CloudSync.mergePlans(local: peerForm, into: &legacyForm)
        restoredForm.store.state = legacyForm
        let undated = restoredForm.store.inspirationFormStyle(on: nextKey, occasion: .casual)
        // Same-second taps in one saved form have an order, even after restoration.
        savedForm.writeLog = ["101 pref_style \(nextKey) 极简", "101 pref_style \(nextKey) 复古"]
        CloudSync.mergePlans(local: State(), into: &savedForm)
        restoredForm.store.state = savedForm
        restoredForm.store.instant = ISO8601DateFormatter().date(from: "2026-12-19T00:01:00+08:00")!
        restoredForm.syncPlanDate()
        let active = restoredForm.store.inspirationFormStyle(on: restoredForm.store.displayKey, occasion: .casual)
        precondition(undated == nil && active == "复古", "undated=\(String(describing: undated)), restored=\(String(describing: active))")
        precondition(restoredForm.store.inspirationFormStyle(on: key, occasion: .casual) == nil)
        let afterMidnight = restoredForm.store
        let chosenReason = "「衬衫」记录的风格「复古」与本次选择相符。"
        precondition(afterMidnight.adoptInspiration(date: nextKey, expected: nil, occasion: .casual, intent: nil,
            lock: "shoe", pieces: afterMidnight.state.items, reasons: [chosenReason]) == nil)
        precondition(afterMidnight.curation?.reason == chosenReason)
        let planned = afterMidnight.plannedIDs(nextKey)
        precondition(planned == ["shirt", "pants", "shoe"] && afterMidnight.plannedIDs(key) == nil)
        afterMidnight.state.tomorrowStyle = nil
        precondition(afterMidnight.curation?.reason != chosenReason && afterMidnight.plannedIDs(nextKey) == planned)
        precondition(afterMidnight.state.logs.isEmpty && afterMidnight.journalIDs(nextKey).isEmpty)
        print("PASS: restored form retains same-second selection across midnight without borrowing a peer date")
        clock.store.instant = ISO8601DateFormatter().date(from: "2026-12-19T00:01:00+08:00")!
        clock.syncPlanDate()
        precondition(clock.request == tomorrowRequest && clock.isCurrent(tomorrowRequest))
        clock.store.instant.addTimeInterval(86400)
        clock.syncPlanDate()
        precondition(clock.request.date == "2026-12-20" && !clock.isCurrent(tomorrowRequest))
        precondition(clock.store.state.plans.isEmpty && clock.store.state.logs.isEmpty)
        print("PASS: 19:59 → 20:00, midnight stable, next foreground, stale delivery and try-on fences")
        func blocked() {
            // Replay independent conflicts against the same displayed snapshot.
            let savedID = ui.refreshID
            defer { ui.refreshID = savedID }
            let plans = s.state.plans, logs = s.state.logs, curations = s.state.curations
            ui.adopt(proposal)
            precondition(s.state.plans == plans && s.state.logs == logs && s.state.curations == curations)
        }
        let earlier = s.instant; s.instant.addTimeInterval(60); blocked(); s.instant = earlier
        let originalID = ui.refreshID; ui.refreshID = UUID(); blocked(); ui.refreshID = originalID
        s.state.plans[key]?.worn = true; blocked()
        s.state.plans[key] = original
        s.state.logs = [WearLog(date: key, itemIds: ["old"])]; blocked(); s.state.logs = []
        s.state.plans[key]?.baseItemIds = ["other"]; blocked(); s.state.plans[key] = original
        s.state.items[0].status = .dirty; blocked(); s.state.items[0].status = .clean
        s.state.futurePlans = [FuturePlan(id: "calendar", date: key, text: "event", occasion: .casual)]; blocked(); s.state.futurePlans = []
        s.v11.skipped[key] = ["pants"]; blocked(); s.v11.skipped = [:]
        let partial = s.adoptInspiration(date: key, expected: original, occasion: .casual, intent: nil,
                                        lock: nil, pieces: Array(s.state.items.prefix(2)), reasons: [])
        precondition(partial != nil && s.state.plans[key] == original)
        ui.adoptionMessage = ""
        ui.adopt(proposal)
        let p = s.state.plans[key]!
        precondition(p.picked == true && p.solid == true && !p.worn && p.overrides.isEmpty && p.baseItemIds == look.ids)
        precondition(s.state.curations[s.curationKey(p)]?.reason == "实测理由")
        ui.adopt(proposal)
        precondition(s.state.plans[key] == p && s.state.logs.isEmpty && s.learning == 0 && s.dirt == 0 && s.milestones == 0)
        ui.confirmAdoption = false
        ui.displayedRequest = ui.request
        ui.offerAdoption(look)
        precondition(!ui.confirmAdoption && ui.proposal == nil, "unchanged adopted look reopened confirmation")
        precondition(ui.alreadyAdopted(look.ids))
        let sameScene = Screen()
        sameScene.syncPlanDate()
        sameScene.store.state.plans[key] = DayPlan(date: key, occasion: .casual, baseItemIds: ["old"])
        sameScene.store.state.plans[key]?.intent = .sharp
        sameScene.displayedPlan = sameScene.store.plan
        sameScene.displayedInput = ui.displayedInput
        sameScene.shadow = ui.shadow
        sameScene.displayedRequest = sameScene.request
        sameScene.offerAdoption(look)
        sameScene.adopt(sameScene.proposal!)
        precondition(sameScene.alreadyAdopted(look.ids) && sameScene.adoptionMessage.isEmpty)
        sameScene.confirmAdoption = false
        sameScene.store.state.items.append(Item(id: "other", slot: .top))
        let alternative = StylingPreviewResults.Look(ids: ["pants", "other", "shoe"])
        sameScene.shadow = .init(looks: [look, alternative])
        sameScene.displayedInput = Input(items: sameScene.store.state.items, dateKey: key)
        sameScene.displayedRequest = sameScene.request
        sameScene.offerAdoption(alternative)
        precondition(sameScene.confirmAdoption)
        let lateProposal = sameScene.proposal!
        sameScene.confirmAdoption = false
        sameScene.store.toggleWear()
        let confirmedWear = sameScene.store.state.logs
        precondition(confirmedWear.count == 1 && sameScene.store.plan?.worn == true)
        sameScene.adopt(lateProposal)
        precondition(sameScene.store.state.logs == confirmedWear && sameScene.store.plan?.baseItemIds == look.ids)
        sameScene.displayedRequest = sameScene.request
        sameScene.displayedPlan = sameScene.store.plan
        sameScene.offerAdoption(alternative)
        precondition(!sameScene.confirmAdoption && sameScene.proposal == nil, "worn date still offers replacement")
        sameScene.store.toggleWear()
        sameScene.displayedPlan = sameScene.store.plan
        sameScene.store.state.futurePlans = [FuturePlan(id: "event", date: key, text: "event", occasion: .casual)]
        sameScene.offerAdoption(alternative)
        precondition(!sameScene.confirmAdoption && sameScene.proposal == nil)
        sameScene.store.state.futurePlans = []
        sameScene.store.state.logs = confirmedWear
        sameScene.offerAdoption(alternative)
        precondition(!sameScene.confirmAdoption && sameScene.proposal == nil)
        sameScene.store.state.logs = []
        sameScene.offerAdoption(alternative)
        precondition(sameScene.confirmAdoption && sameScene.store.plan?.baseItemIds == look.ids)
        print("PASS: adoption, wear during confirmation, reopened worn date, calendar, log-only and restored action")
        precondition(!ui.alreadyAdopted(["shirt", "other", "shoe"]))
        let beforeEdit = s.state
        s.state.items[0].color = "#987654"
        precondition(!ui.alreadyAdopted(look.ids))
        ui.displayedRequest = ui.request
        ui.displayedInput = Input(items: s.state.items, dateKey: key)
        ui.offerAdoption(look)
        precondition(ui.confirmAdoption && ui.proposal != nil)
        s.state = beforeEdit
        print("PASS: verified adoption is inline, alternative and changed evidence remain actionable")
        let restored = try JSONDecoder().decode(DayPlan.self, from: JSONEncoder().encode(p))
        precondition(restored == p && s.isPicked(restored))
        s.state.plans[key] = restored
        let card = Store()
        card.state = s.state
        precondition(card.curation?.reason == "实测理由")
        precondition(card.homePanel(restored) == nil, "adopted card invokes legacy SixScore")
        let oldForm = Store()
        oldForm.state = card.state
        oldForm.state.curations[oldForm.curationKey(restored)]?.reason = formReason
        precondition(oldForm.curation?.reason != formReason && oldForm.plan == restored)
        let context = Store()
        context.state = card.state
        context.state.profile.bodyPhotos = ["other"]
        precondition(context.curation?.reason == "实测理由")
        context.state.profile.height = 165
        precondition(context.curation?.reason == "实测理由")
        precondition(!ProportionCalculator.from(context.state.profile).legMeasured)
        for raw in ["-90", "9.0", "90.5", "8-9"] {
            context.state.profile.legLengthCm = MeasurementEntry.number(raw)
            precondition(!ProportionCalculator.from(context.state.profile).legMeasured,
                         "invalid length became measured: \(raw) -> \(String(describing: context.state.profile.legLengthCm))")
            precondition(context.curation?.reason == "实测理由")
        }
        precondition(MeasurementEntry.number("90厘米") == 90 && MeasurementEntry.number("90") == 90)
        context.state.profile.legLengthCm = MeasurementEntry.number(" 90.0 cm ")
        print("PASS: pasted whole centimeters retained, invalid input cannot invent leg evidence")
        let measuredProfile = try JSONDecoder().decode(Profile.self, from: JSONEncoder().encode(context.state.profile))
        let proportion = ProportionCalculator.from(measuredProfile)
        precondition(proportion.legMeasured && proportion.legStatus == "short")
        var recordedDress = Item(id: "high-dress", slot: .top, isOnePiece: true)
        recordedDress.waistRise = "high"
        precondition(LegacyItemAdapter.project(recordedDress).waistRise == "high")
        recordedDress.isOnePiece = false
        precondition(LegacyItemAdapter.project(recordedDress).waistRise == nil)
        print("PASS: decoded manual proportion and recorded dress waist, ordinary top excluded")
        precondition(context.curation?.reason != "实测理由")
        context.state = card.state
        context.state.profile.preferredStyleTags = [StyleTagEvidence(date: key, source: "photo", scene: "work", tags: StyleTagSet(styles: ["极简"]))]
        let profileData = try JSONEncoder().encode(context.state.profile)
        context.state.profile = try JSONDecoder().decode(Profile.self, from: profileData)
        precondition(context.makeStyleTracks(recordedMaterialsOnly: true)?.track(for: key).personalTags.styles == ["极简"])
        precondition(context.curation?.reason != "实测理由")
        context.state = card.state
        context.state.commuteMode = "骑行"
        precondition(context.curation?.reason != "实测理由")
        context.state = card.state
        context.setPersonalization(false)
        precondition(context.curation?.reason != "实测理由", "learning disabled but learned reason still visible")
        precondition(context.plan == restored && context.state.logs.isEmpty)
        context.state = card.state
        let clear = City(name: "样本", district: "", low: 18, high: 24, sky: "晴", wind: 1, forDate: key)
        context.state.forecast = [clear]
        let samePieces = look.ids.compactMap { context.itemsById[$0] }
        precondition(context.adoptInspiration(date: key, expected: restored, occasion: restored.occasion,
            intent: restored.intent, lock: nil, pieces: samePieces, reasons: ["晴天理由"]) == nil)
        precondition(context.curation?.reason == "晴天理由")
        context.state.forecast[0].nowTemp = 19
        precondition(context.curation?.reason == "晴天理由")
        context.state.forecast[0].sky = "小雨"
        precondition(context.curation?.reason != "晴天理由" && context.plan == restored)
        print("PASS: learning off, style, measured cue, travel, rain, photo and hourly controls")
        let journey = Store()
        journey.state = card.state
        journey.state.commuteMode = "骑行"
        journey.state.forecast = [clear]
        journey.state.forecast[0].sky = "小雨"
        journey.state.items[2].tags = ["stiletto"]
        journey.state.items[2].material = "麂皮"
        let warning = "骑行踩踏不便，麂皮留意沾水"
        let journeyItems = look.ids.compactMap { journey.itemsById[$0] }
        precondition(journey.adoptInspiration(date: key, expected: restored, occasion: restored.occasion,
            intent: restored.intent, lock: nil, pieces: journeyItems, reasons: [warning]) == nil)
        precondition(journey.curation?.reason == warning)
        journey.state.items[2].img = "changed-photo"
        journey.state.items[2].tags.append("unrelated")
        journey.state.logs.append(WearLog(date: "2001-01-01", itemIds: ["old"]))
        precondition(journey.curation?.reason == warning)
        let savedJourney = journey.state
        for field in ["material", "weather", "mode", "heel", "otherDay"] {
            journey.state = savedJourney
            switch field {
            case "material": journey.state.items[2].material = "皮革"
            case "weather": journey.state.forecast[0].sky = "晴"
            case "mode": journey.state.commuteMode = "开车"
            case "otherDay": journey.state.forecast[0].forDate = "2001-01-01"
            default:
                var updated = journey.state.items[2]
                updated.tags = []
                journey.updateItem(updated)
            }
            precondition(journey.plan == restored && journey.state.logs == savedJourney.logs)
            precondition(journey.plannedIDs(key) == ["shirt", "pants", "shoe"])
            precondition(journey.curation?.reason.contains("无法核实") == true, "stale home warning: \(field)")
            let reason = journey.curation?.reason ?? ""
            print("SHOE RISK", field, reason)
            precondition(reason.contains("沾水") == !["material", "weather", "otherDay"].contains(field)
                         && reason.contains("踩踏") == !["mode", "heel"].contains(field),
                         "lost current shoe risk after \(field): \(reason)")
        }
        journey.state = savedJourney
        journey.state.forecast = []
        precondition(journey.adoptInspiration(date: key, expected: restored, occasion: restored.occasion,
            intent: restored.intent, lock: nil, pieces: look.ids.compactMap { journey.itemsById[$0] }, reasons: ["仅骑行"]) == nil)
        journey.state.forecast = savedJourney.forecast
        let freshAdvice = journey.curation?.reason ?? ""
        precondition(freshAdvice.contains("沾水") && freshAdvice.contains("踩踏") && !freshAdvice.contains("仅骑行"))
        precondition(journey.plan == restored && journey.state.logs == savedJourney.logs)
        print("PASS: adopted shoe risks follow current trip and dated forecast independently")
        journey.state.forecast = []
        journey.toggleWear(key)
        precondition(journey.plan?.worn == true)
        let recordedLogs = journey.state.logs
        for flag in [true, false] { // A merged wear log can precede the plan flag.
            journey.state.plans[key]?.worn = flag
            journey.state.forecast = savedJourney.forecast
            journey.state.commuteMode = "开车"
            precondition(journey.plannedIDs(key) == nil && journey.state.logs == recordedLogs)
            precondition(journey.curation?.reason.contains("沾水") != true, "late rain advice on recorded day, worn=\(flag)")
        }
        print("PASS: logged day suppresses late advice even before plan flag arrives")
        // Recreate the previous v2 digest (no heel bit) with the old encoding.
        journey.state = savedJourney
        let oldEncoder = JSONEncoder()
        oldEncoder.outputFormatting = [.sortedKeys]
        let oldPieces = LegacyItemAdapter.project(journeyItems).sorted { $0.id < $1.id }
        let oldData = try oldEncoder.encode(oldPieces)
        let previousContext = journey.inspirationContext(date: key, occasion: restored.occasion)!
        journey.state.curations[journey.curationKey(restored)]?.inspirationStamp =
            "v2-" + Store.stableHash(previousContext + String(decoding: oldData, as: UTF8.self))
        journey.state.items[2].tags = []
        precondition(journey.curation?.reason.contains("无法核实") == true && journey.plan == restored)
        for mode in ["步行", "开车"] {
            journey.state = savedJourney
            journey.state.commuteMode = mode
            journey.state.commuteLength = "1小时以上"
            journey.state.items[2].tags = []
            let regular = look.ids.compactMap { journey.itemsById[$0] }
            precondition(journey.adoptInspiration(date: key, expected: restored, occasion: .commute,
                intent: restored.intent, lock: nil, pieces: regular, reasons: ["原有理由"]) == nil)
            precondition(journey.curation?.reason == "原有理由")
            journey.state.items[2].styleName = "细跟"
            precondition((journey.curation?.reason == "原有理由") == (mode == "开车"))
        }
        print("PASS: old stamp fallback, walking styleName change and driving control")
        print("PASS: same-ID heel, material, date weather and mode invalidate only the reason")
        var cloudOnly = State()
        let adoptedKey = card.curationKey(restored)
        CloudSync.mergePlans(local: card.state, into: &cloudOnly)
        precondition(cloudOnly.plans[key] == restored)
        precondition(cloudOnly.curations[adoptedKey] == card.state.curations[adoptedKey], "merge lost local adopted reason")
        context.state = cloudOnly
        precondition(context.curation?.reason == "实测理由")
        context.state.personalization = false
        precondition(context.curation?.reason != "实测理由")
        var conflict = State()
        conflict.plans[key] = original
        conflict.writeLog = card.state.writeLog // Tied clocks still prefer the cloud.
        var stalePeer = State()
        stalePeer.plans[key] = original
        stalePeer.writeLog = ["100 routine \(key) old"]
        var tiedChoice = card.state
        tiedChoice.writeLog = ["100 routine \(key) old", "100 adopt \(key)"]
        var automatic = stalePeer
        automatic.plans[key] = DayPlan(date: key, occasion: .commute, baseItemIds: ["old"])
        automatic.plans[key]?.source = "routine"
        func mergedDay(_ local: State, _ cloud: State) -> DayPlan? {
            var result = cloud
            CloudSync.mergePlans(local: local, into: &result)
            return result.plans[key]
        }
        precondition(mergedDay(tiedChoice, automatic) == restored, "same-second routine erased confirmed adoption")
        precondition(mergedDay(automatic, tiedChoice) == restored)
        var pickedPeer = automatic
        pickedPeer.plans[key]?.picked = true
        pickedPeer.writeLog.append("100 pick \(key)")
        precondition(mergedDay(tiedChoice, pickedPeer) == pickedPeer.plans[key])
        precondition(mergedDay(pickedPeer, tiedChoice) == restored)
        precondition(mergedDay(pickedPeer, automatic) == pickedPeer.plans[key])
        var ambiguous = automatic
        ambiguous.writeLog.append("100 reject \(key)")
        precondition(mergedDay(tiedChoice, ambiguous) == ambiguous.plans[key])
        var recordedPeer = automatic
        recordedPeer.logs = [WearLog(date: key, itemIds: ["old"])]
        precondition(mergedDay(tiedChoice, recordedPeer) == recordedPeer.plans[key])
        var undatedChoice = tiedChoice, legacyRoutine = automatic
        undatedChoice.writeLog = ["adopt \(key)"]
        legacyRoutine.writeLog = []
        precondition(mergedDay(undatedChoice, legacyRoutine) == legacyRoutine.plans[key])
        print("PASS: same-second explicit vs routine, two picks, ambiguous rejection, wear and undated legacy tie")
        let screenA = Screen()
        screenA.syncPlanDate()
        screenA.store.state = stalePeer
        screenA.store.state.plans[key]?.lockedItemId = "shoe"
        let lockedRequest = screenA.request
        var unlocked = stalePeer
        unlocked.writeLog.append("101 tomorrow \(key) pants+shirt+shoe")
        CloudSync.mergePlans(local: screenA.store.state, into: &unlocked)
        screenA.store.state = unlocked
        precondition(lockedRequest.effectiveLock == "shoe" && screenA.request.effectiveLock == nil)
        print("PASS: merged later unlocked daily plan reaches open preview")
        var remote = card.state
        CloudSync.mergePlans(local: stalePeer, into: &remote)
        precondition(remote.plans[key] == restored, "older routine replaced newer cloud adoption")
        var reverse = stalePeer
        CloudSync.mergePlans(local: card.state, into: &reverse)
        precondition(reverse.plans[key] == restored && reverse.curations[adoptedKey]?.reason == "实测理由")
        var wornCloud = stalePeer
        wornCloud.plans[key]?.worn = true
        wornCloud.logs = [WearLog(date: key, itemIds: ["old"])]
        CloudSync.mergePlans(local: card.state, into: &wornCloud)
        precondition(wornCloud.plans[key]?.worn == true && wornCloud.logs.first?.itemIds == ["old"])
        let rejecting = Store()
        // A synced WearLog can predate the plan.worn flag. Profile's re-roll
        // must not turn that day's already recorded selection into a rejection.
        let logged = Store()
        logged.state = card.state
        logged.state.logs = [WearLog(date: key, itemIds: look.ids)]
        let beforeRecorded = logged.state.plans[key]
        let recordedWrites = logged.state.writeLog
        precondition(beforeRecorded?.worn == false && logged.rejectablePlan(on: key) == nil)
        logged.rejectToday()
        precondition(logged.state.plans[key] == beforeRecorded && logged.state.writeLog == recordedWrites,
                     "recorded day was replaced and marked skipped")
        precondition(logged.state.logs.map(\.itemIds) == [look.ids] && logged.learning == 0)
        logged.instant.addTimeInterval(60)
        let nextDate = logged.displayKey
        precondition(nextDate != key)
        logged.state.plans[nextDate] = DayPlan(date: nextDate, occasion: .casual, baseItemIds: look.ids)
        precondition(logged.rejectablePlan(on: nextDate) != nil)
        logged.rejectToday()
        precondition(logged.plan?.rejected == [look.ids.sorted()] && logged.state.plans[key] == beforeRecorded)
        precondition(logged.state.logs.count == 1 && logged.learning == 0)
        print("PASS: recorded day cannot be rerolled; next plan skip remains independent")
        rejecting.state = card.state
        rejecting.state.writeLog = stalePeer.writeLog
        rejecting.rejectToday()
        let opened = Screen()
        opened.syncPlanDate()
        opened.store.state = stalePeer
        let beforeSkip = opened.request
        var skipCloud = rejecting.state
        CloudSync.mergePlans(local: stalePeer, into: &skipCloud)
        opened.store.state = skipCloud
        precondition(!opened.isCurrent(beforeSkip) && opened.request.rejected.contains(look.ids.sorted()))
        var peer = stalePeer
        // Same date, occasion and rejection count, but an independent rejection.
        var otherPlan = rejecting.plan!
        otherPlan.rejected = [["different"]]
        peer.plans[key] = otherPlan
        let activeKey = rejecting.curationKey(otherPlan)
        let losingChoice = card.state.curations[adoptedKey]!
        peer.choiceSets[activeKey] = [losingChoice]
        peer.curations[activeKey] = losingChoice
        CloudSync.mergePlans(local: rejecting.state, into: &peer)
        precondition(peer.choiceSets[activeKey] == nil && peer.curations[activeKey] == nil,
                     "losing device restored rejected choice via same-count cache")
        precondition(peer.plans[key]?.rejected == skipCloud.plans[key]?.rejected && peer.logs.isEmpty)
        print("PASS: bidirectional adoption and rejection, open request expiry, cloud wear protection")
        CloudSync.mergePlans(local: card.state, into: &conflict)
        precondition(conflict.plans[key] == original && conflict.curations[adoptedKey] == nil)
        var unrelated = card.state
        unrelated.curations[adoptedKey]?.ids = ["wrong"]
        var mismatchCloud = State()
        CloudSync.mergePlans(local: unrelated, into: &mismatchCloud)
        precondition(mismatchCloud.plans[key] == restored && mismatchCloud.curations[adoptedKey] == nil)
        print("PASS: local-only adoption, synchronized learning change, cloud conflict, mismatched IDs")
        let fitting = Store()
        fitting.state = card.state
        fitting.state.profile.portraitInfo = PortraitInfo(faceShape: "", hair: "", hairLength: "", body: "", undertone: "warm")
        let warmKey = fitting.tryOnKey(look.ids)
        fitting.state.profile.skinTone = "cool"
        let coolKey = fitting.tryOnKey(look.ids)
        precondition(!fitting.currentDayTryOn(warmKey), "manual correction reused warm try-on")
        fitting.state.profile.portraitInfo?.undertone = "neutral"
        precondition(fitting.currentDayTryOn(coolKey))
        fitting.state.profile.skinTone = nil
        precondition(!fitting.currentDayTryOn(coolKey))
        print("PASS: adopted try-on follows effective skin correction, observation and clear")
        fitting.state = card.state
        do {
            let previous = fitting.state.items[0]
            var top = previous
            top.name = "宽松白衬衫"
            top.structure = "crisp"
            fitting.updateItem(top)
            let shown = fitting.items()
            let old = fitting.tryOnKey(look.ids)
            fitting.state.tryOns[old] = "structured-image"
            let before = TryOnDetail.materialLine([top])
            top.structure = "soft"
            fitting.updateItem(top)
            let after = TryOnDetail.materialLine([top])
            precondition(before?.contains("crisp sharp") == true && after?.contains("soft fluid") == true)
            precondition(!Store.matchesDisplayedPieces(fitting.items(), shown))
            let fresh = fitting.tryOnKey(look.ids)
            precondition(old != fresh && !fitting.currentDayTryOn(old) && fitting.state.tryOns[fresh] == nil,
                         "structure change reused old try-on: \(before!) -> \(after!)")
            precondition(fitting.state.tryOns[old] == "structured-image" && fitting.plan == restored)
            top.materialFeel = "drape"
            fitting.updateItem(top)
            let manual = fitting.tryOnKey(look.ids)
            top.structure = "crisp"
            fitting.updateItem(top)
            precondition(fitting.tryOnKey(look.ids) == manual)
            print("PASS: structure change expires old try-on, manual override and history remain intact")
            fitting.state = card.state
        }
        let imageKey = fitting.tryOnKey(look.ids)
        fitting.state.tryOns[imageKey] = "synthetic-old"
        fitting.state.items[0].color = "#112233"
        precondition(fitting.state.tryOns[fitting.tryOnKey(look.ids)] == nil, "old fitting reused for recolored shirt")
        precondition(!fitting.currentDayTryOn(imageKey))
        fitting.state = card.state
        precondition(fitting.tryOnKey(look.ids.reversed()) == imageKey)
        fitting.state.items[0].img = "changed-shirt"
        precondition(!fitting.currentDayTryOn(imageKey))
        fitting.state = card.state
        fitting.state.profile.bodyPhotos = ["new-person-ref"]
        let replacement = fitting.tryOnKey(look.ids)
        precondition(replacement != imageKey && fitting.currentDayTryOn(replacement))
        precondition(!replacement.contains("new-person-ref"))
        let wornLook = WearLog(date: key, itemIds: look.ids)
        precondition(fitting.journalTryOn(wornLook) == nil)
        fitting.state.tryOns[replacement] = "new"
        precondition(fitting.journalTryOn(wornLook) == "new")
        fitting.state.items.append(Item(id: "other", slot: .bag))
        precondition(fitting.currentDayTryOn(replacement))
        fitting.state.plans[key]?.source = "daily"
        fitting.state.plans[key] = DayPlan(date: key, occasion: .commute, baseItemIds: look.ids)
        fitting.state.tryOns = [:]
        let dailyKey = fitting.tryOnKey(look.ids)
        fitting.state.tryOns[dailyKey] = "daily-image"
        let priorDay = "2026-12-17"
        fitting.state.plans[priorDay] = DayPlan(date: priorDay, occasion: .commute, baseItemIds: look.ids)
        let priorKey = fitting.tryOnKey(look.ids, date: priorDay)
        fitting.state.tryOns[priorKey] = "prior-image"
        precondition(fitting.reusableTryOn(for: dailyKey) == "prior-image")
        let dailyInputs = fitting.state
        var reused = [String]()
        for change in ["color", "photo", "portrait", "scene", "material"] {
            switch change {
            case "color": fitting.state.items[0].color = "#112233"
            case "photo": fitting.state.items[0].img = "changed"
            case "portrait": fitting.state.profile.bodyPhotos = ["B"]
            case "scene": fitting.state.plans[key]?.occasion = .casual
            default: fitting.state.items[0].material = "linen"
            }
            let live = fitting.tryOnKey(look.ids)
            if fitting.availableTryOn(live) != nil { reused.append("today-" + change) }
            if fitting.reusableTryOn(for: live) != nil { reused.append("prior-" + change) }
            precondition(fitting.journalTryOn(WearLog(date: priorDay, itemIds: look.ids)) == "prior-image")
            fitting.state = dailyInputs
        }
        precondition(reused.isEmpty, reused.joined(separator: ","))
        fitting.state.plans[key]?.occasionText = "面试"
        fitting.state.plans[priorDay]?.occasionText = "面试"
        fitting.state.tryOns[fitting.tryOnKey(look.ids, date: priorDay)] = "interview"
        precondition(fitting.reusableTryOn(for: fitting.tryOnKey(look.ids)) == nil)
        fitting.state = dailyInputs
        fitting.state.items[0].img = "changed"
        precondition(!fitting.currentDayTryOn(dailyKey))
        precondition(fitting.isPicked(fitting.plan!), "editing the shirt lost the daily selection")
        fitting.state = dailyInputs
        fitting.state.tryOns = [priorKey: "prior-image"]
        precondition(!fitting.isPicked(fitting.plan!), "prior day incorrectly settles today")
        fitting.state.tryOns = [key + "|v0|pants,shirt,shoe": "legacy"]
        precondition(fitting.isPicked(fitting.plan!) && fitting.availableTryOn(dailyKey) == nil)
        print("PASS: adopted and daily input stamps, cross-day match, scene exclusion, historical image and legacy choice")
        let edit = Store()
        edit.state = card.state
        var shirt = edit.state.items[0]
        shirt.img = "new-synthetic-photo"
        edit.updateItem(shirt)
        edit.state.items.append(Item(id: "unrelated", slot: .top))
        edit.state.logs.append(WearLog(date: "2001-01-01", itemIds: ["unrelated"]))
        precondition(edit.curation?.reason == "实测理由")
        for field in ["color", "material", "fit"] {
            var changed = shirt
            switch field {
            case "color": changed.color = "#111111"; changed.colorName = "黑色"
            case "material": changed.material = "羊毛"
            default: changed.fit = "loose"
            }
            if field == "material" {
                var cloud = edit.state
                cloud.items[0] = changed
                edit.state = cloud
            } else { edit.updateItem(changed) }
            precondition(edit.curation?.reason != "实测理由", "stale reason: \(field)")
            precondition(edit.plan == restored)
            edit.updateItem(shirt)
            precondition(edit.curation?.reason == "实测理由")
        }
        let cacheKey = edit.curationKey(restored)
        let originalChoice = edit.state.curations[cacheKey]!
        let data = try JSONEncoder().encode(originalChoice)
        edit.state.curations[cacheKey] = try JSONDecoder().decode(Curation.self, from: data)
        precondition(edit.curation?.reason == "实测理由")
        let legacyChoice = try JSONDecoder().decode(Curation.self, from: Data(#"{"ids":["pants","shirt","shoe"],"reason":"old","finishing":[],"byAI":false}"#.utf8))
        edit.state.curations[cacheKey] = legacyChoice
        precondition(edit.curation?.reason.contains("无法核实") == true && edit.plan == restored)
        let reselected = look.ids.compactMap { edit.itemsById[$0] }
        precondition(edit.adoptInspiration(date: key, expected: restored, occasion: restored.occasion, intent: restored.intent, lock: nil, pieces: reselected, reasons: ["重新采用"]) == nil)
        precondition(edit.curation?.reason == "重新采用")
        print("PASS: color, material sync, fit, photo/history, legacy decode, explicit re-adoption")
        var daily = restored
        daily.source = "daily"
        card.state.plans[key] = daily
        card.state.curations[card.curationKey(daily)] = legacyChoice
        precondition(card.curation?.reason == "old")
        precondition(card.homePanel(daily)?.sorted() == look.ids.sorted())
        var swapped = restored
        swapped.overrides["top"] = "other"
        card.state.items.append(Item(id: "other", slot: .top))
        card.state.plans[key] = swapped
        precondition(card.homePanel(swapped) == nil && card.curation?.reason == "fresh")
        card.state.plans[key] = restored
        card.state.items.removeAll { $0.id == "shoe" }
        precondition(card.homePanel(restored) == nil && card.curation == nil)
        print("PASS: adopted, swapped and deleted items keep legacy panel off; daily retains SixScore")
        s.setPersonalization(false)
        s.setPersonalization(true)
        precondition(s.state.plans[key] == restored, "learning toggle overwrote adopted plan")
        s.toggleWear()
        precondition(s.state.logs.map(\.itemIds) == [["shirt", "pants", "shoe"]] && s.learning == 1 && s.dirt == 1)
        blocked()
        let calendar = Screen()
        let evening = calendar.store
        evening.state.profile.portraitVersion = 3
        evening.instant.addTimeInterval(60)
        let dress = Item(id: "dress", slot: .top, isOnePiece: true)
        evening.state.items = [dress, s.state.items[2]]
        func adoptNew(_ lock: String?) -> String? {
            evening.adoptInspiration(date: evening.displayKey, expected: nil, occasion: .casual, intent: nil,
                                    lock: lock, pieces: evening.state.items, reasons: [])
        }
        precondition(adoptNew("missing") != nil && evening.state.plans.isEmpty)
        precondition(adoptNew("dress") == nil && evening.state.plans[key] == nil)
        precondition(evening.state.plans[evening.displayKey]?.baseItemIds == ["dress", "shoe"])
        precondition(evening.state.logs.isEmpty && evening.learning == 0)
        precondition(s.displayKey == key && evening.displayKey == "2026-12-19")
        let tomorrow = evening.displayKey
        evening.state.plans[key] = DayPlan(date: key, occasion: .casual, baseItemIds: ["dress", "shoe"])
        let targetDay = DateKey.date(tomorrow)!
        let untouched = evening.state.plans
        calendar.open(key: tomorrow, day: targetDay)
        precondition(calendar.path == [.day(tomorrow)] && calendar.addingDate == nil)
        precondition(evening.plannedIDs(tomorrow) == evening.items().map(\.id))
        precondition(evening.plannedIDs(key) == nil && evening.journalIDs(tomorrow).isEmpty)
        evening.state.futurePlans = [FuturePlan(id: "existing", date: tomorrow, text: "event", occasion: .casual)]
        calendar.open(key: tomorrow, day: targetDay)
        precondition(calendar.path.last == .plan("existing") && evening.plannedIDs(tomorrow) == nil)
        evening.state.futurePlans = []
        evening.state.journal = [JournalEntry(date: tomorrow)]
        precondition(evening.plannedIDs(tomorrow) == nil)
        evening.state.journal = []
        evening.state.logs = [WearLog(date: tomorrow, itemIds: ["shoe"])]
        precondition(evening.plannedIDs(tomorrow) == nil && evening.journalIDs(tomorrow) == ["shoe"])
        evening.state.logs = []
        precondition(evening.state.plans == untouched && evening.learning == 0 && evening.dirt == 0)
        let agenda = FuturePlan(id: "later", date: tomorrow, text: "event", occasion: .commute,
                                outfits: [["other"], ["second", "shoe"]])
        func collision() throws -> Store {
            let fresh = Store()
            fresh.instant = evening.instant
            fresh.state.items = evening.state.items + [Item(id: "second", slot: .top, isOnePiece: true)]
            fresh.state.plans = try JSONDecoder().decode([String:DayPlan].self, from: JSONEncoder().encode(untouched))
            fresh.state.futurePlans = try JSONDecoder().decode([FuturePlan].self, from: JSONEncoder().encode([agenda]))
            return fresh
        }
        let midnight = ISO8601DateFormatter().date(from: "2026-12-19T00:01:00+08:00")!
        do {
            let store = try collision()
            store.state.plans[tomorrow] = nil
            store.state.futurePlans[0].outfits = [["dress", "shoe"], ["second", "shoe"]]
            let plan = store.state.futurePlans[0]
            let saved = store.state.plans[plan.date]
            var page = 0
            // FUTURE_SELECTION
            var selectionError: String?
            func tap() { // FUTURE_TAP
            }
            let imageKey = store.futureTryOnKey(plan, pieces: store.futurePieces(plan, index: 0)!)
            store.beforeResult = { $0.state.futurePlans[0].outfits.reverse() }
            await store.drawFutureTryOn(plan, index: 0, expectedKey: imageKey)
            tap()
            precondition(selectionError != nil && store.state.futurePlans[0].chosen == nil && store.state.tryOns.isEmpty)
            store.state.futurePlans[0] = plan
            var stale = [String]()
            let original = store.state
            for change in ["color", "material", "category"] {
                store.state = original
                let home = Store()
                let card = Curation(ids: ["shirt", "pants", "shoe"], reason: "test", finishing: [], byAI: false)
                let shown = DayPlan(date: home.displayKey, occasion: .casual, baseItemIds: card.ids)
                home.state.plans[shown.date] = shown
                home.state.choiceSets[home.curationKey(shown)] = [card]
                let displayed = home.state.items
                func edit(_ s: Store) {
                    switch change {
                    case "color": s.state.items[0].color = "#011223"
                    case "material": s.state.items[0].material = "羊毛"
                    default: s.state.items[1].kind = "new-category"
                    }
                }
                store.beforeResult = edit
                await store.drawFutureTryOn(plan, index: 0, expectedKey: imageKey)
                tap()
                if selectionError == nil { stale.append("calendar-" + change) }
                edit(home)
                if home.pickChoice(0, expected: shown, choice: card, displayed: displayed) || home.learning != 0 { stale.append("home-" + change) }
                home.state.items = displayed
                home.state.items[0].img = "new-thumbnail"
                home.state.logs = [WearLog(date: "2026-12-10", itemIds: ["shirt"])]
                precondition(home.picks == 0 && home.pickChoice(0, expected: shown, choice: card, displayed: displayed))
            }
            precondition(stale.isEmpty, "accepted stale evidence: " + stale.joined(separator: ","))
            print("PASS: same-ID Home and calendar color, material and category edits, harmless thumbnail and past wear")
            store.state = original
            store.beforeResult = nil
            await store.drawFutureTryOn(plan, index: 0, expectedKey: imageKey)
            precondition(store.state.futurePlans[0].tryOns.first == "fixture-only")
            tap()
            precondition(selectionError == nil, "image completion invalidated unchanged calendar choice")
            store.state.futurePlans[0] = plan
            page = 1
            tap()
            precondition(store.state.futurePlans[0].chosen == 0, "button read a later page instead of the displayed outfit")
            precondition(store.state.logs.isEmpty && store.learning == 0 && store.state.plans[tomorrow] == nil)
            print("PASS: calendar tap rejects replacement, accepts image-only update and retains rendered index")
        }
        let preserved = try collision()
        preserved.instant = midnight
        preserved.restart()
        print("Unchosen at restart:", preserved.plan?.baseItemIds ?? [])
        precondition(preserved.plan == untouched[tomorrow], "calendar fallback overwrote explicit adoption")
        preserved.state.futurePlans[0].chosen = 1 // no evidence of ordering after sync
        preserved.restart()
        precondition(preserved.plan == untouched[tomorrow] && preserved.state.logs.isEmpty)
        let changed = try collision()
        let baseline = changed.plan
        var stalePreview = agenda
        stalePreview.outfits.reverse()
        precondition(changed.chooseFuture(stalePreview, index: 1, expected: baseline, displayed: changed.futurePieces(stalePreview, index: 1) ?? []) != nil)
        precondition(changed.chooseFuture(agenda, index: 1, expected: nil, displayed: changed.futurePieces(agenda, index: 1) ?? []) != nil)
        precondition(changed.chooseFuture(agenda, index: 0, expected: baseline, displayed: changed.futurePieces(agenda, index: 0) ?? []) != nil)
        precondition(changed.plan == baseline && changed.state.futurePlans[0].chosen == nil)
        precondition(changed.chooseFuture(agenda, index: 1, expected: baseline, displayed: changed.futurePieces(agenda, index: 1) ?? []) == nil)
        precondition(changed.plan?.baseItemIds == agenda.outfits[1] && changed.state.futurePlans[0].chosen == 1)
        let selected = changed.plan
        changed.instant = midnight
        changed.restart()
        changed.restart()
        precondition(changed.plan == selected && selected?.picked == true && selected?.worn == false)
        precondition(changed.learning == 0 && changed.dirt == 0 && changed.state.logs.isEmpty)
        let recorded = try collision()
        recorded.instant = midnight
        recorded.toggleWear()
        let worn = recorded.plan, logs = recorded.state.logs
        precondition(recorded.chooseFuture(agenda, index: 1, expected: worn, displayed: recorded.futurePieces(agenda, index: 1) ?? []) != nil)
        recorded.restart()
        precondition(recorded.plan == worn && recorded.state.logs == logs && recorded.state.futurePlans[0].chosen == nil)
        let logOnly = try collision()
        logOnly.instant = midnight
        logOnly.state.logs = logs
        logOnly.state.plans[tomorrow] = nil
        logOnly.restart()
        precondition(logOnly.plan == nil && logOnly.state.logs == logs)
        let legacyDay = try collision()
        legacyDay.instant = midnight
        legacyDay.state.plans[tomorrow] = nil
        legacyDay.restart()
        var failures = [String]()
        func checkDay(_ store: Store, _ ids: [String]?, _ label: String) {
            store.instant = midnight
            store.restart()
            store.restart()
            if store.plan?.baseItemIds != ids {
                failures.append(label + "=" + (store.plan?.baseItemIds ?? []).joined(separator: ","))
            }
            precondition(store.state.logs.isEmpty && store.learning == 0 && store.dirt == 0)
        }
        checkDay(legacyDay, nil, "deleted default")
        func scheduled(_ ids: [String]) throws -> Store {
            let x = try collision()
            x.state.plans[tomorrow] = nil
            x.state.items.append(Item(id: "bag", slot: .bag))
            x.state.futurePlans[0].outfits[1] = ids
            let fp = x.state.futurePlans[0]
            precondition(x.chooseFuture(fp, index: 1, expected: nil, displayed: x.futurePieces(fp, index: 1) ?? []) == nil)
            x.state.futurePlans = try JSONDecoder().decode([FuturePlan].self, from: JSONEncoder().encode(x.state.futurePlans))
            return x
        }
        let complete = ["second", "shoe", "bag"]
        var activationErrors = [String]()
        for path in ["restore", "sync"] {
            let restored = try scheduled(complete)
            let first = DayPlan(date: tomorrow, occasion: agenda.occasion, occasionText: agenda.text,
                                baseItemIds: ["dress", "shoe"], picked: true)
            restored.state.plans[tomorrow] = first
            restored.state.futurePlans[0].outfits[0] = first.baseItemIds
            restored.instant = midnight
            if path == "sync" {
                var incoming = restored.state
                incoming.plans = [:]
                CloudSync.mergePlans(local: restored.state, into: &incoming)
                restored.state = incoming
                restored.resumeMerged()
            } else {
                restored.state.plans = try JSONDecoder().decode([String:DayPlan].self, from: JSONEncoder().encode(restored.state.plans))
                restored.restart()
            }
            if restored.plan?.baseItemIds != complete {
                activationErrors.append("\(path): \(restored.plan?.baseItemIds ?? [])")
                continue
            }
            precondition(restored.plan?.picked == true && !restored.mayAutoReplace(tomorrow))
            restored.state.plans[tomorrow]?.makeupId = "manual"
            restored.state.futurePlans[0].text = "renamed"
            let prior = restored.plan
            restored.restart()
            restored.resumeMerged()
            precondition(restored.plan == prior && restored.state.logs.isEmpty)
            restored.state.futurePlans[0].chosen = nil
            restored.restart()
            precondition(restored.plan == prior, "implicit suggestion displaced a confirmed choice")
        }
        let matching = try scheduled(complete)
        matching.instant = midnight
        matching.state.plans[tomorrow] = DayPlan(date: tomorrow, occasion: agenda.occasion,
                                                 baseItemIds: complete, makeupId: "manual")
        matching.restart()
        precondition(matching.plan?.picked == true && matching.plan?.makeupId == "manual")
        matching.state.plans[tomorrow]?.overrides = ["top": "dress"]
        matching.state.futurePlans[0].outfits[1] = ["dress", "shoe"]
        let swappedCalendar = matching.plan
        matching.resumeMerged()
        precondition(matching.plan == swappedCalendar)
        precondition(activationErrors.isEmpty, activationErrors.joined(separator: "; "))
        print("PASS: same-text changed outfit after restore and merge, exact choice, rename and implicit fallback")
        let resumed = try scheduled(complete)
        let ordinary = DayPlan(date: tomorrow, occasion: .commute, baseItemIds: ["dress", "shoe"])
        resumed.state.plans[tomorrow] = ordinary
        resumed.restart()
        resumed.resume()
        precondition(resumed.plan == ordinary && resumed.todayKey != tomorrow && resumed.displayKey == tomorrow)
        resumed.instant = midnight
        resumed.resume()
        let cold = try scheduled(complete)
        cold.instant = midnight
        cold.restart()
        precondition(resumed.plan == cold.plan && resumed.plan?.baseItemIds == complete,
                     "foreground=\(resumed.plan?.baseItemIds ?? []) cold=\(cold.plan?.baseItemIds ?? [])")
        precondition(!resumed.mayAutoReplace(tomorrow), "auto daily can overwrite selected schedule")
        precondition(resumed.lateResultIssue(tomorrow, before: ordinary) != nil && resumed.plan?.worn == false)
        let confirmed = resumed.plan!
        let staged = resumed.stageDress(tomorrow)
        print("generation before results", resumed.plan?.source ?? "-", resumed.plan?.picked == true)
        precondition(staged.source == "auto" && resumed.plan == confirmed && resumed.state.logs.isEmpty,
                     "request without results replaced the saved selection")
        var refreshed = ordinary
        refreshed.baseItemIds = ["shirt", "pants", "shoe"]
        resumed.state.plans[tomorrow] = refreshed
        precondition(resumed.lateResultIssue(tomorrow, before: ordinary) != nil)
        resumed.state.plans[tomorrow] = nil
        precondition(resumed.lateResultIssue(tomorrow, before: ordinary) != nil)
        resumed.state.plans[tomorrow] = ordinary
        precondition(resumed.lateResultIssue(tomorrow, before: ordinary) == nil)
        resumed.resume()
        precondition(resumed.plan == ordinary && resumed.state.logs.isEmpty && resumed.mayAutoReplace(tomorrow))
        for label in ["adopted", "worn", "logged", "missing", "optional"] {
            let x = try scheduled(complete)
            x.state.plans[tomorrow] = ordinary
            x.restart()
            switch label {
            case "adopted": x.state.plans[tomorrow] = untouched[tomorrow]
            case "worn": x.state.plans[tomorrow]?.worn = true
            case "logged": x.state.logs = [WearLog(date: tomorrow, itemIds: ["shoe"])]
            case "missing": x.state.items.removeAll { $0.id == "shoe" }
            default: x.state.items.removeAll { $0.id == "bag" }
            }
            let before = x.plan, logs = x.state.logs
            x.instant = midnight
            x.resume()
            precondition(label == "optional" ? x.plan?.baseItemIds == ["second", "shoe"] : x.plan == before, label)
            precondition(x.state.logs == logs && x.learning == 0 && x.dirt == 0)
        }
        print("PASS: active after midnight vs startup, same-day edit, automatic replacement, adoption, wear, logs and availability")
        for issue in ["deleted", "washing", "skip", "midnight"] {
            let x = try scheduled(complete)
            x.state.futurePlans[0].chosen = nil
            switch issue {
            case "deleted": x.state.items.removeAll { $0.id == "shoe" }
            case "washing":
                x.state.items[x.state.items.firstIndex { $0.id == "second" }!].status = .washing
            case "skip": x.v11.skipped[tomorrow] = ["second"]
            default: x.instant = midnight
            }
            let live = x.state.futurePlans[0]
            if x.chooseFuture(live, index: 1, expected: nil, displayed: x.futurePieces(live, index: 1) ?? []) == nil || x.state.futurePlans[0] != live {
                failures.append("accepted " + issue)
            }
            precondition(x.state.logs.isEmpty && x.state.plans[tomorrow] == nil)
        }
        let detail = try scheduled(complete)
        let savedFuture = detail.state.futurePlans[0]
        let fullKey = detail.futureTryOnKey(savedFuture, pieces: detail.futurePieces(savedFuture, index: 1)!)
        detail.state.tryOns[fullKey] = "old-with-bag"
        func liveKey() -> String {
            let fp = detail.state.futurePlans[0]
            return detail.futureTryOnKey(fp, pieces: detail.futurePieces(fp, index: 1)!)
        }
        let originalInputs = detail.state
        var collisions = [String]()
        for change in ["color", "photo", "person", "accent", "scene"] {
            switch change {
            case "color": detail.state.items[1].color = "#112233"
            case "photo": detail.state.items[1].img = "replacement"
            case "accent": detail.state.items[1].isAccent.toggle()
            case "person": detail.state.profile.bodyPhotos = ["new-person"]
            default: detail.state.futurePlans[0].text = "面试"
            }
            if detail.availableTryOn(liveKey()) != nil { collisions.append(change) }
            detail.state = originalInputs
        }
        precondition(collisions.isEmpty, "stale future image: " + collisions.joined(separator: ","))
        precondition(detail.availableTryOn(liveKey()) == "old-with-bag")
        let legacyKey = tomorrow + "|plan|v" + String(detail.state.profile.portraitVersion) + "|bag,second,shoe"
        detail.state.tryOns[legacyKey] = "legacy"
        await detail.drawFutureTryOn(savedFuture, index: 1, expectedKey: fullKey)
        precondition(detail.requested.isEmpty && detail.state.tryOns[legacyKey] == "legacy" && fullKey != legacyKey)
        for change in ["garment", "bag", "consent", "plan", "person", "delete"] {
            let flight = try scheduled(complete)
            let fp = flight.state.futurePlans[0]
            let k = flight.futureTryOnKey(fp, pieces: flight.futurePieces(fp, index: 1)!)
            flight.beforeResult = { x in
                switch change {
                case "garment": x.state.items[1].color = "#112233"
                case "bag": x.state.items.removeAll { $0.id == "bag" }
                case "consent": x.state.portraitConsent = false
                case "person": x.state.profile.bodyPhotos = ["B"]
                case "delete": x.state.futurePlans = []
                default: x.state.futurePlans[0].text = "面试"
                }
            }
            await flight.drawFutureTryOn(fp, index: 1, expectedKey: k)
            precondition(flight.requested == [complete] && flight.state.tryOns.isEmpty)
            precondition(flight.state.futurePlans.allSatisfy { $0.tryOns.isEmpty })
        }
        print("PASS: future image key, legacy preservation, recovery, six changes during generation")
        detail.state.items.removeAll { $0.id == "bag" }
        let remaining = detail.futurePieces(savedFuture, index: 1)!
        let remainingKey = detail.futureTryOnKey(savedFuture, pieces: remaining)
        precondition(remainingKey != fullKey && detail.futureSelectionIssue(savedFuture, index: 1) == nil)
        detail.state.tryOns[remainingKey] = "file:" + UUID().uuidString
        precondition(detail.availableTryOn(remainingKey) == nil)
        await detail.drawFutureTryOn(savedFuture, index: 1, expectedKey: fullKey)
        precondition(detail.requested.isEmpty)
        await detail.drawFutureTryOn(savedFuture, index: 1, expectedKey: remainingKey)
        precondition(detail.requestedDate == tomorrow)
        precondition(detail.requested == [["second", "shoe"]] && detail.availableTryOn(remainingKey) == "fixture-only")
        precondition(detail.state.tryOns[fullKey] == "old-with-bag")
        detail.state.futurePlans[0].chosen = nil
        detail.v11.skipped[key] = ["second"] // today does not veto tomorrow
        precondition(detail.chooseFuture(detail.state.futurePlans[0], index: 1, expected: nil, displayed: detail.futurePieces(detail.state.futurePlans[0], index: 1) ?? []) == nil)
        detail.state.items.removeAll { $0.id == "shoe" }
        let outdated = detail.state.futurePlans[0]
        precondition(detail.futureSelectionIssue(outdated, index: 1) != nil && outdated.chosen == 1)
        await detail.drawFutureTryOn(outdated, index: 1, expectedKey: remainingKey)
        precondition(detail.requested.count == 1 && detail.state.logs.isEmpty)
        print("PASS: calendar detail, selection date, stale choice, optional bag, missing file and exact manual retry")
        for id in complete {
            let x = try scheduled(complete)
            x.state.items.removeAll { $0.id == id }
            checkDay(x, id == "bag" ? ["second", "shoe"] : nil, "deleted " + id)
            precondition(x.state.futurePlans[0].outfits[1] == complete && x.state.futurePlans[0].chosen == 1)
        }
        for status in [ClothingStatus.dirty, .washing, .stored] {
            let x = try scheduled(complete)
            x.state.items[x.state.items.firstIndex { $0.id == "shoe" }!].status = status
            checkDay(x, nil, "shoe " + String(describing: status))
        }
        let skipped = try scheduled(complete)
        skipped.v11.skipped[tomorrow] = ["second"]
        checkDay(skipped, nil, "skipped dress")
        let routine = try scheduled(complete)
        routine.state.plans[tomorrow] = DayPlan(date: tomorrow, occasion: .casual, baseItemIds: ["dress", "shoe"])
        routine.state.items.removeAll { $0.id == "second" }
        checkDay(routine, ["dress", "shoe"], "existing plan")
        let normal = try scheduled(complete)
        normal.state.futurePlans[0].chosen = nil
        normal.state.futurePlans[0].outfits[0] = ["dress", "shoe"]
        checkDay(normal, ["dress", "shoe"], "usable default")
        let shoeFree = try scheduled(["second"])
        shoeFree.state.items.removeAll { $0.slot == .shoes }
        checkDay(shoeFree, ["second"], "original shoe-free wardrobe")
        precondition(failures.isEmpty, failures.joined(separator: "; "))
        print("PASS: restored future activation, missing dress/shoe/bag, laundry, storage, skip, existing plan and valid defaults")
        let explicit = try collision()
        explicit.state.plans[tomorrow] = nil
        precondition(explicit.chooseFuture(agenda, index: 1, expected: nil, displayed: explicit.futurePieces(agenda, index: 1) ?? []) == nil)
        explicit.instant = midnight
        explicit.restart()
        precondition(explicit.plan?.baseItemIds == agenda.outfits[1])
        print("PASS: unchosen agenda, unknown order, explicit re-selection, restart twice, wear history, legacy fallback and pick")
        evening.toggleWear()
        let premature = evening.plan?.worn == true || evening.dirt != 0 || evening.learning != 0
        evening.toggleWear(evening.todayKey)
        precondition(evening.state.logs.map(\.date) == [key])
        evening.instant = ISO8601DateFormatter().date(from: "2026-12-19T00:01:00+08:00")!
        evening.restart()
        let backfilled = evening.state.logs.contains { $0.date == tomorrow }
        let repair = Screen()
        repair.recoveryDate = key
        repair.syncPlanDate()
        var pinnedPlan = restored
        pinnedPlan.lockedItemId = "shoe"
        pinnedPlan.favoriteItemId = "shoe"
        repair.store.state.plans[key] = pinnedPlan
        repair.store.state.items.append(Item(id: "flats", slot: .shoes))
        let oldShoe = repair.store.state.items.firstIndex { $0.id == "shoe" }!
        repair.store.state.items[oldShoe].status = .washing
        precondition(repair.request.effectiveLock == "shoe")
        repair.changeLock(nil)
        let repairedLook = StylingPreviewResults.Look(ids: ["pants", "shirt", "flats"])
        repair.displayedInput = Input(items: repair.store.state.items, dateKey: key)
        repair.displayedPlan = pinnedPlan
        repair.shadow = .init(looks: [repairedLook])
        repair.displayedRequest = repair.request
        repair.offerAdoption(repairedLook)
        precondition(repair.confirmAdoption && repair.store.plan == pinnedPlan)
        precondition(repair.proposal!.releasing == ["shoe"])
        let chosenPieces = repair.proposal!.pieces
        precondition(repair.store.adoptInspiration(date: key, expected: pinnedPlan, occasion: pinnedPlan.occasion,
            intent: pinnedPlan.intent, lock: nil, pieces: chosenPieces, reasons: []) != nil)
        repair.store.state.items[oldShoe].status = .clean
        precondition(repair.store.adoptInspiration(date: key, expected: pinnedPlan, occasion: pinnedPlan.occasion,
            intent: pinnedPlan.intent, lock: nil, pieces: chosenPieces, reasons: [], releasing: ["shoe"]) != nil)
        precondition(repair.store.plan == pinnedPlan)
        repair.store.state.items[oldShoe].status = .washing
        repair.adopt(repair.proposal!)
        precondition(repair.store.plan?.baseItemIds == repairedLook.ids, "confirmed reselect blocked by unavailable saved pin")
        precondition(repair.store.plan?.lockedItemId == nil && repair.store.plan?.favoriteItemId == nil)
        precondition(repair.store.plan?.occasion == pinnedPlan.occasion && repair.store.plan?.date == key)
        precondition(repair.store.state.logs.isEmpty && repair.store.plan?.worn == false)
        repair.store.instant.addTimeInterval(60)
        repair.syncPlanDate()
        precondition(repair.request.date != key && !repair.isCurrent(repair.request))
        precondition(repair.store.state.plans.count == 1 && repair.store.state.plans[key]?.baseItemIds == repairedLook.ids)
        precondition(repair.store.plannedIDs(key) == ["shirt", "pants", "flats"])
        repair.store.toggleWear(key)
        precondition(repair.store.journalIDs(key) == ["shirt", "pants", "flats"])
        precondition(repair.store.plannedIDs(key) == nil && repair.store.state.logs.count == 1)
        print("PASS: explicit reselect replaces unavailable saved pin only on confirmation")
        let washing = Store()
        washing.state.plans[key] = restored
        washing.state.curations = s.state.curations
        let shoeIndex = washing.state.items.firstIndex { $0.id == "shoe" }!
        for status in [ClothingStatus.washing, .dirty, .stored] {
            washing.state.items[shoeIndex].status = status
            let pending = washing.journalInspirationContents(restored)
            let issue = washing.inspirationIssue(restored, pieces: washing.items())
            precondition(issue != nil && pending.issue == issue && pending.pieces.isEmpty,
                         "unavailable shoes still presented as ready on Home or calendar")
            if status == .washing { precondition(issue!.contains("洗护")) }
            precondition(washing.curation == nil)
            washing.toggleWear()
            precondition(washing.plan == restored && washing.state.logs.isEmpty && washing.dirt == 0)
        }
        washing.state.items[shoeIndex].status = .clean
        precondition(washing.inspirationIssue(restored, pieces: washing.items()) == nil)
        washing.toggleWear()
        let washingLog = washing.state.logs
        washing.state.items[shoeIndex].status = .washing
        precondition(washing.plan!.worn && washing.inspirationIssue(washing.plan!, pieces: washing.items()) == nil)
        precondition(!washingLog.isEmpty && washing.state.logs == washingLog)
        print("PASS: unavailable adopted shoes, calendar and wear guard, clean recovery, preserved wear")
        let incomplete = Store()
        incomplete.state.plans[key] = restored
        incomplete.state.curations = s.state.curations
        incomplete.state.items.removeAll { $0.id == "shoe" }
        let missing = incomplete.journalInspirationContents(incomplete.journalInspiration(on: key)!)
        precondition(missing.issue != nil && missing.pieces.isEmpty)
        let stale = incomplete.curation?.reason == "实测理由"
        incomplete.toggleWear()
        let partialWear = !incomplete.state.logs.isEmpty || incomplete.state.plans[key] != restored || incomplete.dirt != 0
        print("premature=\(premature) backfilled=\(backfilled) stale=\(stale) partialWear=\(partialWear)")
        precondition(!premature && !backfilled && !stale && !partialWear)
        precondition(evening.journalIDs(tomorrow).isEmpty)
        let displayed = evening.items().map(\.id)
        calendar.open(key: tomorrow, day: targetDay)
        precondition(calendar.path.last == .day(tomorrow) && evening.plannedIDs(tomorrow) == displayed)
        precondition(evening.tryOnKey(displayed).hasPrefix("2026-12-19|v3|adopt:"))
        precondition(evening.tryOnKey(displayed).hasSuffix("|dress,shoe"))
        evening.toggleWear()
        precondition(evening.journalIDs(tomorrow) == displayed && evening.plannedIDs(tomorrow) == nil)
        print("PASS: calendar day routing, agenda/photo/log priority, no writes, missing shoe, planned → worn")
        let history = evening.state.logs
        evening.state.items.removeAll()
        evening.restart()
        precondition(evening.state.logs == history)
        precondition(evening.state.logs.map(\.date) == [key, tomorrow] && evening.dirt == 2 && evening.learning == 2)
        let layered = Store()
        layered.state.items.append(Item(name: "风衣", id: "coat", slot: .outer))
        let confirmedLayers = layered.state.items
        let coatIndex = confirmedLayers.count - 1
        func confirmLayers() -> String? {
            layered.adoptInspiration(date: key, expected: nil, occasion: .casual, intent: nil,
                                     lock: nil, pieces: confirmedLayers, reasons: ["防风"])
        }
        layered.state.items[coatIndex].status = .washing
        precondition(confirmLayers() != nil && layered.plan == nil)
        layered.state.items[coatIndex].status = .clean
        precondition(confirmLayers() == nil)
        let savedLayers = layered.plan!
        for status in [ClothingStatus.washing, .stored, .dirty] {
            layered.state.items[coatIndex].status = status
            let calendar = layered.journalInspirationContents(savedLayers)
            let issue = layered.inspirationIssue(savedLayers, pieces: layered.items())
            layered.toggleWear()
            precondition(layered.state.logs.isEmpty && layered.dirt == 0 && layered.plan == savedLayers,
                         "unavailable outerwear was recorded as worn")
            precondition(issue?.contains("风衣") == true && calendar.issue == issue && calendar.pieces.isEmpty)
        }
        layered.state.items[coatIndex].status = .clean
        let visibleLayers = layered.items().map(\.id)
        precondition(layered.plannedIDs(key) == visibleLayers && visibleLayers.contains("coat"))
        layered.toggleWear()
        layered.state.items[coatIndex].status = .washing
        precondition(layered.journalIDs(key) == visibleLayers && layered.state.logs.count == 1)
        print("PASS: adopted coat unavailable before/after confirmation, calendar recovery and exact wear")
        do {
            let x = Store()
            x.state.items.append(Item(name: "银色项链", id: "chain", slot: .acc, metal: "silver"))
            let picked = x.state.items
            let ids = picked.map(\.id)
            x.state.items.append(Item(id: "other", slot: .acc, metal: "gold"))
            precondition(x.adoptInspiration(date: key, expected: nil, occasion: .casual, intent: nil,
                lock: nil, pieces: picked, reasons: ["上衣、银色项链都属于低饱和色，配色比较克制。"]) == nil)
            let saved = x.plan
            x.state.items[4].metal = "pearl"
            x.state.items[3].img = "changed-photo"
            precondition(x.curation?.reason == "上衣、银色项链都属于低饱和色，配色比较克制。")
            let selectedOnly = x.finishingIDs() == ["chain"]
            precondition(x.plan?.baseItemIds == ids && x.items().map(\.id) == ids && x.plannedIDs(key) == ids)
            let before = x.tryOnKey(ids)
            x.state.items[3].metal = "gold"
            let changed = before != x.tryOnKey(ids)
            let stale = x.curation?.reason.contains("银色项链") == true
            x.state.items[3].status = .washing
            let body = Array(ids.dropLast())
            precondition(x.items().map(\.id) == body && x.plannedIDs(key) == body)
            let visible = x.finishingIDs()
            precondition(x.plan == saved && x.state.logs.isEmpty && x.curation?.reason.contains("银色项链") != true)
            x.state.plans[key]?.source = "routine"
            precondition(Set(x.finishingIDs()) == ["chain", "other"])
            guard selectedOnly && visible.isEmpty && !stale else {
                print("FAIL: selected only", selectedOnly, "after washing", visible, "old silver reason", stale)
                exit(1)
            }
            guard changed else { print("FAIL: same key after silver to gold"); exit(1) }
            print("PASS: adopted accessory exact IDs, changed metal, washing without substitution")
        }
        let optional = Store()
        optional.state.items.append(Item(id: "bag", slot: .bag))
        precondition(optional.adoptInspiration(date: key, expected: nil, occasion: .casual, intent: nil,
                    lock: nil, pieces: optional.state.items, reasons: ["bag"]) == nil)
        let bagIndex = optional.state.items.count - 1
        optional.state.items[bagIndex].status = .washing
        let pendingBag = optional.plan
        let visible = optional.plannedIDs(key)
        let beforeWear = optional.state.taste
        optional.toggleWear()
        let once = optional.state.taste
        let savedUndo = try! JSONEncoder().encode(optional.state.wearTasteUndo)
        optional.state.wearTasteUndo = try! JSONDecoder().decode(WearTasteUndo.self, from: savedUndo)
        precondition(once.signals > beforeWear.signals)
        let actual = ["shirt", "pants", "shoe"]
        precondition(optional.journalIDs(key) == actual, "unavailable bag recorded as worn")
        precondition(visible == actual && optional.items().map(\.id) == actual)
        optional.state.items[bagIndex].status = .clean
        precondition(optional.items().map(\.id) == actual && optional.journalIDs(key) == actual)
        optional.toggleWear()
        precondition(optional.plan == pendingBag && optional.items().last?.id == "bag")
        print("PASS: unavailable optional bag omitted from plan and wear, restoration respects history and undo")
        let undone = optional.state.taste
        optional.state.items.removeLast()
        precondition(optional.curation?.reason != "bag")
        precondition(optional.plannedIDs(key) == ["shirt", "pants", "shoe"])
        optional.toggleWear()
        precondition(optional.state.logs.first?.itemIds == ["shirt", "pants", "shoe"])
        precondition(undone == beforeWear && optional.state.taste == once,
                     "wear learning signals before/once/undo/reconfirm: \(beforeWear.signals)/\(once.signals)/\(undone.signals)/\(optional.state.taste.signals)")
        let shoeSignal = [optional.state.items[2]]
        var expected = beforeWear
        TasteEngine.learn(&expected, items: shoeSignal, weight: TasteEngine.swapIn)
        optional.learn(shoeSignal, weight: TasteEngine.swapIn)
        do {
            // Both peers confirmed wear. A newer adoption timestamp does not date the wear itself.
            let peer = Store()
            let dress = Item(id: "peerDress", slot: .top, isOnePiece: true)
            peer.state.items.append(dress)
            precondition(peer.adoptInspiration(date: key, expected: nil, occasion: .casual, intent: nil,
                lock: nil, pieces: [dress, peer.state.items[2]], reasons: []) == nil)
            peer.toggleWear()
            peer.state.writeLog = ["200 adopt \(key)"]
            precondition(peer.plan?.worn == true)
            let prior = WearLog(date: "2001-01-01", itemIds: ["old"])
            for legacy in [false, true] {
                let synced = Store()
                synced.state = optional.state
                synced.state.items.append(dress)
                synced.state.logs.append(prior)
                synced.state.writeLog = ["100 adopt \(key)"]
                if legacy { synced.state.wearTasteUndo = nil }
                CloudSync.mergePlans(local: peer.state, into: &synced.state)
                let home = synced.items().map(\.id)
                let journal = synced.journalIDs(key)
                precondition(home == actual && journal == actual,
                             "merged wear mismatch home=\(home) journal=\(journal)")
                precondition(synced.state.taste == optional.state.taste && synced.state.logs.last == prior)
                var older = synced.state
                synced.toggleWear()
                CloudSync.mergePlans(local: synced.state, into: &older)
                print("PROBE revoked local vs prior snapshot", older.plans[key]?.worn == true, older.logs.count, older.taste.signals, synced.state.taste.signals)
                precondition(synced.state.logs == [prior] && synced.plan?.worn == false)
                precondition(synced.state.taste == (legacy ? optional.state.taste : expected))
            }
            print("PASS: restored worn plan stays paired with journal and undo, legacy taste and other day preserved")
        }
        optional.toggleWear()
        precondition(optional.state.taste == expected && optional.state.logs.isEmpty)
        optional.toggleWear()
        optional.setPersonalization(false)
        optional.setPersonalization(true)
        optional.toggleWear()
        precondition(optional.state.taste == TasteProfile())
        print("PASS: undo and reconfirm count wear once, preserving independent signals and opt-out")
        let legacy = Store()
        legacy.instant.addTimeInterval(60)
        legacy.state.plans[tomorrow] = DayPlan(date: tomorrow, occasion: .commute, baseItemIds: ["shirt","pants"])
        legacy.toggleWear()
        precondition(legacy.plan?.worn == true && legacy.state.logs.isEmpty)
        let noTop = Store()
        noTop.state.plans[key] = restored
        noTop.state.items.removeFirst()
        noTop.toggleWear()
        precondition(noTop.state.logs.isEmpty && noTop.state.plans[key] == restored && noTop.milestones == 0)
        print("PASS: missing top, home/try-on key/journal, existing wear log, legacy advance marking")
        print("PASS: 19:59 / 20:00 / 00:01, explicit today, missing shoes, optional bag, actual resolved IDs")
        print("PASS: learning toggle, new evening plan, dress, explicit lock")
        print("PASS: read-only comparison, cancel, date/session, conflicts, unavailable, partial, exact adoption, Codable, wear")
    }
}
