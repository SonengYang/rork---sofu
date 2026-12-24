import Foundation

/// Greedy quality-first ranking with bounded, evidence-backed diversity adjustment.
struct StylingCandidateRanker: StylingCandidateRanking {
    var overlapPenalty: Double = 0.22
    var recentRepeatPenalty: Double = 12
    var reusableGarmentIDs: Set<String> = []

    /// Only candidates within this narrow canonical-score window can compete on
    /// diversity. A materially lower-quality candidate is never promoted by novelty.
    var qualityProtectionWindow: Double = 2.5
    /// Maximum diversity reward in canonical weighted-score units.
    var maximumDiversityBonus: Double = 2.5

    private struct Selection {
        var candidates: [StylingCandidate]
        var audit: StylingRankingAudit
    }

    func rank(
        _ candidates: [StylingCandidate],
        evaluations: [StylingEvaluation],
        request: StylingRequest,
        weights: StylingWeights
    ) -> [StylingCandidate] {
        select(candidates, evaluations: evaluations, request: request).candidates
    }

    private func select(
        _ candidates: [StylingCandidate],
        evaluations: [StylingEvaluation],
        request: StylingRequest
    ) -> Selection {
        let evaluationByID = Dictionary(
            evaluations.map { ($0.candidateID, $0) },
            uniquingKeysWith: { first, _ in first }
        )
        // Eligibility and explicit exclusions are applied before any diversity logic.
        let eligible = candidates.filter {
            guard let evaluation = evaluationByID[$0.id] else { return false }
            return evaluation.isEligible &&
                !request.excludedOutfitSignatures.contains($0.signature)
        }
        var remaining = eligible
        var selected: [StylingCandidate] = []
        var adjustments: [StylingRankingAdjustment] = []
        if request.requestID == "e2e-rainy-business" || request.requestID == "e2e-other-profile" {
            let details = eligible.map { candidate -> String in
                let evaluation = evaluationByID[candidate.id]!
                let proportion = evaluation.dimensionScores.first(where: { $0.dimension == .proportion })?.score ?? -1
                return "\(candidate.id):score=\(evaluation.weightedScore),proportion=\(proportion)"
            }.joined(separator: ";")
            print("RANK_DEBUG \(request.requestID): \(details)")
        }

        // Preserve the existing requested-count cap and bounded one-pass candidate pool.
        while !remaining.isEmpty && selected.count < request.requestedLookCount {
            let bestRuleScore = remaining.compactMap { evaluationByID[$0.id]?.weightedScore }.max()
            guard let bestRuleScore else { break }

            // Diversity is allowed to arbitrate only among near-equal rule-quality
            // candidates. It cannot rescue a low-scoring candidate from outside this band.
            let qualityPool = remaining.filter { candidate in
                guard let score = evaluationByID[candidate.id]?.weightedScore else { return false }
                return score >= bestRuleScore - max(0, qualityProtectionWindow)
            }
            guard !qualityPool.isEmpty else { break }

            let scored = qualityPool.map { candidate in
                (
                    candidate: candidate,
                    score: selectionScore(candidate, selected: selected, evaluationByID: evaluationByID, request: request)
                )
            }
            if !selected.isEmpty && (request.requestID == "e2e-rainy-business" || request.requestID == "e2e-other-profile") {
                let detail = qualityPool.map { candidate -> String in
                    let base = evaluationByID[candidate.id]?.weightedScore ?? -1
                    let bonus = diversityBonus(candidate, selected: selected)
                    return "\(candidate.id):base=\(base),div=\(bonus)"
                }.joined(separator: ";")
                print("RANK_STEP_DEBUG \(request.requestID) selected=\(selected.map { $0.id }): \(detail)")
            }
            let next = scored.sorted { lhs, rhs in
                if lhs.score != rhs.score { return lhs.score > rhs.score }
                // Stable ID tie-breaker makes identical inputs reproducible.
                return lhs.candidate.id < rhs.candidate.id
            }.first?.candidate
            guard let next else { break }

            appendAudit(
                for: next,
                selected: selected,
                evaluationByID: evaluationByID,
                request: request,
                into: &adjustments
            )
            selected.append(next)
            remaining.removeAll { $0.id == next.id }
        }

        return Selection(
            candidates: selected,
            audit: StylingRankingAudit(
                orderedCandidateIDs: selected.map(\.id),
                adjustments: adjustments
            )
        )
    }

    private func selectionScore(
        _ candidate: StylingCandidate,
        selected: [StylingCandidate],
        evaluationByID: [String: StylingEvaluation],
        request: StylingRequest
    ) -> Double {
        guard let evaluation = evaluationByID[candidate.id] else { return -.infinity }
        let base = evaluation.weightedScore
        let diversity = diversityBonus(candidate, selected: selected)
        let overlap = selected.map { overlapRatio(candidate.garmentIDs, $0.garmentIDs) }.max() ?? 0
        let overlapAdjustment = min(0.15, max(0, overlap * overlapPenalty))
        let repeatAdjustment = request.recentOutfitSignatures.contains(candidate.signature) ? 0.15 : 0
        let styleAdjustment = selected.contains {
            normalized($0.styleDirection) == normalized(candidate.styleDirection)
        } ? 0.10 : 0
        return base + diversity - overlapAdjustment - repeatAdjustment - styleAdjustment
    }

    /// Use 08-02's evidence-aware continuous difference. Missing/unknown evidence
    /// contributes no bonus and is never inferred from legacy display strings.
    private func diversityBonus(
        _ candidate: StylingCandidate,
        selected: [StylingCandidate]
    ) -> Double {
        guard !selected.isEmpty, let profile = candidate.diversityProfile else { return 0 }
        let comparableDifferences = selected.compactMap { prior -> Double? in
            guard let priorProfile = prior.diversityProfile else { return nil }
            let comparison = StylingDiversitySimilarityCalculator.compare(profile, priorProfile)
            guard comparison.hasComparableEvidence else { return nil }
            return comparison.overallDifference
        }
        guard let nearestDifference = comparableDifferences.min() else { return 0 }
        return min(maximumDiversityBonus, max(0, nearestDifference) * maximumDiversityBonus)
    }

    private func appendAudit(
        for candidate: StylingCandidate,
        selected: [StylingCandidate],
        evaluationByID: [String: StylingEvaluation],
        request: StylingRequest,
        into adjustments: inout [StylingRankingAdjustment]
    ) {
        guard evaluationByID[candidate.id] != nil else { return }
        if request.recentOutfitSignatures.contains(candidate.signature) {
            adjustments.append(StylingRankingAdjustment(
                candidateID: candidate.id,
                kind: .recentRepeat,
                amount: recentRepeatPenalty,
                reason: "该组合出现在近期搭配记录中；近期重复信号已限制为轻量软调整。"
            ))
        }
        if let mostSimilar = selected.map({ prior in
            (prior, overlapRatio(candidate.garmentIDs, prior.garmentIDs))
        }).max(by: { $0.1 < $1.1 }), mostSimilar.1 > 0 {
            let amount = min(0.15, max(0, mostSimilar.1 * overlapPenalty))
            adjustments.append(StylingRankingAdjustment(
                candidateID: candidate.id,
                kind: .similarity,
                amount: amount,
                reason: "与已选搭配存在核心单品重合；重合惩罚已封顶，避免压过规则质量。",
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
                reason: "记录相同风格方向信号；实际排序仅采用轻量软调整。",
                comparedCandidateID: sameDirection.id
            ))
        }
        if let profile = candidate.diversityProfile {
            let comparisons = selected.compactMap { prior -> (StylingCandidate, StylingDiversitySimilarity)? in
                guard let priorProfile = prior.diversityProfile else { return nil }
                let result = StylingDiversitySimilarityCalculator.compare(profile, priorProfile)
                return result.hasComparableEvidence ? (prior, result) : nil
            }
            if let nearest = comparisons.min(by: { $0.1.overallDifference < $1.1.overallDifference }) {
                let bonus = min(maximumDiversityBonus, max(0, nearest.1.overallDifference) * maximumDiversityBonus)
                if bonus > 0 {
                    adjustments.append(StylingRankingAdjustment(
                        candidateID: candidate.id,
                        kind: .diversity,
                        amount: bonus,
                        reason: "基于已确认的多维差异给予有限软奖励；规则质量保护窗口仍优先生效。",
                        comparedCandidateID: nearest.0.id
                    ))
                }
            }
        }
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

    /// Reuses the exact same greedy selection path as rank(), so audit cannot diverge
    /// from the actual selected order.
    func rankWithAudit(
        _ candidates: [StylingCandidate],
        evaluations: [StylingEvaluation],
        request: StylingRequest,
        weights: StylingWeights
    ) -> StylingRankingResult {
        let result = select(candidates, evaluations: evaluations, request: request)
        return StylingRankingResult(candidates: result.candidates, audit: result.audit)
    }
}
