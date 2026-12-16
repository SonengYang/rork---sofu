/// Day offsets are local calendar days before the recommendation date.
nonisolated struct WearHistory {
    private(set) var recentOutfits: Set<[String]> = []
    private var wornDays: [String: Set<Int>] = [:]

    enum Event { case selected, worn }

    mutating func record(_ event: Event, ids: [String], daysAgo: Int) {
        guard (1...30).contains(daysAgo) else { return }
        let unique = Set(ids.filter { !$0.isEmpty })
        if daysAgo <= 14, !unique.isEmpty { recentOutfits.insert(unique.sorted()) }
        if event == .worn {
            for id in unique { wornDays[id, default: []].insert(daysAgo) }
        }
    }

    var recentPenalties: [String: Double] {
        wornDays.compactMapValues { days in
            var penalty = 0.0
            for day in days where day <= 14 {
                penalty += day <= 3 ? 5 : (day <= 7 ? 3.5 : 2)
            }
            return penalty > 0 ? min(8, penalty) : nil
        }
    }

    /// Only explicit, item-specific evidence of non-wear counts. The current
    /// store cannot supply this from sparse wear logs, so it uses penalties only.
    func rediscoveryBonus(for id: String, daysSinceAdded: Int?, confirmedUnwornDays: Set<Int>) -> Double {
        guard !id.isEmpty, let age = daysSinceAdded, age >= 30,
              wornDays[id] == nil, confirmedUnwornDays.isSuperset(of: 1...30)
        else { return 0 }
        return 1
    }
}
