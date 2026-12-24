import Foundation
import Testing
@testable import StylingCore

struct StylingRecommendationReasonTests {
    private func candidate() -> StylingCandidate {
        StylingCandidate(id: "reason-look", garmentIDs: ["top-1", "bottom-1"], styleDirection: "极简")
    }

    private func evaluation(
        styleBook: [StylingStyleBookEvidence]? = nil,
        anchors: [StylingAnchorEvidence]? = nil,
        profile: [StylingProfileEvidence]? = nil,
        fit: [StylingPersonalFitEvidence]? = nil,
        feedback: [StylingFeedbackEvaluationEvidence]? = nil,
        scores: [StylingDimensionScore] = []
    ) -> StylingEvaluation {
        StylingEvaluation(candidateID: "reason-look", findings: [], dimensionScores: scores,
            weightedScore: 80, confidence: 0.8, revisionSuggestions: [],
            anchorEvidence: anchors, styleBookEvidence: styleBook,
            styleProfileEvidence: profile, personalFitEvidence: fit, feedbackEvidence: feedback)
    }

    @Test func evidenceBackedReasonsKeepIndependentCategoriesAndSourceIDs() {
        let look = candidate()
        let report = evaluation(
            styleBook: [StylingStyleBookEvidence(id: "book-color-1", domain: "color",
                dimension: .visualHarmony, score: 88, confidence: 0.82,
                garmentIDs: ["top-1", "bottom-1"], observedFacts: ["top-1:white", "bottom-1:black"],
                guidance: "黑白明度对比清晰")],
            anchors: [StylingAnchorEvidence(anchorID: "anchor-minimal", dimension: .visualHarmony,
                parameterKey: "palette", expectedValue: "monochrome",
                observedValues: ["top-1:white", "bottom-1:black"], score: 90,
                confidence: 0.85, explanation: "色彩策略匹配")],
            profile: [StylingProfileEvidence(id: "profile-track", domain: "history",
                scoreDelta: 2, confidence: 0.75, matchedFacts: ["极简"],
                explanation: "个人风格档案中的极简方向与当前造型相符")],
            fit: [StylingPersonalFitEvidence(id: "fit-short-high", domain: "proportion",
                confidence: 0.8, garmentIDs: ["top-1", "bottom-1"],
                bodyFacts: ["torsoToLegs=0.74"], garmentFacts: ["top:length=short", "bottom:waistRise=high"],
                preferenceFacts: [], suggestion: "短上衣与高腰裤形成较高的视觉腰线")],
            feedback: [StylingFeedbackEvaluationEvidence(id: "feedback-evidence-17",
                feedbackIDs: ["feedback-17"], target: StylingFeedbackTarget(level: .style, identifier: "极简"),
                dimension: .personalStyle, scene: "通勤", occurredAt: Date(),
                confidence: 0.8, scoreDelta: 0.6, explanation: "独立反馈信号")],
             scores: [
                StylingDimensionScore(dimension: .visualHarmony, score: 82, confidence: 0.8, explanation: "配色评价达到较高水平"),
                StylingDimensionScore(dimension: .personalStyle, score: 84, confidence: 0.8, explanation: "风格维度评价"),
                StylingDimensionScore(dimension: .proportion, score: 80, confidence: 0.8, explanation: "比例维度评价"),
                StylingDimensionScore(dimension: .occasionFit, score: 86, confidence: 0.8, explanation: "场景维度评价"),
                StylingDimensionScore(dimension: .practicality, score: 78, confidence: 0.8, explanation: "实用性维度评价"),
                StylingDimensionScore(dimension: .diversity, score: 75, confidence: 0.8, explanation: "多样性维度评价")
            ]
        )
        let request = StylingRequest(sceneEnvironment: StylingSceneEnvironment(
            occasion: StylingOccasionContext(name: "通勤", category: .commute,
                evidence: StylingSceneFieldEvidence(source: .userSelected, confidence: 1))))
        let adjustments = [StylingRankingAdjustment(candidateID: look.id, kind: .diversity,
            amount: 2, reason: "与已选搭配的造型特征相似度较低。", comparedCandidateID: "look-previous")]
        let reasons = StylingRecommendationReasonGenerator.generate(candidate: look,
            evaluation: report, rankingAdjustments: adjustments, request: request)
        let kinds = Set(reasons.compactMap(\.reasonKind))
        #expect(kinds.contains(.hardConstraintPass))
        #expect(kinds.contains(.ruleEvaluation))
        #expect(kinds.contains(.styleKnowledgeMatch))
        #expect(kinds.contains(.styleAnchorMatch))
        #expect(kinds.contains(.personalProfileMatch))
        #expect(kinds.contains(.personalFit))
        #expect(kinds.contains(.sceneFit))
        #expect(kinds.contains(.feedbackPreference))
        #expect(kinds.contains(.diversityTradeoff))
        #expect(reasons.first { $0.reasonKind == .styleKnowledgeMatch }?.sourceEvidenceIDs == ["stylebook:book-color-1"])
        #expect(reasons.first { $0.reasonKind == .styleKnowledgeMatch }?.detail?.contains("黑白明度对比清晰") == true)
        #expect(reasons.first { $0.reasonKind == .feedbackPreference }?.sourceLabel == "用户反馈（独立偏好证据）")
        #expect(reasons.first { $0.reasonKind == .feedbackPreference }?.sourceEvidenceIDs == ["feedback:feedback-17"])
        #expect(reasons.first { $0.reasonKind == .diversityTradeoff }?.sourceEvidenceIDs?.first?.contains("look-previous") == true)
    }

    @Test func missingEvidenceDoesNotInventPositiveReasons() {
        let reasons = StylingRecommendationReasonGenerator.generate(candidate: candidate(),
            evaluation: evaluation(scores: [
                StylingDimensionScore(dimension: .proportion, score: 90, confidence: 0.25, explanation: "未知身材"),
                StylingDimensionScore(dimension: .occasionFit, score: 90, confidence: 0.3, explanation: "未知场景")
            ]), request: StylingRequest())
        #expect(reasons.allSatisfy { $0.reasonKind == .hardConstraintPass })
        #expect(!reasons.contains { $0.reasonKind == .personalFit || $0.reasonKind == .sceneFit || $0.reasonKind == .feedbackPreference })
    }

    @Test func feedbackReasonIsSeparatelyAttributedWithoutUsingEventCountAsPreferenceStrength() {
        let item = StylingFeedbackEvaluationEvidence(id: "feedback-evidence",
            feedbackIDs: ["event-a", "event-b", "event-c"],
            target: StylingFeedbackTarget(level: .style, identifier: "极简"),
            dimension: .personalStyle, scene: "通勤", occurredAt: Date(),
            confidence: 0.75, scoreDelta: 0.5, explanation: "反馈学习证据")
        let reasons = StylingRecommendationReasonGenerator.generate(candidate: candidate(),
            evaluation: evaluation(feedback: [item], scores: [
                StylingDimensionScore(dimension: .personalStyle, score: 82, confidence: 0.8, explanation: "个人风格维度评价")
            ]), request: StylingRequest())
        let reason = reasons.first { $0.reasonKind == .feedbackPreference }
        #expect(reason != nil)
        #expect(reason?.sourceLabel == "用户反馈（独立偏好证据）")
        #expect(reason?.sourceEvidenceIDs == ["feedback:event-a", "feedback:event-b", "feedback:event-c"])
        #expect(reason?.detail?.contains("正向倾向") == true)
        #expect(reason?.explanation.contains("3条") == false)
    }

    @Test func conflictingOrWeakFeedbackCannotBecomeAnOverstatedPreferenceClaim() {
        let weak = StylingFeedbackEvaluationEvidence(id: "conflict",
            feedbackIDs: ["like-1", "dislike-1"],
            target: StylingFeedbackTarget(level: .style, identifier: "极简"),
            dimension: .personalStyle, scene: "通勤", occurredAt: Date(),
            confidence: 0.9, scoreDelta: 0.03, explanation: "正负反馈接近抵消")
        let weakReasons = StylingRecommendationReasonGenerator.generate(candidate: candidate(),
            evaluation: evaluation(feedback: [weak], scores: [
                StylingDimensionScore(dimension: .personalStyle, score: 80, confidence: 0.8, explanation: "个人风格维度评价")
            ]), request: StylingRequest())
        #expect(!weakReasons.contains { $0.reasonKind == .feedbackPreference })

        let negative = StylingFeedbackEvaluationEvidence(id: "negative",
            feedbackIDs: ["dislike-2"],
            target: StylingFeedbackTarget(level: .style, identifier: "极简"),
            dimension: .personalStyle, scene: "通勤", occurredAt: Date(),
            confidence: 0.9, scoreDelta: -0.6, explanation: "负向反馈")
        let negativeReasons = StylingRecommendationReasonGenerator.generate(candidate: candidate(),
            evaluation: evaluation(feedback: [negative], scores: [
                StylingDimensionScore(dimension: .personalStyle, score: 80, confidence: 0.8, explanation: "个人风格维度评价")
            ]), request: StylingRequest())
        let reason = negativeReasons.first { $0.reasonKind == .feedbackPreference }
        #expect(reason?.detail?.contains("负向倾向") == true)
        #expect(reason?.detail?.contains("喜欢") == false)
    }

    @Test func hardViolationCannotProduceRecommendationReasons() {
        var report = evaluation()
        report.findings = [StylingConstraintFinding(id: "hard-boundary", severity: .hard,
            code: "explicit_boundary", message: "明确硬约束", affectedGarmentIDs: ["top-1"],
            canBeResolvedByTransformation: false)]
        let reasons = StylingRecommendationReasonGenerator.generate(candidate: candidate(),
            evaluation: report, request: StylingRequest())
        #expect(reasons.isEmpty)
    }
}


extension StylingRecommendationReasonTests {
    @Test func knowledgeReasonRetainsLibraryIDVersionAndGarmentTrace() {
        let reference = KnowledgeEvidenceReference(knowledgeID: "tech-42", library: .technique,
            dataVersion: "2026.12", relatedGarmentIDs: ["top-1"])
        let match = StylingKnowledgeMatchEvidence(id: "technique:tech-42:2026.12", reference: reference,
            dimension: .visualHarmony, confidence: 0.85, observedFacts: ["top-1:role=top"],
            explanation: "该技巧适用于这件上衣")
        var report = evaluation(scores: [StylingDimensionScore(dimension: .visualHarmony, score: 84, confidence: 0.9)])
        report.knowledgeEvidence = [match]
        let reasons = StylingRecommendationReasonGenerator.generate(candidate: candidate(), evaluation: report,
            request: StylingRequest())
        let reason = reasons.first { $0.sourceEvidenceIDs?.contains("knowledge:technique:tech-42:2026.12") == true }
        #expect(reason != nil)
    }
}
