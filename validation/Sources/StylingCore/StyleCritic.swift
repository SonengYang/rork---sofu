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
    case garmentFact
    case visualReference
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
        let references = visualReferences.filter { reference in
            !reference.payloadReference.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty &&
            !Set(reference.garmentIDs).isDisjoint(with: selectedIDs)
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
                    id: "rule-\(score.dimension.rawValue)",
                    source: .ruleScore, dimension: dimension,
                    garmentIDs: candidate.garmentIDs,
                    statement: "规则评分 \(score.dimension.rawValue)=\(String(format: "%.1f", score.score))；\(score.explanation)"
                ))
            }
        }
        for item in evaluation.styleBookEvidence ?? [] {
            result.append(StyleCriticEvidence(
                id: "stylebook-\(item.id)", source: .styleBook,
                dimension: styleCriticDimension(item.dimension), garmentIDs: item.garmentIDs,
                statement: item.guidance + " 观察事实：" + item.observedFacts.joined(separator: "、")
            ))
        }
        for item in evaluation.anchorEvidence ?? [] {
            result.append(StyleCriticEvidence(
                id: "anchor-\(item.anchorID)-\(item.parameterKey)",
                source: .anchor, dimension: styleCriticDimension(item.dimension),
                garmentIDs: candidate.garmentIDs,
                statement: item.explanation + " 观察事实：" + item.observedValues.joined(separator: "、")
            ))
        }
        for item in evaluation.styleProfileEvidence ?? [] {
            result.append(StyleCriticEvidence(
                id: "profile-\(item.id)", source: .personalProfile,
                dimension: .overallHarmony, garmentIDs: candidate.garmentIDs,
                statement: item.explanation + " 匹配事实：" + item.matchedFacts.joined(separator: "、")
            ))
        }
        for garment in garments {
            let facts = [
                garment.colorFamily.map { "颜色=\($0)" },
                garment.colorTone.map { "色调=\($0)" },
                garment.silhouette.map { "廓形=\($0)" },
                garment.fit.map { "版型=\($0)" },
                garment.length.map { "长度=\($0)" },
                garment.fabric.map { "面料=\($0)" },
                garment.materialFeel.map { "材质感=\($0)" },
                garment.structure.map { "结构=\($0)" },
                garment.sheen.map { "光泽=\($0)" },
                garment.knit.map { "针织=\($0)" },
                garment.waistRise.map { "腰位=\($0)" },
                garment.coatLength.map { "外套长度=\($0)" }
            ].compactMap { $0 }
            if !facts.isEmpty {
                result.append(StyleCriticEvidence(
                    id: "garment-\(garment.id)", source: .garmentFact,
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
        let visualIDs = Set(evidence.filter { $0.source == .visualReference }.map(\.id))
        let dimensions = StyleCriticDimension.allCases.map { dimension -> StyleCriticDimensionReport in
            let ruleScore = ruleScore(for: dimension, evaluation: evaluation)
            guard let assessment = assessments.first(where: { $0.dimension == dimension }) else {
                return neutralDimension(dimension, ruleScore: ruleScore, reason: "模型未提供该维度的可追溯评价。")
            }
            let validIDs = Array(Set(assessment.evidenceIDs.filter { evidenceByID[$0] != nil })).sorted()
            let hasVisualSupport = !Set(validIDs).isDisjoint(with: visualIDs)
            let score = assessment.visualScore.flatMap { value -> Double? in
                guard value.isFinite, hasVisualSupport else { return nil }
                return min(100, max(0, value))
            }
            let supportedIDs = score == nil ? [] : validIDs
            let garmentIDs = Array(Set(supportedIDs.flatMap { evidenceByID[$0]?.garmentIDs ?? [] })).sorted()
            let summary = score == nil
                ? "缺少可追溯的视觉证据，本维度保持中性；不推断实际视觉效果。"
                : assessment.summary
            let confidence = score == nil ? 0 : min(1, max(0, assessment.confidence.isFinite ? assessment.confidence : 0))
            return StyleCriticDimensionReport(
                dimension: dimension, ruleScore: ruleScore, visualScore: score,
                difference: score.flatMap { visual in ruleScore.map { visual - $0 } },
                confidence: confidence, summary: summary,
                evidenceIDs: supportedIDs, garmentIDs: garmentIDs,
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
            difference: nil, confidence: 0, summary: reason,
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
        let values = evaluation.dimensionScores.filter { sourceDimensions.contains($0.dimension) }.map(\.score)
        guard !values.isEmpty else { return nil }
        return values.reduce(0, +) / Double(values.count)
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
