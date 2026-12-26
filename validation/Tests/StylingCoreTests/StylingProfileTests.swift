import Foundation
import Testing
@testable import StylingCore

struct StylingProfileTests {
    @Test func stableDNAAndHistoricalTrackValuesAreAdaptedWithoutPromotingWeakSignals() {
        let dna = StyleDNA(
            summary: ["常穿利落的深色上衣"],
            signatures: ["偏好直线廓形"],
            keep: ["保留自然层次"],
            never: ["不穿高跟鞋"],
            likedDirections: ["更松弛的叠穿"],
            palette: ["黑"],
            families: [FamilyWeight(id: "干练", weight: 0.8), FamilyWeight(id: "低置信", weight: 0.1)],
            growth: ["尝试更多层次"],
            updated: "2026-12-24",
            sources: 12,
            sourceBreakdown: [StyleEvidenceSource(kind: "own_photo", count: 4, updated: "2026-12-24"), StyleEvidenceSource(kind: "liked_reference", count: 8, updated: "2026-12-24")]
        )
        let track = StyleTrack(
            kind: "workday",
            styles: ["干练": 0.9, "弱信号": 0.1],
            colors: ["黑": 0.8],
            fits: ["合身": 0.7],
            materials: ["挺括": 0.75]
        )
        let preferences = LegacyStylingInputAdapter.preferences(
            profile: Profile(), track: track, dna: dna
        )

        #expect(preferences.styleDNANever == ["不穿高跟鞋"])
        #expect(preferences.styleDNALikedDirections == ["更松弛的叠穿"])
        #expect(preferences.styleDNAGrowth == ["尝试更多层次"])
        #expect(preferences.styleFamilyWeights?.map { $0.id } == ["干练"])
        #expect(preferences.styleTrackStyleWeights?["干练"] == 0.9)
        #expect(preferences.styleTrackStyleWeights?["弱信号"] == nil)
        #expect(preferences.styleTrackColorWeights?["黑"] == 0.8)
        #expect(preferences.styleTrackFitWeights?["合身"] == 0.7)
        #expect(preferences.styleTrackMaterialWeights?["挺括"] == 0.75)
    }


    @Test func equalHistoricalStyleWeightsUseLexicalTieBreakRegardlessOfInsertionOrder() async throws {
        let garments = [
            StylingGarment(id: "top", name: "a-minimal 上衣", role: .top, styleCues: ["a-minimal"]),
            StylingGarment(id: "bottom", name: "直筒裤", role: .bottom)
        ]
        let candidate = StylingCandidate(garmentIDs: ["top", "bottom"], styleDirection: "minimal")
        let styleEntries = [("minimal", 0.8), ("a-minimal", 0.8)]
        let familyEntries = [
            FamilyWeight(id: "minimal", weight: 0.8),
            FamilyWeight(id: "a-minimal", weight: 0.8)
        ]
        let orders = [[0, 1], [1, 0]]

        for order in orders {
            let styleWeights = Dictionary(uniqueKeysWithValues: order.map { styleEntries[$0] })
            let familyWeights = order.map { familyEntries[$0] }
            let result = try await StylingRuleEvaluator().evaluate(
                candidate, garments: garments,
                preferences: StylingPreferenceProfile(
                    styleFamilyWeights: familyWeights,
                    styleTrackStyleWeights: styleWeights
                ),
                body: nil, request: StylingRequest()
            )
            let evidence = result.styleProfileEvidence ?? []
            #expect(evidence.first { $0.id == "profile-history-style-track" }?.matchedFacts.first == "a-minimal")
            #expect(evidence.first { $0.id == "profile-dna-family-weight" }?.matchedFacts.first == "a-minimal")
            #expect(!result.hasHardViolation)
        }
    }

    @Test func personalStyleScoreUsesExplicitColorsMaterialsFitsAndDNA() async throws {
        let garments = [
            StylingGarment(id: "top", name: "黑色挺括宽松上衣", role: .top,
                colorFamily: "黑", styleCues: ["干练"], fit: "loose", fabric: "棉", materialFeel: "crisp"),
            StylingGarment(id: "bottom", name: "白色直筒裤", role: .bottom,
                colorFamily: "白", silhouette: "straight", fit: "regular")
        ]
        let preferences = StylingPreferenceProfile(
            preferredStyleFamilies: ["干练"],
            likedColors: ["黑"],
            dislikedColors: ["白"],
            preferredSilhouettes: ["微宽松"],
            styleDNALikedDirections: ["利落"],
            styleDNAKeep: ["黑色挺括宽松上衣"],
            styleFamilyWeights: [FamilyWeight(id: "干练", weight: 0.8)],
            styleTrackStyleWeights: ["干练": 0.9],
            styleTrackColorWeights: ["黑": 0.8],
            styleTrackMaterialWeights: ["挺括": 0.8],
            styleTrackFitWeights: ["微宽松": 0.8],
            preferredMaterials: ["挺括"]
        )
        let result = try await StylingRuleEvaluator().evaluate(
            StylingCandidate(garmentIDs: ["top", "bottom"], styleDirection: "干练"),
            garments: garments, preferences: preferences, body: nil, request: StylingRequest()
        )
        let evidence = result.styleProfileEvidence ?? []
        #expect(evidence.contains { $0.id == "profile-history-style-track" })
        #expect(evidence.contains { $0.id == "profile-dna-family-weight" })
        #expect(evidence.contains { $0.id == "profile-liked-colors" })
        #expect(evidence.contains { $0.id == "profile-disliked-colors" && $0.scoreDelta < 0 })
        #expect(evidence.contains { $0.id == "profile-liked-materials" })
        #expect(evidence.contains { $0.id == "profile-liked-fits" })
        #expect(evidence.contains { $0.id == "profile-dna-established-habits" })
        #expect(!result.hasHardViolation)
        #expect(result.dimensionScores.first { $0.dimension == StylingScoreDimension.personalStyle }?.explanation.contains("个人画像权重") == true)
    }

    @Test func historicalStyleTrackAndDNAFamilyDoNotDoubleCountTheBaseStylePreference() async throws {
        let garments = [
            StylingGarment(id: "top", name: "干练上衣", role: .top, styleCues: ["干练"]),
            StylingGarment(id: "bottom", name: "直筒裤", role: .bottom)
        ]
        let candidate = StylingCandidate(garmentIDs: ["top", "bottom"], styleDirection: "干练")
        let evaluator = StylingRuleEvaluator()
        let baseline = try await evaluator.evaluate(
            candidate, garments: garments,
            preferences: StylingPreferenceProfile(preferredStyleFamilies: ["干练"]),
            body: nil, request: StylingRequest()
        )
        let enriched = try await evaluator.evaluate(
            candidate, garments: garments,
            preferences: StylingPreferenceProfile(
                preferredStyleFamilies: ["干练"],
                styleFamilyWeights: [FamilyWeight(id: "干练", weight: 0.8)],
                styleTrackStyleWeights: ["干练": 0.9]
            ),
            body: nil, request: StylingRequest()
        )

        let baselineScore = baseline.dimensionScores.first { $0.dimension == .personalStyle }?.score
        let enrichedScore = enriched.dimensionScores.first { $0.dimension == .personalStyle }?.score
        #expect(enrichedScore == baselineScore)
        #expect(enriched.styleProfileEvidence?.contains { $0.id == "profile-history-style-track" } == true)
        #expect(enriched.styleProfileEvidence?.contains { $0.id == "profile-dna-family-weight" } == true)
    }

    @Test func growthIsOnlyAWeakOptionalReferenceAndNeverAHardConstraint() async throws {
        let garment = StylingGarment(id: "top", name: "层次感针织上衣", role: .top, styleCues: ["层次"])
        let result = try await StylingRuleEvaluator().evaluate(
            StylingCandidate(garmentIDs: ["top"], styleDirection: "日常"),
            garments: [garment],
            preferences: StylingPreferenceProfile(styleDNAGrowth: ["层次"]),
            body: nil, request: StylingRequest()
        )
        let growth = result.styleProfileEvidence?.first { $0.id == "profile-growth-exploration" }
        #expect(growth?.scoreDelta == 0.5)
        #expect(growth?.confidence == 0.25)
        #expect(growth?.explanation.contains("不要求执行") == true)
        #expect(!result.hasHardViolation)
    }

    @Test func unknownAndUnconfirmedGarmentAttributesCannotEarnProfilePreferenceCredit() async throws {
        var item = Item(
            id: "uncertain-top", name: "黑色宽松挺括上衣", slot: .top,
            color: "#000000", colorName: "黑", tone: .neutral, isAccent: false,
            style: [], tags: [], formality: 2, minTemp: 5, maxTemp: 30,
            owned: true, img: "top"
        )
        item.fit = "loose"
        item.fabric = "棉"
        item.materialFeel = "crisp"
        item.unconfirmedAttributes = ["colorName", "fit", "fabric", "materialFeel"]
        let projected = LegacyItemAdapter.project(item)
        #expect(projected.colorFamily == nil)
        #expect(projected.fit == nil)
        #expect(projected.fabric == nil)
        #expect(projected.materialFeel == nil)

        let preferences = StylingPreferenceProfile(
            likedColors: ["黑"], preferredSilhouettes: ["微宽松"],
            styleTrackColorWeights: ["黑": 1], styleTrackMaterialWeights: ["挺括": 1],
            styleTrackFitWeights: ["微宽松": 1], preferredMaterials: ["挺括"]
        )
        let result = try await StylingRuleEvaluator().evaluate(
            StylingCandidate(garmentIDs: ["uncertain-top"], styleDirection: "日常"),
            garments: [projected], preferences: preferences, body: nil, request: StylingRequest()
        )
        let evidenceIDs = Set((result.styleProfileEvidence ?? []).map { $0.id })
        #expect(!evidenceIDs.contains("profile-liked-colors"))
        #expect(!evidenceIDs.contains("profile-liked-materials"))
        #expect(!evidenceIDs.contains("profile-liked-fits"))
    }

    @Test func workdayAndWeekendTracksAreSelectedIndependentlyByRequestDate() async throws {
        let items = [
            Item(id: "top", name: "基础上衣", slot: .top, color: "#222222", colorName: "黑",
                tone: .neutral, isAccent: false, style: ["干练", "复古"], tags: [],
                formality: 2, minTemp: 0, maxTemp: 35, owned: true, img: "top"),
            Item(id: "bottom", name: "直筒裤", slot: .bottom, color: "#333333", colorName: "灰",
                tone: .neutral, isAccent: false, style: ["干练", "复古"], tags: [],
                formality: 2, minTemp: 0, maxTemp: 35, owned: true, img: "bottom"),
            Item(id: "shoes", name: "日常鞋", slot: .shoes, color: "#111111", colorName: "黑",
                tone: .neutral, isAccent: false, style: ["干练", "复古"], tags: [],
                formality: 2, minTemp: 0, maxTemp: 35, owned: true, img: "shoes")
        ]
        let tracks = StyleTracks(
            workday: StyleTrack(kind: "workday", styles: ["干练": 0.95], colors: ["黑": 0.8], fits: [:]),
            weekend: StyleTrack(kind: "weekend", styles: ["复古": 0.95], colors: ["灰": 0.8], fits: [:])
        )
        func input(_ date: String) -> FiveInput {
            FiveInput(items: items, occasion: .casual, intent: .relaxed, city: .unknown,
                ctx: SixContext(occasion: .casual, intent: .relaxed, height: nil, bust: nil, waist: nil, hips: nil, coldest: nil),
                anchors: [], dateKey: date)
        }
        let runner = LegacyStylingShadowRunner()
        let work = try await runner.run(input: input("2026-12-21"), profile: Profile(), styleTracks: tracks)
        let weekend = try await runner.run(input: input("2026-12-26"), profile: Profile(), styleTracks: tracks)

        #expect(work.candidates.contains { $0.styleDirection == "干练" })
        #expect(weekend.candidates.contains { $0.styleDirection == "复古" })
        #expect(work.evaluations.contains { ($0.styleProfileEvidence ?? []).contains { $0.id == "profile-history-style-track" && $0.matchedFacts.first == "干练" } })
        #expect(weekend.evaluations.contains { ($0.styleProfileEvidence ?? []).contains { $0.id == "profile-history-style-track" && $0.matchedFacts.first == "复古" } })
    }
    @Test func ownPhotoSourceCountsAggregateWithoutIntegerOverflow() {
        func preferences(for counts: [Int]) -> StylingPreferenceProfile {
            let dna = StyleDNA(
                summary: ["稳定穿搭摘要"], signatures: ["稳定廓形"], keep: ["短外套"],
                never: [], likedDirections: [], palette: ["海军蓝"],
                families: [FamilyWeight(id: "own-photo-family", weight: 0.8)],
                growth: [], updated: "2026-12-24", sources: counts.count,
                sourceBreakdown: counts.map {
                    StyleEvidenceSource(kind: "own_photo", count: $0, updated: "2026-12-24")
                }
            )
            return LegacyStylingInputAdapter.preferences(profile: Profile(), dna: dna)
        }

        let onePhoto = preferences(for: [1])
        #expect(onePhoto.preferredStyleFamilies.isEmpty)
        #expect(onePhoto.likedColors.isEmpty)
        #expect(onePhoto.styleDNAKeep == nil)

        let twoSinglePhotos = preferences(for: [1, 1])
        #expect(twoSinglePhotos.preferredStyleFamilies == ["own-photo-family"])
        #expect(twoSinglePhotos.likedColors == ["海军蓝"])
        #expect(twoSinglePhotos.styleDNAKeep == ["短外套"])

        let maximumCount = preferences(for: [Int.max])
        #expect(maximumCount.preferredStyleFamilies == ["own-photo-family"])
        let maximumPlusOne = preferences(for: [Int.max, 1])
        #expect(maximumPlusOne.preferredStyleFamilies == ["own-photo-family"])

        let negativeCountsOnly = preferences(for: [Int.min, -1, 1])
        #expect(negativeCountsOnly.preferredStyleFamilies.isEmpty)
        #expect(negativeCountsOnly.likedColors.isEmpty)
        let negativeDoesNotCancelValidCount = preferences(for: [Int.min, 2, -1])
        #expect(negativeDoesNotCancelValidCount.preferredStyleFamilies == ["own-photo-family"])

        let normalCountTwo = preferences(for: [2])
        #expect(normalCountTwo.preferredStyleFamilies == twoSinglePhotos.preferredStyleFamilies)
        #expect(normalCountTwo.likedColors == twoSinglePhotos.likedColors)
        #expect(normalCountTwo.styleDNAKeep == twoSinglePhotos.styleDNAKeep)
    }

    @Test func oneUnstablePhotoDoesNotBecomeAnEstablishedPreference() {
        let dna = StyleDNA(
            summary: ["偶尔尝试复古单品"], signatures: ["复古配色"], keep: ["短外套"],
            never: [], likedDirections: ["更大胆的颜色"], palette: ["酒红"],
            families: [FamilyWeight(id: "复古", weight: 1)],
            growth: ["尝试撞色"], updated: "2026-12-24", sources: 1,
            sourceBreakdown: [StyleEvidenceSource(kind: "own_photo", count: 1, updated: "2026-12-24")]
        )
        let profile = Profile(preferredStyleTags: [
            StyleTagEvidence(tags: StyleTagSet(styles: ["复古"], colors: ["酒红"], fits: ["Oversize"], materials: ["光泽感"]))
        ])
        let preferences = LegacyStylingInputAdapter.preferences(profile: profile, dna: dna)
        #expect(preferences.preferredStyleFamilies.isEmpty)
        #expect(preferences.likedColors.isEmpty)
        #expect(preferences.preferredSilhouettes.isEmpty)
        #expect(preferences.preferredMaterials?.isEmpty != false)
        #expect(preferences.styleFamilyWeights == nil)
        #expect(preferences.styleDNAKeep == nil)
        #expect(preferences.styleDNASignatures == nil)
        #expect(preferences.styleDNASummary == nil)
        // User-saved reference directions and Growth remain soft hints, never hard gates.
        #expect(preferences.styleDNALikedDirections == ["更大胆的颜色"])
        #expect(preferences.styleDNAGrowth == ["尝试撞色"])
        #expect(preferences.styleDNANever?.isEmpty != false)
    }

    @Test func provenanceDistinguishesManualConfirmationAIUncertaintyAndOriginalItemIdentity() {
        var manual = Item(id: "manual-source-item", name: "黑色上衣", slot: .top,
            color: "#000000", colorName: "黑", tone: .neutral, isAccent: false,
            style: ["干练"], tags: [], formality: 2, minTemp: 5, maxTemp: 30,
            owned: true, img: "manual")
        manual.source = "manual"
        manual.fit = "loose"
        let confirmed = LegacyItemAdapter.project(manual)
        #expect(confirmed.fieldEvidence?["fit"]?.confirmationState == "manually_confirmed")
        #expect(confirmed.fieldEvidence?["fit"]?.confidence == 1)
        #expect(confirmed.fieldEvidence?["fit"]?.originalItemID == "manual-source-item")

        var ai = manual
        ai.id = "ai-source-item"
        ai.source = "ai_recognition"
        ai.unconfirmedAttributes = ["fit", "style", "tags"]
        ai.tags = ["复古"]
        let uncertain = LegacyItemAdapter.project(ai)
        #expect(uncertain.fit == nil)
        #expect(uncertain.styleCues.isEmpty)
        #expect(uncertain.legacyTags == nil)
        #expect(uncertain.fieldEvidence?["fit"]?.confirmationState == "ai_unconfirmed")
        #expect(uncertain.fieldEvidence?["fit"]?.confidence == 0)
        #expect(uncertain.fieldEvidence?["fit"]?.source == "ai_recognition")
        #expect(uncertain.fieldEvidence?["fit"]?.originalItemID == "ai-source-item")
    }

}


extension StylingProfileTests {
    @Test func garmentKindConfirmationGatesPersonalProfileAndAnchorRelationshipPaths() async throws {
        let principle = StylePrinciple(
            id: "kind-confirmation-anchor",
            family: "日常",
            visualPrinciples: [],
            silhouetteRelationships: ["廓形"],
            colorRelationships: [],
            materialRelationships: [],
            everydayTranslation: "保留单品本身的廓形表达",
            expression: .understated
        )
        let candidate = StylingCandidate(
            id: "kind-confirmation-look",
            garmentIDs: ["kind-item"],
            styleDirection: "日常",
            principleIDs: [principle.id]
        )
        let preferences = StylingPreferenceProfile(
            styleDNAKeep: ["a字"],
            styleTrackStyleWeights: ["a字": 0.8]
        )
        func garment(evidence: StylingAttributeEvidence? = nil) -> StylingGarment {
            StylingGarment(
                id: "kind-item",
                name: "单品",
                role: .onePiece,
                garmentKind: "a字廓形连衣裙",
                fieldEvidence: evidence.map { ["kind": $0] }
            )
        }
        let manualGarment = garment(evidence: StylingAttributeEvidence(
            attribute: "kind", source: "manual",
            confirmationState: "manually_confirmed", confidence: 1,
            originalItemID: "kind-item"
        ))
        let aiGarment = garment(evidence: StylingAttributeEvidence(
            attribute: "kind", source: "ai_recognition",
            confirmationState: "ai_unconfirmed", confidence: 0,
            originalItemID: "kind-item"
        ))
        let legacyGarment = garment()
        func evaluate(_ item: StylingGarment) async throws -> StylingEvaluation {
            try await StylingRuleEvaluator().evaluate(
                candidate,
                garments: [item],
                preferences: preferences,
                body: nil,
                request: StylingRequest(stylePrinciples: [principle])
            )
        }

        let manual = try await evaluate(manualGarment)
        let aiUnconfirmed = try await evaluate(aiGarment)
        let legacy = try await evaluate(legacyGarment)
        let manualPersonalScore = manual.dimensionScores.first { $0.dimension == .personalStyle }?.score
        let aiPersonalScore = aiUnconfirmed.dimensionScores.first { $0.dimension == .personalStyle }?.score
        let legacyPersonalScore = legacy.dimensionScores.first { $0.dimension == .personalStyle }?.score
        let manualProportionExplanation = manual.dimensionScores.first { $0.dimension == .proportion }?.explanation ?? ""
        let aiProportionExplanation = aiUnconfirmed.dimensionScores.first { $0.dimension == .proportion }?.explanation ?? ""
        let legacyProportionScore = legacy.dimensionScores.first { $0.dimension == .proportion }?.score
        let legacyProportionExplanation = legacy.dimensionScores.first { $0.dimension == .proportion }?.explanation ?? ""

        #expect(manual.styleProfileEvidence?.contains { $0.id == "profile-history-style-track" } == true)
        #expect(legacy.styleProfileEvidence?.contains { $0.id == "profile-history-style-track" } == true)
        #expect(aiUnconfirmed.styleProfileEvidence?.contains { $0.id == "profile-history-style-track" } != true)
        #expect((manualPersonalScore ?? 0) > 75)
        #expect(aiPersonalScore == 75)
        #expect(legacyPersonalScore == manualPersonalScore)
        #expect(manualProportionExplanation.contains("锚点关系参与评价"))
        #expect(!aiProportionExplanation.contains("锚点关系参与评价"))
        #expect(legacyProportionScore == manual.dimensionScores.first { $0.dimension == .proportion }?.score)
        #expect(legacyProportionExplanation.contains("锚点关系参与评价"))
        #expect(!manual.hasHardViolation && !aiUnconfirmed.hasHardViolation && !legacy.hasHardViolation)
    }
}

extension StylingProfileTests {
    @Test func styleTrackTopPreservesThresholdFilteringAndStableOrdering() {
        let firstOrder: [String: Double] = [
            "z-equal": 0.8, "a-equal": 0.8, "boundary": 0.2,
            "below": 0.199999, "nan": .nan, "positive-infinity": .infinity,
            "negative-infinity": -.infinity
        ]
        let reverseOrder: [String: Double] = [
            "negative-infinity": -.infinity, "positive-infinity": .infinity,
            "nan": .nan, "below": 0.199999, "boundary": 0.2,
            "a-equal": 0.8, "z-equal": 0.8
        ]
        #expect(StyleTrack.top(firstOrder, 10) == ["a-equal", "z-equal", "boundary"])
        #expect(StyleTrack.top(reverseOrder, 10) == StyleTrack.top(firstOrder, 10))
        #expect(StyleTrack.top(firstOrder, 0).isEmpty)
        #expect(StyleTrack.top(firstOrder, 2) == ["a-equal", "z-equal"])
        #expect(StyleTrack.top(firstOrder, 20) == ["a-equal", "z-equal", "boundary"])
    }
}


extension StylingProfileTests {
    @Test func equalDNAAssignmentWeightsUseStableLexicalOrdering() {
        let sourceBreakdown = [StyleEvidenceSource(kind: "own_photo", count: 2, updated: "2026-12-24")]
        let families = [
            FamilyWeight(id: "z-family", weight: 0.8),
            FamilyWeight(id: "a-family", weight: 0.8)
        ]
        let reversedFamilies = Array(families.reversed())
        let firstDNA = StyleDNA(
            summary: [], signatures: [], keep: [], never: [], palette: [],
            families: families, growth: [], updated: "2026-12-24", sources: 2,
            sourceBreakdown: sourceBreakdown
        )
        let reversedDNA = StyleDNA(
            summary: [], signatures: [], keep: [], never: [], palette: [],
            families: reversedFamilies, growth: [], updated: "2026-12-24", sources: 2,
            sourceBreakdown: sourceBreakdown
        )

        let first = LegacyStylingInputAdapter.preferences(profile: Profile(), dna: firstDNA)
        let reversed = LegacyStylingInputAdapter.preferences(profile: Profile(), dna: reversedDNA)

        #expect(first.preferredStyleFamilies == ["a-family", "z-family"])
        #expect(reversed.preferredStyleFamilies == first.preferredStyleFamilies)
    }
}
