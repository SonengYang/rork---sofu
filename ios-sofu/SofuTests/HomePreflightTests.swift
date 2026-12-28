import Foundation
import Testing
@testable import Sofu

@MainActor
struct HomePreflightTests {
    @Test func interfaceArtIsIndependentOfOutfitStyle() {
        let options = InterfaceArt.allCases
        #expect(options.map(\.rawValue) == ["油画", "浮世绘", "植物手绘", "包豪斯", "法式", "拍立得"])
        #expect(Set(options.map(\.mark)).count == options.count)
        #expect(options.allSatisfy { InterfaceArt(rawValue: $0.rawValue) == $0 })
    }

    @Test func manualProfileRoundTrip() throws {
        var p = Profile()
        p.portraitInfo = PortraitInfo(faceShape: "圆脸", hair: "短发", hairLength: "short", body: "", undertone: "warm")
        p.faceShapeManual = "方脸"
        p.skinTone = "cool"
        var saved = try JSONDecoder().decode(Profile.self, from: JSONEncoder().encode(p))
        #expect(saved.faceShapeResolved == "方脸")
        #expect(saved.skin == "cool")
        saved.faceShapeManual = nil
        saved.skinTone = nil
        #expect(saved.faceShapeResolved == "圆脸")
        #expect(saved.skin == "warm")
    }

    @Test func wishRequiresAvailableShoesAndExactAnchor() {
        func piece(_ id: String, _ slot: Slot, _ name: String, _ hex: String, _ color: String) -> Item {
            Item(id: id, name: name, slot: slot, color: hex, colorName: color, tone: .neutral,
                 isAccent: false, style: ["极简"], tags: [], formality: 3, minTemp: 12,
                 maxTemp: 28, owned: true, img: "")
        }
        var shoe = piece("s", .shoes, "短靴", "#804020", "棕色")
        shoe.material = "麂皮"
        let top = piece("t", .top, "衬衫", "#FFFFFF", "白色")
        let pants = piece("b", .bottom, "西裤", "#111111", "黑色")
        let date = "2026-01-05"
        var city = City(name: "测试", district: "", low: 18, high: 18, sky: "小雨", wind: 1, forDate: date, humidity: 65)
        let bag = piece("wish", .bag, "手提包", "#111111", "黑色")
        func looks(_ shoes: Item) -> [[String]] {
            let stylist = Stylist(items: [top, pants, shoes, bag], logs: [], city: city, date: Date())
            return SofuStore.wishLooks(for: bag, stylist: stylist).map { $0.items.map(\.id).sorted() }
        }
        // rank can relax warmth in its fallback pass, but wishLooks revalidates strictly.
        let outfit = [top, pants, shoe, bag]
        #expect(Warmth.veto(outfit, city: city) != nil)
        #expect(looks(shoe).isEmpty)

        // Keep the rain and suede boots. Only change temperature to isolate shoe availability.
        city.low = 20
        city.high = 20
        #expect(Warmth.veto(outfit, city: city) == nil)
        #expect(looks(shoe) == [["b", "s", "t", "wish"]])
        shoe.status = .washing
        #expect(looks(shoe).isEmpty)
    }

    @Test func lockedRainLookAndPlanBoundaries() async throws {
        func piece(_ id: String, _ slot: Slot, _ name: String, _ hex: String, _ color: String) -> Item {
            Item(id: id, name: name, slot: slot, color: hex, colorName: color, tone: .neutral,
                 isAccent: false, style: ["极简"], tags: [], formality: 3, minTemp: 12,
                 maxTemp: 28, owned: true, img: "")
        }
        var shoe = piece("s", .shoes, "短靴", "#804020", "棕色")
        shoe.material = "麂皮"
        let top = piece("t", .top, "衬衫", "#FFFFFF", "白色")
        let pants = piece("b", .bottom, "西裤", "#111111", "黑色")
        let date = "2026-01-05"
        let city = City(name: "测试", district: "", low: 18, high: 18, sky: "小雨", wind: 1, forDate: date, humidity: 65)
        let ctx = SixContext(occasion: .commute, intent: nil, height: nil, bust: nil, waist: nil, hips: nil, coldest: 18)
        var input = FiveInput(items: [shoe, pants, top], occasion: .commute, intent: nil, city: city,
                              ctx: ctx, anchors: [], dateKey: date, lockedItemId: shoe.id)
        var plan = DayPlan(date: date, occasion: .commute, baseItemIds: [], lockedItemId: shoe.id)
        let runner = LegacyStylingShadowRunner()
        let profile = Profile()
        let rows = try await runner.preflight(plan: plan, input: input, profile: profile)
        let row = try #require(rows.first)
        #expect(row.choice.ids == [top.id, pants.id, shoe.id])
        #expect(row.items == [top, pants, shoe])
        #expect(row.evaluation.candidateID == row.candidate.id)
        #expect(row.evaluation.weightedScore.isFinite)
        #expect(row.choice.sixTotal == nil)
        #expect(row.choice.reason.contains("白色衬衫搭配黑色西裤"))
        #expect(row.shoeWarning?.contains(shoe.name) == true)
        let cards = LegacyStylingShadowRunner.homeChoices(from: rows)
        let card = try #require(cards.first)
        #expect(card.ids == row.choice.ids)
        #expect(card.stylingScore == row.evaluation.weightedScore)
        #expect(card.reason.contains(row.choice.reason))
        #expect(card.reason.contains(shoe.name))
        var edited = try JSONDecoder().decode(Curation.self, from: JSONEncoder().encode(card))
        #expect(edited == card)
        edited.ids.removeLast()
        #expect(edited.stylingScore == nil)
        input.items[0].status = .washing
        let washing = try await runner.preflight(plan: plan, input: input, profile: profile)
        #expect(washing.isEmpty)
        input.items[0] = shoe
        plan.date = "2026-01-06"
        let wrongDay = try await runner.preflight(plan: plan, input: input, profile: profile)
        #expect(wrongDay.isEmpty)
        plan.date = date
        plan.worn = true
        let worn = try await runner.preflight(plan: plan, input: input, profile: profile)
        #expect(worn.isEmpty)
    }
}
