import Foundation
import Testing
@testable import StylingCore

struct StylingModelDecodingTests {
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
