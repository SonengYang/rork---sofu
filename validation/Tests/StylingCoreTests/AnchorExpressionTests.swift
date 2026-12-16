import Testing
@testable import StylingCore

struct AnchorExpressionTests {
    private func fixture() -> FiveInput {
        func item(_ id: String, _ slot: Slot) -> Item {
            Item(id: id, name: id, slot: slot, color: "#233344", colorName: "藏蓝",
                 tone: .cool, isAccent: false, style: [], tags: [], formality: 3,
                 minTemp: 15, maxTemp: 26, owned: true, img: id)
        }
        var shirt = item("shirt", .top)
        shirt.fit = "loose"
        var knit = item("knit", .top)
        knit.fit = "loose"
        knit.fitFeedback = "fit"
        var pants = item("pants", .bottom)
        pants.silhouette = "straight"
        // Actual fitType of anchor_km_u_01, with an intentionally absent slot recipe.
        let anchor = InspirationAnchor(id: "principle", category: "韩系极简",
            designParams: ["fitType": "上宽松+下直筒,松弛不垮"],
            slots: [.init(slot: "top", type: "衣橱没有的外套", color: "", fit: "")], tips: "")
        return FiveInput(items: [shirt, knit, pants, item("shoe", .shoes)],
            occasion: .commute, intent: nil,
            city: City(sky: "晴", feelsLike: 22, humidity: nil, wind: 1, isUnknown: false),
            ctx: SixContext(occasion: .commute, intent: nil, height: nil, bust: nil,
                            waist: nil, hips: nil, coldest: 22),
            anchors: [anchor], dateKey: "2026-05-18", lockedItemId: "pants")
    }

    private func advice(_ result: StylingEngineResult) -> [String] {
        result.evaluations.flatMap(\.revisionSuggestions).filter { $0.hasPrefix("可选 · 上宽松、下直筒") }
    }

    @Test(arguments: ["韩系极简", "日系复古"])
    func principleCanUseEitherTopWithoutInferringSize(family: String) async throws {
        var input = fixture()
        input.anchors[0].category = family
        let runner = LegacyStylingShadowRunner()
        let result = try await runner.run(input: input, profile: Profile())
        #expect(Set(result.candidates.map(\.signature)) == ["pants|shirt|shoe", "knit|pants|shoe"])
        #expect(result.candidates.allSatisfy { $0.transformations.isEmpty })
        #expect(advice(result).count == 2)
        #expect(advice(result).allSatisfy { !$0.contains("偏大") })
        #if DEBUG
        #expect(StylingPreviewResults.shadow(result).looks.allSatisfy { $0.reasons.contains { $0.contains("上宽松、下直筒") } })
        #endif
        input.anchors[0].designParams = [:]
        let control = try await runner.run(input: input, profile: Profile())
        #expect(advice(control).isEmpty)
        #expect(control.candidates == result.candidates)
        #expect(control.evaluations.map(\.weightedScore) == result.evaluations.map(\.weightedScore))
    }

    @Test func proportionTransfersWithoutRequiringTheAnchorStyleLabel() async throws {
        let input = fixture()
        let garments = LegacyItemAdapter.project(input.items)
        let principles = LegacyStylingInputAdapter.principles(from: input.anchors)
        var result = try await StylingEngine().recommend(
            garments: garments, preferences: StylingPreferenceProfile(preferredStyleFamilies: ["日常"]),
            request: StylingRequest(requestID: "different-label", preferredGarmentIDs: ["shirt"],
                                    requestedLookCount: 1))
        try #require(result.candidates.first?.styleDirection == "日常")
        LegacyTechniqueAdvice.annotate(&result, garments: garments, principles: principles)
        #expect(advice(result).count == 1)
        #expect(result.candidates.first?.styleDirection == "日常")
    }

    @Test func unsupportedOrConflictingFactsOnlySuppressAdvice() async throws {
        let changes: [(inout FiveInput) -> Void] = [
            { $0.items[0].fit = nil },
            { $0.items[0].fit = "slim" },
            { $0.items[0].fitFeedback = "small" },
            { $0.items[2].silhouette = nil },
            { $0.items[2].silhouette = "a" },
            { $0.items[2].fitFeedback = "small" },
            { $0.anchors[0].designParams["fitType"] = "上宽松+下直筒裙,仅限裙装" },
            { $0.anchors = [] }
        ]
        for change in changes {
            var input = fixture()
            input.lockedItemId = "shirt"
            change(&input)
            let result = try await LegacyStylingShadowRunner().run(input: input, profile: Profile())
            #expect(result.candidates.map(\.signature) == ["pants|shirt|shoe"])
            #expect(advice(result).isEmpty)
        }
    }

    @Test func fixedRequestPreservesColorAdviceAndHardExclusions() async throws {
        var input = fixture()
        input.anchors[0].designParams["colorStrategy"] = "monochrome"
        input.items[0].materialFeel = "glossy"
        input.items[2].materialFeel = "matte"
        input.excluding = [["knit", "pants", "shoe"]]
        let garments = LegacyItemAdapter.project(input.items)
        let principles = LegacyStylingInputAdapter.principles(from: input.anchors)
        var request = LegacyStylingInputAdapter.request(from: input)
        request.requestID = "fixed-anchor"
        let engine = StylingEngine()
        var result = try await engine.recommend(garments: garments, preferences: StylingPreferenceProfile(),
                                                request: request, principles: principles)
        LegacyTechniqueAdvice.annotate(&result, garments: garments, principles: principles)
        #expect(result.candidates.map(\.signature) == ["pants|shirt|shoe"])
        #expect(advice(result).count == 1)
        #expect(result.evaluations.flatMap(\.revisionSuggestions).contains { $0.contains("同色异质") })
        var replay = try await engine.recommend(garments: Array(garments.reversed()), preferences: StylingPreferenceProfile(),
                                                request: request, principles: principles)
        for _ in 0..<2 { LegacyTechniqueAdvice.annotate(&replay, garments: garments, principles: principles) }
        #expect(replay == result)
    }

    #if DEBUG
    @Test func currentFormStyleExplainsOnlyLinkedDirections() async throws {
        var input = fixture()
        input.styleGroup = "复古" // May be inferred. Never treat it as a form selection.
        input.anchors.append(InspirationAnchor(id: "other", category: "复古", designParams: [:], slots: [], tips: ""))
        let choices = [(id: "principle", tags: ["韩系", "极简"]), (id: "other", tags: ["复古"])]
        let runner = LegacyStylingShadowRunner()
        let result = try await runner.run(input: input, profile: Profile(), personalizationEnabled: false)
        let plain = StylingPreviewResults.shadow(result)
        #expect(plain.looks.count == 2)
        #expect(!plain.looks.flatMap(\.reasons).contains { $0.contains("当前表单") })
        #expect(StylingPreviewResults.FormStyle(nil, choices: choices) == nil)
        #expect(StylingPreviewResults.FormStyle("极", choices: choices) == nil)
        for (label, id) in [("极简", "principle"), ("复古", "other")] {
            let style = try #require(StylingPreviewResults.FormStyle(label, choices: choices))
            let preview = StylingPreviewResults.shadow(result, formStyle: style)
            #expect(preview.looks.map(\.ids) == plain.looks.map(\.ids))
            #expect(preview.looks.allSatisfy { $0.ids.contains("pants") })
            #expect(result.candidates.contains { $0.principleIDs.contains(id) })
            for (look, candidate) in zip(preview.looks, result.candidates) {
                let linked = look.reasons.contains { $0.contains("当前表单") && $0.contains(label) }
                #expect(linked == candidate.principleIDs.contains(id))
            }
        }
        input.excluding = [try #require(result.candidates.first).garmentIDs]
        let next = try await runner.run(input: input, profile: Profile(), personalizationEnabled: false)
        #expect(next.candidates.count == 1)
        #expect(next.candidates.first?.signature != result.candidates.first?.signature)
    }
    #endif

    @Test func coldCyclingFallbackKeepsHemCheckAlongsideWarmthWarnings() async throws {
        var input = fixture()
        input.lockedItemId = nil
        input.items.remove(at: 1)
        input.items[0].name = "宽松衬衫"
        input.items[0].fitFeedback = "large"
        input.items[1].name = "半身裙"
        input.items[1].id = "skirt"
        input.items[1].kind = "longSkirt"
        input.items[2].name = "平底鞋"
        input.items[2].fitFeedback = "large"
        input.commuteMode = "骑行"
        input.city.feelsLike = 12
        input.ctx.coldest = 12
        for length in ["floor", nil] {
            input.items[1].length = length
            let result = try await LegacyStylingShadowRunner().run(input: input, profile: Profile(), noGuidance: true)
            let look = try #require(result.candidates.first)
            #expect(result.candidates.count == 1)
            #expect(look.transformations.flatMap(\.targetGarmentIDs) == ["shirt"])
            let evaluation = try #require(result.evaluations.first)
            #expect(evaluation.isEligible)
            let practical = try #require(evaluation.dimensionScores.first { $0.dimension == .practicality })
            #expect(practical.score == (length == nil ? 88 : 66))
            let reasons = StylingPreviewResults.shadow(result, noGuidance: true).looks.flatMap(\.reasons)
            #expect(reasons.count <= 2)
            #expect(reasons.contains { $0.contains("偏薄") })
            #expect(reasons.filter { $0.contains("骑行") }.count == 1)
        }
    }

    @Test func largeShoesCannotEarnOversizeStylingCredit() async throws {
        var input = fixture()
        input.items[0].fitExtreme = "oversize"
        input.items[2].legLength = "floor"
        input.commuteMode = "骑行"
        input.city.feelsLike = 12
        let runner = LegacyStylingShadowRunner()
        let baseline = try await runner.run(input: input, profile: Profile())
        input.items[3].fitFeedback = "large"
        let large = try await runner.run(input: input, profile: Profile())
        #expect(LegacyItemAdapter.project(input.items[3]).fitObservation == .tooLarge)
        #expect(large.candidates.count == 2)
        #expect(large.candidates == baseline.candidates)
        #expect(large.evaluations.map(\.weightedScore) == baseline.evaluations.map(\.weightedScore))
        for evaluation in large.evaluations {
            #expect(evaluation.isEligible)
            let codes = evaluation.findings.map(\.code)
            #expect(!codes.contains("reinterpret_oversized_fit"))
            #expect(codes.contains("reported_large_fit"))
            #expect(codes.contains("check_mobility_and_hem_safety"))
            #expect(codes.contains("below_comfort_temperature"))
        }
        input.items[0].fitFeedback = "large"
        let mixed = try await runner.run(input: input, profile: Profile())
        let shirt = try #require(mixed.candidates.first { $0.garmentIDs.contains("shirt") })
        #expect(shirt.transformations.flatMap(\.targetGarmentIDs) == ["shirt"])
        input.items[3].fitFeedback = "small"
        let small = try await runner.run(input: input, profile: Profile())
        #expect(small.evaluations.count == 2)
        #expect(small.evaluations.allSatisfy { $0.isEligible && $0.findings.contains {
            $0.code == "check_tight_fit_comfort" && $0.affectedGarmentIDs == ["shoe"]
        } })
    }

    @Test func oversizeDesignDoesNotInventWearerFeedback() async throws {
        var input = fixture()
        let runner = LegacyStylingShadowRunner()
        let loose = try await runner.run(input: input, profile: Profile())
        // ItemReviewForm.setFit records both fields for the Oversize choice.
        input.items[0].fitExtreme = "oversize"
        let design = try await runner.run(input: input, profile: Profile())
        #expect(design == loose)
        #expect(advice(design).count == 2)
        #expect(design.candidates.allSatisfy { $0.transformations.isEmpty })
        let quiet = try await runner.run(input: input, profile: Profile(), noGuidance: true)
        #expect(quiet.candidates == design.candidates)
        #expect(advice(quiet).isEmpty)

        input.items[0].fitFeedback = "large"
        let reported = try await runner.run(input: input, profile: Profile())
        #expect(Set(reported.candidates.map(\.signature)) == ["pants|shirt|shoe", "knit|pants|shoe"])
        let shirt = try #require(reported.candidates.first { $0.garmentIDs.contains("shirt") })
        #expect(shirt.transformations.map(\.targetGarmentIDs) == [["shirt"]])
        #expect(reported.evaluations.allSatisfy { $0.isEligible })
        input.items[0].inHamper = true
        let dirty = try await runner.run(input: input, profile: Profile())
        #expect(dirty.candidates.map(\.signature) == ["knit|pants|shoe"])
    }
}
