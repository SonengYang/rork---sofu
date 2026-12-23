import Foundation

/// Cheap eligibility pass before full dimension scoring.
/// This deliberately delegates to the canonical hard-constraint checker so
/// pre-screening cannot drift from the rules that the evaluator rechecks.
enum StylingCandidatePreFilter {
    static func eligibleCandidates(
        _ candidates: [StylingCandidate],
        garments: [StylingGarment],
        preferences: StylingPreferenceProfile,
        request: StylingRequest
    ) -> [StylingCandidate] {
        candidates.filter { candidate in
            !StylingHardConstraintChecker.inspect(
                candidate,
                garments: garments,
                preferences: preferences,
                request: request
            ).contains { $0.severity == .hard }
        }
    }
}
