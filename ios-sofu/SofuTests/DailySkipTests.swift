import Foundation
import Testing
@testable import Sofu

@MainActor
struct DailySkipTests {
    @Test func skipIsLocalToOnePlanAndSurvivesEmptyResults() throws {
        let ids = ["bottom", "shoes", "top"]
        var plan = DayPlan(date: "2026-02-01", occasion: .casual, baseItemIds: ids)
        plan.recordSkip(ids)
        plan.recordSkip(ids)
        plan.baseItemIds = []
        plan.recordSkip([])
        let saved = try JSONEncoder().encode(plan)
        let restored = try JSONDecoder().decode(DayPlan.self, from: saved)
        #expect(restored.rejected == [ids])
        let next = DayPlan(date: "2026-02-02", occasion: .casual, baseItemIds: ids)
        #expect(next.rejected == nil)
        plan.worn = true
        plan.recordSkip(["other"])
        #expect(plan.rejected == [ids])
    }

    @Test func skipAllowsSameShoesWithAnotherTop() throws {
        let clothes = [
            Seed.item("a", "白色T恤", .top, "#FFFFFF", "白色", .neutral, f: 2, temp: 15...35),
            Seed.item("b", "灰色T恤", .top, "#999999", "灰色", .neutral, f: 2, temp: 15...35),
            Seed.item("pants", "牛仔裤", .bottom, "#333333", "深灰", .neutral, f: 2, temp: 15...35),
            Seed.item("shoe", "运动鞋", .shoes, "#FFFFFF", "白色", .neutral, f: 2, temp: 15...35)
        ]
        let city = City(name: "上海", district: "徐汇", low: 22, high: 26, sky: "晴", wind: 2)
        let date = try #require(DateKey.date("2026-02-01"))
        let stylist = Stylist(items: clothes, logs: [], city: city, date: date)
        let first = try #require(stylist.rank(.casual).first)
        let skip = first.itemIds.sorted()
        let other = try #require(stylist.rank(.casual, excluding: [skip]).first)
        #expect(other.itemIds.contains("shoe"))
        #expect(other.itemIds.sorted() != skip)
        #expect(stylist.rank(.casual).first?.itemIds == first.itemIds)
        let log = WearLog(date: "2026-02-01", itemIds: first.itemIds)
        let feedback = ScoringContext.feedback(logs: [log], date: date)
        #expect(feedback.worn[ScoringContext.pairKey("pants", "shoe")] == 1)
    }
}
