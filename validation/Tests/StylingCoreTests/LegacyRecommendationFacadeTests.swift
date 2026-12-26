import Foundation
import Testing
@testable import StylingCore

struct LegacyRecommendationFacadeTests {
    private func wardrobe() -> [Item] {
        [
            Item(id: "facade-top-a", name: "白色宽松衬衫", slot: .top, color: "#FFFFFF", colorName: "白", tone: .neutral, isAccent: false, style: ["Cityboy"], tags: [], formality: 3, minTemp: 5, maxTemp: 30, owned: true, img: "top-a"),
            Item(id: "facade-top-b", name: "蓝色衬衫", slot: .top, color: "#334E68", colorName: "蓝", tone: .cool, isAccent: false, style: ["通勤"], tags: [], formality: 3, minTemp: 5, maxTemp: 30, owned: true, img: "top-b"),
            Item(id: "facade-bottom", name: "黑色直筒裤", slot: .bottom, color: "#222222", colorName: "黑", tone: .neutral, isAccent: false, style: ["极简"], tags: [], formality: 3, minTemp: 0, maxTemp: 35, owned: true, img: "bottom"),
            Item(id: "facade-shoes", name: "日常鞋", slot: .shoes, color: "#333333", colorName: "灰", tone: .neutral, isAccent: false, style: [], tags: [], formality: 2, minTemp: 0, maxTemp: 35, owned: true, img: "shoes")
        ]
    }

    private func input(items: [Item]) -> FiveInput {
        FiveInput(
            items: items, occasion: .casual, intent: .relaxed, city: .unknown,
            ctx: SixContext(occasion: .casual, intent: .relaxed, height: nil, bust: nil, waist: nil, hips: nil, coldest: nil),
            anchors: [], dateKey: "2026-12-24"
        )
    }

    @Test func facadeConnectsLegacyInputsToCandidatesEvaluationRankingAndReasons() async throws {
        let items = wardrobe()
        let track = StyleTrack(styles: ["Cityboy": 0.9], colors: ["黑": 0.8], fits: ["直筒": 0.85])
        let dna = StyleDNA(summary: ["克制日常"], signatures: ["低对比"], keep: ["自然"], never: ["荧光色"], palette: ["黑", "白"], families: [FamilyWeight(id: "Cityboy", weight: 0.8)], growth: [], updated: "2026-12-24")
        let taste = TasteProfile(scalars: ["silhouette": 0.4], cats: ["material": ["棉": 0.5]], signals: 3)
        let response = await LegacyRecommendationFacade().recommend(
            input: input(items: items), profile: Profile(height: 170, legLengthCm: 100),
            styleTrack: track, dna: dna, taste: taste,
            explicitStyleBoundaries: ["不穿荧光色"], requestedLookCount: 3
        )

        #expect(response.status == .success)
        #expect(!response.candidates.isEmpty)
        #expect(response.evaluations.count == response.candidates.count)
        #expect(response.rankingAudit?.orderedCandidateIDs == response.candidates.map(\.id))
        #expect(Set(response.recommendationReasons.keys) == Set(response.candidates.map(\.id)))
        #expect(response.candidates.allSatisfy { candidate in
            candidate.garmentIDs.allSatisfy { id in items.contains { $0.id == id && $0.owned } }
        })
    }

    @Test func facadeReturnsExplicitFailuresForMissingAndInvalidInput() async {
        let missing = await LegacyRecommendationFacade().recommend(input: nil, profile: Profile())
        #expect(missing.status == .failed)
        #expect(missing.failure == .missingInput("FiveInput 缺失，无法建立推荐请求。"))
        #expect(missing.candidates.isEmpty)

        let invalid = await LegacyRecommendationFacade().recommend(input: input(items: []), profile: Profile())
        #expect(invalid.status == .failed)
        #expect(invalid.failure == .noUsableWardrobe("衣橱为空，没有可供推荐的单品。"))
        #expect(invalid.diagnostics.contains("衣橱为空，没有可供推荐的单品。"))
    }

    @Test func facadeDoesNotReturnRejectedOrUnavailableWardrobeItems() async {
        let items = wardrobe().map { item -> Item in
            var copy = item
            if copy.id == "facade-top-a" { copy.status = .dirty }
            return copy
        }
        let response = await LegacyRecommendationFacade().recommend(
            input: input(items: items), profile: Profile(), requestedLookCount: 2
        )
        #expect(response.status != .failed)
        #expect(response.candidates.allSatisfy { !$0.garmentIDs.contains("facade-top-a") })
        #expect(response.candidates.allSatisfy { candidate in
            candidate.garmentIDs.allSatisfy { id in
                items.contains { $0.id == id && $0.owned && $0.status == .clean }
            }
        })
    }
}


extension LegacyRecommendationFacadeTests {
    @Test func legacyOutdoorHourConversionSaturatesBeforeMultiplication() {
        let fixture = input(items: [])
        let twoHours = LegacyStylingInputAdapter.request(from: fixture, outdoorTime: "2小时")
        let twentyFourHours = LegacyStylingInputAdapter.request(from: fixture, outdoorTime: "24小时")
        let extremeHours = LegacyStylingInputAdapter.request(from: fixture, outdoorTime: "\(Int.max)小时")
        let ninetyMinutes = LegacyStylingInputAdapter.request(from: fixture, commuteLength: "90", outdoorTime: nil)

        #expect(twoHours.lifestyle.expectedOutdoorExposureMinutes == 120)
        #expect(twentyFourHours.lifestyle.expectedOutdoorExposureMinutes == 1440)
        #expect(extremeHours.lifestyle.expectedOutdoorExposureMinutes == 1440)
        #expect(ninetyMinutes.lifestyle.expectedOutdoorExposureMinutes == 90)
    }
}
