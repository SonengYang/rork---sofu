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
        let match = StylingKnowledgeMatchEvidence(id: StylingKnowledgeEvidenceBuilder.stableEvidenceID(library: .technique, knowledgeID: "tech-42", dataVersion: "2026.12"), reference: reference,
            dimension: .visualHarmony, confidence: 0.85, observedFacts: ["top-1:role=top"],
            explanation: "该技巧适用于这件上衣")
        var report = evaluation(scores: [StylingDimensionScore(dimension: .visualHarmony, score: 84, confidence: 0.9)])
        report.knowledgeEvidence = [match]
        let reasons = StylingRecommendationReasonGenerator.generate(candidate: candidate(), evaluation: report,
            request: StylingRequest())
        let reason = reasons.first { $0.sourceEvidenceIDs?.contains(StylingKnowledgeEvidenceBuilder.stableEvidenceID(library: .technique, knowledgeID: "tech-42", dataVersion: "2026.12")) == true }
        #expect(reason != nil)
    }
}


extension StylingRecommendationReasonTests {
    @Test func recommendationReasonsRejectNonFiniteSourceEvidenceConfidence() {
        let visual = StylingDimensionScore(dimension: .visualHarmony, score: 82, confidence: 0.9, explanation: "视觉评价")
        let personal = StylingDimensionScore(dimension: .personalStyle, score: 84, confidence: 0.9, explanation: "个人评价")
        let proportion = StylingDimensionScore(dimension: .proportion, score: 80, confidence: 0.9, explanation: "比例评价")

        let badBook = StylingStyleBookEvidence(id: "bad-book", domain: "color", dimension: .visualHarmony,
            score: 88, confidence: .nan, garmentIDs: ["top-1"], observedFacts: ["top-1:white"], guidance: "配色清晰")
        let goodBook = StylingStyleBookEvidence(id: "good-book", domain: "color", dimension: .visualHarmony,
            score: 88, confidence: 0.8, garmentIDs: ["top-1"], observedFacts: ["top-1:white"], guidance: "配色清晰")
        let badAnchor = StylingAnchorEvidence(anchorID: "bad-anchor", dimension: .visualHarmony,
            parameterKey: "palette", expectedValue: "light", observedValues: ["top-1:white"], score: 90,
            confidence: .infinity, explanation: "色彩匹配")
        let goodAnchor = StylingAnchorEvidence(anchorID: "good-anchor", dimension: .visualHarmony,
            parameterKey: "palette", expectedValue: "light", observedValues: ["top-1:white"], score: 90,
            confidence: 0.8, explanation: "色彩匹配")
        let badProfile = StylingProfileEvidence(id: "bad-profile", domain: "history", scoreDelta: 2,
            confidence: -.infinity, matchedFacts: ["极简"], explanation: "档案匹配")
        let goodProfile = StylingProfileEvidence(id: "good-profile", domain: "history", scoreDelta: 2,
            confidence: 0.8, matchedFacts: ["极简"], explanation: "档案匹配")
        let badFit = StylingPersonalFitEvidence(id: "bad-fit", domain: "proportion", confidence: .nan,
            garmentIDs: ["top-1"], bodyFacts: ["torsoToLegs=0.7"], garmentFacts: ["top:length=short"],
            preferenceFacts: [], suggestion: "短上衣形成腰线")
        let goodFit = StylingPersonalFitEvidence(id: "good-fit", domain: "proportion", confidence: 0.8,
            garmentIDs: ["top-1"], bodyFacts: ["torsoToLegs=0.7"], garmentFacts: ["top:length=short"],
            preferenceFacts: [], suggestion: "短上衣形成腰线")
        let badFeedback = StylingFeedbackEvaluationEvidence(id: "bad-feedback", feedbackIDs: ["bad-event"],
            target: StylingFeedbackTarget(level: .style, identifier: "极简"), dimension: .personalStyle,
            scene: "通勤", occurredAt: Date(), confidence: .infinity, scoreDelta: 0.6, explanation: "反馈")
        let goodFeedback = StylingFeedbackEvaluationEvidence(id: "good-feedback", feedbackIDs: ["good-event"],
            target: StylingFeedbackTarget(level: .style, identifier: "极简"), dimension: .personalStyle,
            scene: "通勤", occurredAt: Date(), confidence: 0.8, scoreDelta: 0.6, explanation: "反馈")

        func generate(book: [StylingStyleBookEvidence]? = nil, anchors: [StylingAnchorEvidence]? = nil,
                      profile: [StylingProfileEvidence]? = nil, fit: [StylingPersonalFitEvidence]? = nil,
                      feedback: [StylingFeedbackEvaluationEvidence]? = nil,
                      scores: [StylingDimensionScore]) -> [StylingReasonEvidence] {
            StylingRecommendationReasonGenerator.generate(candidate: candidate(),
                evaluation: evaluation(styleBook: book, anchors: anchors, profile: profile, fit: fit,
                                       feedback: feedback, scores: scores), request: StylingRequest())
        }

        let badBookReasons = generate(book: [badBook], feedback: [goodFeedback], scores: [visual, personal])
        #expect(!badBookReasons.contains { $0.sourceEvidenceIDs?.contains("stylebook:bad-book") == true })
        #expect(badBookReasons.contains { $0.sourceEvidenceIDs == ["feedback:good-event"] })
        #expect(generate(book: [goodBook], scores: [visual]).contains { $0.sourceEvidenceIDs == ["stylebook:good-book"] })
        #expect(!generate(anchors: [badAnchor], scores: [visual]).contains { $0.reasonKind == .styleAnchorMatch })
        #expect(generate(anchors: [goodAnchor], scores: [visual]).contains { $0.sourceEvidenceIDs == ["anchor:good-anchor:palette"] })
        #expect(!generate(profile: [badProfile], scores: [personal]).contains { $0.reasonKind == .personalProfileMatch })
        #expect(generate(profile: [goodProfile], scores: [personal]).contains { $0.sourceEvidenceIDs == ["style-profile:good-profile"] })
        #expect(!generate(fit: [badFit], scores: [proportion]).contains { $0.reasonKind == .personalFit })
        #expect(generate(fit: [goodFit], scores: [proportion]).contains { $0.sourceEvidenceIDs == ["personal-fit:good-fit"] })
        #expect(!generate(feedback: [badFeedback], scores: [personal]).contains { $0.reasonKind == .feedbackPreference })
        #expect(generate(feedback: [goodFeedback], scores: [personal]).contains { $0.sourceEvidenceIDs == ["feedback:good-event"] })
    }

    @Test func recommendationReasonsRejectNonFiniteEvidenceScoresAndDeltas() {
        let visual = StylingDimensionScore(dimension: .visualHarmony, score: 82, confidence: 0.9, explanation: "视觉评价")
        let personal = StylingDimensionScore(dimension: .personalStyle, score: 84, confidence: 0.9, explanation: "个人评价")
        for value in [Double.infinity, Double.nan] {
            let book = StylingStyleBookEvidence(id: "bad-book", domain: "color", dimension: .visualHarmony,
                score: value, confidence: 0.8, garmentIDs: ["top-1"], observedFacts: ["top-1:white"], guidance: "配色清晰")
            #expect(!StylingRecommendationReasonGenerator.generate(candidate: candidate(),
                evaluation: evaluation(styleBook: [book], scores: [visual]), request: StylingRequest())
                .contains { $0.reasonKind == .styleKnowledgeMatch })
            let anchor = StylingAnchorEvidence(anchorID: "bad-anchor", dimension: .visualHarmony,
                parameterKey: "palette", expectedValue: "light", observedValues: ["top-1:white"],
                score: value, confidence: 0.8, explanation: "色彩匹配")
            #expect(!StylingRecommendationReasonGenerator.generate(candidate: candidate(),
                evaluation: evaluation(anchors: [anchor], scores: [visual]), request: StylingRequest())
                .contains { $0.reasonKind == .styleAnchorMatch })
            let profile = StylingProfileEvidence(id: "bad-profile", domain: "history", scoreDelta: value,
                confidence: 0.8, matchedFacts: ["极简"], explanation: "档案匹配")
            #expect(!StylingRecommendationReasonGenerator.generate(candidate: candidate(),
                evaluation: evaluation(profile: [profile], scores: [personal]), request: StylingRequest())
                .contains { $0.reasonKind == .personalProfileMatch })
        }

        let goodBook = StylingStyleBookEvidence(id: "good-book-score", domain: "color", dimension: .visualHarmony,
            score: 88, confidence: 0.8, garmentIDs: ["top-1"], observedFacts: ["top-1:white"], guidance: "配色清晰")
        let goodAnchor = StylingAnchorEvidence(anchorID: "good-anchor-score", dimension: .visualHarmony,
            parameterKey: "palette", expectedValue: "light", observedValues: ["top-1:white"],
            score: 90, confidence: 0.8, explanation: "色彩匹配")
        let goodProfile = StylingProfileEvidence(id: "good-profile-delta", domain: "history", scoreDelta: 2,
            confidence: 0.8, matchedFacts: ["极简"], explanation: "档案匹配")
        #expect(StylingRecommendationReasonGenerator.generate(candidate: candidate(),
            evaluation: evaluation(styleBook: [goodBook], scores: [visual]), request: StylingRequest())
            .contains { $0.sourceEvidenceIDs == ["stylebook:good-book-score"] })
        #expect(StylingRecommendationReasonGenerator.generate(candidate: candidate(),
            evaluation: evaluation(anchors: [goodAnchor], scores: [visual]), request: StylingRequest())
            .contains { $0.sourceEvidenceIDs == ["anchor:good-anchor-score:palette"] })
        #expect(StylingRecommendationReasonGenerator.generate(candidate: candidate(),
            evaluation: evaluation(profile: [goodProfile], scores: [personal]), request: StylingRequest())
            .contains { $0.sourceEvidenceIDs == ["style-profile:good-profile-delta"] })

        for value in [Double.infinity, -Double.infinity, Double.nan] {
            let feedback = StylingFeedbackEvaluationEvidence(id: "bad-feedback", feedbackIDs: ["bad-event"],
                target: StylingFeedbackTarget(level: .style, identifier: "极简"), dimension: .personalStyle,
                scene: "通勤", occurredAt: Date(), confidence: 0.8, scoreDelta: value, explanation: "反馈")
            #expect(!StylingRecommendationReasonGenerator.generate(candidate: candidate(),
                evaluation: evaluation(feedback: [feedback], scores: [personal]), request: StylingRequest())
                .contains { $0.reasonKind == .feedbackPreference })
        }
        for (delta, expected) in [(0.6, "正向倾向"), (-0.6, "负向倾向")] {
            let feedback = StylingFeedbackEvaluationEvidence(id: "good-feedback", feedbackIDs: ["good-event"],
                target: StylingFeedbackTarget(level: .style, identifier: "极简"), dimension: .personalStyle,
                scene: "通勤", occurredAt: Date(), confidence: 0.8, scoreDelta: delta, explanation: "反馈")
            let reasons = StylingRecommendationReasonGenerator.generate(candidate: candidate(),
                evaluation: evaluation(feedback: [feedback], scores: [personal]), request: StylingRequest())
            #expect(reasons.first { $0.reasonKind == .feedbackPreference }?.detail?.contains(expected) == true)
        }
    }
}


extension StylingRecommendationReasonTests {
    @Test func recommendationReasonsRejectForeignOrEmptyGarmentEvidenceReferences() {
        let visual = StylingDimensionScore(
            dimension: .visualHarmony, score: 88, confidence: 0.8, explanation: "视觉评价"
        )
        let proportion = StylingDimensionScore(
            dimension: .proportion, score: 82, confidence: 0.8, explanation: "比例评价"
        )

        let foreignBook = StylingStyleBookEvidence(
            id: "foreign-book", domain: "color", dimension: .visualHarmony, score: 88,
            confidence: 0.8, garmentIDs: ["foreign-item"], observedFacts: ["foreign-item:white"],
            guidance: "配色清晰"
        )
        let emptyBook = StylingStyleBookEvidence(
            id: "empty-book", domain: "color", dimension: .visualHarmony, score: 88,
            confidence: 0.8, garmentIDs: [], observedFacts: ["top-1:white"], guidance: "配色清晰"
        )
        let foreignFit = StylingPersonalFitEvidence(
            id: "foreign-fit", domain: "proportion", confidence: 0.8, garmentIDs: ["foreign-item"],
            bodyFacts: ["torsoToLegs=0.74"], garmentFacts: ["top:length=short"],
            preferenceFacts: [], suggestion: "比例建议"
        )
        let emptyFit = StylingPersonalFitEvidence(
            id: "empty-fit", domain: "proportion", confidence: 0.8, garmentIDs: [],
            bodyFacts: ["torsoToLegs=0.74"], garmentFacts: ["top:length=short"],
            preferenceFacts: [], suggestion: "比例建议"
        )
        let validBook = StylingStyleBookEvidence(
            id: "valid-book", domain: "color", dimension: .visualHarmony, score: 88,
            confidence: 0.8, garmentIDs: ["top-1"], observedFacts: ["top-1:white"],
            guidance: "配色清晰"
        )
        let validFit = StylingPersonalFitEvidence(
            id: "valid-fit", domain: "proportion", confidence: 0.8, garmentIDs: ["bottom-1"],
            bodyFacts: ["torsoToLegs=0.74"], garmentFacts: ["bottom:waistRise=high"],
            preferenceFacts: [], suggestion: "比例建议"
        )
        let feedback = StylingFeedbackEvaluationEvidence(
            id: "still-valid-feedback", feedbackIDs: ["event-valid"],
            target: StylingFeedbackTarget(level: .style, identifier: "极简"),
            dimension: .personalStyle, scene: "通勤", occurredAt: Date(),
            confidence: 0.8, scoreDelta: 0.6, explanation: "反馈"
        )

        func reasons(book: [StylingStyleBookEvidence], fit: [StylingPersonalFitEvidence]) -> [StylingReasonEvidence] {
            StylingRecommendationReasonGenerator.generate(
                candidate: candidate(),
                evaluation: evaluation(
                    styleBook: book, fit: fit, feedback: [feedback],
                    scores: [visual, proportion,
                        StylingDimensionScore(dimension: .personalStyle, score: 84, confidence: 0.8, explanation: "个人评价")]
                ),
                request: StylingRequest()
            )
        }

        let rejected = reasons(book: [foreignBook, emptyBook], fit: [foreignFit, emptyFit])
        #expect(!rejected.contains { $0.sourceEvidenceIDs?.contains("stylebook:foreign-book") == true })
        #expect(!rejected.contains { $0.sourceEvidenceIDs?.contains("stylebook:empty-book") == true })
        #expect(!rejected.contains { $0.sourceEvidenceIDs?.contains("personal-fit:foreign-fit") == true })
        #expect(!rejected.contains { $0.sourceEvidenceIDs?.contains("personal-fit:empty-fit") == true })
        #expect(rejected.contains { $0.sourceEvidenceIDs == ["feedback:event-valid"] })

        let accepted = reasons(book: [validBook], fit: [validFit])
        #expect(accepted.contains { $0.sourceEvidenceIDs == ["stylebook:valid-book"] })
        #expect(accepted.contains { $0.sourceEvidenceIDs == ["personal-fit:valid-fit"] })
        #expect(accepted.contains { $0.reasonKind == .ruleEvaluation })
    }
}


extension StylingRecommendationReasonTests {
    @Test func recommendationReasonsRejectOutOfRangeMutatedDimensionScoresAndConfidence() {
        func reasons(score: Double, confidence: Double) -> [StylingReasonEvidence] {
            var dimension = StylingDimensionScore(
                dimension: .visualHarmony, score: 80, confidence: 0.8, explanation: "视觉评价"
            )
            dimension.score = score
            dimension.confidence = confidence
            return StylingRecommendationReasonGenerator.generate(
                candidate: candidate(),
                evaluation: evaluation(scores: [dimension]),
                request: StylingRequest()
            )
        }

        #expect(reasons(score: 80, confidence: 1.01).isEmpty)
        #expect(reasons(score: 80, confidence: -0.01).isEmpty)
        #expect(reasons(score: 100.01, confidence: 0.8).isEmpty)
        #expect(reasons(score: -0.01, confidence: 0.8).isEmpty)

        #expect(reasons(score: 0, confidence: 0.5).contains { $0.reasonKind == .ruleEvaluation })
        #expect(reasons(score: 100, confidence: 1).contains { $0.reasonKind == .ruleEvaluation })
    }
}

extension StylingRecommendationReasonTests {
    @Test func recommendationReasonsRejectOutOfRangeSourceConfidenceAndScores() {
        let visual = StylingDimensionScore(dimension: .visualHarmony, score: 82, confidence: 0.9, explanation: "视觉评价")
        let personal = StylingDimensionScore(dimension: .personalStyle, score: 84, confidence: 0.9, explanation: "个人评价")
        let proportion = StylingDimensionScore(dimension: .proportion, score: 80, confidence: 0.9, explanation: "比例评价")
        func containsReason(_ report: StylingEvaluation, _ kind: StylingReasonKind) -> Bool {
            StylingRecommendationReasonGenerator.generate(candidate: candidate(), evaluation: report, request: StylingRequest()).contains { $0.reasonKind == kind }
        }
        let reference = KnowledgeEvidenceReference(knowledgeID: "range-technique", library: .technique, dataVersion: "1.0", relatedGarmentIDs: ["top-1"])
        var knowledgeBad = evaluation(scores: [visual])
        var mutatedKnowledgeEvidence = StylingKnowledgeMatchEvidence(
            id: "knowledge-range", reference: reference, dimension: .visualHarmony,
            confidence: 1, observedFacts: ["top-1:white"], explanation: "知识匹配"
        )
        mutatedKnowledgeEvidence.confidence = 1.01
        knowledgeBad.knowledgeEvidence = [mutatedKnowledgeEvidence]
        #expect(!containsReason(knowledgeBad, .styleKnowledgeMatch))
        var knowledgeGood = knowledgeBad
        knowledgeGood.knowledgeEvidence = [StylingKnowledgeMatchEvidence(id: "knowledge-range-good", reference: reference, dimension: .visualHarmony, confidence: 1, observedFacts: ["top-1:white"], explanation: "知识匹配")]
        #expect(containsReason(knowledgeGood, .styleKnowledgeMatch))

        let book = StylingStyleBookEvidence(id: "book-range", domain: "color", dimension: .visualHarmony, score: 88, confidence: 1.01, garmentIDs: ["top-1"], observedFacts: ["top-1:white"], guidance: "配色清晰")
        #expect(!containsReason(evaluation(styleBook: [book], scores: [visual]), .styleKnowledgeMatch))
        let bookBoundary = StylingStyleBookEvidence(id: "book-range-boundary", domain: "color", dimension: .visualHarmony, score: 100, confidence: 1, garmentIDs: ["top-1"], observedFacts: ["top-1:white"], guidance: "配色清晰")
        #expect(containsReason(evaluation(styleBook: [bookBoundary], scores: [visual]), .styleKnowledgeMatch))
        let bookOverScore = StylingStyleBookEvidence(id: "book-over-score", domain: "color", dimension: .visualHarmony, score: 100.01, confidence: 1, garmentIDs: ["top-1"], observedFacts: ["top-1:white"], guidance: "配色清晰")
        #expect(!containsReason(evaluation(styleBook: [bookOverScore], scores: [visual]), .styleKnowledgeMatch))

        let anchor = StylingAnchorEvidence(anchorID: "anchor-range", dimension: .visualHarmony, parameterKey: "palette", expectedValue: "light", observedValues: ["top-1:white"], score: 90, confidence: 1.01, explanation: "锚点匹配")
        #expect(!containsReason(evaluation(anchors: [anchor], scores: [visual]), .styleAnchorMatch))
        let anchorBoundary = StylingAnchorEvidence(anchorID: "anchor-range-boundary", dimension: .visualHarmony, parameterKey: "palette", expectedValue: "light", observedValues: ["top-1:white"], score: 100, confidence: 1, explanation: "锚点匹配")
        #expect(containsReason(evaluation(anchors: [anchorBoundary], scores: [visual]), .styleAnchorMatch))
        let anchorOverScore = StylingAnchorEvidence(anchorID: "anchor-over-score", dimension: .visualHarmony, parameterKey: "palette", expectedValue: "light", observedValues: ["top-1:white"], score: 100.01, confidence: 1, explanation: "锚点匹配")
        #expect(!containsReason(evaluation(anchors: [anchorOverScore], scores: [visual]), .styleAnchorMatch))

        let profile = StylingProfileEvidence(id: "profile-range", domain: "history", scoreDelta: 2, confidence: 1.01, matchedFacts: ["极简"], explanation: "档案匹配")
        #expect(!containsReason(evaluation(profile: [profile], scores: [personal]), .personalProfileMatch))
        let profileBoundary = StylingProfileEvidence(id: "profile-range-boundary", domain: "history", scoreDelta: 2, confidence: 1, matchedFacts: ["极简"], explanation: "档案匹配")
        #expect(containsReason(evaluation(profile: [profileBoundary], scores: [personal]), .personalProfileMatch))

        let fit = StylingPersonalFitEvidence(id: "fit-range", domain: "proportion", confidence: 1.01, garmentIDs: ["top-1"], bodyFacts: ["torsoToLegs=0.7"], garmentFacts: ["top:length=short"], preferenceFacts: [], suggestion: "短上衣形成腰线")
        #expect(!containsReason(evaluation(fit: [fit], scores: [proportion]), .personalFit))
        let fitBoundary = StylingPersonalFitEvidence(id: "fit-range-boundary", domain: "proportion", confidence: 1, garmentIDs: ["top-1"], bodyFacts: ["torsoToLegs=0.7"], garmentFacts: ["top:length=short"], preferenceFacts: [], suggestion: "短上衣形成腰线")
        #expect(containsReason(evaluation(fit: [fitBoundary], scores: [proportion]), .personalFit))

        let feedback = StylingFeedbackEvaluationEvidence(id: "feedback-range", feedbackIDs: ["event-range"], target: StylingFeedbackTarget(level: .style, identifier: "极简"), dimension: .personalStyle, scene: "通勤", occurredAt: Date(), confidence: 1.01, scoreDelta: 0.6, explanation: "反馈")
        #expect(!containsReason(evaluation(feedback: [feedback], scores: [personal]), .feedbackPreference))
        let feedbackBoundary = StylingFeedbackEvaluationEvidence(id: "feedback-range-boundary", feedbackIDs: ["event-range-boundary"], target: StylingFeedbackTarget(level: .style, identifier: "极简"), dimension: .personalStyle, scene: "通勤", occurredAt: Date(), confidence: 1, scoreDelta: 0.6, explanation: "反馈")
        #expect(containsReason(evaluation(feedback: [feedbackBoundary], scores: [personal]), .feedbackPreference))
    }

    @Test func recommendationReasonsRejectMutatedOutOfRangeFeedbackScoreDelta() {
        let personal = StylingDimensionScore(
            dimension: .personalStyle, score: 84, confidence: 0.9, explanation: "个人评价"
        )

        func feedbackReason(for delta: Double) -> StylingReasonEvidence? {
            var item = StylingFeedbackEvaluationEvidence(
                id: "feedback-mutated-range",
                feedbackIDs: ["feedback-mutated-range"],
                target: StylingFeedbackTarget(level: .style, identifier: "极简"),
                dimension: .personalStyle,
                scene: "通勤",
                occurredAt: Date(),
                confidence: 0.8,
                scoreDelta: 0.6,
                explanation: "反馈"
            )
            item.scoreDelta = delta
            let reasons = StylingRecommendationReasonGenerator.generate(
                candidate: candidate(),
                evaluation: evaluation(feedback: [item], scores: [personal]),
                request: StylingRequest()
            )
            return reasons.first { $0.reasonKind == .feedbackPreference }
        }

        for (delta, direction) in [(1.5, "正向"), (-1.5, "负向")] {
            let reason = feedbackReason(for: delta)
            #expect(reason != nil)
            #expect(reason?.detail?.contains("呈\(direction)倾向") == true)
            #expect(reason?.sourceLabel == "用户反馈（独立偏好证据）")
            #expect(reason?.sourceEvidenceIDs == ["feedback:feedback-mutated-range"])
            #expect(reason?.detail == "与本套相关的用户反馈在「\(StylingScoreDimension.personalStyle.rawValue)」维度呈\(direction)倾向；这是独立软偏好信号，不是硬性要求，也不代表仅凭行为次数认定喜好。")
        }

        for delta in [1.5001, -1.5001, 100, -100, .nan, .infinity, -.infinity] {
            #expect(feedbackReason(for: delta) == nil)
        }
    }
}


extension StylingRecommendationReasonTests {
    @Test func diversityTradeoffReasonsRequireMatchingCandidateAndFinitePositiveAmounts() {
        let look = candidate()
        let diversity = StylingDimensionScore(
            dimension: .diversity, score: 75, confidence: 0.8, explanation: "多样性维度评价"
        )
        func reasons(_ adjustments: [StylingRankingAdjustment]) -> [StylingReasonEvidence] {
            StylingRecommendationReasonGenerator.generate(
                candidate: look,
                evaluation: evaluation(scores: [diversity]),
                rankingAdjustments: adjustments,
                request: StylingRequest()
            ).filter { $0.reasonKind == .diversityTradeoff }
        }
        func adjustment(
            candidateID: String = "reason-look",
            amount: Double,
            kind: StylingRankingAdjustment.Kind = .diversity,
            reason: String
        ) -> StylingRankingAdjustment {
            StylingRankingAdjustment(candidateID: candidateID, kind: kind, amount: amount, reason: reason)
        }

        let validA = adjustment(amount: 1, reason: "有效调整A")
        let validB = adjustment(amount: 2, reason: "有效调整B")
        let inputs = [
            validA,
            validB,
            adjustment(candidateID: "another-look", amount: 3, reason: "跨候选"),
            adjustment(amount: 0, reason: "零"),
            adjustment(amount: -1, reason: "负数"),
            adjustment(amount: .infinity, reason: "正无穷"),
            adjustment(amount: -.infinity, reason: "负无穷"),
            adjustment(amount: .nan, reason: "非数字"),
            adjustment(amount: 4, kind: .feedbackPreference, reason: "反馈类别")
        ]
        let forward = reasons(inputs)
        let reverse = reasons(Array(inputs.reversed()))
        #expect(forward.count == 2)
        #expect(Set(forward.compactMap { $0.detail }) == Set([
            "多样性排序取舍：有效调整A", "多样性排序取舍：有效调整B"
        ]))
        #expect(reverse.count == forward.count)
        #expect(Set(reverse.compactMap { $0.detail }) == Set(forward.compactMap { $0.detail }))
        #expect(forward.allSatisfy { $0.sourceEvidenceIDs?.allSatisfy { $0.contains("reason-look") } == true })
    }
}
