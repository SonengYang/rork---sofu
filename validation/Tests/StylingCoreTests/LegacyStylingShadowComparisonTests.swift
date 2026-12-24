import Foundation
import Testing
@testable import StylingCore

private struct ShadowAlwaysFailingGenerator: StylingCandidateGenerating {
    func generate(
        garments: [StylingGarment],
        preferences: StylingPreferenceProfile,
        body: BodyProportionProfile?,
        request: StylingRequest,
        principles: [StylePrinciple]
    ) async throws -> [StylingCandidate] {
        throw ShadowTestFailure.expected
    }
}

private enum ShadowTestFailure: Error {
    case expected
}

struct LegacyStylingShadowComparisonTests {
    private func fixture() -> (FiveInput, Profile) {
        let items = [
            Item(id: "shadow-top-a", name: "白色衬衫", slot: .top, color: "#FFFFFF", colorName: "白", tone: .neutral, isAccent: false, style: ["极简", "Cityboy"], tags: [], formality: 3, minTemp: 8, maxTemp: 28, owned: true, img: "top-a"),
            Item(id: "shadow-top-b", name: "蓝色衬衫", slot: .top, color: "#334E68", colorName: "蓝", tone: .cool, isAccent: false, style: ["通勤"], tags: [], formality: 4, minTemp: 8, maxTemp: 28, owned: true, img: "top-b"),
            Item(id: "shadow-bottom-a", name: "黑色直筒裤", slot: .bottom, color: "#222222", colorName: "黑", tone: .neutral, isAccent: false, style: ["极简"], tags: [], formality: 3, minTemp: 5, maxTemp: 30, owned: true, img: "bottom-a"),
            Item(id: "shadow-bottom-b", name: "米色阔腿裤", slot: .bottom, color: "#C8B89A", colorName: "米", tone: .warm, isAccent: false, style: ["休闲"], tags: [], formality: 2, minTemp: 10, maxTemp: 32, owned: true, img: "bottom-b"),
            Item(id: "shadow-shoes", name: "白色运动鞋", slot: .shoes, color: "#FFFFFF", colorName: "白", tone: .neutral, isAccent: false, style: ["休闲"], tags: [], formality: 2, minTemp: 0, maxTemp: 35, owned: true, img: "shoes")
        ]
        let input = FiveInput(
            items: items, occasion: .casual, intent: .relaxed, city: .unknown,
            ctx: SixContext(occasion: .casual, intent: .relaxed, height: nil, bust: nil, waist: nil, hips: nil, coldest: nil),
            anchors: [], dateKey: "2026-12-24",
            styleTrack: StyleTrack(styles: ["Cityboy": 0.9], colors: ["黑": 0.8], fits: ["直筒": 0.8])
        )
        return (input, Profile())
    }

    @Test func sameLegacyInputProducesAuditableNewEngineSnapshot() async throws {
        let (input, profile) = fixture()
        let record = await LegacyStylingShadowRunner().compareOffline(input: input, profile: profile)

        #expect(record.status == .completed)
        #expect(record.requestID != nil)
        #expect(!record.candidates.isEmpty)
        #expect(record.candidates.allSatisfy { $0.evaluation != nil })
        #expect(record.candidates.allSatisfy { !$0.candidate.garmentIDs.isEmpty })
        #expect(record.candidates.allSatisfy { !$0.reasons.isEmpty })
        #expect(record.profileSignal?.preferredStyleFamilies.contains("Cityboy") == true)
        #expect(!record.ownershipSignals.isEmpty)
        #expect(record.hardConstraintComparisons.count == record.candidates.count)
    }

    @Test func delegatedOldAIIsUnavailableNotReportedAsMismatch() async throws {
        let (input, profile) = fixture()
        let record = await LegacyStylingShadowRunner().compareOffline(input: input, profile: profile)

        #expect(record.status == .completed)
        #expect(record.unavailableDimensions.contains { $0.contains("unavailable / delegated to AI") })
        #expect(record.ruleScoreDifferences.isEmpty)
        #expect(record.rankingDifferences.isEmpty)
        #expect(record.reasonEvidenceDifferences.isEmpty)
        #expect(record.hardConstraintComparisons.allSatisfy { !$0.mismatch })
    }

    @Test func missingLegacyInputReturnsMarkedRecordWithoutCrashing() async throws {
        let record = await LegacyStylingShadowRunner().compareOffline(input: nil, profile: Profile())

        #expect(record.status == .missingInput)
        #expect(record.candidates.isEmpty)
        #expect(record.failure == nil)
        #expect(record.diagnostics.contains { $0.contains("missing") })
        #expect(record.unavailableDimensions.contains { $0.contains("delegated to AI") })
    }

    @Test func engineFailureIsCapturedWithoutCrashingOrFabricatingOldResults() async throws {
        let (input, profile) = fixture()
        let engine = StylingEngine(generator: ShadowAlwaysFailingGenerator())
        let record = await LegacyStylingShadowRunner(engine: engine).compareOffline(input: input, profile: profile)

        #expect(record.status == .failed)
        #expect(record.failure != nil)
        #expect(record.candidates.isEmpty)
        #expect(record.ruleScoreDifferences.isEmpty)
        #expect(record.rankingDifferences.isEmpty)
        #expect(record.reasonEvidenceDifferences.isEmpty)
        #expect(record.unavailableDimensions.contains { $0.contains("delegated to AI") })
    }
}
