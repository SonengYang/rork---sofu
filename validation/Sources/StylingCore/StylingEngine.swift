import Foundation

/// Orchestrates the new styling pipeline without depending on the legacy recommendation engine.
/// The caller supplies normalized wardrobe facts and can later inject AI-backed generators
/// or visual evaluators through the same protocols.
struct StylingEngine: Sendable {
    var generator: any StylingCandidateGenerating
    var evaluator: any StylingCandidateEvaluating
    var ranker: any StylingCandidateRanking
    var weights: StylingWeights

    init(
        generator: any StylingCandidateGenerating = StylingCandidateGenerator(),
        evaluator: any StylingCandidateEvaluating = StylingRuleEvaluator(),
        ranker: any StylingCandidateRanking = StylingCandidateRanker(),
        weights: StylingWeights = StylingWeights()
    ) {
        self.generator = generator
        self.evaluator = evaluator
        self.ranker = ranker
        self.weights = weights
    }

    func recommend(
        garments: [StylingGarment],
        preferences: StylingPreferenceProfile,
        body: BodyProportionProfile? = nil,
        request: StylingRequest,
        principles: [StylePrinciple] = []
    ) async throws -> StylingEngineResult {
        let effectivePrinciples = principles.isEmpty ? request.stylePrinciples : principles
        let generated = try await generator.generate(
            garments: garments,
            preferences: preferences,
            body: body,
            request: request,
            principles: effectivePrinciples
        )

        // Run the exact existing hard-constraint checker before expensive scoring.
        // Only .hard findings reject a candidate; soft/advisory weather, material,
        // comfort and style signals remain in the evaluator as non-blocking guidance.
        let eligibleCandidates = StylingCandidatePreFilter.eligibleCandidates(
            generated,
            garments: garments,
            preferences: preferences,
            request: request
        )

        var evaluationRequest = request
        evaluationRequest.stylePrinciples = effectivePrinciples
        var evaluations: [StylingEvaluation] = []
        evaluations.reserveCapacity(eligibleCandidates.count)
        var explainedCandidates = eligibleCandidates
        let ruleEvaluationContext = evaluator is StylingRuleEvaluator
            ? StylingRuleEvaluationContext(garments: garments)
            : nil
        for (index, candidate) in eligibleCandidates.enumerated() {
            var evaluation: StylingEvaluation
            if let ruleEvaluator = evaluator as? StylingRuleEvaluator,
               let ruleEvaluationContext {
                evaluation = try await ruleEvaluator.evaluate(
                    candidate,
                    garments: garments,
                    preferences: preferences,
                    body: body,
                    request: evaluationRequest,
                    context: ruleEvaluationContext
                )
            } else {
                evaluation = try await evaluator.evaluate(
                    candidate,
                    garments: garments,
                    preferences: preferences,
                    body: body,
                    request: evaluationRequest
                )
            }
            evaluation.dimensionScores = evaluation.dimensionScores.map { StylingDimensionScore(dimension: $0.dimension, score: $0.score, confidence: $0.confidence, explanation: $0.explanation) }
            let normalizedWeights = StylingWeights(values: weights.values).values
            let totalWeight = normalizedWeights.sorted { $0.key.rawValue < $1.key.rawValue }.reduce(0) { $0 + $1.value }
            if totalWeight > 0 {
                evaluation.weightedScore = evaluation.hasHardViolation ? 0 : evaluation.dimensionScores.reduce(0) { $0 + $1.score * (normalizedWeights[$1.dimension] ?? 0) } / totalWeight
            } else if !evaluation.weightedScore.isFinite { evaluation.weightedScore = 50.0 }
            explainedCandidates[index].explanation = evaluation.reason ?? candidate.explanation
            evaluations.append(evaluation)
        }

        var effectiveRanker = ranker
        if var standard = ranker as? StylingCandidateRanker {
            standard.reusableGarmentIDs = Set(garments.filter {
                [.shoes, .bag, .accessory].contains($0.role)
            }.map(\.id)).union(request.preferredGarmentIDs)
            effectiveRanker = standard
        }
        let rankingResult: StylingRankingResult
        if let standardRanker = effectiveRanker as? StylingCandidateRanker {
            rankingResult = standardRanker.rankWithAudit(
                explainedCandidates,
                evaluations: evaluations,
                request: request,
                weights: weights
            )
        } else {
            rankingResult = StylingRankingResult(
                candidates: effectiveRanker.rank(
                    explainedCandidates,
                    evaluations: evaluations,
                    request: request,
                    weights: weights
                ),
                audit: StylingRankingAudit(orderedCandidateIDs: [], adjustments: [])
            )
        }
        let ranked = rankingResult.candidates
        let selectedIDs = Set(ranked.map(\.id))
        let evaluationByID = Dictionary(
            evaluations.map { ($0.candidateID, $0) },
            uniquingKeysWith: { first, _ in first }
        )
        let adjustmentsByCandidateID = Dictionary(
            grouping: rankingResult.audit.adjustments,
            by: \.candidateID
        )
        let rankedEvaluations = ranked.compactMap { evaluationByID[$0.id] }

        var diagnostics: [String] = []
        if !request.preferredGarmentIDs.isEmpty {
            let usableIDs = Set(garments.filter {
                $0.isOwned && $0.isCategoryKnown && $0.availability == .available && !$0.isMutedByUser &&
                !request.excludedGarmentIDs.contains($0.id) &&
                !preferences.explicitlyAvoidedGarmentIDs.contains($0.id)
            }.map(\.id))
            let unavailableRequired = request.preferredGarmentIDs.subtracting(usableIDs)
            if !unavailableRequired.isEmpty {
                diagnostics.append("你指定的单品当前不可用或不在衣橱中，因此没有擅自替换。")
            }
        }
        if generated.isEmpty && diagnostics.isEmpty { diagnostics.append("当前衣橱中没有足够的可用单品组成搭配。") }
        if !generated.isEmpty && ranked.isEmpty { diagnostics.append("候选均未通过硬性约束，未输出不安全或不可用的搭配。") }
        if ranked.count < request.requestedLookCount {
            diagnostics.append("可用候选少于请求数量；系统不会为了凑数输出低质量搭配。")
        }
        if !selectedIDs.isEmpty { diagnostics.append("本次由新版确定性造型引擎生成；尚未调用 AI 视觉评价。") }

        return StylingEngineResult(
            requestID: request.requestID,
            candidates: ranked,
            evaluations: rankedEvaluations,
            diagnostics: diagnostics,
            usedFallback: false,
            rankingAudit: rankingResult.audit,
            recommendationReasons: Dictionary(uniqueKeysWithValues: ranked.compactMap { candidate in
                guard let evaluation = evaluationByID[candidate.id] else { return nil }
                let adjustments = adjustmentsByCandidateID[candidate.id] ?? []
                return (candidate.id, StylingRecommendationReasonGenerator.generate(
                    candidate: candidate, evaluation: evaluation,
                    rankingAdjustments: adjustments, request: evaluationRequest
                ))
            })
        )
    }
}
