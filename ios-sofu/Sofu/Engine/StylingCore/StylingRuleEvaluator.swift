import Foundation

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
        let byID = Dictionary(garments.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        let selected = candidate.garmentIDs.compactMap { byID[$0] }
        let findings = StylingHardConstraintChecker.inspect(
            candidate,
            garments: garments,
            preferences: preferences,
            request: request
        )

        let scores: [StylingDimensionScore] = [
            score(.personalStyle, personalStyle(candidate, garments: selected, preferences: preferences, request: request)),
            score(.visualHarmony, visualHarmony(selected)),
            score(.proportion, proportion(candidate, garments: selected, body: body)),
            score(.lifestyleFit, lifestyleFit(selected, context: request.lifestyle)),
            score(.occasionFit, occasionFit(selected, occasion: request.lifestyle.occasion)),
            score(.practicality, practicality(selected, context: request.lifestyle)),
            score(.wardrobeDiscovery, wardrobeDiscovery(candidate, garments: selected)),
            score(.simplicity, simplicity(selected)),
            score(.diversity, request.recentOutfitSignatures.contains(candidate.signature) ? (0, "最近已经推荐过这套组合。", 0.9) : (75, "与近期搭配记录没有完全重复。", 0.55))
        ]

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

        let fieldConfidences = selected.flatMap { $0.fieldConfidence.values }
        let confidence = fieldConfidences.isEmpty
            ? 0.45
            : min(0.95, max(0.35, 0.35 + fieldConfidences.reduce(0, +) / Double(fieldConfidences.count) * 0.6))

        return StylingEvaluation(
            candidateID: candidate.id,
            findings: findings,
            dimensionScores: scores,
            weightedScore: findings.contains(where: { $0.severity == .hard }) ? 0 : weighted,
            confidence: confidence,
            revisionSuggestions: suggestions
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
        request: StylingRequest
    ) -> (Double, String, Double) {
        let preferred = preferences.preferredStyleFamilies.map(normalized)
        let disliked = preferences.dislikedStyleFamilies.map(normalized)
        let direction = normalized(candidate.styleDirection)
        if disliked.contains(direction) { return (25, "该风格方向与用户明确表达的不喜欢偏好冲突。", 0.9) }
        if !request.preferredGarmentIDs.isDisjoint(with: Set(candidate.garmentIDs)) {
            return (98, "优先使用了用户本次指定的单品。", 0.95)
        }
        guard !preferences.preferredStyleFamilies.isEmpty else {
            return (75, "没有足够的明确风格偏好，先采用自然、克制的日常表达。", 0.35)
        }
        if preferred.contains(direction) { return (94, "造型方向符合用户偏好的风格。", 0.9) }
        let cueMatches = garments.flatMap(\.styleCues).filter { cue in preferred.contains(normalized(cue)) }.count
        if cueMatches > 0 { return (80, "单品中包含用户偏好的风格线索。", 0.65) }
        return (68, "保留个人风格基础，同时尝试轻度变化。", 0.55)
    }

    private func visualHarmony(_ garments: [StylingGarment]) -> (Double, String, Double) {
        let colors = garments.compactMap { $0.colorFamily?.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
        guard colors.count >= 2 else { return (76, "可识别的颜色信息有限，不对未知颜色作负面判断。", 0.35) }
        let unique = Set(colors.map(normalized))
        let accents = garments.filter(\.isAccent).count
        if unique.count <= 3 && accents <= 1 { return (88, "色彩数量克制，整体容易保持协调。", 0.65) }
        if unique.count <= 5 { return (76, "色彩有一定变化，建议检查视觉重点是否清晰。", 0.5) }
        return (65, "颜色种类较多，可以尝试减少一个非必要色彩。", 0.45)
    }

    private func proportion(
        _ candidate: StylingCandidate,
        garments: [StylingGarment],
        body: BodyProportionProfile?
    ) -> (Double, String, Double) {
        guard let body, body.confidence >= 0.35 else {
            return (72, "身体比例信息不足，采用中性评价，不推断用户身材短板。", 0.25)
        }
        var result = 78.0
        var notes: [String] = ["身体比例数据只作为轻度参考；在缺少统一比例策略标签时，不擅自推断身材问题。"]
        if garments.contains(where: { $0.fitObservation == .tooLarge }) {
            if candidate.transformations.contains(where: { $0.id.hasPrefix("reinterpret-oversized") }) {
                result += 5
                notes.append("偏大单品有可尝试的宽松造型处理方向")
            } else {
                notes.append("偏大单品仍需结合真实上身效果检查整体轮廓")
            }
        }
        return (clamp(result), notes.joined(separator: "；"), body.confidence)
    }

    private func lifestyleFit(_ garments: [StylingGarment], context: StylingLifestyleContext) -> (Double, String, Double) {
        var result = 88.0
        var notes: [String] = []
        if let temperature = context.weather.feelsLikeCelsius {
            for garment in garments {
                if let min = garment.minimumComfortTemperature, temperature < Double(min) {
                    result -= 9
                    notes.append("\(garment.name)可能偏薄")
                }
                if let max = garment.maximumComfortTemperature, temperature > Double(max) {
                    result -= 7
                    notes.append("\(garment.name)可能偏暖")
                }
            }
        }
        if context.weather.isRaining == true || (context.weather.precipitationProbability ?? 0) >= 60 {
            if garments.contains(where: { $0.role == .bottom && isLightColor($0.colorFamily) }) {
                result -= 5
                notes.append("雨天浅色下装需要考虑泥水清洁")
            }
        }
        return (clamp(result), notes.isEmpty ? "没有发现明显的天气适配问题。" : notes.joined(separator: "；"), context.weather.feelsLikeCelsius == nil ? 0.4 : 0.75)
    }

    private func occasionFit(_ garments: [StylingGarment], occasion: String) -> (Double, String, Double) {
        let values = garments.compactMap(\.formality)
        guard !values.isEmpty else { return (72, "单品正式程度资料不足，保持中性评价。", 0.3) }
        let average = Double(values.reduce(0, +)) / Double(values.count)
        let target: Double
        switch occasion {
        case "通勤", "见客户": target = 3.0
        case "商务正装", "面试", "婚礼": target = 4.5
        case "约会", "聚会": target = 2.8
        case "运动", "户外": target = 1.8
        default: target = 2.5
        }
        let distance = abs(average - target)
        return (clamp(96 - distance * 15), "整体正式程度与当前场合的匹配程度。", 0.55)
    }

    private func practicality(_ garments: [StylingGarment], context: StylingLifestyleContext) -> (Double, String, Double) {
        var result = 88.0
        var notes: [String] = []
        if context.commuteMode == .cycling || context.commuteMode == .motorcycle {
            if garments.contains(where: { ($0.role == .bottom || $0.role == .outerwear) && $0.length == "floor" }) {
                result -= 22
                notes.append("过长衣摆或裤脚可能影响骑行安全")
            }
        }
        return (clamp(result), notes.isEmpty ? "没有发现明显的日常行动限制。" : notes.joined(separator: "；"), 0.55)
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

    private func isLightColor(_ value: String?) -> Bool {
        guard let value else { return false }
        let key = normalized(value)
        return ["white", "cream", "ivory", "beige", "白", "米白", "奶油", "浅色"].contains(where: key.contains)
    }

    private func normalized(_ value: String) -> String {
        value.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    }

    private func clamp(_ value: Double) -> Double { min(100, max(0, value)) }
}
