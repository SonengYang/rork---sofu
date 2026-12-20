import Testing
@testable import StylingCore

struct TechniqueAdviceTests {
    @Test func textureAdviceTransfersAcrossStyleLabelsWithoutRelabelingTheLook() async throws {
        var input = fixture()
        let tags = StyleTagSet(styles: ["日常"], colors: [], fits: [])
        let profile = Profile(preferredStyleTags: [StyleTagEvidence(tags: tags)])
        let runner = LegacyStylingShadowRunner()
        let guided = try await runner.run(input: input, profile: profile)
        let look = try #require(guided.candidates.first)
        try #require(look.styleDirection == "日常")
        #expect(!look.principleIDs.contains("knowledge"))
        #expect(look.garmentIDs.contains("shirt"))
        #expect(tips(guided).count == 1)
        let quiet = try await runner.run(input: input, profile: profile, noGuidance: true)
        #expect(tips(quiet).isEmpty)
        #expect(quiet.candidates == guided.candidates)
        #expect(quiet.evaluations.map(\.weightedScore) == guided.evaluations.map(\.weightedScore))
        #if DEBUG
        let form = StylingPreviewResults.FormStyle("通勤", choices: [("knowledge", ["通勤"])])
        let reasons = StylingPreviewResults.shadow(guided, formStyle: form).looks.flatMap(\.reasons)
        #expect(reasons.contains { $0.contains("同色异质") })
        #expect(!reasons.contains { $0.contains("当前表单") })
        #endif
        input.items[1].materialFeel = nil
        let unknown = try await runner.run(input: input, profile: profile)
        #expect(tips(unknown).isEmpty)
    }

    private func fixture() -> FiveInput {
        func item(_ id: String, _ slot: Slot, _ feel: String?) -> Item {
            Item(id: id, name: id, slot: slot, color: "#233344", colorName: "藏蓝",
                 tone: .cool, isAccent: false, style: [], tags: [], formality: 3,
                 minTemp: 15, maxTemp: 26, owned: true, img: id, materialFeel: feel)
        }
        let anchor = InspirationAnchor(id: "knowledge", category: "通勤",
                                       designParams: ["colorStrategy": "monochrome"],
                                       slots: [.init(slot: "top", type: "不在衣橱的款式", color: "", fit: "")],
                                       tips: "")
        return FiveInput(items: [item("shirt", .top, "glossy"), item("pants", .bottom, "matte"),
                                 item("shoes", .shoes, nil)], occasion: .commute, intent: nil,
                         city: City(sky: "晴", feelsLike: 22, humidity: nil, wind: 1, isUnknown: false),
                         ctx: SixContext(occasion: .commute, intent: nil, height: nil, bust: nil,
                                         waist: nil, hips: nil, coldest: 22),
                         anchors: [anchor], dateKey: "2026-05-18", lockedItemId: "shirt")
    }

    private func tips(_ result: StylingEngineResult) -> [String] {
        result.evaluations.flatMap(\.revisionSuggestions).filter { $0.contains("同色异质") }
    }

    @Test func shadowUsesRealTechniqueWithoutChangingDecisions() async throws {
        let input = fixture()
        let runner = LegacyStylingShadowRunner()
        let result = try await runner.run(input: input, profile: Profile())
        let tip = try #require(tips(result).first)
        #expect(tip.contains("上衣有光泽、下装偏哑光"))
        #expect(result.candidates.first?.principleIDs == ["knowledge"])

        var control = input
        control.anchors[0].designParams["colorStrategy"] = "analogous"
        let plain = try await runner.run(input: control, profile: Profile())
        #expect(tips(plain).isEmpty)
        #expect(result.candidates == plain.candidates)
        var evaluations = result.evaluations
        evaluations[0].revisionSuggestions.removeAll { $0 == tip }
        #expect(evaluations == plain.evaluations)
    }

    @Test func incompleteConflictingOrUncomfortableFactsDoNotTriggerAdvice() async throws {
        let edits: [(inout FiveInput) -> Void] = [
            { $0.items[0].materialFeel = nil },
            { $0.items[0].materialFeel = "matte" },
            { $0.items[0].color = "#112233" },
            { $0.items[0].color2 = "#FFFFFF" },
            { $0.items[0].color = ""; $0.items[1].color = "" },
            { $0.items[0].colorName = "未知"; $0.items[1].colorName = "未知" },
            { $0.items[0].fitFeedback = "small" },
            { $0.city.feelsLike = 30 },
            { $0.anchors = [] }
        ]
        for edit in edits {
            var input = fixture()
            edit(&input)
            let result = try await LegacyStylingShadowRunner().run(input: input, profile: Profile())
            #expect(result.candidates.count == 1)
            #expect(tips(result).isEmpty)
        }
    }

    @Test func fixedRequestAnnotatesOnlyMatchingCandidatesOnce() async throws {
        let input = fixture()
        let principles = LegacyStylingInputAdapter.principles(from: input.anchors)
        var garments = LegacyItemAdapter.project(input.items)
        var alternate = garments[0]
        alternate.id = "alternate"
        alternate.materialFeel = nil
        garments.append(alternate)
        var result = try await StylingEngine().recommend(
            garments: garments, preferences: StylingPreferenceProfile(),
            request: StylingRequest(requestID: "fixed-technique", requestedLookCount: 2),
            principles: principles
        )
        let original = result
        try #require(result.candidates.count == 2)
        LegacyTechniqueAdvice.annotate(&result, garments: garments, principles: principles)
        LegacyTechniqueAdvice.annotate(&result, garments: garments, principles: principles)
        let advice = try #require(tips(result).first)
        #expect(tips(result).count == 1)
        let matching = try #require(result.candidates.first { $0.garmentIDs.contains("shirt") })
        let index = try #require(result.evaluations.firstIndex { $0.candidateID == matching.id })
        result.evaluations[index].revisionSuggestions.removeAll { $0 == advice }
        #expect(result == original)
    }

    @Test func adviceCannotRestoreRejectedOutfitOrUnavailableLock() async throws {
        var input = fixture()
        input.excluding = [["shirt", "pants", "shoes"]]
        let runner = LegacyStylingShadowRunner()
        let rejected = try await runner.run(input: input, profile: Profile())
        #expect(rejected.candidates.isEmpty)
        #expect(tips(rejected).isEmpty)
        input.excluding = []
        input.items[0].laundry = true
        let unavailable = try await runner.run(input: input, profile: Profile())
        #expect(unavailable.candidates.isEmpty)
        #expect(tips(unavailable).isEmpty)
    }

    #if DEBUG
    @Test func recordedOversizeTransfersProportionWithoutInventingFitFeedback() async throws {
        var input = fixture()
        input.anchors[0].designParams = ["fitType": "上宽松+下直筒"]
        input.items[1].silhouette = "straight"
        input.items[1].waistRise = "high"
        let runner = LegacyStylingShadowRunner.outfitPlanner
        func reasons(_ input: FiveInput, measured: Bool?) async throws -> [String] {
            let result = try await runner.run(input: input, profile: Profile(), personalizationEnabled: false,
                                              measuredHigherWaistCue: measured)
            let look = try #require(StylingPreviewResults.shadow(result).looks.first)
            return look.reasons
        }
        let unknown = try await reasons(input, measured: nil)
        #expect(!unknown.contains { $0.contains("上宽松") })
        input.items[0].fitExtreme = "oversize"
        let legacy = try await reasons(input, measured: nil)
        #expect(legacy.contains { $0.contains("上宽松") })
        #expect(!legacy.contains { $0.contains("偏大") || $0.contains("填写的比例") })
        let measured = try await reasons(input, measured: true)
        #expect(measured.contains { $0.contains("填写的比例") })
        input.items[0].fit = "loose"
        #expect(try await reasons(input, measured: nil) == legacy)
        input.items[0].fitExtreme = "tight"
        let corrected = try await reasons(input, measured: nil)
        #expect(!corrected.contains { $0.contains("上宽松") })
    }

    @Test func techniqueCardKeepsReportedShoeFitBesideWalkingAdvice() async throws {
        var input = fixture()
        input.anchors[0].designParams = ["fitType": "上宽松+下直筒"]
        input.items[0].fitExtreme = "oversize"
        input.items[1].silhouette = "straight"
        input.items[2].name = "黑色高跟鞋"
        let runner = LegacyStylingShadowRunner.outfitPlanner
        let normal = try await runner.run(input: input, profile: Profile())
        let baseline = try #require(StylingPreviewResults.shadow(normal).looks.first)
        #expect(baseline.reasons.contains { $0.contains("上宽松、下直筒") })
        #expect(!baseline.reasons.contains { $0.contains("偏大") })

        input.items[2].fitFeedback = "large"
        let result = try await runner.run(input: input, profile: Profile())
        let finding = try #require(result.evaluations.first?.findings.first { $0.code == "reported_large_fit" })
        #expect(finding.affectedGarmentIDs == ["shoes"])
        let trip = StylingPreviewResults.trip(input, mode: "步行", length: "1小时以上", outdoor: nil)
        let card = StylingPreviewResults.shadow(result, trip: (trip, input.items))
            .withTripAdvice(trip, items: input.items).markingVariants(of: input)
        let shown = try #require(card.looks.first)
        #expect(shown.ids == baseline.ids && shown.score == baseline.score)
        #expect(shown.reasons.contains { $0.contains("黑色高跟鞋") && $0.contains("偏大") })
        #expect(shown.reasons.contains { $0.contains("累脚") })
        input.items[0].fitFeedback = "small"
        let tight = try await runner.run(input: input, profile: Profile())
        let warnings = StylingPreviewResults.shadow(tight).looks.flatMap(\.reasons)
        #expect(warnings.contains { $0.contains("偏小") && $0.contains("偏大") })
        #expect(!warnings.contains { $0.contains("上宽松、下直筒") })
    }

    @Test func guidanceIsIndependentOfLearningAndSafety() async throws {
        var input = fixture()
        input.lockedItemId = nil
        input.commuteMode = "骑行"
        input.items[1].legLength = "floor"
        input.items[0].fit = "loose"
        input.items[1].silhouette = "straight"
        input.anchors[0].designParams["fitType"] = "上宽松+下直筒"
        input.items[0].style = ["通勤"]
        let tags = StyleTagSet(styles: ["通勤"], colors: [], fits: [])
        let profile = Profile(preferredStyleTags: [StyleTagEvidence(tags: tags)])
        let runner = LegacyStylingShadowRunner()
        let form = StylingPreviewResults.FormStyle("通勤", choices: [("knowledge", ["通勤"])])
        for learning in [true, false] {
            let guided = try await runner.run(input: input, profile: profile, personalizationEnabled: learning)
            let quiet = try await runner.run(input: input, profile: profile, personalizationEnabled: learning, noGuidance: true)
            let original = try #require(guided.evaluations.first)
            #expect(original.revisionSuggestions.filter { $0.hasPrefix("可选") }.count == 2)
            var expected = guided
            expected.evaluations[0].revisionSuggestions.removeAll { $0.hasPrefix("可选") }
            #expect(quiet == expected)
            let score = try #require(quiet.evaluations.first?.dimensionScores.first { $0.dimension == .personalStyle })
            #expect(score.score == (learning ? 94 : 75))
            let shown = StylingPreviewResults.shadow(quiet, formStyle: form, noGuidance: true).looks.flatMap(\.reasons)
            #expect(shown.contains { $0.contains("骑行") })
            #expect(shown.contains { $0.contains("当前表单") })
            #expect(!shown.contains { $0.contains("可选") })
            #expect(StylingPreviewResults.shadow(guided).looks.flatMap(\.reasons).contains { $0.contains("同色异质") })
        }
    }

    @Test func quietPreviewDoesNotResurfaceOversizeAdvice() async throws {
        var input = fixture()
        input.items[0].fitFeedback = "large"
        input.anchors = []
        let result = try await LegacyStylingShadowRunner().run(input: input, profile: Profile(), noGuidance: true)
        let preview = StylingPreviewResults.shadow(result, noGuidance: true)
        let look = try #require(preview.looks.first)
        #expect(!look.reasons.isEmpty)
        #expect(StylingPreviewResults.shadow(result).looks.flatMap(\.reasons).contains { $0.contains("宽松轮廓") })
        #expect(!look.reasons.contains { $0.contains("宽松轮廓") })
        input.items[2].name = "高跟鞋"
        let trip = StylingPreviewResults.trip(input, mode: "步行", length: "1小时以上", outdoor: nil)
        let travel = preview.withTripAdvice(trip, items: input.items)
        #expect(travel.looks.flatMap(\.reasons).contains { $0.contains("累脚") })
    }
    #endif
}
