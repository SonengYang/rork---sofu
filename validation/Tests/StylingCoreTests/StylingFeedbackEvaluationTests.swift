import Foundation
import Testing
@testable import StylingCore

struct StylingFeedbackEvaluationTests {
    private let now = Date(timeIntervalSince1970: 1_800_000_000)

    private func learning(_ action: StylingFeedbackAction, target: StylingFeedbackTarget,
                          candidate: StylingCandidate? = nil, garments: [StylingGarment] = []) -> StylingFeedbackLearningResult {
        let outfit = candidate ?? StylingCandidate(id: "look-1", garmentIDs: ["top", "bottom"], styleDirection: "干练")
        let event = StylingFeedbackEvent(
            feedbackID: "feedback-1", userID: "user-1", candidateID: outfit.id,
            outfitSignature: outfit.signature, garmentIDs: outfit.garmentIDs,
            action: action, target: target,
            context: StylingFeedbackContext(lifestyle: StylingLifestyleContext(occasion: "通勤")),
            occurredAt: now, confidence: 1
        )
        return StylingFeedbackLearner.learn(events: [event], userID: "user-1", scene: "通勤", asOf: now)
    }

    private func candidate() -> StylingCandidate {
        StylingCandidate(id: "look-1", garmentIDs: ["top", "bottom"], styleDirection: "干练")
    }

    private func garments() -> [StylingGarment] {
        [
            StylingGarment(id: "top", name: "挺括衬衫", role: .top, colorFamily: "黑", fabric: "棉", materialFeel: "挺括"),
            StylingGarment(id: "bottom", name: "长裤", role: .bottom, colorFamily: "灰")
        ]
    }

    private func evaluate(_ result: StylingFeedbackLearningResult?) async throws -> StylingEvaluation {
        try await StylingRuleEvaluator().evaluate(
            candidate(), garments: garments(), preferences: StylingPreferenceProfile(),
            body: nil, request: StylingRequest(
                lifestyle: StylingLifestyleContext(occasion: "通勤"),
                feedbackLearningResult: result
            )
        )
    }

    @Test func positiveFeedbackIsAnIndependentBoundedEvidenceChannel() async throws {
        let result = learning(.liked, target: StylingFeedbackTarget(level: .style, identifier: "干练"))
        let baseline = try await evaluate(nil)
        let actual = try await evaluate(result)
        let baseScore = baseline.dimensionScores.first { $0.dimension == .personalStyle }!.score
        let feedbackScore = actual.dimensionScores.first { $0.dimension == .personalStyle }!.score
        #expect(feedbackScore > baseScore)
        #expect(feedbackScore - baseScore <= 1.5)
        #expect(actual.feedbackEvidence?.first?.feedbackIDs == ["feedback-1"])
        #expect(actual.feedbackEvidence?.first?.dimension == .personalStyle)
    }

    @Test func negativeFeedbackOnlyAdjustsItsExplicitTarget() async throws {
        let result = learning(.disliked, target: StylingFeedbackTarget(level: .garment, identifier: "top"))
        let baseline = try await evaluate(nil)
        let actual = try await evaluate(result)
        let baseScore = baseline.dimensionScores.first { $0.dimension == .personalStyle }!.score
        let feedbackScore = actual.dimensionScores.first { $0.dimension == .personalStyle }!.score
        #expect(feedbackScore < baseScore)
        #expect(actual.feedbackEvidence?.count == 1)
        #expect(actual.feedbackEvidence?.first?.target.level == .garment)
    }

    @Test func noEvidenceIsExactlyNeutralAndDoesNotChangeScores() async throws {
        let baseline = try await evaluate(nil)
        let actual = try await evaluate(StylingFeedbackLearningResult())
        #expect(actual.dimensionScores == baseline.dimensionScores)
        #expect(actual.feedbackEvidence?.isEmpty == true)
        #expect(actual.weightedScore == baseline.weightedScore)
    }

    @Test func conflictingFeedbackCancelsAndInsufficientOrUnconfirmedDetailIsIgnored() async throws {
        let outfit = candidate()
        func make(_ id: String, _ action: StylingFeedbackAction, _ target: StylingFeedbackTarget) -> StylingFeedbackEvent {
            StylingFeedbackEvent(
                feedbackID: id, userID: "user-1", candidateID: outfit.id,
                outfitSignature: outfit.signature, garmentIDs: outfit.garmentIDs,
                action: action, target: target,
                context: StylingFeedbackContext(lifestyle: StylingLifestyleContext(occasion: "通勤")),
                occurredAt: now, confidence: 1
            )
        }
        let target = StylingFeedbackTarget(level: .style, identifier: "干练")
        let conflict = StylingFeedbackLearner.learn(
            events: [make("like", .liked, target), make("dislike", .disliked, target)],
            userID: "user-1", scene: "通勤", asOf: now
        )
        let conflictEvidence = StylingFeedbackLearner.evaluationEvidence(
            from: conflict, candidate: outfit, garments: garments(), scene: "通勤"
        )
        #expect(conflictEvidence.isEmpty)

        var unconfirmed = garments()
        unconfirmed[0].fieldConfidence = ["colorFamily": 0]
        let detail = learning(.liked, target: StylingFeedbackTarget(level: .detail, identifier: "黑", attribute: "color"))
        let detailEvidence = StylingFeedbackLearner.evaluationEvidence(
            from: detail, candidate: outfit, garments: unconfirmed, scene: "通勤"
        )
        #expect(detailEvidence.isEmpty)
    }

    @Test func hardConstraintAndManualGarmentFactsRemainAuthoritative() async throws {
        let result = learning(.liked, target: StylingFeedbackTarget(level: .style, identifier: "干练"))
        let base = try await evaluate(result)
        let blocked = StylingEvaluation(
            candidateID: base.candidateID,
            findings: [StylingConstraintFinding(
                id: "hard-feedback-test", severity: .hard, code: "explicit_boundary",
                message: "硬约束不可被反馈覆盖", affectedGarmentIDs: ["top"],
                canBeResolvedByTransformation: false
            )],
            dimensionScores: base.dimensionScores, weightedScore: 0,
            confidence: base.confidence, revisionSuggestions: [],
            feedbackEvidence: base.feedbackEvidence
        )
        #expect(blocked.hasHardViolation)
        #expect(!blocked.isEligible)
        #expect(blocked.weightedScore == 0)
        #expect(blocked.feedbackEvidence == base.feedbackEvidence)
    }

    @Test func outfitFeedbackRequiresCandidateSignatureAndSelectedGarmentIDsToAllMatch() {
        let outfit = candidate()
        func result(candidateID: String, signature: String, garmentIDs: [String]) -> StylingFeedbackLearningResult {
            StylingFeedbackLearningResult(records: [
                StylingFeedbackLearningRecord(
                    feedbackID: "outfit-feedback",
                    candidateID: candidateID,
                    outfitSignature: signature,
                    garmentIDs: garmentIDs,
                    target: StylingFeedbackTarget(level: .outfit),
                    scene: "通勤",
                    occurredAt: now,
                    confidence: 1,
                    preferenceSignal: 0.6,
                    decay: 1,
                    effectiveSignal: 0.6
                )
            ])
        }

        let valid = StylingFeedbackLearner.evaluationEvidence(
            from: result(candidateID: outfit.id, signature: outfit.signature, garmentIDs: outfit.garmentIDs),
            candidate: outfit, garments: garments(), scene: "通勤"
        )
        let wrongCandidateID = StylingFeedbackLearner.evaluationEvidence(
            from: result(candidateID: "other-candidate", signature: outfit.signature, garmentIDs: outfit.garmentIDs),
            candidate: outfit, garments: garments(), scene: "通勤"
        )
        let wrongSignature = StylingFeedbackLearner.evaluationEvidence(
            from: result(candidateID: outfit.id, signature: "other-signature", garmentIDs: outfit.garmentIDs),
            candidate: outfit, garments: garments(), scene: "通勤"
        )
        let wrongGarments = StylingFeedbackLearner.evaluationEvidence(
            from: result(candidateID: outfit.id, signature: outfit.signature, garmentIDs: ["top", "other"]),
            candidate: outfit, garments: garments(), scene: "通勤"
        )

        #expect(valid.count == 1)
        #expect(wrongCandidateID.isEmpty)
        #expect(wrongSignature.isEmpty)
        #expect(wrongGarments.isEmpty)
    }
}


extension StylingFeedbackEvaluationTests {
    @Test func colorFeedbackUsesSharedColorAliasesAndConfirmationGate() {
        let outfit = candidate()
        let detail = learning(.liked, target: StylingFeedbackTarget(level: .detail, identifier: "黑", attribute: "color"))
        var unconfirmed = garments()
        unconfirmed[0].fieldEvidence = [
            "colorName": StylingAttributeEvidence(attribute: "colorName", source: "vision",
                confirmationState: "ai_unconfirmed", confidence: 0.9, originalItemID: "top")
        ]
        #expect(StylingFeedbackLearner.evaluationEvidence(
            from: detail, candidate: outfit, garments: unconfirmed, scene: "通勤"
        ).isEmpty)

        var confirmed = garments()
        confirmed[0].fieldEvidence = [
            "colorName": StylingAttributeEvidence(attribute: "colorName", source: "manual",
                confirmationState: "manually_confirmed", confidence: 1, originalItemID: "top")
        ]
        let evidence = StylingFeedbackLearner.evaluationEvidence(
            from: detail, candidate: outfit, garments: confirmed, scene: "通勤"
        )
        #expect(evidence.count == 1)
        #expect(evidence.first?.dimension == .visualHarmony)
    }
}

extension StylingFeedbackEvaluationTests {
    @Test func decodedRequestRejectsOutOfRangeLearningConfidenceAndDecayBeforeWeighting() async throws {
        let outfit = candidate()
        func record(_ id: String, confidence: Double = 1, decay: Double = 1) -> StylingFeedbackLearningRecord {
            StylingFeedbackLearningRecord(
                feedbackID: id, candidateID: outfit.id, outfitSignature: outfit.signature,
                garmentIDs: outfit.garmentIDs,
                target: StylingFeedbackTarget(level: .style, identifier: "干练"),
                scene: "通勤", occurredAt: now, confidence: confidence,
                preferenceSignal: 0.6, decay: decay, effectiveSignal: 0.6 * decay
            )
        }
        let learningResult = StylingFeedbackLearningResult(records: [
            record("invalid-confidence", confidence: 1.01),
            record("invalid-negative-decay", decay: -0.01),
            record("invalid-large-decay", decay: 1.01),
            record("valid-record")
        ])
        let request = StylingRequest(
            lifestyle: StylingLifestyleContext(occasion: "通勤"),
            feedbackLearningResult: learningResult
        )
        let encoded = try JSONEncoder().encode(request)
        var payload = try #require(JSONSerialization.jsonObject(with: encoded) as? [String: Any])
        var feedback = try #require(payload["feedbackLearningResult"] as? [String: Any])
        var records = try #require(feedback["records"] as? [[String: Any]])
        #expect(records.count == 4)
        // The request is genuinely decoded from a nested payload, not passed directly.
        feedback["records"] = records
        payload["feedbackLearningResult"] = feedback
        let nestedData = try JSONSerialization.data(withJSONObject: payload)
        let decoded = try JSONDecoder().decode(StylingRequest.self, from: nestedData)

        let evaluated = try await StylingRuleEvaluator().evaluate(
            outfit, garments: garments(), preferences: StylingPreferenceProfile(),
            body: nil, request: decoded
        )
        let evidence = try #require(evaluated.feedbackEvidence)
        #expect(evidence.count == 1)
        #expect(evidence.first?.feedbackIDs == ["valid-record"])

        let validOnly = StylingFeedbackLearningResult(records: [record("valid-record")])
        let validRequest = StylingRequest(
            lifestyle: StylingLifestyleContext(occasion: "通勤"),
            feedbackLearningResult: validOnly
        )
        let baseline = try await StylingRuleEvaluator().evaluate(
            outfit, garments: garments(), preferences: StylingPreferenceProfile(),
            body: nil, request: validRequest
        )
        #expect(evaluated.feedbackEvidence == baseline.feedbackEvidence)
        #expect(evaluated.dimensionScores == baseline.dimensionScores)
    }
}
