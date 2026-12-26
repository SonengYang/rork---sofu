import Foundation
import Testing
@testable import StylingCore

struct StylingModelDecodingTests {
    @Test func stylingCandidateDecodeDeduplicatesAndSortsGarmentIDsForDownstreamUse() throws {
        let candidate = StylingCandidate(
            id: "decode-duplicate-ids",
            garmentIDs: ["top-1", "bottom-1"],
            styleDirection: "日常"
        )
        let encoded = try JSONEncoder().encode(candidate)
        var object = try #require(JSONSerialization.jsonObject(with: encoded) as? [String: Any])
        object["garmentIDs"] = ["top-1", "bottom-1", "top-1", "bottom-1"]
        let data = try JSONSerialization.data(withJSONObject: object)
        let decoded = try JSONDecoder().decode(StylingCandidate.self, from: data)

        #expect(decoded.garmentIDs == ["bottom-1", "top-1"])
        let garments = [
            StylingGarment(id: "top-1", name: "上衣", role: .top),
            StylingGarment(id: "bottom-1", name: "裤子", role: .bottom)
        ]
        let context = StylingRuleEvaluationContext(garments: garments)
        #expect(context.selectedGarments(for: decoded).map(\.id) == ["bottom-1", "top-1"])
        let findings = StylingHardConstraintChecker.inspect(
            decoded, garments: garments,
            preferences: StylingPreferenceProfile(), request: StylingRequest()
        )
        #expect(!findings.contains { $0.severity == .hard })
    }

    @Test func stylingWeightsDecodeClampsNegativeValuesAndNormalizesInCanonicalOrder() throws {
        let data = Data(#"{"values":["personalStyle",-4.0,"visualHarmony",3.0,"materialHarmony",1.0]}"#.utf8)
        let decoded = try JSONDecoder().decode(StylingWeights.self, from: data)

        #expect(decoded.values[.personalStyle] == 0)
        #expect(decoded.values[.visualHarmony] == 0.75)
        #expect(decoded.values[.materialHarmony] == 0.25)
        #expect(decoded.values.values.reduce(0, +) == 1)
    }

    @Test func stylingWeightsDiscardNonFiniteValuesAndNormalizeRemainingFiniteWeights() {
        let weights = StylingWeights(values: [
            .personalStyle: .infinity,
            .visualHarmony: .nan,
            .materialHarmony: 2,
            .proportion: 1
        ])

        #expect(weights.values[.personalStyle] == nil)
        #expect(weights.values[.visualHarmony] == nil)
        #expect(weights.values[.materialHarmony] == 2.0 / 3.0)
        #expect(weights.values[.proportion] == 1.0 / 3.0)
        #expect(weights.values.values.allSatisfy { $0.isFinite })
        #expect(abs(weights.values.values.reduce(0, +) - 1) < 0.000_000_1)

        let extremeFinite = StylingWeights(values: [
            .personalStyle: .greatestFiniteMagnitude,
            .visualHarmony: .greatestFiniteMagnitude
        ])
        #expect(extremeFinite.values.values.allSatisfy { $0.isFinite })
        #expect(abs(extremeFinite.values.values.reduce(0, +) - 1) < 0.000_000_1)
    }

    @Test func stylingWeightsWithOnlyNonFiniteOrNonPositiveValuesAreEmpty() {
        let weights = StylingWeights(values: [
            .personalStyle: .infinity,
            .visualHarmony: .nan,
            .materialHarmony: -1,
            .proportion: 0
        ])

        #expect(weights.values.isEmpty)
    }

    @Test func stylingWeightsDefaultValuesRemainUnchanged() {
        let weights = StylingWeights()
        #expect(weights.values.values.allSatisfy { $0 >= 0 })
        #expect(abs(weights.values.values.reduce(0, +) - 1) < 0.000_000_1)
        #expect(abs((weights.values[.personalStyle] ?? 0) - (0.22 / 1.05)) < 0.000_000_1)
        #expect(abs((weights.values[.visualHarmony] ?? 0) - (0.17 / 1.05)) < 0.000_000_1)
        #expect(abs((weights.values[.diversity] ?? 0) - (0.02 / 1.05)) < 0.000_000_1)
    }

    @Test func stylingDimensionScoreDecodeClampsUpperScoreAndLowerConfidence() throws {
        let data = Data(#"{"dimension":"visualHarmony","score":145.0,"confidence":-0.4,"explanation":"upper score and lower confidence"}"#.utf8)
        let decoded = try JSONDecoder().decode(StylingDimensionScore.self, from: data)

        #expect(decoded.score == 100)
        #expect(decoded.confidence == 0)
    }

    @Test func stylingDimensionScoreDecodeClampsLowerScoreAndUpperConfidence() throws {
        let data = Data(#"{"dimension":"materialHarmony","score":-12.0,"confidence":1.8,"explanation":"lower score and upper confidence"}"#.utf8)
        let decoded = try JSONDecoder().decode(StylingDimensionScore.self, from: data)

        #expect(decoded.score == 0)
        #expect(decoded.confidence == 1)
    }


    @Test func bodyProportionProfileDecodeClampsConfidenceAndPreservesObservations() throws {
        let data = Data(#"{"torsoToLegs":0.82,"shoulderToHip":1.1,"preferredEmphasis":["腰线"],"confidence":2.0}"#.utf8)
        let decoded = try JSONDecoder().decode(BodyProportionProfile.self, from: data)

        #expect(decoded.confidence == 1)
        #expect(decoded.torsoToLegs == 0.82)
        #expect(decoded.shoulderToHip == 1.1)
        #expect(decoded.preferredEmphasis == ["腰线"])
    }

    @Test func bodyProportionProfileDecodeClampsNegativeConfidenceAndDefaultsEmphasis() throws {
        let data = Data(#"{"confidence":-0.4}"#.utf8)
        let decoded = try JSONDecoder().decode(BodyProportionProfile.self, from: data)

        #expect(decoded.confidence == 0)
        #expect(decoded.preferredEmphasis.isEmpty)
        #expect(decoded.avoidEmphasis.isEmpty)
    }

    @Test func stylingWeatherDecodeClampsPercentageBoundsAndPreservesInRangeValues() throws {
        let lowerAndUpper = Data(#"{"humidityPercent":150,"precipitationProbability":-20}"#.utf8)
        let decodedBounds = try JSONDecoder().decode(StylingWeather.self, from: lowerAndUpper)

        #expect(decodedBounds.humidityPercent == 100)
        #expect(decodedBounds.precipitationProbability == 0)

        let inRange = Data(#"{"humidityPercent":63.5,"precipitationProbability":42.25}"#.utf8)
        let decodedInRange = try JSONDecoder().decode(StylingWeather.self, from: inRange)

        #expect(decodedInRange.humidityPercent == 63.5)
        #expect(decodedInRange.precipitationProbability == 42.25)
    }

    @Test func stylingWeatherDecodeKeepsMissingPercentagesNil() throws {
        let data = Data(#"{}"#.utf8)
        let decoded = try JSONDecoder().decode(StylingWeather.self, from: data)

        #expect(decoded.humidityPercent == nil)
        #expect(decoded.precipitationProbability == nil)
    }
}


extension StylingModelDecodingTests {
    @Test func stylingDimensionScoreUsesNeutralFallbackForNonFiniteValues() throws {
        let decoder = JSONDecoder()
        decoder.nonConformingFloatDecodingStrategy = .convertFromString(positiveInfinity: "Infinity", negativeInfinity: "-Infinity", nan: "NaN")
        for invalid in ["NaN", "Infinity", "-Infinity"] {
            let scoreJSON = "{\"dimension\":\"visualHarmony\",\"score\":\"\(invalid)\",\"confidence\":0.8,\"explanation\":\"invalid score\"}"
            let a = try decoder.decode(StylingDimensionScore.self, from: Data(scoreJSON.utf8))
            #expect(a.score == 50.0 && a.confidence == 0.8)
            let confidenceJSON = "{\"dimension\":\"visualHarmony\",\"score\":80.0,\"confidence\":\"\(invalid)\",\"explanation\":\"invalid confidence\"}"
            let b = try decoder.decode(StylingDimensionScore.self, from: Data(confidenceJSON.utf8))
            #expect(b.score == 80.0 && b.confidence == 0.5)
        }
    }
    @Test func sharedConfirmationGateRejectsNonFiniteEvidenceAndKeepsLegacyFallback() {
        for invalid in [Double.nan, Double.infinity, -Double.infinity] {
            let g = StylingGarment(id: "bad", name: "上衣", role: .top, silhouette: "relaxed", fieldEvidence: ["silhouette": StylingAttributeEvidence(attribute: "silhouette", source: "unverified", confirmationState: "source_unverified", confidence: invalid, originalItemID: "bad")])
            #expect(!StylingAttributeConfirmation.isConfirmed("silhouette", for: g))
        }
        #expect(StylingAttributeConfirmation.isConfirmed("silhouette", for: StylingGarment(id: "legacy", name: "上衣", role: .top, silhouette: "relaxed")))
        let manual = StylingGarment(id: "manual", name: "上衣", role: .top, silhouette: "relaxed", fieldEvidence: ["silhouette": StylingAttributeEvidence(attribute: "silhouette", source: "manual", confirmationState: "manually_confirmed", confidence: 1, originalItemID: "manual")])
        #expect(StylingAttributeConfirmation.isConfirmed("silhouette", for: manual))
    }
    @Test func tasteAffinitySkipsNonFiniteItemTasteActualValues() async throws {
        let candidate = StylingCandidate(garmentIDs: ["t", "b"], styleDirection: "日常")
        let prefs = StylingPreferenceProfile(tasteScalars: ["silhouette": 0.5, "formality": 0.5, "ornament": 0.5, "energy": 0.5], tasteCategories: [:], tasteSignals: 1)
        let plain = [StylingGarment(id: "t", name: "上衣", role: .top), StylingGarment(id: "b", name: "裤子", role: .bottom)]
        let base = try await StylingRuleEvaluator().evaluate(candidate, garments: plain, preferences: prefs, body: nil, request: StylingRequest())
        let expected = base.dimensionScores.first { $0.dimension == .personalStyle }?.score
        for invalid in [Double.nan, Double.infinity, -Double.infinity] {
            let gs = [StylingGarment(id: "t", name: "上衣", role: .top, taste: ItemTaste(silhouette: invalid, formality: invalid, ornament: invalid, energy: invalid, color: "", texture: "", culture: "", era: "")), StylingGarment(id: "b", name: "裤子", role: .bottom)]
            let result = try await StylingRuleEvaluator().evaluate(candidate, garments: gs, preferences: prefs, body: nil, request: StylingRequest())
            #expect(result.dimensionScores.first { $0.dimension == .personalStyle }?.score == expected)
            #expect(result.weightedScore.isFinite)
        }
    }
    @Test func nonFiniteWeatherTemperatureIsNeutralForFindingsAndConfidence() async throws {
        let top = StylingGarment(id: "t", name: "上衣", role: .top, minimumComfortTemperature: 10)
        let bottom = StylingGarment(id: "b", name: "裤子", role: .bottom, maximumComfortTemperature: 20)
        let candidate = StylingCandidate(garmentIDs: [top.id, bottom.id], styleDirection: "日常")
        for temp in [Double.nan, Double.infinity, -Double.infinity] {
            let request = StylingRequest(lifestyle: StylingLifestyleContext(weather: StylingWeather(feelsLikeCelsius: temp)))
            let findings = StylingHardConstraintChecker.inspect(candidate, garments: [top,bottom], preferences: StylingPreferenceProfile(), request: request)
            #expect(!findings.contains { $0.code == "below_comfort_temperature" || $0.code == "above_comfort_temperature" })
            let eval = try await StylingRuleEvaluator().evaluate(candidate, garments: [top,bottom], preferences: StylingPreferenceProfile(), body: nil, request: request)
            #expect(eval.dimensionScores.first { $0.dimension == .lifestyleFit }?.confidence == 0.4)
        }
        let finite = try await StylingRuleEvaluator().evaluate(candidate, garments: [top,bottom], preferences: StylingPreferenceProfile(), body: nil, request: StylingRequest(lifestyle: StylingLifestyleContext(weather: StylingWeather(feelsLikeCelsius: 18))))
        #expect(finite.dimensionScores.first { $0.dimension == .lifestyleFit }?.confidence == 0.75)
    }
    @Test func personalFitAndWholeOutfitEvidenceSkipNonFiniteBodyRatios() async throws {
        let gs = [StylingGarment(id: "t", name: "短上衣", role: .top, fit: "regular", length: "cropped"), StylingGarment(id: "b", name: "高腰裤", role: .bottom, fit: "wide", waistRise: "high")]
        let candidate = StylingCandidate(garmentIDs: ["t","b"], styleDirection: "日常")
        for value in [Double.nan, Double.infinity, -Double.infinity] {
            let p = StylingPersonalFitEvaluator.evaluate(garments: gs, body: BodyProportionProfile(torsoToLegs: value, shoulderToHip: 1, visualUpperBodyVolume: value, visualLowerBodyVolume: 0.4, preferredEmphasis: ["腰线","上身"], confidence: 0.9), preferences: StylingPreferenceProfile())
            #expect(p.flatMap { $0.bodyFacts }.allSatisfy { !$0.contains("nan") && !$0.contains("inf") })
            let q = StylingPersonalFitEvaluator.evaluate(garments: gs, body: BodyProportionProfile(torsoToLegs: 0.8, shoulderToHip: value, visualUpperBodyVolume: 0.4, visualLowerBodyVolume: value, preferredEmphasis: ["腰线","上身"], confidence: 0.9), preferences: StylingPreferenceProfile())
            #expect(q.flatMap { $0.bodyFacts }.allSatisfy { !$0.contains("nan") && !$0.contains("inf") })
            let e = try await StylingRuleEvaluator().evaluate(candidate, garments: gs, preferences: StylingPreferenceProfile(), body: BodyProportionProfile(torsoToLegs: value, preferredEmphasis: ["腰线"], confidence: 0.9), request: StylingRequest())
            #expect(!(e.outfitAestheticEvidence ?? []).contains { $0.id == "outfit-profile-proportion-context" })
        }
        let range = StylingPersonalFitEvaluator.evaluate(garments: gs, body: BodyProportionProfile(torsoToLegs: 2, shoulderToHip: 2, preferredEmphasis: ["腰线","上身"], confidence: 0.9), preferences: StylingPreferenceProfile())
        #expect(range.flatMap { $0.bodyFacts }.allSatisfy { !$0.contains("torsoToLegs=") && !$0.contains("shoulderToHip=") })
    }
    @Test func anchorBonusAndEvidenceIgnoreNonFiniteWeights() {
        let principle = StylePrinciple(id: "anchor-bad", family: "极简", visualPrinciples: [], silhouetteRelationships: [], colorRelationships: [], materialRelationships: [], everydayTranslation: "简洁", expression: .understated, designProfile: StyleAnchorDesignProfile(category: "极简", styleID: "cleanfit"))
        for value in [Double.nan, Double.infinity, -Double.infinity] {
            let prefs = StylingPreferenceProfile(styleFamilyWeights: [FamilyWeight(id: "cleanfit", weight: value)])
            #expect(StylingAnchorEvaluator.anchorBonus(for: principle, preferences: prefs) == 0)
            let ev = StylingAnchorEvaluator.evidence(for: [principle], candidate: StylingCandidate(garmentIDs: ["t"], styleDirection: "极简"), garments: [StylingGarment(id: "t", name: "上衣", role: .top)], preferences: prefs)
            #expect(!ev.contains { $0.parameterKey == "styleFamilyWeights" })
        }
        #expect(StylingAnchorEvaluator.anchorBonus(for: principle, preferences: StylingPreferenceProfile(styleFamilyWeights: [FamilyWeight(id: "cleanfit", weight: 0.8)])) == 0.96)
    }

    @Test func nonFiniteBodyConfidenceDoesNotChangeCandidateExplorationOrder() async throws {
        let garments = [
            StylingGarment(
                id: "short-top", name: "短款上衣", role: .top, length: "short",
                fieldEvidence: ["length": StylingAttributeEvidence(
                    attribute: "length", source: "manual",
                    confirmationState: "manually_confirmed", confidence: 1,
                    originalItemID: "short-top"
                )]
            ),
            StylingGarment(
                id: "long-top", name: "长款上衣", role: .top, length: "long",
                fieldEvidence: ["length": StylingAttributeEvidence(
                    attribute: "length", source: "manual",
                    confirmationState: "manually_confirmed", confidence: 1,
                    originalItemID: "long-top"
                )]
            ),
            StylingGarment(id: "bottom", name: "下装", role: .bottom)
        ]
        let generator = StylingCandidateGenerator(maximumCandidates: 100)
        let request = StylingRequest(requestID: "r41-body-confidence")

        func signatures(_ body: BodyProportionProfile?) async throws -> [String] {
            try await generator.generate(
                garments: garments, preferences: StylingPreferenceProfile(),
                body: body, request: request, principles: []
            ).map(\.signature)
        }

        let baseline = try await signatures(nil)
        #expect(!baseline.isEmpty)

        for invalid in [Double.infinity, -Double.infinity, Double.nan] {
            var mutated = BodyProportionProfile(torsoToLegs: 1.2, confidence: 0.9)
            mutated.confidence = invalid
            #expect(try await signatures(mutated) == baseline)
        }

        let valid = try await signatures(
            BodyProportionProfile(torsoToLegs: 1.2, confidence: 0.9)
        )
        let shortIndex = try #require(valid.firstIndex { $0.contains("short-top") })
        let longIndex = try #require(valid.firstIndex { $0.contains("long-top") })
        #expect(shortIndex < longIndex)
    }

    @Test func ruleEvaluationConfidenceNormalizesMutatedFieldConfidenceValues() async throws {
        func evaluatedConfidence(_ fieldConfidence: [String: Double]) async throws -> Double {
            let garment = StylingGarment(
                id: "confidence-top", name: "上衣", role: .top,
                fieldConfidence: fieldConfidence
            )
            let candidate = StylingCandidate(
                garmentIDs: ["confidence-top"], styleDirection: "日常"
            )
            let evaluation = try await StylingRuleEvaluator().evaluate(
                candidate, garments: [garment],
                preferences: StylingPreferenceProfile(), body: nil,
                request: StylingRequest()
            )
            return evaluation.confidence
        }

        for invalid in [Double.infinity, -Double.infinity, Double.nan] {
            #expect(try await evaluatedConfidence(["fit": invalid]) == 0.35)
        }
        #expect(try await evaluatedConfidence(["fit": 1.5]) == 0.95)
        #expect(try await evaluatedConfidence(["fit": -0.5]) == 0.35)
        #expect(abs(try await evaluatedConfidence(["fit": 0.5]) - 0.65) < 0.000_001)
        #expect(try await evaluatedConfidence(["fit": 1.0]) == 0.95)
        #expect(try await evaluatedConfidence([:]) == 0.45)
    }

    @Test func nonFiniteBodyVolumesDoNotChangeCandidateExplorationOrder() async throws {
        let gs = [StylingGarment(id: "t", name: "上衣", role: .top), StylingGarment(id: "b1", name: "阔腿裤", role: .bottom, fit: "wide"), StylingGarment(id: "b2", name: "直筒裤", role: .bottom, fit: "straight")]
        let generator = StylingCandidateGenerator(maximumCandidates: 100)
        let request = StylingRequest(requestID: "r17-volume-fix")
        func signatures(_ body: BodyProportionProfile?) async throws -> [String] {
            try await generator.generate(garments: gs, preferences: StylingPreferenceProfile(), body: body, request: request, principles: []).map { $0.signature }
        }
        let base = try await signatures(nil)
        for value in [Double.nan, Double.infinity, -Double.infinity] {
            #expect(try await signatures(BodyProportionProfile(visualUpperBodyVolume: value, visualLowerBodyVolume: 0.4, confidence: 0.9)) == base)
        }
        #expect(try await signatures(BodyProportionProfile(visualUpperBodyVolume: Double.greatestFiniteMagnitude, visualLowerBodyVolume: -Double.greatestFiniteMagnitude, confidence: 0.9)) == base)
    }
}


extension StylingModelDecodingTests {
    @Test func confirmationGateRejectsMismatchedIdentitySourceStateAndConfidence() {
        func garment(_ evidence: StylingAttributeEvidence) -> StylingGarment {
            StylingGarment(id: "item-1", name: "上衣", role: .top, silhouette: "relaxed",
                           fieldEvidence: ["silhouette": evidence])
        }
        let invalidEvidence = [
            StylingAttributeEvidence(attribute: "fit", source: "manual", confirmationState: "manually_confirmed", confidence: 1, originalItemID: "item-1"),
            StylingAttributeEvidence(attribute: "silhouette", source: "manual", confirmationState: "manually_confirmed", confidence: 1, originalItemID: "other-item"),
            StylingAttributeEvidence(attribute: "silhouette", source: "  ", confirmationState: "manually_confirmed", confidence: 1, originalItemID: "item-1"),
            StylingAttributeEvidence(attribute: "silhouette", source: "manual", confirmationState: "ai_unconfirmed", confidence: 1, originalItemID: "item-1"),
            StylingAttributeEvidence(attribute: "silhouette", source: "manual", confirmationState: "unknown", confidence: 1, originalItemID: "item-1"),
            StylingAttributeEvidence(attribute: "silhouette", source: "manual", confirmationState: "manually_confirmed", confidence: .nan, originalItemID: "item-1"),
            StylingAttributeEvidence(attribute: "silhouette", source: "manual", confirmationState: "manually_confirmed", confidence: .infinity, originalItemID: "item-1"),
            StylingAttributeEvidence(attribute: "silhouette", source: "manual", confirmationState: "manually_confirmed", confidence: 1.01, originalItemID: "item-1")
        ]
        for evidence in invalidEvidence {
            #expect(!StylingAttributeConfirmation.isConfirmed("silhouette", for: garment(evidence)))
        }
        let verified = garment(StylingAttributeEvidence(attribute: "silhouette", source: " imported source ", confirmationState: " VERIFIED ", confidence: 0.8, originalItemID: "item-1"))
        #expect(StylingAttributeConfirmation.isConfirmed("silhouette", for: verified))
        let legacy = StylingGarment(id: "legacy", name: "上衣", role: .top, silhouette: "relaxed")
        #expect(StylingAttributeConfirmation.isConfirmed("silhouette", for: legacy))
        var invalidLegacyConfidence = StylingGarment(id: "legacy-confidence", name: "上衣", role: .top)
        invalidLegacyConfidence.fieldConfidence["silhouette"] = .infinity
        #expect(!StylingAttributeConfirmation.isConfirmed("silhouette", for: invalidLegacyConfidence))
    }

    @Test func localEvaluatorsRejectNonFiniteFieldConfidence() {
        var preferences = StylingPreferenceProfile()
        preferences.preferredSilhouettes = ["wide"]
        var top = StylingGarment(id: "top", name: "上衣", role: .top, fit: "wide")
        var bottom = StylingGarment(id: "bottom", name: "裤子", role: .bottom, fit: "straight")
        top.fieldConfidence["fit"] = .infinity
        bottom.fieldConfidence["fit"] = .nan
        let personal = StylingPersonalFitEvaluator.evaluate(
            garments: [top, bottom], body: nil, preferences: preferences
        )
        #expect(personal.isEmpty)

        let candidate = StylingCandidate(id: "known-gate", garmentIDs: ["top", "bottom"], styleDirection: "日常")
        let outfit = StylingOutfitAestheticEvaluator.evaluate(
            candidate: candidate, garments: [top, bottom], body: nil,
            preferences: preferences, profileEvidence: []
        )
        #expect(!outfit.contains { $0.id == "outfit-silhouette-rhythm" })
    }
}

extension StylingModelDecodingTests {
    @Test func garmentAndBodyConfidenceInitializersNeutralizeNonFiniteValues() {
        for invalid in [Double.nan, Double.infinity, -Double.infinity] {
            let garment = StylingGarment(id: "nonfinite-confidence", name: "上衣", role: .top,
                fieldConfidence: ["silhouette": invalid])
            #expect(garment.fieldConfidence["silhouette"] == 0)

            let body = BodyProportionProfile(confidence: invalid)
            #expect(body.confidence == 0)
        }
    }

    @Test func stylingWeatherInitializerAndDecoderTreatAllNonFiniteObservationsAsMissing() throws {
        let decoder = JSONDecoder()
        decoder.nonConformingFloatDecodingStrategy = .convertFromString(
            positiveInfinity: "Infinity", negativeInfinity: "-Infinity", nan: "NaN"
        )
        for invalid in [Double.nan, Double.infinity, -Double.infinity] {
            let initialized = StylingWeather(
                feelsLikeCelsius: invalid, humidityPercent: invalid,
                precipitationProbability: invalid, windSpeedKPH: invalid
            )
            #expect(initialized.feelsLikeCelsius == nil)
            #expect(initialized.humidityPercent == nil)
            #expect(initialized.precipitationProbability == nil)
            #expect(initialized.windSpeedKPH == nil)

            let token: String
            if invalid.isNaN { token = "NaN" }
            else if invalid.sign == .minus { token = "-Infinity" }
            else { token = "Infinity" }
            let json = """
            {"feelsLikeCelsius":"\(token)","humidityPercent":"\(token)",
             "precipitationProbability":"\(token)","windSpeedKPH":"\(token)"}
            """
            let decoded = try decoder.decode(StylingWeather.self, from: Data(json.utf8))
            #expect(decoded.feelsLikeCelsius == nil)
            #expect(decoded.humidityPercent == nil)
            #expect(decoded.precipitationProbability == nil)
            #expect(decoded.windSpeedKPH == nil)
        }
    }

    @Test func canonicalColorAliasesRejectColorFamilyOnlyUnconfirmedEvidence() {
        let garment = StylingGarment(
            id: "color-family-unconfirmed", name: "红色上衣", role: .top, colorFamily: "红",
            fieldEvidence: ["colorFamily": StylingAttributeEvidence(
                attribute: "colorFamily", source: "AI", confirmationState: "ai_unconfirmed",
                confidence: 0, originalItemID: "color-family-unconfirmed"
            )]
        )
        #expect(StylingAttributeConfirmation.canonicalAliases(for: "color") == ["colorName", "colorFamily"])
        #expect(StylingAttributeConfirmation.canonicalAliases(for: "colorName") == ["colorFamily"])
        #expect(!StylingAttributeConfirmation.isConfirmed(
            "color", aliases: StylingAttributeConfirmation.canonicalAliases(for: "color"), for: garment
        ))
        #expect(!StylingAttributeConfirmation.isConfirmed(
            "colorName", aliases: StylingAttributeConfirmation.canonicalAliases(for: "colorName"), for: garment
        ))
    }

    @Test func stylingTransformationConfidenceInitializationAndDecodingNormalizeIdentically() throws {
        let decoder = JSONDecoder()
        decoder.nonConformingFloatDecodingStrategy = .convertFromString(
            positiveInfinity: "Infinity", negativeInfinity: "-Infinity", nan: "NaN"
        )
        let values: [(Double, String, Double)] = [
            (-0.4, "-0.4", 0), (1.8, "1.8", 1), (.nan, "NaN", 0),
            (.infinity, "Infinity", 0), (-Double.infinity, "-Infinity", 0)
        ]
        for (input, token, expected) in values {
            let confidenceJSON = token == "NaN" || token == "Infinity" || token == "-Infinity" ? "\"\(token)\"" : token
            let initialized = StylingTransformation(id: "transform-1", targetGarmentIDs: ["top"],
                action: "调整", intendedVisualEffect: "改善比例", confidence: input)
            let json = "{\"id\":\"transform-1\",\"targetGarmentIDs\":[\"top\"],\"action\":\"调整\",\"intendedVisualEffect\":\"改善比例\",\"conditions\":[],\"cautions\":[],\"confidence\":\(confidenceJSON)}"
            let decoded = try decoder.decode(StylingTransformation.self, from: Data(json.utf8))
            #expect(initialized.confidence == expected)
            #expect(decoded.confidence == expected)
            #expect(decoded.id == initialized.id)
            #expect(decoded.targetGarmentIDs == initialized.targetGarmentIDs)
            #expect(decoded.action == initialized.action)
            #expect(decoded.intendedVisualEffect == initialized.intendedVisualEffect)
            #expect(decoded.conditions == initialized.conditions)
            #expect(decoded.cautions == initialized.cautions)
        }
    }

    @Test func knowledgeMatchConfidenceInitializationAndDecodingNormalizeIdentically() throws {
        let decoder = JSONDecoder()
        decoder.nonConformingFloatDecodingStrategy = .convertFromString(
            positiveInfinity: "Infinity", negativeInfinity: "-Infinity", nan: "NaN"
        )
        let reference = KnowledgeEvidenceReference(
            knowledgeID: "technique-42", library: .technique, dataVersion: "v3",
            relatedGarmentIDs: ["top-1"], observationIDs: ["top-1:role=top"]
        )
        let values: [(Double, String, Double)] = [
            (-0.4, "-0.4", 0), (1.8, "1.8", 1), (.nan, "NaN", 0),
            (.infinity, "Infinity", 0), (-Double.infinity, "-Infinity", 0)
        ]
        for (input, token, expected) in values {
            let confidenceJSON = token == "NaN" || token == "Infinity" || token == "-Infinity" ? "\"\(token)\"" : token
            let initialized = StylingKnowledgeMatchEvidence(
                id: "technique:technique-42:v3", reference: reference,
                dimension: .visualHarmony, confidence: input,
                observedFacts: ["top-1:role=top"], explanation: "事实匹配"
            )
            let json = "{\"id\":\"technique:technique-42:v3\",\"reference\":{\"knowledgeID\":\"technique-42\",\"library\":\"technique\",\"dataVersion\":\"v3\",\"relatedGarmentIDs\":[\"top-1\"],\"observationIDs\":[\"top-1:role=top\"]},\"dimension\":\"visualHarmony\",\"confidence\":\(confidenceJSON),\"observedFacts\":[\"top-1:role=top\"],\"explanation\":\"事实匹配\"}"
            let decoded = try decoder.decode(StylingKnowledgeMatchEvidence.self, from: Data(json.utf8))
            #expect(initialized.confidence == expected)
            #expect(decoded.confidence == expected)
            #expect(decoded.id == initialized.id)
            #expect(decoded.reference == initialized.reference)
            #expect(decoded.dimension == initialized.dimension)
            #expect(decoded.observedFacts == initialized.observedFacts)
            #expect(decoded.explanation == initialized.explanation)
        }
    }
}


extension StylingModelDecodingTests {
    @Test func confirmationStateNormalizationAndMalformedEvidenceStayFailClosed() {
        #expect(StylingAttributeConfirmation.normalizedState(" MANUALLY_CONFIRMED ") == "manually_confirmed")
        #expect(StylingAttributeConfirmation.normalizedState(" Verified ") == "verified")
        #expect(StylingAttributeConfirmation.normalizedState(" AI_UNCONFIRMED ") == "ai_unconfirmed")
        #expect(StylingAttributeConfirmation.normalizedState("   \n  ") == "")
        #expect(StylingAttributeConfirmation.normalizedState(nil) == nil)

        func garment(_ key: String, _ evidence: StylingAttributeEvidence) -> StylingGarment {
            StylingGarment(
                id: "normalized-item", name: "上衣", role: .top, silhouette: "relaxed",
                fieldEvidence: [key: evidence]
            )
        }
        func evidence(
            attribute: String = "silhouette",
            source: String = "manual",
            state: String = " VERIFIED ",
            confidence: Double = 1
        ) -> StylingAttributeEvidence {
            StylingAttributeEvidence(
                attribute: attribute, source: source, confirmationState: state,
                confidence: confidence, originalItemID: "normalized-item"
            )
        }

        #expect(StylingAttributeConfirmation.isConfirmed(
            "silhouette", for: garment("silhouette", evidence())
        ))
        #expect(!StylingAttributeConfirmation.isConfirmed(
            "silhouette", for: garment("silhouette", evidence(state: " AI_UNCONFIRMED "))
        ))
        #expect(!StylingAttributeConfirmation.isConfirmed(
            "silhouette", for: garment("silhouette", evidence(state: "   "))
        ))
        #expect(!StylingAttributeConfirmation.isConfirmed(
            "silhouette", for: garment("silhouette", evidence(source: "   "))
        ))
        #expect(!StylingAttributeConfirmation.isConfirmed(
            "silhouette", for: garment("silhouette", evidence(attribute: "fit"))
        ))
        #expect(!StylingAttributeConfirmation.isConfirmed(
            "silhouette", for: garment("silhouette", evidence(confidence: .nan))
        ))
        #expect(!StylingAttributeConfirmation.isConfirmed(
            "silhouette", for: garment("silhouette", evidence(confidence: .infinity))
        ))
        #expect(!StylingAttributeConfirmation.isConfirmed(
            "silhouette", for: garment("silhouette", evidence(confidence: 1.01))
        ))
    }

    @Test func aliasAwareCanonicalColorGateRejectsExplicitlyUnconfirmedEvidence() {
        let garment = StylingGarment(
            id: "conflicting-color-evidence", name: "红色上衣", role: .top,
            colorFamily: "红",
            fieldEvidence: [
                "color": StylingAttributeEvidence(
                    attribute: "color", source: "AI",
                    confirmationState: "ai_unconfirmed", confidence: 0,
                    originalItemID: "conflicting-color-evidence"
                ),
                "colorName": StylingAttributeEvidence(
                    attribute: "colorName", source: "manual",
                    confirmationState: "manually_confirmed", confidence: 1,
                    originalItemID: "conflicting-color-evidence"
                )
            ]
        )
        let aliases = StylingAttributeConfirmation.canonicalAliases(for: "color")
        #expect(!StylingAttributeConfirmation.isConfirmed("color", aliases: aliases, for: garment))

    }

    @Test func transformationTargetsResolveToOriginalGarmentsWithoutChangingCandidateOrHardFindings() async throws {
        let top = StylingGarment(id: "c10-top", name: "上衣", role: .top, legacyTags: ["无袖"])
        let bottom = StylingGarment(id: "c10-bottom", name: "下装", role: .bottom)
        let garments = [top, bottom]
        let transformation = StylingTransformation(
            id: "c10-two-item-adjustment",
            targetGarmentIDs: [top.id, bottom.id],
            action: "调整叠穿顺序",
            intendedVisualEffect: "改善层次关系"
        )
        let singleItemTransformation = StylingTransformation(
            id: "c10-single-item-adjustment",
            targetGarmentIDs: [top.id],
            action: "调整袖口",
            intendedVisualEffect: "改善局部比例"
        )
        let candidate = StylingCandidate(
            id: "c10-look",
            garmentIDs: [top.id, bottom.id],
            styleDirection: "日常",
            transformations: [transformation, singleItemTransformation]
        )
        let originalGarments = garments
        #expect(Set(candidate.garmentIDs) == Set([top.id, bottom.id]))
        #expect(candidate.transformations[0].targetGarmentIDs == [top.id, bottom.id])
        #expect(candidate.transformations[1].targetGarmentIDs == [top.id])
        #expect(candidate.transformations.allSatisfy { transformation in
            !transformation.targetGarmentIDs.isEmpty
                && transformation.targetGarmentIDs.allSatisfy { id in garments.contains { $0.id == id } }
        })

        let plainCandidate = StylingCandidate(
            id: candidate.id, garmentIDs: candidate.garmentIDs,
            styleDirection: candidate.styleDirection
        )
        let evaluator = StylingRuleEvaluator()
        let plainEvaluation = try await evaluator.evaluate(
            plainCandidate, garments: garments, preferences: StylingPreferenceProfile(),
            body: nil, request: StylingRequest()
        )
        let transformedEvaluation = try await evaluator.evaluate(
            candidate, garments: garments, preferences: StylingPreferenceProfile(),
            body: nil, request: StylingRequest()
        )
        #expect(transformedEvaluation.dimensionScores == plainEvaluation.dimensionScores)
        #expect(transformedEvaluation.weightedScore == plainEvaluation.weightedScore)
        #expect(transformedEvaluation.isEligible == plainEvaluation.isEligible)

        let ordinary = StylingHardConstraintChecker.inspect(
            candidate, garments: garments,
            preferences: StylingPreferenceProfile(), request: StylingRequest()
        )
        let blocked = StylingHardConstraintChecker.inspect(
            candidate, garments: garments,
            preferences: StylingPreferenceProfile(styleDNANever: ["不穿无袖"]),
            request: StylingRequest()
        )
        #expect(!ordinary.contains { $0.severity == .hard })
        #expect(blocked.contains {
            $0.severity == .hard && $0.code == "style_dna_never"
                && $0.affectedGarmentIDs.contains(top.id)
        })
        #expect(garments == originalGarments)
        #expect(Set(candidate.garmentIDs) == Set([top.id, bottom.id]))
    }

}


extension StylingModelDecodingTests {
    @Test func kindConfirmationGatePreservesManualAndLegacyCompatibility() {
        let manual = StylingGarment(
            id: "kind-manual", name: "连衣裙", role: .onePiece,
            garmentKind: "a字连衣裙",
            fieldEvidence: ["kind": StylingAttributeEvidence(
                attribute: "kind", source: "manual",
                confirmationState: "manually_confirmed", confidence: 1,
                originalItemID: "kind-manual"
            )]
        )
        let aiUnconfirmed = StylingGarment(
            id: "kind-ai", name: "连衣裙", role: .onePiece,
            garmentKind: "a字连衣裙",
            fieldEvidence: ["kind": StylingAttributeEvidence(
                attribute: "kind", source: "ai_recognition",
                confirmationState: "ai_unconfirmed", confidence: 0,
                originalItemID: "kind-ai"
            )]
        )
        let legacy = StylingGarment(
            id: "kind-legacy", name: "连衣裙", role: .onePiece,
            garmentKind: "a字连衣裙"
        )

        #expect(StylingAttributeConfirmation.isConfirmed("kind", for: manual))
        #expect(!StylingAttributeConfirmation.isConfirmed("kind", for: aiUnconfirmed))
        #expect(StylingAttributeConfirmation.isConfirmed("kind", for: legacy))
    }
}


extension StylingModelDecodingTests {
    @Test func confirmationGateRejectsOutOfRangeMutatedFieldConfidence() {
        func garment(_ confidence: Double) -> StylingGarment {
            var item = StylingGarment(id: "mutated-confidence", name: "上衣", role: .top, silhouette: "relaxed")
            item.fieldConfidence["silhouette"] = confidence
            return item
        }
        #expect(!StylingAttributeConfirmation.isConfirmed("silhouette", for: garment(0)))
        #expect(StylingAttributeConfirmation.isConfirmed("silhouette", for: garment(0.5)))
        #expect(StylingAttributeConfirmation.isConfirmed("silhouette", for: garment(1)))
        #expect(!StylingAttributeConfirmation.isConfirmed("silhouette", for: garment(1.01)))
        #expect(!StylingAttributeConfirmation.isConfirmed("silhouette", for: garment(-0.01)))
    }
}

extension StylingModelDecodingTests {
    @Test func bodyProportionProfileNormalizesNonFiniteOptionalRatiosInInitAndDecoding() throws {
        let initialized = BodyProportionProfile(
            torsoToLegs: .nan,
            shoulderToHip: .infinity,
            visualUpperBodyVolume: -.infinity,
            visualLowerBodyVolume: 1.1,
            confidence: 1.2
        )
        #expect(initialized.torsoToLegs == nil)
        #expect(initialized.shoulderToHip == nil)
        #expect(initialized.visualUpperBodyVolume == nil)
        #expect(initialized.visualLowerBodyVolume == 1.1)
        #expect(initialized.confidence == 1)

        let decoder = JSONDecoder()
        decoder.nonConformingFloatDecodingStrategy = .convertFromString(
            positiveInfinity: "Infinity", negativeInfinity: "-Infinity", nan: "NaN"
        )
        let json = #"{ "torsoToLegs":"NaN", "shoulderToHip":"Infinity", "visualUpperBodyVolume":"-Infinity", "visualLowerBodyVolume":1.1, "confidence":1.2 }"#
        let decoded = try decoder.decode(BodyProportionProfile.self, from: Data(json.utf8))
        #expect(decoded.torsoToLegs == nil)
        #expect(decoded.shoulderToHip == nil)
        #expect(decoded.visualUpperBodyVolume == nil)
        #expect(decoded.visualLowerBodyVolume == 1.1)
        #expect(decoded.confidence == 1)
    }
}
