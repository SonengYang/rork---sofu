import Foundation
import Testing
@testable import StylingCore

struct SceneEnvironmentTests {
    private func weatherEvidence(
        _ fields: [String],
        confidence: Double = 0.8,
        source: StylingSceneEvidenceSource = .weatherAPI
    ) -> [String: StylingSceneFieldEvidence] {
        Dictionary(uniqueKeysWithValues: fields.map {
            ($0, StylingSceneFieldEvidence(source: source, confidence: confidence))
        })
    }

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
                    "feelsLikeRange": weatherEvidence,
                    "humidityPercent": weatherEvidence,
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

    @Test func largeFiniteTemperatureRangeHasFiniteMidpointWithinBounds() {
        let minimum = Double.greatestFiniteMagnitude * 0.75
        let maximum = Double.greatestFiniteMagnitude * 0.95
        let range = StylingTemperatureRange(minimumCelsius: minimum, maximumCelsius: maximum)

        #expect(range.isValid)
        #expect(range.midpointCelsius?.isFinite == true)
        #expect(range.midpointCelsius.map { $0 >= minimum && $0 <= maximum } == true)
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
            occasion: StylingOccasionContext(name: "商务会面", requirements: [.outerwear, .polishedFootwear], formalityTarget: 4, dressCode: "商务休闲"),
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
            venue: StylingVenueContext(category: .outdoorAttraction),
            weather: StylingSceneWeather(
                temperatureRange: StylingTemperatureRange(minimumCelsius: 16, maximumCelsius: 21),
                precipitation: StylingPrecipitation(probabilityPercent: 85, amountMillimeters: 4, isRaining: true),
                wind: StylingWind(speedKPH: 20, gustKPH: 30, beaufortForce: 4),
                fieldEvidence: weatherEvidence(["temperatureRange", "precipitation", "wind"])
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

        #expect(result.findings.allSatisfy { $0.severity != StylingConstraintSeverity.hard })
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


    @Test func jsonDecoderNormalizesSceneEvidenceConfidenceIncludingNonFiniteValues() throws {
        let d = JSONDecoder()
        d.nonConformingFloatDecodingStrategy = .convertFromString(positiveInfinity: "Infinity", negativeInfinity: "-Infinity", nan: "NaN")
        let data = Data(#"[{"source":"userSelected","confidence":1.7},{"source":"aiEstimated","confidence":-0.4},{"source":"legacy","confidence":"NaN"},{"source":"weatherAPI","confidence":"Infinity"}]"#.utf8)
        let values = try d.decode([StylingSceneFieldEvidence].self, from: data)
        #expect(values.map(\.confidence) == [1, 0, 0, 0])
    }

    @Test func jsonDecoderNormalizesPrecipitationWindAndWeatherValues() throws {
        let d = JSONDecoder()
        d.nonConformingFloatDecodingStrategy = .convertFromString(positiveInfinity: "Infinity", negativeInfinity: "-Infinity", nan: "NaN")
        let p = try d.decode([StylingPrecipitation].self, from: Data(#"[{"probabilityPercent":140,"amountMillimeters":-3},{"probabilityPercent":"NaN","amountMillimeters":"Infinity"}]"#.utf8))
        #expect(p[0].probabilityPercent == 100 && p[0].amountMillimeters == 0)
        #expect(p[1].probabilityPercent == nil && p[1].amountMillimeters == nil)
        let w = try d.decode([StylingWind].self, from: Data(#"[{"speedKPH":-8,"gustKPH":-2,"beaufortForce":18},{"speedKPH":"Infinity","gustKPH":"NaN","beaufortForce":-4}]"#.utf8))
        #expect(w[0].speedKPH == 0 && w[0].gustKPH == 0 && w[0].beaufortForce == 12)
        #expect(w[1].speedKPH == nil && w[1].gustKPH == nil && w[1].beaufortForce == 0)
        let weather = try d.decode(StylingSceneWeather.self, from: Data(#"{"humidityPercent":125,"precipitation":{"probabilityPercent":-9,"amountMillimeters":-1},"wind":{"speedKPH":-4,"gustKPH":-7,"beaufortForce":20}}"#.utf8))
        #expect(weather.humidityPercent == 100)
        #expect(weather.precipitation?.probabilityPercent == 0 && weather.precipitation?.amountMillimeters == 0)
        #expect(weather.wind?.speedKPH == 0 && weather.wind?.gustKPH == 0 && weather.wind?.beaufortForce == 12)
        let nf = try d.decode(StylingSceneWeather.self, from: Data(#"{"humidityPercent":"-Infinity"}"#.utf8))
        #expect(nf.humidityPercent == nil)
    }

    @Test func jsonDecoderNormalizesGarmentFormalityWarmthAndFieldConfidence() throws {
        let d = JSONDecoder()
        d.nonConformingFloatDecodingStrategy = .convertFromString(positiveInfinity: "Infinity", negativeInfinity: "-Infinity", nan: "NaN")
        let data = Data(#"{"id":"decode-normalization","name":"测试衣物","role":"top","formality":9,"warmthLevel":-3,"fieldConfidence":{"color":1.8,"fabric":-0.5,"fit":"NaN","length":"Infinity"}}"#.utf8)
        let g = try d.decode(StylingGarment.self, from: data)
        #expect(g.formality == 5 && g.warmthLevel == 1)
        #expect(g.fieldConfidence["color"] == 1 && g.fieldConfidence["fabric"] == 0)
        #expect(g.fieldConfidence["fit"] == 0 && g.fieldConfidence["length"] == 0)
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

    @Test func destinationCodableDecodeUsesSameNormalizationAsMemberInitializer() throws {
        let invalid = StylingDestinationContext(
            city: "Tokyo", region: "Kanto", countryCode: "jp",
            latitude: 120, longitude: 139.6, timeZoneIdentifier: "Not/A_TimeZone"
        )
        var invalidObject = try #require(
            JSONSerialization.jsonObject(with: JSONEncoder().encode(StylingDestinationContext(city: "Tokyo"))) as? [String: Any]
        )
        invalidObject["region"] = "Kanto"
        invalidObject["countryCode"] = "jp"
        invalidObject["latitude"] = 120.0
        invalidObject["longitude"] = 139.6
        invalidObject["timeZoneIdentifier"] = "Not/A_TimeZone"
        let decodedInvalid = try JSONDecoder().decode(
            StylingDestinationContext.self,
            from: JSONSerialization.data(withJSONObject: invalidObject)
        )
        #expect(decodedInvalid.countryCode == invalid.countryCode)
        #expect(decodedInvalid.latitude == invalid.latitude)
        #expect(decodedInvalid.longitude == invalid.longitude)
        #expect(decodedInvalid.timeZoneIdentifier == invalid.timeZoneIdentifier)

        let valid = StylingDestinationContext(
            city: "Tokyo", countryCode: "jp", latitude: 35.6762,
            longitude: 139.6503, timeZoneIdentifier: "Asia/Tokyo"
        )
        let decodedValid = try JSONDecoder().decode(
            StylingDestinationContext.self, from: JSONEncoder().encode(valid)
        )
        #expect(decodedValid == valid)
        #expect(decodedValid.countryCode == "JP")
        #expect(decodedValid.latitude == 35.6762)
        #expect(decodedValid.longitude == 139.6503)
        #expect(decodedValid.timeZoneIdentifier == "Asia/Tokyo")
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
            precipitation: StylingPrecipitation(probabilityPercent: 90, isRaining: true),
            fieldEvidence: weatherEvidence(["precipitation"])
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
            season: StylingSeasonContext(
                season: .winter,
                hemisphere: .northern,
                evidence: StylingSceneFieldEvidence(
                    source: .userSelected,
                    confidence: 1,
                    sourceName: "user-season-selection"
                )
            )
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

    @Test func freshSeasonEvidenceAddsConfidenceWeightedSoftSeasonGuidance() async throws {
        let garment = StylingGarment(
            id: "seasonal-summer-shirt",
            name: "夏季上衣",
            role: .top,
            seasonTags: ["夏季"]
        )
        let candidate = StylingCandidate(
            id: "season-evidence-look",
            garmentIDs: [garment.id],
            styleDirection: "日常"
        )
        let evaluator = StylingRuleEvaluator()

        func score(confidence: Double) async throws -> Double {
            let environment = StylingSceneEnvironment(
                occasion: StylingOccasionContext(name: "季节评价测试"),
                season: StylingSeasonContext(
                    season: .winter,
                    evidence: StylingSceneFieldEvidence(
                        source: .weatherAPI,
                        confidence: confidence,
                        sourceName: "season-service"
                    )
                )
            )
            let result = try await evaluator.evaluate(
                candidate,
                garments: [garment],
                preferences: StylingPreferenceProfile(),
                body: nil,
                request: StylingSceneEnvironmentAdapter.applying(environment, to: StylingRequest())
            )
            #expect(result.findings.allSatisfy { $0.severity != .hard })
            return result.dimensionScores.first {
                $0.dimension == StylingScoreDimension.lifestyleFit
            }?.score ?? 0
        }

        let lowConfidenceScore = try await score(confidence: 0.25)
        let highConfidenceScore = try await score(confidence: 1)
        #expect(lowConfidenceScore > highConfidenceScore)
        #expect(lowConfidenceScore - highConfidenceScore == 2.25)
    }

    @Test func measuredTemperatureOverridesConflictingSeasonLabel() async throws {
        let garment = StylingGarment(
            id: "warm-weather-shirt",
            name: "夏季上衣",
            role: .top,
            seasonTags: ["夏季"]
        )
        let candidate = StylingCandidate(
            id: "season-temperature-priority",
            garmentIDs: [garment.id],
            styleDirection: "日常"
        )
        let season = StylingSeasonContext(
            season: .winter,
            evidence: StylingSceneFieldEvidence(source: .userSelected, confidence: 1)
        )
        let withoutTemperature = StylingSceneEnvironment(
            occasion: StylingOccasionContext(name: "季节温度优先级测试"),
            season: season
        )
        let withTemperature = StylingSceneEnvironment(
            occasion: StylingOccasionContext(name: "季节温度优先级测试"),
            weather: StylingSceneWeather(
                temperatureRange: StylingTemperatureRange(minimumCelsius: 22, maximumCelsius: 28),
                fieldEvidence: weatherEvidence(["temperatureRange"])
            ),
            season: season
        )
        let evaluator = StylingRuleEvaluator()

        func score(_ environment: StylingSceneEnvironment) async throws -> Double {
            let result = try await evaluator.evaluate(
                candidate,
                garments: [garment],
                preferences: StylingPreferenceProfile(),
                body: nil,
                request: StylingSceneEnvironmentAdapter.applying(environment, to: StylingRequest())
            )
            #expect(result.findings.allSatisfy { $0.severity != .hard })
            return result.dimensionScores.first {
                $0.dimension == StylingScoreDimension.lifestyleFit
            }?.score ?? 0
        }

        let seasonalOnly = try await score(withoutTemperature)
        let measuredTemperature = try await score(withTemperature)
        #expect(measuredTemperature > seasonalOnly)
        #expect(measuredTemperature - seasonalOnly == 3)
    }

    @Test func missingOrExpiredSeasonEvidenceDoesNotCreateCurrentSeasonRules() async throws {
        let garment = StylingGarment(
            id: "unknown-season-shirt",
            name: "夏季上衣",
            role: .top,
            seasonTags: ["夏季"]
        )
        let candidate = StylingCandidate(
            id: "unknown-season-evidence",
            garmentIDs: [garment.id],
            styleDirection: "日常"
        )
        let now = Date()
        let expiredEvidence = StylingSceneFieldEvidence(
            source: .weatherAPI,
            confidence: 1,
            validUntil: now.addingTimeInterval(-60)
        )
        let evaluator = StylingRuleEvaluator()

        func score(_ season: StylingSeasonContext) async throws -> Double {
            let result = try await evaluator.evaluate(
                candidate,
                garments: [garment],
                preferences: StylingPreferenceProfile(),
                body: nil,
                request: StylingSceneEnvironmentAdapter.applying(
                    StylingSceneEnvironment(
                        occasion: StylingOccasionContext(name: "季节证据有效性测试"),
                        season: season
                    ),
                    to: StylingRequest()
                )
            )
            #expect(result.findings.allSatisfy { $0.severity != .hard })
            return result.dimensionScores.first {
                $0.dimension == StylingScoreDimension.lifestyleFit
            }?.score ?? 0
        }

        let noEvidence = try await score(StylingSeasonContext(season: .winter))
        let expired = try await score(StylingSeasonContext(season: .winter, evidence: expiredEvidence))
        let unknown = try await score(StylingSeasonContext())
        #expect(noEvidence == expired)
        #expect(expired == unknown)
    }

    @Test func freeTextSeasonAndWeatherDescriptionsDoNotInventRules() async throws {
        let garment = StylingGarment(
            id: "free-text-season-shirt",
            name: "日常上衣",
            role: .top,
            seasonTags: ["夏季"]
        )
        let candidate = StylingCandidate(
            id: "free-text-season",
            garmentIDs: [garment.id],
            styleDirection: "日常"
        )
        let baseline = StylingSceneEnvironment(
            occasion: StylingOccasionContext(name: "基线测试")
        )
        let descriptiveOnly = StylingSceneEnvironment(
            occasion: StylingOccasionContext(
                name: "冬季暴雪户外仪式",
                dressCode: "必须穿羽绒服"
            ),
            venue: StylingVenueContext(
                name: "极寒露天场地",
                venueType: "暴雪严寒"
            )
        )
        let evaluator = StylingRuleEvaluator()

        func score(_ environment: StylingSceneEnvironment) async throws -> Double {
            let result = try await evaluator.evaluate(
                candidate,
                garments: [garment],
                preferences: StylingPreferenceProfile(),
                body: nil,
                request: StylingSceneEnvironmentAdapter.applying(environment, to: StylingRequest())
            )
            return result.dimensionScores.first {
                $0.dimension == StylingScoreDimension.lifestyleFit
            }?.score ?? 0
        }

        let baselineScore = try await score(baseline)
        let descriptiveScore = try await score(descriptiveOnly)
        #expect(descriptiveScore == baselineScore)
    }

    @Test func outdoorActivityActivatesHighWindAdvisoryWithoutHardeningIt() async throws {
        let garment = StylingGarment(id: "light-coat", name: "轻薄外套", role: .outerwear)
        let candidate = StylingCandidate(id: "wind-look", garmentIDs: ["light-coat"], styleDirection: "户外")
        let environment = StylingSceneEnvironment(
            occasion: StylingOccasionContext(name: "户外活动"),
            venue: StylingVenueContext(venueType: "室内集合点", indoorOutdoor: .indoor),
            weather: StylingSceneWeather(
                wind: StylingWind(speedKPH: 42, gustKPH: 55),
                fieldEvidence: weatherEvidence(["wind"])
            ),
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

    @Test func precipitationAmountChangesOutdoorRainComfortEvaluation() async throws {
        let garment = StylingGarment(
            id: "white-bottom",
            name: "白色长裤",
            role: .bottom,
            colorFamily: "白"
        )
        let candidate = StylingCandidate(
            id: "rain-amount",
            garmentIDs: ["white-bottom"],
            styleDirection: "日常"
        )
        func request(amount: Double) -> StylingRequest {
            StylingSceneEnvironmentAdapter.applying(
                StylingSceneEnvironment(
                    occasion: StylingOccasionContext(name: "户外"),
                    venue: StylingVenueContext(indoorOutdoor: .outdoor),
                    weather: StylingSceneWeather(
                        precipitation: StylingPrecipitation(
                            probabilityPercent: 70,
                            amountMillimeters: amount
                        ),
                        fieldEvidence: weatherEvidence(["precipitation"])
                    )
                ),
                to: StylingRequest()
            )
        }
        let evaluator = StylingRuleEvaluator()
        let lightRain = try await evaluator.evaluate(
            candidate, garments: [garment], preferences: StylingPreferenceProfile(),
            body: nil, request: request(amount: 1)
        )
        let heavyRain = try await evaluator.evaluate(
            candidate, garments: [garment], preferences: StylingPreferenceProfile(),
            body: nil, request: request(amount: 20)
        )
        let lightScore = lightRain.dimensionScores.first { $0.dimension == StylingScoreDimension.lifestyleFit }?.score ?? 0
        let heavyScore = heavyRain.dimensionScores.first { $0.dimension == StylingScoreDimension.lifestyleFit }?.score ?? 0

        #expect(heavyScore < lightScore)
        #expect(heavyRain.dimensionScores.first { $0.dimension == StylingScoreDimension.lifestyleFit }?.explanation.contains("强降水") == true)
        #expect(heavyRain.findings.allSatisfy { $0.severity != StylingConstraintSeverity.hard })
    }

    @Test func humidityChangesComfortEvaluationForWarmHeavyLayers() async throws {
        let garment = StylingGarment(
            id: "heavy-coat",
            name: "厚实外套",
            role: .outerwear,
            thickness: "厚实",
            warmthLevel: 5
        )
        let candidate = StylingCandidate(
            id: "humidity",
            garmentIDs: ["heavy-coat"],
            styleDirection: "日常"
        )
        func request(humidity: Double) -> StylingRequest {
            StylingSceneEnvironmentAdapter.applying(
                StylingSceneEnvironment(
                    occasion: StylingOccasionContext(name: "日常"),
                    weather: StylingSceneWeather(
                        humidityPercent: humidity,
                        fieldEvidence: weatherEvidence(["humidityPercent"])
                    )
                ),
                to: StylingRequest()
            )
        }
        let evaluator = StylingRuleEvaluator()
        let dry = try await evaluator.evaluate(
            candidate, garments: [garment], preferences: StylingPreferenceProfile(),
            body: nil, request: request(humidity: 45)
        )
        let humid = try await evaluator.evaluate(
            candidate, garments: [garment], preferences: StylingPreferenceProfile(),
            body: nil, request: request(humidity: 90)
        )
        let dryScore = dry.dimensionScores.first { $0.dimension == StylingScoreDimension.lifestyleFit }?.score ?? 0
        let humidScore = humid.dimensionScores.first { $0.dimension == StylingScoreDimension.lifestyleFit }?.score ?? 0

        #expect(humidScore < dryScore)
        #expect(humid.dimensionScores.first { $0.dimension == StylingScoreDimension.lifestyleFit }?.explanation.contains("高湿环境") == true)
        #expect(humid.findings.allSatisfy { $0.severity != StylingConstraintSeverity.hard })
    }

    @Test func expiredFieldEvidenceIsIgnoredWithoutDiscardingOtherFreshWeatherFields() {
        let now = Date()
        let weather = StylingSceneWeather(
            humidityPercent: 95,
            precipitation: StylingPrecipitation(probabilityPercent: 80, amountMillimeters: 8),
            fieldEvidence: [
                "humidityPercent": StylingSceneFieldEvidence(
                    source: .weatherAPI,
                    confidence: 0.99,
                    validUntil: now.addingTimeInterval(-60)
                ),
                "precipitation": StylingSceneFieldEvidence(
                    source: .weatherAPI,
                    confidence: 0.8,
                    validUntil: now.addingTimeInterval(3600)
                )
            ]
        )
        let environment = StylingSceneEnvironment(
            occasion: StylingOccasionContext(name: "户外"),
            weather: weather
        )
        let mapped = StylingSceneEnvironmentAdapter.applying(environment, to: StylingRequest())

        #expect(!weather.isFieldFresh("humidityPercent", at: now))
        #expect(weather.isFieldFresh("precipitation", at: now))
        #expect(mapped.lifestyle.weather.humidityPercent == nil)
        #expect(mapped.lifestyle.weather.precipitationProbability == 80)
        #expect(mapped.sceneEnvironment?.weather?.freshFieldEvidence(at: now).keys.contains("humidityPercent") == false)
        #expect(mapped.sceneEnvironment?.weather?.freshFieldEvidence(at: now).keys.contains("precipitation") == true)
    }

    @Test func commuteModesProduceDistinctPracticalityEvaluations() async throws {
        let longBottom = StylingGarment(
            id: "long-bottom",
            name: "长裤",
            role: .bottom,
            length: "floor"
        )
        let tightShoes = StylingGarment(
            id: "tight-shoes",
            name: "偏紧鞋履",
            role: .shoes,
            fitObservation: .tooSmall
        )
        let candidate = StylingCandidate(
            id: "commute-look",
            garmentIDs: ["long-bottom", "tight-shoes"],
            styleDirection: "日常"
        )
        func request(_ mode: CommuteMode) -> StylingRequest {
            StylingSceneEnvironmentAdapter.applying(
                StylingSceneEnvironment(
                    occasion: StylingOccasionContext(name: "通勤"),
                    travel: StylingTravelContext(commuteMode: mode)
                ),
                to: StylingRequest()
            )
        }
        let evaluator = StylingRuleEvaluator()
        var scores: [CommuteMode: Double] = [:]
        for mode in [CommuteMode.walking, .publicTransit, .driving, .cycling] {
            let result = try await evaluator.evaluate(
                candidate,
                garments: [longBottom, tightShoes],
                preferences: StylingPreferenceProfile(),
                body: nil,
                request: request(mode)
            )
            scores[mode] = result.dimensionScores.first { $0.dimension == StylingScoreDimension.practicality }?.score ?? 0
            #expect(result.findings.allSatisfy { $0.severity != StylingConstraintSeverity.hard })
        }

        #expect(scores[.cycling, default: 0] < scores[.walking, default: 0])
        #expect(scores[.walking, default: 0] < scores[.publicTransit, default: 0])
        #expect(scores[.publicTransit, default: 0] < scores[.driving, default: 0])
        #expect(Set(scores.values).count == 4)
    }

    @Test func activityLevelsChangePracticalityForWalkingAndOutdoorMovement() async throws {
        let bottom = StylingGarment(
            id: "everyday-bottom",
            name: "日常长裤",
            role: .bottom
        )
        let shoes = StylingGarment(
            id: "tight-shoes",
            name: "偏紧鞋履",
            role: .shoes,
            fitObservation: .tooSmall
        )
        let candidate = StylingCandidate(
            id: "activity-look",
            garmentIDs: ["everyday-bottom", "tight-shoes"],
            styleDirection: "日常"
        )
        func request(_ level: ActivityLevel) -> StylingRequest {
            StylingSceneEnvironmentAdapter.applying(
                StylingSceneEnvironment(
                    occasion: StylingOccasionContext(name: "日常"),
                    travel: StylingTravelContext(activityLevel: level)
                ),
                to: StylingRequest()
            )
        }
        let evaluator = StylingRuleEvaluator()
        var scores: [ActivityLevel: Double] = [:]
        for level in [ActivityLevel.mostlySeated, .lightMovement, .extensiveWalking, .outdoorActivity] {
            let result = try await evaluator.evaluate(
                candidate,
                garments: [bottom, shoes],
                preferences: StylingPreferenceProfile(),
                body: nil,
                request: request(level)
            )
            scores[level] = result.dimensionScores.first { $0.dimension == StylingScoreDimension.practicality }?.score ?? 0
            #expect(result.findings.allSatisfy { $0.severity != StylingConstraintSeverity.hard })
        }

        #expect(scores[.mostlySeated, default: 0] > scores[.lightMovement, default: 0])
        #expect(scores[.lightMovement, default: 0] > scores[.outdoorActivity, default: 0])
        #expect(scores[.outdoorActivity, default: 0] > scores[.extensiveWalking, default: 0])
    }

    @Test func unknownCommuteAndActivityRemainNeutral() async throws {
        let garment = StylingGarment(id: "basic-shirt", name: "基础上衣", role: .top)
        let candidate = StylingCandidate(
            id: "unknown-travel",
            garmentIDs: ["basic-shirt"],
            styleDirection: "日常"
        )
        let environment = StylingSceneEnvironment(
            occasion: StylingOccasionContext(name: "日常"),
            travel: StylingTravelContext()
        )
        let result = try await StylingRuleEvaluator().evaluate(
            candidate,
            garments: [garment],
            preferences: StylingPreferenceProfile(),
            body: nil,
            request: StylingSceneEnvironmentAdapter.applying(environment, to: StylingRequest())
        )
        let practicality = result.dimensionScores.first { $0.dimension == StylingScoreDimension.practicality }

        #expect(practicality?.score == 88)
        #expect(practicality?.confidence == 0.35)
        #expect(practicality?.explanation.contains("没有发现明显") == true)
    }

    @Test func structuredVenueCategoriesResolveConservativeExposureDefaults() {
        let cases: [(StylingVenueCategory, StylingIndoorOutdoor)] = [
            (.office, .indoor),
            (.restaurant, .indoor),
            (.cafe, .indoor),
            (.shoppingMall, .indoor),
            (.home, .indoor),
            (.outdoorAttraction, .outdoor),
            (.transitHub, .mixed),
            (.school, .indoor),
            (.hotel, .indoor),
            (.eventSpace, .indoor),
            (.unknown, .unknown)
        ]

        for (category, expectedExposure) in cases {
            let venue = StylingVenueContext(
                name: "用户地点原始名称",
                venueType: "第三方原始地点标签",
                category: category
            )
            #expect(venue.resolvedIndoorOutdoor == expectedExposure)
            #expect(venue.name == "用户地点原始名称")
            #expect(venue.venueType == "第三方原始地点标签")
        }

        let explicitIndoor = StylingVenueContext(
            venueType: "户外景点",
            category: .outdoorAttraction,
            indoorOutdoor: .indoor
        )
        let explicitOutdoor = StylingVenueContext(
            venueType: "办公室",
            category: .office,
            indoorOutdoor: .outdoor
        )
        #expect(explicitIndoor.resolvedIndoorOutdoor == .indoor)
        #expect(explicitOutdoor.resolvedIndoorOutdoor == .outdoor)
    }

    @Test func structuredVenueCategoryChangesRainAdaptationButUnknownTextStaysNeutral() async throws {
        let garment = StylingGarment(
            id: "white-trousers", name: "白色长裤", role: .bottom, colorFamily: "白"
        )
        let candidate = StylingCandidate(
            id: "venue-rain-context", garmentIDs: [garment.id], styleDirection: "日常"
        )
        let weather = StylingSceneWeather(
            precipitation: StylingPrecipitation(
                probabilityPercent: 90, amountMillimeters: 8, isRaining: true
            ),
            fieldEvidence: weatherEvidence(["precipitation"])
        )
        func environment(
            category: StylingVenueCategory?,
            venueType: String?,
            indoorOutdoor: StylingIndoorOutdoor = .unknown
        ) -> StylingSceneEnvironment {
            StylingSceneEnvironment(
                occasion: StylingOccasionContext(name: "日常"),
                venue: StylingVenueContext(
                    venueType: venueType,
                    category: category,
                    indoorOutdoor: indoorOutdoor
                ),
                weather: weather
            )
        }

        let evaluator = StylingRuleEvaluator()
        func score(_ scene: StylingSceneEnvironment) async throws -> Double {
            let result = try await evaluator.evaluate(
                candidate,
                garments: [garment],
                preferences: StylingPreferenceProfile(),
                body: nil,
                request: StylingSceneEnvironmentAdapter.applying(scene, to: StylingRequest())
            )
            #expect(result.findings.allSatisfy { $0.severity != StylingConstraintSeverity.hard })
            return result.dimensionScores.first {
                $0.dimension == StylingScoreDimension.lifestyleFit
            }?.score ?? 0
        }

        let officeScore = try await score(environment(category: .office, venueType: "办公室"))
        let outdoorScore = try await score(environment(category: .outdoorAttraction, venueType: "景区"))
        let unknownTextScore = try await score(environment(category: nil, venueType: "露天景点"))
        let explicitIndoorScore = try await score(environment(
            category: .outdoorAttraction,
            venueType: "露天景点",
            indoorOutdoor: .indoor
        ))

        #expect(officeScore > outdoorScore)
        #expect(unknownTextScore == officeScore)
        #expect(explicitIndoorScore == officeScore)
    }

    @Test func venueDisplayTextNeverInfersOccasionFormality() async throws {
        let garment = StylingGarment(
            id: "casual-shirt", name: "休闲上衣", role: .top, formality: 1
        )
        let candidate = StylingCandidate(
            id: "venue-text-formality", garmentIDs: [garment.id], styleDirection: "日常"
        )
        let evaluator = StylingRuleEvaluator()

        func occasionScore(venue: StylingVenueContext?) async throws -> Double? {
            let environment = StylingSceneEnvironment(
                occasion: StylingOccasionContext(name: "未指定场合"),
                venue: venue
            )
            let result = try await evaluator.evaluate(
                candidate,
                garments: [garment],
                preferences: StylingPreferenceProfile(),
                body: nil,
                request: StylingSceneEnvironmentAdapter.applying(environment, to: StylingRequest())
            )
            return result.dimensionScores.first {
                $0.dimension == StylingScoreDimension.occasionFit
            }?.score
        }

        let neutralScore = try await occasionScore(venue: nil)
        let freeTextVenueScore = try await occasionScore(venue: StylingVenueContext(
            name: "五星级黑领结宴会厅",
            venueType: "商务正装会议中心"
        ))
        #expect(neutralScore == 75)
        #expect(freeTextVenueScore == neutralScore)
    }

    @Test func structuredOccasionCategoriesMapToExpectedFormalitySignals() async throws {
        let garment = StylingGarment(
            id: "mid-formality-shirt",
            name: "中等正式度上衣",
            role: .top,
            formality: 3
        )
        let candidate = StylingCandidate(
            id: "structured-occasion",
            garmentIDs: ["mid-formality-shirt"],
            styleDirection: "简约"
        )
        let cases: [(StylingOccasionCategory, Double)] = [
            (.everyday, 66),
            (.date, 81),
            (.businessMeeting, 96),
            (.businessFormal, 81)
        ]
        let evaluator = StylingRuleEvaluator()

        for (category, expectedScore) in cases {
            let environment = StylingSceneEnvironment(
                occasion: StylingOccasionContext(name: "仅供展示", category: category)
            )
            let result = try await evaluator.evaluate(
                candidate,
                garments: [garment],
                preferences: StylingPreferenceProfile(),
                body: nil,
                request: StylingSceneEnvironmentAdapter.applying(environment, to: StylingRequest())
            )
            let score = result.dimensionScores.first { $0.dimension == StylingScoreDimension.occasionFit }?.score

            #expect(score == expectedScore)
            #expect(result.findings.allSatisfy { $0.severity != StylingConstraintSeverity.hard })
        }
    }

    @Test func explicitFormalityLevelOverridesCategoryDefault() async throws {
        let garment = StylingGarment(
            id: "formal-shirt",
            name: "正式衬衫",
            role: .top,
            formality: 4
        )
        let candidate = StylingCandidate(
            id: "formality-override",
            garmentIDs: ["formal-shirt"],
            styleDirection: "商务"
        )
        let environment = StylingSceneEnvironment(
            occasion: StylingOccasionContext(
                name: "日常展示名称",
                category: .everyday,
                formalityLevel: .formal
            )
        )
        let result = try await StylingRuleEvaluator().evaluate(
            candidate,
            garments: [garment],
            preferences: StylingPreferenceProfile(),
            body: nil,
            request: StylingSceneEnvironmentAdapter.applying(environment, to: StylingRequest())
        )
        let score = result.dimensionScores.first { $0.dimension == StylingScoreDimension.occasionFit }?.score

        #expect(score == 96)
        #expect(result.findings.allSatisfy { $0.severity != StylingConstraintSeverity.hard })
    }

    @Test func unknownOccasionDoesNotInferFormalityFromDisplayText() async throws {
        let garment = StylingGarment(
            id: "casual-shirt",
            name: "休闲上衣",
            role: .top,
            formality: 1
        )
        let candidate = StylingCandidate(
            id: "unknown-occasion",
            garmentIDs: ["casual-shirt"],
            styleDirection: "日常"
        )
        let environment = StylingSceneEnvironment(
            occasion: StylingOccasionContext(name: "商务正装")
        )
        let result = try await StylingRuleEvaluator().evaluate(
            candidate,
            garments: [garment],
            preferences: StylingPreferenceProfile(),
            body: nil,
            request: StylingSceneEnvironmentAdapter.applying(environment, to: StylingRequest())
        )
        let occasionScore = result.dimensionScores.first { $0.dimension == StylingScoreDimension.occasionFit }

        #expect(environment.occasion.resolvedCategory == .unknown)
        #expect(environment.occasion.resolvedFormalityTarget == nil)
        #expect(occasionScore?.score == 75)
        #expect(occasionScore?.confidence == 0.25)
        #expect(occasionScore?.explanation.contains("不根据自由文本推断") == true)
        #expect(result.findings.allSatisfy { $0.severity != StylingConstraintSeverity.hard })
    }

    @Test func structuredAttireIntensityChangesOccasionFormalityEvaluation() async throws {
        let garment = StylingGarment(
            id: "occasion-intensity-shirt",
            name: "中等正式度上衣",
            role: .top,
            formality: 3
        )
        let candidate = StylingCandidate(
            id: "occasion-intensity",
            garmentIDs: [garment.id],
            styleDirection: "简约"
        )
        let evaluator = StylingRuleEvaluator()

        func score(_ intensity: StylingAttireIntensity) async throws -> Double {
            let environment = StylingSceneEnvironment(
                occasion: StylingOccasionContext(
                    name: "仅供展示",
                    category: .unknown,
                    attireIntensity: intensity
                )
            )
            let result = try await evaluator.evaluate(
                candidate,
                garments: [garment],
                preferences: StylingPreferenceProfile(),
                body: nil,
                request: StylingSceneEnvironmentAdapter.applying(environment, to: StylingRequest())
            )
            #expect(result.findings.allSatisfy { $0.severity != StylingConstraintSeverity.hard })
            return result.dimensionScores.first {
                $0.dimension == StylingScoreDimension.occasionFit
            }?.score ?? 0
        }

        let relaxedScore = try await score(.relaxed)
        let professionalScore = try await score(.professional)
        #expect(professionalScore > relaxedScore)
        #expect(relaxedScore == 66)
        #expect(professionalScore == 81)
    }

    @Test func structuredOccasionRequirementsAffectSoftScoreWithoutHardRejection() async throws {
        let top = StylingGarment(
            id: "occasion-top",
            name: "上衣",
            role: .top,
            formality: 3
        )
        let outerwear = StylingGarment(
            id: "occasion-outerwear",
            name: "外套",
            role: .outerwear,
            formality: 3
        )
        let shoes = StylingGarment(
            id: "occasion-shoes",
            name: "正式鞋履",
            role: .shoes,
            formality: 3
        )
        let evaluator = StylingRuleEvaluator()
        let requirements: [StylingOccasionRequirement] = [.polishedFootwear, .layering]

        func score(_ garments: [StylingGarment], id: String) async throws -> Double {
            let candidate = StylingCandidate(
                id: id,
                garmentIDs: garments.map(\.id),
                styleDirection: "商务"
            )
            let environment = StylingSceneEnvironment(
                occasion: StylingOccasionContext(
                    name: "展示名称",
                    category: .businessMeeting,
                    requirements: requirements
                )
            )
            let result = try await evaluator.evaluate(
                candidate,
                garments: garments,
                preferences: StylingPreferenceProfile(),
                body: nil,
                request: StylingSceneEnvironmentAdapter.applying(environment, to: StylingRequest())
            )
            #expect(result.findings.allSatisfy { $0.severity != StylingConstraintSeverity.hard })
            return result.dimensionScores.first {
                $0.dimension == StylingScoreDimension.occasionFit
            }?.score ?? 0
        }

        let incompleteScore = try await score([top], id: "occasion-requirements-incomplete")
        let completeScore = try await score([top, outerwear, shoes], id: "occasion-requirements-complete")
        #expect(completeScore > incompleteScore)
        #expect(completeScore - incompleteScore == 12)
    }

    @Test func unknownAttireIntensityAndFreeTextDoNotInventOccasionRequirements() {
        let occasion = StylingOccasionContext(
            name: "黑领结商务晚宴",
            attireIntensity: .unknown,
            dressCode: "必须穿礼服"
        )
        #expect(occasion.resolvedCategory == .unknown)
        #expect(occasion.resolvedFormalityTarget == nil)
        #expect(occasion.requirements == nil)
    }

    @Test func legacyExplicitNumericFormalityTargetRemainsSupported() async throws {
        let garment = StylingGarment(
            id: "legacy-formal-shirt",
            name: "衬衫",
            role: .top,
            formality: 4
        )
        let candidate = StylingCandidate(
            id: "legacy-formality",
            garmentIDs: ["legacy-formal-shirt"],
            styleDirection: "商务"
        )
        let environment = StylingSceneEnvironment(
            occasion: StylingOccasionContext(name: "旧版调用", formalityTarget: 4)
        )
        let result = try await StylingRuleEvaluator().evaluate(
            candidate,
            garments: [garment],
            preferences: StylingPreferenceProfile(),
            body: nil,
            request: StylingSceneEnvironmentAdapter.applying(environment, to: StylingRequest())
        )
        #expect(result.dimensionScores.first { $0.dimension == StylingScoreDimension.occasionFit }?.score == 96)
    }

    @Test func legacyRequestPayloadDecodesWithoutSceneEnvironment() throws {
        let data = Data(#"{"requestID":"legacy-scene-request"}"#.utf8)
        let decoded = try JSONDecoder().decode(StylingRequest.self, from: data)
        #expect(decoded.sceneEnvironment == nil)
        #expect(decoded.lifestyle.occasion == "日常")
    }

    @Test func outdoorExposureDurationDifferentiatesRainWindAndThermalComfort() async throws {
        let trousers = StylingGarment(
            id: "light-trousers", name: "浅色长裤", role: .bottom, colorFamily: "白"
        )
        let shoes = StylingGarment(
            id: "suede-shoes", name: "麂皮鞋", role: .shoes, fabric: "麂皮"
        )
        let outerwear = StylingGarment(
            id: "thin-outerwear", name: "轻薄外套", role: .outerwear,
            thickness: "薄", warmthLevel: 2, minimumComfortTemperature: 10
        )
        let garments = [trousers, shoes, outerwear]
        let candidate = StylingCandidate(
            id: "exposure-duration-look",
            garmentIDs: garments.map(\.id),
            styleDirection: "日常"
        )

        func request(minutes: Int) -> StylingRequest {
            let environment = StylingSceneEnvironment(
                occasion: StylingOccasionContext(name: "户外"),
                venue: StylingVenueContext(venueType: "户外步行", indoorOutdoor: .outdoor),
                weather: StylingSceneWeather(
                    temperatureRange: StylingTemperatureRange(minimumCelsius: 2, maximumCelsius: 8),
                    precipitation: StylingPrecipitation(
                        probabilityPercent: 90, amountMillimeters: 12, isRaining: true
                    ),
                    wind: StylingWind(speedKPH: 42, gustKPH: 52),
                    fieldEvidence: weatherEvidence(["temperatureRange", "precipitation", "wind"])
                ),
                travel: StylingTravelContext(
                    expectedOutdoorExposureMinutes: minutes,
                    evidence: [
                        "expectedOutdoorExposureMinutes": StylingSceneFieldEvidence(
                            source: .userSelected, confidence: 1
                        )
                    ]
                )
            )
            return StylingSceneEnvironmentAdapter.applying(environment, to: StylingRequest())
        }

        let evaluator = StylingRuleEvaluator()
        var scores: [Int: Double] = [:]
        var explanations: [Int: String] = [:]
        for minutes in [5, 30, 120] {
            let result = try await evaluator.evaluate(
                candidate,
                garments: garments,
                preferences: StylingPreferenceProfile(),
                body: nil,
                request: request(minutes: minutes)
            )
            let lifestyle = result.dimensionScores.first {
                $0.dimension == StylingScoreDimension.lifestyleFit
            }
            scores[minutes] = lifestyle?.score ?? 0
            explanations[minutes] = lifestyle?.explanation ?? ""
            #expect(result.findings.allSatisfy { $0.severity != StylingConstraintSeverity.hard })
        }

        #expect(scores[5, default: 0] > scores[30, default: 0])
        #expect(scores[30, default: 0] > scores[120, default: 0])
        #expect(explanations[120, default: ""].contains("麂皮鞋") || explanations[120, default: ""].contains("麂皮"))
        #expect(explanations[120, default: ""].contains("轻薄"))
        #expect(explanations[120, default: ""].contains("低温"))
    }

    @Test func expiredOutdoorExposureDurationDoesNotAmplifyWeatherEvaluation() async throws {
        let garment = StylingGarment(
            id: "white-trousers", name: "白色长裤", role: .bottom, colorFamily: "白"
        )
        let candidate = StylingCandidate(
            id: "expired-exposure",
            garmentIDs: [garment.id],
            styleDirection: "日常"
        )
        let weather = StylingSceneWeather(
            precipitation: StylingPrecipitation(
                probabilityPercent: 90, amountMillimeters: 12, isRaining: true
            ),
            fieldEvidence: weatherEvidence(["precipitation"])
        )
        let venue = StylingVenueContext(venueType: "户外步行", indoorOutdoor: .outdoor)
        let withoutDuration = StylingSceneEnvironment(
            occasion: StylingOccasionContext(name: "户外"),
            venue: venue,
            weather: weather
        )
        let expiredDuration = StylingSceneEnvironment(
            occasion: StylingOccasionContext(name: "户外"),
            venue: venue,
            weather: weather,
            travel: StylingTravelContext(
                expectedOutdoorExposureMinutes: 120,
                evidence: [
                    "expectedOutdoorExposureMinutes": StylingSceneFieldEvidence(
                        source: .userSelected,
                        confidence: 1,
                        validUntil: Date().addingTimeInterval(-60)
                    )
                ]
            )
        )
        let evaluator = StylingRuleEvaluator()
        let baseline = try await evaluator.evaluate(
            candidate,
            garments: [garment],
            preferences: StylingPreferenceProfile(),
            body: nil,
            request: StylingSceneEnvironmentAdapter.applying(withoutDuration, to: StylingRequest())
        )
        let expired = try await evaluator.evaluate(
            candidate,
            garments: [garment],
            preferences: StylingPreferenceProfile(),
            body: nil,
            request: StylingSceneEnvironmentAdapter.applying(expiredDuration, to: StylingRequest())
        )
        let baselineScore = baseline.dimensionScores.first {
            $0.dimension == StylingScoreDimension.lifestyleFit
        }?.score
        let expiredScore = expired.dimensionScores.first {
            $0.dimension == StylingScoreDimension.lifestyleFit
        }?.score

        #expect(expiredScore == baselineScore)
        #expect(expired.findings.allSatisfy { $0.severity != StylingConstraintSeverity.hard })
    }

    @Test func fieldConfidenceChangesCredibilityButNotSoftEvaluationScore() async throws {
        let coat = StylingGarment(
            id: "coat", name: "厚实外套", role: .outerwear, thickness: "厚实", warmthLevel: 5
        )
        let candidate = StylingCandidate(id: "confidence-look", garmentIDs: ["coat"], styleDirection: "日常")
        func request(confidence: Double) -> StylingRequest {
            StylingSceneEnvironmentAdapter.applying(
                StylingSceneEnvironment(
                    occasion: StylingOccasionContext(name: "日常"),
                    weather: StylingSceneWeather(
                        humidityPercent: 92,
                        fieldEvidence: weatherEvidence(["humidityPercent"], confidence: confidence)
                    )
                ),
                to: StylingRequest()
            )
        }
        let evaluator = StylingRuleEvaluator()
        let high = try await evaluator.evaluate(
            candidate, garments: [coat], preferences: StylingPreferenceProfile(),
            body: nil, request: request(confidence: 0.95)
        )
        let low = try await evaluator.evaluate(
            candidate, garments: [coat], preferences: StylingPreferenceProfile(),
            body: nil, request: request(confidence: 0.15)
        )
        let highScore = high.dimensionScores.first { $0.dimension == StylingScoreDimension.lifestyleFit }
        let lowScore = low.dimensionScores.first { $0.dimension == StylingScoreDimension.lifestyleFit }

        #expect(highScore?.score == lowScore?.score)
        #expect(highScore?.score == 84)
        #expect(highScore?.confidence == 0.95)
        #expect(lowScore?.confidence == 0.15)
        #expect(high.findings.allSatisfy { $0.severity != .hard })
        #expect(low.findings.allSatisfy { $0.severity != .hard })
    }

    @Test func structuredWeatherWithoutFieldEvidenceDoesNotAffectEvaluation() async throws {
        let coat = StylingGarment(
            id: "coat", name: "厚实外套", role: .outerwear, thickness: "厚实", warmthLevel: 5
        )
        let candidate = StylingCandidate(id: "missing-evidence", garmentIDs: ["coat"], styleDirection: "日常")
        let environment = StylingSceneEnvironment(
            occasion: StylingOccasionContext(name: "日常"),
            weather: StylingSceneWeather(humidityPercent: 96)
        )
        let result = try await StylingRuleEvaluator().evaluate(
            candidate, garments: [coat], preferences: StylingPreferenceProfile(),
            body: nil,
            request: StylingSceneEnvironmentAdapter.applying(environment, to: StylingRequest())
        )
        let lifestyle = result.dimensionScores.first { $0.dimension == StylingScoreDimension.lifestyleFit }

        #expect(lifestyle?.score == 88)
        #expect(lifestyle?.confidence == 0.25)
        #expect(lifestyle?.explanation.contains("高湿环境") == false)
    }

    @Test func userConfirmedWeatherFieldIsNotOverwrittenByLowConfidenceAI() {
        let confirmed = StylingSceneWeather(
            humidityPercent: 45,
            fieldEvidence: weatherEvidence(["humidityPercent"], confidence: 1, source: .userSelected)
        )
        let original = StylingSceneEnvironment(
            occasion: StylingOccasionContext(name: "用户确认", evidence: StylingSceneFieldEvidence(source: .userSelected, confidence: 1)),
            weather: confirmed
        )
        let incoming = StylingSceneEnvironment(
            occasion: StylingOccasionContext(name: "AI 估计", evidence: StylingSceneFieldEvidence(source: .aiEstimated, confidence: 0.2)),
            weather: StylingSceneWeather(
                humidityPercent: 98,
                fieldEvidence: weatherEvidence(["humidityPercent"], confidence: 0.2, source: .aiEstimated)
            )
        )
        let mapped = StylingSceneEnvironmentAdapter.applying(
            incoming,
            to: StylingRequest(sceneEnvironment: original)
        )

        #expect(mapped.sceneEnvironment?.occasion.name == "用户确认")
        #expect(mapped.sceneEnvironment?.weather?.humidityPercent == 45)
        #expect(mapped.sceneEnvironment?.weather?.fieldEvidence["humidityPercent"]?.source == .userSelected)
        #expect(mapped.lifestyle.weather.humidityPercent == 45)
    }

    @Test func lowConfidenceWeatherCannotOverrideAnExplicitHardBoundary() async throws {
        let garment = StylingGarment(id: "forbidden", name: "白色长裤", role: .bottom, colorFamily: "白")
        let candidate = StylingCandidate(id: "hard-boundary", garmentIDs: ["forbidden"], styleDirection: "日常")
        let environment = StylingSceneEnvironment(
            occasion: StylingOccasionContext(name: "户外"),
            weather: StylingSceneWeather(
                precipitation: StylingPrecipitation(probabilityPercent: 95, amountMillimeters: 20),
                fieldEvidence: weatherEvidence(["precipitation"], confidence: 0.05, source: .aiEstimated)
            )
        )
        let result = try await StylingRuleEvaluator().evaluate(
            candidate,
            garments: [garment],
            preferences: StylingPreferenceProfile(explicitlyAvoidedGarmentIDs: ["forbidden"]),
            body: nil,
            request: StylingSceneEnvironmentAdapter.applying(environment, to: StylingRequest())
        )

        #expect(result.findings.contains { $0.severity == .hard && $0.code == "explicitly_excluded" })
        #expect(result.weightedScore == 0)
        #expect(result.hasHardViolation)
    }

    @Test func unconfirmedColorMaterialAndFormalityFactsDoNotDriveScores() async throws {
        let top = StylingGarment(
            id: "gate-top", name: "上衣", role: .top, colorHex: "#FF0000", fabric: "挺括", formality: 1,
            fieldEvidence: [
                "color": StylingAttributeEvidence(attribute: "color", source: "ai", confirmationState: "ai_unconfirmed", confidence: 0, originalItemID: "gate-top"),
                "fabric": StylingAttributeEvidence(attribute: "fabric", source: "ai", confirmationState: "ai_unconfirmed", confidence: 0, originalItemID: "gate-top"),
                "formality": StylingAttributeEvidence(attribute: "formality", source: "ai", confirmationState: "ai_unconfirmed", confidence: 0, originalItemID: "gate-top")
            ]
        )
        let bottom = StylingGarment(
            id: "gate-bottom", name: "下装", role: .bottom, colorHex: "#FF6600", materialFeel: "柔软", formality: 1,
            fieldConfidence: ["colorName": 0, "materialFeel": 0, "formality": 0]
        )
        let neutral = [
            StylingGarment(id: top.id, name: top.name, role: .top),
            StylingGarment(id: bottom.id, name: bottom.name, role: .bottom)
        ]
        let candidate = StylingCandidate(id: "gate-look", garmentIDs: [top.id, bottom.id], styleDirection: "日常")
        let evaluator = StylingRuleEvaluator()
        let scene = StylingSceneEnvironment(occasion: StylingOccasionContext(name: "商务", formalityTarget: 4))
        func scores(_ garments: [StylingGarment]) async throws -> [StylingScoreDimension: Double] {
            let result = try await evaluator.evaluate(
                candidate, garments: garments, preferences: StylingPreferenceProfile(), body: nil,
                request: StylingSceneEnvironmentAdapter.applying(scene, to: StylingRequest())
            )
            return Dictionary(uniqueKeysWithValues: result.dimensionScores.map { ($0.dimension, $0.score) })
        }
        let uncertain = try await scores([top, bottom])
        let unknown = try await scores(neutral)
        #expect(uncertain[.visualHarmony] == unknown[.visualHarmony])
        #expect(uncertain[.materialHarmony] == unknown[.materialHarmony])
        #expect(uncertain[.occasionFit] == unknown[.occasionFit])
        let legacy = [
            StylingGarment(id: top.id, name: top.name, role: .top, colorHex: "#FF0000", fabric: "挺括", formality: 1),
            StylingGarment(id: bottom.id, name: bottom.name, role: .bottom, colorHex: "#FF6600", materialFeel: "柔软", formality: 1)
        ]
        let legacyScores = try await scores(legacy)
        #expect(legacyScores[.visualHarmony] != unknown[.visualHarmony])
        #expect(legacyScores[.materialHarmony] != unknown[.materialHarmony])
        #expect(legacyScores[.occasionFit] != unknown[.occasionFit])
    }

    @Test func unconfirmedFormalityDoesNotSatisfyPolishedFootwearRequirement() async throws {
        let top = StylingGarment(id: "known-formal-top", name: "衬衫", role: .top, formality: 4)
        let uncertainShoes = StylingGarment(
            id: "uncertain-formal-shoes", name: "鞋", role: .shoes, formality: 4,
            fieldEvidence: [
                "formality": StylingAttributeEvidence(
                    attribute: "formality", source: "ai", confirmationState: "ai_unconfirmed",
                    confidence: 0, originalItemID: "uncertain-formal-shoes"
                )
            ]
        )
        let unknownShoes = StylingGarment(id: uncertainShoes.id, name: uncertainShoes.name, role: .shoes)
        let confirmedShoes = StylingGarment(id: uncertainShoes.id, name: uncertainShoes.name, role: .shoes, formality: 4)
        let candidate = StylingCandidate(
            id: "polished-shoe-gate", garmentIDs: [top.id, uncertainShoes.id], styleDirection: "商务"
        )
        let evaluator = StylingRuleEvaluator()
        func score(_ shoes: StylingGarment) async throws -> Double {
            let scene = StylingSceneEnvironment(
                occasion: StylingOccasionContext(name: "商务", requirements: [.polishedFootwear], formalityTarget: 4)
            )
            let result = try await evaluator.evaluate(
                candidate, garments: [top, shoes], preferences: StylingPreferenceProfile(), body: nil,
                request: StylingSceneEnvironmentAdapter.applying(scene, to: StylingRequest())
            )
            return result.dimensionScores.first { $0.dimension == .occasionFit }?.score ?? 0
        }
        let uncertainScore = try await score(uncertainShoes)
        let unknownScore = try await score(unknownShoes)
        let confirmedScore = try await score(confirmedShoes)
        #expect(uncertainScore == unknownScore)
        #expect(confirmedScore > uncertainScore)
    }

    @Test func unconfirmedProportionFactsAndInvalidRatiosDoNotChangeProportionScore() async throws {
        let top = StylingGarment(
            id: "ratio-top", name: "上衣", role: .top, fit: "slim", length: "short", materialFeel: "drape", structure: "soft",
            fieldConfidence: ["structure": 0, "materialFeel": 0],
            fieldEvidence: [
                "length": StylingAttributeEvidence(attribute: "length", source: "ai", confirmationState: "ai_unconfirmed", confidence: 0, originalItemID: "ratio-top"),
                "fit": StylingAttributeEvidence(attribute: "fit", source: "ai", confirmationState: "ai_unconfirmed", confidence: 0, originalItemID: "ratio-top")
            ]
        )
        let bottom = StylingGarment(
            id: "ratio-bottom", name: "下装", role: .bottom, silhouette: "wide", fit: "loose", waistRise: "high",
            fieldConfidence: ["silhouette": 0, "fit": 0],
            fieldEvidence: [
                "waistRise": StylingAttributeEvidence(attribute: "waistRise", source: "ai", confirmationState: "ai_unconfirmed", confidence: 0, originalItemID: "ratio-bottom")
            ]
        )
        let candidate = StylingCandidate(id: "ratio-gate", garmentIDs: [top.id, bottom.id], styleDirection: "日常")
        let evaluator = StylingRuleEvaluator()
        func score(_ garments: [StylingGarment], _ body: BodyProportionProfile) async throws -> Double {
            let result = try await evaluator.evaluate(
                candidate, garments: garments, preferences: StylingPreferenceProfile(), body: body, request: StylingRequest()
            )
            return result.dimensionScores.first { $0.dimension == .proportion }?.score ?? 0
        }
        let noFacts = [
            StylingGarment(id: top.id, name: top.name, role: .top),
            StylingGarment(id: bottom.id, name: bottom.name, role: .bottom)
        ]
        let validBody = BodyProportionProfile(torsoToLegs: 0.8, shoulderToHip: 1.1, confidence: 0.9)
        let uncertainScore = try await score([top, bottom], validBody)
        let noFactScore = try await score(noFacts, validBody)
        #expect(uncertainScore == noFactScore)
        let invalidBody = BodyProportionProfile(torsoToLegs: .nan, shoulderToHip: 2.0, confidence: 0.9)
        let noRatioBody = BodyProportionProfile(confidence: 0.9)
        let invalidScore = try await score(noFacts, invalidBody)
        let noRatioScore = try await score(noFacts, noRatioBody)
        #expect(invalidScore == noRatioScore)
    }

    @Test func unconfirmedPracticalityFactsAreIgnoredButFitObservationRemains() async throws {
        let uncertain = StylingGarment(
            id: "practical-bottom", name: "长裤", role: .bottom, fit: "tight", fitObservation: .unknown,
            length: "floor",
            fieldConfidence: ["fit": 0],
            fieldEvidence: [
                "length": StylingAttributeEvidence(attribute: "length", source: "ai", confirmationState: "ai_unconfirmed", confidence: 0, originalItemID: "practical-bottom")
            ]
        )
        let neutral = StylingGarment(id: uncertain.id, name: uncertain.name, role: .bottom)
        let observed = StylingGarment(
            id: uncertain.id, name: uncertain.name, role: .bottom, fit: "tight", fitObservation: .tooSmall,
            length: "floor", fieldConfidence: ["fit": 0], fieldEvidence: uncertain.fieldEvidence
        )
        let candidate = StylingCandidate(id: "practical-gate", garmentIDs: [uncertain.id], styleDirection: "日常")
        let evaluator = StylingRuleEvaluator()
        func score(_ garment: StylingGarment) async throws -> Double {
            let request = StylingRequest(lifestyle: StylingLifestyleContext(
                occasion: "驾车", commuteMode: .driving, activityLevel: .lightMovement
            ))
            let result = try await evaluator.evaluate(
                candidate, garments: [garment], preferences: StylingPreferenceProfile(), body: nil, request: request
            )
            return result.dimensionScores.first { $0.dimension == .practicality }?.score ?? 0
        }
        let uncertainScore = try await score(uncertain)
        let neutralScore = try await score(neutral)
        let observedScore = try await score(observed)
        #expect(uncertainScore == neutralScore)
        #expect(observedScore < neutralScore)
    }

    @Test func unconfirmedWeatherFactsDoNotChangeWeatherScoreAndLegacyFactsRemainActive() async throws {
        let bottom = StylingGarment(
            id: "weather-bottom", name: "白色长裤", role: .bottom, colorFamily: "白", fieldConfidence: ["colorName": 0]
        )
        let shoes = StylingGarment(
            id: "weather-shoes", name: "麂皮鞋", role: .shoes, styleCues: ["麂皮"], fabric: "麂皮", legacyTags: ["麂皮"],
            fieldConfidence: ["tags": 0, "style": 0],
            fieldEvidence: [
                "fabric": StylingAttributeEvidence(attribute: "fabric", source: "ai", confirmationState: "ai_unconfirmed", confidence: 0, originalItemID: "weather-shoes")
            ]
        )
        let outer = StylingGarment(
            id: "weather-outer", name: "厚外套", role: .outerwear,
            thickness: "厚", warmthLevel: 5, minimumComfortTemperature: 15, maximumComfortTemperature: 10, seasonTags: ["winter"],
            fieldConfidence: ["maxTemp": 0, "thickness": 0, "seasons": 0],
            fieldEvidence: [
                "minTemp": StylingAttributeEvidence(attribute: "minTemp", source: "ai", confirmationState: "ai_unconfirmed", confidence: 0, originalItemID: "weather-outer"),
                "warmth": StylingAttributeEvidence(attribute: "warmth", source: "ai", confirmationState: "ai_unconfirmed", confidence: 0, originalItemID: "weather-outer")
            ]
        )
        let all = [bottom, shoes, outer]
        let neutral = [
            StylingGarment(id: bottom.id, name: bottom.name, role: .bottom),
            StylingGarment(id: shoes.id, name: shoes.name, role: .shoes),
            StylingGarment(id: outer.id, name: outer.name, role: .outerwear)
        ]
        let legacy = [
            StylingGarment(id: bottom.id, name: bottom.name, role: .bottom, colorFamily: "白"),
            StylingGarment(id: shoes.id, name: shoes.name, role: .shoes, styleCues: ["麂皮"], fabric: "麂皮", legacyTags: ["麂皮"]),
            StylingGarment(id: outer.id, name: outer.name, role: .outerwear,
                thickness: "厚", warmthLevel: 5, minimumComfortTemperature: 15, maximumComfortTemperature: 10, seasonTags: ["winter"])
        ]
        let candidate = StylingCandidate(id: "weather-gate", garmentIDs: all.map(\.id), styleDirection: "日常")
        let environment = StylingSceneEnvironment(
            occasion: StylingOccasionContext(name: "户外"),
            venue: StylingVenueContext(indoorOutdoor: .outdoor),
            weather: StylingSceneWeather(
                temperatureRange: StylingTemperatureRange(minimumCelsius: 2, maximumCelsius: 25),
                humidityPercent: 90,
                precipitation: StylingPrecipitation(probabilityPercent: 90, amountMillimeters: 12, isRaining: true),
                wind: StylingWind(speedKPH: 42, gustKPH: 52),
                fieldEvidence: weatherEvidence(["temperatureRange", "humidityPercent", "precipitation", "wind"])
            ),
            season: StylingSeasonContext(season: .summer, evidence: StylingSceneFieldEvidence(source: .systemDerived, confidence: 0.9))
        )
        let request = StylingSceneEnvironmentAdapter.applying(environment, to: StylingRequest())
        let evaluator = StylingRuleEvaluator()
        func score(_ garments: [StylingGarment]) async throws -> Double {
            let result = try await evaluator.evaluate(
                candidate, garments: garments, preferences: StylingPreferenceProfile(), body: nil, request: request
            )
            return result.dimensionScores.first { $0.dimension == .lifestyleFit }?.score ?? 0
        }
        let uncertainScore = try await score(all)
        let neutralScore = try await score(neutral)
        let legacyScore = try await score(legacy)
        #expect(uncertainScore == neutralScore)
        #expect(legacyScore < neutralScore)
    }

    @Test func sceneEvidenceMemberInitializerRejectsNonFiniteConfidence() {
        for invalid in [Double.infinity, -Double.infinity, Double.nan] {
            let evidence = StylingSceneFieldEvidence(source: .weatherAPI, confidence: invalid)
            #expect(evidence.confidence == 0)
        }

        let finite = [-0.5, 0.4, 1.5].map {
            StylingSceneFieldEvidence(source: .weatherAPI, confidence: $0).confidence
        }
        #expect(finite == [0, 0.4, 1])
    }

    @Test func weatherMemberInitializersRejectNonFiniteValuesAndPreserveFiniteClamping() {
        let invalidValues = [Double.infinity, -Double.infinity, Double.nan]
        for invalid in invalidValues {
            let precipitation = StylingPrecipitation(
                probabilityPercent: invalid, amountMillimeters: invalid
            )
            #expect(precipitation.probabilityPercent == nil)
            #expect(precipitation.amountMillimeters == nil)

            let wind = StylingWind(speedKPH: invalid, gustKPH: invalid)
            #expect(wind.speedKPH == nil)
            #expect(wind.gustKPH == nil)

            let weather = StylingSceneWeather(humidityPercent: invalid)
            #expect(weather.humidityPercent == nil)
        }

        let precipitation = StylingPrecipitation(probabilityPercent: 140, amountMillimeters: -3)
        #expect(precipitation.probabilityPercent == 100)
        #expect(precipitation.amountMillimeters == 0)
        let negativePrecipitation = StylingPrecipitation(probabilityPercent: -12, amountMillimeters: 2)
        #expect(negativePrecipitation.probabilityPercent == 0)
        #expect(negativePrecipitation.amountMillimeters == 2)

        let wind = StylingWind(speedKPH: -8, gustKPH: 42)
        #expect(wind.speedKPH == 0)
        #expect(wind.gustKPH == 42)
        let negativeGust = StylingWind(speedKPH: 12, gustKPH: -2)
        #expect(negativeGust.speedKPH == 12)
        #expect(negativeGust.gustKPH == 0)

        let weather = StylingSceneWeather(humidityPercent: 125)
        #expect(weather.humidityPercent == 100)
        let negativeHumidity = StylingSceneWeather(humidityPercent: -5)
        #expect(negativeHumidity.humidityPercent == 0)
    }


    @Test func occasionContextCodableDecodesLegacyDefaultsAndPreservesStructuredFields() throws {
        let decoder = JSONDecoder()
        let legacy = Data(#"{"name":"旧版场合","formalityTarget":9}"#.utf8)
        let decodedLegacy = try decoder.decode(StylingOccasionContext.self, from: legacy)
        #expect(decodedLegacy.name == "旧版场合")
        #expect(decodedLegacy.formalityTarget == 5)
        #expect(decodedLegacy.resolvedFormalityTarget == 5)
        #expect(decodedLegacy.explicitRequirements.isEmpty)
        #expect(decodedLegacy.category == nil)
        #expect(decodedLegacy.formalityLevel == nil)
        #expect(decodedLegacy.attireIntensity == nil)
        #expect(decodedLegacy.requirements == nil)
        #expect(decodedLegacy.resolvedCategory == .unknown)

        let modern = Data(#"{"name":"结构化会议","category":"businessMeeting","formalityLevel":"formal","attireIntensity":"professional","requirements":["layering","polishedFootwear"],"activityType":"clientMeeting","formalityTarget":4,"dressCode":"business","explicitRequirements":["用户明确补充"],"evidence":{"source":"userSelected","confidence":1}}"#.utf8)
        let decodedModern = try decoder.decode(StylingOccasionContext.self, from: modern)
        #expect(decodedModern.category == .businessMeeting)
        #expect(decodedModern.formalityLevel == .formal)
        #expect(decodedModern.attireIntensity == .professional)
        #expect(decodedModern.requirements == [.layering, .polishedFootwear])
        #expect(decodedModern.activityType == "clientMeeting")
        #expect(decodedModern.formalityTarget == 4)
        #expect(decodedModern.dressCode == "business")
        #expect(decodedModern.explicitRequirements == ["用户明确补充"])
        #expect(decodedModern.evidence?.source == .userSelected)

        let olderOptionalFieldsMissing = Data(#"{"name":"仅有名称","explicitRequirements":[]}"#.utf8)
        let decodedOptionalMissing = try decoder.decode(StylingOccasionContext.self, from: olderOptionalFieldsMissing)
        #expect(decodedOptionalMissing.name == "仅有名称")
        #expect(decodedOptionalMissing.resolvedCategory == .unknown)
        #expect(decodedOptionalMissing.resolvedFormalityTarget == nil)

        let displayTextIsNotStructuredEvidence = Data(#"{"name":"黑领结商务晚宴","dressCode":"必须穿礼服","explicitRequirements":[]}"#.utf8)
        let displayOnly = try decoder.decode(StylingOccasionContext.self, from: displayTextIsNotStructuredEvidence)
        #expect(displayOnly.resolvedCategory == .unknown)
        #expect(displayOnly.resolvedFormalityTarget == nil)
    }


    @Test func nonFiniteWeatherMeasurementsMatchMissingFieldNeutralBaseline() async throws {
        let garment = StylingGarment(
            id: "c08-light-trousers", name: "浅色长裤", role: .bottom,
            colorFamily: "白", minimumComfortTemperature: 10, maximumComfortTemperature: 30
        )
        let candidate = StylingCandidate(
            id: "c08-rain-look", garmentIDs: [garment.id], styleDirection: "日常"
        )
        let baselineWeather = StylingSceneWeather()
        let baselineEnvironment = StylingSceneEnvironment(
            occasion: StylingOccasionContext(name: "户外"),
            venue: StylingVenueContext(category: .outdoorAttraction, indoorOutdoor: .outdoor),
            weather: baselineWeather
        )
        let baselineRequest = StylingSceneEnvironmentAdapter.applying(
            baselineEnvironment, to: StylingRequest()
        )
        let baseline = try await StylingRuleEvaluator().evaluate(
            candidate, garments: [garment], preferences: StylingPreferenceProfile(),
            body: nil, request: baselineRequest
        )

        for invalid in [Double.nan, Double.infinity, -Double.infinity] {
            let weather = StylingSceneWeather(
                humidityPercent: invalid,
                precipitation: StylingPrecipitation(
                    probabilityPercent: invalid, amountMillimeters: invalid
                ),
                wind: StylingWind(speedKPH: invalid, gustKPH: invalid),
                fieldEvidence: weatherEvidence(["humidityPercent", "precipitation", "wind"])
            )
            #expect(weather.humidityPercent == nil)
            #expect(weather.precipitation?.probabilityPercent == nil)
            #expect(weather.precipitation?.amountMillimeters == nil)
            #expect(weather.wind?.speedKPH == nil)
            #expect(weather.wind?.gustKPH == nil)

            let environment = StylingSceneEnvironment(
                occasion: StylingOccasionContext(name: "户外"),
                venue: StylingVenueContext(category: .outdoorAttraction, indoorOutdoor: .outdoor),
                weather: weather
            )
            let request = StylingSceneEnvironmentAdapter.applying(environment, to: StylingRequest())
            let result = try await StylingRuleEvaluator().evaluate(
                candidate, garments: [garment], preferences: StylingPreferenceProfile(),
                body: nil, request: request
            )
            #expect(result.dimensionScores.allSatisfy { $0.score.isFinite && $0.confidence.isFinite })
            #expect(result.dimensionScores == baseline.dimensionScores)
            #expect(result.findings == baseline.findings)
        }

        let validWeather = StylingSceneWeather(
            temperatureRange: StylingTemperatureRange(minimumCelsius: 16, maximumCelsius: 21),
            humidityPercent: 65,
            precipitation: StylingPrecipitation(probabilityPercent: 90, amountMillimeters: 8, isRaining: true),
            wind: StylingWind(speedKPH: 18, gustKPH: 24),
            fieldEvidence: weatherEvidence(["temperatureRange", "humidityPercent", "precipitation", "wind"])
        )
        #expect(validWeather.humidityPercent == 65)
        #expect(validWeather.precipitation?.amountMillimeters == 8)
        #expect(validWeather.wind?.speedKPH == 18)
        let validEnvironment = StylingSceneEnvironment(
            occasion: StylingOccasionContext(name: "户外"),
            venue: StylingVenueContext(category: .outdoorAttraction, indoorOutdoor: .outdoor),
            weather: validWeather
        )
        let validRequest = StylingSceneEnvironmentAdapter.applying(validEnvironment, to: StylingRequest())
        let validResult = try await StylingRuleEvaluator().evaluate(
            candidate, garments: [garment], preferences: StylingPreferenceProfile(),
            body: nil, request: validRequest
        )
        #expect(validResult.dimensionScores.allSatisfy { $0.score.isFinite })
        #expect(validResult.dimensionScores.first { $0.dimension == .lifestyleFit }?.score
            != baseline.dimensionScores.first { $0.dimension == .lifestyleFit }?.score)
    }


    @Test func fieldConfidenceAggregationIsStableAcrossKeyInsertionOrders() async throws {
        func makeGarment(_ id: String, reverse: Bool) -> StylingGarment {
            let pairs: [(String, Double)] = [
                ("color", 0.11), ("fit", 0.27), ("length", 0.43),
                ("material", 0.61), ("structure", 0.79)
            ]
            let ordered = reverse ? Array(pairs.reversed()) : pairs
            return StylingGarment(
                id: id, name: id, role: .top,
                fieldConfidence: Dictionary(uniqueKeysWithValues: ordered)
            )
        }
        let candidate = StylingCandidate(
            id: "confidence-order", garmentIDs: ["top-a", "top-b"], styleDirection: "日常"
        )
        let evaluator = StylingRuleEvaluator()
        let forward = try await evaluator.evaluate(
            candidate,
            garments: [makeGarment("top-a", reverse: false), makeGarment("top-b", reverse: false)],
            preferences: StylingPreferenceProfile(), body: nil, request: StylingRequest()
        )
        let reversed = try await evaluator.evaluate(
            candidate,
            garments: [makeGarment("top-a", reverse: true), makeGarment("top-b", reverse: true)],
            preferences: StylingPreferenceProfile(), body: nil, request: StylingRequest()
        )
        #expect(reversed.confidence == forward.confidence)
        #expect(reversed.dimensionScores == forward.dimensionScores)
        #expect(reversed.findings == forward.findings)
    }


    @Test func rankerFeedbackAndCandidateOrderAreStableAcrossWeightInsertionOrders() async throws {
        let dimensions: [(StylingScoreDimension, Double)] = [
            (.personalStyle, 0.11), (.visualHarmony, 0.19), (.materialHarmony, 0.07),
            (.proportion, 0.13), (.lifestyleFit, 0.17), (.occasionFit, 0.09),
            (.practicality, 0.08), (.wardrobeDiscovery, 0.06),
            (.simplicity, 0.05), (.diversity, 0.05)
        ]
        let rotated = Array(dimensions[3...]) + Array(dimensions[..<3])
        var shuffled = dimensions
        var seed: UInt64 = 0x5EED_CAFE
        for index in stride(from: shuffled.count - 1, through: 1, by: -1) {
            seed = seed &* 6_364_136_223_846_793_005 &+ 1
            let swapIndex = Int(seed % UInt64(index + 1))
            shuffled.swapAt(index, swapIndex)
        }
        let interleaved = dimensions.enumerated().sorted {
            ($0.offset.isMultiple(of: 2) ? 0 : 1, -$0.offset)
                < ($1.offset.isMultiple(of: 2) ? 0 : 1, -$1.offset)
        }.map(\.element)
        let orders = [dimensions, Array(dimensions.reversed()), rotated, shuffled, interleaved]
        let weightVariants = orders.map {
            StylingWeights(values: Dictionary(uniqueKeysWithValues: $0))
        }

        let first = StylingCandidate(id: "weight-order-a", garmentIDs: ["garment-a"], styleDirection: "简约")
        let second = StylingCandidate(id: "weight-order-b", garmentIDs: ["garment-b"], styleDirection: "街头")
        let feedback = StylingFeedbackEvaluationEvidence(
            id: "feedback-a", feedbackIDs: ["feedback-a"], target: StylingFeedbackTarget(),
            dimension: .personalStyle, scene: "日常",
            occurredAt: Date(timeIntervalSince1970: 1_800_000_000),
            confidence: 1, scoreDelta: -0.8, explanation: "负向偏好"
        )
        let evaluations = [
            StylingEvaluation(
                candidateID: first.id, findings: [],
                dimensionScores: [
                    StylingDimensionScore(dimension: .personalStyle, score: 50),
                    StylingDimensionScore(dimension: .visualHarmony, score: 60)
                ],
                weightedScore: 50, confidence: 0.8, revisionSuggestions: [],
                feedbackEvidence: [feedback]
            ),
            StylingEvaluation(
                candidateID: second.id, findings: [],
                dimensionScores: [
                    StylingDimensionScore(dimension: .personalStyle, score: 49),
                    StylingDimensionScore(dimension: .visualHarmony, score: 60)
                ],
                weightedScore: 49, confidence: 0.8, revisionSuggestions: []
            )
        ]
        let request = StylingRequest(requestedLookCount: 2)
        let ranker = StylingCandidateRanker()
        let ranked = weightVariants.map {
            ranker.rankWithAudit([first, second], evaluations: evaluations, request: request, weights: $0)
        }
        let baselineRanked = ranked[0]
        let baselineOrder = baselineRanked.candidates.map(\.id)
        let baselinePenalty = baselineRanked.audit.adjustments
            .filter { $0.kind == .feedbackPreference }
            .sorted { $0.candidateID < $1.candidateID }
            .map(\.amount)
        let totalWeight = dimensions.reduce(0.0) { $0 + $1.1 }
        let expectedFeedbackContribution = feedback.scoreDelta
            * (weightVariants[0].values[feedback.dimension] ?? 0) / totalWeight
        let expectedRuleBaseScore = evaluations[0].weightedScore - expectedFeedbackContribution
        let expectedFeedbackPenalty = min(
            ranker.maximumFeedbackPenalty,
            (-feedback.scoreDelta) * (weightVariants[0].values[feedback.dimension] ?? 0) / totalWeight
        )
        #expect(abs(expectedRuleBaseScore - 50.088) < 0.000_000_1)
        #expect(abs(expectedFeedbackPenalty - 0.088) < 0.000_000_1)
        #expect(baselinePenalty.count == 1)
        #expect(abs((baselinePenalty.first ?? -1) - expectedFeedbackPenalty) < 0.000_000_1)

        for (index, result) in ranked.enumerated().dropFirst() {
            #expect(result.candidates.map(\.id) == baselineOrder)
            #expect(result.audit.orderedCandidateIDs == baselineRanked.audit.orderedCandidateIDs)
            let penalties = result.audit.adjustments
                .filter { $0.kind == .feedbackPreference }
                .sorted { $0.candidateID < $1.candidateID }
                .map(\.amount)
            #expect(penalties == baselinePenalty)
            let variantWeights = weightVariants[index].values
            let variantTotalWeight = variantWeights.sorted {
                $0.key.rawValue < $1.key.rawValue
            }.reduce(0) { $0 + $1.value }
            let variantRuleBaseScore = evaluations[0].weightedScore
                - evaluations[0].feedbackEvidence!.reduce(0.0) {
                    $0 + $1.scoreDelta * (variantWeights[$1.dimension] ?? 0)
                } / variantTotalWeight
            #expect(abs(variantRuleBaseScore - expectedRuleBaseScore) < 0.000_000_1)
        }

        let wardrobe = [
            StylingGarment(id: "engine-top", name: "衬衫", role: .top, formality: 2),
            StylingGarment(id: "engine-bottom", name: "长裤", role: .bottom, formality: 2),
            StylingGarment(id: "engine-shoes", name: "鞋履", role: .shoes, formality: 2)
        ]
        let engineRequest = StylingRequest(requestedLookCount: 2)
        var engineResults: [(candidates: [StylingCandidate], evaluations: [StylingEvaluation])] = []
        for weights in weightVariants {
            let result = try await StylingEngine(weights: weights).recommend(
                garments: wardrobe, preferences: StylingPreferenceProfile(), request: engineRequest
            )
            engineResults.append((candidates: result.candidates, evaluations: result.evaluations))
        }
        let baselineEngine = engineResults[0]
        for result in engineResults.dropFirst() {
            #expect(result.candidates.map(\.signature) == baselineEngine.candidates.map(\.signature))
            #expect(result.candidates.map(\.garmentIDs) == baselineEngine.candidates.map(\.garmentIDs))
            #expect(result.evaluations.map(\.weightedScore) == baselineEngine.evaluations.map(\.weightedScore))
        }
    }
}


extension SceneEnvironmentTests {
    @Test func travelContextCodableDecodeUsesSameOutdoorExposureBoundsAsInitializer() throws {
        let encoded = try JSONEncoder().encode(StylingTravelContext(expectedOutdoorExposureMinutes: 25))
        var payload = try #require(JSONSerialization.jsonObject(with: encoded) as? [String: Any])

        payload["expectedOutdoorExposureMinutes"] = -60
        let negative = try JSONDecoder().decode(
            StylingTravelContext.self,
            from: JSONSerialization.data(withJSONObject: payload)
        )
        #expect(negative.expectedOutdoorExposureMinutes == 0)

        payload["expectedOutdoorExposureMinutes"] = 2000
        let excessive = try JSONDecoder().decode(
            StylingTravelContext.self,
            from: JSONSerialization.data(withJSONObject: payload)
        )
        #expect(excessive.expectedOutdoorExposureMinutes == 1440)

        payload["expectedOutdoorExposureMinutes"] = 25
        let normal = try JSONDecoder().decode(
            StylingTravelContext.self,
            from: JSONSerialization.data(withJSONObject: payload)
        )
        #expect(normal.expectedOutdoorExposureMinutes == 25)
        #expect(normal.commuteMode == .unknown)
        #expect(normal.activityLevel == .unknown)
        #expect(normal.evidence.isEmpty)
    }
}


extension SceneEnvironmentTests {
    @Test func mutatedSceneFieldConfidenceCannotEnterEvaluation() async throws {
        let baselineWeather = StylingSceneWeather(
            feelsLikeRange: StylingTemperatureRange(minimumCelsius: 4, maximumCelsius: 8)
        )
        let candidate = StylingCandidate(garmentIDs: ["scene-confidence-coat"], styleDirection: "日常")
        let garment = StylingGarment(
            id: "scene-confidence-coat", name: "外套", role: .outerwear,
            minimumComfortTemperature: 10, maximumComfortTemperature: 20
        )
        let preferences = StylingPreferenceProfile()
        let baselineRequest = StylingSceneEnvironmentAdapter.applying(
            StylingSceneEnvironment(
                occasion: StylingOccasionContext(name: "户外"),
                venue: StylingVenueContext(category: .outdoorAttraction, indoorOutdoor: .outdoor),
                weather: baselineWeather
            ), to: StylingRequest()
        )
        let baseline = try await StylingRuleEvaluator().evaluate(
            candidate, garments: [garment], preferences: preferences, body: nil, request: baselineRequest
        )
        let baselineCandidates = try await StylingCandidateGenerator().generate(
            garments: [garment], preferences: preferences, body: nil,
            request: baselineRequest, principles: []
        )

        for invalid in [1.01, -0.01, Double.nan, Double.infinity, -Double.infinity] {
            var evidence = StylingSceneFieldEvidence(source: .weatherAPI, confidence: 0.8)
            evidence.confidence = invalid
            #expect(!evidence.isValid())
            let weather = StylingSceneWeather(
                feelsLikeRange: baselineWeather.feelsLikeRange,
                fieldEvidence: ["feelsLikeRange": evidence]
            )
            let request = StylingSceneEnvironmentAdapter.applying(
                StylingSceneEnvironment(
                    occasion: StylingOccasionContext(name: "户外"),
                    venue: StylingVenueContext(category: .outdoorAttraction, indoorOutdoor: .outdoor),
                    weather: weather
                ), to: StylingRequest()
            )
            let result = try await StylingRuleEvaluator().evaluate(
                candidate, garments: [garment], preferences: preferences, body: nil, request: request
            )
            #expect(result.dimensionScores == baseline.dimensionScores)
            let generated = try await StylingCandidateGenerator().generate(
                garments: [garment], preferences: preferences, body: nil,
                request: request, principles: []
            )
            #expect(generated.map { $0.signature } == baselineCandidates.map { $0.signature })
        }
    }

    @Test func mutatedWeatherMeasurementsCannotAffectScoringOrExploration() async throws {
        enum Measurement {
            case sceneHumidity
            case scenePrecipitationProbability
            case scenePrecipitationAmount
            case sceneWindSpeed
            case sceneWindGust
            case legacyHumidity
            case legacyPrecipitationProbability
            case legacyWindSpeed
        }
        struct Injection {
            let measurement: Measurement
            let invalidValue: Double
        }

        let garments = [
            StylingGarment(id: "weather-top", name: "透气上衣", role: .top, fabric: "亚麻", warmthLevel: 1),
            StylingGarment(id: "weather-bottom", name: "浅色下装", role: .bottom, colorFamily: "白"),
            StylingGarment(id: "weather-shoes", name: "防水鞋", role: .shoes, fabric: "防水")
        ]
        let candidate = StylingCandidate(garmentIDs: ["weather-bottom"], styleDirection: "日常")
        let preferences = StylingPreferenceProfile()
        let baselineStructuredRequest = StylingRequest(
            sceneEnvironment: StylingSceneEnvironment(
                occasion: StylingOccasionContext(name: "户外"),
                venue: StylingVenueContext(category: .outdoorAttraction, indoorOutdoor: .outdoor),
                weather: StylingSceneWeather()
            )
        )
        let baselineLegacyRequest = StylingRequest(
            lifestyle: StylingLifestyleContext(weather: StylingWeather()),
            sceneEnvironment: StylingSceneEnvironment(
                occasion: StylingOccasionContext(name: "户外"),
                venue: StylingVenueContext(category: .outdoorAttraction, indoorOutdoor: .outdoor)
            )
        )
        let baselineStructuredEvaluation = try await StylingRuleEvaluator().evaluate(
            candidate, garments: [garments[1]], preferences: preferences, body: nil,
            request: baselineStructuredRequest
        )
        let baselineStructuredCandidates = try await StylingCandidateGenerator().generate(
            garments: garments, preferences: preferences, body: nil,
            request: baselineStructuredRequest, principles: []
        )
        let baselineLegacyEvaluation = try await StylingRuleEvaluator().evaluate(
            candidate, garments: [garments[1]], preferences: preferences, body: nil,
            request: baselineLegacyRequest
        )
        let baselineLegacyCandidates = try await StylingCandidateGenerator().generate(
            garments: garments, preferences: preferences, body: nil,
            request: baselineLegacyRequest, principles: []
        )

        let injections: [Injection] = [
            Injection(measurement: .sceneHumidity, invalidValue: .nan),
            Injection(measurement: .sceneHumidity, invalidValue: .infinity),
            Injection(measurement: .sceneHumidity, invalidValue: -.infinity),
            Injection(measurement: .sceneHumidity, invalidValue: 101),
            Injection(measurement: .sceneHumidity, invalidValue: -1),
            Injection(measurement: .scenePrecipitationProbability, invalidValue: .nan),
            Injection(measurement: .scenePrecipitationProbability, invalidValue: .infinity),
            Injection(measurement: .scenePrecipitationProbability, invalidValue: -.infinity),
            Injection(measurement: .scenePrecipitationProbability, invalidValue: 101),
            Injection(measurement: .scenePrecipitationProbability, invalidValue: -1),
            Injection(measurement: .scenePrecipitationAmount, invalidValue: .nan),
            Injection(measurement: .scenePrecipitationAmount, invalidValue: .infinity),
            Injection(measurement: .scenePrecipitationAmount, invalidValue: -.infinity),
            Injection(measurement: .scenePrecipitationAmount, invalidValue: -1),
            Injection(measurement: .sceneWindSpeed, invalidValue: .nan),
            Injection(measurement: .sceneWindSpeed, invalidValue: .infinity),
            Injection(measurement: .sceneWindSpeed, invalidValue: -.infinity),
            Injection(measurement: .sceneWindSpeed, invalidValue: -1),
            Injection(measurement: .sceneWindGust, invalidValue: .nan),
            Injection(measurement: .sceneWindGust, invalidValue: .infinity),
            Injection(measurement: .sceneWindGust, invalidValue: -.infinity),
            Injection(measurement: .sceneWindGust, invalidValue: -1),
            Injection(measurement: .legacyHumidity, invalidValue: .nan),
            Injection(measurement: .legacyHumidity, invalidValue: .infinity),
            Injection(measurement: .legacyHumidity, invalidValue: -.infinity),
            Injection(measurement: .legacyHumidity, invalidValue: 101),
            Injection(measurement: .legacyHumidity, invalidValue: -1),
            Injection(measurement: .legacyPrecipitationProbability, invalidValue: .nan),
            Injection(measurement: .legacyPrecipitationProbability, invalidValue: .infinity),
            Injection(measurement: .legacyPrecipitationProbability, invalidValue: -.infinity),
            Injection(measurement: .legacyPrecipitationProbability, invalidValue: 101),
            Injection(measurement: .legacyPrecipitationProbability, invalidValue: -1),
            Injection(measurement: .legacyWindSpeed, invalidValue: .nan),
            Injection(measurement: .legacyWindSpeed, invalidValue: .infinity),
            Injection(measurement: .legacyWindSpeed, invalidValue: -.infinity),
            Injection(measurement: .legacyWindSpeed, invalidValue: -1)
        ]

        for injection in injections {
            var weather = StylingSceneWeather()
            var legacyWeather = StylingWeather()
            let usesStructuredWeather: Bool
            switch injection.measurement {
            case .sceneHumidity:
                weather.humidityPercent = 55
                weather.fieldEvidence = weatherEvidence(["humidityPercent"])
                weather.humidityPercent = injection.invalidValue
                usesStructuredWeather = true
            case .scenePrecipitationProbability:
                weather.precipitation = StylingPrecipitation(probabilityPercent: 40)
                weather.fieldEvidence = weatherEvidence(["precipitation"])
                weather.precipitation?.probabilityPercent = injection.invalidValue
                usesStructuredWeather = true
            case .scenePrecipitationAmount:
                weather.precipitation = StylingPrecipitation(amountMillimeters: 1)
                weather.fieldEvidence = weatherEvidence(["precipitation"])
                weather.precipitation?.amountMillimeters = injection.invalidValue
                usesStructuredWeather = true
            case .sceneWindSpeed:
                weather.wind = StylingWind(speedKPH: 10)
                weather.fieldEvidence = weatherEvidence(["wind"])
                weather.wind?.speedKPH = injection.invalidValue
                usesStructuredWeather = true
            case .sceneWindGust:
                weather.wind = StylingWind(gustKPH: 12)
                weather.fieldEvidence = weatherEvidence(["wind"])
                weather.wind?.gustKPH = injection.invalidValue
                usesStructuredWeather = true
            case .legacyHumidity:
                legacyWeather.humidityPercent = 55
                legacyWeather.humidityPercent = injection.invalidValue
                usesStructuredWeather = false
            case .legacyPrecipitationProbability:
                legacyWeather.precipitationProbability = 40
                legacyWeather.precipitationProbability = injection.invalidValue
                usesStructuredWeather = false
            case .legacyWindSpeed:
                legacyWeather.windSpeedKPH = 10
                legacyWeather.windSpeedKPH = injection.invalidValue
                usesStructuredWeather = false
            }

            let request = StylingRequest(
                lifestyle: StylingLifestyleContext(weather: legacyWeather),
                sceneEnvironment: StylingSceneEnvironment(
                    occasion: StylingOccasionContext(name: "户外"),
                    venue: StylingVenueContext(category: .outdoorAttraction, indoorOutdoor: .outdoor),
                    weather: usesStructuredWeather ? weather : nil
                )
            )
            let baselineEvaluation = usesStructuredWeather
                ? baselineStructuredEvaluation : baselineLegacyEvaluation
            let baselineCandidates = usesStructuredWeather
                ? baselineStructuredCandidates : baselineLegacyCandidates
            let evaluation = try await StylingRuleEvaluator().evaluate(
                candidate, garments: [garments[1]], preferences: preferences, body: nil, request: request
            )
            let candidates = try await StylingCandidateGenerator().generate(
                garments: garments, preferences: preferences, body: nil, request: request, principles: []
            )
            #expect(evaluation.dimensionScores.allSatisfy { $0.score.isFinite && $0.confidence.isFinite })
            #expect(evaluation.dimensionScores == baselineEvaluation.dimensionScores)
            #expect(candidates.map { $0.signature } == baselineCandidates.map { $0.signature })
        }
    }
}

extension SceneEnvironmentTests {
    @Test func occasionFormalityTargetClampsToExistingBoundsInInitAndDecode() throws {
        let cases: [(input: Int, expected: Int)] = [
            (-3, 1),
            (9, 5),
            (3, 3)
        ]

        for item in cases {
            let initialized = StylingOccasionContext(
                name: "边界测试",
                formalityTarget: item.input
            )
            #expect(initialized.formalityTarget == item.expected)
            #expect(initialized.resolvedFormalityTarget == item.expected)

            let payload: [String: Any] = [
                "name": "边界测试",
                "formalityTarget": item.input
            ]
            let decoded = try JSONDecoder().decode(
                StylingOccasionContext.self,
                from: JSONSerialization.data(withJSONObject: payload)
            )
            #expect(decoded.formalityTarget == item.expected)
            #expect(decoded.resolvedFormalityTarget == item.expected)
        }
    }
}

extension SceneEnvironmentTests {
    @Test func nonFiniteSceneEvidenceValidityDatesAreRejected() {
        let now = Date(timeIntervalSince1970: 1_800_000_000), nan = Date(timeIntervalSinceReferenceDate: .nan), pos = Date(timeIntervalSinceReferenceDate: .infinity), neg = Date(timeIntervalSinceReferenceDate: -.infinity)
        #expect(!StylingSceneFieldEvidence(source: .weatherAPI, confidence: 1, validFrom: nan).isValid(at: now))
        #expect(!StylingSceneFieldEvidence(source: .weatherAPI, confidence: 1, validFrom: pos).isValid(at: now))
        #expect(!StylingSceneFieldEvidence(source: .weatherAPI, confidence: 1, validUntil: nan).isValid(at: now))
        #expect(!StylingSceneFieldEvidence(source: .weatherAPI, confidence: 1, validUntil: neg).isValid(at: now))
        #expect(!StylingSceneFieldEvidence(source: .weatherAPI, confidence: 1).isValid(at: nan))
        #expect(StylingSceneFieldEvidence(source: .weatherAPI, confidence: 1, validFrom: now.addingTimeInterval(-60), validUntil: now.addingTimeInterval(60)).isValid(at: now))
        #expect(!StylingSceneFieldEvidence(source: .weatherAPI, confidence: 1, validUntil: now.addingTimeInterval(-60)).isValid(at: now))
        #expect(!StylingSceneFieldEvidence(source: .weatherAPI, confidence: 1, validFrom: now.addingTimeInterval(60)).isValid(at: now))
    }
}


extension SceneEnvironmentTests {
    @Test func weatherSnapshotRejectsMutatedNonFiniteValidityDates() {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let future = now.addingTimeInterval(60)
        let past = now.addingTimeInterval(-60)
        let nan = Date(timeIntervalSinceReferenceDate: .nan)
        let positiveInfinity = Date(timeIntervalSinceReferenceDate: .infinity)
        let negativeInfinity = Date(timeIntervalSinceReferenceDate: -.infinity)

        #expect(StylingSceneWeather(validUntil: future).isFresh(at: now))
        #expect(StylingSceneWeather(validUntil: now).isFresh(at: now))
        #expect(!StylingSceneWeather(validUntil: past).isFresh(at: now))

        #expect(!StylingSceneWeather(validUntil: nan).isFresh(at: now))
        #expect(!StylingSceneWeather(validUntil: positiveInfinity).isFresh(at: now))
        #expect(!StylingSceneWeather(validUntil: negativeInfinity).isFresh(at: now))

        var mutated = StylingSceneWeather(validUntil: future)
        mutated.validUntil = positiveInfinity
        #expect(!mutated.isFresh(at: now))

        #expect(!StylingSceneWeather().isFresh(at: nan))
        #expect(!StylingSceneWeather().isFresh(at: positiveInfinity))
        #expect(!StylingSceneWeather().isFresh(at: negativeInfinity))
        #expect(StylingSceneWeather().isFresh(at: now))
    }
}


extension SceneEnvironmentTests {
    @Test func sceneFieldEvidenceValidityUsesInclusiveBoundariesAndRejectsReversedIntervals() {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let start = now.addingTimeInterval(-60)
        let end = now.addingTimeInterval(60)
        let beforeStart = now.addingTimeInterval(-61)
        let afterEnd = now.addingTimeInterval(61)

        // Both endpoints are inclusive.
        #expect(StylingSceneFieldEvidence(
            source: .weatherAPI, confidence: 1, validFrom: now
        ).isValid(at: now))
        #expect(StylingSceneFieldEvidence(
            source: .weatherAPI, confidence: 1, validUntil: now
        ).isValid(at: now))

        // A date inside a normal interval remains valid.
        #expect(StylingSceneFieldEvidence(
            source: .weatherAPI, confidence: 1, validFrom: start, validUntil: end
        ).isValid(at: now))

        // Dates outside either side of the interval are invalid.
        #expect(!StylingSceneFieldEvidence(
            source: .weatherAPI, confidence: 1, validFrom: start
        ).isValid(at: beforeStart))
        #expect(!StylingSceneFieldEvidence(
            source: .weatherAPI, confidence: 1, validUntil: end
        ).isValid(at: afterEnd))

        // A reversed interval cannot contain any date.
        #expect(!StylingSceneFieldEvidence(
            source: .weatherAPI, confidence: 1, validFrom: end, validUntil: start
        ).isValid(at: now))

        // Explicit normal-range control: the established validity semantics are unchanged.
        #expect(StylingSceneFieldEvidence(
            source: .weatherAPI, confidence: 1,
            validFrom: now.addingTimeInterval(-300),
            validUntil: now.addingTimeInterval(300)
        ).isValid(at: now))
    }
}
