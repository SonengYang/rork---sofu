import Foundation

enum Occasion: String, Codable { case commute, casual }
enum DayIntent: String, Codable { case clean; static func read(_ text: String?) -> Self? { nil } }
typealias TripPlan = String
typealias AccPack = String
enum Slot { case top, bottom, shoes, bag }
struct Item: Hashable {
    let id: String
    let slot: Slot
    var inRecPool = true
    var isOnePiece = false
    var userDisliked: Bool?
}
struct Curation: Codable, Equatable {
    let ids: [String], reason: String, finishing: [String], byAI: Bool
}
enum TasteEngine { static let wore = 1 }
// MODELS
struct TasteProfile {}
struct Stylist {
    let itemIds = ["recomputed"]
    func recommend(_ occasion: Occasion, excluding: [[String]]) -> Self { self }
}
struct State {
    var personalization = true
    var taste = TasteProfile()
    var styleDNA: String?
    var stretch: Double?
    var plans: [String:DayPlan] = [:]
    var curations: [String:Curation] = [:]
    var choiceSets: [String:[Curation]] = [:]
    var tryOns: [String:String] = [:]
    var logs: [WearLog] = []
    var items = [Item(id: "shirt", slot: .top), Item(id: "pants", slot: .bottom), Item(id: "shoe", slot: .shoes)]
}
final class Store {
    let stylist = Stylist()
    func clearV8Learning() {}
    var state = State()
    var todayKey = "2026-12-18", displayKey = "2026-12-18"
    var future: String?
    func futurePlan(on date: String) -> String? { future }
    struct V11 { var skipped: [String:[String]] = [:] }
    var v11 = V11()
    var learning = 0, dirt = 0, milestones = 0
    func tryOnKey(_ ids: [String], date: String) -> String { "" }
    func items(_ p: DayPlan) -> [Item] { p.baseItemIds.compactMap { id in state.items.first { $0.id == id } } }
    func settleDirt(_ key: String, plan: DayPlan, worn: Bool) { dirt += 1 }
    func learn(_ pieces: [Item], weight: Int) { learning += 1 }
    func checkMilestones() { milestones += 1 }
    // STORE
}
struct StylingPreviewResults {
    struct Look { let ids: [String]; let reasons = ["实测理由"] }
    var looks: [Look]
}
typealias Request = Int
struct Input {
    var items: [Item]
    let dateKey: String
    let occasion = Occasion.casual
    let intent = DayIntent.clean
    var lockedItemId: String?
}
@main final class Screen {
    let store = Store()
    var displayedInput: Input?
    var displayedPlan: DayPlan?
    var shadow: StylingPreviewResults?
    var request = 1, displayedRequest = 1
    var compareLegacy = false, confirmAdoption = false
    var adoptionMessage = "", refreshID = UUID()
    private var proposal: Adoption?
    // VIEW
    static func main() throws {
        let ui = Screen(), key = ui.store.displayKey
        let s = ui.store
        let original = DayPlan(date: key, occasion: .commute, baseItemIds: ["old"], overrides: ["top":"swap"])
        s.state.plans[key] = original
        let look = StylingPreviewResults.Look(ids: ["pants", "shirt", "shoe"])
        ui.shadow = .init(looks: [look])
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
        func blocked() {
            let plans = s.state.plans, logs = s.state.logs, curations = s.state.curations
            ui.adopt(proposal)
            precondition(s.state.plans == plans && s.state.logs == logs && s.state.curations == curations)
        }
        s.displayKey = "2026-12-19"; blocked(); s.displayKey = key
        ui.request = 2; blocked(); ui.request = 1
        s.state.plans[key]?.worn = true; blocked()
        s.state.plans[key] = original
        s.state.logs = [WearLog(date: key, itemIds: ["old"])]; blocked(); s.state.logs = []
        s.state.plans[key]?.baseItemIds = ["other"]; blocked(); s.state.plans[key] = original
        s.state.items[0].inRecPool = false; blocked(); s.state.items[0].inRecPool = true
        s.future = "calendar"; blocked(); s.future = nil
        s.v11.skipped[key] = ["pants"]; blocked(); s.v11.skipped = [:]
        let partial = s.adoptInspiration(date: key, expected: original, occasion: .casual, intent: nil,
                                        lock: nil, pieces: Array(s.state.items.prefix(2)), reasons: [])
        precondition(partial != nil && s.state.plans[key] == original)
        ui.adopt(proposal)
        let p = s.state.plans[key]!
        precondition(p.picked == true && p.solid == true && !p.worn && p.overrides.isEmpty && p.baseItemIds == look.ids)
        precondition(s.state.curations[s.curationKey(p)]?.reason == "实测理由")
        ui.adopt(proposal)
        precondition(s.state.plans[key] == p && s.state.logs.isEmpty && s.learning == 0 && s.dirt == 0 && s.milestones == 0)
        let restored = try JSONDecoder().decode(DayPlan.self, from: JSONEncoder().encode(p))
        precondition(restored == p && s.isPicked(restored))
        s.state.plans[key] = restored
        s.setPersonalization(false)
        s.setPersonalization(true)
        precondition(s.state.plans[key] == restored, "learning toggle overwrote adopted plan")
        s.toggleWear()
        precondition(s.state.logs.map(\.itemIds) == [look.ids] && s.learning == 1 && s.dirt == 1)
        blocked()
        let evening = Store()
        evening.displayKey = "2026-12-19"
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
        print("PASS: learning toggle, new evening plan, dress, explicit lock")
        print("PASS: read-only comparison, cancel, date/session, conflicts, unavailable, partial, exact adoption, Codable, wear")
    }
}
