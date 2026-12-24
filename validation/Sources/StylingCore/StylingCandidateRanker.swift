import Foundation

/// Greedy quality-first ranking with bounded, evidence-backed diversity adjustment.
struct StylingCandidateRanker: StylingCandidateRanking {
    var overlapPenalty: Double = 0.22
    var recentRepeatPenalty: Double = 12
    var reusableGarmentIDs: Set<String> = []

    /// Only candidates within this narrow canonical-score window can compete on
    /// diversity. A materially lower-quality candidate is never promoted by novelty.
    var qualityProtectionWindow: Double = 2.5
    /// Maximum subtractive coverage adjustment, applied only inside the
    /// rule-quality band and only when the existing evidence calculator can compare.
    var maximumCoveragePenalty: Double = 1.0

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

        // Preserve the existing requested-count cap and bounded one-pass candidate pool.
        while !remaining.isEmpty && selected.count < request.requestedLookCount {
            let bestRuleScore = remaining.compactMap { evaluationByID[$0.id]?.weightedScore }.max()
            guard let bestRuleScore else { break }

            // Coverage may arbitrate only among candidates close to the best remaining
            // canonical rule score. The pool is not filtered from final eligibility:
            // candidates outside this band remain available for later positions.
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
        let overlap = selected.map { overlapRatio(candidate.garmentIDs, $0.garmentIDs) }.max() ?? 0
        let overlapAdjustment = max(0, overlap * overlapPenalty * 100)
        let repeatAdjustment = request.recentOutfitSignatures.contains(candidate.signature)
            ? max(0, recentRepeatPenalty) : 0
        let styleAdjustment = selected.contains {
            normalized($0.styleDirection) == normalized(candidate.styleDirection)
        } ? 4.0 : 0.0
        let coveragePenalty = coveragePenalty(candidate, selected: selected)
        // Coverage is strictly subtractive and bounded. It can reorder only the
        // qualityPool above; it cannot make an ineligible or out-of-band candidate win.
        return base - overlapAdjustment - repeatAdjustment - styleAdjustment - coveragePenalty
    }

    /// Reuse the 08-01/08-02 evidence and similarity model. Similarity to the
    /// nearest selected look incurs a small penalty; unknown evidence is neutral.
    private func coveragePenalty(
        _ candidate: StylingCandidate,
        selected: [StylingCandidate]
    ) -> Double {
        guard !selected.isEmpty, let profile = candidate.diversityProfile else { return 0 }
        let comparisons = selected.compactMap { prior -> StylingDiversitySimilarity? in
            guard let priorProfile = prior.diversityProfile else { return nil }
            let result = StylingDiversitySimilarityCalculator.compare(profile, priorProfile)
            return result.hasComparableEvidence ? result : nil
        }
        guard let nearest = comparisons.min(by: { $0.overallDifference < $1.overallDifference }) else { return 0 }
        let groundedSimilarity = (1 - min(1, max(0, nearest.overallDifference)))
            * min(1, max(0, nearest.evidenceCoverage))
        return min(max(0, maximumCoveragePenalty), groundedSimilarity * max(0, maximumCoveragePenalty))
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
                reason: "该组合出现在近期搭配记录中；按 08-02 基线应用近期重复软惩罚。"
            ))
        }
        if let mostSimilar = selected.map({ prior in
            (prior, overlapRatio(candidate.garmentIDs, prior.garmentIDs))
        }).max(by: { $0.1 < $1.1 }), mostSimilar.1 > 0 {
            let amount = max(0, mostSimilar.1 * overlapPenalty * 100)
            adjustments.append(StylingRankingAdjustment(
                candidateID: candidate.id,
                kind: .similarity,
                amount: amount,
                reason: "与已选搭配存在核心单品重合；按 08-02 基线应用重合软惩罚。",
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
                let similarity = (1 - min(1, max(0, nearest.1.overallDifference)))
                    * min(1, max(0, nearest.1.evidenceCoverage))
                let amount = min(max(0, maximumCoveragePenalty), similarity * max(0, maximumCoveragePenalty))
                if amount > 0 {
                    adjustments.append(StylingRankingAdjustment(
                        candidateID: candidate.id,
                        kind: .diversity,
                        amount: amount,
                        reason: "与已选搭配的已确认风格及造型特征相似；在规则质量窗口内应用有限覆盖惩罚。",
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
