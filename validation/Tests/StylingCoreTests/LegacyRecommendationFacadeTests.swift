import Foundation
import Testing
@testable import StylingCore

struct LegacyRecommendationFacadeTests {
    private func wardrobe() -> [Item] {
        [
            Item(id: "facade-top-a", name: "白色宽松衬衫", slot: .top, color: "#FFFFFF", colorName: "白", tone: .neutral, isAccent: false, style: ["Cityboy"], tags: [], formality: 3, minTemp: 5, maxTemp: 30, owned: true, img: "top-a"),
            Item(id: "facade-top-b", name: "蓝色衬衫", slot: .top, color: "#334E68", colorName: "蓝", tone: .cool, isAccent: false, style: ["通勤"], tags: [], formality: 3, minTemp: 5, maxTemp: 30, owned: true, img: "top-b"),
            Item(id: "facade-bottom", name: "黑色直筒裤", slot: .bottom, color: "#222222", colorName: "黑", tone: .neutral, isAccent: false, style: ["极简"], tags: [], formality: 3, minTemp: 0, maxTemp: 35, owned: true, img: "bottom"),
            Item(id: "facade-shoes", name: "日常鞋", slot: .shoes, color: "#333333", colorName: "灰", tone: .neutral, isAccent: false, style: [], tags: [], formality: 2, minTemp: 0, maxTemp: 35, owned: true, img: "shoes")
        ]
    }

    private func input(items: [Item]) -> FiveInput {
        FiveInput(
            items: items, occasion: .casual, intent: .relaxed, city: .unknown,
            ctx: SixContext(occasion: .casual, intent: .relaxed, height: nil, bust: nil, waist: nil, hips: nil, coldest: nil),
            anchors: [], dateKey: "2026-12-24"
        )
    }

    @Test func facadeConnectsLegacyInputsToCandidatesEvaluationRankingAndReasons() async throws {
        let items = wardrobe()
        let track = StyleTrack(styles: ["Cityboy": 0.9], colors: ["黑": 0.8], fits: ["直筒": 0.85])
        let dna = StyleDNA(summary: ["克制日常"], signatures: ["低对比"], keep: ["自然"], never: ["荧光色"], palette: ["黑", "白"], families: [FamilyWeight(id: "Cityboy", weight: 0.8)], growth: [], updated: "2026-12-24")
        let taste = TasteProfile(scalars: ["silhouette": 0.4], cats: ["material": ["棉": 0.5]], signals: 3)
        let response = await LegacyRecommendationFacade().recommend(
            input: input(items: items), profile: Profile(height: 170, legLengthCm: 100),
            styleTrack: track, dna: dna, taste: taste,
            explicitStyleBoundaries: ["不穿荧光色"], requestedLookCount: 3
        )

        #expect(response.status == .success)
        #expect(!response.candidates.isEmpty)
        #expect(response.evaluations.count == response.candidates.count)
        #expect(response.rankingAudit?.orderedCandidateIDs == response.candidates.map(\.id))
        #expect(Set(response.recommendationReasons.keys) == Set(response.candidates.map(\.id)))
        #expect(response.candidates.allSatisfy { candidate in
            candidate.garmentIDs.allSatisfy { id in items.contains { $0.id == id && $0.owned } }
        })
    }

    @Test func facadeReturnsExplicitFailuresForMissingAndInvalidInput() async {
        let missing = await LegacyRecommendationFacade().recommend(input: nil, profile: Profile())
        #expect(missing.status == .failed)
        #expect(missing.failure == .missingInput("FiveInput 缺失，无法建立推荐请求。"))
        #expect(missing.candidates.isEmpty)

        let invalid = await LegacyRecommendationFacade().recommend(input: input(items: []), profile: Profile())
        #expect(invalid.status == .failed)
        #expect(invalid.failure == .noUsableWardrobe("衣橱为空，没有可供推荐的单品。"))
        #expect(invalid.diagnostics.contains("衣橱为空，没有可供推荐的单品。"))
    }

    @Test func facadeDoesNotReturnRejectedOrUnavailableWardrobeItems() async {
        let items = wardrobe().map { item -> Item in
            var copy = item
            if copy.id == "facade-top-a" { copy.status = .dirty }
            return copy
        }
        let response = await LegacyRecommendationFacade().recommend(
            input: input(items: items), profile: Profile(), requestedLookCount: 2
        )
        #expect(response.status != .failed)
        #expect(response.candidates.allSatisfy { !$0.garmentIDs.contains("facade-top-a") })
        #expect(response.candidates.allSatisfy { candidate in
            candidate.garmentIDs.allSatisfy { id in
                items.contains { $0.id == id && $0.owned && $0.status == .clean }
            }
        })
    }
}


extension LegacyRecommendationFacadeTests {
    @Test func legacyOutdoorHourConversionSaturatesBeforeMultiplication() {
        let fixture = input(items: [])
        let twoHours = LegacyStylingInputAdapter.request(from: fixture, outdoorTime: "2小时")
        let twentyFourHours = LegacyStylingInputAdapter.request(from: fixture, outdoorTime: "24小时")
        let extremeHours = LegacyStylingInputAdapter.request(from: fixture, outdoorTime: "\(Int.max)小时")
        let ninetyMinutes = LegacyStylingInputAdapter.request(from: fixture, commuteLength: "90", outdoorTime: nil)

        #expect(twoHours.lifestyle.expectedOutdoorExposureMinutes == 120)
        #expect(twentyFourHours.lifestyle.expectedOutdoorExposureMinutes == 1440)
        #expect(extremeHours.lifestyle.expectedOutdoorExposureMinutes == 1440)
        #expect(ninetyMinutes.lifestyle.expectedOutdoorExposureMinutes == 90)
    }
}



private enum FacadeTestFailure: Error { case expected }

private struct FacadeEmptyGenerator: StylingCandidateGenerating {
    func generate(
        garments: [StylingGarment], preferences: StylingPreferenceProfile,
        body: BodyProportionProfile?, request: StylingRequest,
        principles: [StylePrinciple]
    ) async throws -> [StylingCandidate] { [] }
}

private struct FacadeFailingGenerator: StylingCandidateGenerating {
    func generate(
        garments: [StylingGarment], preferences: StylingPreferenceProfile,
        body: BodyProportionProfile?, request: StylingRequest,
        principles: [StylePrinciple]
    ) async throws -> [StylingCandidate] { throw FacadeTestFailure.expected }
}

extension LegacyRecommendationFacadeTests {
    @Test func facadeRejectsMissingProfileBlankDateAndBlankItemIDBeforeEngineExecution() async {
        let missingProfile = await LegacyRecommendationFacade().recommend(
            input: input(items: wardrobe()), profile: nil
        )
        #expect(missingProfile.status == .failed)
        #expect(missingProfile.failure != nil)

        for dateKey in ["", "   ", "\t\n"] {
            var badInput = input(items: wardrobe())
            badInput.dateKey = dateKey
            let response = await LegacyRecommendationFacade().recommend(
                input: badInput, profile: Profile()
            )
            #expect(response.status == .failed)
            #expect(response.failure == .invalidInput("dateKey 不能为空。"))
        }

        var blankIDItems = wardrobe()
        blankIDItems[0].id = " \t "
        let blankID = await LegacyRecommendationFacade().recommend(
            input: input(items: blankIDItems), profile: Profile()
        )
        #expect(blankID.status == .failed)
        #expect(blankID.failure == .invalidInput("衣橱中存在空 Item ID，已停止推荐以避免错误回溯。"))
    }

    @Test func facadeRejectsNonPositiveLookCountsAndCapsPositiveRequestsAtFive() async {
        for count in [0, -1, -20] {
            let response = await LegacyRecommendationFacade().recommend(
                input: input(items: wardrobe()), profile: Profile(), requestedLookCount: count
            )
            #expect(response.status == .failed)
            #expect(response.failure == .invalidInput("requestedLookCount 必须大于 0。"))
        }

        let response = await LegacyRecommendationFacade().recommend(
            input: input(items: wardrobe()), profile: Profile(), requestedLookCount: 99
        )
        #expect(response.status != .failed)
        #expect(response.candidates.count <= 5)
    }

    @Test func facadeDistinguishesEmptyEngineResultFromThrownEngineFailure() async {
        let empty = LegacyRecommendationFacade(
            runner: LegacyStylingShadowRunner(engine: StylingEngine(generator: FacadeEmptyGenerator()))
        )
        let noCandidates = await empty.recommend(
            input: input(items: wardrobe()), profile: Profile()
        )
        #expect(noCandidates.status == .noCandidates)
        #expect(noCandidates.failure == nil)
        #expect(noCandidates.candidates.isEmpty)
        #expect(noCandidates.evaluations.isEmpty)

        let failing = LegacyRecommendationFacade(
            runner: LegacyStylingShadowRunner(engine: StylingEngine(generator: FacadeFailingGenerator()))
        )
        let failure = await failing.recommend(
            input: input(items: wardrobe()), profile: Profile()
        )
        #expect(failure.status == .failed)
        #expect(failure.failure != nil)
        #expect(failure.candidates.isEmpty)
        #expect(failure.evaluations.isEmpty)
    }
}

extension LegacyRecommendationFacadeTests {
    @Test func proportionCalculatorPreservesExistingInclusiveRatioBoundaries() {
        let legLower = ProportionCalculator.from(Profile(height: 100, legLengthCm: 45))
        let legUpper = ProportionCalculator.from(Profile(height: 100, legLengthCm: 72))
        let legBelow = ProportionCalculator.from(Profile(height: 100, legLengthCm: 44))
        let legAbove = ProportionCalculator.from(Profile(height: 100, legLengthCm: 73))
        #expect(legLower.legMeasured && legLower.legRatio == 0.45 && legLower.legStatus == "short")
        #expect(legUpper.legMeasured && legUpper.legRatio == 0.72 && legUpper.legStatus == "long")
        #expect(!legBelow.legMeasured && legBelow.legRatio == nil)
        #expect(!legAbove.legMeasured && legAbove.legRatio == nil)

        let armLower = ProportionCalculator.from(Profile(height: 100, armLengthCm: 24))
        let armUpper = ProportionCalculator.from(Profile(height: 100, armLengthCm: 42))
        let armBelow = ProportionCalculator.from(Profile(height: 100, armLengthCm: 23))
        let armAbove = ProportionCalculator.from(Profile(height: 100, armLengthCm: 43))
        #expect(armLower.armMeasured && armLower.armStatus == "short")
        #expect(armUpper.armMeasured && armUpper.armStatus == "long")
        #expect(!armBelow.armMeasured)
        #expect(!armAbove.armMeasured)
    }

    @Test func proportionCalculatorRejectsNonPositiveMeasurementsAndIncompleteShapeEvidence() {
        for height in [0, -100] {
            let result = ProportionCalculator.from(Profile(height: height, legLengthCm: 50, armLengthCm: 30))
            #expect(!result.legMeasured && result.legRatio == nil)
            #expect(!result.armMeasured)
        }
        for legLength in [0, -1] {
            let result = ProportionCalculator.from(Profile(height: 100, legLengthCm: legLength))
            #expect(!result.legMeasured && result.legRatio == nil)
        }
        for armLength in [0, -1] {
            let result = ProportionCalculator.from(Profile(height: 100, armLengthCm: armLength))
            #expect(!result.armMeasured)
        }
        for missing in ["bust", "waist", "hips"] {
            let measured = Set(["bust", "waist", "hips"]).subtracting(Set([missing]))
            let result = ProportionCalculator.from(Profile(measured: measured))
            #expect(result.shape == nil)
        }
        let complete = ProportionCalculator.from(Profile(measured: ["bust", "waist", "hips"]))
        #expect(complete.shape == "measured")
    }
}


extension LegacyRecommendationFacadeTests {
    @Test func outdoorMinutesKeepsNumericValuesAssociatedWithTheirSourceUnits() {
        let fixture = input(items: [])
        let twoHours = LegacyStylingInputAdapter.request(from: fixture, commuteLength: nil, outdoorTime: "2小时")
        let twentyFourHours = LegacyStylingInputAdapter.request(from: fixture, commuteLength: nil, outdoorTime: "24小时")
        let extremeHours = LegacyStylingInputAdapter.request(from: fixture, commuteLength: nil, outdoorTime: "\(Int.max)小时")
        let fallbackMinutes = LegacyStylingInputAdapter.request(from: fixture, commuteLength: "90", outdoorTime: nil)
        let outdoorWalk = LegacyStylingInputAdapter.request(from: fixture, commuteLength: "2小时", outdoorTime: "户外步行30分钟")
        let sourcePrecedence = LegacyStylingInputAdapter.request(from: fixture, commuteLength: "2小时", outdoorTime: "30分钟")

        #expect(twoHours.lifestyle.expectedOutdoorExposureMinutes == 120)
        #expect(twentyFourHours.lifestyle.expectedOutdoorExposureMinutes == 1440)
        #expect(extremeHours.lifestyle.expectedOutdoorExposureMinutes == 1440)
        #expect(fallbackMinutes.lifestyle.expectedOutdoorExposureMinutes == 90)
        #expect(outdoorWalk.lifestyle.expectedOutdoorExposureMinutes == 30)
        #expect(sourcePrecedence.lifestyle.expectedOutdoorExposureMinutes == 30)
    }

    @Test func activityLevelMappingRejectsNegatedAndUnrecognizedPhrases() {
        let fixture = input(items: [])
        func activity(_ phrase: String) -> ActivityLevel {
            LegacyStylingInputAdapter.request(from: fixture, outdoorTime: phrase).lifestyle.activityLevel
        }

        #expect(activity("户外步行30分钟") == .outdoorActivity)
        #expect(activity("outdoor activity") == .outdoorActivity)
        for phrase in ["not outdoor", "no outdoor", "non-outdoor", "nonwalking",
                       "无户外", "非户外活动", "不适合户外", "没有徒步",
                       "无法识别的活动"] {
            #expect(activity(phrase) == .unknown)
        }
    }
}


extension LegacyRecommendationFacadeTests {
    @Test func outdoorMinutesParsesCompositeDecimalAndAbbreviatedUnits() {
        let fixture = input(items: [])
        let cases: [(String, Int)] = [
            ("1小时30分钟", 90),
            ("2小时15分钟", 135),
            ("0小时30分钟", 30),
            ("1小时60分钟", 120),
            ("1.5小时", 90),
            ("0.5小时", 30),
            ("1.25小时", 75),
            ("1.75小时", 105),
            ("2.5小时", 150),
            ("1h", 60),
            ("1.5h", 90),
            ("30m", 30),
            ("1h30m", 90),
            ("2h15m", 135),
            ("0.5h", 30),
            ("1hour30min", 90),
            ("1 hour 30 minutes", 90),
            ("户外步行30分钟", 30),
            ("30分钟", 30)
        ]

        for (phrase, expected) in cases {
            let request = LegacyStylingInputAdapter.request(
                from: fixture, commuteLength: nil, outdoorTime: phrase
            )
            #expect(request.lifestyle.expectedOutdoorExposureMinutes == expected)
        }
    }

    @Test func outdoorMinutesRetainsCapsNilFallbackAndOutdoorSourcePrecedence() {
        let fixture = input(items: [])
        let cappedComposite = LegacyStylingInputAdapter.request(
            from: fixture, commuteLength: nil, outdoorTime: "30小时15分钟"
        )
        let extremeHours = LegacyStylingInputAdapter.request(
            from: fixture, commuteLength: nil, outdoorTime: "\\(Int.max)小时"
        )
        let invalidOutdoor = LegacyStylingInputAdapter.request(
            from: fixture, commuteLength: "90", outdoorTime: "无法识别"
        )
        let missing = LegacyStylingInputAdapter.request(
            from: fixture, commuteLength: nil, outdoorTime: nil
        )
        let blank = LegacyStylingInputAdapter.request(
            from: fixture, commuteLength: nil, outdoorTime: "   "
        )

        #expect(cappedComposite.lifestyle.expectedOutdoorExposureMinutes == 1440)
        #expect(extremeHours.lifestyle.expectedOutdoorExposureMinutes == 1440)
        #expect(invalidOutdoor.lifestyle.expectedOutdoorExposureMinutes == nil)
        #expect(missing.lifestyle.expectedOutdoorExposureMinutes == nil)
        #expect(blank.lifestyle.expectedOutdoorExposureMinutes == nil)
    }
}
