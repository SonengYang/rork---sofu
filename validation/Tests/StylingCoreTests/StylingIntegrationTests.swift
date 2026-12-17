import Foundation
import Testing
@testable import StylingCore

struct StylingIntegrationTests {
    private func fixture() -> FiveInput {
        let shirt = Item(id: "shirt", name: "宽松白衬衫", slot: .top, color: "#FFFFFF", colorName: "白", tone: .neutral, isAccent: false, style: ["日系"], tags: [], formality: 2, minTemp: 10, maxTemp: 28, owned: true, img: "shirt", fitFeedback: "large")
        let trousers = Item(id: "trousers", name: "深色直筒裤", slot: .bottom, color: "#333333", colorName: "深灰", tone: .neutral, isAccent: false, style: ["极简"], tags: [], formality: 2, minTemp: 5, maxTemp: 30, owned: true, img: "trousers")
        let shoes = Item(id: "shoes", name: "日常鞋", slot: .shoes, color: "#222222", colorName: "黑", tone: .neutral, isAccent: false, style: [], tags: [], formality: 2, minTemp: 0, maxTemp: 35, owned: true, img: "shoes")
        let rejected: Set<[String]> = [["shirt", "trousers", "shoes"]]
        return FiveInput(
            items: [shirt, trousers, shoes], occasion: .casual, intent: .relaxed,
            city: .unknown,
            ctx: SixContext(occasion: .casual, intent: .relaxed, height: nil, bust: nil, waist: nil, hips: nil, coldest: nil),
            anchors: [], dateKey: "2026-12-15", excluding: rejected,
            lockedItemId: "shirt"
        )
    }

    @Test func recordedWaistRiseRespondsOnlyToMeasuredEvidence() async throws {
        var input = fixture()
        input.excluding = []
        input.items[0].fitFeedback = nil
        input.items[1].waistRise = "high"
        var other = input.items[1]
        other.id = "unknown"
        other.name = "高腰款名称不能替代已记录属性"
        other.waistRise = nil
        input.items.append(other)

        func score(for id: String, measured: Bool?) async throws -> StylingDimensionScore {
            let result = try await LegacyStylingShadowRunner().run(
                input: input, profile: Profile(), personalizationEnabled: false, measuredHigherWaistCue: measured
            )
            let candidate = try #require(result.candidates.first { $0.garmentIDs.contains(id) })
            let evaluation = try #require(result.evaluations.first { $0.candidateID == candidate.id })
            return try #require(evaluation.dimensionScores.first { $0.dimension == .proportion })
        }
        let before = try await score(for: "trousers", measured: nil)
        let after = try await score(for: "trousers", measured: true)
        #expect(after.score == before.score + 6)
        #expect(after.explanation == StylingRuleEvaluator.measuredHigherWaistReason)
        let unknownBefore = try await score(for: "unknown", measured: nil)
        let unknownAfter = try await score(for: "unknown", measured: true)
        #expect(unknownBefore == unknownAfter)
    }

    @Test func pinnedShirtRespectsAppStyleTrackThreshold() async throws {
        var input = fixture()
        input.excluding = []
        for (weight, expected) in [(0.19, 75.0), (0.20, 94.0)] {
            input.styleTrack = StyleTrack(styles: ["极简": weight], colors: [:], fits: [:])
            let result = try await LegacyStylingShadowRunner().run(input: input, profile: Profile())
            let look = try #require(result.candidates.first)
            #expect(look.garmentIDs.contains("shirt"))
            let evaluation = try #require(result.evaluations.first { $0.candidateID == look.id })
            #expect(evaluation.dimensionScores.first { $0.dimension == .personalStyle }?.score == expected)
        }
    }

    @Test func pinnedShirtDoesNotEstablishStylePreference() async throws {
        var input = fixture()
        input.excluding = []
        input.items[0].fitFeedback = nil
        input.intent = .bold
        input.ctx.intent = .bold
        var jeans = input.items[1]
        jeans.id = "jeans"
        jeans.name = "直筒牛仔裤"
        jeans.style = ["复古"]
        input.items.append(jeans)
        let runner = LegacyStylingShadowRunner()
        let pinned = try await runner.run(input: input, profile: Profile())
        #expect(pinned.candidates.count == 2)
        #expect(pinned.candidates.allSatisfy { $0.garmentIDs.contains("shirt") && $0.expression == .distinctive })
        #expect(Set(pinned.candidates.map(\.styleDirection)).count == 2)
        input.lockedItemId = nil
        let control = try await runner.run(input: input, profile: Profile())
        for (look, evaluation) in zip(pinned.candidates, pinned.evaluations) {
            let other = try #require(control.candidates.first { $0.signature == look.signature })
            let baseline = try #require(control.evaluations.first { $0.candidateID == other.id })
            let style = try #require(evaluation.dimensionScores.first { $0.dimension == .personalStyle })
            #expect(style == baseline.dimensionScores.first { $0.dimension == .personalStyle })
        }
    }

    @Test func sharedShoesAllowDifferentOutfits() async throws {
        var input = fixture()
        input.excluding = []
        var alternate = input.items[1]
        alternate.id = "khaki"
        alternate.name = "卡其阔腿裤"
        alternate.color = "#C3B091"
        alternate.colorName = "卡其"
        input.items.append(alternate)

        let runner = LegacyStylingShadowRunner()
        let normal = try await runner.run(input: input, profile: Profile())
        let combinations = Set(normal.candidates.map { $0.garmentIDs.sorted() })
        #expect(combinations == [["shirt", "shoes", "trousers"], ["khaki", "shirt", "shoes"]])

        input.excluding = fixture().excluding
        let filtered = try await runner.run(input: input, profile: Profile())
        #expect(filtered.candidates.map { $0.garmentIDs.sorted() } == [["khaki", "shirt", "shoes"]])
    }

    @Test func lockedItemAndRejectedOutfitFlowFromLegacyInput() async throws {
        let input = fixture()
        let request = LegacyStylingInputAdapter.request(from: input)
        #expect(request.preferredGarmentIDs == ["shirt"])
        #expect(request.excludedOutfitSignatures.contains("shirt|shoes|trousers"))

        let projected = LegacyItemAdapter.project(input.items)
        #expect(projected.first(where: { $0.id == "shirt" })?.fitObservation == .tooLarge)
        let result = try await LegacyStylingShadowRunner().run(input: input, profile: Profile())
        #expect(result.candidates.isEmpty) // The only available complete look was explicitly rejected today.
    }

    @Test func lockedItemIsNeverSilentlyDroppedByCandidateGeneration() async throws {
        let garments = [
            StylingGarment(id: "locked-top", name: "用户指定上衣", role: .top),
            StylingGarment(id: "other-top", name: "备用上衣", role: .top),
            StylingGarment(id: "bottom", name: "裤子", role: .bottom),
            StylingGarment(id: "shoes", name: "鞋", role: .shoes)
        ]
        let result = try await StylingEngine().recommend(
            garments: garments,
            preferences: StylingPreferenceProfile(),
            request: StylingRequest(preferredGarmentIDs: ["locked-top"])
        )
        #expect(!result.candidates.isEmpty)
        #expect(result.candidates.allSatisfy { $0.garmentIDs.contains("locked-top") })
    }

    @Test func unavailableLockedItemReturnsExplicitDiagnostic() async throws {
        let garments = [
            StylingGarment(id: "locked-top", name: "待洗上衣", role: .top, availability: .washing),
            StylingGarment(id: "bottom", name: "裤子", role: .bottom)
        ]
        let result = try await StylingEngine().recommend(
            garments: garments,
            preferences: StylingPreferenceProfile(),
            request: StylingRequest(preferredGarmentIDs: ["locked-top"])
        )
        #expect(result.candidates.isEmpty)
        #expect(result.diagnostics.contains { $0.contains("指定的单品当前不可用") })
    }

    @Test func sameDayRejectedCombinationNeverReturns() async throws {
        let garments = [
            StylingGarment(id: "top", name: "上衣", role: .top),
            StylingGarment(id: "bottom", name: "裤子", role: .bottom),
            StylingGarment(id: "shoes", name: "鞋", role: .shoes)
        ]
        let result = try await StylingEngine().recommend(
            garments: garments,
            preferences: StylingPreferenceProfile(),
            request: StylingRequest(excludedOutfitSignatures: ["bottom|shoes|top"])
        )
        #expect(result.candidates.isEmpty)
    }
}
