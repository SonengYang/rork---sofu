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
        try Task.checkCancellation()
        let search = try await generator.generateWithFeedback(
            garments: garments,
            preferences: preferences,
            body: body,
            request: request,
            principles: principles
        )

        try Task.checkCancellation()
        var generated = search.candidates
        var evaluations: [StylingEvaluation] = []
        evaluations.reserveCapacity(generated.count)
        let defaults = StylingWeights()
        let effectiveWeights = weights.values.values.contains { $0 > 0 } ? weights : defaults
        // Stable declaration order breaks equal-weight ties.
        let emphasis = effectiveWeights == defaults ? nil : StylingScoreDimension.allCases.max {
            (effectiveWeights.values[$0] ?? 0) < (effectiveWeights.values[$1] ?? 0)
        }
        // Reuse one request-local index for scoring and hard checks. Custom
        // evaluators still receive the original wardrobe in its original order.
        let rules = evaluator as? StylingRuleEvaluator
        let index = rules.map { _ in
            Dictionary(garments.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        }
        func evaluate(_ candidate: StylingCandidate) async throws -> StylingEvaluation {
            try Task.checkCancellation()
            if let rules, let index {
                return rules.evaluate(candidate, byID: index, preferences: preferences,
                                      body: body, request: request, weights: effectiveWeights)
            }
            return try await evaluator.evaluate(
                candidate,
                garments: garments,
                preferences: preferences,
                body: body,
                request: request,
                weights: effectiveWeights
            )
        }
        for candidate in generated {
            evaluations.append(try await evaluate(candidate))
        }
        // Only the final slot was contested. Let the normal ranker compare
        // both scores if the replacement has a constraint or comfort issue.
        if let reserve = search.reserve, let last = evaluations.last,
           !last.isEligible || last.findings.contains(where: { $0.severity == .soft }) {
            evaluations.append(try await evaluate(reserve))
            generated.append(reserve)
        }

        try Task.checkCancellation()
        var effectiveRanker = ranker
        if var standard = ranker as? StylingCandidateRanker {
            if let index, index.count == garments.count {
                standard.garmentsByID = index
            }
            standard.reusableGarmentIDs = Set(garments.filter {
                [.shoes, .bag, .accessory].contains($0.role)
            }.map(\.id)).union(request.preferredGarmentIDs)
            if !request.excludedOutfitSignatures.isEmpty {
                standard.rolesByID = Dictionary(grouping: garments, by: \.id).compactMapValues {
                    $0.count == 1 ? $0.first?.role : nil
                }
            }
            effectiveRanker = standard
        }
        let ranked = Array(effectiveRanker.rank(
            generated,
            evaluations: evaluations,
            request: request
        ).prefix(search.candidates.count))
        try Task.checkCancellation()
        let selectedIDs = Set(ranked.map(\.id))
        let rankedEvaluations = ranked.compactMap { candidate in
            evaluations.first { $0.candidateID == candidate.id }
        }

        var diagnostics: [String] = []
        if !request.preferredGarmentIDs.isEmpty {
            let usableIDs = Set(garments.filter {
                $0.isOwned && $0.availability == .available && !$0.isMutedByUser &&
                !request.excludedGarmentIDs.contains($0.id) &&
                !preferences.explicitlyAvoidedGarmentIDs.contains($0.id)
            }.map(\.id))
            let unavailableRequired = request.preferredGarmentIDs.subtracting(usableIDs)
            if !unavailableRequired.isEmpty {
                diagnostics.append(lockMessage(unavailableRequired, garments: garments))
            }
        }
        if generated.isEmpty && diagnostics.isEmpty {
            diagnostics.append(search.emptyReason ?? "暂时没有找到合适的搭配，可以调整搭配条件后再试。")
        }
        if !generated.isEmpty && ranked.isEmpty && diagnostics.isEmpty {
            diagnostics.append("暂时没有符合当前条件的搭配，可以换一件单品再试。")
        }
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
            explanationDimension: emphasis
        )
    }

    private func lockMessage(_ unavailable: Set<String>, garments: [StylingGarment]) -> String {
        let fallback = "你指定的单品当前不可用，请检查衣橱状态或重新选择。"
        guard unavailable.count == 1, let id = unavailable.first else { return fallback }
        let matches = garments.filter { $0.id == id }
        guard !matches.isEmpty else { return "你指定的单品当前不可用，在衣橱里找不到它。请重新选择。" }
        guard matches.count == 1, let item = matches.first, item.isOwned else { return fallback }
        switch item.availability {
        case .dirty: return "你指定的单品当前不可用，已标记为待洗。可以换一件再试。"
        case .washing: return "你指定的单品当前不可用，正在洗护中。可以换一件再试。"
        case .stored: return "你指定的单品当前不可用，已收纳。请检查收纳状态或换一件。"
        default: return fallback
        }
    }
}
