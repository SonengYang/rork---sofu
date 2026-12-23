import Foundation

/// Greedy multi-objective ranking with an explicit diversity penalty.
/// It avoids returning near-identical looks as the three daily recommendations.
struct StylingCandidateRanker: StylingCandidateRanking {
    var overlapPenalty: Double = 0.22
    var recentRepeatPenalty: Double = 12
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
                selected.allSatisfy { isSubstantivelyDifferent(candidate, from: $0) }
            }
            guard !distinctRemaining.isEmpty else { break }
            let next = distinctRemaining.max { lhs, rhs in
                let leftScore = adjustedScore(
                    lhs, selected: selected, evaluationByID: evaluationByID,
                    request: request, weights: weights
                )
                let rightScore = adjustedScore(
                    rhs, selected: selected, evaluationByID: evaluationByID,
                    request: request, weights: weights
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

    /// A recommendation must change at least two core pieces or at least two
    /// visual dimensions (silhouette, palette, material, layering). A shoe/accessory
    /// swap alone never creates a new look.
    private func isSubstantivelyDifferent(_ lhs: StylingCandidate, from rhs: StylingCandidate) -> Bool {
        let a = lhs.diversityProfile
        let b = rhs.diversityProfile
        let coreA = (a?.coreGarmentIDs ?? Set(lhs.garmentIDs)).subtracting(reusableGarmentIDs)
        let coreB = (b?.coreGarmentIDs ?? Set(rhs.garmentIDs)).subtracting(reusableGarmentIDs)
        let changedCorePieces = max(coreA.count, coreB.count) - coreA.intersection(coreB).count
        if changedCorePieces >= 2 { return true }
        guard let a, let b else { return false }
        let changedDimensions = [
            a.silhouette != b.silhouette,
            a.palette != b.palette,
            a.materials != b.materials,
            a.layering != b.layering
        ].filter { $0 }.count
        return changedDimensions >= 2
    }

    private func adjustedScore(
        _ candidate: StylingCandidate,
        selected: [StylingCandidate],
        evaluationByID: [String: StylingEvaluation],
        request: StylingRequest,
        weights: StylingWeights
    ) -> Double {
        guard let evaluation = evaluationByID[candidate.id] else { return -.infinity }
        // The evaluator/engine owns score aggregation. The ranker only adjusts
        // that canonical score for recency and diversity, avoiding duplicate formulas.
        let base = evaluation.weightedScore
        let repeatPenalty = request.recentOutfitSignatures.contains(candidate.signature) ? recentRepeatPenalty : 0
        let similarityPenalty = selected.map { overlapRatio(candidate.garmentIDs, $0.garmentIDs) }
            .max().map { $0 * overlapPenalty * 100 } ?? 0
        let sameDirectionPenalty = selected.contains { normalized($0.styleDirection) == normalized(candidate.styleDirection) } ? 4.0 : 0.0
        return base - repeatPenalty - similarityPenalty - sameDirectionPenalty
    }

    /// Runs the unchanged ranker and records the adjustments that explain each selected
    /// candidate's position relative to candidates already selected.
    func rankWithAudit(
        _ candidates: [StylingCandidate],
        evaluations: [StylingEvaluation],
        request: StylingRequest,
        weights: StylingWeights
    ) -> StylingRankingResult {
        let ranked = rank(candidates, evaluations: evaluations, request: request, weights: weights)
        let evaluationByID = Dictionary(evaluations.map { ($0.candidateID, $0) }, uniquingKeysWith: { first, _ in first })
        var selected: [StylingCandidate] = []
        var adjustments: [StylingRankingAdjustment] = []

        for candidate in ranked {
            guard let evaluation = evaluationByID[candidate.id] else {
                selected.append(candidate)
                continue
            }
            if request.recentOutfitSignatures.contains(candidate.signature) {
                adjustments.append(StylingRankingAdjustment(
                    candidateID: candidate.id,
                    kind: .recentRepeat,
                    amount: recentRepeatPenalty,
                    reason: "该组合出现在近期搭配记录中，因此应用近期重复惩罚。"
                ))
            }
            if let mostSimilar = selected.map({ prior in
                (prior, overlapRatio(candidate.garmentIDs, prior.garmentIDs))
            }).max(by: { $0.1 < $1.1 }), mostSimilar.1 > 0 {
                let amount = mostSimilar.1 * overlapPenalty * 100
                adjustments.append(StylingRankingAdjustment(
                    candidateID: candidate.id,
                    kind: .similarity,
                    amount: amount,
                    reason: "与已选搭配的非复用核心单品重合度为\(Int((mostSimilar.1 * 100).rounded()))%，因此应用多样性相似度惩罚。",
                    comparedCandidateID: mostSimilar.0.id
                ))
            }
            if let sameDirection = selected.first(where: {
                normalized($0.styleDirection) == normalized(candidate.styleDirection)
            }) {
                adjustments.append(StylingRankingAdjustment(
                    candidateID: candidate.id,
                    kind: .repeatedStyleDirection,
                    amount: 4,
                    reason: "与已选搭配采用相同风格方向，因此应用风格重复惩罚。",
                    comparedCandidateID: sameDirection.id
                ))
            }
            selected.append(candidate)
        }

        return StylingRankingResult(
            candidates: ranked,
            audit: StylingRankingAudit(
                orderedCandidateIDs: ranked.map(\.id),
                adjustments: adjustments
            )
        )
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
