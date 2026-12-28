import Foundation

enum WearSummary {
    static func counts(_ logs: [WearLog], owned: Set<String>, through day: String, month: String? = nil) -> [(id: String, days: Int)] {
        var dates: [String: Set<String>] = [:]
        for log in logs where log.date <= day && (month == nil || log.date.hasPrefix(month! + "-")) {
            guard let date = DateKey.date(log.date), DateKey.string(date) == log.date else { continue }
            for id in log.itemIds where owned.contains(id) {
                dates[id, default: []].insert(log.date)
            }
        }
        return dates.map { (id: $0.key, days: $0.value.count) }.sorted {
            $0.days == $1.days ? $0.id < $1.id : $0.days > $1.days
        }
    }

    static func reportSeason(_ date: Date) -> Bool {
        let c = Calendar(identifier: .gregorian)
        return c.component(.month, from: date) == 12 && c.component(.day, from: date) >= 15
    }
}
