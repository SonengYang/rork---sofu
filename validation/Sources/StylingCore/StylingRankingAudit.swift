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

/// A recommendation reason is emitted only when it has a concrete evaluation score
/// and sufficient evidence confidence. Garment IDs preserve traceability to wardrobe facts.
struct StylingReasonEvidence: Codable, Hashable, Sendable {
    var dimension: StylingScoreDimension
    var score: Double
    var confidence: Double
    var explanation: String
    var evidenceDomain: StylingEvidenceDomain
    var supportingGarmentIDs: [String]
}
