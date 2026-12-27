import Foundation

/// Visual critique is deliberately independent from deterministic rule scoring.
/// A model adapter can implement this protocol without gaining authority over eligibility or ranking.
protocol StyleCriticAssessing: Sendable {
    func assess(_ request: StyleCriticRequest) async throws -> [StyleCriticModelAssessment]
}

enum StyleCriticDimension: String, Codable, CaseIterable, Sendable {
    case color
    case proportion
    case material
    case stylingMethod
    case overallHarmony
}

enum StyleCriticEvidenceSource: String, Codable, Sendable {
    case ruleScore
    case styleBook
    case anchor
    case personalProfile
    case feedback
    case garmentFact
    case visualReference
    /// Knowledge references are context only and are never visual observations.
    case knowledge
}

/// An opaque reference to an image or visual payload held by the calling application.
/// The core never downloads, edits, or infers image content from a URL.
struct StyleCriticVisualReference: Codable, Hashable, Sendable, Identifiable {
    var id: String
    var garmentIDs: [String]
    var payloadReference: String
    var description: String?

    init(id: String, garmentIDs: [String], payloadReference: String, description: String? = nil) {
        self.id = id
        self.garmentIDs = Array(Set(garmentIDs)).sorted()
        self.payloadReference = payloadReference
        self.description = description
    }

    private enum CodingKeys: String, CodingKey {
        case id, garmentIDs, payloadReference, description
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.init(
            id: try container.decode(String.self, forKey: .id),
            garmentIDs: try container.decode([String].self, forKey: .garmentIDs),
            payloadReference: try container.decode(String.self, forKey: .payloadReference),
            description: try container.decodeIfPresent(String.self, forKey: .description)
        )
    }
}

struct StyleCriticEvidence: Codable, Hashable, Sendable, Identifiable {
    var id: String
    var source: StyleCriticEvidenceSource
    var dimension: StyleCriticDimension?
    var garmentIDs: [String]
    var statement: String
}

/// The provider receives immutable facts, the completed deterministic evaluation,
/// and explicit visual references. It returns evidence-linked assessments, not a verdict.
struct StyleCriticRequest: Sendable {
    var candidate: StylingCandidate
    var garments: [StylingGarment]
    var ruleEvaluation: StylingEvaluation
    var visualReferences: [StyleCriticVisualReference]
    var evidence: [StyleCriticEvidence]
}

struct StyleCriticModelAssessment: Codable, Hashable, Sendable {
    var dimension: StyleCriticDimension
    var visualScore: Double?
    var confidence: Double
    var summary: String
    var evidenceIDs: [String]
    var recommendation: String?

    init(
        dimension: StyleCriticDimension,
        visualScore: Double?,
        confidence: Double,
        summary: String,
        evidenceIDs: [String],
        recommendation: String? = nil
    ) {
        self.dimension = dimension
        self.visualScore = visualScore
        self.confidence = confidence
        self.summary = summary
        self.evidenceIDs = evidenceIDs
        self.recommendation = recommendation
    }
}

struct StyleCriticDimensionReport: Codable, Hashable, Sendable, Identifiable {
    var id: StyleCriticDimension { dimension }
    var dimension: StyleCriticDimension
    /// Existing deterministic score; it is never overwritten by visual critique.
    var ruleScore: Double?
    /// AI visual score is nil unless a real visual reference and traceable visual evidence exist.
    var visualScore: Double?
    /// visualScore - ruleScore; nil when either side is unavailable.
    var difference: Double?
    /// Plain-language explanation of the rule/visual gap; nil when either score is absent.
    var differenceExplanation: String? = nil
    var confidence: Double
    var summary: String
    var evidenceIDs: [String]
    var garmentIDs: [String]
    var recommendation: String?
}

struct StyleCriticReport: Codable, Hashable, Sendable {
    var candidateID: String
    var dimensions: [StyleCriticDimensionReport]
    var findings: [String]
    /// Copied from deterministic evaluation. StyleCritic cannot change hard eligibility.
    var hasHardViolation: Bool
    var isEligible: Bool
    var providerUnavailable: Bool
}

enum StyleCriticEvidenceIdentity {
    static func id(source: StyleCriticEvidenceSource, components: [String]) -> String {
        func component(_ value: String) -> String {
            value.isEmpty ? "N" : "S\(value.utf8.count):\(value)"
        }
        return "style-critic-v1-\(source.rawValue)-" + components.map(component).joined()
    }
}

struct StyleCritic: Sendable {
    var assessor: any StyleCriticAssessing

    init(assessor: any StyleCriticAssessing) {
        self.assessor = assessor
    }

    /// Runs only when the caller supplies actual visual references.
    /// Failure or missing visual evidence produces a neutral report, never a guessed score.
    func evaluate(
        candidate: StylingCandidate,
        garments: [StylingGarment],
        ruleEvaluation: StylingEvaluation,
        visualReferences: [StyleCriticVisualReference]
    ) async -> StyleCriticReport {
        let selectedIDs = Set(candidate.garmentIDs)
        let selected = garments.filter { selectedIDs.contains($0.id) }
        // A reference is accepted only when the caller supplies a non-empty opaque image
        // payload handle and explicitly associates it with at least one selected garment.
        // Strip unrelated IDs so visual evidence cannot leak across candidate items.
        var seenReferenceIDs = Set<String>()
        let references = visualReferences.compactMap { reference -> StyleCriticVisualReference? in
            let id = reference.id.trimmingCharacters(in: .whitespacesAndNewlines)
            let payload = reference.payloadReference.trimmingCharacters(in: .whitespacesAndNewlines)
            let associatedIDs = Set(reference.garmentIDs).intersection(selectedIDs).sorted()
            guard !id.isEmpty, !payload.isEmpty, !associatedIDs.isEmpty,
                  seenReferenceIDs.insert(id).inserted else { return nil }
            return StyleCriticVisualReference(
                id: StyleCriticEvidenceIdentity.id(source: .visualReference, components: [id]),
                garmentIDs: associatedIDs, payloadReference: payload,
                description: reference.description
            )
        }
        let evidence = Self.makeEvidence(
            candidate: candidate, garments: selected,
            evaluation: ruleEvaluation, visualReferences: references
        )

        guard !references.isEmpty else {
            return Self.neutralReport(
                candidateID: candidate.id, evaluation: ruleEvaluation,
                findings: ["未提供真实穿搭视觉资料，StyleCritic 不生成视觉表现分数。"],
                providerUnavailable: false
            )
        }

        let request = StyleCriticRequest(
            candidate: candidate, garments: selected,
            ruleEvaluation: ruleEvaluation, visualReferences: references,
            evidence: evidence
        )
        do {
            let modelAssessments = try await assessor.assess(request)
            return Self.validatedReport(
                candidateID: candidate.id, evaluation: ruleEvaluation,
                evidence: evidence, assessments: modelAssessments
            )
        } catch {
            return Self.neutralReport(
                candidateID: candidate.id, evaluation: ruleEvaluation,
                findings: ["StyleCritic 辅助评价暂不可用，保留原规则评分，不影响候选资格。"],
                providerUnavailable: true
            )
        }
    }

    private static func makeEvidence(
        candidate: StylingCandidate,
        garments: [StylingGarment],
        evaluation: StylingEvaluation,
        visualReferences: [StyleCriticVisualReference]
    ) -> [StyleCriticEvidence] {
        var result: [StyleCriticEvidence] = []
        for score in evaluation.dimensionScores {
            let dimensions: [StyleCriticDimension]
            switch score.dimension {
            case .visualHarmony: dimensions = [.color, .overallHarmony]
            case .proportion: dimensions = [.proportion]
            case .materialHarmony: dimensions = [.material]
            case .simplicity: dimensions = [.stylingMethod, .overallHarmony]
            default: dimensions = []
            }
            for dimension in dimensions {
                result.append(StyleCriticEvidence(
                    id: StyleCriticEvidenceIdentity.id(source: .ruleScore, components: [score.dimension.rawValue, dimension.rawValue]),
                    source: .ruleScore, dimension: dimension,
                    garmentIDs: candidate.garmentIDs,
                    statement: "规则评分 \(score.dimension.rawValue)=\(String(format: "%.1f", score.score))；\(score.explanation)"
                ))
            }
        }
        for item in evaluation.styleBookEvidence ?? [] {
            result.append(StyleCriticEvidence(
                id: StyleCriticEvidenceIdentity.id(source: .styleBook, components: [item.id]), source: .styleBook,
                dimension: styleCriticDimension(item.dimension), garmentIDs: item.garmentIDs,
                statement: item.guidance + " 观察事实：" + item.observedFacts.joined(separator: "、")
            ))
        }
        for item in evaluation.anchorEvidence ?? [] {
            result.append(StyleCriticEvidence(
                id: StyleCriticEvidenceIdentity.id(source: .anchor, components: [item.anchorID, item.parameterKey]),
                source: .anchor, dimension: styleCriticDimension(item.dimension),
                garmentIDs: candidate.garmentIDs,
                statement: item.explanation + " 观察事实：" + item.observedValues.joined(separator: "、")
            ))
        }
        for item in evaluation.feedbackEvidence ?? [] {
            result.append(StyleCriticEvidence(
                id: item.id, source: .feedback,
                dimension: styleCriticDimension(item.dimension),
                garmentIDs: candidate.garmentIDs,
                statement: item.explanation + " 反馈记录：" + item.feedbackIDs.joined(separator: "、")
            ))
        }
        for item in evaluation.styleProfileEvidence ?? [] {
            result.append(StyleCriticEvidence(
                id: StyleCriticEvidenceIdentity.id(source: .personalProfile, components: [item.id]), source: .personalProfile,
                dimension: .overallHarmony, garmentIDs: candidate.garmentIDs,
                statement: item.explanation + " 匹配事实：" + item.matchedFacts.joined(separator: "、")
            ))
        }
        for garment in garments {
            // Never pass unconfirmed/zero-confidence legacy values to the visual model.
            let facts = [
                confirmedValue(garment, "color", garment.colorFamily, aliases: StylingAttributeConfirmation.canonicalAliases(for: "color")).map { "颜色=\($0)" },
                confirmedValue(garment, "color", garment.colorTone, aliases: StylingAttributeConfirmation.canonicalAliases(for: "color")).map { "色调=\($0)" },
                confirmedValue(garment, "silhouette", garment.silhouette).map { "廓形=\($0)" },
                confirmedValue(garment, "fit", garment.fit).map { "版型=\($0)" },
                confirmedValue(garment, "length", garment.length).map { "长度=\($0)" },
                confirmedValue(garment, "fabric", garment.fabric).map { "面料=\($0)" },
                confirmedValue(garment, "materialFeel", garment.materialFeel).map { "材质感=\($0)" },
                confirmedValue(garment, "structure", garment.structure).map { "结构=\($0)" },
                confirmedValue(garment, "sheen", garment.sheen).map { "光泽=\($0)" },
                confirmedValue(garment, "knit", garment.knit).map { "针织=\($0)" },
                confirmedValue(garment, "waistRise", garment.waistRise).map { "腰位=\($0)" },
                confirmedValue(garment, "coatLength", garment.coatLength).map { "外套长度=\($0)" }
            ].compactMap { $0 }
            if !facts.isEmpty {
                result.append(StyleCriticEvidence(
                    id: StyleCriticEvidenceIdentity.id(source: .garmentFact, components: [garment.id]), source: .garmentFact,
                    dimension: nil, garmentIDs: [garment.id],
                    statement: "\(garment.id)（\(garment.name)）：" + facts.joined(separator: "；")
                ))
            }
        }
        for reference in visualReferences {
            result.append(StyleCriticEvidence(
                id: reference.id, source: .visualReference,
                dimension: nil, garmentIDs: reference.garmentIDs,
                statement: reference.description ?? "用户提供的穿搭视觉资料。"
            ))
        }
        return result
    }

    private static func validatedReport(
        candidateID: String,
        evaluation: StylingEvaluation,
        evidence: [StyleCriticEvidence],
        assessments: [StyleCriticModelAssessment]
    ) -> StyleCriticReport {
        let evidenceByID = Dictionary(evidence.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        let dimensions = StyleCriticDimension.allCases.map { dimension -> StyleCriticDimensionReport in
            let ruleScore = ruleScore(for: dimension, evaluation: evaluation)
            guard let assessment = assessments.first(where: { $0.dimension == dimension }) else {
                return neutralDimension(dimension, ruleScore: ruleScore, reason: "模型未提供该维度的可追溯评价。")
            }
            let validIDs = Array(Set(assessment.evidenceIDs.filter { evidenceByID[$0] != nil })).sorted()
            let referencedImages = validIDs.compactMap { evidenceByID[$0] }
                .filter { $0.source == .visualReference }
            // Non-image evidence may support an assessment only when every associated
            // garment is also visible in one of the explicitly referenced images.
            let visibleGarmentIDs = Set(referencedImages.flatMap(\.garmentIDs))
            let supportedIDs = validIDs.filter { id in
                guard let item = evidenceByID[id],
                      item.dimension == nil || item.dimension == dimension || item.dimension == .overallHarmony else { return false }
                if item.source == .visualReference { return true }
                return !item.garmentIDs.isEmpty && Set(item.garmentIDs).isSubset(of: visibleGarmentIDs)
            }
            let hasVisualSupport = !referencedImages.isEmpty &&
                supportedIDs.contains { evidenceByID[$0]?.source == .visualReference }
            let score = assessment.visualScore.flatMap { value -> Double? in
                guard value.isFinite, hasVisualSupport else { return nil }
                return min(100, max(0, value))
            }
            let acceptedIDs = score == nil ? [] : supportedIDs
            let garmentIDs = Array(Set(acceptedIDs.flatMap { evidenceByID[$0]?.garmentIDs ?? [] })).sorted()
            let difference = score.flatMap { visual in ruleScore.map { visual - $0 } }
            let differenceExplanation = difference.map { explainDifference($0, dimension: dimension) }
            let modelSummary = assessment.summary.trimmingCharacters(in: .whitespacesAndNewlines)
            let summary = score == nil
                ? "缺少与本维度及相关单品关联的可追溯视觉证据，本维度保持中性；不推断实际视觉效果。"
                : (modelSummary.isEmpty ? "视觉模型未提供文字说明；仅保留有证据支持的维度分数。" : modelSummary)
            let confidence = score == nil ? 0 : min(1, max(0, assessment.confidence.isFinite ? assessment.confidence : 0))
            return StyleCriticDimensionReport(
                dimension: dimension, ruleScore: ruleScore, visualScore: score,
                difference: difference, differenceExplanation: differenceExplanation,
                confidence: confidence, summary: summary,
                evidenceIDs: acceptedIDs, garmentIDs: garmentIDs,
                recommendation: score == nil ? nil : assessment.recommendation
            )
        }
        let hasVisualScores = dimensions.contains { $0.visualScore != nil }
        return StyleCriticReport(
            candidateID: candidateID, dimensions: dimensions,
            findings: hasVisualScores ? [] : ["模型结果未能提供有效且可追溯的视觉证据，所有视觉分数均保持中性。"],
            hasHardViolation: evaluation.hasHardViolation,
            isEligible: evaluation.isEligible,
            providerUnavailable: false
        )
    }

    private static func neutralReport(
        candidateID: String,
        evaluation: StylingEvaluation,
        findings: [String],
        providerUnavailable: Bool
    ) -> StyleCriticReport {
        StyleCriticReport(
            candidateID: candidateID,
            dimensions: StyleCriticDimension.allCases.map {
                neutralDimension($0, ruleScore: ruleScore(for: $0, evaluation: evaluation),
                                 reason: "没有足够视觉证据；保留规则评分，不推断实际视觉表现。")
            },
            findings: findings,
            hasHardViolation: evaluation.hasHardViolation,
            isEligible: evaluation.isEligible,
            providerUnavailable: providerUnavailable
        )
    }

    private static func neutralDimension(
        _ dimension: StyleCriticDimension,
        ruleScore: Double?,
        reason: String
    ) -> StyleCriticDimensionReport {
        StyleCriticDimensionReport(
            dimension: dimension, ruleScore: ruleScore, visualScore: nil,
            difference: nil, differenceExplanation: nil, confidence: 0, summary: reason,
            evidenceIDs: [], garmentIDs: [], recommendation: nil
        )
    }

    private static func ruleScore(
        for dimension: StyleCriticDimension,
        evaluation: StylingEvaluation
    ) -> Double? {
        let sourceDimensions: [StylingScoreDimension]
        switch dimension {
        case .color: sourceDimensions = [.visualHarmony]
        case .proportion: sourceDimensions = [.proportion]
        case .material: sourceDimensions = [.materialHarmony]
        case .stylingMethod: sourceDimensions = [.simplicity]
        case .overallHarmony: sourceDimensions = [.visualHarmony, .materialHarmony, .proportion, .simplicity]
        }
        let values = evaluation.dimensionScores
            .filter {
                sourceDimensions.contains($0.dimension)
                    && $0.score.isFinite
                    && (0...100).contains($0.score)
            }
            .map(\.score)
        guard !values.isEmpty else { return nil }
        return values.reduce(0, +) / Double(values.count)
    }

    /// A field with explicit zero confidence or AI-unconfirmed provenance is not evidence.
    /// Legacy fixtures without provenance remain compatible with their existing confirmed values.
    private static func confirmedValue(
        _ garment: StylingGarment,
        _ field: String,
        _ value: String?,
        aliases: [String] = []
    ) -> String? {
        guard let value, !value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              StylingAttributeConfirmation.isConfirmed(field, aliases: aliases, for: garment) else {
            return nil
        }
        return value
    }

    private static func explainDifference(_ difference: Double, dimension: StyleCriticDimension) -> String {
        let name: String
        switch dimension {
        case .color: name = "色彩"
        case .proportion: name = "比例"
        case .material: name = "材质"
        case .stylingMethod: name = "搭配手法"
        case .overallHarmony: name = "整体协调"
        }
        if difference >= 10 {
            return "\(name)视觉评价比规则评价高 \(String(format: "%.1f", difference)) 分；可作为规则未覆盖视觉表现的补充观察，不覆盖规则结论。"
        }
        if difference <= -10 {
            return "\(name)视觉评价比规则评价低 \(String(format: "%.1f", abs(difference))) 分；建议检查视觉呈现与结构化规则之间的落差，仍以规则约束决定资格。"
        }
        return "\(name)视觉评价与规则评价接近（差值 \(String(format: "%+.1f", difference)) 分）；视觉结果仅作补充，不改变规则分。"
    }

    private static func styleCriticDimension(_ dimension: StylingScoreDimension?) -> StyleCriticDimension? {
        switch dimension {
        case .visualHarmony: return .color
        case .proportion: return .proportion
        case .materialHarmony: return .material
        case .simplicity: return .stylingMethod
        case .personalStyle, .lifestyleFit, .occasionFit, .practicality, .wardrobeDiscovery, .diversity, .none:
            return nil
        }
    }
}
