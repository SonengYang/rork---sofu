import Testing
@testable import StylingCore

struct SearchBudgetTests {
    @Test func boundedSearchPreservesLexicalRotationWithPinnedShoesAndSkip() async throws {
        let dresses = group(.onePiece, count: 100)
        let shoes = group(.shoes, count: 2)
        let expected = dresses.map(\.id).sorted {
            StylingCandidateGenerator.stableID("fixed|\($0)") < StylingCandidateGenerator.stableID("fixed|\($1)")
        }.map { [$0, "shoes-1"].sorted().joined(separator: "|") }
        let looks = try await search(Array(dresses.reversed()) + shoes, limit: 17,
                                     locked: ["shoes-1"], skipped: [expected[0]])
        #expect(looks.map(\.signature) == Array(expected.dropFirst().prefix(17)))
    }

    @Test func skippingRepresentativesKeepsEveryOtherPairReachable() async throws {
        var items = group(.top, count: 5) + group(.bottom, count: 3) + group(.shoes, count: 1)
        for i in items.indices { items[i].colorFamily = "藏蓝" }
        items[0].length = "short"
        items[6].fabric = "linen"
        let all = try await search(items, limit: 15, locked: ["shoes-0"])
        let first = try await search(items, limit: 4, locked: ["shoes-0"])
        let skipped = Set(first.map(\.signature))
        let rest = try await search(items, limit: 11, locked: ["shoes-0"], skipped: skipped)
        #expect(rest.count == 11)
        #expect(Set(rest.map(\.signature)) == Set(all.map(\.signature)).subtracting(skipped))
    }

    @Test func styleSpacingCannotBypassDislikesOrSpendExtraSlots() async throws {
        var items = group(.onePiece, count: 1) + group(.shoes, count: 1)
        items[0].styleCues = ["Old  Money", "Smart Casual", " SMART\tCasual ", "复古"]
        let request = StylingRequest(requestID: "fixed", preferredGarmentIDs: ["shoes-0"])
        let preferences = StylingPreferenceProfile(dislikedStyleFamilies: [" OLD money "])
        let looks = try await StylingCandidateGenerator().generate(
            garments: items, preferences: preferences, body: nil, request: request, principles: [])
        #expect(looks.map(\.styleDirection) == ["Smart Casual", "复古"])
        #expect(looks.allSatisfy { $0.garmentIDs.contains("shoes-0") })
        let excluded = StylingCandidate(garmentIDs: items.map(\.id), styleDirection: "Old  Money")
        let evaluation = try await StylingRuleEvaluator().evaluate(
            excluded, garments: items, preferences: preferences, body: nil, request: request)
        #expect(evaluation.dimensionScores.first { $0.dimension == .personalStyle }?.score == 25)
    }

    @Test func blankLabelsCannotBlockAllowedStyleFallbacks() async throws {
        var items = group(.onePiece, count: 1) + group(.shoes, count: 1)
        items[0].styleCues = [" ", "复古"]
        func directions(_ wardrobe: [StylingGarment], preferred: [String], disliked: [String]) async throws -> [String] {
            try await StylingCandidateGenerator().generate(
                garments: wardrobe,
                preferences: .init(preferredStyleFamilies: preferred, dislikedStyleFamilies: disliked),
                body: nil, request: .init(requestID: "fixed", preferredGarmentIDs: ["shoes-0"]),
                principles: []
            ).map(\.styleDirection)
        }
        let recorded = try await directions(items, preferred: ["  "], disliked: ["自然日常"])
        #expect(recorded == ["复古"])
        let ordinary = try await directions(items, preferred: [], disliked: ["复古"])
        #expect(ordinary == ["自然日常"])
        let blocked = try await directions(items, preferred: [], disliked: ["复古", " 自然日常 "])
        #expect(blocked.isEmpty)
    }

    @Test func tinyBudgetKeepsPracticalFallbackUntilEvaluation() async throws {
        let dresses = group(.onePiece, count: 48)
        let shoes = group(.shoes, count: 2)
        let bags = group(.bag, count: 3)
        let pin: Set<String> = ["shoes-0"]
        let ordered = try await search(dresses + shoes, limit: dresses.count, locked: pin)
        let ids = ordered.compactMap { $0.garmentIDs.first { $0.hasPrefix("onePiece-") } }
        try #require(ids.count == dresses.count)
        let skipped = Set(ids.prefix(44).map { $0 + "|shoes-0" })
        let request = StylingRequest(requestID: "fixed", lifestyle: .init(occasion: "通勤"),
                                     preferredGarmentIDs: pin, excludedOutfitSignatures: skipped)
        let engine = StylingEngine(generator: StylingCandidateGenerator(maximumCandidates: 1))
        func run(_ items: [StylingGarment]) async throws -> StylingEngineResult {
            try await engine.recommend(garments: items, preferences: .init(), request: request)
        }
        var wardrobe = dresses + shoes + bags
        let fresh = try await run(wardrobe)
        #expect(fresh.candidates.first?.signature == ids[44] + "|shoes-0")
        for index in wardrobe.indices where ids.suffix(4).contains(wardrobe[index].id) {
            wardrobe[index].fitObservation = .tooSmall
            wardrobe[index].formality = 1
        }
        let result = try await run(wardrobe)
        let reversed = try await run(Array(wardrobe.reversed()))
        #expect(result == reversed)
        #expect(result.candidates.count == 1)
        #expect(result.candidates.first?.garmentIDs.contains(ids[0]) == true)
        #expect(result.candidates.first?.garmentIDs.contains("shoes-0") == true)
        #expect(result.evaluations.first?.findings.contains { $0.severity == .soft } == false)
    }

    @Test func bagVariantsCannotCrowdOutEveryFreshDress() async throws {
        let items = group(.onePiece, count: 3) + group(.shoes, count: 1) + group(.bag, count: 1)
        let pin: Set<String> = ["shoes-0"]
        let first = try await search(items, limit: 3, locked: pin)
        let dresses = first.compactMap { $0.garmentIDs.first { $0.hasPrefix("onePiece-") } }
        try #require(Set(dresses).count == 3)
        for budget in [1, 2] {
            let skipped = Set(dresses.prefix(budget).map { $0 + "|shoes-0" })
            let next = try await search(items, limit: budget, locked: pin, skipped: skipped)
            #expect(next.count == budget)
            #expect(next.contains { $0.garmentIDs.contains(dresses[budget]) })
            #expect(next.allSatisfy { $0.garmentIDs.contains("shoes-0") && !skipped.contains($0.signature) })
            let replay = try await search(Array(items.reversed()), limit: budget, locked: pin, skipped: skipped)
            #expect(replay == next)
        }
        let all = Set(dresses.map { $0 + "|shoes-0" })
        let fallback = try await search(items, limit: 1, locked: pin, skipped: all)
        #expect(fallback.first?.signature == "bag-0|" + dresses[0] + "|shoes-0")
    }

    private func search(_ items: [StylingGarment], limit: Int, locked: Set<String> = [],
                        skipped: Set<String> = []) async throws -> [StylingCandidate] {
        try await StylingCandidateGenerator(maximumCandidates: limit).generate(
            garments: items,
            preferences: StylingPreferenceProfile(preferredStyleFamilies: ["通勤", "简约", "自然"]),
            body: nil,
            request: StylingRequest(requestID: "fixed", preferredGarmentIDs: locked,
                                    excludedOutfitSignatures: skipped),
            principles: []
        )
    }

    private func group(_ role: StylingGarmentRole, count: Int) -> [StylingGarment] {
        (0..<count).map { StylingGarment(id: "\(role.rawValue)-\($0)", name: role.rawValue, role: role) }
    }

    @Test func limitedSearchVariesLayersFootwearAndBagsBeforeRepeatingLabels() async throws {
        let base = group(.top, count: 1) + group(.bottom, count: 1)
        let extras = group(.shoes, count: 3) + group(.outerwear, count: 2) + group(.bag, count: 2)
        let items = base + extras + group(.accessory, count: 8)
        let results = try await search(items, limit: 6)
        let replay = try await search(Array(items.reversed()), limit: 6)
        #expect(results == replay)
        #expect(Set(results.map(\.signature)).count == 6)
        #expect(Set(results.map(\.styleDirection)).count == 3)
        let used = Set(results.flatMap(\.garmentIDs))
        #expect(Set(extras.map(\.id)).isSubset(of: used))
        #expect(results.contains { $0.garmentIDs.count == 3 })
    }

    @Test func tinyBudgetSharesLockedShoesAcrossFoundationsAndHonorsSkip() async throws {
        let items = group(.onePiece, count: 1) + group(.top, count: 2) + group(.bottom, count: 2)
            + group(.shoes, count: 2) + group(.bag, count: 3)
        let first = try await search(items, limit: 3, locked: ["shoes-0"])
        let skipped = try #require(first.first?.signature)
        let results = try await search(items, limit: 3, locked: ["shoes-0"], skipped: [skipped])
        #expect(results.count == 3)
        #expect(results.allSatisfy { $0.garmentIDs.contains("shoes-0") && $0.signature != skipped })
        #expect(results.contains { $0.garmentIDs.contains("onePiece-0") })
        #expect(results.contains { $0.garmentIDs.contains("top-0") })
        #expect(results.contains { $0.garmentIDs.contains("top-1") })
    }
}
