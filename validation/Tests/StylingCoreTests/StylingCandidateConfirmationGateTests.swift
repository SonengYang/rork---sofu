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

    private func weatherExplorationCandidates(sceneConfidence: Double?) async throws -> [StylingCandidate] {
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
        let sceneWeather = StylingSceneWeather(
            feelsLikeRange: StylingTemperatureRange(minimumCelsius: 28, maximumCelsius: 32),
            humidityPercent: 95,
            precipitation: StylingPrecipitation(probabilityPercent: 95, isRaining: true),
            fieldEvidence: evidence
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
