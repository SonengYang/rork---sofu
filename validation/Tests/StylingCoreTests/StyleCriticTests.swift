import Foundation
import Testing
@testable import StylingCore

private actor FixedStyleCriticAssessor: StyleCriticAssessing {
    private let output: [StyleCriticModelAssessment]
    private(set) var receivedRequest: StyleCriticRequest?

    init(output: [StyleCriticModelAssessment]) {
        self.output = output
    }

    func assess(_ request: StyleCriticRequest) async throws -> [StyleCriticModelAssessment] {
        receivedRequest = request
        return output
    }

    func wasCalled() -> Bool { receivedRequest != nil }
}

struct StyleCriticTests {
    private func fixture() async throws -> (StylingCandidate, [StylingGarment], StylingEvaluation) {
        let garments = [
            StylingGarment(id: "top", name: "短款挺括衬衫", role: .top,
                colorFamily: "棕", fit: "loose", length: "short", fabric: "棉",
                materialFeel: "crisp", structure: "crisp"),
            StylingGarment(id: "bottom", name: "高腰柔软长裤", role: .bottom,
                colorFamily: "米色", fit: "regular", fabric: "羊毛",
                materialFeel: "soft", waistRise: "high")
        ]
        let candidate = StylingCandidate(garmentIDs: ["top", "bottom"], styleDirection: "日常")
        let evaluation = try await StylingRuleEvaluator().evaluate(
            candidate, garments: garments, preferences: StylingPreferenceProfile(),
            body: BodyProportionProfile(torsoToLegs: 0.75, confidence: 0.8),
            request: StylingRequest()
        )
        return (candidate, garments, evaluation)
    }

    @Test func visualCritiqueIsDimensionedTraceableAndSeparateFromRuleScores() async throws {
        let (candidate, garments, evaluation) = try await fixture()
        let visual = StyleCriticVisualReference(
            id: "look-photo-1", garmentIDs: ["top", "bottom"],
            payloadReference: "opaque-image-ref-1", description: "用户本次整套正面穿搭照片"
        )
        let output = StyleCriticDimension.allCases.map { dimension in
            StyleCriticModelAssessment(
                dimension: dimension, visualScore: 84, confidence: 0.82,
                summary: "\(dimension.rawValue) 的视觉表现评价。",
                evidenceIDs: ["look-photo-1", "garment-top", "garment-bottom"],
                recommendation: "保留现有搭配方向，检查细节完成度。"
            )
        }
        let assessor = FixedStyleCriticAssessor(output: output)
        let report = await StyleCritic(assessor: assessor).evaluate(
            candidate: candidate, garments: garments, ruleEvaluation: evaluation,
            visualReferences: [visual]
        )

        #expect(report.dimensions.count == 5)
        #expect(report.dimensions.allSatisfy { $0.visualScore == 84 })
        #expect(report.dimensions.allSatisfy { $0.difference == 84 - ($0.ruleScore ?? 84) })
        #expect(report.dimensions.allSatisfy { $0.evidenceIDs.contains("look-photo-1") })
        #expect(report.dimensions.first { $0.dimension == .proportion }?.garmentIDs == ["bottom", "top"])
        #expect(report.hasHardViolation == evaluation.hasHardViolation)
        #expect(report.isEligible == evaluation.isEligible)

        let received = await assessor.receivedRequest
        #expect(received?.ruleEvaluation == evaluation)
        #expect(received?.garments == garments)
        #expect(received?.evidence.contains { $0.id == "stylebook-silhouette-short-top-high-rise" } == true)
    }

    @Test func missingVisualReferenceReturnsNeutralScoresWithoutCallingAI() async throws {
        let (candidate, garments, evaluation) = try await fixture()
        let assessor = FixedStyleCriticAssessor(output: [
            StyleCriticModelAssessment(dimension: .color, visualScore: 99, confidence: 1,
                summary: "没有图也声称看到了颜色。", evidenceIDs: [])
        ])
        let report = await StyleCritic(assessor: assessor).evaluate(
            candidate: candidate, garments: garments, ruleEvaluation: evaluation,
            visualReferences: []
        )

        let wasCalled = await assessor.wasCalled()
        #expect(!wasCalled)
        #expect(report.dimensions.allSatisfy { $0.visualScore == nil && $0.difference == nil })
        #expect(report.dimensions.allSatisfy { $0.confidence == 0 })
        #expect(report.findings.first?.contains("未提供真实穿搭视觉资料") == true)
    }

    @Test func unsupportedEvidenceCannotCreateVisualScore() async throws {
        let (candidate, garments, evaluation) = try await fixture()
        let assessor = FixedStyleCriticAssessor(output: [
            StyleCriticModelAssessment(dimension: .color, visualScore: 100, confidence: 1,
                summary: "凭空给分。", evidenceIDs: ["invented-photo", "invented-garment"])
        ])
        let report = await StyleCritic(assessor: assessor).evaluate(
            candidate: candidate, garments: garments, ruleEvaluation: evaluation,
            visualReferences: [StyleCriticVisualReference(
                id: "real-photo", garmentIDs: ["top", "bottom"], payloadReference: "photo-ref"
            )]
        )

        let color = report.dimensions.first { $0.dimension == .color }
        #expect(color?.visualScore == nil)
        #expect(color?.evidenceIDs.isEmpty == true)
        #expect(color?.garmentIDs.isEmpty == true)
        #expect(report.findings.first?.contains("未能提供有效") == true)
    }

    @Test func visualEvidenceMustBeAttachedToTheAssessmentAndHardBoundaryIsImmutable() async throws {
        let (candidate, garments, evaluation) = try await fixture()
        let blockedEvaluation = StylingEvaluation(
            candidateID: evaluation.candidateID,
            findings: [StylingConstraintFinding(
                id: "hard-never", severity: .hard, code: "style_dna_never",
                message: "用户明确边界", affectedGarmentIDs: ["top"],
                canBeResolvedByTransformation: false
            )],
            dimensionScores: evaluation.dimensionScores,
            weightedScore: 0, confidence: evaluation.confidence,
            revisionSuggestions: []
        )
        let assessor = FixedStyleCriticAssessor(output: [
            StyleCriticModelAssessment(dimension: .color, visualScore: 98, confidence: 0.9,
                summary: "颜色协调。", evidenceIDs: ["photo"])
        ])
        let report = await StyleCritic(assessor: assessor).evaluate(
            candidate: candidate, garments: garments, ruleEvaluation: blockedEvaluation,
            visualReferences: [StyleCriticVisualReference(
                id: "photo", garmentIDs: ["top", "bottom"], payloadReference: "photo-ref"
            )]
        )

        #expect(report.hasHardViolation)
        #expect(!report.isEligible)
        #expect(report.dimensions.first { $0.dimension == .color }?.visualScore == 98)
    }

    @Test func providerFailureFallsBackToNeutralWithoutChangingRuleScores() async throws {
        let (candidate, garments, evaluation) = try await fixture()
        let assessor = ThrowingStyleCriticAssessor()
        let report = await StyleCritic(assessor: assessor).evaluate(
            candidate: candidate, garments: garments, ruleEvaluation: evaluation,
            visualReferences: [StyleCriticVisualReference(
                id: "photo", garmentIDs: ["top", "bottom"], payloadReference: "photo-ref"
            )]
        )

        #expect(report.providerUnavailable)
        #expect(report.dimensions.allSatisfy { $0.visualScore == nil })
        #expect(report.dimensions.first { $0.dimension == .color }?.ruleScore ==
            evaluation.dimensionScores.first { $0.dimension == .visualHarmony }?.score)
        #expect(report.isEligible == evaluation.isEligible)
    }
}

private struct ThrowingStyleCriticAssessor: StyleCriticAssessing {
    func assess(_ request: StyleCriticRequest) async throws -> [StyleCriticModelAssessment] {
        throw StyleCriticTestError.unavailable
    }
}

private enum StyleCriticTestError: Error {
    case unavailable
}
