import Testing
@testable import StylingCore

struct WearHistoryTests {
    private let month = Set(1...30)

    @Test func missingOrRecentEntryCannotReceiveBonus() {
        let history = WearHistory()
        for age: Int? in [nil, -1, 0, 29] {
            #expect(history.rediscoveryBonus(for: "shirt", daysSinceAdded: age, confirmedUnwornDays: month) == 0)
        }
        #expect(history.recentPenalties.isEmpty)
    }

    @Test func pickedOnlyRemainsAnOutfitReference() {
        var history = WearHistory()
        history.record(.selected, ids: ["shirt", "pants"], daysAgo: 2)
        #expect(history.recentOutfits == [["pants", "shirt"]])
        #expect(history.recentPenalties.isEmpty)
        #expect(history.rediscoveryBonus(for: "shirt", daysSinceAdded: 60, confirmedUnwornDays: []) == 0)
    }

    @Test func confirmedWearDeduplicatesPerDayAndCapsPenalties() {
        var history = WearHistory()
        history.record(.selected, ids: ["base", "pants"], daysAgo: 1)
        history.record(.worn, ids: ["swap", "pants", "pants"], daysAgo: 1)
        history.record(.worn, ids: ["swap", "pants"], daysAgo: 1)
        #expect(history.recentOutfits == [["base", "pants"], ["pants", "swap"]])
        #expect(history.recentPenalties == ["swap": 5, "pants": 5])
        history.record(.worn, ids: ["swap", "week"], daysAgo: 7)
        history.record(.worn, ids: ["fortnight"], daysAgo: 14)
        #expect(history.recentPenalties == ["swap": 8, "pants": 5, "week": 3.5, "fortnight": 2])
    }

    @Test func sparseHistoryAndContradictoryEvidenceStayNeutral() {
        var history = WearHistory()
        history.record(.worn, ids: ["coat"], daysAgo: 30)
        #expect(history.recentPenalties.isEmpty)
        #expect(history.rediscoveryBonus(for: "coat", daysSinceAdded: 60, confirmedUnwornDays: month) == 0)
        let incomplete = month.subtracting([8]).union([0, 31])
        #expect(history.rediscoveryBonus(for: "shirt", daysSinceAdded: 60, confirmedUnwornDays: incomplete) == 0)
    }

    @Test func completeItemEvidenceAllowsOnlyOnePoint() {
        var history = WearHistory()
        for day in [-1, 0, 31] { history.record(.worn, ids: ["shirt"], daysAgo: day) }
        #expect(history.rediscoveryBonus(for: "shirt", daysSinceAdded: 30, confirmedUnwornDays: month) == 1)
        #expect(history.rediscoveryBonus(for: "shirt", daysSinceAdded: 365, confirmedUnwornDays: Set(1...365)) == 1)
    }
}
