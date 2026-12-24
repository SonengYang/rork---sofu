import Foundation

/// Projects existing evidence into reasons. It never scores, ranks, or infers missing facts.
enum StylingRecommendationReasonGenerator {
    static func generate(
        candidate: StylingCandidate,
        evaluation: StylingEvaluation,
        rankingAdjustments: [StylingRankingAdjustment] = [],
        request: StylingRequest,
        asOf date: Date = Date()
    ) -> [StylingReasonEvidence] {
        guard evaluation.candidateID == candidate.id, evaluation.isEligible else { return [] }
        var output: [StylingReasonEvidence] = []
        let garmentIDs = candidate.garmentIDs

        func add(_ kind: StylingReasonKind, _ dimension: StylingScoreDimension,
                 _ domain: StylingEvidenceDomain, _ score: Double, _ confidence: Double,
                 _ label: String, _ explanation: String, _ sourceIDs: [String],
                 _ garments: [String]? = nil) {
            guard confidence.isFinite, confidence >= 0.5, score.isFinite,
                  !sourceIDs.isEmpty,
                  !explanation.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
            output.append(StylingReasonEvidence(
                dimension: dimension, score: min(100, max(0, score)),
                confidence: min(1, confidence), explanation: explanation,
                evidenceDomain: domain, supportingGarmentIDs: garments ?? garmentIDs,
                reasonKind: kind, sourceLabel: label,
                sourceEvidenceIDs: Array(Set(sourceIDs)).sorted()
            ))
        }

        // Eligibility comes from the existing hard-constraint prefilter/checker.
        add(.hardConstraintPass, .practicality, .wardrobeFacts, 100,
            1.0, "硬性约束检查",
            "该搭配已通过当前硬性约束检查；这表示满足已知边界，不代表额外审美加分。",
            ["hard-constraint-checker"])

        // These are score summaries only; their source is explicitly labelled as rule evaluation.
        for item in evaluation.dimensionScores where item.score >= 70 {
            let domain: StylingEvidenceDomain
            switch item.dimension {
            case .personalStyle: domain = .personalPreference
            case .proportion: domain = .bodyProfile
            case .lifestyleFit, .occasionFit, .practicality: domain = .sceneEnvironment
            case .diversity: domain = .recommendationHistory
            case .visualHarmony, .materialHarmony, .wardrobeDiscovery, .simplicity: domain = .wardrobeFacts
            }
            add(.ruleEvaluation, item.dimension, domain, item.score, item.confidence,
                "评价维度结果",
                "评价在「\(item.dimension.rawValue)」维度得到 \(Int(item.score.rounded())) 分：\(item.explanation)",
                ["dimension-score:\(item.dimension.rawValue)"])
        }

        for item in evaluation.styleBookEvidence ?? [] {
            guard let score = item.score, score >= 70, !item.observedFacts.isEmpty,
                  !item.guidance.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { continue }
            add(.styleKnowledgeMatch, item.dimension ?? .visualHarmony, .wardrobeFacts,
                score, item.confidence, "StyleBook 专业知识",
                "知识库匹配：\(item.guidance)；观察事实：\(item.observedFacts.joined(separator: "、"))。",
                ["stylebook:\(item.id)"], item.garmentIDs)
        }
        for item in evaluation.anchorEvidence ?? [] where item.score >= 70 && !item.observedValues.isEmpty {
            add(.styleAnchorMatch, item.dimension, .personalPreference, item.score, item.confidence,
                "风格锚点匹配",
                "风格锚点「\(item.anchorID)」的 \(item.parameterKey) 与已记录衣物事实相符：\(item.observedValues.joined(separator: "、"))。",
                ["anchor:\(item.anchorID):\(item.parameterKey)"])
        }
        let personalStyleScore = evaluation.dimensionScores.first { $0.dimension == .personalStyle }
        for item in evaluation.styleProfileEvidence ?? [] where item.scoreDelta > 0 && !item.matchedFacts.isEmpty {
            guard let score = personalStyleScore else { continue }
            add(.personalProfileMatch, .personalStyle, .personalPreference,
                score.score, min(score.confidence, item.confidence), "个人风格档案",
                "个人风格档案匹配：\(item.explanation)；匹配事实：\(item.matchedFacts.joined(separator: "、"))。这是档案匹配信号，不等同于本次明确表达的喜欢。",
                ["style-profile:\(item.id)"])
        }
        let proportionScore = evaluation.dimensionScores.first { $0.dimension == .proportion }
        for item in evaluation.personalFitEvidence ?? [] where !item.bodyFacts.isEmpty && !item.garmentFacts.isEmpty && !item.suggestion.isEmpty {
            guard let score = proportionScore else { continue }
            add(.personalFit, .proportion, .bodyProfile, score.score, min(score.confidence, item.confidence), "身材与版型依据",
                "\(item.suggestion)；身体事实：\(item.bodyFacts.joined(separator: "、"))；衣物事实：\(item.garmentFacts.joined(separator: "、"))。",
                ["personal-fit:\(item.id)"], item.garmentIDs)
        }

        if let scene = request.sceneEnvironment {
            let occasionScore = evaluation.dimensionScores.first { $0.dimension == .occasionFit }
            if let evidence = scene.occasion.evidence, evidence.isValid(at: date),
               evidence.confidence >= 0.5, let score = occasionScore,
               score.score >= 70, score.confidence >= 0.5,
               !scene.occasion.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                add(.sceneFit, .occasionFit, .sceneEnvironment, score.score,
                    min(score.confidence, evidence.confidence), "场景契合",
                    "场景评价参考了已确认的场合「\(scene.occasion.name)」；场合来源：\(evidence.source.rawValue)。未提供的天气或地点条件不视为已验证。",
                    ["scene:occasion:\(evidence.source.rawValue)"])
            }
            if let weather = scene.weather {
                let fields = weather.freshFieldEvidence(at: date)
                let usable = fields.keys.sorted().filter { key in
                    guard let evidence = fields[key], evidence.confidence >= 0.5 else { return false }
                    switch key {
                    case "temperatureRange": return weather.temperatureRange?.isValid == true
                    case "feelsLikeRange": return weather.feelsLikeRange?.isValid == true
                    case "humidityPercent": return weather.humidityPercent != nil
                    case "precipitation": return weather.precipitation != nil
                    case "wind": return weather.wind != nil
                    default: return false
                    }
                }
                if !usable.isEmpty, let score = evaluation.dimensionScores.first(where: { $0.dimension == .practicality }),
                   score.score >= 70, score.confidence >= 0.5 {
                    add(.sceneFit, .practicality, .sceneEnvironment, score.score,
                        min(score.confidence, usable.compactMap { fields[$0]?.confidence }.min() ?? 0),
                        "天气与实用性评价",
                        "实用性评价参考了有来源且仍在有效期内的天气字段：\(usable.joined(separator: "、"))。未提供或已过期的信息不作为依据。",
                        usable.map { "scene:weather:\($0):\(fields[$0]!.source.rawValue)" })
                }
            }
        }

        for item in evaluation.feedbackEvidence ?? [] where abs(item.scoreDelta) >= 0.15 {
            guard let score = evaluation.dimensionScores.first(where: { $0.dimension == item.dimension }) else { continue }
            let direction = item.scoreDelta > 0 ? "正向" : "负向"
            add(.feedbackPreference, item.dimension, .personalPreference, score.score,
                min(item.confidence, score.confidence), "用户反馈（独立偏好证据）",
                "与本套相关的用户反馈在「\(item.dimension.rawValue)」维度呈\(direction)倾向；这是独立软偏好信号，不是硬性要求，也不代表仅凭行为次数认定喜好。",
                item.feedbackIDs.map { "feedback:\($0)" })
        }

        for item in rankingAdjustments where item.amount > 0 {
            let feedback = item.kind == .feedbackPreference
            let kind: StylingReasonKind = feedback ? .feedbackPreference : .diversityTradeoff
            let label = feedback ? "用户反馈（排序阶段的独立软偏好）" : "多样性排序取舍"
            let text = feedback
                ? "排序阶段根据已记录的负向反馈应用软惩罚：\(item.reason)"
                : "多样性排序取舍：\(item.reason)"
            let rankingScore = evaluation.dimensionScores.first { $0.dimension == .diversity }?.score ?? evaluation.weightedScore
            add(kind, .diversity, feedback ? .personalPreference : .recommendationHistory,
                rankingScore, 0.7, label, text,
                ["ranking:\(item.kind.rawValue):\(item.candidateID):\(item.comparedCandidateID ?? "none")"])
        }
        return output
    }
}
