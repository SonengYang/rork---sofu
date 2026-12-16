import Testing
@testable import StylingCore

struct SearchBudgetTests {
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
