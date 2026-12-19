// Real Store schedule creation, outfit loop and hard filter. The synthetic
// recommender exposes only which shoes survive, not ranking or complete looks.
import Foundation
// MODELS
struct Item {
    enum Slot { case shoes, outer, acc }
    var slot = Slot.shoes, name = "凉鞋", inRecPool = true, userDisliked = false, formality = 3
    var tags: [String] = []
}
enum Warmth { static func value(_ item: Item) -> Double { fatalError("only shoes") } }
struct Stylist {
    let items: [Item], logs: [Int], city: City, date: Date, taste: Int, profile: Int
    static func isSkirt(_ item: Item) -> Bool { false }
    static func isTie(_ item: Item) -> Bool { false }
    // FILTER
    struct Result { let itemIds: [String] }
    func recommend(_ occasion: Occasion, excluding: [[String]]) -> Result {
        Result(itemIds: items.filter { passesHardFilter($0, rule: OccasionBook.rule(occasion)) }.map(\.name))
    }
}
@MainActor enum TripPlanner {
    static var destination = ""
    struct Intent { let place: String; let occasion = Occasion.commute.rawValue }
    static func parse(_ text: String) async throws -> Intent { Intent(place: destination) }
}
@MainActor enum WeatherService {
    static var response: City?
    static func forecast(place: String, date: Date) async -> City? { response }
}
@MainActor final class Store {
    struct State {
        var curatorConsent = true, liveCity: City?, forecast: [City] = [], futurePlans: [FuturePlan] = []
        let items = [Item()], logs: [Int] = [], profile = 0
    }
    var state = State()
    let effectiveTaste = 0
    var itemsById: [String:Item] { ["凉鞋": Item()] }
    var todayKey = "2026-12-18"
    // STORE
}
@main struct Probe {
    @MainActor static func main() async {
        let s = Store()
        let target = "2026-12-19"
        var date = ISO8601DateFormatter().date(from: "2026-12-19T00:01:00+08:00")!
        let cold = City(name: "北京", district: "", low: 2, high: 6, sky: "小雨", wind: 2, forDate: s.todayKey)
        var hot = City(name: "北京", district: "", low: 22, high: 30, sky: "晴", wind: 1, forDate: target)
        var away = hot
        away.name = "三亚"
        var issues = [String]()
        func check(_ label: String, _ local: [City], _ expected: City?, place: String = "", answer: City? = nil) async {
            s.state.forecast = local
            TripPlanner.destination = place
            WeatherService.response = answer
            await s.addFuturePlan(date: date, text: place, tag: "上班")
            let plan = s.state.futurePlans.first!
            let shoes = plan.outfits == [["凉鞋"]]
            let line = plan.weatherLine ?? ""
            let correct = expected.map { line.contains($0.name) && line.contains($0.sky) } ?? line.contains("未按天气")
            if plan.date != target || !correct || shoes != ((expected?.coldest ?? 30) > 8) {
                issues.append("\(label): \(line), sandals=\(shoes)")
            }
        }
        s.state.liveCity = cold
        await check("missing", [cold], nil)
        await check("exact warm", [cold, hot], hot)
        var tomorrowCold = cold
        tomorrowCold.forDate = target
        await check("exact cold", [cold, tomorrowCold], tomorrowCold)
        await check("destination missing", [tomorrowCold], nil, place: "三亚")
        await check("destination", [tomorrowCold], away, place: "三亚", answer: away)
        await check("other city", [hot], nil, place: "三亚", answer: tomorrowCold)
        var stale = away
        stale.forDate = nil
        await check("undated", [hot], nil, place: "三亚", answer: stale)
        stale.forDate = s.todayKey
        await check("wrong day", [hot], nil, place: "三亚", answer: stale)
        s.state.liveCity = away
        await check("exact live after move", [tomorrowCold], away)
        s.state.liveCity?.forDate = s.todayKey
        await check("location changed", [tomorrowCold], nil)
        await check("city suffix", [tomorrowCold], away, place: " 三亚市 ", answer: away)
        s.state.curatorConsent = false
        await check("unparsed destination", [tomorrowCold], nil, place: "去三亚")
        s.state.curatorConsent = true
        s.state.liveCity = cold
        hot.sky = "天气未知"
        await check("sky missing", [hot], hot)
        s.todayKey = target
        s.state.liveCity = tomorrowCold
        await check("same day live", [], tomorrowCold)
        date = ISO8601DateFormatter().date(from: "2026-12-19T23:59:00+08:00")!
        await check("before midnight", [tomorrowCold], tomorrowCold)
        precondition(issues.isEmpty, issues.joined(separator: "; "))
        print("PASS: 15 calendar weather cases, including actual Stylist shoe filter")
    }
}
