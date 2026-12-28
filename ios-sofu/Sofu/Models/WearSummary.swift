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

extension WearSummary {
    struct Progress {
        var outfits = 0
        var firstStyles: [String: String] = [:]
        var returns: [String: [String]] = [:]
        var days: Set<String> = []
    }

    /// One dated outfit needs all its recorded pieces and a clothing foundation.
    /// The 30-day gap describes the log only, never a taste or a rejection.
    static func progress(_ state: AppState, through today: String, vocabulary: [String]) -> Progress {
        let owned = Dictionary(state.items.filter(\.owned).map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        var result = Progress()
        var signatures = Set<[String]>()
        var last: [String: Date] = [:]
        var journalStyles: [String: Set<String>] = [:]
        if state.personalization && state.journalConsent == true {
            let entries = Set(state.journal.filter { !$0.id.hasPrefix("seed-") }.map { $0.date + "|" + $0.id })
            for evidence in state.profile.preferredStyleTags ?? [] where evidence.source == "journal" {
                guard let id = evidence.journalEntryID, entries.contains(evidence.date + "|" + id) else { continue }
                journalStyles[evidence.date, default: []].formUnion(evidence.tags.styles.filter(vocabulary.contains))
            }
        }
        for log in state.logs.sorted(by: { $0.date < $1.date }) where log.date <= today {
            guard let day = DateKey.date(log.date), DateKey.string(day) == log.date else { continue }
            let ids = Set(log.itemIds)
            let pieces = ids.compactMap { owned[$0] }
            guard !pieces.isEmpty else { continue }
            result.days.insert(log.date)
            for item in pieces {
                if let prior = last[item.id], DateKey.add(30, to: prior) <= day {
                    result.returns[log.date, default: []].append(item.id)
                }
                last[item.id] = day
            }
            let clothes = pieces.filter { !$0.isUnderlayerOnly && [.top, .bottom, .outer].contains($0.slot) }
            guard pieces.count == ids.count,
                  clothes.contains(where: { $0.isOnePiece }) ||
                    (clothes.contains(where: { $0.slot == .top }) && clothes.contains(where: { $0.slot == .bottom })),
                  signatures.insert(ids.sorted()).inserted else { continue }
            result.outfits += 1
            var styles = journalStyles[log.date] ?? []
            let main = clothes.filter { $0.unconfirmedAttributes?.contains("style") != true }
            for style in vocabulary {
                let supporting = main.filter { $0.style.contains(style) }
                if supporting.count >= 2 || supporting.contains(where: { $0.isOnePiece }) {
                    styles.insert(style)
                }
            }
            for style in styles where result.firstStyles[style] == nil { result.firstStyles[style] = log.date }
        }
        return result
    }
}
