import Foundation

enum StylingRankingAdjustmentKind: String, Codable, Sendable {
    case recentRepeat
    case similarity
    case repeatedStyleDirection
    case feedbackPreference
    case diversity
}

/// A transparent record of a ranking adjustment applied to a selected recommendation.
/// Amounts use the same score units as StylingEvaluation.weightedScore.
struct StylingRankingAdjustment: Codable, Hashable, Sendable {
    var candidateID: String
    var kind: StylingRankingAdjustmentKind
    var amount: Double
    var reason: String
    var comparedCandidateID: String?
}

/// Read-only audit output. It describes the existing ranker's decisions; it does not
/// participate in candidate eligibility or change the ranking algorithm.
struct StylingRankingAudit: Codable, Hashable, Sendable {
    var orderedCandidateIDs: [String]
    var adjustments: [StylingRankingAdjustment]
}

struct StylingRankingResult: Codable, Hashable, Sendable {
    var candidates: [StylingCandidate]
    var audit: StylingRankingAudit
}

enum StylingEvidenceDomain: String, Codable, Sendable {
    case personalPreference
    case bodyProfile
    case sceneEnvironment
    case wardrobeFacts
    case recommendationHistory
}

enum StylingReasonKind: String, Codable, CaseIterable, Hashable, Sendable {
    case hardConstraintPass, ruleEvaluation, styleKnowledgeMatch, styleAnchorMatch
    case personalProfileMatch, personalFit, sceneFit, feedbackPreference, diversityTradeoff
}

/// A reason links its wording to the exact evaluation, knowledge, scene, feedback,
/// or ranking records that support it. Optional fields keep older snapshots decodable.
struct StylingReasonEvidence: Codable, Hashable, Sendable {
    var dimension: StylingScoreDimension
    var score: Double
    var confidence: Double
    var explanation: String
    var evidenceDomain: StylingEvidenceDomain
    var supportingGarmentIDs: [String]
    var reasonKind: StylingReasonKind? = nil
    var sourceLabel: String? = nil
    var sourceEvidenceIDs: [String]? = nil
    /// Confidence of the supporting source itself, distinct from the dimension score confidence.
    var evidenceConfidence: Double? = nil
    /// Narrow garment subset directly used by the supporting source, separate from the full candidate wardrobe link.
    var evidenceGarmentIDs: [String]? = nil
    /// Category-specific display text; explanation remains the original dimension explanation for compatibility.
    var detail: String? = nil
}
