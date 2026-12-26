import Foundation

enum LegacyShadowRunStatus: String, Codable, Sendable {
    case completed
    case missingInput
    case failed
}

struct LegacyShadowCandidateSnapshot: Codable, Hashable, Sendable {
    var candidate: StylingCandidate
    var evaluation: StylingEvaluation?
    var reasons: [StylingReasonEvidence]
}

struct LegacyShadowOwnershipSignal: Codable, Hashable, Sendable {
    var garmentID: String
    var sourceRecordCount: Int
    var isOwned: Bool
    var isClean: Bool
    var categoryConfirmed: Bool
    var eligibleUnderLegacyModel: Bool
    /// Number of returned candidates that use this wardrobe item. Nil preserves decoding
    /// compatibility with shadow records written before utilization was recorded.
    var candidateUseCount: Int? = nil
}

struct LegacyShadowProfileSignal: Codable, Hashable, Sendable {
    var preferredStyleFamilies: [String]
    var dislikedStyleFamilies: [String]
    var likedColors: [String]
    var dislikedColors: [String]
    var preferredSilhouettes: [String]
    var preferredMaterials: [String]
    var explicitlyAvoidedGarmentIDs: [String]
}

struct LegacyShadowHardConstraintComparison: Codable, Hashable, Sendable {
    var candidateID: String
    var legacyModelEligible: Bool
    var newEngineHasHardViolation: Bool
    var mismatch: Bool
    /// Populated only when the two eligibility signals disagree.
    var mismatchExplanation: String? = nil
}

struct LegacyShadowComparisonRecord: Codable, Hashable, Sendable {
    var status: LegacyShadowRunStatus
    var requestID: String?
    var comparableDimensions: [String]
    var unavailableDimensions: [String]
    var candidates: [LegacyShadowCandidateSnapshot]
    var profileSignal: LegacyShadowProfileSignal?
    var ownershipSignals: [LegacyShadowOwnershipSignal]
    var hardConstraintComparisons: [LegacyShadowHardConstraintComparison]
    var ruleScoreDifferences: [String]
    var rankingDifferences: [String]
    var reasonEvidenceDifferences: [String]
    var diagnostics: [String]
    var failure: String?

    static let unavailableOldAIDimensions = [
        "old-side candidate generation: unavailable / delegated to AI",
        "old-side AI aesthetic evaluation and scoring: unavailable / delegated to AI",
        "old-side AI ranking: unavailable / delegated to AI",
        "old-side AI recommendation reasons: unavailable / delegated to AI"
    ]
}

enum LegacyShadowEvaluationIndex {
    /// Returns nil for duplicate evaluation identities; never chooses or merges a winner.
    static func hasUniqueIDs(_ ids: [String]) -> Bool {
        Set(ids).count == ids.count
    }

    static func make(_ evaluations: [StylingEvaluation]) -> [String: StylingEvaluation]? {
        let ids = evaluations.map(\.candidateID)
        guard hasUniqueIDs(ids) else { return nil }
        return Dictionary(uniqueKeysWithValues: evaluations.map { ($0.candidateID, $0) })
    }

    static func missingCandidateIDs(
        _ candidates: [StylingCandidate],
        evaluations: [String: StylingEvaluation]
    ) -> [String] {
        candidates.filter { evaluations[$0.id] == nil }.map(\.id)
    }
}

/// Offline shadow comparison. This opt-in validation API is not used by production routing
/// and never writes new-engine output into legacy state.
extension LegacyStylingShadowRunner {
    func compareOffline(
        input: FiveInput?,
        profile: Profile?,
        styleTrack: StyleTrack? = nil,
        styleTracks: StyleTracks? = nil,
        dna: StyleDNA? = nil,
        taste: TasteProfile? = nil,
        requestedLookCount: Int = 3,
        sceneEnvironment: StylingSceneEnvironment? = nil
    ) async -> LegacyShadowComparisonRecord {
        let comparable = [
            "legacy model input projection",
            "legacy wardrobe ownership and availability",
            "legacy-model hard-constraint eligibility versus new hard-constraint result"
        ]
        guard let input, let profile else {
            return LegacyShadowComparisonRecord(
                status: .missingInput, requestID: nil,
                comparableDimensions: comparable,
                unavailableDimensions: LegacyShadowComparisonRecord.unavailableOldAIDimensions,
                candidates: [], profileSignal: nil, ownershipSignals: [], hardConstraintComparisons: [],
                ruleScoreDifferences: [], rankingDifferences: [], reasonEvidenceDifferences: [],
                diagnostics: ["Shadow comparison skipped: legacy input or profile is missing."],
                failure: nil
            )
        }

        do {
            let wardrobe = LegacyItemAdapter.snapshot(input.items)
            let preferences = LegacyStylingInputAdapter.preferences(
                profile: profile,
                track: styleTracks?.track(for: input.dateKey) ?? styleTrack ?? input.styleTrack,
                dna: dna,
                taste: taste
            )
            let profileSignal = LegacyShadowProfileSignal(
                preferredStyleFamilies: preferences.preferredStyleFamilies,
                dislikedStyleFamilies: preferences.dislikedStyleFamilies,
                likedColors: preferences.likedColors,
                dislikedColors: preferences.dislikedColors,
                preferredSilhouettes: preferences.preferredSilhouettes,
                preferredMaterials: preferences.preferredMaterials ?? [],
                explicitlyAvoidedGarmentIDs: preferences.explicitlyAvoidedGarmentIDs.sorted()
            )
            let body = LegacyStylingInputAdapter.bodyProfile(from: profile)
            var request = LegacyStylingInputAdapter.request(from: input, requestedLookCount: requestedLookCount)
            if let sceneEnvironment {
                request = StylingSceneEnvironmentAdapter.applying(sceneEnvironment, to: request)
            }
            // The offline harness must be reproducible: the generator uses requestID when
            // exploring combinations, so derive it from fixed synthetic input rather than
            // allowing the request initializer's random UUID to change candidate order.
            let sceneKey = sceneEnvironment?.occasion.category?.rawValue ?? "legacy"
            let itemKey = input.items.map(\.id).sorted().joined(separator: ",")
            request.requestID = [
                "offline-shadow", input.dateKey, String(describing: input.occasion), sceneKey, itemKey
            ].joined(separator: ":")
            let principles = LegacyStylingInputAdapter.principles(from: input.anchors)
            let result = try await engine.recommend(
                garments: wardrobe.garments,
                preferences: preferences,
                body: body,
                request: request,
                principles: principles
            )

            let sourceGroups = Dictionary(grouping: input.items, by: \.id)
            let candidateUseCounts = Dictionary(
                grouping: result.candidates.flatMap(\.garmentIDs),
                by: { $0 }
            ).mapValues(\.count)
            // Record every source wardrobe identity, not only pieces that happened to
            // appear in the returned top-K. This makes utilization denominators auditable.
            let ownership = sourceGroups.keys.sorted().map { id -> LegacyShadowOwnershipSignal in
                let records = sourceGroups[id] ?? []
                let unique = records.count == 1 ? records.first : nil
                let owned = unique?.owned == true
                let clean = unique?.status == .clean
                let unresolved = Set((unique?.unconfirmedAttributes ?? []).compactMap { marker -> String? in
                    let normalized = marker.trimmingCharacters(in: .whitespacesAndNewlines)
                    return normalized.isEmpty ? nil : normalized
                })
                let categoryConfirmed = unique != nil
                    && !unresolved.contains("slot")
                    && !unresolved.contains("tags")
                return LegacyShadowOwnershipSignal(
                    garmentID: id, sourceRecordCount: records.count,
                    isOwned: owned, isClean: clean, categoryConfirmed: categoryConfirmed,
                    eligibleUnderLegacyModel: unique != nil && owned && clean && categoryConfirmed
                        && unique?.userDisliked != true,
                    candidateUseCount: candidateUseCounts[id] ?? 0
                )
            }

            guard let evaluationByID = LegacyShadowEvaluationIndex.make(result.evaluations) else {
                return LegacyShadowComparisonRecord(
                    status: .failed, requestID: result.requestID,
                    comparableDimensions: comparable,
                    unavailableDimensions: LegacyShadowComparisonRecord.unavailableOldAIDimensions,
                    candidates: [], profileSignal: nil, ownershipSignals: [], hardConstraintComparisons: [],
                    ruleScoreDifferences: [], rankingDifferences: [], reasonEvidenceDifferences: [],
                    diagnostics: ["Offline shadow comparison rejected duplicate evaluation candidate IDs."],
                    failure: "Duplicate evaluation candidate IDs."
                )
            }
            let snapshots = result.candidates.map { candidate in
                LegacyShadowCandidateSnapshot(
                    candidate: candidate,
                    evaluation: evaluationByID[candidate.id],
                    reasons: result.recommendationReasons?[candidate.id] ?? []
                )
            }
            let ownershipByID = Dictionary(uniqueKeysWithValues: ownership.map { ($0.garmentID, $0) })
            let hardComparisons = result.candidates.compactMap { candidate -> LegacyShadowHardConstraintComparison? in
                guard let evaluation = evaluationByID[candidate.id] else { return nil }
                let legacyEligible = !candidate.garmentIDs.isEmpty && candidate.garmentIDs.allSatisfy {
                    ownershipByID[$0]?.eligibleUnderLegacyModel == true
                }
                let newHasHardViolation = evaluation.hasHardViolation
                let mismatch = legacyEligible != !newHasHardViolation
                let explanation = mismatch
                    ? "legacyModelEligible=\(legacyEligible), newEngineEligible=\(!newHasHardViolation); the two eligibility signals disagree."
                    : nil
                return LegacyShadowHardConstraintComparison(
                    candidateID: candidate.id,
                    legacyModelEligible: legacyEligible,
                    newEngineHasHardViolation: newHasHardViolation,
                    mismatch: mismatch,
                    mismatchExplanation: explanation
                )
            }
            let missingEvaluationDiagnostics = LegacyShadowEvaluationIndex
                .missingCandidateIDs(result.candidates, evaluations: evaluationByID)
                .map { "Shadow comparison unavailable: evaluation missing for candidate \($0)." }
            let ownershipMismatches = ownership.filter { !$0.eligibleUnderLegacyModel }
                .map { "Wardrobe garment \($0.garmentID) is not one uniquely owned, clean, category-confirmed legacy Item." }
            let hardMismatches = hardComparisons.compactMap(\.mismatchExplanation)

            return LegacyShadowComparisonRecord(
                status: .completed, requestID: result.requestID,
                comparableDimensions: comparable,
                unavailableDimensions: LegacyShadowComparisonRecord.unavailableOldAIDimensions,
                candidates: snapshots, profileSignal: profileSignal,
                ownershipSignals: ownership, hardConstraintComparisons: hardComparisons,
                // Empty means not comparable, not equal: no old AI score/order/reason is fabricated.
                ruleScoreDifferences: [], rankingDifferences: [], reasonEvidenceDifferences: [],
                diagnostics: result.diagnostics + ownershipMismatches + hardMismatches + missingEvaluationDiagnostics,
                failure: nil
            )
        } catch {
            return LegacyShadowComparisonRecord(
                status: .failed, requestID: nil,
                comparableDimensions: comparable,
                unavailableDimensions: LegacyShadowComparisonRecord.unavailableOldAIDimensions,
                candidates: [], profileSignal: nil, ownershipSignals: [], hardConstraintComparisons: [],
                ruleScoreDifferences: [], rankingDifferences: [], reasonEvidenceDifferences: [],
                diagnostics: ["Offline shadow comparison failed without affecting production flow."],
                failure: String(describing: error)
            )
        }
    }
}
