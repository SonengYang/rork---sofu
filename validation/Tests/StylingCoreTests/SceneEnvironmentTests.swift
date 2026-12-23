import Foundation
import Testing
@testable import StylingCore

struct SceneEnvironmentTests {
    @Test func structuredSceneMapsIntoStylingRequestAndLegacyCompatibleFields() {
        let weatherEvidence = StylingSceneFieldEvidence(
            source: .weatherAPI,
            confidence: 0.96,
            sourceName: "destination-weather",
            capturedAt: Date(timeIntervalSince1970: 1_800_000_000)
        )
        let environment = StylingSceneEnvironment(
            occasion: StylingOccasionContext(
                name: "商务会面",
                activityType: "客户会议",
                formalityTarget: 4,
                dressCode: "商务休闲",
                evidence: StylingSceneFieldEvidence(source: .userSelected, confidence: 1)
            ),
            venue: StylingVenueContext(
                name: "中央商务区咖啡厅",
                venueType: "咖啡厅",
                indoorOutdoor: .indoor,
                climateNotes: ["空调环境"],
                evidence: StylingSceneFieldEvidence(source: .userSelected, confidence: 1)
            ),
            weather: StylingSceneWeather(
                temperatureRange: StylingTemperatureRange(minimumCelsius: 14, maximumCelsius: 22),
                feelsLikeRange: StylingTemperatureRange(minimumCelsius: 12, maximumCelsius: 20),
                humidityPercent: 78,
                precipitation: StylingPrecipitation(probabilityPercent: 65, amountMillimeters: 1.2, isRaining: true),
                wind: StylingWind(speedKPH: 18, gustKPH: 26, beaufortForce: 3),
                fieldEvidence: [
                    "temperatureRange": weatherEvidence,
                    "precipitation": weatherEvidence,
                    "wind": weatherEvidence
                ]
            ),
            season: StylingSeasonContext(
                season: .autumn,
                hemisphere: .northern,
                evidence: StylingSceneFieldEvidence(source: .systemDerived, confidence: 0.82)
            ),
            travel: StylingTravelContext(
                commuteMode: .publicTransit,
                activityLevel: .lightMovement,
                expectedOutdoorExposureMinutes: 25,
                evidence: ["commuteMode": StylingSceneFieldEvidence(source: .userSelected, confidence: 1)]
            )
        )

        let request = StylingSceneEnvironmentAdapter.applying(environment, to: StylingRequest())

        #expect(request.sceneEnvironment == environment)
        #expect(request.lifestyle.occasion == "商务会面")
        #expect(request.lifestyle.venue == "咖啡厅")
        #expect(request.lifestyle.commuteMode == .publicTransit)
        #expect(request.lifestyle.activityLevel == .lightMovement)
        #expect(request.lifestyle.expectedOutdoorExposureMinutes == 25)
        #expect(request.lifestyle.weather.feelsLikeCelsius == 16)
        #expect(request.lifestyle.weather.humidityPercent == 78)
        #expect(request.lifestyle.weather.precipitationProbability == 65)
        #expect(request.lifestyle.weather.windSpeedKPH == 18)
        #expect(request.lifestyle.weather.windForceBeaufort == 3)
        #expect(request.lifestyle.weather.isRaining == true)
        #expect(request.sceneEnvironment?.weather?.fieldEvidence["wind"]?.source == .weatherAPI)
        #expect(request.sceneEnvironment?.weather?.fieldEvidence["wind"]?.confidence == 0.96)
    }

    @Test func missingSceneFieldsRemainUnknownAndDoNotInventLegacyWeather() {
        let originalWeather = StylingWeather(feelsLikeCelsius: 19, humidityPercent: 50)
        let original = StylingRequest(lifestyle: StylingLifestyleContext(weather: originalWeather))
        let environment = StylingSceneEnvironment(
            occasion: StylingOccasionContext(name: "日常"),
            venue: nil,
            weather: StylingSceneWeather(),
            season: StylingSeasonContext()
        )

        let mapped = StylingSceneEnvironmentAdapter.applying(environment, to: original)

        #expect(mapped.sceneEnvironment?.venue == nil)
        #expect(mapped.sceneEnvironment?.season?.season == .unknown)
        #expect(mapped.lifestyle.weather.feelsLikeCelsius == 19)
        #expect(mapped.lifestyle.weather.humidityPercent == 50)
        #expect(mapped.lifestyle.weather.precipitationProbability == nil)
        #expect(mapped.lifestyle.weather.windSpeedKPH == nil)
        #expect(mapped.lifestyle.weather.isRaining == nil)
    }

    @Test func invalidTemperatureRangeAndExpiredWeatherAreNotUsedAsCurrentFacts() {
        let invalid = StylingTemperatureRange(minimumCelsius: 30, maximumCelsius: 10)
        #expect(!invalid.isValid)
        #expect(invalid.midpointCelsius == nil)

        let expired = StylingSceneWeather(
            temperatureRange: StylingTemperatureRange(minimumCelsius: 5, maximumCelsius: 12),
            validUntil: Date(timeIntervalSince1970: 1)
        )
        #expect(!expired.isFresh())
        let environment = StylingSceneEnvironment(
            occasion: StylingOccasionContext(name: "户外"),
            weather: expired
        )
        let mapped = StylingSceneEnvironmentAdapter.applying(environment, to: StylingRequest())
        #expect(mapped.lifestyle.weather.feelsLikeCelsius == nil)
    }

    @Test func sceneFormalityScoresSoftlyWithoutHardeningPreferredStyle() async throws {
        let garment = StylingGarment(
            id: "sport-shirt",
            name: "运动风上衣",
            role: .top,
            styleCues: ["运动"],
            formality: 2
        )
        let candidate = StylingCandidate(
            id: "sport-look",
            garmentIDs: ["sport-shirt"],
            styleDirection: "运动"
        )
        let environment = StylingSceneEnvironment(
            occasion: StylingOccasionContext(name: "商务会面", formalityTarget: 4, dressCode: "商务休闲"),
            venue: StylingVenueContext(venueType: "咖啡厅", indoorOutdoor: .indoor)
        )
        let request = StylingSceneEnvironmentAdapter.applying(environment, to: StylingRequest())
        let result = try await StylingRuleEvaluator().evaluate(
            candidate,
            garments: [garment],
            preferences: StylingPreferenceProfile(preferredStyleFamilies: ["运动"]),
            body: nil,
            request: request
        )

        #expect(result.findings.allSatisfy { $0.severity != .hard })
        #expect(result.dimensionScores.first(where: { $0.dimension == .personalStyle })?.score ?? 0 > 75)
        #expect(result.dimensionScores.first(where: { $0.dimension == .occasionFit })?.score ?? 100 < 80)
        #expect(result.findings.allSatisfy { $0.code != "style_dna_never" })
    }

    @Test func softStylePreferenceCannotOverrideAnExplicitHardBoundary() async throws {
        let skirt = StylingGarment(
            id: "skirt",
            name: "甜美裙装",
            role: .bottom,
            styleCues: ["裙子", "甜美"],
            formality: 3
        )
        let candidate = StylingCandidate(
            id: "skirt-look",
            garmentIDs: ["skirt"],
            styleDirection: "甜美"
        )
        let request = StylingSceneEnvironmentAdapter.applying(
            StylingSceneEnvironment(
                occasion: StylingOccasionContext(name: "约会", formalityTarget: 3)
            ),
            to: StylingRequest()
        )
        let result = try await StylingRuleEvaluator().evaluate(
            candidate,
            garments: [skirt],
            preferences: StylingPreferenceProfile(
                preferredStyleFamilies: ["甜美"],
                styleDNANever: ["不穿裙"]
            ),
            body: nil,
            request: request
        )

        #expect(result.findings.contains { $0.severity == .hard && $0.code == "style_dna_never" })
        #expect(result.weightedScore == 0)
    }

    @Test func weatherAdvisoriesDoNotBecomeHardConstraints() async throws {
        let lightTrousers = StylingGarment(
            id: "light-trousers",
            name: "浅色裤子",
            role: .bottom,
            colorFamily: "白",
            minimumComfortTemperature: 10,
            maximumComfortTemperature: 30
        )
        let candidate = StylingCandidate(
            id: "rain-look",
            garmentIDs: ["light-trousers"],
            styleDirection: "日常"
        )
        let environment = StylingSceneEnvironment(
            occasion: StylingOccasionContext(name: "休闲"),
            weather: StylingSceneWeather(
                temperatureRange: StylingTemperatureRange(minimumCelsius: 16, maximumCelsius: 21),
                precipitation: StylingPrecipitation(probabilityPercent: 85, amountMillimeters: 4, isRaining: true),
                wind: StylingWind(speedKPH: 20, gustKPH: 30, beaufortForce: 4)
            )
        )
        let request = StylingSceneEnvironmentAdapter.applying(environment, to: StylingRequest())
        let result = try await StylingRuleEvaluator().evaluate(
            candidate,
            garments: [lightTrousers],
            preferences: StylingPreferenceProfile(preferredStyleFamilies: ["日常"]),
            body: nil,
            request: request
        )

        #expect(result.findings.allSatisfy { $0.severity != .hard })
        #expect(result.weightedScore > 0)
        #expect(result.dimensionScores.first(where: { $0.dimension == .lifestyleFit })?.score ?? 100 < 88)
    }

    @Test func sceneEvidenceConfidenceIsClampedAndFieldSpecific() {
        let userEvidence = StylingSceneFieldEvidence(source: .userSelected, confidence: 1.4)
        let aiEvidence = StylingSceneFieldEvidence(source: .aiEstimated, confidence: -0.2)
        let environment = StylingSceneEnvironment(
            occasion: StylingOccasionContext(name: "约会", formalityTarget: 9, evidence: userEvidence),
            weather: StylingSceneWeather(
                humidityPercent: 140,
                precipitation: StylingPrecipitation(probabilityPercent: -10, amountMillimeters: -2),
                wind: StylingWind(speedKPH: -5, gustKPH: 40, beaufortForce: 15),
                fieldEvidence: ["temperature": aiEvidence]
            )
        )

        #expect(environment.occasion.formalityTarget == 5)
        #expect(environment.occasion.evidence?.confidence == 1)
        #expect(environment.weather?.humidityPercent == 100)
        #expect(environment.weather?.precipitation?.probabilityPercent == 0)
        #expect(environment.weather?.precipitation?.amountMillimeters == 0)
        #expect(environment.weather?.wind?.speedKPH == 0)
        #expect(environment.weather?.wind?.beaufortForce == 12)
        #expect(environment.weather?.fieldEvidence["temperature"]?.confidence == 0)
    }

    @Test func legacyRequestPayloadDecodesWithoutSceneEnvironment() throws {
        let data = Data(#"{"requestID":"legacy-scene-request"}"#.utf8)
        let decoded = try JSONDecoder().decode(StylingRequest.self, from: data)
        #expect(decoded.sceneEnvironment == nil)
        #expect(decoded.lifestyle.occasion == "日常")
    }
}
