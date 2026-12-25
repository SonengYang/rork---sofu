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
}
