import Testing
@testable import StylingCore

struct TechniqueAdviceTests {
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
}
