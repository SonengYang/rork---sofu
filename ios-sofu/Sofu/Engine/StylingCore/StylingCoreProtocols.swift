import Foundation

/// Candidate generation is intentionally separate from evaluation.
/// Anchors, wardrobe search and AI ideation can all implement this protocol.
protocol StylingCandidateGenerating: Sendable {
    func generate(
        garments: [StylingGarment],
        preferences: StylingPreferenceProfile,
        body: BodyProportionProfile?,
        request: StylingRequest,
        principles: [StylePrinciple]
    ) async throws -> [StylingCandidate]
}

/// Deterministic checks and AI visual critique are separate evaluators.
protocol StylingCandidateEvaluating: Sendable {
    func evaluate(
        _ candidate: StylingCandidate,
        garments: [StylingGarment],
        preferences: StylingPreferenceProfile,
        body: BodyProportionProfile?,
        request: StylingRequest,
        weights: StylingWeights
    ) async throws -> StylingEvaluation
}

/// The ranking stage can compare already evaluated candidates without mutating them.
protocol StylingCandidateRanking: Sendable {
    func rank(
        _ candidates: [StylingCandidate],
        evaluations: [StylingEvaluation],
        request: StylingRequest
    ) -> [StylingCandidate]
}
