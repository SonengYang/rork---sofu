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

    private func commuteTemperatureFixture() -> (FiveInput, Profile, StylingSceneEnvironment) {
        let (input, profile) = fixture()
        let capturedAt = Date(timeIntervalSince1970: 1_798_000_000)
        let validUntil = Date(timeIntervalSince1970: 1_798_086_400)
        let userEvidence = StylingSceneFieldEvidence(
            source: .userSelected, confidence: 1, sourceName: "synthetic-commute-fixture",
            capturedAt: capturedAt, validUntil: validUntil
        )
        let weatherEvidence = StylingSceneFieldEvidence(
            source: .weatherAPI, confidence: 1, sourceName: "synthetic-temperature-boundary",
            capturedAt: capturedAt, validUntil: validUntil
        )
        let environment = StylingSceneEnvironment(
            occasion: StylingOccasionContext(
                name: "合成通勤场景", category: .commute, evidence: userEvidence
            ),
            venue: StylingVenueContext(
                category: .transitHub, indoorOutdoor: .mixed, evidence: userEvidence
            ),
            weather: StylingSceneWeather(
                temperatureRange: StylingTemperatureRange(minimumCelsius: 0, maximumCelsius: 4),
                feelsLikeRange: StylingTemperatureRange(minimumCelsius: -2, maximumCelsius: 2),
                observedAt: capturedAt,
                validUntil: validUntil,
                fieldEvidence: [
                    "temperatureRange": weatherEvidence,
                    "feelsLikeRange": weatherEvidence
                ]
            )
        )
        return (input, profile, environment)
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
    @Test func syntheticCasualAndCommuteTemperatureFixturesAreDeterministic() async throws {
        let (casualInput, casualProfile) = fixture()
        let (commuteInput, commuteProfile, commuteEnvironment) = commuteTemperatureFixture()
        let scenarios: [(FiveInput, Profile, StylingSceneEnvironment?)] = [
            (casualInput, casualProfile, nil),
            (commuteInput, commuteProfile, commuteEnvironment)
        ]

        for (input, profile, environment) in scenarios {
            let first = await LegacyStylingShadowRunner().compareOffline(
                input: input, profile: profile, requestedLookCount: 3, sceneEnvironment: environment
            )
            let second = await LegacyStylingShadowRunner().compareOffline(
                input: input, profile: profile, requestedLookCount: 3, sceneEnvironment: environment
            )

            #expect(first.status == .completed)
            #expect(second.status == .completed)
            #expect(first.requestID == second.requestID)
            #expect(first.candidates.map(\.candidate.id) == second.candidates.map(\.candidate.id))
            #expect(first.candidates.map(\.candidate.garmentIDs) == second.candidates.map(\.candidate.garmentIDs))
            #expect(first.hardConstraintComparisons.allSatisfy {
                $0.mismatch == ($0.legacyModelEligible != !$0.newEngineHasHardViolation)
            })
            #expect(first.hardConstraintComparisons.allSatisfy {
                !$0.mismatch || $0.mismatchExplanation != nil
            })
            #expect(first.hardConstraintComparisons.allSatisfy { !$0.mismatch })
            #expect(first.ruleScoreDifferences.isEmpty)
            #expect(first.rankingDifferences.isEmpty)
            #expect(first.reasonEvidenceDifferences.isEmpty)
            #expect(first.unavailableDimensions == LegacyShadowComparisonRecord.unavailableOldAIDimensions)
        }
    }

    @Test func ownershipSignalsCoverWholeWardrobeAndCandidateUtilization() async throws {
        let (input, profile) = fixture()
        let record = await LegacyStylingShadowRunner().compareOffline(input: input, profile: profile)

        #expect(record.status == .completed)
        #expect(Set(record.ownershipSignals.map(\.garmentID)) == Set(input.items.map(\.id)))
        #expect(record.ownershipSignals.allSatisfy { $0.candidateUseCount != nil })
        #expect(record.ownershipSignals.allSatisfy { ($0.candidateUseCount ?? -1) >= 0 })
        #expect(record.ownershipSignals.reduce(0) { $0 + ($1.candidateUseCount ?? 0) }
            == record.candidates.flatMap(\.candidate.garmentIDs).count)
        #expect(record.ownershipSignals.contains { ($0.candidateUseCount ?? 0) > 0 })
    }


    @Test func offlineComparisonLeavesLegacyInputWardrobeAndProfileReadOnly() async throws {
        let (input, profile) = fixture()
        let encoder = JSONEncoder()
        let originalItems = try encoder.encode(input.items)
        let originalProfile = try encoder.encode(profile)
        let originalTrack = try encoder.encode(input.styleTrack)
        let originalSignals = input.items.map {
            ($0.id, $0.owned, $0.status, $0.unconfirmedAttributes, $0.userDisliked)
        }

        let record = await LegacyStylingShadowRunner().compareOffline(
            input: input, profile: profile
        )

        #expect(record.status == .completed)
        #expect(try encoder.encode(input.items) == originalItems)
        #expect(try encoder.encode(profile) == originalProfile)
        #expect(try encoder.encode(input.styleTrack) == originalTrack)
        let currentSignals = input.items.map {
            ($0.id, $0.owned, $0.status, $0.unconfirmedAttributes, $0.userDisliked)
        }
        #expect(currentSignals.elementsEqual(originalSignals, by: { lhs, rhs in
            lhs.0 == rhs.0 && lhs.1 == rhs.1 && lhs.2 == rhs.2
                && lhs.3 == rhs.3 && lhs.4 == rhs.4
        }))
        #expect(record.candidates.allSatisfy { snapshot in
            snapshot.candidate.garmentIDs.allSatisfy { id in
                input.items.contains { $0.id == id && $0.owned }
            }
        })
    }

}
