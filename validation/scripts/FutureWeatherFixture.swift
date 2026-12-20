// Real Store schedule creation, outfit loop and hard filter. The synthetic
// recommender exposes only which shoes survive, not ranking or complete looks.
import Foundation
// MODELS
enum Slot { case top, bottom, outer, shoes, bag, acc }
enum ItemAttrs {}
struct Item {
    var kind: String?
    var isOnePiece: Bool { tags.contains("onepiece") }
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
    var instant = ISO8601DateFormatter().date(from: "2026-12-18T19:59:00+08:00")!
    var todayKey: String { DateKey.string(instant) }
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
        s.instant = date
        s.state.liveCity = tomorrowCold
        await check("same day live", [], tomorrowCold)
        date = ISO8601DateFormatter().date(from: "2026-12-19T23:59:00+08:00")!
        await check("before midnight", [tomorrowCold], tomorrowCold)
        func daily(_ time: String, _ forecast: [City], _ live: City?, _ expected: City?) {
            s.instant = ISO8601DateFormatter().date(from: time + "+08:00")!
            s.state.liveCity = live
            s.state.forecast = forecast
            let c = s.displayCity
            let shoes = s.outfits(for: .commute, weather: c, date: DateKey.date(s.displayKey)!, count: 1)
            if c != (expected ?? .unknown) || s.initialCity(s.displayKey) != c ||
                shoes.isEmpty != ((expected?.coldest ?? 30) <= 8) {
                issues.append("\(time): \(c.name) \(c.sky) shoes=\(shoes)")
            }
        }
        hot.sky = "晴"
        daily("2026-12-18T19:59:00", [], cold, cold)
        daily("2026-12-18T20:00:00", [cold], cold, nil)
        daily("2026-12-18T20:01:00", [cold, hot], cold, hot)
        daily("2026-12-18T20:02:00", [cold, tomorrowCold], cold, tomorrowCold)
        daily("2026-12-18T20:03:00", [cold, away], cold, nil)
        daily("2026-12-18T20:04:00", [hot], nil, hot)
        if !s.initialCity("2026-12-18").isUnknown { issues.append("tomorrow leaked into today") }
        daily("2026-12-18T23:59:00", [cold], cold, nil)
        daily("2026-12-19T00:01:00", [], cold, nil)
        daily("2026-12-19T00:02:00", [hot], hot, hot)
        var sample = cold; sample.forDate = nil
        daily("2026-12-19T00:03:00", [], sample, nil)
        func expectJournal(_ label: String, _ actual: City?, _ expected: City?) {
            if actual != expected { issues.append("\(label): \(actual?.name ?? "nil")") }
        }
        s.state.futurePlans = []
        expectJournal("undated", s.detailWeather(target), nil)
        s.state.liveCity = cold
        expectJournal("yesterday", s.detailWeather(target), nil)
        s.state.forecast = [away]
        expectJournal("other city", s.detailWeather(target), nil)
        s.state.forecast = [cold, hot]
        expectJournal("today", s.detailWeather(target), hot)
        expectJournal("historic date", s.detailWeather(cold.forDate!), cold)
        s.instant = ISO8601DateFormatter().date(from: "2026-12-18T20:01:00+08:00")!
        expectJournal("today after cutoff", s.detailWeather(s.todayKey), cold)
        expectJournal("local tomorrow", s.gridWeather(target), hot)
        await check("trip snapshot", [cold, hot], away, place: "三亚", answer: away)
        let saved = s.state.futurePlans
        expectJournal("trip grid", s.gridWeather(target), nil)
        s.instant = date
        expectJournal("trip day", s.detailWeather(target), nil)
        precondition(saved == s.state.futurePlans && saved.first?.weatherLine?.contains("三亚") == true)
        s.state.futurePlans[0].weatherLine = nil
        expectJournal("legacy plan without location", s.detailWeather(target), nil)
        precondition(issues.isEmpty, issues.joined(separator: "; "))
        print("PASS: 10 journal weather bindings and preserved trip snapshot")
        print("PASS: 10 daily weather cases and reverse-date seed isolation")
        print("PASS: 15 calendar weather cases, including actual Stylist shoe filter")
    }
}
