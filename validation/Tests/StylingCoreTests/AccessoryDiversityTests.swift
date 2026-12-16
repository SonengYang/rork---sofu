import Testing
@testable import StylingCore

struct AccessoryDiversityTests {
    private let basics = [
        StylingGarment(id: "shirt", name: "白衬衫", role: .top),
        StylingGarment(id: "pants", name: "西裤", role: .bottom),
        StylingGarment(id: "shoes", name: "乐福鞋", role: .shoes)
    ]

    private func recommend(_ items: [StylingGarment], locked: Set<String> = [],
                           skipped: Set<String> = []) async throws -> StylingEngineResult {
        try await StylingEngine().recommend(
            garments: items, preferences: StylingPreferenceProfile(),
            request: StylingRequest(requestID: "accessory-diversity", preferredGarmentIDs: locked,
                                    excludedOutfitSignatures: skipped, requestedLookCount: 3))
    }

    @Test(arguments: [StylingGarmentRole.bag, .accessory, .shoes])
    func changingOnlyFinishingPiecesDoesNotFillMoreSlots(role: StylingGarmentRole) async throws {
        let extra = StylingGarment(id: "extra", name: "备选", role: role)
        let result = try await recommend(basics + [extra])
        #expect(result.candidates.count == 1)
        #expect(result.evaluations.map(\.candidateID) == result.candidates.map(\.id))
    }

    @Test func lockedBagAndSharedShoesAllowTwoDifferentTops() async throws {
        let items = basics + [
            StylingGarment(id: "knit", name: "针织衫", role: .top),
            StylingGarment(id: "bag", name: "手提包", role: .bag),
            StylingGarment(id: "watch", name: "手表", role: .accessory)
        ]
        let result = try await recommend(items, locked: ["bag", "shoes"])
        #expect(result.candidates.count == 2)
        #expect(result.candidates.allSatisfy { Set(["bag", "shoes", "pants"]).isSubset(of: $0.garmentIDs) })
        #expect(result.candidates.contains { $0.garmentIDs.contains("knit") })
        #expect(result.candidates.contains { $0.garmentIDs.contains("shirt") })
    }

    @Test func distinctOuterwearStillCountsAndAccessoriesAreOptional() async throws {
        let items = basics + [StylingGarment(id: "coat", name: "外套", role: .outerwear)]
        let result = try await recommend(items, locked: ["shirt", "pants"])
        #expect(Set(result.candidates.map(\.signature)) == ["pants|shirt|shoes", "coat|pants|shirt|shoes"])
    }

    @Test func bestEligibleShoeVariantWinsRegardlessOfInputOrder() {
        let plain = StylingCandidate(id: "a", garmentIDs: ["dress", "flats"], styleDirection: "日常")
        let better = StylingCandidate(id: "b", garmentIDs: ["dress", "boots"], styleDirection: "日常")
        let scores = [plain, better].map {
            StylingEvaluation(candidateID: $0.id, findings: [], dimensionScores: [],
                              weightedScore: $0.id == better.id ? 90 : 75, confidence: 1, revisionSuggestions: [])
        }
        let ranker = StylingCandidateRanker(reusableGarmentIDs: ["flats", "boots"])
        for variants in [[plain, better], [better, plain]] {
            let selected = ranker.rank(variants, evaluations: scores, request: StylingRequest(requestID: "shoes"),
                                       weights: StylingWeights())
            #expect(selected == [better])
            let skip = StylingRequest(requestID: "shoes", excludedOutfitSignatures: [better.signature])
            #expect(ranker.rank(variants, evaluations: scores, request: skip, weights: StylingWeights()) == [plain])
        }
    }

    @Test func rejectingOneLookDoesNotBanItsShoesFromAnotherFoundation() async throws {
        let items = basics + [StylingGarment(id: "dress", name: "连衣裙", role: .onePiece)]
        let result = try await recommend(items, skipped: ["pants|shirt|shoes"])
        #expect(result.candidates.map(\.signature) == ["dress|shoes"])
    }
}
