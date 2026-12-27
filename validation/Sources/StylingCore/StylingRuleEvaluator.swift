/// Read-only projection used only by soft preference matching.
/// The name remains an identity field; garmentKind is retained only when its evidence is confirmed.
/// Other descriptive garment facts require their legacy evidence key to be confirmed.
private func confirmedPreferenceFacts(_ source: StylingGarment) -> StylingGarment {
    var garment = source
    if !StylingAttributeConfirmation.isConfirmed("kind", for: source) { garment.garmentKind = nil }
    if !StylingAttributeConfirmation.isConfirmed("styleName", for: source) { garment.styleName = nil }
    if !StylingAttributeConfirmation.isConfirmed("silhouette", for: source) { garment.silhouette = nil }
    if !StylingAttributeConfirmation.isConfirmed("fit", for: source) {
        garment.fit = nil
        garment.fitExtreme = nil
    }
    if !StylingAttributeConfirmation.isConfirmed("fabric", for: source) { garment.fabric = nil }
    if !StylingAttributeConfirmation.isConfirmed("materialFeel", for: source) { garment.materialFeel = nil }
    if !StylingAttributeConfirmation.isConfirmed("colorName", aliases: StylingAttributeConfirmation.canonicalAliases(for: "colorName"), for: source) {
        garment.colorFamily = nil
    }
    if !StylingAttributeConfirmation.isConfirmed("style", for: source) { garment.styleCues = [] }
    if !StylingAttributeConfirmation.isConfirmed("tags", for: source) { garment.legacyTags = [] }
    if !StylingAttributeConfirmation.isConfirmed("formality", for: source) { garment.formality = nil }
    if !StylingAttributeConfirmation.isConfirmed("structure", for: source) { garment.structure = nil }
    if !StylingAttributeConfirmation.isConfirmed("sheen", for: source) { garment.sheen = nil }
    if !StylingAttributeConfirmation.isConfirmed("knit", for: source) { garment.knit = nil }
    return garment
}

import Foundation

/// Confirmed projection for legacy StylePrinciple relationships; name remains, while garmentKind is confirmation-gated.
private func confirmedRelationshipFacts(_ source: StylingGarment) -> StylingGarment {
    var g = source
    if !StylingAttributeConfirmation.isConfirmed("kind", for: source) { g.garmentKind = nil }
    if !StylingAttributeConfirmation.isConfirmed("color", aliases: StylingAttributeConfirmation.canonicalAliases(for: "color"), for: source) { g.colorHex = nil; g.colorFamily = nil; g.colorTone = nil }
    if !StylingAttributeConfirmation.isConfirmed("silhouette", for: source) { g.silhouette = nil }
    if !StylingAttributeConfirmation.isConfirmed("fit", for: source) { g.fit = nil }
    if !StylingAttributeConfirmation.isConfirmed("length", for: source) { g.length = nil }
    if !StylingAttributeConfirmation.isConfirmed("fabric", for: source) { g.fabric = nil }
    if !StylingAttributeConfirmation.isConfirmed("materialFeel", for: source) { g.materialFeel = nil }
    if !StylingAttributeConfirmation.isConfirmed("structure", for: source) { g.structure = nil }
    if !StylingAttributeConfirmation.isConfirmed("sheen", for: source) { g.sheen = nil }
    if !StylingAttributeConfirmation.isConfirmed("knit", for: source) { g.knit = nil }
    if !StylingAttributeConfirmation.isConfirmed("waistRise", for: source) { g.waistRise = nil }
    if !StylingAttributeConfirmation.isConfirmed("legLength", for: source) { g.legLength = nil }
    if !StylingAttributeConfirmation.isConfirmed("coatLength", for: source) { g.coatLength = nil }
    if !StylingAttributeConfirmation.isConfirmed("styleName", for: source) { g.styleName = nil }
    if !StylingAttributeConfirmation.isConfirmed("style", for: source) { g.styleCues = [] }
    if !StylingAttributeConfirmation.isConfirmed("tags", for: source) { g.legacyTags = [] }
    if !StylingAttributeConfirmation.isConfirmed("thickness", for: source) { g.thickness = nil }
    return g
}



/// Request-scoped immutable facts shared by every candidate evaluation.
/// It caches only wardrobe-invariant lookup/feature data; candidate scores,
/// constraints, evidence, and selected-look adjustments are always recomputed.
struct StylingRuleEvaluationContext: Sendable {
    let garmentsByID: [String: StylingGarment]
    let rawFactsByGarmentID: [String: String]
    let normalizedIdentityFactsByGarmentID: [String: String]

    init(garments: [StylingGarment]) {
        garmentsByID = Dictionary(garments.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        rawFactsByGarmentID = Dictionary(garments.map { garment in
            let observed = confirmedPreferenceFacts(garment)
            // name and garmentKind remain identity identifiers; all descriptive facts are gated.
            let facts = ([observed.name, observed.garmentKind, observed.styleName, observed.silhouette,
                          observed.fit, observed.fabric, observed.materialFeel, observed.colorFamily]
                .compactMap { $0 } + observed.styleCues + (observed.legacyTags ?? [])).joined(separator: " ")
            return (garment.id, facts)
        }, uniquingKeysWith: { first, _ in first })
        normalizedIdentityFactsByGarmentID = Dictionary(garments.map { garment in
            let observed = confirmedPreferenceFacts(garment)
            let facts = ([observed.name, observed.garmentKind, observed.styleName, observed.silhouette,
                          observed.fit, observed.fabric, observed.materialFeel, observed.colorFamily]
                .compactMap { $0 } + observed.styleCues + (observed.legacyTags ?? [])).map {
                    $0.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
                }.joined(separator: " ")
            return (garment.id, facts)
        }, uniquingKeysWith: { first, _ in first })
    }

    func selectedGarments(for candidate: StylingCandidate) -> [StylingGarment] {
        candidate.garmentIDs.compactMap { garmentsByID[$0] }
    }

    func rawFacts(for garment: StylingGarment) -> String {
        rawFactsByGarmentID[garment.id] ?? ""
    }

    func normalizedIdentityFacts(for garment: StylingGarment) -> String {
        normalizedIdentityFactsByGarmentID[garment.id] ?? ""
    }
}

/// A transparent, deterministic first-pass evaluator. Scores are decision support,
/// not claims of objective beauty. Unknown facts receive neutral treatment.
struct StylingRuleEvaluator: StylingCandidateEvaluating {
    func evaluate(
        _ candidate: StylingCandidate,
        garments: [StylingGarment],
        preferences: StylingPreferenceProfile,
        body: BodyProportionProfile?,
        request: StylingRequest
    ) async throws -> StylingEvaluation {
        try await evaluate(
            candidate,
            garments: garments,
            preferences: preferences,
            body: body,
            request: request,
            context: StylingRuleEvaluationContext(garments: garments)
        )
    }

    func evaluate(
        _ candidate: StylingCandidate,
        garments: [StylingGarment],
        preferences: StylingPreferenceProfile,
        body: BodyProportionProfile?,
        request: StylingRequest,
        context: StylingRuleEvaluationContext
    ) async throws -> StylingEvaluation {
        let byID = context.garmentsByID
        let selected = context.selectedGarments(for: candidate)
        let findings = StylingHardConstraintChecker.inspect(
            candidate,
            garments: garments,
            garmentByID: byID,
            preferences: preferences,
            request: request
        )

        var scores: [StylingDimensionScore] = [
            score(.personalStyle, personalStyle(candidate, garments: selected, preferences: preferences, request: request, context: context)),
            score(.visualHarmony, visualHarmony(selected, candidate: candidate, request: request)),
            score(.materialHarmony, materialHarmony(selected, candidate: candidate, request: request)),
            score(.proportion, proportion(candidate, garments: selected, body: body, request: request)),
            score(.lifestyleFit, lifestyleFit(selected, context: request.lifestyle, sceneEnvironment: request.sceneEnvironment)),
            score(.occasionFit, occasionFit(selected, occasion: request.lifestyle.occasion, sceneEnvironment: request.sceneEnvironment)),
            score(.practicality, practicality(selected, context: request.lifestyle, sceneEnvironment: request.sceneEnvironment)),
            score(.wardrobeDiscovery, wardrobeDiscovery(candidate, garments: selected)),
            score(.simplicity, simplicity(selected)),
            score(.diversity, request.recentOutfitSignatures.contains(candidate.signature) ? (0, "最近已经推荐过这套组合。", 0.9) : (75, "与近期搭配记录没有完全重复。", 0.55))
        ]

        let anchorPrinciples = request.stylePrinciples.filter {
            candidate.principleIDs.contains($0.id) ||
                (candidate.principleIDs.isEmpty && normalized($0.family) == normalized(candidate.styleDirection))
        }
        let anchorEvidence = StylingAnchorEvaluator.evidence(
            for: anchorPrinciples,
            candidate: candidate,
            garments: selected,
            preferences: preferences
        )
        let preferenceAnchorBonus = anchorPrinciples.map {
            StylingAnchorEvaluator.anchorBonus(for: $0, preferences: preferences)
        }.max() ?? 0
        if preferenceAnchorBonus > 0,
           let index = scores.firstIndex(where: { $0.dimension == .personalStyle }) {
            let current = scores[index]
            scores[index] = StylingDimensionScore(
                dimension: current.dimension,
                score: clamp(current.score + preferenceAnchorBonus),
                confidence: max(current.confidence, 0.65),
                explanation: current.explanation + String(format: "；锚点风格偏好命中，依据个人画像权重增加 +%.2f 分（软偏好）", preferenceAnchorBonus)
            )
        }
        for dimension in [StylingScoreDimension.visualHarmony, .materialHarmony, .proportion, .occasionFit, .simplicity] {
            let evidence = anchorEvidence.filter { $0.dimension == dimension }
            guard !evidence.isEmpty, let index = scores.firstIndex(where: { $0.dimension == dimension }) else { continue }
            let current = scores[index]
            let anchorMean = evidence.reduce(0.0) { $0 + $1.score } / Double(evidence.count)
            let blended = current.score * 0.8 + anchorMean * 0.2
            let explanation = evidence.prefix(2).map(\.explanation).joined(separator: "；")
            scores[index] = StylingDimensionScore(
                dimension: current.dimension,
                score: clamp(blended),
                confidence: max(current.confidence, evidence.map(\.confidence).max() ?? current.confidence),
                explanation: current.explanation + "；锚点结构化依据参与评价：" + explanation
            )
        }

        let styleBookEvidence = StylingStyleBookEvaluator.evaluate(
            garments: selected, body: body, request: request
        )
        for dimension in [StylingScoreDimension.visualHarmony, .materialHarmony, .proportion, .occasionFit, .simplicity, .practicality] {
            let evidence = styleBookEvidence.filter { $0.dimension == dimension && $0.score != nil }
            guard !evidence.isEmpty, let index = scores.firstIndex(where: { $0.dimension == dimension }) else { continue }
            let values = evidence.compactMap(\.score)
            guard !values.isEmpty else { continue }
            let mean = values.reduce(0, +) / Double(values.count)
            let confidence = evidence.map(\.confidence).max() ?? 0
            let blend = min(0.2, 0.12 + confidence * 0.08)
            let current = scores[index]
            scores[index] = StylingDimensionScore(
                dimension: dimension, score: current.score * (1 - blend) + mean * blend,
                confidence: max(current.confidence, confidence),
                explanation: current.explanation + "；StyleBook：" + evidence.prefix(3).map(\.guidance).joined(separator: "；")
            )
        }

        let styleProfileEvidence = personalProfileEvidence(
            candidate, garments: selected, preferences: preferences, context: context
        )
        if !styleProfileEvidence.isEmpty,
           let index = scores.firstIndex(where: { $0.dimension == .personalStyle }) {
            // StyleTrack and StyleDNA family weights are already represented in the base
            // preferred-style score. An anchor styleId can reference that same DNA family.
            // Keep those records as traceable evidence, but do not award the same signal twice.
            let preferredFamilies = Set(preferences.preferredStyleFamilies.map(normalized))
            let anchoredStyleIDs = Set(anchorEvidence
                .filter { $0.dimension == .personalStyle && $0.parameterKey == "styleFamilyWeights" }
                .map { normalized($0.expectedValue) })
            let deduplicatedDelta = styleProfileEvidence.reduce(0.0) { total, item in
                let isStyleFamilySignal = item.id == "profile-history-style-track" ||
                    item.id == "profile-dna-family-weight"
                let signalKey = normalized(item.matchedFacts.first ?? "")
                if isStyleFamilySignal &&
                    (preferredFamilies.contains(signalKey) || anchoredStyleIDs.contains(signalKey)) {
                    return total
                }
                return total + item.scoreDelta
            }
            let delta = min(10, max(-10, deduplicatedDelta))
            let current = scores[index]
            scores[index] = StylingDimensionScore(
                dimension: current.dimension, score: clamp(current.score + delta),
                confidence: max(current.confidence, styleProfileEvidence.map(\.confidence).max() ?? current.confidence),
                explanation: current.explanation + "；个人画像权重：" +
                    styleProfileEvidence.prefix(5).map(\.explanation).joined(separator: "；")
            )
        }

        let outfitAestheticEvidence = StylingOutfitAestheticEvaluator.evaluate(
            candidate: candidate,
            garments: selected,
            body: body,
            preferences: preferences,
            profileEvidence: styleProfileEvidence
        )
        // Whole-outfit evidence is a small, explainable supplement to existing dimension scores.
        // It never changes eligibility, hard findings, or the independent profile soft-preference rules.
        for dimension in [StylingScoreDimension.visualHarmony, .materialHarmony, .proportion] {
            let evidence = outfitAestheticEvidence.filter { $0.dimension == dimension && $0.score != nil }
            guard !evidence.isEmpty, let index = scores.firstIndex(where: { $0.dimension == dimension }) else { continue }
            let values = evidence.compactMap(\.score)
            let mean = values.reduce(0, +) / Double(values.count)
            let confidence = evidence.map(\.confidence).max() ?? 0
            let current = scores[index]
            scores[index] = StylingDimensionScore(
                dimension: dimension,
                score: clamp(current.score * 0.92 + mean * 0.08),
                confidence: max(current.confidence, confidence),
                explanation: current.explanation + "；整套造型关系："
                    + evidence.map(\.explanation).joined(separator: "；")
            )
        }

        let feedbackEvidence = StylingFeedbackLearner.evaluationEvidence(
            from: request.feedbackLearningResult, candidate: candidate,
            garments: selected, scene: request.lifestyle.occasion
        )
        for evidence in feedbackEvidence {
            guard let index = scores.firstIndex(where: { $0.dimension == evidence.dimension }) else { continue }
            let current = scores[index]
            scores[index] = StylingDimensionScore(
                dimension: current.dimension, score: clamp(current.score + evidence.scoreDelta),
                confidence: max(current.confidence, evidence.confidence),
                explanation: current.explanation + "；独立用户反馈证据：" + evidence.explanation
            )
        }

        let personalFitEvidence = StylingPersonalFitEvaluator.evaluate(
            garments: selected,
            body: body,
            preferences: preferences
        )

        let weights = StylingWeights().values
        let totalWeight = scores.reduce(0.0) { $0 + (weights[$1.dimension] ?? 0) }
        let weighted = totalWeight > 0
            ? scores.reduce(0.0) { $0 + $1.score * (weights[$1.dimension] ?? 0) } / totalWeight
            : scores.map(\.score).reduce(0, +) / Double(max(1, scores.count))

        var suggestions: [String] = []
        if findings.contains(where: { $0.code == "reinterpret_oversized_fit" }) {
            suggestions.append("检查宽松单品是否能通过自然垂坠、袖口整理或下装比例形成有意廓形。")
        }
        if findings.contains(where: { $0.severity == .soft }) {
            suggestions.append("检查天气、活动和舒适度问题；优先通过替换单品或增加合适层次解决。")
        }
        if selected.count > 5 {
            suggestions.append("尝试减少非必要单品，让整体更自然。")
        }

        let fieldConfidences = selected.flatMap { garment in
            garment.fieldConfidence.keys.sorted().compactMap { key in
                garment.fieldConfidence[key].map { value in
                    value.isFinite ? min(1, max(0, value)) : 0
                }
            }
        }
        let confidence = fieldConfidences.isEmpty
            ? 0.45
            : min(0.95, max(0.35, 0.35 + fieldConfidences.reduce(0, +) / Double(fieldConfidences.count) * 0.6))

        return StylingEvaluation(
            candidateID: candidate.id,
            findings: findings,
            dimensionScores: scores,
            weightedScore: findings.contains(where: { $0.severity == .hard }) ? 0 : weighted,
            confidence: confidence,
            revisionSuggestions: suggestions,
            // Reason text is descriptive output: pass only confirmed relationship facts.
            // Identity fields (name/garmentKind) remain unchanged by the projection.
            reason: outfitReason(candidate, garments: selected.map(confirmedRelationshipFacts)),
            anchorEvidence: anchorEvidence,
            styleBookEvidence: styleBookEvidence,
            styleProfileEvidence: styleProfileEvidence,
            outfitAestheticEvidence: outfitAestheticEvidence,
            personalFitEvidence: personalFitEvidence,
            feedbackEvidence: feedbackEvidence
        )
    }

    private func score(_ dimension: StylingScoreDimension, _ result: (Double, String, Double)) -> StylingDimensionScore {
        StylingDimensionScore(
            dimension: dimension,
            score: result.0,
            confidence: result.2,
            explanation: result.1
        )
    }

    private func personalStyle(
        _ candidate: StylingCandidate,
        garments: [StylingGarment],
        preferences: StylingPreferenceProfile,
        request: StylingRequest,
        context: StylingRuleEvaluationContext
    ) -> (Double, String, Double) {
        let preferenceGarments = garments.map(confirmedPreferenceFacts)
        let preferred = preferences.preferredStyleFamilies.map(normalized)
        let disliked = preferences.dislikedStyleFamilies.map(normalized)
        let direction = normalized(candidate.styleDirection)
        if disliked.contains(direction) { return (25, "该风格方向与用户明确表达的不喜欢偏好冲突。", 0.9) }
        if !request.preferredGarmentIDs.isDisjoint(with: Set(candidate.garmentIDs)) {
            return (98, "优先使用了用户本次指定的单品。", 0.95)
        }
        var score = 75.0
        var reasons: [String] = []
        var confidence = 0.35
        if preferred.contains(direction) {
            score += 16
            reasons.append("造型方向符合用户偏好的风格")
            confidence = max(confidence, 0.9)
        } else if !preferred.isEmpty {
            let matches = preferenceGarments.flatMap(\.styleCues).filter { preferred.contains(normalized($0)) }.count
            if matches > 0 { score += 7; reasons.append("单品中保留了用户偏好的风格线索"); confidence = max(confidence, 0.7) }
        }
        let identityTerms = (preferences.styleDNAKeep ?? []) + (preferences.styleDNASignatures ?? [])
        let identityMatches = garments.filter { garment in
            let facts = context.normalizedIdentityFacts(for: garment)
            return identityTerms.contains { term in let key = normalized(term); return !key.isEmpty && facts.contains(key) }
        }.count
        if identityMatches > 0 { score += min(10, Double(identityMatches) * 3); reasons.append("保留了个人风格档案中的标志性穿法或元素"); confidence = max(confidence, 0.7) }
        if let taste = tasteAffinity(preferenceGarments, preferences: preferences) {
            score += (taste.score - 0.5) * 24
            reasons.append(taste.score >= 0.65 ? "单品组合符合用户长期穿着与选择形成的审美偏好" : "个人审美坐标参与了本套评价")
            confidence = max(confidence, taste.confidence)
        }
        let comfort = Set(preferences.comfortNotes)
        if comfort.contains("avoid_lower_body_focus"), let bottom = preferenceGarments.first(where: { $0.role == .bottom }), bottom.isAccent {
            score -= 4
            reasons.append("尊重用户对下身视觉重点的自述偏好")
        }
        if comfort.contains("avoid_shoulder_focus"), let top = preferenceGarments.first(where: { $0.role == .top }), top.structure == "crisp" {
            score -= 3
            reasons.append("尊重用户对肩部视觉重点的自述偏好")
        }
        if comfort.contains("avoid_midsection_focus"), let top = preferenceGarments.first(where: { $0.role == .top }), top.fit == "slim" {
            score -= 3
            reasons.append("尊重用户对腰腹贴身程度的自述偏好")
        }
        if comfort.contains("avoid_overwhelming_volume"), preferenceGarments.filter({ $0.fit == "loose" || $0.fit == "oversized" }).count >= 2 {
            score -= 4
            reasons.append("尊重用户对整体宽松量感的自述偏好")
        }
        if reasons.isEmpty { reasons.append("没有足够的明确偏好，先采用自然、克制的日常表达") }
        return (clamp(score), reasons.joined(separator: "；"), confidence)
    }

    /// Converts stable profile facts into small, explainable soft adjustments.
    /// Growth is exploratory only and has a much smaller ceiling than established preferences.
    private func personalProfileEvidence(
        _ candidate: StylingCandidate,
        garments: [StylingGarment],
        preferences: StylingPreferenceProfile,
        context: StylingRuleEvaluationContext
    ) -> [StylingProfileEvidence] {
        guard !garments.isEmpty else { return [] }
        let preferenceGarments = garments.map(confirmedPreferenceFacts)
        var evidence: [StylingProfileEvidence] = []
        func add(_ id: String, _ domain: String, _ delta: Double, _ confidence: Double,
                 _ facts: [String], _ explanation: String) {
            guard delta.isFinite, !facts.isEmpty else { return }
            evidence.append(StylingProfileEvidence(id: id, domain: domain,
                scoreDelta: delta, confidence: confidence, matchedFacts: facts, explanation: explanation))
        }
        func containsTerm(_ haystack: String, _ term: String) -> Bool {
            let key = normalized(term)
            return !key.isEmpty && normalized(haystack).contains(key)
        }
        let garmentFacts = garments.map { garment in
            (garment, context.rawFacts(for: garment))
        }
        if let weights = preferences.styleTrackStyleWeights {
            let direction = normalized(candidate.styleDirection)
            let matching = weights.filter { entry in
                entry.value >= 0.2 && entry.value.isFinite &&
                (normalized(entry.key) == direction || garmentFacts.contains { fact in containsTerm(fact.1, entry.key) })
            }
            if let strongest = matching.max(by: { lhs, rhs in
                lhs.value == rhs.value ? lhs.key > rhs.key : lhs.value < rhs.value
            }) {
                add("profile-history-style-track", "historicalStyle", min(3.5, strongest.value * 3.5), 0.78,
                    [strongest.key, String(format: "%.2f", strongest.value)],
                    "历史穿搭学习中，当前日期对应的风格轨道支持“\(strongest.key)”方向；仅作软加权。")
            }
        }
        let familyMatches = (preferences.styleFamilyWeights ?? []).filter { family in
            family.weight.isFinite && family.weight >= 0.2 &&
            (normalized(family.id) == normalized(candidate.styleDirection) ||
             garmentFacts.contains { containsTerm($0.1, family.id) })
        }
        if let family = familyMatches.max(by: { lhs, rhs in
            lhs.weight == rhs.weight ? lhs.id > rhs.id : lhs.weight < rhs.weight
        }) {
            add("profile-dna-family-weight", "longTermStyle", min(3.0, family.weight * 3.0), 0.72,
                [family.id, String(format: "%.2f", family.weight)],
                "长期风格画像中的“\(family.id)”权重与本套方向相符。")
        }
        let likedDirections = (preferences.styleDNALikedDirections ?? []).filter { term in
            normalized(term).count >= 2 &&
            (containsTerm(candidate.styleDirection, term) || garmentFacts.contains { containsTerm($0.1, term) })
        }
        if let direction = likedDirections.first {
            add("profile-liked-reference-direction", "softPreference", 1.5, 0.55,
                [direction], "用户收藏参考图形成的软喜好“\(direction)”在本套中有实际线索，不作为必须执行的要求。")
        }
        let identityTerms = (preferences.styleDNASummary ?? []) +
            (preferences.styleDNASignatures ?? []) + (preferences.styleDNAKeep ?? [])
        let identityHits = identityTerms.filter { term in
            normalized(term).count >= 2 && garmentFacts.contains { containsTerm($0.1, term) }
        }
        if !identityHits.isEmpty {
            add("profile-dna-established-habits", "longTermAesthetic", min(3.0, Double(Set(identityHits).count) * 0.8), 0.68,
                Array(Set(identityHits)).sorted(),
                "本套保留了本人长期穿搭记录中的具体元素或习惯。")
        }
        let knownColors = preferenceGarments.compactMap { garment -> (String, String)? in
            guard let color = garment.colorFamily, !color.isEmpty else { return nil }
            return (garment.id, color)
        }
        let liked = knownColors.filter { item in
            preferences.likedColors.contains { normalized($0) == normalized(item.1) ||
                normalized(item.1).contains(normalized($0)) || normalized($0).contains(normalized(item.1)) }
        }
        let disliked = knownColors.filter { item in
            preferences.dislikedColors.contains { normalized($0) == normalized(item.1) ||
                normalized(item.1).contains(normalized($0)) || normalized($0).contains(normalized(item.1)) }
        }
        if !liked.isEmpty {
            add("profile-liked-colors", "colorPreference", min(2.5, 2.5 * Double(liked.count) / Double(knownColors.count)), 0.7,
                liked.map { "\($0.0):\($0.1)" }, "搭配使用了用户明确喜欢的颜色。")
        }
        if !disliked.isEmpty {
            add("profile-disliked-colors", "colorBoundary", -min(3.0, 3.0 * Double(disliked.count) / Double(knownColors.count)), 0.82,
                disliked.map { "\($0.0):\($0.1)" }, "搭配包含用户明确表示不偏好的颜色；作为软扣分，不构成硬排除。")
        }
        if let weights = preferences.styleTrackColorWeights {
            let matches = knownColors.compactMap { item -> (String, Double)? in
                guard let value = weights.first(where: { normalized($0.key) == normalized(item.1) })?.value,
                      value >= 0.2, value.isFinite else { return nil }
                return ("\(item.0):\(item.1)", value)
            }
            if !matches.isEmpty {
                let mean = matches.map { $0.1 }.reduce(0, +) / Double(matches.count)
                add("profile-history-colors", "historicalColor", min(2.0, mean * 2.0), 0.7,
                    matches.map { $0.0 }, "历史穿搭照片/日历中反复出现的颜色参与本套评价。")
            }
        }
        func materialMatches(_ preference: String, _ garment: StylingGarment) -> Bool {
            let p = normalized(preference)
            let raw = normalized([garment.fabric, garment.materialFeel, garment.structure, garment.sheen, garment.knit]
                .compactMap { $0 }.joined(separator: " "))
            let groups: [(keys: [String], observed: [String])] = [
                (["挺括","crisp","硬挺"],["挺括","crisp","硬挺"]),
                (["垂坠","drape","drapey"],["垂坠","drape","drapey","fluid"]),
                (["软糯","soft"],["软糯","soft","柔软"]),
                (["厚重","heavy"],["厚重","heavy","厚实"]),
                (["轻薄","light"],["轻薄","light"]),
                (["光泽感","glossy"],["光泽感","glossy","亮面"]),
                (["哑光感","matte"],["哑光感","matte","哑光"])
            ]
            if let group = groups.first(where: { $0.keys.contains(where: { p == normalized($0) }) }) {
                return group.observed.contains(where: { raw.contains(normalized($0)) })
            }
            return raw.contains(p)
        }
        let materialPrefs = uniqueProfileTerms((preferences.preferredMaterials ?? []) +
            Array((preferences.styleTrackMaterialWeights ?? [:]).filter { $0.value >= 0.2 && $0.value.isFinite }.keys))
        let materialMatchesFound = materialPrefs.flatMap { preference in
            preferenceGarments.filter { materialMatches(preference, $0) }.map { (preference, $0.id) }
        }
        if !materialMatchesFound.isEmpty {
            add("profile-liked-materials", "materialPreference",
                min(2.5, 2.5 * Double(Set(materialMatchesFound.map { $0.1 }).count) / Double(garments.count)),
                0.68, materialMatchesFound.map { "\($0.1):\($0.0)" },
                "本套材质与个人风格档案或历史穿搭中反复出现的材质偏好相符。")
        }
        func fitMatches(_ preference: String, _ garment: StylingGarment) -> Bool {
            let p = normalized(preference)
            let fit = isConfirmed(garment, "fit") ? normalized(garment.fit ?? "") : ""
            let extreme = isConfirmed(garment, "fitExtreme") ? normalized(garment.fitExtreme ?? "") : ""
            let silhouette = isConfirmed(garment, "silhouette") ? (garment.silhouette ?? "") : ""
            let map: [String: [String]] = [
                "紧身":["tight","slim"], "修身":["slim"], "合身":["regular"],
                "微宽松":["loose"], "oversize":["oversize","oversized"]
            ]
            return (map[p] ?? [p]).contains { $0 == fit || $0 == extreme || containsTerm(silhouette, $0) }
        }
        let fitPrefs = uniqueProfileTerms((preferences.preferredSilhouettes) +
            Array((preferences.styleTrackFitWeights ?? [:]).filter { $0.value >= 0.2 && $0.value.isFinite }.keys))
        let knownFits = garments.filter {
            (isConfirmed($0, "fit") && $0.fit != nil) ||
            (isConfirmed($0, "fitExtreme") && $0.fitExtreme != nil) ||
            (isConfirmed($0, "silhouette") && $0.silhouette != nil)
        }
        let fitHits = fitPrefs.flatMap { preference in
            knownFits.filter { fitMatches(preference, $0) }.map { (preference, $0.id) }
        }
        if !fitHits.isEmpty {
            add("profile-liked-fits", "silhouettePreference",
                min(2.5, 2.5 * Double(Set(fitHits.map { $0.1 }).count) / Double(max(1, knownFits.count))),
                0.68, fitHits.map { "\($0.1):\($0.0)" },
                "本套版型与用户明确偏好或历史穿搭中稳定出现的廓形相符。")
        }
        let growthHits = (preferences.styleDNAGrowth ?? []).filter { term in
            normalized(term).count >= 2 && garmentFacts.contains { containsTerm($0.1, term) }
        }
        if let growth = growthHits.first {
            add("profile-growth-exploration", "growth", 0.5, 0.25, [growth],
                "本套与一个轻量成长探索方向有可观察的交集；仅作极弱参考，不要求执行。")
        }
        return evidence
    }


    /// Preference bonuses must only use confirmed garment fields.
    private func isConfirmed(_ garment: StylingGarment, _ field: String) -> Bool {
        let key = field == "fitExtreme" ? "fit" : field
        let aliases = key == "colorName" ? ["color"] : []
        return StylingAttributeConfirmation.isConfirmed(key, aliases: aliases, for: garment)
    }

    private func uniqueProfileTerms<S: Sequence>(_ values: S) -> [String] where S.Element == String {
        var seen = Set<String>()
        return values.filter { !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && seen.insert(normalized($0)).inserted }
    }

    /// Existing on-device TasteEngine coordinates only; unknown garment facts are skipped.
    private func tasteAffinity(_ garments: [StylingGarment], preferences: StylingPreferenceProfile) -> (score: Double, confidence: Double)? {
        guard let scalars = preferences.tasteScalars, let categories = preferences.tasteCategories,
              (preferences.tasteSignals ?? 0) > 0, !garments.isEmpty else { return nil }
        var values: [Double] = []
        for garment in garments where garment.role != .accessory {
            let fit = (garment.fit ?? "").lowercased()
            let itemTaste = garment.taste
            let observed: [String: Double?] = [
                "silhouette": itemTaste?.silhouette ?? (fit == "loose" ? 0.6 : (fit == "slim" ? -0.6 : nil)),
                "formality": itemTaste?.formality ?? garment.formality.map { Double($0 - 3) / 2 },
                "ornament": itemTaste?.ornament ?? (garment.isAccent ? 0 : nil),
                "energy": itemTaste?.energy ?? {
                    let cues = (garment.styleCues + (garment.legacyTags ?? [])).joined(separator: " ").lowercased()
                    if ["工装", "机能", "靴", "皮夹克", "boots", "street"].contains(where: cues.contains) { return 0.5 }
                    if ["蕾丝", "碎花", "裙", "lace", "floral"].contains(where: cues.contains) { return -0.5 }
                    return nil
                }()
            ]
            for key in observed.keys.sorted() {
                guard let actual = observed[key] else { continue }
                guard let target = scalars[key], target.isFinite, let actual, actual.isFinite else { continue }
                values.append(1 - min(1, abs(target - actual) / 2))
            }
            let catValues: [String: String?] = [
                "color": itemTaste?.color.isEmpty == false ? itemTaste?.color : garment.colorFamily,
                "texture": itemTaste?.texture.isEmpty == false ? itemTaste?.texture : [garment.materialFeel, garment.fabric].compactMap { $0 }.first,
                "culture": itemTaste?.culture.isEmpty == false ? itemTaste?.culture : (garment.styleCues + (garment.legacyTags ?? [])).first,
                "era": itemTaste?.era.isEmpty == false ? itemTaste?.era : garment.styleName
            ]
            for key in catValues.keys.sorted() {
                guard let actual = catValues[key] ?? nil, let weights = categories[key] else { continue }
                let validWeights = weights.filter { $0.value.isFinite && $0.value >= 0 }
                let total = validWeights.keys.sorted().reduce(0.0) { partial, weightKey in
                    partial + (validWeights[weightKey] ?? 0)
                }
                guard total > 0 else { continue }
                let matched = validWeights.first { normalized($0.key) == normalized(actual) }?.value ?? 0
                guard matched > 0 else { continue }
                values.append(min(1, max(0, matched / total)))
            }
        }
        guard !values.isEmpty else { return nil }
        return (values.reduce(0, +) / Double(values.count), min(0.9, 0.35 + (preferences.tasteSignals ?? 0) / 20))
    }

    private enum AnchorRelationshipKind { case color, silhouette, material }

    /// Candidate-linked anchor principles are scored in the dimensions they describe.
    private func blendAnchor(_ base: (Double, String, Double), kind: AnchorRelationshipKind,
        candidate: StylingCandidate, garments: [StylingGarment], request: StylingRequest) -> (Double, String, Double) {
        let selected = request.stylePrinciples.filter {
            $0.designProfile == nil && (
                candidate.principleIDs.contains($0.id) ||
                (candidate.principleIDs.isEmpty && normalized($0.family) == normalized(candidate.styleDirection))
            )
        }
        guard !selected.isEmpty else { return base }
        let relationships: [(String, Double)] = selected.flatMap { principle in
            let values: [String]
            switch kind {
            case .color: values = principle.colorRelationships
            case .silhouette: values = principle.silhouetteRelationships
            case .material: values = principle.materialRelationships
            }
            return values.compactMap { relation -> (String, Double)? in
                guard let value = relationshipScore(relation, kind: kind, garments: garments) else { return nil }
                return ("\(principle.family)：\(relation)", value)
            }
        }
        guard !relationships.isEmpty else { return base }
        let anchorScore = relationships.map(\.1).reduce(0, +) / Double(relationships.count)
        let detail = relationships.prefix(2).map(\.0).joined(separator: "；")
        return (clamp(base.0 * 0.7 + anchorScore * 0.3), base.1 + "；锚点关系参与评价（\(detail)）", max(base.2, 0.6))
    }

    private func relationshipScore(_ relation: String, kind: AnchorRelationshipKind, garments: [StylingGarment]) -> Double? {
        let observedGarments = garments.map(confirmedRelationshipFacts)
        let parts = relation.split(separator: ":", maxSplits: 1).map(String.init)
        let value = (parts.last ?? relation).lowercased()
        let facts = observedGarments.map { garment in
            ([garment.name, garment.colorFamily, garment.colorTone, garment.silhouette, garment.fit, garment.length,
              garment.fabric, garment.materialFeel, garment.structure, garment.sheen, garment.knit,
              garment.waistRise, garment.legLength, garment.coatLength, garment.styleName, garment.garmentKind]
                + garment.styleCues + (garment.legacyTags ?? [])).compactMap { $0 }.joined(separator: " ").lowercased()
        }.joined(separator: " ")
        switch kind {
        case .color:
            let colors = observedGarments.compactMap { colorComponents($0.colorHex) }.filter { $0.saturation >= 0.12 }
            guard colors.count >= 2 else { return nil }
            var distances: [Double] = []
            for i in colors.indices { for j in colors.indices where j > i {
                let raw = abs(colors[i].hue - colors[j].hue); distances.append(min(raw, 360 - raw))
            }}
            guard !distances.isEmpty else { return nil }
            let mean = distances.reduce(0, +) / Double(distances.count)
            if parts.first == "palette" {
                let palette = value.split(whereSeparator: { "、，,/ ".contains($0) }).map { String($0).trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
                let actual = observedGarments.compactMap(\.colorFamily)
                guard !palette.isEmpty, !actual.isEmpty else { return nil }
                let matched = actual.filter { color in palette.contains { normalized($0).contains(normalized(color)) || normalized(color).contains(normalized($0)) } }.count
                let coverage = Double(matched) / Double(actual.count)
                return coverage >= 0.6 ? 96 : (coverage >= 0.3 ? 78 : 48)
            }
            if value.contains("analogous") || value.contains("邻近") || value.contains("相近") { return mean <= 65 ? 94 : (mean <= 95 ? 72 : 42) }
            if value.contains("monochrome") || value.contains("同色") || value.contains("单色") { return mean <= 32 ? 96 : (mean <= 55 ? 70 : 38) }
            if value.contains("complement") || value.contains("互补") || value.contains("撞色") { return mean >= 135 && mean <= 225 ? 94 : 55 }
            if value.contains("high_contrast") || value.contains("contrast") || value.contains("高对比") { return mean >= 90 ? 92 : (mean >= 55 ? 70 : 42) }
            if value.contains("lowcontrast") || value.contains("low_contrast") || value.contains("低对比") { return mean <= 65 ? 92 : 48 }
            if value.contains("low_saturation") || value.contains("低饱和") || value.contains("pastel") {
                let sat = colors.map(\.saturation).reduce(0, +) / Double(colors.count)
                return sat <= (value.contains("pastel") ? 0.38 : 0.48) ? 94 : (sat <= 0.65 ? 70 : 40)
            }
            if value.contains("earth_tone") || value.contains("大地色") {
                let earth = observedGarments.compactMap(\.colorFamily).filter { ["棕", "驼", "卡其", "米", "咖", "橄榄", "军绿", "砖红", "焦糖"].contains(where: $0.contains) }.count
                return earth >= max(1, observedGarments.count / 2) ? 92 : 48
            }
            if value.contains("neutral") || value.contains("中性") { return colors.allSatisfy { $0.saturation <= 0.35 } ? 90 : 58 }
            if value.contains("warm") || value.contains("暖色") { return observedGarments.contains { $0.colorTone == "warm" } ? 90 : 45 }
            if value.contains("cool") || value.contains("冷色") { return observedGarments.contains { $0.colorTone == "cool" } ? 90 : 45 }
            let tokens = ["暖", "冷", "白", "黑", "灰", "蓝", "棕", "驼", "绿", "红", "黄", "紫", "米"]
            return tokens.contains(where: { value.contains($0) && facts.contains($0) }) ? 82 : nil
        case .material:
            let materialFacts = observedGarments.map { [$0.fabric, $0.materialFeel, $0.structure, $0.sheen, $0.knit, $0.thickness].compactMap { $0 }.joined(separator: " ").lowercased() }.joined(separator: " ")
            guard !materialFacts.isEmpty else { return nil }
            let mappings: [(keys: [String], evidence: [String])] = [
                (["structured", "挺括", "硬挺", "结构感", "crisp"], ["structured", "挺括", "硬挺", "crisp"]),
                (["drapey", "drape", "垂坠", "柔软", "fluid"], ["drapey", "drape", "垂坠", "柔软", "fluid"]),
                (["matte", "哑光"], ["matte", "哑光"]),
                (["textured", "肌理", "纹理", "粗针织"], ["textured", "肌理", "纹理", "粗针织"]),
                (["natural", "天然", "羊毛", "棉", "真丝", "麻", "suede", "麂皮", "breathable", "透气", "stretch", "弹力", "technical", "机能", "rugged", "粗犷", "fuzzy", "绒感", "chunky", "粗针织", "thick", "厚实", "washed", "水洗", "soft", "柔软"], ["羊毛", "棉", "真丝", "麻", "natural", "suede", "麂皮", "透气", "弹力", "机能", "粗犷", "绒感", "粗针织", "厚实", "水洗", "soft", "柔软"])
            ]
            if let mapping = mappings.first(where: { $0.keys.contains(where: value.contains) }) {
                return mapping.evidence.contains(where: { materialFacts.contains($0) }) ? 94 : 48
            }
            let terms = ["羊毛", "棉", "真丝", "麻", "麂皮", "皮革", "针织", "牛仔", "灯芯绒", "羊绒"]
            return terms.contains(where: { value.contains($0) && materialFacts.contains($0) }) ? 88 : nil
        case .silhouette:
            let topLoose = observedGarments.contains { $0.role == .top && ($0.fit == "loose" || $0.fit == "oversized") }
            let topFitted = observedGarments.contains { $0.role == .top && ($0.fit == "slim" || $0.fit == "regular") }
            let bottomWide = observedGarments.contains { $0.role == .bottom && ($0.fit == "loose" || $0.silhouette == "wide") }
            let bottomStraight = observedGarments.contains { $0.role == .bottom && $0.silhouette == "straight" }
            let bottomHighRise = observedGarments.contains { $0.role == .bottom && $0.waistRise == "high" }
            let onePieceA = observedGarments.contains { $0.role == .onePiece && ($0.silhouette == "a" || ($0.name + ($0.silhouette ?? "")).contains("A字")) }
            if value.contains("上松下紧") || value.contains("上宽松+下修身") {
                return topLoose && !bottomWide ? 94 : (topLoose ? 68 : 45)
            }
            if value.contains("上宽松") && (value.contains("下直筒") || value.contains("下阔腿")) {
                return topLoose && (bottomStraight || bottomWide) ? 94 : (topLoose || bottomStraight || bottomWide ? 68 : 45)
            }
            if value.contains("上紧下松") || (value.contains("上修身") && value.contains("下阔腿")) {
                return topFitted && bottomWide ? 94 : (topFitted || bottomWide ? 68 : 45)
            }
            if value.contains("上修身") && value.contains("下直筒") { return topFitted && bottomStraight ? 94 : (topFitted || bottomStraight ? 68 : 45) }
            if value.contains("下高腰") || value.contains("高腰") || value.contains("腰线") { return bottomHighRise ? 92 : (facts.contains("高腰") ? 82 : 58) }
            if value.contains("a字") || value.contains("A字") { return onePieceA ? 92 : 58 }
            if value.contains("高腰") || value.contains("腰线") {
                return observedGarments.contains(where: { $0.role == .bottom && $0.waistRise == "high" }) ? 92 : (facts.contains("高腰") ? 82 : 58)
            }
            if value.contains("裤脚") || value.contains("堆积") { return observedGarments.contains(where: { $0.role == .bottom && $0.legLength == "stacked" }) ? 42 : 82 }
            let terms = ["oversized", "宽松", "直筒", "阔腿", "修身", "a字", "短款", "长款", "高腰", "收腰", "廓形", "比例"]
            return terms.contains(where: { value.contains($0) && facts.contains($0) }) ? 88 : nil
        }
    }

    private func colorComponents(_ hex: String?) -> (hue: Double, saturation: Double)? {
        guard let hex else { return nil }
        let raw = hex.trimmingCharacters(in: .whitespacesAndNewlines).replacingOccurrences(of: "#", with: "")
        guard raw.count == 6, let rgb = UInt32(raw, radix: 16) else { return nil }
        let red = Double((rgb >> 16) & 255) / 255, green = Double((rgb >> 8) & 255) / 255, blue = Double(rgb & 255) / 255
        let high = max(red, max(green, blue)), low = min(red, min(green, blue)), delta = high - low
        guard delta > 0, high > 0 else { return (0, 0) }
        let hue: Double
        if high == red { hue = (green - blue) / delta }
        else if high == green { hue = (blue - red) / delta + 2 }
        else { hue = (red - green) / delta + 4 }
        return ((hue * 60 + 360).truncatingRemainder(dividingBy: 360), delta / high)
    }

    private func visualHarmony(_ garments: [StylingGarment], candidate: StylingCandidate, request: StylingRequest) -> (Double, String, Double) {
        blendAnchor(baseVisualHarmony(garments), kind: .color, candidate: candidate, garments: garments, request: request)
    }

    private func baseVisualHarmony(_ garments: [StylingGarment]) -> (Double, String, Double) {
        let colors = garments.compactMap { garment -> (hue: Double, saturation: Double)? in
            guard let hex = confirmedFact(garment.colorHex, attribute: "color", aliases: ["colorName"], for: garment) else { return nil }
            let raw = hex.trimmingCharacters(in: .whitespacesAndNewlines).replacingOccurrences(of: "#", with: "")
            guard raw.count == 6, let rgb = UInt32(raw, radix: 16) else { return nil }
            let r = Double((rgb >> 16) & 255) / 255
            let g = Double((rgb >> 8) & 255) / 255
            let b = Double(rgb & 255) / 255
            let high = max(r, max(g, b)), low = min(r, min(g, b))
            let delta = high - low
            guard delta > 0, high > 0 else { return (0, 0) }
            let h: Double
            if high == r { h = (g - b) / delta }
            else if high == g { h = (b - r) / delta + 2 }
            else { h = (r - g) / delta + 4 }
            return ((h * 60 + 360).truncatingRemainder(dividingBy: 360), delta / high)
        }
        guard colors.count >= 2 else { return (76, "颜色资料不足，保留中性评价。", 0.35) }
        let chromatic = colors.filter { $0.saturation >= 0.22 }
        var result = 84.0
        var notes: [String] = []
        if chromatic.count <= 1 {
            result += 5
            notes.append("中性色或单一色彩重点形成清晰关系")
        }
        if chromatic.count >= 2 {
            var relationships: [Double] = []
            for i in chromatic.indices {
                for j in chromatic.indices where j > i {
                    let a = chromatic[i], b = chromatic[j]
                    let raw = abs(a.hue - b.hue)
                    let distance = min(raw, 360 - raw)
                    if distance <= 45 { relationships.append(5) }
                    else if distance >= 150 { relationships.append(2) }
                    else if a.saturation > 0.65 && b.saturation > 0.65 { relationships.append(-8) }
                    else { relationships.append(0) }
                }
            }
            result += relationships.reduce(0, +) / Double(max(1, relationships.count))
            notes.append("参考色相距离与饱和度关系，而非仅计算颜色数量")
        }
        let accents = garments.filter(\.isAccent).count
        if accents > 1 { result -= Double(accents - 1) * 3 }
        return (clamp(result), notes.joined(separator: "；"), 0.55)
    }

    /// Builds a short reason from actual garment pairs; unknown facts are omitted.
    private func outfitReason(_ candidate: StylingCandidate, garments: [StylingGarment]) -> String? {
        let top = garments.first { $0.role == .top }
        let bottom = garments.first { $0.role == .bottom }
        let outer = garments.first { $0.role == .outerwear }
        var clauses: [String] = []
        if let top, let bottom {
            let topShape = top.fit == "loose" ? "宽松" : (top.fit == "slim" ? "合身" : (top.silhouette ?? ""))
            let bottomShape = bottom.silhouette ?? bottom.fit ?? ""
            if !topShape.isEmpty && !bottomShape.isEmpty {
                clauses.append("\(top.name)的\(topShape)上身与\(bottom.name)的\(bottomShape)下装形成廓形对比")
            }
            if bottom.waistRise == "high" && (top.length == "short" || top.fit == "slim") {
                clauses.append("\(bottom.name)的高腰线与\(top.name)的上身长度共同拉出腰线")
            }
            if let a = top.colorFamily, let b = bottom.colorFamily, !a.isEmpty, !b.isEmpty {
                // Match visualHarmony: hue is not meaningful for neutral colours.
                if let ca = colorComponents(top.colorHex), let cb = colorComponents(bottom.colorHex),
                   ca.saturation >= 0.22, cb.saturation >= 0.22 {
                    let raw = abs(ca.hue - cb.hue), distance = min(raw, 360 - raw)
                    let relation = distance <= 35 ? "同色/近同色" : (distance <= 80 ? "邻近色" : (distance >= 140 ? "对比色" : "有区分的色彩关系"))
                    clauses.append("\(top.name)的\(a)与\(bottom.name)的\(b)构成\(relation)")
                } else {
                    clauses.append("\(a)\(top.name)搭配\(b)\(bottom.name)")
                }
            }
            let topMaterial = top.fabric ?? top.materialFeel
            let bottomMaterial = bottom.fabric ?? bottom.materialFeel
            if let a = topMaterial, let b = bottomMaterial, !a.isEmpty, !b.isEmpty, normalized(a) != normalized(b) {
                clauses.append("\(top.name)的\(a)与\(bottom.name)的\(b)形成材质层次")
            }
        }
        if let outer, let inner = top {
            clauses.append("\(outer.name)作为外层，\(inner.name)承担内搭")
        }
        if clauses.isEmpty, !candidate.styleDirection.isEmpty {
            clauses.append("整套以\(candidate.styleDirection)方向组织现有衣物")
        }
        return clauses.isEmpty ? nil : clauses.prefix(5).joined(separator: "；")
    }

    private func proportion(
        _ candidate: StylingCandidate,
        garments: [StylingGarment],
        body: BodyProportionProfile?,
        request: StylingRequest
    ) -> (Double, String, Double) {
        guard let body, body.confidence.isFinite, (0...1).contains(body.confidence), body.confidence >= 0.35 else {
            return blendAnchor((72, "身体比例信息不足，采用中性评价，不推断用户身材短板。", 0.25), kind: .silhouette, candidate: candidate, garments: garments, request: request)
        }
        var result = 78.0
        var notes: [String] = []
        let top = garments.first { $0.role == .top }
        let bottom = garments.first { $0.role == .bottom }
        let topLength = top.flatMap { confirmedFact($0.length, attribute: "length", for: $0) }
        let topFit = top.flatMap { confirmedFact($0.fit, attribute: "fit", for: $0) }
        let bottomFit = bottom.flatMap { confirmedFact($0.fit, attribute: "fit", for: $0) }
        let bottomWaistRise = bottom.flatMap { confirmedFact($0.waistRise, attribute: "waistRise", for: $0) }
        let bottomSilhouette = bottom.flatMap { confirmedFact($0.silhouette, attribute: "silhouette", for: $0) }
        let topStructure = top.flatMap { confirmedFact($0.structure, attribute: "structure", for: $0) }
        let topMaterialFeel = top.flatMap { confirmedFact($0.materialFeel, attribute: "materialFeel", for: $0) }
        if let ratio = body.torsoToLegs, ratio.isFinite, (0.55...1.8).contains(ratio), let top, let bottom {
            if ratio >= 0.72 {
                if bottomWaistRise == "high" && (topLength == "short" || topFit == "slim") {
                    result += 9
                    notes.append("实测腿身比例下，\(bottom.name)的高腰线与\(top.name)的短/合身上身有助于平衡上下比例")
                } else if bottomWaistRise == "low" || topLength == "long" {
                    result -= 6
                    notes.append("实测腿身比例提示需留意\(top.name)的上衣长度与\(bottom.name)的腰线位置")
                }
            } else if ratio <= 0.61 {
                if bottomWaistRise == "mid", let topLength, topLength != "short" {
                    result += 5
                    notes.append("实测腿身比例下，\(top.name)与\(bottom.name)保留了更舒展的上身空间")
                } else if bottomWaistRise == "high" && topLength == "short" {
                    result -= 3
                    notes.append("这套高腰短上身组合可能压缩上身视觉空间，需结合本人偏好判断")
                }
            }
        }
        if let ratio = body.shoulderToHip, ratio.isFinite, (0.65...1.45).contains(ratio), let top, let bottom {
            if ratio >= 1.08 && (bottomSilhouette == "wide" || bottomFit == "loose")
                && (topStructure == "soft" || topMaterialFeel == "drape") {
                result += 5
                notes.append("\(top.name)的柔和质感与\(bottom.name)的下身量感形成平衡")
            } else if ratio <= 0.9 && (topStructure == "crisp" || topFit == "regular")
                && bottomSilhouette == "straight" {
                result += 4
                notes.append("\(top.name)的清晰肩部线条与\(bottom.name)的直线廓形形成稳定比例")
            }
        }
        if notes.isEmpty { notes.append("身体比例信息只作轻度参考，不把身形分类变成固定穿搭模板。") }
        if garments.contains(where: { $0.fitObservation == .tooLarge }) {
            if candidate.transformations.contains(where: { $0.id.hasPrefix("reinterpret-oversized") }) {
                result += 5
                notes.append("偏大单品有可尝试的宽松造型处理方向")
            } else {
                notes.append("偏大单品仍需结合真实上身效果检查整体轮廓")
            }
        }
        return blendAnchor((clamp(result), notes.joined(separator: "；"), body.confidence), kind: .silhouette, candidate: candidate, garments: garments, request: request)
    }

    private func lifestyleFit(
        _ garments: [StylingGarment],
        context: StylingLifestyleContext,
        sceneEnvironment: StylingSceneEnvironment?
    ) -> (Double, String, Double) {
        var result = 88.0
        var notes: [String] = []
        let hasStructuredWeather = sceneEnvironment?.weather != nil
        let sceneWeather = sceneEnvironment?.weather.flatMap { $0.isFresh(at: Date()) ? $0 : nil }
        // Once structured weather is supplied, unproven or expired fields must not fall
        // through to copied legacy values in the same request.
        let rawLegacyWeather = hasStructuredWeather ? StylingWeather() : context.weather
        let legacyWeather = StylingWeather(
            feelsLikeCelsius: rawLegacyWeather.feelsLikeCelsius.flatMap { $0.isFinite ? $0 : nil },
            humidityPercent: rawLegacyWeather.humidityPercent.flatMap { $0.isFinite && (0...100).contains($0) ? $0 : nil },
            precipitationProbability: rawLegacyWeather.precipitationProbability.flatMap { $0.isFinite && (0...100).contains($0) ? $0 : nil },
            windSpeedKPH: rawLegacyWeather.windSpeedKPH.flatMap { $0.isFinite && $0 >= 0 ? $0 : nil },
            windForceBeaufort: rawLegacyWeather.windForceBeaufort,
            isRaining: rawLegacyWeather.isRaining
        )
        let expectedOutdoorExposureMinutes: Int? = {
            guard let minutes = sceneEnvironment?.travel?.expectedOutdoorExposureMinutes
                ?? context.expectedOutdoorExposureMinutes else { return nil }
            if let evidence = sceneEnvironment?.travel?.evidence["expectedOutdoorExposureMinutes"],
               !evidence.isValid() {
                return nil
            }
            return minutes
        }()
        // Thirty minutes is the neutral reference exposure. Longer exposure increases
        // weather-risk weight; the multiplier is capped at 2x. Missing duration keeps
        // legacy behavior rather than inventing an exposure estimate.
        let exposureMultiplier = expectedOutdoorExposureMinutes.map {
            min(2.0, max(0.0, Double($0) / 30.0))
        } ?? 1.0
        let temperatureRange = sceneWeather.flatMap {
            $0.isFieldFresh("temperatureRange") ? $0.temperatureRange : nil
        }
        let feelsLikeRange = sceneWeather.flatMap {
            $0.isFieldFresh("feelsLikeRange") ? $0.feelsLikeRange : nil
        }
        let humidityPercent = sceneWeather.flatMap { weather -> Double? in
            guard weather.isFieldFresh("humidityPercent"), let value = weather.humidityPercent,
                  value.isFinite, (0...100).contains(value) else { return nil }
            return value
        }
        let precipitation = sceneWeather.flatMap { weather -> StylingPrecipitation? in
            guard weather.isFieldFresh("precipitation"), let value = weather.precipitation else { return nil }
            let probability = value.probabilityPercent.flatMap { $0.isFinite && (0...100).contains($0) ? $0 : nil }
            let amount = value.amountMillimeters.flatMap { $0.isFinite && $0 >= 0 ? $0 : nil }
            return StylingPrecipitation(
                probabilityPercent: probability,
                amountMillimeters: amount,
                isRaining: value.isRaining
            )
        }
        let wind = sceneWeather.flatMap { weather -> StylingWind? in
            guard weather.isFieldFresh("wind"), let value = weather.wind else { return nil }
            let speed = value.speedKPH.flatMap { $0.isFinite && $0 >= 0 ? $0 : nil }
            let gust = value.gustKPH.flatMap { $0.isFinite && $0 >= 0 ? $0 : nil }
            return StylingWind(speedKPH: speed, gustKPH: gust, beaufortForce: value.beaufortForce)
        }

        if let range = temperatureRange, range.isValid {
            for garment in garments {
                if let minimum = confirmedFact(garment.minimumComfortTemperature, attribute: "minTemp", for: garment), range.minimumCelsius < Double(minimum) {
                    result -= 5 * exposureMultiplier
                    notes.append("\(garment.name)在预计低温时段可能偏薄")
                }
                if let maximum = confirmedFact(garment.maximumComfortTemperature, attribute: "maxTemp", for: garment), range.maximumCelsius > Double(maximum) {
                    result -= 5 * exposureMultiplier
                    notes.append("\(garment.name)在预计高温时段可能偏暖")
                }
            }
        } else if let temperature = feelsLikeRange?.midpointCelsius ?? legacyWeather.feelsLikeCelsius,
                  temperature.isFinite {
            for garment in garments {
                if let min = confirmedFact(garment.minimumComfortTemperature, attribute: "minTemp", for: garment), temperature < Double(min) {
                    result -= 9 * exposureMultiplier
                    notes.append("\(garment.name)可能偏薄")
                }
                if let max = confirmedFact(garment.maximumComfortTemperature, attribute: "maxTemp", for: garment), temperature > Double(max) {
                    result -= 7 * exposureMultiplier
                    notes.append("\(garment.name)可能偏暖")
                }
            }
        }

        let precipitationProbability = precipitation?.probabilityPercent
            ?? legacyWeather.precipitationProbability
        let precipitationAmount = precipitation?.amountMillimeters
        let isRaining = precipitation?.isRaining ?? legacyWeather.isRaining
        let venueExposure = sceneEnvironment?.venue?.resolvedIndoorOutdoor ?? .unknown
        let hasOutdoorExposure = venueExposure == .outdoor
            || venueExposure == .mixed
            || (expectedOutdoorExposureMinutes ?? 0) > 0
            || context.commuteMode == .cycling
            || context.commuteMode == .motorcycle
            || sceneEnvironment?.travel?.activityLevel == .outdoorActivity
        let meaningfulRain = isRaining == true
            || (precipitationProbability ?? 0) >= 60
            || (precipitationAmount ?? 0) >= 5
        if hasOutdoorExposure && meaningfulRain {
            let amountPenalty = precipitationAmount.map { $0 >= 15 ? 3.0 : ($0 >= 5 ? 2.0 : 0.0) } ?? 0
            let rainImpact = 3 + amountPenalty
            if garments.contains(where: { garment in
                garment.role == .bottom && isLightColor(confirmedFact(garment.colorFamily, attribute: "colorName", aliases: ["color"], for: garment))
            }) {
                result -= rainImpact * exposureMultiplier
                notes.append((precipitationAmount ?? 0) >= 15
                    ? "户外强降水环境下浅色下装更容易沾染泥水"
                    : "户外降水环境下浅色下装需要考虑泥水清洁")
            }
            let rainSensitiveShoes = garments.contains { garment in
                guard garment.role == .shoes else { return false }
                let descriptors = [
                    confirmedFact(garment.fabric, attribute: "fabric", for: garment),
                    confirmedFact(garment.materialFeel, attribute: "materialFeel", for: garment),
                    confirmedFact(garment.legacyTags?.joined(separator: " "), attribute: "tags", for: garment),
                    confirmedFact(garment.styleCues.joined(separator: " "), attribute: "style", for: garment)
                ].compactMap { $0 }.joined(separator: " ").lowercased()
                return ["麂皮", "绒面", "帆布", "网布", "suede", "canvas", "mesh"]
                    .contains(where: descriptors.contains)
            }
            if rainSensitiveShoes {
                result -= rainImpact * exposureMultiplier
                notes.append("降水暴露时间越长，麂皮、帆布或网布鞋履越需要考虑湿水与干燥负担")
            }
        }

        if let humidityPercent, humidityPercent >= 80,
           garments.contains(where: { garment in
               (confirmedFact(garment.warmthLevel, attribute: "warmth", for: garment) ?? 0) >= 4
                   || ["厚", "加厚", "heavy", "thick"].contains(where: {
                       (confirmedFact(garment.thickness, attribute: "thickness", for: garment) ?? "").lowercased().contains($0)
                   })
           }) {
            result -= 4
            notes.append("高湿环境下厚重衣物可能降低体感舒适度，建议检查透气与叠穿层次")
        }

        if let wind,
           max(wind.speedKPH ?? 0, wind.gustKPH ?? 0) >= 35,
           hasOutdoorExposure
            || sceneEnvironment?.travel?.activityLevel == .extensiveWalking
            || sceneEnvironment?.travel?.activityLevel == .outdoorActivity {
            result -= 3 * exposureMultiplier
            notes.append("户外风力较强，建议检查外层固定与衣摆长度")
            let thinUnprotectedOuterwear = garments.contains { garment in
                guard garment.role == .outerwear else { return false }
                let descriptors = [
                    confirmedFact(garment.thickness, attribute: "thickness", for: garment),
                    confirmedFact(garment.fabric, attribute: "fabric", for: garment),
                    confirmedFact(garment.materialFeel, attribute: "materialFeel", for: garment),
                    confirmedFact(garment.legacyTags?.joined(separator: " "), attribute: "tags", for: garment),
                    confirmedFact(garment.styleCues.joined(separator: " "), attribute: "style", for: garment)
                ].compactMap { $0 }.joined(separator: " ").lowercased()
                let explicitlyWindProtected = ["防风", "windproof"].contains(where: descriptors.contains)
                let knownLightLayer = (confirmedFact(garment.warmthLevel, attribute: "warmth", for: garment).map { $0 <= 2 } ?? false)
                    || ["薄", "轻薄", "thin"].contains(where: descriptors.contains)
                return knownLightLayer && !explicitlyWindProtected
            }
            if thinUnprotectedOuterwear {
                result -= 3 * exposureMultiplier
                notes.append("持续户外强风下，已知轻薄且未标注防风的外层保暖能力需要重点核实")
            }
        }

        if let seasonContext = sceneEnvironment?.season,
           seasonContext.season != .unknown,
           let seasonEvidence = seasonContext.evidence,
           seasonEvidence.isValid(),
           // Current measured temperature takes precedence over broad seasonal labels.
           temperatureRange == nil,
           feelsLikeRange == nil {
            let expectedTags = seasonTagAliases(for: seasonContext.season)
            let seasonConfidence = seasonEvidence.confidence
            for garment in garments {
                guard let confirmedSeasonTags = confirmedFact(garment.seasonTags, attribute: "seasons", for: garment),
                      !confirmedSeasonTags.isEmpty else { continue }
                let tags = Set(confirmedSeasonTags.map(normalized))
                if tags.isDisjoint(with: expectedTags), seasonConfidence > 0 {
                    result -= 3 * seasonConfidence
                    notes.append("\(garment.name)的季节标签与当前季节不完全匹配（按季节证据可信度软评价）")
                }
            }
        }

        if let climateNotes = sceneEnvironment?.venue?.climateNotes, !climateNotes.isEmpty {
            notes.append("地点环境提示：\(climateNotes.joined(separator: "、"))")
        }

        let precipitationHasLeaf = precipitation.map {
            $0.probabilityPercent != nil || $0.amountMillimeters != nil || $0.isRaining != nil
        } ?? false
        let windHasLeaf = wind.map {
            $0.speedKPH != nil || $0.gustKPH != nil
        } ?? false
        let relevantEvidence: [Double] = {
            guard let sceneWeather else { return [] }
            let keys = [
                temperatureRange != nil ? "temperatureRange" : (feelsLikeRange != nil ? "feelsLikeRange" : nil),
                humidityPercent != nil ? "humidityPercent" : nil,
                precipitationHasLeaf ? "precipitation" : nil,
                windHasLeaf ? "wind" : nil
            ].compactMap { $0 }
            return keys.compactMap { key in
                guard let evidence = sceneWeather.fieldEvidence[key], evidence.isValid() else { return nil }
                return evidence.confidence
            }
        }()
        let confidence: Double
        if !relevantEvidence.isEmpty {
            confidence = relevantEvidence.reduce(0, +) / Double(relevantEvidence.count)
        } else if hasStructuredWeather {
            confidence = 0.25
        } else {
            confidence = legacyWeather.feelsLikeCelsius.map { $0.isFinite ? 0.75 : 0.4 } ?? 0.4
        }
        return (clamp(result), notes.isEmpty ? "没有发现明显的天气适配问题；未知环境信息保持中性。" : notes.joined(separator: "；"), confidence)
    }

    /// Material is a supporting styling signal, never a mandatory matching rule.
    /// Unknown or ambiguous fabric labels are ignored rather than guessed.
    private func materialHarmony(_ garments: [StylingGarment], candidate: StylingCandidate, request: StylingRequest) -> (Double, String, Double) {
        blendAnchor(baseMaterialHarmony(garments), kind: .material, candidate: candidate, garments: garments, request: request)
    }

    private func baseMaterialHarmony(_ garments: [StylingGarment]) -> (Double, String, Double) {
        let profiles = garments.compactMap { garment -> String? in
            let raw = [
                confirmedFact(garment.materialFeel, attribute: "materialFeel", for: garment),
                confirmedFact(garment.fabric, attribute: "fabric", for: garment),
                confirmedFact(garment.thickness, attribute: "thickness", for: garment),
                confirmedFact(garment.structure, attribute: "structure", for: garment),
                confirmedFact(garment.sheen, attribute: "sheen", for: garment),
                confirmedFact(garment.knit, attribute: "knit", for: garment)
            ].compactMap { $0 }.joined(separator: " ")
                .trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            guard !raw.isEmpty else { return nil }
            if ["挺括", "硬挺", "结构感", "crisp", "structured"].contains(where: raw.contains) { return "structured" }
            if ["柔软", "垂坠", "飘逸", "soft", "drapey", "fluid"].contains(where: raw.contains) { return "fluid" }
            if ["粗糙", "肌理", "纹理", "textured", "rough"].contains(where: raw.contains) { return "textured" }
            if ["光滑", "细腻", "smooth", "sleek"].contains(where: raw.contains) { return "smooth" }
            return nil
        }
        guard profiles.count >= 2 else {
            return (75, "面料触感信息不足，不对未知材质作负面判断。", 0.3)
        }
        let unique = Set(profiles)
        if unique.count == 1 {
            return (82, "面料触感方向统一，整体容易形成连贯表达。", 0.55)
        }
        if unique.count == 2 {
            return (86, "不同面料触感形成适度层次；仍需结合实际厚薄与垂坠效果。", 0.45)
        }
        return (78, "面料触感变化较多，建议检查视觉重点是否清晰。", 0.35)
    }

    private func occasionFit(
        _ garments: [StylingGarment],
        occasion: String,
        sceneEnvironment: StylingSceneEnvironment?
    ) -> (Double, String, Double) {
        // Shoes and accessories complete the look but should not dominate the
        // formality estimate. The main clothing pieces carry most of the signal.
        let weighted = garments.compactMap { garment -> (Double, Double)? in
            guard let value = confirmedFact(garment.formality, attribute: "formality", for: garment) else { return nil }
            let weight: Double
            switch garment.role {
            case .top, .bottom, .onePiece: weight = 1.0
            case .outerwear: weight = 0.8
            case .shoes: weight = 0.45
            case .bag: weight = 0.25
            case .accessory: weight = 0.15
            }
            return (Double(value), weight)
        }
        guard !weighted.isEmpty else { return (72, "单品正式程度资料不足，保持中性评价。", 0.3) }
        let totalWeight = weighted.reduce(0.0) { $0 + $1.1 }
        let average = weighted.reduce(0.0) { $0 + $1.0 * $1.1 } / totalWeight
        let baseScore: Double
        let formalityNote: String
        let confidence: Double
        if let resolvedTarget = sceneEnvironment?.occasion.resolvedFormalityTarget {
            let distance = abs(average - Double(resolvedTarget))
            baseScore = clamp(96 - distance * 15)
            formalityNote = "以结构化场合正式度评估主要衣物，鞋包配饰作为辅助参考"
            confidence = 0.6
        } else {
            baseScore = 75
            formalityNote = "场合类别或正式度未提供，保持中性评价；不根据自由文本推断着装要求"
            confidence = 0.25
        }

        let requirements = sceneEnvironment?.occasion.requirements ?? []
        var missingRequirements: [String] = []
        for requirement in requirements {
            let isSatisfied: Bool
            switch requirement {
            case .outerwear:
                isSatisfied = garments.contains { $0.role == .outerwear }
            case .footwear:
                isSatisfied = garments.contains { $0.role == .shoes }
            case .polishedFootwear:
                isSatisfied = garments.contains { garment in
                    garment.role == .shoes && (confirmedFact(garment.formality, attribute: "formality", for: garment) ?? 0) >= 3
                }
            case .layering:
                isSatisfied = garments.contains { $0.role == .outerwear }
                    && garments.contains { $0.role == .top || $0.role == .onePiece }
            }
            if !isSatisfied {
                missingRequirements.append(requirement.rawValue)
            }
        }
        // Requirements guide ranking softly; they never reject a candidate.
        let requirementPenalty = min(18.0, Double(missingRequirements.count) * 6.0)
        let venueNote = sceneEnvironment?.venue.map { "地点\($0.venueType.map { "（\($0)）" } ?? "")仅作环境参考" } ?? "未提供具体地点"
        let dressCodeNote = sceneEnvironment?.occasion.dressCode.map { "；场合着装描述：\($0)" } ?? ""
        let descriptiveRequirementNote = sceneEnvironment?.occasion.explicitRequirements.isEmpty == false
            ? "；场合补充描述：\(sceneEnvironment!.occasion.explicitRequirements.joined(separator: "、"))"
            : ""
        let structuredRequirementNote = missingRequirements.isEmpty
            ? ""
            : "；结构化场合要求待完善：\(missingRequirements.joined(separator: "、"))"
        return (
            clamp(baseScore - requirementPenalty),
            "\(formalityNote)；鞋包配饰作为辅助参考；\(venueNote)\(dressCodeNote)\(descriptiveRequirementNote)\(structuredRequirementNote)。场合目标与要求只参与软评价，不自动形成硬性禁用。",
            confidence
        )
    }

    private func practicality(
        _ garments: [StylingGarment],
        context: StylingLifestyleContext,
        sceneEnvironment: StylingSceneEnvironment?
    ) -> (Double, String, Double) {
        var result = 88.0
        var notes: [String] = []

        let floorLengthBottom = garments.contains { garment in
            garment.role == .bottom && confirmedFact(garment.length, attribute: "length", for: garment) == "floor"
        }
        let floorLengthOuterwear = garments.contains { garment in
            garment.role == .outerwear && confirmedFact(garment.length, attribute: "length", for: garment) == "floor"
        }
        let restrictiveFootwear = garments.contains { garment in
            guard garment.role == .shoes else { return false }
            return garment.fitObservation == .tooSmall
                || normalized(confirmedFact(garment.fit, attribute: "fit", for: garment) ?? "").contains("tight")
        }
        let restrictiveBottom = garments.contains { garment in
            guard garment.role == .bottom else { return false }
            return garment.fitObservation == .tooSmall
                || normalized(confirmedFact(garment.fit, attribute: "fit", for: garment) ?? "").contains("tight")
        }

        switch context.commuteMode {
        case .walking:
            if floorLengthBottom {
                result -= 7
                notes.append("步行时过长裤脚可能增加绊碰与整理负担")
            }
            if restrictiveFootwear {
                result -= 10
                notes.append("步行距离较长时，偏紧鞋履可能影响舒适度")
            }
        case .publicTransit:
            if floorLengthOuterwear {
                result -= 5
                notes.append("公共交通拥挤或上下车时，过长外套需要注意衣摆收纳")
            }
            if restrictiveFootwear {
                result -= 4
                notes.append("公共交通换乘步行时，偏紧鞋履可能降低舒适度")
            }
        case .driving:
            if restrictiveBottom {
                result -= 8
                notes.append("驾车久坐时，偏紧下装可能影响坐姿舒适度")
            }
            if floorLengthOuterwear {
                result -= 5
                notes.append("驾车时过长外套可能在座椅处堆叠")
            }
        case .cycling, .motorcycle:
            if floorLengthBottom || floorLengthOuterwear {
                result -= 22
                notes.append("过长衣摆或裤脚可能影响骑行安全")
            }
            if restrictiveFootwear {
                result -= 5
                notes.append("骑行时偏紧鞋履可能影响脚部活动")
            }
        case .mixed, .unknown:
            break
        }

        switch context.activityLevel {
        case .mostlySeated:
            if restrictiveBottom {
                result -= 5
                notes.append("长时间坐姿下，偏紧下装可能降低舒适度")
            }
        case .lightMovement:
            if restrictiveFootwear {
                result -= 4
                notes.append("轻度活动需要保留足部活动空间")
            }
        case .extensiveWalking:
            if restrictiveFootwear {
                result -= 12
                notes.append("长时间步行更需要舒适、合脚的鞋履")
            }
            if floorLengthBottom {
                result -= 5
                notes.append("长时间步行时建议留意裤脚长度")
            }
        case .outdoorActivity:
            if restrictiveFootwear {
                result -= 8
                notes.append("户外活动需要足部保持灵活与舒适")
            }
            if floorLengthBottom {
                result -= 4
                notes.append("户外活动时过长裤脚可能增加行动负担")
            }
        case .unknown:
            break
        }

        let confidence: Double
        if context.commuteMode == .unknown && context.activityLevel == .unknown {
            confidence = 0.35
        } else {
            confidence = 0.65
        }
        let sourceNote = sceneEnvironment?.travel?.evidence.isEmpty == false
            ? "已结合出行信息"
            : "出行信息按已知字段评估"
        let explanation = notes.isEmpty
            ? "没有发现明显的日常行动限制；\(sourceNote)。"
            : notes.joined(separator: "；")
        return (clamp(result), explanation, confidence)
    }

    private func wardrobeDiscovery(_ candidate: StylingCandidate, garments: [StylingGarment]) -> (Double, String, Double) {
        let oversizedCount = garments.filter { $0.fitObservation == .tooLarge }.count
        if oversizedCount > 0 && !candidate.transformations.isEmpty {
            return (91, "尝试让原本偏大的单品以新的风格关系重新进入日常衣橱。", 0.7)
        }
        return (70, "优先使用现有衣物；暂未识别到特别的闲置单品再发现机会。", 0.4)
    }

    private func simplicity(_ garments: [StylingGarment]) -> (Double, String, Double) {
        let accessoryCount = garments.filter { $0.role == .accessory }.count
        let count = garments.count
        var result = 90.0
        if count > 4 { result -= Double(count - 4) * 7 }
        if accessoryCount > 1 { result -= Double(accessoryCount - 1) * 8 }
        if count <= 2 { result -= 3 }
        return (clamp(result), "不因增加配饰或叠穿而自动加分，优先保留必要元素。", 0.65)
    }

    private func seasonTagAliases(for season: StylingSeason) -> Set<String> {
        switch season {
        case .spring: return ["spring", "春", "春季"]
        case .summer: return ["summer", "夏", "夏季"]
        case .autumn: return ["autumn", "fall", "秋", "秋季"]
        case .winter: return ["winter", "冬", "冬季"]
        case .rainySeason: return ["rainyseason", "rainy season", "雨季"]
        case .drySeason: return ["dryseason", "dry season", "旱季"]
        case .unknown: return []
        }
    }

    private func isLightColor(_ value: String?) -> Bool {
        guard let value else { return false }
        let key = normalized(value)
        return ["white", "cream", "ivory", "beige", "白", "米白", "奶油", "浅色"].contains(where: key.contains)
    }

    private func confirmedFact<Value>(_ value: Value?, attribute: String, aliases: [String] = [], for garment: StylingGarment) -> Value? {
        guard StylingAttributeConfirmation.isConfirmed(attribute, aliases: aliases, for: garment) else { return nil }
        return value
    }

    private func normalized(_ value: String) -> String {
        value.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    }

    private func clamp(_ value: Double) -> Double { min(100, max(0, value)) }
}
