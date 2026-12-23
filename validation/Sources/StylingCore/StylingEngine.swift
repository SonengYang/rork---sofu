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
        for (index, candidate) in eligibleCandidates.enumerated() {
            var evaluation = try await evaluator.evaluate(
                candidate,
                garments: garments,
                preferences: preferences,
                body: body,
                request: evaluationRequest
            )
            let totalWeight = weights.values.values.reduce(0, +)
            if totalWeight > 0 {
                evaluation.weightedScore = evaluation.hasHardViolation ? 0 : evaluation.dimensionScores.reduce(0) {
                    $0 + $1.score * (weights.values[$1.dimension] ?? 0)
                } / totalWeight
            }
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
        let rankedEvaluations = ranked.compactMap { candidate in
            evaluations.first { $0.candidateID == candidate.id }
        }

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
                guard let evaluation = evaluations.first(where: { $0.candidateID == candidate.id }) else { return nil }
                let reasons = evaluation.dimensionScores.compactMap { dimensionScore -> StylingReasonEvidence? in
                    guard dimensionScore.confidence >= 0.5,
                          !dimensionScore.explanation.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return nil }
                    let domain: StylingEvidenceDomain
                    switch dimensionScore.dimension {
                    case .personalStyle: domain = .personalPreference
                    case .proportion: domain = .bodyProfile
                    case .lifestyleFit, .occasionFit, .practicality: domain = .sceneEnvironment
                    case .diversity: domain = .recommendationHistory
                    case .visualHarmony, .materialHarmony, .wardrobeDiscovery, .simplicity: domain = .wardrobeFacts
                    }
                    return StylingReasonEvidence(
                        dimension: dimensionScore.dimension,
                        score: dimensionScore.score,
                        confidence: dimensionScore.confidence,
                        explanation: dimensionScore.explanation,
                        evidenceDomain: domain,
                        supportingGarmentIDs: candidate.garmentIDs
                    )
                }
                return (candidate.id, reasons)
            })
        )
    }
}
