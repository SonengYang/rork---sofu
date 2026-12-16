import Foundation

/// Greedy multi-objective ranking with an explicit diversity penalty.
/// It avoids returning near-identical looks as the three daily recommendations.
struct StylingCandidateRanker: StylingCandidateRanking {
    var overlapPenalty: Double = 0.22
    var reusableGarmentIDs: Set<String> = []

    func rank(
        _ candidates: [StylingCandidate],
        evaluations: [StylingEvaluation],
        request: StylingRequest,
        weights: StylingWeights
    ) -> [StylingCandidate] {
        let evaluationByID = Dictionary(evaluations.map { ($0.candidateID, $0) }, uniquingKeysWith: { first, _ in first })
        let eligible = candidates.filter {
            guard let evaluation = evaluationByID[$0.id] else { return false }
            return evaluation.isEligible && !request.excludedOutfitSignatures.contains($0.signature)
        }
        var remaining = eligible
        var selected: [StylingCandidate] = []

        while !remaining.isEmpty && selected.count < request.requestedLookCount {
            // The exact same garment set is not a distinct recommendation merely
            // because it carries a different style label.
            let distinctRemaining = remaining.filter { candidate in
                !selected.contains { Set($0.garmentIDs) == Set(candidate.garmentIDs) }
            }
            guard !distinctRemaining.isEmpty else { break }
            let next = distinctRemaining.max { lhs, rhs in
                let leftScore = adjustedScore(
                    lhs, selected: selected, evaluationByID: evaluationByID
                )
                let rightScore = adjustedScore(
                    rhs, selected: selected, evaluationByID: evaluationByID
                )
                if leftScore == rightScore {
                    // Stable tie-breaking makes identical inputs produce identical
                    // recommendation order across runs and devices.
                    return lhs.id > rhs.id
                }
                return leftScore < rightScore
            }
            guard let next else { break }
            selected.append(next)
            remaining.removeAll { $0.id == next.id }
        }
        return selected
    }

    private func adjustedScore(
        _ candidate: StylingCandidate,
        selected: [StylingCandidate],
        evaluationByID: [String: StylingEvaluation]
    ) -> Double {
        guard let evaluation = evaluationByID[candidate.id] else { return -.infinity }
        // Recent outfits already affect the diversity dimension. Only compare
        // against looks selected within this batch here.
        let base = evaluation.weightedScore
        let similarityPenalty = selected.map { overlapRatio(candidate.garmentIDs, $0.garmentIDs) }
            .max().map { $0 * overlapPenalty * 100 } ?? 0
        let sameDirectionPenalty = selected.contains { normalized($0.styleDirection) == normalized(candidate.styleDirection) } ? 4.0 : 0.0
        return base - similarityPenalty - sameDirectionPenalty
    }

    private func overlapRatio(_ lhs: [String], _ rhs: [String]) -> Double {
        let a = Set(lhs).subtracting(reusableGarmentIDs)
        let b = Set(rhs).subtracting(reusableGarmentIDs)
        guard !a.isEmpty || !b.isEmpty else { return 0 }
        return Double(a.intersection(b).count) / Double(max(1, a.union(b).count))
    }

    private func normalized(_ value: String) -> String {
        value.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    }
}
