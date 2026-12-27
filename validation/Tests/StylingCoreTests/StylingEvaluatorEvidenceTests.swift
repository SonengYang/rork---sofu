import Foundation
import Testing
@testable import StylingCore

struct StylingEvaluatorEvidenceTests {
    private func confirmed(_ field: String, itemID: String) -> StylingAttributeEvidence {
        StylingAttributeEvidence(
            attribute: field, source: "manual",
            confirmationState: "manually_confirmed", confidence: 1,
            originalItemID: itemID
        )
    }

    private func garment(
        _ id: String,
        role: StylingGarmentRole,
        fit: String? = nil,
        length: String? = nil,
        waistRise: String? = nil,
        thickness: String? = nil,
        materialFeel: String? = nil,
        colorHex: String? = nil,
        isAccent: Bool = false,
        styleCues: [String] = [],
        confirmedFields: [String] = [],
        unconfirmedFields: [String] = []
    ) -> StylingGarment {
        var value = StylingGarment(id: id, name: id, role: role)
        value.fit = fit
        value.length = length
        value.waistRise = waistRise
        value.thickness = thickness
        value.materialFeel = materialFeel
        value.colorHex = colorHex
        value.isAccent = isAccent
        value.styleCues = styleCues
        var evidence = Dictionary(uniqueKeysWithValues: confirmedFields.map {
            ($0, confirmed($0, itemID: id))
        })
        for field in unconfirmedFields {
            evidence[field] = StylingAttributeEvidence(
                attribute: field, source: "ai_recognition",
                confirmationState: "ai_unconfirmed", confidence: 0,
                originalItemID: id
            )
        }
        value.fieldEvidence = evidence.isEmpty ? nil : evidence
        return value
    }

    private func personalFit(
        _ garments: [StylingGarment],
        body: BodyProportionProfile? = nil,
        preferences: StylingPreferenceProfile = StylingPreferenceProfile()
    ) -> [StylingPersonalFitEvidence] {
        StylingPersonalFitEvaluator.evaluate(garments: garments, body: body, preferences: preferences)
    }

    private func aesthetic(
        _ garments: [StylingGarment],
        body: BodyProportionProfile? = nil,
        preferences: StylingPreferenceProfile = StylingPreferenceProfile(),
        profileEvidence: [StylingProfileEvidence] = []
    ) -> [StylingOutfitAestheticEvidence] {
        StylingOutfitAestheticEvaluator.evaluate(
            candidate: StylingCandidate(garmentIDs: garments.map(\.id), styleDirection: "日常"),
            garments: garments, body: body, preferences: preferences,
            profileEvidence: profileEvidence
        )
    }

    @Test func personalFitBodyConfidenceBoundaryAndMissingProfileRemainEvidenceBased() {
        let top = garment("fit-top", role: .top, length: "短款", confirmedFields: ["length"])
        let bottom = garment("fit-bottom", role: .bottom, waistRise: "高腰", confirmedFields: ["waistRise"])
        let low = BodyProportionProfile(torsoToLegs: 1.1, preferredEmphasis: ["腰线"], confidence: 0.44)
        let boundary = BodyProportionProfile(torsoToLegs: 1.1, preferredEmphasis: ["腰线"], confidence: 0.45)

        #expect(personalFit([top, bottom], body: nil).isEmpty)
        #expect(personalFit([top, bottom], body: low).isEmpty)
        let waist = personalFit([top, bottom], body: boundary).first { $0.id == "personal-fit-waistline" }
        #expect(waist?.garmentIDs == ["fit-top", "fit-bottom"])
        #expect(waist?.bodyFacts == ["torsoToLegs=1.10"])
        #expect(waist?.garmentFacts == ["fit-top:length=短款", "fit-bottom:waistRise=高腰"])
        #expect(waist?.preferenceFacts == ["preferredEmphasis=waist"])
    }

    @Test func personalFitRequiresConfirmedLengthAndWaistRiseAndKeepsPreferenceDirectionSoft() {
        let top = garment("waist-top", role: .top, length: "短款", confirmedFields: ["length"])
        let aiBottom = garment("waist-bottom", role: .bottom, waistRise: "高腰", unconfirmedFields: ["waistRise"])
        let body = BodyProportionProfile(torsoToLegs: 1.05, preferredEmphasis: ["腰线"], confidence: 0.8)
        #expect(personalFit([top, aiBottom], body: body).first { $0.id == "personal-fit-waistline" } == nil)

        let manualBottom = garment("waist-bottom", role: .bottom, waistRise: "高腰", confirmedFields: ["waistRise"])
        let preferred = personalFit([top, manualBottom], body: body).first { $0.id == "personal-fit-waistline" }
        #expect(preferred?.garmentIDs == ["waist-top", "waist-bottom"])
        #expect(preferred?.garmentFacts.contains("waist-bottom:waistRise=高腰") == true)
        #expect(preferred?.preferenceFacts == ["preferredEmphasis=waist"])

        let avoidBody = BodyProportionProfile(torsoToLegs: 1.05, avoidEmphasis: ["腰线"], confidence: 0.8)
        let avoided = personalFit([top, manualBottom], body: avoidBody).first { $0.id == "personal-fit-waistline" }
        #expect(avoided?.preferenceFacts == ["avoidEmphasis=waist"])
        #expect(avoided?.suggestion.contains("弱化腰线") == true)
        #expect(avoided?.garmentIDs == preferred?.garmentIDs)
    }

    @Test func personalFitHistoricalWeightBoundaryAndGrowthRequireConfirmedMatchingFacts() {
        let fit = garment("history-fit", role: .top, fit: "relaxed", confirmedFields: ["fit"])
        let below = personalFit([fit], preferences: StylingPreferenceProfile(styleTrackFitWeights: ["relaxed": 0.199]))
        let at = personalFit([fit], preferences: StylingPreferenceProfile(
            styleDNAGrowth: ["relaxed"], styleTrackFitWeights: ["relaxed": 0.2]
        ))
        #expect(below.isEmpty)
        let history = at.first { $0.id == "personal-fit-history-history-fit" }
        let growth = at.first { $0.id == "personal-fit-growth-history-fit" }
        #expect(history?.garmentIDs == ["history-fit"])
        #expect(history?.garmentFacts == ["history-fit:fit=relaxed"])
        #expect(history?.preferenceFacts == ["historicalFit=relaxed", "weight=0.20"])
        #expect(growth?.garmentIDs == ["history-fit"])
        #expect(growth?.garmentFacts == ["history-fit:relaxed"])
        #expect(growth?.preferenceFacts == ["relaxed"])
        let unmatched = personalFit([fit], preferences: StylingPreferenceProfile(styleDNAGrowth: ["formal"]))
        #expect(unmatched.first { $0.id == "personal-fit-growth-history-fit" } == nil)

        let aiFit = garment("ai-fit", role: .top, fit: "relaxed", unconfirmedFields: ["fit"])
        let aiEvidence = personalFit([aiFit], preferences: StylingPreferenceProfile(
            styleDNAGrowth: ["relaxed"], styleTrackFitWeights: ["relaxed": 0.8]
        ))
        #expect(aiEvidence.isEmpty)
    }

    @Test func outfitVisualCenterAndColorHierarchyRequireObservedFacts() {
        let plain = garment("plain-top", role: .top)
        #expect(aesthetic([plain]).first { $0.id == "outfit-visual-center" } == nil)
        let accentOne = garment("accent-one", role: .top, isAccent: true)
        let one = aesthetic([accentOne]).first { $0.id == "outfit-visual-center" }
        #expect(one?.garmentIDs == ["accent-one"])
        #expect(one?.observedFacts == ["accent-one:isAccent=true"])
        let accentTwo = garment("accent-two", role: .bottom, isAccent: true)
        let many = aesthetic([accentOne, accentTwo]).first { $0.id == "outfit-visual-center" }
        #expect(many?.garmentIDs == ["accent-one", "accent-two"])
        #expect(many?.observedFacts == ["accent-one:isAccent=true", "accent-two:isAccent=true"])

        #expect(aesthetic([garment("single-color", role: .top, colorHex: "#000000")])
            .first { $0.id == "outfit-color-hierarchy" } == nil)
        #expect(aesthetic([
            garment("valid-color", role: .top, colorHex: "#000000"),
            garment("invalid-color", role: .bottom, colorHex: "not-a-hex-color")
        ]).first { $0.id == "outfit-color-hierarchy" } == nil)
    }

    @Test func outfitSilhouetteAndProfileProportionUseOnlyConfirmedGarmentFacts() {
        let topOnly = garment("rhythm-top", role: .top, fit: "relaxed", confirmedFields: ["fit"])
        let lowerUnknown = garment("rhythm-bottom", role: .bottom)
        let oneSided = aesthetic([topOnly, lowerUnknown]).first { $0.id == "outfit-silhouette-rhythm" }
        #expect(oneSided?.garmentIDs == ["rhythm-top", "rhythm-bottom"])
        #expect(oneSided?.observedFacts.contains("rhythm-top:fit=relaxed,length=unknown") == true)
        #expect(oneSided?.observedFacts.contains("rhythm-bottom:fit=unknown,waistRise=unknown") == true)
        #expect(aesthetic([garment("empty-top", role: .top), garment("empty-bottom", role: .bottom)])
            .first { $0.id == "outfit-silhouette-rhythm" } == nil)

        let top = garment("proportion-top", role: .top, length: "短款", confirmedFields: ["length"])
        let bottom = garment("proportion-bottom", role: .bottom, waistRise: "高腰", confirmedFields: ["waistRise"])
        let body = BodyProportionProfile(torsoToLegs: 1.1, preferredEmphasis: ["腰线"], confidence: 0.7)
        let proportion = aesthetic([top, bottom], body: body)
            .first { $0.id == "outfit-profile-proportion-context" }
        #expect(proportion?.garmentIDs == ["proportion-top", "proportion-bottom"])
        #expect(proportion?.observedFacts.contains("proportion-top:length=短款") == true)
        #expect(proportion?.observedFacts.contains("proportion-bottom:waistRise=高腰") == true)
        #expect(proportion?.observedFacts.contains("torsoToLegs=1.10") == true)
        #expect(aesthetic([top, bottom], body: nil)
            .first { $0.id == "outfit-profile-proportion-context" } == nil)
        let unconfirmedTop = garment(
            "unconfirmed-proportion-top", role: .top, length: "短款",
            unconfirmedFields: ["length"]
        )
        #expect(aesthetic([unconfirmedTop, bottom], body: body)
            .first { $0.id == "outfit-profile-proportion-context" } == nil)
        #expect(aesthetic([
            garment("unconfirmed-fit-top", role: .top, fit: "relaxed", unconfirmedFields: ["fit"]),
            garment("unconfirmed-fit-bottom", role: .bottom)
        ]).first { $0.id == "outfit-silhouette-rhythm" } == nil)
    }

    @Test func outfitMaterialLayeringCoversThicknessProgressionMixedAndTouchOnly() {
        let lightTop = garment("layer-top", role: .top, thickness: "轻薄", confirmedFields: ["thickness"])
        let mediumOuter = garment("layer-outer", role: .outerwear, thickness: "中等", confirmedFields: ["thickness"])
        let progression = aesthetic([lightTop, mediumOuter]).first { $0.id == "outfit-material-layering" }
        #expect(progression?.garmentIDs == ["layer-top", "layer-outer"])
        #expect(progression?.observedFacts.contains("layer-top:thickness=1") == true)
        #expect(progression?.observedFacts.contains("layer-outer:thickness=2") == true)

        let heavyTop = garment("mixed-top", role: .top, thickness: "厚重", confirmedFields: ["thickness"])
        let thinOuter = garment("mixed-outer", role: .outerwear, thickness: "轻薄", confirmedFields: ["thickness"])
        let mixed = aesthetic([heavyTop, thinOuter]).first { $0.id == "outfit-material-layering" }
        #expect(mixed?.garmentIDs == ["mixed-top", "mixed-outer"])
        #expect(mixed?.observedFacts.contains("mixed-top:thickness=3") == true)
        #expect(mixed?.observedFacts.contains("mixed-outer:thickness=1") == true)

        let crisp = garment("feel-crisp", role: .top, materialFeel: "crisp", confirmedFields: ["materialFeel"])
        let soft = garment("feel-soft", role: .bottom, materialFeel: "soft", confirmedFields: ["materialFeel"])
        let touchOnly = aesthetic([crisp, soft]).first { $0.id == "outfit-material-layering" }
        #expect(touchOnly?.garmentIDs == ["feel-crisp", "feel-soft"])
        #expect(touchOnly?.observedFacts.contains("materialFeelFamilies=fluid,structured") == true)

        let unconfirmedThickness = aesthetic([
            garment("unconfirmed-thin-top", role: .top, thickness: "轻薄", unconfirmedFields: ["thickness"]),
            garment("confirmed-medium-outer", role: .outerwear, thickness: "中等", confirmedFields: ["thickness"])
        ]).first { $0.id == "outfit-material-layering" }
        #expect(unconfirmedThickness == nil)
    }

    @Test func outfitStyleFusionRequiresNonEmptyDirectionForPositiveConnection() {
        let top = garment(
            "direction-top", role: .top, styleCues: ["极简"], confirmedFields: ["style"]
        )
        let bottom = garment(
            "direction-bottom", role: .bottom, styleCues: ["复古"], confirmedFields: ["style"]
        )

        func fusion(direction: String) -> StylingOutfitAestheticEvidence? {
            StylingOutfitAestheticEvaluator.evaluate(
                candidate: StylingCandidate(
                    garmentIDs: [top.id, bottom.id], styleDirection: direction
                ),
                garments: [top, bottom], body: nil,
                preferences: StylingPreferenceProfile(), profileEvidence: []
            ).first { $0.id == "outfit-style-fusion" }
        }

        let emptyDirection = fusion(direction: "")
        #expect(emptyDirection?.explanation.contains("可作为混搭观察") == true)
        #expect(emptyDirection?.explanation.contains("建立联系") == false)

        let whitespaceDirection = fusion(direction: "  \n ")
        #expect(whitespaceDirection?.explanation.contains("可作为混搭观察") == true)
        #expect(whitespaceDirection?.explanation.contains("建立联系") == false)

        let matchedDirection = fusion(direction: "极简")
        #expect(matchedDirection?.explanation.contains("建立联系") == true)

        let unmatchedDirection = fusion(direction: "运动")
        #expect(unmatchedDirection?.explanation.contains("可作为混搭观察") == true)
        #expect(unmatchedDirection?.explanation.contains("建立联系") == false)
    }

    @Test func outfitStyleFusionAndProfileContinuityRemainEvidenceOnly() {
        let top = garment("fusion-top", role: .top, styleCues: ["极简"])
        let bottom = garment("fusion-bottom", role: .bottom, styleCues: ["复古"])
        let fusion = aesthetic([top, bottom]).first { $0.id == "outfit-style-fusion" }
        #expect(fusion?.garmentIDs == ["fusion-top", "fusion-bottom"])
        #expect(fusion?.observedFacts.contains("fusion-top:styleCues=极简") == true)
        #expect(fusion?.observedFacts.contains("fusion-bottom:styleCues=复古") == true)
        #expect(aesthetic([top, garment("no-cue", role: .bottom)])
            .first { $0.id == "outfit-style-fusion" } == nil)
        let unconfirmedCue = garment(
            "unconfirmed-cue", role: .bottom, styleCues: ["复古"],
            unconfirmedFields: ["style"]
        )
        #expect(aesthetic([top, unconfirmedCue])
            .first { $0.id == "outfit-style-fusion" } == nil)

        let history = StylingProfileEvidence(
            id: "profile-history-style-track", domain: "historicalStyle",
            scoreDelta: 0, confidence: 0.8,
            matchedFacts: ["history-fit=relaxed"], explanation: "历史偏好证据。"
        )
        let continuity = aesthetic([top, bottom], profileEvidence: [history])
            .first { $0.id == "outfit-profile-continuity" }
        #expect(continuity?.score == nil)
        #expect(continuity?.dimension == .personalStyle)
        #expect(continuity?.garmentIDs == ["fusion-top", "fusion-bottom"])
        #expect(continuity?.observedFacts == ["history-fit=relaxed"])
        #expect(aesthetic([top, bottom]).first { $0.id == "outfit-profile-continuity" } == nil)
    }
}


extension StylingEvaluatorEvidenceTests {
    @Test func personalFitRequiresBothRelevantBodyAndGarmentEvidence() {
        let bodyOnly = BodyProportionProfile(
            torsoToLegs: 1.1, preferredEmphasis: ["腰线"], confidence: 0.8
        )
        let unobservedTop = garment("body-only-top", role: .top)
        let unobservedBottom = garment("body-only-bottom", role: .bottom)
        #expect(personalFit([unobservedTop, unobservedBottom], body: bodyOnly).isEmpty)

        let observedTop = garment(
            "observed-top", role: .top, length: "短款", confirmedFields: ["length"]
        )
        let observedBottom = garment(
            "observed-bottom", role: .bottom, waistRise: "高腰",
            confirmedFields: ["waistRise"]
        )
        let bodyWithoutDirection = BodyProportionProfile(
            torsoToLegs: 1.1, confidence: 0.8
        )
        #expect(personalFit(
            [observedTop, observedBottom], body: bodyWithoutDirection
        ).isEmpty)
        #expect(personalFit(
            [observedTop, observedBottom], body: nil,
            preferences: StylingPreferenceProfile()
        ).isEmpty)
    }

    @Test func silhouettePreferencesIgnoreEmptyAndWhitespaceOnlyEntries() {
        let fit = garment(
            "silhouette-preference-fit", role: .top, fit: "relaxed",
            confirmedFields: ["fit"]
        )

        let emptyOnly = personalFit(
            [fit],
            preferences: StylingPreferenceProfile(preferredSilhouettes: ["", "  "])
        )
        #expect(emptyOnly.contains {
            $0.id.hasPrefix("personal-fit-silhouette-preference-")
        } == false)

        let mixed = personalFit(
            [fit],
            preferences: StylingPreferenceProfile(preferredSilhouettes: ["", "relaxed"])
        )
        let preference = mixed.first {
            $0.id == "personal-fit-silhouette-preference-silhouette-preference-fit"
        }
        #expect(preference?.preferenceFacts == ["relaxed"])
        #expect(preference?.preferenceFacts.contains("") == false)
        #expect(preference?.preferenceFacts.contains("  ") == false)
    }

    @Test func personalPreferenceAndHistoricalFitRemainSeparateEvidenceSources() {
        let fit = garment(
            "separate-fit-sources", role: .top, fit: "relaxed",
            confirmedFields: ["fit"]
        )
        var preferences = StylingPreferenceProfile()
        preferences.preferredSilhouettes = ["relaxed"]
        preferences.styleTrackFitWeights = ["relaxed": 0.8]

        let evidence = personalFit([fit], preferences: preferences)
        let personal = evidence.first { $0.id == "personal-fit-silhouette-preference-separate-fit-sources" }
        let historical = evidence.first { $0.id == "personal-fit-history-separate-fit-sources" }

        #expect(personal?.domain == "silhouettePreference")
        #expect(personal?.preferenceFacts == ["relaxed"])
        #expect(historical?.domain == "historicalFit")
        #expect(historical?.preferenceFacts == ["historicalFit=relaxed", "weight=0.80"])
        #expect(personal?.garmentIDs == ["separate-fit-sources"])
        #expect(historical?.garmentIDs == ["separate-fit-sources"])
    }

    @Test func materialLayeringEvidenceIsStableAcrossSameRoleInputPermutations() {
        let thinTop = garment(
            "a-thin-top", role: .top, thickness: "轻薄",
            confirmedFields: ["thickness"]
        )
        let heavyTop = garment(
            "b-heavy-top", role: .top, thickness: "厚重",
            confirmedFields: ["thickness"]
        )
        let mediumOuter = garment(
            "z-medium-outer", role: .outerwear, thickness: "中等",
            confirmedFields: ["thickness"]
        )

        let permutations = [
            [thinTop, heavyTop, mediumOuter],
            [mediumOuter, heavyTop, thinTop],
            [heavyTop, thinTop, mediumOuter]
        ]
        let results = permutations.compactMap { items in
            aesthetic(items).first { $0.id == "outfit-material-layering" }
        }

        #expect(results.count == permutations.count)
        for result in results {
            #expect(Array(result.observedFacts.prefix(3)) == [
                "a-thin-top:thickness=1",
                "b-heavy-top:thickness=3",
                "z-medium-outer:thickness=2"
            ])
            #expect(result.garmentIDs == ["a-thin-top", "b-heavy-top", "z-medium-outer"])
        }
        #expect(results.dropFirst().allSatisfy {
            $0.observedFacts == results[0].observedFacts
                && $0.score == results[0].score
                && $0.confidence == results[0].confidence
        })
    }
}


extension StylingEvaluatorEvidenceTests {
    @Test func mutatedOutOfRangeBodyConfidenceCannotEnableBodyEvidenceOrExploration() async throws {
        let top = garment(
            "finite-body-top", role: .top, fit: "regular", length: "短款",
            confirmedFields: ["fit", "length"]
        )
        let bottom = garment(
            "finite-body-bottom", role: .bottom, fit: "regular", waistRise: "高腰",
            confirmedFields: ["fit", "waistRise"]
        )
        let garments = [top, bottom]
        let candidate = StylingCandidate(garmentIDs: garments.map(\.id), styleDirection: "日常")
        let request = StylingRequest()
        let preferences = StylingPreferenceProfile()

        let baselineCandidates = try await StylingCandidateGenerator().generate(
            garments: garments, preferences: preferences, body: nil, request: request, principles: []
        )
        let baselineEvaluation = try await StylingRuleEvaluator().evaluate(
            candidate, garments: garments, preferences: preferences, body: nil, request: request
        )
        let baselineProportion = try #require(baselineEvaluation.dimensionScores.first { $0.dimension == .proportion })
        for confidence in [1.01, -0.01, Double.nan, Double.infinity, -Double.infinity] {
            var body = BodyProportionProfile(
                torsoToLegs: 1.1, preferredEmphasis: ["腰线"], confidence: 0.8
            )
            body.confidence = confidence
            #expect(personalFit(garments, body: body).isEmpty)
            #expect(aesthetic(garments, body: body)
                .first { $0.id == "outfit-profile-proportion-context" } == nil)
            #expect(StylingStyleBookEvaluator.evaluate(
                garments: garments, body: body, request: request
            ).first { $0.id == "proportion-measured-body-context" } == nil)

            let evaluation = try await StylingRuleEvaluator().evaluate(
                candidate, garments: garments, preferences: preferences,
                body: body, request: request
            )
            let proportion = try #require(evaluation.dimensionScores.first { $0.dimension == .proportion })
            #expect(!proportion.explanation.contains("实测腿身比例"))
            #expect(proportion.score == baselineProportion.score)
            let candidates = try await StylingCandidateGenerator().generate(
                garments: garments, preferences: preferences, body: body, request: request, principles: []
            )
            #expect(candidates.map(\.signature) == baselineCandidates.map(\.signature))
        }

        let validBody = BodyProportionProfile(
            torsoToLegs: 1.1, preferredEmphasis: ["腰线"], confidence: 0.8
        )
        #expect(personalFit(garments, body: validBody)
            .contains { $0.id == "personal-fit-waistline" })
        #expect(aesthetic(garments, body: validBody)
            .contains { $0.id == "outfit-profile-proportion-context" })
        #expect(StylingStyleBookEvaluator.evaluate(
            garments: garments, body: validBody, request: request
        ).contains { $0.id == "proportion-measured-body-context" })

        let ruleTop = garment(
            "finite-rule-top", role: .top, fit: "slim",
            confirmedFields: ["fit"]
        )
        let ruleBottom = garment(
            "finite-rule-bottom", role: .bottom, waistRise: "high",
            confirmedFields: ["waistRise"]
        )
        let ruleCandidate = StylingCandidate(
            garmentIDs: [ruleTop.id, ruleBottom.id], styleDirection: "日常"
        )
        let validEvaluation = try await StylingRuleEvaluator().evaluate(
            ruleCandidate, garments: [ruleTop, ruleBottom], preferences: preferences,
            body: validBody, request: request
        )
        let validProportion = try #require(validEvaluation.dimensionScores.first { $0.dimension == .proportion })
        #expect(validProportion.explanation.contains("实测腿身比例"))
    }
}

extension StylingEvaluatorEvidenceTests {
    @Test func ruleEvaluatorKeepsMutatedBodyConfidenceAboveOneNeutral() async throws {
        let top = garment("upper-bound-top", role: .top, fit: "slim", length: "短款", confirmedFields: ["fit", "length"])
        let bottom = garment("upper-bound-bottom", role: .bottom, waistRise: "高腰", confirmedFields: ["waistRise"])
        let garments = [top, bottom]
        let candidate = StylingCandidate(garmentIDs: garments.map(\.id), styleDirection: "日常")
        let request = StylingRequest()
        let preferences = StylingPreferenceProfile()
        let baseline = try await StylingRuleEvaluator().evaluate(candidate, garments: garments, preferences: preferences, body: nil, request: request)
        var body = BodyProportionProfile(torsoToLegs: 1.1, confidence: 0.8)
        body.confidence = 1.01
        let mutated = try await StylingRuleEvaluator().evaluate(candidate, garments: garments, preferences: preferences, body: body, request: request)
        let baselineScore = try #require(baseline.dimensionScores.first { $0.dimension == .proportion })
        let mutatedScore = try #require(mutated.dimensionScores.first { $0.dimension == .proportion })
        #expect(mutatedScore.score == baselineScore.score)
        #expect(mutatedScore.explanation == baselineScore.explanation)
    }
}
