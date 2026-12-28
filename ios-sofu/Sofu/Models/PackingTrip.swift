import Foundation

struct PackingTrip: Identifiable, Codable, Equatable {
    var id = UUID().uuidString
    var destination = ""
    var purpose: String?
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

extension PackingTrip {
    func activity(_ date: String) -> String { scenes[date] ?? purpose ?? "日常休闲" }

    mutating func reschedule(to date: String, days: Int) {
        guard !departed, (1...14).contains(days), DateKey.date(date) != nil else { return }
        let old = dates
        start = date
        count = days
        let pairs = Array(zip(old, dates))
        func moved<T>(_ values: [String: T]) -> [String: T] {
            var result: [String: T] = [:]
            for (before, after) in pairs { result[after] = values[before] }
            return result
        }
        scenes = moved(scenes)
        goals = moved(goals)
        locks = moved(locks)
        looks.removeAll()
        forecasts.removeAll()
    }

    /// Planning ranges in litres for loose folds, not measured garment dimensions.
    func space(in inventory: [String: Item]) -> (low: Int, high: Int, unknown: Int) {
        var ids = packed
        if !departed {
            for (id, use) in usage where use.requirement == .required { ids.insert(id) }
        }
        var low = 0, high = 0, unknown = 0
        for id in ids {
            guard let item = inventory[id], item.inRecPool,
                  item.unconfirmedAttributes?.contains("slot") != true else { unknown += 1; continue }
            if item.slot == .shoes { low += 3; high += 9; continue }
            guard item.unconfirmedAttributes?.contains("thickness") != true else { unknown += 1; continue }
            let base: Int
            switch item.thickness {
            case "轻薄": base = 1
            case "适中": base = 2
            case "厚实": base = 4
            default: unknown += 1; continue
            }
            switch item.slot {
            case .top, .bottom, .outer:
                let units = base * (item.slot == .outer || item.isOnePiece ? 2 : 1)
                low += units
                high += units * 2
            case .bag, .acc, .shoes: unknown += 1
            }
        }
        return (low, high, unknown)
    }
}
