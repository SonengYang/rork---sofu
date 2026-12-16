import Testing
@testable import StylingCore

struct RepeatAccountingTests {
    private let suit = "bottom|shirt|shoe"
    private let alternative = "bottom|shoe|tee"

    private func recommend(recent: Set<String> = [], skipped: Set<String> = [],
                           teeFormality: Int = 1, weights: StylingWeights = StylingWeights()) async throws -> StylingEngineResult {
        let wardrobe = [
            StylingGarment(id: "shirt", name: "衬衫", role: .top, formality: 3),
            StylingGarment(id: "tee", name: "短袖", role: .top, formality: teeFormality),
            StylingGarment(id: "bottom", name: "长裤", role: .bottom),
            StylingGarment(id: "shoe", name: "鞋", role: .shoes)
        ]
        return try await StylingEngine(weights: weights).recommend(
            garments: wardrobe, preferences: StylingPreferenceProfile(),
            request: StylingRequest(requestID: "repeat-accounting", lifestyle: .init(occasion: "通勤"),
                                    recentOutfitSignatures: recent, excludedOutfitSignatures: skipped,
                                    requestedLookCount: 2))
    }

    @Test func previewExplainsConfiguredRanking() async throws {
        let result = try await recommend(recent: [suit], weights: StylingWeights(values: [.diversity: 1]))
        #expect(result.candidates.map(\.signature) == [alternative, suit])
        #expect(result.evaluations.map(\.weightedScore) == [75, 0])
        #if DEBUG
        let preview = StylingPreviewResults.shadow(result)
        for (look, evaluation) in zip(preview.looks, result.evaluations) {
            let basis = try #require(evaluation.dimensionScores.first { $0.dimension == .diversity })
            #expect(look.reasons.contains(basis.explanation))
        }
        #endif
        let fallback = try await recommend(recent: [suit], weights: StylingWeights(values: [:]))
        let normal = try await recommend(recent: [suit])
        #expect(fallback == normal)
    }

    @Test func mixedWeightsPreserveExclusionsAndScoreBasis() async throws {
        let weights = StylingWeights(values: [.occasionFit: 3, .diversity: 1])
        let result = try await recommend(recent: [suit], skipped: [alternative], weights: weights)
        #expect(result.candidates.map(\.signature) == [suit])
        let evaluation = try #require(result.evaluations.first)
        let occasion = try #require(evaluation.dimensionScores.first { $0.dimension == .occasionFit })
        #expect(evaluation.weightedScore == occasion.score * 0.75)
        #expect(result.explanationDimension == .occasionFit)
        #if DEBUG
        #expect(StylingPreviewResults.shadow(result).looks.first?.reasons.first == occasion.explanation)
        #endif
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
