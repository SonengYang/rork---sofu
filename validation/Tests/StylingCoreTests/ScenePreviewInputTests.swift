import Testing
@testable import StylingCore

struct ScenePreviewInputTests {
    private func fixture(_ mode: String?, length: String? = "floor") -> FiveInput {
        func item(_ id: String, _ slot: Slot) -> Item {
            Item(id: id, name: id, slot: slot, color: "#223344", colorName: "藏蓝",
                 tone: .cool, isAccent: false, style: [], tags: [], formality: 3,
                 minTemp: 12, maxTemp: 27, owned: true, img: id)
        }
        var pants = item("pants", .bottom)
        pants.legLength = length
        return FiveInput(items: [item("shirt", .top), pants, item("shoe", .shoes)],
                         occasion: .commute, intent: nil,
                         city: City(sky: "小雨", feelsLike: 21, humidity: 81, wind: 2, isUnknown: false),
                         ctx: SixContext(occasion: .commute, intent: nil, height: nil, bust: nil,
                                         waist: nil, hips: nil, coldest: 21),
                         anchors: [], dateKey: "2026-05-18", lockedItemId: "pants", commuteMode: mode)
    }

    @Test func mapsOnlyRecordedModesAndPreservesWeather() {
        let cases: [(String?, CommuteMode)] = [
            ("步行", .walking), ("地铁公交", .publicTransit), ("开车", .driving), ("骑行", .cycling),
            (nil, .unknown), ("", .unknown), ("其他", .unknown), ("可能骑行", .unknown)
        ]
        for (raw, expected) in cases {
            let request = LegacyStylingInputAdapter.request(from: fixture(raw))
            #expect(request.lifestyle.commuteMode == expected)
            #expect(request.lifestyle.weather.isRaining == true)
            #expect(request.lifestyle.weather.humidityPercent == 81)
            #expect(request.lifestyle.expectedOutdoorExposureMinutes == nil)
            #expect(request.preferredGarmentIDs == ["pants"])
        }
    }

    @Test func cyclingIsAdvisoryAndOnlyRecordedFloorLengthChangesPracticality() async throws {
        let runner = LegacyStylingShadowRunner()
        func evaluate(_ mode: String?, length: String?) async throws -> Double {
            let result = try await runner.run(input: fixture(mode, length: length), profile: Profile())
            #expect(result.candidates.map(\.signature) == ["pants|shirt|shoe"])
            let score = try #require(result.evaluations.first)
            #expect(score.isEligible)
            let warnings = score.findings.filter { $0.code == "check_mobility_and_hem_safety" }
            #expect(warnings.count == (mode == "骑行" ? 1 : 0))
            #expect(warnings.allSatisfy { $0.severity == .advisory })
            #if DEBUG
            let reasons = StylingPreviewResults.shadow(result).looks.flatMap(\.reasons)
            #expect(reasons.filter { $0.contains("骑行") }.count == (mode == "骑行" ? 1 : 0))
            #endif
            return try #require(score.dimensionScores.first { $0.dimension == .practicality }).score
        }
        let neutral = try await evaluate(nil, length: "floor")
        let unknownLength = try await evaluate("骑行", length: nil)
        let cycling = try await evaluate("骑行", length: "floor")
        let driving = try await evaluate("开车", length: "floor")
        #expect(unknownLength == neutral)
        #expect(driving == neutral)
        #expect(cycling < neutral)
    }

    @Test func dailyRainRequiresEvidenceAndHumidityIsIndependent() {
        let cases: [(String, Bool?, Int?, Double?)] = [
            ("雷电", nil, 100, 100), ("未知", nil, nil, nil), ("可能有雨", nil, -1, nil),
            ("晴", false, 0, 0), ("小雪", false, 101, nil), ("雷阵雨", true, nil, nil),
            ("冻雨", true, 83, 83), ("毛毛雨", true, nil, nil)
        ]
        var input = fixture(nil)
        for (sky, rain, humidity, expected) in cases {
            input.city.sky = sky
            input.city.humidity = humidity
            let weather = LegacyStylingInputAdapter.request(from: input).lifestyle.weather
            #expect(weather.isRaining == rain, "sky=\(sky)")
            #expect(weather.humidityPercent == expected)
            #expect(weather.precipitationProbability == nil)
        }
        input.city = .unknown
        #expect(LegacyStylingInputAdapter.request(from: input).lifestyle.weather.isRaining == nil)
    }

    @Test func dailyRainOnlySoftensLightBottomScore() async throws {
        let runner = LegacyStylingShadowRunner()
        func score(_ sky: String) async throws -> Double {
            var input = fixture(nil, length: nil)
            input.items[1].colorName = "白色"
            input.city.sky = sky
            let result = try await runner.run(input: input, profile: Profile())
            #expect(result.candidates.map(\.signature) == ["pants|shirt|shoe"])
            let evaluation = try #require(result.evaluations.first)
            #expect(evaluation.isEligible)
            return try #require(evaluation.dimensionScores.first { $0.dimension == .lifestyleFit }).score
        }
        let clear = try await score("晴")
        let lightning = try await score("雷电")
        let unknown = try await score("未知")
        let rain = try await score("雷阵雨")
        #expect(lightning == clear)
        #expect(unknown == clear)
        #expect(rain == clear - 5)
    }
}
