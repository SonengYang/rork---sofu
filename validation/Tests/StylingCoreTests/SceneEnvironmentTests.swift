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

        #expect(result.findings.allSatisfy { $0.severity != StylingConstraintSeverity.hard })
        #expect(result.dimensionScores.first(where: { $0.dimension == .personalStyle })?.score ?? 0 > 75)
        #expect(result.dimensionScores.first(where: { $0.dimension == StylingScoreDimension.occasionFit })?.score ?? 100 < 80)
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
                styleDNANever: ["裙子"]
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
        #expect(result.dimensionScores.first(where: { $0.dimension == StylingScoreDimension.lifestyleFit })?.score ?? 100 < 88)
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

    @Test func destinationKeepsGeographySeparateFromVenueAndRejectsInvalidCoordinates() {
        let destination = StylingDestinationContext(
            city: "Tokyo",
            region: "Kanto",
            countryCode: "jp",
            latitude: 35.6762,
            longitude: 139.6503,
            timeZoneIdentifier: "Asia/Tokyo",
            evidence: StylingSceneFieldEvidence(source: .userSelected, confidence: 1)
        )
        let invalid = StylingDestinationContext(
            city: "Unknown",
            latitude: 120,
            longitude: 250,
            timeZoneIdentifier: "Not/A_TimeZone"
        )

        #expect(destination.countryCode == "JP")
        #expect(destination.latitude == 35.6762)
        #expect(destination.longitude == 139.6503)
        #expect(destination.timeZoneIdentifier == "Asia/Tokyo")
        #expect(invalid.latitude == nil)
        #expect(invalid.longitude == nil)
        #expect(invalid.timeZoneIdentifier == nil)

        let environment = StylingSceneEnvironment(
            occasion: StylingOccasionContext(name: "旅行"),
            destination: destination,
            venue: StylingVenueContext(name: "美术馆", indoorOutdoor: .indoor)
        )
        #expect(environment.destination?.city == "Tokyo")
        #expect(environment.venue?.name == "美术馆")
    }

    @Test func indoorVenueDoesNotApplyOutdoorRainAdvisoryButOutdoorVenueDoes() async throws {
        let garment = StylingGarment(
            id: "white-trousers",
            name: "白色长裤",
            role: .bottom,
            colorFamily: "白"
        )
        let candidate = StylingCandidate(id: "rain-context", garmentIDs: ["white-trousers"], styleDirection: "日常")
        let weather = StylingSceneWeather(
            precipitation: StylingPrecipitation(probabilityPercent: 90, isRaining: true)
        )
        let indoor = StylingSceneEnvironment(
            occasion: StylingOccasionContext(name: "日常"),
            venue: StylingVenueContext(venueType: "室内商场", indoorOutdoor: .indoor),
            weather: weather
        )
        let outdoor = StylingSceneEnvironment(
            occasion: StylingOccasionContext(name: "日常"),
            venue: StylingVenueContext(venueType: "露天市集", indoorOutdoor: .outdoor),
            weather: weather
        )
        let evaluator = StylingRuleEvaluator()
        let indoorResult = try await evaluator.evaluate(
            candidate, garments: [garment], preferences: StylingPreferenceProfile(),
            body: nil, request: StylingSceneEnvironmentAdapter.applying(indoor, to: StylingRequest())
        )
        let outdoorResult = try await evaluator.evaluate(
            candidate, garments: [garment], preferences: StylingPreferenceProfile(),
            body: nil, request: StylingSceneEnvironmentAdapter.applying(outdoor, to: StylingRequest())
        )
        let indoorScore = indoorResult.dimensionScores.first { $0.dimension == .lifestyleFit }?.score ?? 0
        let outdoorScore = outdoorResult.dimensionScores.first { $0.dimension == .lifestyleFit }?.score ?? 0

        #expect(indoorScore > outdoorScore)
        #expect(indoorResult.findings.allSatisfy { $0.severity != .hard })
        #expect(outdoorResult.findings.allSatisfy { $0.severity != .hard })
    }

    @Test func seasonAndOccasionRequirementsRemainSoftGuidance() async throws {
        let garment = StylingGarment(
            id: "summer-shirt",
            name: "夏季衬衫",
            role: .top,
            formality: 3,
            seasonTags: ["夏季"]
        )
        let candidate = StylingCandidate(id: "winter-look", garmentIDs: ["summer-shirt"], styleDirection: "日常")
        let environment = StylingSceneEnvironment(
            occasion: StylingOccasionContext(
                name: "商务会面",
                formalityTarget: 4,
                dressCode: "商务休闲",
                explicitRequirements: ["适合长时间步行"]
            ),
            season: StylingSeasonContext(season: .winter, hemisphere: .northern)
        )
        let request = StylingSceneEnvironmentAdapter.applying(environment, to: StylingRequest())
        let result = try await StylingRuleEvaluator().evaluate(
            candidate, garments: [garment], preferences: StylingPreferenceProfile(),
            body: nil, request: request
        )
        let lifestyle = result.dimensionScores.first { $0.dimension == StylingScoreDimension.lifestyleFit }?.score ?? 100
        let occasion = result.dimensionScores.first { $0.dimension == StylingScoreDimension.occasionFit }?.explanation ?? ""

        #expect(lifestyle < 88)
        #expect(occasion.contains("适合长时间步行"))
        #expect(result.findings.allSatisfy { $0.severity != .hard })
    }

    @Test func outdoorActivityActivatesHighWindAdvisoryWithoutHardeningIt() async throws {
        let garment = StylingGarment(id: "light-coat", name: "轻薄外套", role: .outerwear)
        let candidate = StylingCandidate(id: "wind-look", garmentIDs: ["light-coat"], styleDirection: "户外")
        let environment = StylingSceneEnvironment(
            occasion: StylingOccasionContext(name: "户外活动"),
            venue: StylingVenueContext(venueType: "室内集合点", indoorOutdoor: .indoor),
            weather: StylingSceneWeather(wind: StylingWind(speedKPH: 42, gustKPH: 55)),
            travel: StylingTravelContext(activityLevel: .outdoorActivity)
        )
        let request = StylingSceneEnvironmentAdapter.applying(environment, to: StylingRequest())
        let result = try await StylingRuleEvaluator().evaluate(
            candidate, garments: [garment], preferences: StylingPreferenceProfile(),
            body: nil, request: request
        )
        let lifestyle = result.dimensionScores.first { $0.dimension == StylingScoreDimension.lifestyleFit }?.explanation ?? ""

        #expect(lifestyle.contains("户外风力较强"))
        #expect(result.findings.allSatisfy { $0.severity != .hard })
    }

    @Test func legacyRequestPayloadDecodesWithoutSceneEnvironment() throws {
        let data = Data(#"{"requestID":"legacy-scene-request"}"#.utf8)
        let decoded = try JSONDecoder().decode(StylingRequest.self, from: data)
        #expect(decoded.sceneEnvironment == nil)
        #expect(decoded.lifestyle.occasion == "日常")
    }
}
