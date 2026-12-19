import Testing
@testable import StylingCore

/// Observe the generator's actual output before the ranker trims it to three looks.
private actor RecordedSearch: StylingCandidateGenerating {
    let generator: StylingCandidateGenerator
    private(set) var candidates: [StylingCandidate] = []

    init(_ generator: StylingCandidateGenerator) {
        self.generator = generator
    }

    func generateWithFeedback(
        garments: [StylingGarment], preferences: StylingPreferenceProfile,
        body: BodyProportionProfile?, request: StylingRequest, principles: [StylePrinciple]
    ) async throws -> StylingSearchResult {
        let batch = try await generator.generateWithFeedback(
            garments: garments, preferences: preferences, body: body, request: request, principles: principles)
        candidates = batch.candidates
        return batch
    }
}

struct LargeClosetTests {
    @Test func plannerReachesDistinctPairAfterSkippingBasicLook() async throws {
        var input = fixture()
        input.items.removeAll { !($0.id.hasPrefix("shirt-") || $0.id.hasPrefix("pants-") || $0.id == "flats") }
        input.lockedItemId = "flats"
        input.excluding = [["flats", "pants-0", "shirt-0"]]
        // Put two small groups beyond the first 900 diagonal pairs. Rotation
        // depends on IDs and session, not on the recorded garment attributes.
        let seed = LegacyStylingInputAdapter.request(from: input).requestID
        func order(_ slot: Slot) -> [Int] {
            input.items.indices.filter { input.items[$0].slot == slot }.sorted {
                StylingCandidateGenerator.stableID("\(seed)|\(input.items[$0].id)") <
                StylingCandidateGenerator.stableID("\(seed)|\(input.items[$1].id)")
            }
        }
        let tops = order(.top), bottoms = order(.bottom)
        let start = try #require((0..<10).first { n in
            !tops[n...n+2].contains { input.items[$0].id == "shirt-0" } &&
            !bottoms[n+27...n+29].contains { input.items[$0].id == "pants-0" }
        })
        let shirts = Set(tops[start...start+2].map { input.items[$0].id })
        let pants = Set(bottoms[start+27...start+29].map { input.items[$0].id })
        for i in input.items.indices where input.items[i].slot != .shoes {
            let id = input.items[i].id
            input.items[i].length = shirts.contains(id) ? "short" : "regular"
            input.items[i].materialFeel = pants.contains(id) ? "drape" : "crisp"
            if pants.contains(id) {
                input.items[i].color = "#333333"
                input.items[i].colorName = "深灰"
            }
        }
        let planner = LegacyStylingShadowRunner.outfitPlanner
        let startTime = ContinuousClock.now
        let result = try await planner.run(input: input, profile: Profile())
        print("81 items, locked flats, skipped basic: \(startTime.duration(to: .now)), \(result.candidates.map(\.signature))")
        #expect(result.candidates.count == 3)
        #expect(result.candidates.contains { !shirts.isDisjoint(with: $0.garmentIDs) && !pants.isDisjoint(with: $0.garmentIDs) })
        #expect(result.candidates.allSatisfy { $0.garmentIDs.contains("flats") && $0.signature != "flats|pants-0|shirt-0" })
        input.items.reverse()
        let reversed = try await planner.run(input: input, profile: Profile())
        #expect(reversed == result)
    }

    #if DEBUG || SOFU_OUTFIT_PLANNER
    @Test @MainActor func latestRequestAloneRunsAfterBurst() async throws {
        let gate = StylingPreviewResults.RequestGate()
        var input = fixture()
        let templates = input.items
        input.items = (0..<400).map { index in
            var item = templates[[4, 5, 0, 1][index % 4]]
            item.id = "usable-\(index)"
            return item
        }
        let runner = LegacyStylingShadowRunner()
        input.lockedItemId = "usable-0"
        let old = gate.begin()
        let initial = try await runner.run(input: input, profile: Profile())
        let first = try #require(initial.candidates.first)
        input.excluding = [first.garmentIDs.sorted()]
        input.occasion = .casual
        input.ctx.occasion = .casual
        let clock = ContinuousClock()
        let start = clock.now
        let tasks = (0..<20).map { _ in
            let ticket = gate.begin()
            return Task { @MainActor in
                await gate.ready(ticket, coalesce: true) ? ticket : nil
            }
        }
        var starts = 0
        for task in tasks {
            guard let ticket = await task.value else { continue }
            starts += 1
            let compute = clock.now
            let result = try await runner.run(input: input, profile: Profile())
            print("400 items, engine \(compute.duration(to: clock.now)), burst total \(start.duration(to: clock.now))")
            #expect(gate.accepts(ticket))
            #expect(!gate.accepts(old))
            #expect(result.candidates.count == 3)
            #expect(result.candidates.allSatisfy { $0.garmentIDs.contains("usable-0") && $0.signature != first.signature })
            let restart = gate.begin()
            #expect(!gate.accepts(ticket))
            #expect(await gate.ready(restart, coalesce: false))
            let repeated = try await runner.run(input: input, profile: Profile())
            #expect(repeated == result)
        }
        #expect(starts == 1)
        let cancelled = gate.begin()
        let task = Task { @MainActor in await gate.ready(cancelled, coalesce: true) }
        task.cancel()
        #expect(await task.value == false)
    }
    #endif


    @Test func usableWardrobesKeepStableFirstScreen() async throws {
        let roles: [StylingGarmentRole] = [.top, .top, .top, .bottom, .bottom, .onePiece,
                                          .outerwear, .shoes, .bag, .accessory]
        for count in [20, 100, 400] {
            let items = (0..<count).map { i in
                StylingGarment(id: "item-\(i)", name: "单品\(i)", role: roles[i % roles.count])
            }
            let request = StylingRequest(requestID: "mixed-usable", requestedLookCount: 3)
            let search = RecordedSearch(StylingCandidateGenerator())
            let engine = StylingEngine(generator: search)
            var baseline: StylingEngineResult?
            for wardrobe in [items, Array(items.reversed())] {
                let result = try await engine.recommend(garments: wardrobe, preferences: .init(), request: request)
                let raw = await search.candidates
                #expect(raw.count == (count == 20 ? 312 : 900))
                #expect(Set(raw.map(\.signature)).count == raw.count)
                #expect(result.candidates.count == 3)
                #expect(result.evaluations.allSatisfy { $0.isEligible })
                if let baseline { #expect(result == baseline) }
                baseline = result
            }
        }
    }
    private func fixture() -> FiveInput {
        func item(_ id: String, _ slot: Slot) -> Item {
            Item(id: id, name: id, slot: slot, color: "#24364A", colorName: "藏蓝",
                 tone: .cool, isAccent: false, style: [], tags: [], formality: 3,
                 minTemp: 12, maxTemp: 27, owned: true, img: id)
        }
        // 40 × 40 eligible foundations, independent of bags and accessories.
        var items = [item("flats", .shoes), item("tote", .bag), item("otherBag", .bag), item("watch", .acc)]
        for i in 0..<40 {
            items.append(item("shirt-\(i)", .top))
            items.append(item("pants-\(i)", .bottom))
            var dirty = item("dirty-\(i)", .top)
            dirty.inHamper = true
            var washing = item("washing-\(i)", .shoes)
            washing.laundry = true
            var stored = item("stored-\(i)", .bottom)
            stored.stowed = true
            var wishlist = item("wishlist-\(i)", .shoes)
            wishlist.owned = false
            var muted = item("muted-\(i)", .top)
            muted.userDisliked = true
            items += [dirty, washing, stored, wishlist, muted, item("skip-\(i)", .bottom)]
        }
        return FiveInput(items: items, occasion: .commute, intent: nil,
                         city: City(sky: "小雨", feelsLike: 21, humidity: 80, wind: 2, isUnknown: false),
                         ctx: SixContext(occasion: .commute, intent: nil, height: nil, bust: nil,
                                         waist: nil, hips: nil, coldest: 21),
                         anchors: [], dateKey: "2026-05-18", lockedItemId: "tote",
                         avoid: Set((0..<40).map { "skip-\($0)" }))
    }

    @Test func largeClosetBoundsRawSearchAndKeepsDistinctLooks() async throws {
        var input = fixture()
        let allowed = Set(input.items.filter {
            $0.inRecPool && $0.userDisliked != true && !input.avoid.contains($0.id)
        }.map(\.id))
        #expect(input.items.count == 324)
        #expect(allowed.count == 84)

        func run(_ snapshot: FiveInput, generator: StylingCandidateGenerator) async throws
            -> (StylingEngineResult, [StylingCandidate]) {
            let search = RecordedSearch(generator)
            let runner = LegacyStylingShadowRunner(engine: StylingEngine(generator: search))
            let result = try await runner.run(input: snapshot, profile: Profile())
            let batch = await search.candidates
            // This fixture has enough valid combinations to saturate each budget.
            #expect(batch.count == generator.maximumCandidates)
            #expect(batch.allSatisfy {
                let ids = Set($0.garmentIDs)
                return ids.isSubset(of: allowed) && ids.contains("tote") && ids.contains("flats")
            })
            #expect(result.candidates.count == 3)
            #expect(result.candidates.map(\.id) == result.evaluations.map(\.candidateID))
            #expect(result.evaluations.allSatisfy { $0.isEligible && $0.weightedScore.isFinite })
            let bodies = result.candidates.map { look in
                look.garmentIDs.filter { $0.hasPrefix("shirt-") || $0.hasPrefix("pants-") }.sorted()
            }
            #expect(bodies.allSatisfy { $0.count == 2 })
            #expect(Set(bodies).count == 3)
            #if DEBUG
            let preview = StylingPreviewResults.shadow(result)
            #expect(preview.looks.map(\.ids) == result.candidates.map(\.garmentIDs))
            #expect(preview.looks.allSatisfy { !$0.reasons.isEmpty })
            #endif
            return (result, batch)
        }

        let standard = StylingCandidateGenerator()
        #expect(standard.maximumCandidates <= 900)
        let (initial, original) = try await run(input, generator: standard)
        let first = try #require(initial.candidates.first)
        input.recentOutfits = [first.garmentIDs.sorted()]
        let (recent, repeated) = try await run(input, generator: standard)
        // Recent history affects evaluation, not search eligibility.
        #expect(original.map(\.id) == repeated.map(\.id))
        #expect(repeated.contains { $0.id == first.id })
        #expect(!recent.candidates.contains { $0.signature == first.signature })

        let tight = StylingCandidateGenerator(maximumCandidates: 7)
        let (limited, _) = try await run(input, generator: tight)
        input.items.reverse()
        let (reversed, _) = try await run(input, generator: tight)
        #expect(limited == reversed)
    }
}
