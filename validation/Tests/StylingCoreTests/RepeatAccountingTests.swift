import Testing
@testable import StylingCore

struct RepeatAccountingTests {
    private let suit = "bottom|shirt|shoe"
    private let alternative = "bottom|shoe|tee"

    private func recommend(recent: Set<String> = [], skipped: Set<String> = [],
                           teeFormality: Int = 1) async throws -> StylingEngineResult {
        let wardrobe = [
            StylingGarment(id: "shirt", name: "衬衫", role: .top, formality: 3),
            StylingGarment(id: "tee", name: "短袖", role: .top, formality: teeFormality),
            StylingGarment(id: "bottom", name: "长裤", role: .bottom),
            StylingGarment(id: "shoe", name: "鞋", role: .shoes)
        ]
        return try await StylingEngine().recommend(
            garments: wardrobe, preferences: StylingPreferenceProfile(),
            request: StylingRequest(requestID: "repeat-accounting", lifestyle: .init(occasion: "通勤"),
                                    recentOutfitSignatures: recent, excludedOutfitSignatures: skipped,
                                    requestedLookCount: 2))
    }

    @Test func firstChoiceUsesOnlyTheExplainedRepeatCost() async throws {
        let plain = try await recommend()
        let recent = try await recommend(recent: [suit])
        let id = try #require(plain.candidates.first { $0.signature == suit }?.id)
        let before = try #require(plain.evaluations.first { $0.candidateID == id })
        let after = try #require(recent.evaluations.first { $0.candidateID == id })
        let other = try #require(recent.evaluations.first { $0.candidateID != id })
        let diversity = try #require(after.dimensionScores.first { $0.dimension == .diversity })
        #expect(diversity.score == 0)
        #expect(diversity.explanation.contains("近期"))
        #expect(before.dimensionScores.first { $0.dimension == .diversity }?.score == 75)
        #expect(before.dimensionScores.filter { $0.dimension != .diversity }
                == after.dimensionScores.filter { $0.dimension != .diversity })
        let cost = 75 * (try #require(StylingWeights().values[.diversity]))
        #expect(abs(before.weightedScore - after.weightedScore - cost) < 1e-10)
        // No selected looks yet, so there can be no within-batch overlap cost.
        #expect(after.weightedScore > other.weightedScore)
        #expect(after.weightedScore - other.weightedScore < 12)
        #expect(recent.candidates.first?.signature == suit)
        #expect(plain.evaluations.first { $0.candidateID != id } == other)
    }

    @Test func equalQualityPrefersFreshOutfitAndPermitsSharedShoes() async throws {
        let recent = try await recommend(recent: [suit], teeFormality: 3)
        #expect(recent.candidates.map(\.signature) == [alternative, suit])
        #expect(recent.evaluations.allSatisfy { $0.isEligible })
        let skipped = try await recommend(recent: [suit], skipped: [suit])
        #expect(skipped.candidates.map(\.signature) == [alternative])
    }
}
