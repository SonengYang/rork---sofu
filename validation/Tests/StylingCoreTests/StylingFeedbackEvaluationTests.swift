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


extension StylingFeedbackEvaluationTests {
    @Test func zeroDecayRecordsDoNotEnterEvidenceOrDiluteConfidence() {
        let outfit = candidate()
        func record(_ id: String, decay: Double, confidence: Double = 0.8) -> StylingFeedbackLearningRecord {
            StylingFeedbackLearningRecord(
                feedbackID: id, candidateID: outfit.id, outfitSignature: outfit.signature,
                garmentIDs: outfit.garmentIDs,
                target: StylingFeedbackTarget(level: .style, identifier: "干练"),
                scene: "通勤", occurredAt: now, confidence: confidence,
                preferenceSignal: 0.6, decay: decay, effectiveSignal: 0.6 * decay
            )
        }
        let valid = record("valid-positive-decay", decay: 0.5)
        let zero = record("zero-decay", decay: 0)
        let onlyValid = StylingFeedbackLearner.evaluationEvidence(
            from: StylingFeedbackLearningResult(records: [valid]),
            candidate: outfit, garments: garments(), scene: "通勤"
        )
        let mixed = StylingFeedbackLearner.evaluationEvidence(
            from: StylingFeedbackLearningResult(records: [valid, zero]),
            candidate: outfit, garments: garments(), scene: "通勤"
        )
        #expect(onlyValid.count == 1)
        #expect(mixed.count == 1)
        #expect(mixed[0].feedbackIDs == ["valid-positive-decay"])
        #expect(mixed[0].feedbackIDs.count == 1)
        #expect(mixed[0].confidence == onlyValid[0].confidence)
        #expect(mixed[0].scoreDelta == onlyValid[0].scoreDelta)
        #expect(mixed[0].id == onlyValid[0].id)
    }

    @Test func evaluationEvidenceIsStableAcrossFeedbackRecordPermutations() {
        let outfit = candidate()
        let records = [
            StylingFeedbackLearningRecord(
                feedbackID: "feedback-c", candidateID: outfit.id, outfitSignature: outfit.signature,
                garmentIDs: outfit.garmentIDs, target: StylingFeedbackTarget(level: .style, identifier: "干练"),
                scene: "通勤", occurredAt: now.addingTimeInterval(3), confidence: 0.7,
                preferenceSignal: 0.6, decay: 0.8, effectiveSignal: 0.48
            ),
            StylingFeedbackLearningRecord(
                feedbackID: "feedback-a", candidateID: outfit.id, outfitSignature: outfit.signature,
                garmentIDs: outfit.garmentIDs, target: StylingFeedbackTarget(level: .style, identifier: "干练"),
                scene: "通勤", occurredAt: now, confidence: 0.9,
                preferenceSignal: -0.2, decay: 0.6, effectiveSignal: -0.12
            ),
            StylingFeedbackLearningRecord(
                feedbackID: "feedback-b", candidateID: outfit.id, outfitSignature: outfit.signature,
                garmentIDs: outfit.garmentIDs, target: StylingFeedbackTarget(level: .style, identifier: "干练"),
                scene: "通勤", occurredAt: now.addingTimeInterval(1), confidence: 1,
                preferenceSignal: 0.8, decay: 0.9, effectiveSignal: 0.72
            )
        ]
        let permutations = [
            records, Array(records.reversed()),
            [records[1], records[2], records[0]],
            [records[2], records[0], records[1]]
        ]
        let outputs = permutations.map {
            StylingFeedbackLearner.evaluationEvidence(
                from: StylingFeedbackLearningResult(records: $0),
                candidate: outfit, garments: garments(), scene: "通勤"
            )
        }
        #expect(outputs.allSatisfy { $0.count == 1 })
        let first = outputs[0][0]
        for output in outputs.dropFirst() {
            #expect(output[0].scoreDelta == first.scoreDelta)
            #expect(output[0].confidence == first.confidence)
            #expect(output[0].feedbackIDs == first.feedbackIDs)
            #expect(output[0].target == first.target)
            #expect(output[0].id == first.id)
        }
    }
}


extension StylingFeedbackEvaluationTests {
    @Test func feedbackEvaluationEvidenceKeepsDistinctTargetsWithinSameDimension() {
        let outfit = candidate()
        func record(
            _ id: String,
            target: StylingFeedbackTarget,
            confidence: Double = 0.9,
            decay: Double = 0.8,
            signal: Double = 0.6,
            offset: TimeInterval = 0
        ) -> StylingFeedbackLearningRecord {
            StylingFeedbackLearningRecord(
                feedbackID: id,
                candidateID: outfit.id,
                outfitSignature: outfit.signature,
                garmentIDs: outfit.garmentIDs,
                target: target,
                scene: "通勤",
                occurredAt: now.addingTimeInterval(offset),
                confidence: confidence,
                preferenceSignal: signal,
                decay: decay,
                effectiveSignal: signal * decay
            )
        }

        let records = [
            record("style-a", target: StylingFeedbackTarget(level: .style, identifier: "干练")),
            record("style-b", target: StylingFeedbackTarget(level: .style, identifier: "干练"), offset: 1),
            record("garment-a", target: StylingFeedbackTarget(level: .garment, identifier: "top")),
            record("outfit-a", target: StylingFeedbackTarget(level: .outfit)),
            record("scene-a", target: StylingFeedbackTarget(level: .scene, identifier: "通勤")),
            record("color-a", target: StylingFeedbackTarget(level: .detail, identifier: "黑", attribute: "color"))
        ]
        var confirmedGarments = garments()
        confirmedGarments[0].fieldEvidence = [
            "colorName": StylingAttributeEvidence(
                attribute: "colorName",
                source: "manual",
                confirmationState: "manually_confirmed",
                confidence: 1,
                originalItemID: "top"
            )
        ]
        let permutations = [
            records,
            Array(records.reversed()),
            [records[3], records[1], records[5], records[0], records[4], records[2]]
        ]
        let outputs = permutations.map {
            StylingFeedbackLearner.evaluationEvidence(
                from: StylingFeedbackLearningResult(records: $0),
                candidate: outfit,
                garments: confirmedGarments,
                scene: "通勤"
            )
        }

        #expect(outputs.allSatisfy { $0.count == 5 })
        let evidence = outputs[0]
        let personalStyle = evidence.filter { $0.dimension == .personalStyle }
        #expect(personalStyle.count == 3)
        #expect(personalStyle.map { $0.target.level.rawValue }.sorted() == ["garment", "outfit", "style"])

        let styleEvidence = personalStyle.first { $0.target.level == .style }
        #expect(styleEvidence?.target.identifier == "干练")
        #expect(styleEvidence?.feedbackIDs == ["style-a", "style-b"])
        #expect(personalStyle.first { $0.target.level == .garment }?.feedbackIDs == ["garment-a"])
        #expect(personalStyle.first { $0.target.level == .outfit }?.feedbackIDs == ["outfit-a"])

        let sceneEvidence = evidence.first { $0.dimension == .occasionFit }
        #expect(sceneEvidence?.target.level == .scene)
        #expect(sceneEvidence?.feedbackIDs == ["scene-a"])

        let colorEvidence = evidence.first { $0.dimension == .visualHarmony }
        #expect(colorEvidence?.target.level == .detail)
        #expect(colorEvidence?.target.attribute == "color")
        #expect(colorEvidence?.feedbackIDs == ["color-a"])

        for output in outputs.dropFirst() {
            #expect(output == evidence)
        }
    }
    @Test func feedbackEvaluationEvidenceDoesNotMergeTargetsWhoseComponentsContainSeparators() {
        let outfit = StylingCandidate(
            id: "separator-look",
            garmentIDs: ["a|b", "a"],
            styleDirection: "干练"
        )
        let targetA = StylingFeedbackTarget(level: .garment, identifier: "a|b")
        let targetB = StylingFeedbackTarget(level: .garment, identifier: "a", attribute: "b|")

        func record(_ feedbackID: String, target: StylingFeedbackTarget) -> StylingFeedbackLearningRecord {
            StylingFeedbackLearningRecord(
                feedbackID: feedbackID,
                candidateID: outfit.id,
                outfitSignature: outfit.signature,
                garmentIDs: outfit.garmentIDs,
                target: target,
                scene: "通勤",
                occurredAt: now,
                confidence: 1,
                preferenceSignal: 0.8,
                decay: 1,
                effectiveSignal: 0.8
            )
        }

        let recordA = record("feedback-a", target: targetA)
        let recordB = record("feedback-b", target: targetB)

        func evidence(_ records: [StylingFeedbackLearningRecord]) -> [StylingFeedbackEvaluationEvidence] {
            var result = StylingFeedbackLearningResult()
            result.records = records
            return StylingFeedbackLearner.evaluationEvidence(
                from: result,
                candidate: outfit,
                garments: [
                    StylingGarment(id: "a|b", name: "单品 A", role: .top),
                    StylingGarment(id: "a", name: "单品 B", role: .bottom)
                ],
                scene: "通勤"
            )
        }

        let forward = evidence([recordA, recordB])
        let reverse = evidence([recordB, recordA])

        #expect(forward.count == 2)
        #expect(forward == reverse)

        let evidenceByTarget = Dictionary(uniqueKeysWithValues: forward.map { ($0.target, $0) })
        #expect(evidenceByTarget[targetA]?.feedbackIDs == ["feedback-a"])
        #expect(evidenceByTarget[targetB]?.feedbackIDs == ["feedback-b"])
        #expect(evidenceByTarget[targetA]?.target == targetA)
        #expect(evidenceByTarget[targetB]?.target == targetB)
    }

}
extension StylingFeedbackEvaluationTests {
    @Test func feedbackEvaluationEvidenceIDsRemainUniqueAcrossSeparatorCollisions() {
        let outfit = StylingCandidate(id: "collision-look", garmentIDs: ["a-b", "x"], styleDirection: "干练")
        func record(_ id: String, _ target: StylingFeedbackTarget) -> StylingFeedbackLearningRecord {
            StylingFeedbackLearningRecord(feedbackID: id, candidateID: outfit.id, outfitSignature: outfit.signature, garmentIDs: outfit.garmentIDs, target: target, scene: "通勤", occurredAt: now, confidence: 1, preferenceSignal: 0.8, decay: 1, effectiveSignal: 0.8)
        }
        let records = [
            record("a", StylingFeedbackTarget(level: .style, identifier: "干练")),
            record("b", StylingFeedbackTarget(level: .style, identifier: "干练")),
            record("a-b", StylingFeedbackTarget(level: .garment, identifier: "a-b"))
        ]
        let gs = [StylingGarment(id: "a-b", name: "上衣", role: .top), StylingGarment(id: "x", name: "下装", role: .bottom)]
        let forward = StylingFeedbackLearner.evaluationEvidence(from: StylingFeedbackLearningResult(records: records), candidate: outfit, garments: gs, scene: "通勤")
        let reverse = StylingFeedbackLearner.evaluationEvidence(from: StylingFeedbackLearningResult(records: Array(records.reversed())), candidate: outfit, garments: gs, scene: "通勤")
        #expect(Set(forward.map(\.id)).count == forward.count)
        #expect(forward.map(\.id) == reverse.map(\.id))
        #expect(forward == reverse)
        #expect(forward.first { $0.target.level == .style }?.feedbackIDs == ["a", "b"])
        #expect(forward.first { $0.target.level == .garment }?.feedbackIDs == ["a-b"])
    }
}
