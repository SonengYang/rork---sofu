import Foundation

/// Projects existing evaluation and ranking evidence into separate, traceable reason records.
/// It does not score, rank, or infer facts that are absent from the source evidence.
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

        func score(_ dimension: StylingScoreDimension) -> StylingDimensionScore? {
            evaluation.dimensionScores.first { $0.dimension == dimension }
        }
        func add(_ kind: StylingReasonKind, _ dimensionScore: StylingDimensionScore,
                 _ domain: StylingEvidenceDomain, _ label: String, _ detail: String,
                 _ sourceIDs: [String], _ sourceConfidence: Double? = nil,
                 _ evidenceGarments: [String]? = nil) {
            let groundedConfidence = sourceConfidence ?? dimensionScore.confidence
            guard dimensionScore.confidence.isFinite, (0...1).contains(dimensionScore.confidence),
                  dimensionScore.confidence >= 0.5,
                  groundedConfidence.isFinite, (0...1).contains(groundedConfidence),
                  groundedConfidence >= 0.5,
                  dimensionScore.score.isFinite, (0...100).contains(dimensionScore.score),
                  !sourceIDs.isEmpty,
                  !detail.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
            output.append(StylingReasonEvidence(
                dimension: dimensionScore.dimension, score: dimensionScore.score,
                confidence: dimensionScore.confidence, explanation: dimensionScore.explanation,
                evidenceDomain: domain, supportingGarmentIDs: garmentIDs,
                reasonKind: kind, sourceLabel: label,
                sourceEvidenceIDs: Array(Set(sourceIDs)).sorted(),
                evidenceConfidence: min(1, groundedConfidence),
                evidenceGarmentIDs: evidenceGarments ?? garmentIDs, detail: detail
            ))
        }

        // Preserve the original dimension score/explanation contract. Hard-constraint
        // success is a status, never an additional score bonus.
        for item in evaluation.dimensionScores {
            let kind: StylingReasonKind = item.dimension == .practicality ? .hardConstraintPass : .ruleEvaluation
            let label = item.dimension == .practicality ? "硬性约束检查" : "评价维度结果"
            let detail = item.dimension == .practicality
                ? "该搭配已通过当前硬性约束检查；这表示满足已知边界，不代表额外审美加分。"
                : "评价维度「\(item.dimension.rawValue)」的实际评分与解释如下；这是评价结果，不单独代表知识库命中或个人喜欢。"
            let domain: StylingEvidenceDomain
            switch item.dimension {
            case .personalStyle: domain = .personalPreference
            case .proportion: domain = .bodyProfile
            case .lifestyleFit, .occasionFit, .practicality: domain = .sceneEnvironment
            case .diversity: domain = .recommendationHistory
            case .visualHarmony, .materialHarmony, .wardrobeDiscovery, .simplicity: domain = .wardrobeFacts
            }
            add(kind, item, domain, label, detail,
                [item.dimension == .practicality ? "hard-constraint-checker" : "dimension-score:\(item.dimension.rawValue)"])
        }

        for item in evaluation.knowledgeEvidence ?? [] {
            guard item.confidence.isFinite, (0...1).contains(item.confidence),
                  !item.reference.knowledgeID.isEmpty,
                  !item.reference.dataVersion.isEmpty,
                  !item.reference.relatedGarmentIDs.isEmpty,
                  Set(item.reference.relatedGarmentIDs).isSubset(of: Set(garmentIDs)),
                  !item.observedFacts.isEmpty,
                  !item.explanation.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                  let dimension = item.dimension,
                  let sourceScore = score(dimension),
                  sourceScore.confidence.isFinite else { continue }
            add(.styleKnowledgeMatch, sourceScore, .wardrobeFacts, "知识库关联证据",
                item.explanation + "；观察事实：" + item.observedFacts.joined(separator: "、") + "。",
                [StylingKnowledgeEvidenceBuilder.stableEvidenceID(library: item.reference.library, knowledgeID: item.reference.knowledgeID, dataVersion: item.reference.dataVersion)],
                min(sourceScore.confidence, item.confidence), item.reference.relatedGarmentIDs)
        }

        for item in evaluation.styleBookEvidence ?? [] {
            guard !item.garmentIDs.isEmpty,
                  Set(item.garmentIDs).isSubset(of: Set(garmentIDs)),
                  let sourceScore = score(item.dimension ?? .visualHarmony),
                  sourceScore.confidence.isFinite, item.confidence.isFinite, (0...1).contains(item.confidence),
                  let knowledgeScore = item.score, knowledgeScore.isFinite, (0...100).contains(knowledgeScore), knowledgeScore >= 70,
                  !item.observedFacts.isEmpty,
                  !item.guidance.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { continue }
            add(.styleKnowledgeMatch, sourceScore, .wardrobeFacts, "StyleBook 专业知识",
                "知识库匹配：\(item.guidance)；观察事实：\(item.observedFacts.joined(separator: "、"))。",
                ["stylebook:\(item.id)"], min(sourceScore.confidence, item.confidence), item.garmentIDs)
        }

        for item in evaluation.anchorEvidence ?? [] {
            guard item.score.isFinite, (0...100).contains(item.score), item.score >= 70,
                  item.confidence.isFinite, (0...1).contains(item.confidence),
                  !item.observedValues.isEmpty, let sourceScore = score(item.dimension),
                  sourceScore.confidence.isFinite else { continue }
            add(.styleAnchorMatch, sourceScore, .personalPreference, "风格锚点匹配",
                "风格锚点「\(item.anchorID)」的 \(item.parameterKey) 与已记录衣物事实相符：\(item.observedValues.joined(separator: "、"))。",
                ["anchor:\(item.anchorID):\(item.parameterKey)"], min(sourceScore.confidence, item.confidence))
        }

        for item in evaluation.styleProfileEvidence ?? [] {
            guard item.scoreDelta.isFinite, item.scoreDelta > 0,
                  item.confidence.isFinite, (0...1).contains(item.confidence),
                  !item.matchedFacts.isEmpty, let sourceScore = score(.personalStyle),
                  sourceScore.confidence.isFinite else { continue }
            add(.personalProfileMatch, sourceScore, .personalPreference, "个人风格档案",
                "个人风格档案匹配：\(item.explanation)；匹配事实：\(item.matchedFacts.joined(separator: "、"))。这是档案匹配信号，不等同于本次明确表达的喜欢。",
                ["style-profile:\(item.id)"], min(sourceScore.confidence, item.confidence))
        }

        for item in evaluation.personalFitEvidence ?? [] where !item.bodyFacts.isEmpty && !item.garmentFacts.isEmpty && !item.suggestion.isEmpty {
            guard !item.garmentIDs.isEmpty,
                  Set(item.garmentIDs).isSubset(of: Set(garmentIDs)),
                  item.confidence.isFinite, (0...1).contains(item.confidence),
                  let sourceScore = score(.proportion),
                  sourceScore.confidence.isFinite else { continue }
            let confidence = min(sourceScore.confidence, item.confidence)
            guard confidence >= 0.5 else { continue }
            add(.personalFit, sourceScore, .bodyProfile, "身材与版型依据",
                "\(item.suggestion)；身体事实：\(item.bodyFacts.joined(separator: "、"))；衣物事实：\(item.garmentFacts.joined(separator: "、"))。",
                ["personal-fit:\(item.id)"], confidence, item.garmentIDs)
        }

        if let scene = request.sceneEnvironment {
            if let evidence = scene.occasion.evidence, evidence.isValid(at: date),
               evidence.confidence.isFinite, evidence.confidence >= 0.5,
               let sourceScore = score(.occasionFit), sourceScore.score >= 70,
               sourceScore.confidence.isFinite, sourceScore.confidence >= 0.5,
               !scene.occasion.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                let confidence = min(sourceScore.confidence, evidence.confidence)
                add(.sceneFit, sourceScore, .sceneEnvironment, "场景契合",
                    "场景评价参考了已确认的场合「\(scene.occasion.name)」；场合来源：\(evidence.source.rawValue)。未提供的天气或地点条件不视为已验证。",
                    ["scene:occasion:\(evidence.source.rawValue)"], confidence)
            }
            if let weather = scene.weather {
                let fields = weather.freshFieldEvidence(at: date)
                let usable = fields.keys.sorted().filter { key in
                    guard let evidence = fields[key], evidence.confidence.isFinite,
                          evidence.confidence >= 0.5 else { return false }
                    switch key {
                    case "temperatureRange": return weather.temperatureRange?.isValid == true
                    case "feelsLikeRange": return weather.feelsLikeRange?.isValid == true
                    case "humidityPercent": return weather.humidityPercent != nil
                    case "precipitation": return weather.precipitation != nil
                    case "wind": return weather.wind != nil
                    default: return false
                    }
                }
                if !usable.isEmpty, let sourceScore = score(.practicality),
                   sourceScore.score >= 70, sourceScore.confidence.isFinite,
                   sourceScore.confidence >= 0.5 {
                    let confidence = min(sourceScore.confidence, usable.compactMap { fields[$0]?.confidence }.min() ?? 0)
                    add(.sceneFit, sourceScore, .sceneEnvironment, "天气与实用性评价",
                        "实用性评价参考了有来源且仍在有效期内的天气字段：\(usable.joined(separator: "、"))。未提供或已过期的信息不作为依据。",
                        usable.map { "scene:weather:\($0):\(fields[$0]!.source.rawValue)" }, confidence)
                }
            }
        }

        for item in evaluation.feedbackEvidence ?? [] {
            guard item.scoreDelta.isFinite, (-1.5...1.5).contains(item.scoreDelta), abs(item.scoreDelta) >= 0.15,
                  item.confidence.isFinite, (0...1).contains(item.confidence),
                  let sourceScore = score(item.dimension),
                  sourceScore.confidence.isFinite else { continue }
            let confidence = min(item.confidence, sourceScore.confidence)
            guard confidence >= 0.5 else { continue }
            let direction = item.scoreDelta > 0 ? "正向" : "负向"
            add(.feedbackPreference, sourceScore, .personalPreference, "用户反馈（独立偏好证据）",
                "与本套相关的用户反馈在「\(item.dimension.rawValue)」维度呈\(direction)倾向；这是独立软偏好信号，不是硬性要求，也不代表仅凭行为次数认定喜好。",
                item.feedbackIDs.map { "feedback:\($0)" }, confidence)
        }

        for item in rankingAdjustments where item.candidateID == candidate.id &&
            item.amount.isFinite && item.amount > 0 && item.kind != .feedbackPreference {
            guard let sourceScore = score(.diversity) else { continue }
            add(.diversityTradeoff, sourceScore, .recommendationHistory, "多样性排序取舍",
                "多样性排序取舍：\(item.reason)",
                ["ranking:\(item.kind.rawValue):\(item.candidateID):\(item.comparedCandidateID ?? "none")"], 1.0)
        }
        return output
    }
}
