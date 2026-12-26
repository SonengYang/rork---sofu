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
    var maximumCoveragePenalty: Double = 0.25
    /// Maximum feedback-only ranking penalty, in the same score units as weightedScore.
    /// Kept separate from the diversity cap and applied only inside the rule-quality band.
    var maximumFeedbackPenalty: Double = 0.25

    private var safeOverlapPenalty: Double { overlapPenalty.isFinite ? max(0, overlapPenalty) : 0.22 }
    private var safeRecentRepeatPenalty: Double { recentRepeatPenalty.isFinite ? max(0, recentRepeatPenalty) : 12 }
    private var safeQualityProtectionWindow: Double { qualityProtectionWindow.isFinite && qualityProtectionWindow >= 0 ? qualityProtectionWindow : 2.5 }
    private var safeMaximumCoveragePenalty: Double { maximumCoveragePenalty.isFinite && maximumCoveragePenalty >= 0 ? maximumCoveragePenalty : 0.25 }
    private var safeMaximumFeedbackPenalty: Double { maximumFeedbackPenalty.isFinite && maximumFeedbackPenalty >= 0 ? maximumFeedbackPenalty : 0.25 }

    private struct Selection {
        var candidates: [StylingCandidate]
        var audit: StylingRankingAudit
    }

    private struct RankedCandidate {
        let candidate: StylingCandidate
        let ruleBaseScore: Double
        let feedbackPenalty: Double
        let diversitySnapshot: StylingDiversitySimilarityCalculator.FeatureSnapshot?
        let nonReusableGarmentIDs: Set<String>
        let normalizedStyleDirection: String
    }

    func rank(
        _ candidates: [StylingCandidate],
        evaluations: [StylingEvaluation],
        request: StylingRequest,
        weights: StylingWeights
    ) -> [StylingCandidate] {
        select(candidates, evaluations: evaluations, request: request, weights: weights).candidates
    }

    private func select(
        _ candidates: [StylingCandidate],
        evaluations: [StylingEvaluation],
        request: StylingRequest,
        weights: StylingWeights
    ) -> Selection {
        let normalizedWeights = StylingWeights(values: weights.values)
        let evaluationByID = Dictionary(
            evaluations.map { ($0.candidateID, $0) },
            uniquingKeysWith: { first, _ in first }
        )

        // Eligibility remains the first gate. Cache only candidate-invariant rule
        // and feedback components; selected-look diversity is intentionally recomputed.
        var eligible: [RankedCandidate] = []
        eligible.reserveCapacity(candidates.count)
        for candidate in candidates {
            guard let evaluation = evaluationByID[candidate.id],
                  evaluation.isEligible,
                  !request.excludedOutfitSignatures.contains(candidate.signature) else {
                continue
            }
            let nonReusableIDs = Set(candidate.garmentIDs).subtracting(reusableGarmentIDs)
            let diversitySnapshot = candidate.diversityProfile.map {
                StylingDiversitySimilarityCalculator.makeSnapshot($0)
            }
            eligible.append(RankedCandidate(
                candidate: candidate,
                ruleBaseScore: ruleBaseScore(for: evaluation, weights: normalizedWeights),
                feedbackPenalty: feedbackPreferencePenalty(for: evaluation, weights: normalizedWeights),
                diversitySnapshot: diversitySnapshot,
                nonReusableGarmentIDs: nonReusableIDs,
                normalizedStyleDirection: normalized(candidate.styleDirection)
            ))
        }

        var selected: [RankedCandidate] = []
        selected.reserveCapacity(min(request.requestedLookCount, eligible.count))
        var selectedIDs = Set<String>()
        var adjustments: [StylingRankingAdjustment] = []

        // A candidate's diversity score changes after every greedy selection, so a
        // persistent heap would become stale. Use a bounded Top-1 scan per requested
        // result instead of sorting the complete remaining pool on every iteration.
        // This preserves the exact greedy objective while reducing each round from
        // O(n log n) ordering to O(n) selection.
        while selected.count < request.requestedLookCount && selected.count < eligible.count {
            var bestRuleScore: Double?
            for entry in eligible where !selectedIDs.contains(entry.candidate.id) {
                if bestRuleScore == nil || entry.ruleBaseScore > bestRuleScore! {
                    bestRuleScore = entry.ruleBaseScore
                }
            }
            guard let bestRuleScore else { break }

            var bestEntry: RankedCandidate?
            var bestSelectionScore = -Double.infinity
            for entry in eligible where !selectedIDs.contains(entry.candidate.id) {
                let score = selectionScore(
                    entry,
                    bestRuleScore: bestRuleScore,
                    selected: selected,
                    request: request
                )

                guard let currentBest = bestEntry else {
                    bestEntry = entry
                    bestSelectionScore = score
                    continue
                }

                if score != bestSelectionScore {
                    if score > bestSelectionScore {
                        bestEntry = entry
                        bestSelectionScore = score
                    }
                } else if entry.candidate.id < currentBest.candidate.id {
                    bestEntry = entry
                    bestSelectionScore = score
                }
            }

            guard let nextEntry = bestEntry else { break }
            let next = nextEntry.candidate
            appendAudit(
                for: nextEntry,
                selected: selected,
                request: request,
                bestRuleScore: bestRuleScore,
                into: &adjustments
            )
            selected.append(nextEntry)
            selectedIDs.insert(next.id)
        }

        return Selection(
            candidates: selected.map(\.candidate),
            audit: StylingRankingAudit(
                orderedCandidateIDs: selected.map { $0.candidate.id },
                adjustments: adjustments
            )
        )
    }

    private func selectionScore(
        _ entry: RankedCandidate,
        bestRuleScore: Double,
        selected: [RankedCandidate],
        request: StylingRequest
    ) -> Double {
        let candidate = entry.candidate
        let base = entry.ruleBaseScore
        let isQualityQualified = base >= bestRuleScore - safeQualityProtectionWindow
        let boundedFeedbackPenalty = isQualityQualified ? entry.feedbackPenalty : 0
        let overlap = selected.map {
            overlapRatio(entry.nonReusableGarmentIDs, $0.nonReusableGarmentIDs)
        }.max() ?? 0
        let overlapAdjustment = max(0, overlap * safeOverlapPenalty * 100)
        let repeatAdjustment = recentRepeatAdjustment(for: candidate, request: request)
        let styleAdjustment = selected.contains {
            $0.normalizedStyleDirection == entry.normalizedStyleDirection
        } ? 4.0 : 0.0
        let coverageAdjustment = isQualityQualified ? coveragePenalty(entry, selected: selected) : 0
        // Feedback is applied first, then the existing diversity adjustments. Both are
        // subtractive only; feedback is capped and neither channel changes eligibility.
        return base - boundedFeedbackPenalty - overlapAdjustment - repeatAdjustment - styleAdjustment - coverageAdjustment
    }

    /// Reconstructs the rule-only score by removing the feedback contribution that
    /// 09-04 already blended into weightedScore. This prevents double counting.
    private func ruleBaseScore(
        for evaluation: StylingEvaluation,
        weights: StylingWeights
    ) -> Double {
        let totalWeight = weights.values.sorted { $0.key.rawValue < $1.key.rawValue }.reduce(0) { $0 + $1.value }
        let safeWeightedScore = evaluation.weightedScore.isFinite && (0...100).contains(evaluation.weightedScore)
            ? evaluation.weightedScore : 50.0
        guard totalWeight > 0, let evidence = evaluation.feedbackEvidence, !evidence.isEmpty else { return safeWeightedScore }
        let feedbackContribution = evidence.reduce(0.0) { total, item in
            guard item.scoreDelta.isFinite, (-1.5...1.5).contains(item.scoreDelta) else { return total }
            return total + item.scoreDelta * (weights.values[item.dimension] ?? 0)
        } / totalWeight
        guard feedbackContribution.isFinite else { return safeWeightedScore }
        let adjusted = safeWeightedScore - feedbackContribution
        return adjusted.isFinite ? adjusted : safeWeightedScore
    }

    /// Negative feedback is a bounded subtractive preference signal. Positive feedback
    /// never adds a ranking reward; it only means no negative penalty is applied.
    private func feedbackPreferencePenalty(
        for evaluation: StylingEvaluation,
        weights: StylingWeights
    ) -> Double {
        let totalWeight = weights.values.sorted { $0.key.rawValue < $1.key.rawValue }.reduce(0) { $0 + $1.value }
        guard totalWeight > 0, let evidence = evaluation.feedbackEvidence else { return 0 }
        let weightedNegative = evidence.reduce(0.0) { total, item in
            guard item.scoreDelta.isFinite, (-1.5...1.5).contains(item.scoreDelta), item.scoreDelta < 0 else { return total }
            return total + (-item.scoreDelta) * (weights.values[item.dimension] ?? 0)
        } / totalWeight
        guard weightedNegative.isFinite else { return 0 }
        return min(safeMaximumFeedbackPenalty, max(0, weightedNegative))
    }

    /// Reuse the 08-01/08-02 evidence and similarity model. Similarity to the
    /// nearest selected look incurs a small penalty; unknown evidence is neutral.
    private func coveragePenalty(
        _ entry: RankedCandidate,
        selected: [RankedCandidate]
    ) -> Double {
        guard !selected.isEmpty, let snapshot = entry.diversitySnapshot else { return 0 }
        let comparisons = selected.compactMap { prior -> StylingDiversitySimilarity? in
            guard let priorSnapshot = prior.diversitySnapshot else { return nil }
            let result = StylingDiversitySimilarityCalculator.compare(snapshot, priorSnapshot)
            return result.hasComparableEvidence ? result : nil
        }
        guard let nearest = comparisons.min(by: { $0.overallDifference < $1.overallDifference }) else { return 0 }
        let groundedSimilarity = (1 - min(1, max(0, nearest.overallDifference)))
            * min(1, max(0, nearest.evidenceCoverage))
        return min(safeMaximumCoveragePenalty, groundedSimilarity * safeMaximumCoveragePenalty)
    }

    private func recentRepeatAdjustment(
        for candidate: StylingCandidate,
        request: StylingRequest
    ) -> Double {
        request.recentOutfitSignatures.contains(candidate.signature)
            ? safeRecentRepeatPenalty : 0
    }

    private func appendAudit(
        for entry: RankedCandidate,
        selected: [RankedCandidate],
        request: StylingRequest,
        bestRuleScore: Double,
        into adjustments: inout [StylingRankingAdjustment]
    ) {
        let candidate = entry.candidate
        let ruleScore = entry.ruleBaseScore
        let isQualityQualified = ruleScore >= bestRuleScore - safeQualityProtectionWindow
        let feedbackPenalty = isQualityQualified ? entry.feedbackPenalty : 0
        if feedbackPenalty > 0 {
            adjustments.append(StylingRankingAdjustment(
                candidateID: candidate.id,
                kind: .feedbackPreference,
                amount: feedbackPenalty,
                reason: "负向用户偏好作为独立软证据先于多样性调整应用；仅在规则质量带宽内生效，惩罚上限为 \\(safeMaximumFeedbackPenalty) 分；正向偏好不产生排序奖励。"
            ))
        }
        let repeatAdjustment = recentRepeatAdjustment(for: candidate, request: request)
        if request.recentOutfitSignatures.contains(candidate.signature) {
            adjustments.append(StylingRankingAdjustment(
                candidateID: candidate.id,
                kind: .recentRepeat,
                amount: repeatAdjustment,
                reason: "该组合出现在近期搭配记录中；按 08-02 基线应用近期重复软惩罚。"
            ))
        }
        if let mostSimilar = selected.map({ prior in
            (prior, overlapRatio(entry.nonReusableGarmentIDs, prior.nonReusableGarmentIDs))
        }).max(by: { $0.1 < $1.1 }), mostSimilar.1 > 0 {
            let amount = max(0, mostSimilar.1 * safeOverlapPenalty * 100)
            adjustments.append(StylingRankingAdjustment(
                candidateID: candidate.id,
                kind: .similarity,
                amount: amount,
                reason: "与已选搭配存在核心单品重合；按 08-02 基线应用重合软惩罚。",
                comparedCandidateID: mostSimilar.0.candidate.id
            ))
        }
        if let sameDirection = selected.first(where: {
            $0.normalizedStyleDirection == entry.normalizedStyleDirection
        }) {
            adjustments.append(StylingRankingAdjustment(
                candidateID: candidate.id,
                kind: .repeatedStyleDirection,
                amount: 4,
                reason: "记录相同风格方向信号；实际排序仅采用轻量软调整。",
                comparedCandidateID: sameDirection.candidate.id
            ))
        }
        if let snapshot = entry.diversitySnapshot {
            let comparisons = selected.compactMap { prior -> (RankedCandidate, StylingDiversitySimilarity)? in
                guard let priorSnapshot = prior.diversitySnapshot else { return nil }
                let result = StylingDiversitySimilarityCalculator.compare(snapshot, priorSnapshot)
                return result.hasComparableEvidence ? (prior, result) : nil
            }
            if let nearest = comparisons.min(by: { $0.1.overallDifference < $1.1.overallDifference }) {
                let similarity = (1 - min(1, max(0, nearest.1.overallDifference)))
                    * min(1, max(0, nearest.1.evidenceCoverage))
                let amount = min(safeMaximumCoveragePenalty, similarity * safeMaximumCoveragePenalty)
                if amount > 0 {
                    adjustments.append(StylingRankingAdjustment(
                        candidateID: candidate.id,
                        kind: .diversity,
                        amount: amount,
                        reason: "与已选搭配的已确认风格及造型特征相似；在规则质量窗口内应用有限覆盖惩罚。",
                        comparedCandidateID: nearest.0.candidate.id
                    ))
                }
            }
        }
    }

    private func overlapRatio(_ a: Set<String>, _ b: Set<String>) -> Double {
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
        let result = select(candidates, evaluations: evaluations, request: request, weights: weights)
        return StylingRankingResult(candidates: result.candidates, audit: result.audit)
    }
}
