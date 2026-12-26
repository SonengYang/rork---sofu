import Foundation
import Testing
@testable import StylingCore

struct StylingCandidateConfirmationGateTests {
    private func garmentEvidence(
        _ attribute: String,
        garmentID: String,
        confidence: Double = 0,
        state: String = "ai_unconfirmed"
    ) -> StylingAttributeEvidence {
        StylingAttributeEvidence(
            attribute: attribute,
            source: "synthetic",
            confirmationState: state,
            confidence: confidence,
            originalItemID: garmentID
        )
    }

    private func generate(_ garments: [StylingGarment], request: StylingRequest = StylingRequest()) async throws -> [StylingCandidate] {
        try await StylingCandidateGenerator(maximumCandidates: 100).generate(
            garments: garments,
            preferences: StylingPreferenceProfile(),
            body: nil,
            request: request,
            principles: []
        )
    }

    @Test func unconfirmedStyleCuesDoNotEnterFallbackStyleDirections() async throws {
        let top = StylingGarment(
            id: "unconfirmed-style-top", name: "上衣", role: .top,
            styleCues: ["UNCONFIRMED_STYLE"],
            fieldEvidence: [
                "style": garmentEvidence("style", garmentID: "unconfirmed-style-top")
            ]
        )
        let candidates = try await generate([
            top,
            StylingGarment(id: "unconfirmed-style-bottom", name: "下装", role: .bottom),
            StylingGarment(id: "unconfirmed-style-shoes", name: "鞋", role: .shoes)
        ])

        #expect(!candidates.isEmpty)
        #expect(candidates.allSatisfy { $0.styleDirection != "UNCONFIRMED_STYLE" })
        #expect(candidates.contains { $0.styleDirection == "自然日常" })
    }

    @Test func legacyStyleCuesWithoutEvidenceRemainAvailableAsFallbackDirections() async throws {
        let candidates = try await generate([
            StylingGarment(
                id: "legacy-style-top", name: "上衣", role: .top,
                styleCues: ["LEGACY_STYLE"]
            ),
            StylingGarment(id: "legacy-style-bottom", name: "下装", role: .bottom),
            StylingGarment(id: "legacy-style-shoes", name: "鞋", role: .shoes)
        ])

        #expect(candidates.contains { $0.styleDirection == "LEGACY_STYLE" })
    }

    @Test func unconfirmedLegacyTagsDoNotClassifyATopAsMiddleLayer() async throws {
        let top = StylingGarment(
            id: "unconfirmed-middle-top", name: "普通上衣", role: .top,
            legacyTags: ["中间层"],
            fieldEvidence: [
                "tags": garmentEvidence("tags", garmentID: "unconfirmed-middle-top")
            ]
        )
        let candidates = try await generate([
            top,
            StylingGarment(id: "unconfirmed-middle-bottom", name: "下装", role: .bottom),
            StylingGarment(id: "unconfirmed-middle-shoes", name: "鞋", role: .shoes)
        ])

        #expect(!candidates.isEmpty)
        #expect(candidates.contains {
            $0.garmentIDs.contains(top.id)
                && $0.garmentIDs.contains("unconfirmed-middle-bottom")
        })
    }

    private func weatherExplorationCandidates(
        sceneConfidence: Double?,
        humidityPercent: Double = 95,
        precipitation: StylingPrecipitation = StylingPrecipitation(
            probabilityPercent: 95, isRaining: true
        )
    ) async throws -> [StylingCandidate] {
        let evidence: [String: StylingSceneFieldEvidence]
        if let sceneConfidence {
            let value = StylingSceneFieldEvidence(source: .weatherAPI, confidence: sceneConfidence)
            evidence = [
                "feelsLikeRange": value,
                "humidityPercent": value,
                "precipitation": value
            ]
        } else {
            evidence = [:]
        }
        return try await weatherExplorationCandidates(
            fieldEvidence: evidence,
            humidityPercent: humidityPercent,
            precipitation: precipitation
        )
    }

    private func weatherExplorationCandidates(
        fieldEvidence: [String: StylingSceneFieldEvidence],
        humidityPercent: Double = 95,
        precipitation: StylingPrecipitation = StylingPrecipitation(
            probabilityPercent: 95, isRaining: true
        )
    ) async throws -> [StylingCandidate] {
        let garments = [
            StylingGarment(
                id: "weather-light-top", name: "轻薄亚麻上衣", role: .top,
                fabric: "亚麻", warmthLevel: 1, seasonTags: ["夏"]
            ),
            StylingGarment(
                id: "weather-warm-top", name: "厚羊毛上衣", role: .top,
                fabric: "羊毛", warmthLevel: 5, seasonTags: ["冬"]
            ),
            StylingGarment(id: "weather-bottom", name: "长裤", role: .bottom),
            StylingGarment(id: "weather-shoes", name: "日常鞋", role: .shoes)
        ]
        let sceneWeather = StylingSceneWeather(
            feelsLikeRange: StylingTemperatureRange(minimumCelsius: 28, maximumCelsius: 32),
            humidityPercent: humidityPercent,
            precipitation: precipitation,
            fieldEvidence: fieldEvidence
        )
        var request = StylingRequest(
            requestID: "scene-weather-confirmation-gate",
            lifestyle: StylingLifestyleContext(
                weather: StylingWeather(
                    feelsLikeCelsius: 4,
                    humidityPercent: 20,
                    precipitationProbability: 0,
                    isRaining: false
                )
            )
        )
        request.sceneEnvironment = StylingSceneEnvironment(
            occasion: StylingOccasionContext(name: "日常"),
            weather: sceneWeather
        )
        return try await generate(garments, request: request)
    }

    private func legacyWeatherExplorationCandidates() async throws -> [StylingCandidate] {
        let garments = [
            StylingGarment(
                id: "weather-light-top", name: "轻薄亚麻上衣", role: .top,
                fabric: "亚麻", warmthLevel: 1, seasonTags: ["夏"]
            ),
            StylingGarment(
                id: "weather-warm-top", name: "厚羊毛上衣", role: .top,
                fabric: "羊毛", warmthLevel: 5, seasonTags: ["冬"]
            ),
            StylingGarment(id: "weather-bottom", name: "长裤", role: .bottom),
            StylingGarment(id: "weather-shoes", name: "日常鞋", role: .shoes)
        ]
        return try await generate(garments, request: StylingRequest(
            requestID: "scene-weather-confirmation-gate",
            lifestyle: StylingLifestyleContext(
                weather: StylingWeather(
                    feelsLikeCelsius: 4,
                    humidityPercent: 20,
                    precipitationProbability: 0,
                    isRaining: false
                )
            )
        ))
    }

    @Test func lowConfidenceSceneWeatherDoesNotOverrideLegacyWeatherForExploration() async throws {
        let legacy = try await legacyWeatherExplorationCandidates()
        let lowConfidence = try await weatherExplorationCandidates(sceneConfidence: 0.2)
        let confirmed = try await weatherExplorationCandidates(sceneConfidence: 0.9)

        #expect(!legacy.isEmpty && !lowConfidence.isEmpty && !confirmed.isEmpty)
        #expect(lowConfidence.map(\.id) == legacy.map(\.id))
        #expect(confirmed.map(\.id) != legacy.map(\.id))
        #expect(legacy.first?.garmentIDs.contains("weather-warm-top") == true)
        #expect(confirmed.first?.garmentIDs.contains("weather-light-top") == true)
    }

    @Test func sceneWeatherWithoutFieldEvidenceDoesNotOverrideLegacyWeatherForExploration() async throws {
        let legacy = try await legacyWeatherExplorationCandidates()
        let missingEvidence = try await weatherExplorationCandidates(sceneConfidence: nil)

        #expect(!legacy.isEmpty && !missingEvidence.isEmpty)
        #expect(missingEvidence.map(\.id) == legacy.map(\.id))
    }
}


extension StylingCandidateConfirmationGateTests {
    @Test func colorFamilyOnlyUnconfirmedEvidenceIsNeutralInRuleAndOutfitEvaluators() async throws {
        let top = StylingGarment(
            id: "color-gate-top", name: "待确认红色上衣", role: .top,
            colorHex: "#FF0000", colorFamily: "红",
            fieldEvidence: ["colorFamily": StylingAttributeEvidence(
                attribute: "colorFamily", source: "AI", confirmationState: "ai_unconfirmed",
                confidence: 0, originalItemID: "color-gate-top"
            )]
        )
        let bottom = StylingGarment(
            id: "color-gate-bottom", name: "蓝色下装", role: .bottom,
            colorHex: "#0000FF", colorFamily: "蓝"
        )
        let candidate = StylingCandidate(
            id: "color-gate-look", garmentIDs: [top.id, bottom.id], styleDirection: "日常"
        )
        let preferences = StylingPreferenceProfile(likedColors: ["红"])
        let evaluation = try await StylingRuleEvaluator().evaluate(
            candidate, garments: [top, bottom], preferences: preferences,
            body: nil, request: StylingRequest()
        )
        #expect(!(evaluation.styleProfileEvidence ?? []).contains {
            $0.id == "profile-liked-colors" && $0.matchedFacts.contains { $0.contains(top.id) }
        })

        let outfitEvidence = StylingOutfitAestheticEvaluator.evaluate(
            candidate: candidate, garments: [top, bottom], body: nil,
            preferences: preferences, profileEvidence: []
        )
        #expect(!outfitEvidence.contains { $0.id == "outfit-color-hierarchy" })
    }
}


extension StylingCandidateConfirmationGateTests {
    @Test func mixedWeatherFieldEvidenceOverridesOnlySupportedFieldsForExploration() async throws {
        let temperatureEvidence = StylingSceneFieldEvidence(source: .weatherAPI, confidence: 0.9)
        let lowHumidityEvidence = StylingSceneFieldEvidence(source: .weatherAPI, confidence: 0.2)
        let mixed = try await weatherExplorationCandidates(
            fieldEvidence: [
                "feelsLikeRange": temperatureEvidence,
                "humidityPercent": lowHumidityEvidence
            ]
        )
        let temperatureOnlyControl = try await weatherExplorationCandidates(
            fieldEvidence: ["feelsLikeRange": temperatureEvidence],
            humidityPercent: 20,
            precipitation: StylingPrecipitation(probabilityPercent: 0, isRaining: false)
        )
        let legacy = try await legacyWeatherExplorationCandidates()

        #expect(!mixed.isEmpty && !temperatureOnlyControl.isEmpty && !legacy.isEmpty)
        #expect(mixed.map(\.id) == temperatureOnlyControl.map(\.id))
        #expect(mixed.map(\.id) != legacy.map(\.id))
        #expect(mixed.first?.garmentIDs.contains("weather-light-top") == true)
    }

    @Test func expiredWeatherFieldEvidenceFallsBackWithoutAffectingOtherFields() async throws {
        let expiredHumidityEvidence = StylingSceneFieldEvidence(
            source: .weatherAPI,
            confidence: 0.9,
            validUntil: Date(timeIntervalSinceNow: -3600)
        )
        let activeTemperatureEvidence = StylingSceneFieldEvidence(source: .weatherAPI, confidence: 0.9)
        let activePrecipitationEvidence = StylingSceneFieldEvidence(source: .weatherAPI, confidence: 0.9)
        let mixed = try await weatherExplorationCandidates(
            fieldEvidence: [
                "feelsLikeRange": activeTemperatureEvidence,
                "humidityPercent": expiredHumidityEvidence,
                "precipitation": activePrecipitationEvidence
            ]
        )
        let activeFieldsControl = try await weatherExplorationCandidates(
            fieldEvidence: [
                "feelsLikeRange": activeTemperatureEvidence,
                "precipitation": activePrecipitationEvidence
            ],
            humidityPercent: 20
        )

        #expect(!mixed.isEmpty && !activeFieldsControl.isEmpty)
        #expect(mixed.map(\.id) == activeFieldsControl.map(\.id))
        #expect(mixed.first?.garmentIDs.contains("weather-light-top") == true)
    }

    @Test func missingWeatherFieldEvidenceFallsBackWithoutAffectingOtherFields() async throws {
        let activeTemperatureEvidence = StylingSceneFieldEvidence(source: .weatherAPI, confidence: 0.9)
        let activePrecipitationEvidence = StylingSceneFieldEvidence(source: .weatherAPI, confidence: 0.9)
        let missingHumidityEvidence = try await weatherExplorationCandidates(
            fieldEvidence: [
                "feelsLikeRange": activeTemperatureEvidence,
                "precipitation": activePrecipitationEvidence
            ]
        )
        let activeFieldsControl = try await weatherExplorationCandidates(
            fieldEvidence: [
                "feelsLikeRange": activeTemperatureEvidence,
                "precipitation": activePrecipitationEvidence
            ],
            humidityPercent: 20
        )

        #expect(!missingHumidityEvidence.isEmpty && !activeFieldsControl.isEmpty)
        #expect(missingHumidityEvidence.map(\.id) == activeFieldsControl.map(\.id))
        #expect(missingHumidityEvidence.first?.garmentIDs.contains("weather-light-top") == true)
    }

    @Test func weatherFieldConfidenceBoundaryDoesNotOverrideAt049ButDoesAt05() async throws {
        let belowThresholdEvidence = StylingSceneFieldEvidence(source: .weatherAPI, confidence: 0.49)
        let thresholdEvidence = StylingSceneFieldEvidence(source: .weatherAPI, confidence: 0.5)
        let belowThreshold = try await weatherExplorationCandidates(
            fieldEvidence: ["feelsLikeRange": belowThresholdEvidence],
            humidityPercent: 20,
            precipitation: StylingPrecipitation(probabilityPercent: 0, isRaining: false)
        )
        let atThreshold = try await weatherExplorationCandidates(
            fieldEvidence: ["feelsLikeRange": thresholdEvidence],
            humidityPercent: 20,
            precipitation: StylingPrecipitation(probabilityPercent: 0, isRaining: false)
        )
        let legacy = try await legacyWeatherExplorationCandidates()

        #expect(!belowThreshold.isEmpty && !atThreshold.isEmpty && !legacy.isEmpty)
        #expect(belowThreshold.map(\.id) == legacy.map(\.id))
        #expect(atThreshold.map(\.id) != legacy.map(\.id))
        #expect(belowThreshold.first?.garmentIDs.contains("weather-warm-top") == true)
        #expect(atThreshold.first?.garmentIDs.contains("weather-light-top") == true)
    }
}


extension StylingCandidateConfirmationGateTests {
    private func firstWeightMatchedTop(
        preferences: StylingPreferenceProfile
    ) async throws -> String? {
        let garments = [
            StylingGarment(
                id: "weight-target-top", name: "linen black classic 上衣", role: .top,
                colorFamily: "black", styleName: "classic"
            ),
            StylingGarment(
                id: "weight-control-top", name: "plain blue 上衣", role: .top,
                colorFamily: "blue", styleName: "casual"
            ),
            StylingGarment(id: "weight-bottom", name: "下装", role: .bottom),
            StylingGarment(id: "weight-shoes", name: "鞋", role: .shoes)
        ]
        let candidates = try await StylingCandidateGenerator(maximumCandidates: 100).generate(
            garments: garments,
            preferences: preferences,
            body: nil,
            request: StylingRequest(requestID: "candidate-weight-threshold"),
            principles: []
        )
        return candidates.first?.garmentIDs.first(where: {
            $0 == "weight-target-top" || $0 == "weight-control-top"
        })
    }

    @Test func styleFamilyExplorationWeightUsesFinitePointTwoThreshold() async throws {
        let baseline = try await firstWeightMatchedTop(preferences: StylingPreferenceProfile())
        let below = try await firstWeightMatchedTop(preferences: StylingPreferenceProfile(
            styleFamilyWeights: [FamilyWeight(id: "classic", weight: 0.19)]
        ))
        let atThreshold = try await firstWeightMatchedTop(preferences: StylingPreferenceProfile(
            styleFamilyWeights: [FamilyWeight(id: "classic", weight: 0.2)]
        ))
        let above = try await firstWeightMatchedTop(preferences: StylingPreferenceProfile(
            styleFamilyWeights: [FamilyWeight(id: "classic", weight: 0.21)]
        ))
        let nan = try await firstWeightMatchedTop(preferences: StylingPreferenceProfile(
            styleFamilyWeights: [FamilyWeight(id: "classic", weight: .nan)]
        ))
        let infinity = try await firstWeightMatchedTop(preferences: StylingPreferenceProfile(
            styleFamilyWeights: [FamilyWeight(id: "classic", weight: .infinity)]
        ))

        #expect(baseline != nil)
        #expect(below == baseline)
        #expect(atThreshold == "weight-target-top")
        #expect(above == "weight-target-top")
        #expect(nan == baseline)
        #expect(infinity == baseline)
    }

    @Test func styleTrackFitExplorationWeightUsesFinitePointTwoThresholdAndStableDictionaryOrder() async throws {
        let baseline = try await firstWeightMatchedTop(preferences: StylingPreferenceProfile())
        let below = try await firstWeightMatchedTop(preferences: StylingPreferenceProfile(
            styleTrackFitWeights: ["linen": 0.19]
        ))
        let atThreshold = try await firstWeightMatchedTop(preferences: StylingPreferenceProfile(
            styleTrackFitWeights: ["linen": 0.2]
        ))
        let above = try await firstWeightMatchedTop(preferences: StylingPreferenceProfile(
            styleTrackFitWeights: ["linen": 0.21]
        ))
        let nan = try await firstWeightMatchedTop(preferences: StylingPreferenceProfile(
            styleTrackFitWeights: ["linen": .nan]
        ))
        let infinity = try await firstWeightMatchedTop(preferences: StylingPreferenceProfile(
            styleTrackFitWeights: ["linen": .infinity]
        ))
        let forward = Dictionary(uniqueKeysWithValues: [("linen", 0.4), ("black", 0.4)])
        let reverse = Dictionary(uniqueKeysWithValues: [("black", 0.4), ("linen", 0.4)])
        let forwardOrder = try await firstWeightMatchedTop(preferences: StylingPreferenceProfile(
            styleTrackFitWeights: forward
        ))
        let reverseOrder = try await firstWeightMatchedTop(preferences: StylingPreferenceProfile(
            styleTrackFitWeights: reverse
        ))

        #expect(baseline != nil)
        #expect(below == baseline)
        #expect(atThreshold == "weight-target-top")
        #expect(above == "weight-target-top")
        #expect(nan == baseline)
        #expect(infinity == baseline)
        #expect(forwardOrder == reverseOrder)
    }

    @Test func styleTrackColorExplorationWeightUsesFinitePointTwoThresholdAndStableDictionaryOrder() async throws {
        let baseline = try await firstWeightMatchedTop(preferences: StylingPreferenceProfile())
        let below = try await firstWeightMatchedTop(preferences: StylingPreferenceProfile(
            styleTrackColorWeights: ["black": 0.19]
        ))
        let atThreshold = try await firstWeightMatchedTop(preferences: StylingPreferenceProfile(
            styleTrackColorWeights: ["black": 0.2]
        ))
        let above = try await firstWeightMatchedTop(preferences: StylingPreferenceProfile(
            styleTrackColorWeights: ["black": 0.21]
        ))
        let nan = try await firstWeightMatchedTop(preferences: StylingPreferenceProfile(
            styleTrackColorWeights: ["black": .nan]
        ))
        let infinity = try await firstWeightMatchedTop(preferences: StylingPreferenceProfile(
            styleTrackColorWeights: ["black": .infinity]
        ))
        let forward = Dictionary(uniqueKeysWithValues: [("black", 0.4), ("dark", 0.4)])
        let reverse = Dictionary(uniqueKeysWithValues: [("dark", 0.4), ("black", 0.4)])
        let forwardOrder = try await firstWeightMatchedTop(preferences: StylingPreferenceProfile(
            styleTrackColorWeights: forward
        ))
        let reverseOrder = try await firstWeightMatchedTop(preferences: StylingPreferenceProfile(
            styleTrackColorWeights: reverse
        ))

        #expect(baseline != nil)
        #expect(below == baseline)
        #expect(atThreshold == "weight-target-top")
        #expect(above == "weight-target-top")
        #expect(nan == baseline)
        #expect(infinity == baseline)
        #expect(forwardOrder == reverseOrder)
    }
}
