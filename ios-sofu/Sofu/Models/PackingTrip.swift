import Foundation

struct PackingTrip: Identifiable, Codable, Equatable {
    var id = UUID().uuidString
    var destination = ""
    var start = DateKey.string(DateKey.tomorrow)
    var count = 2
    var scenes: [String: String] = [:]
    var goals: [String: DayIntent] = [:]
    var locks: [String: String] = [:]
    var forecasts: [String: City] = [:]
    var looks: [String: [Curation]] = [:]
    var packed: Set<String> = []
    var departed = false

    var dates: [String] {
        guard let first = DateKey.date(start), (1...14).contains(count) else { return [] }
        return (0..<count).map { DateKey.string(DateKey.add($0, to: first)) }
    }

    func pool(_ items: [Item]) -> [Item] {
        items.filter { $0.inRecPool && (!departed || packed.contains($0.id)) }
    }

    var usage: [String: TravelPackingUsage] {
        var list: [String: TravelPackingUsage] = [:]
        for (day, key) in dates.enumerated() {
            for (index, look) in (looks[key] ?? []).enumerated() {
                for id in look.ids {
                    list[id, default: TravelPackingUsage()].record(day: day + 1, primary: index == 0)
                }
            }
        }
        return list
    }
}
