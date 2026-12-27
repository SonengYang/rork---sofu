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
                evidenceIDs: [StyleCriticEvidenceIdentity.id(source: .visualReference, components: ["look-photo-1"]), StyleCriticEvidenceIdentity.id(source: .garmentFact, components: ["top"]), StyleCriticEvidenceIdentity.id(source: .garmentFact, components: ["bottom"])],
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
        #expect(report.dimensions.allSatisfy { $0.evidenceIDs.contains(StyleCriticEvidenceIdentity.id(source: .visualReference, components: ["look-photo-1"])) })
        #expect(report.dimensions.first { $0.dimension == .proportion }?.garmentIDs == ["bottom", "top"])
        #expect(report.hasHardViolation == evaluation.hasHardViolation)
        #expect(report.isEligible == evaluation.isEligible)

        let received = await assessor.receivedRequest
        #expect(received?.ruleEvaluation == evaluation)
        #expect(received?.garments == garments)
        #expect(received?.evidence.contains { $0.id == StyleCriticEvidenceIdentity.id(source: .styleBook, components: ["silhouette-short-top-high-rise"]) } == true)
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
                summary: "颜色协调。", evidenceIDs: [StyleCriticEvidenceIdentity.id(source: .visualReference, components: ["photo"])])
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
    @Test func visualReferenceIsScopedToSelectedGarmentsAndCannotBorrowOtherItemEvidence() async throws {
        let (candidate, garments, evaluation) = try await fixture()
        let assessor = FixedStyleCriticAssessor(output: [
            StyleCriticModelAssessment(dimension: .color, visualScore: 91, confidence: 0.9,
                summary: "颜色视觉判断。", evidenceIDs: [StyleCriticEvidenceIdentity.id(source: .visualReference, components: ["top-only-photo"]), StyleCriticEvidenceIdentity.id(source: .garmentFact, components: ["bottom"])])
        ])
        let report = await StyleCritic(assessor: assessor).evaluate(
            candidate: candidate, garments: garments, ruleEvaluation: evaluation,
            visualReferences: [StyleCriticVisualReference(
                id: "top-only-photo", garmentIDs: ["top", "not-in-candidate"],
                payloadReference: "opaque-top-photo"
            )]
        )
        let color = report.dimensions.first { $0.dimension == .color }
        #expect(color?.visualScore == 91)
        #expect(color?.garmentIDs == ["top"])
        #expect(color?.evidenceIDs == [StyleCriticEvidenceIdentity.id(source: .visualReference, components: ["top-only-photo"])])
        let request = await assessor.receivedRequest
        #expect(request?.visualReferences.first?.garmentIDs == ["top"])
    }

    @Test func unconfirmedGarmentAttributesAreNotPassedAsStyleCriticEvidence() async throws {
        let (candidate, garments, evaluation) = try await fixture()
        var updated = garments
        updated[0].colorFamily = "假定红色"
        updated[0].fabric = "假定真丝"
        updated[0].fieldConfidence = ["colorFamily": 0, "fabric": 0]
        updated[0].fieldEvidence = [
            "colorFamily": StylingAttributeEvidence(
                attribute: "colorFamily", source: "ai_recognition",
                confirmationState: "ai_unconfirmed", confidence: 0, originalItemID: "top"
            )
        ]
        let assessor = FixedStyleCriticAssessor(output: [])
        _ = await StyleCritic(assessor: assessor).evaluate(
            candidate: candidate, garments: updated, ruleEvaluation: evaluation,
            visualReferences: [StyleCriticVisualReference(
                id: "photo", garmentIDs: ["top", "bottom"], payloadReference: "opaque-photo"
            )]
        )
        let request = await assessor.receivedRequest
        let topEvidence = request?.evidence.first { $0.id == StyleCriticEvidenceIdentity.id(source: .garmentFact, components: ["top"]) }
        #expect(topEvidence?.statement.contains("假定红色") == false)
        #expect(topEvidence?.statement.contains("假定真丝") == false)
    }

    @Test func unconfirmedColorNameAliasIsNotPassedAsStyleCriticEvidence() async throws {
        let (candidate, garments, evaluation) = try await fixture()
        var updated = garments
        updated[0].colorFamily = "假定红色"
        updated[0].colorTone = "假定暖色"
        updated[0].fieldConfidence = ["colorName": 0]
        updated[0].fieldEvidence = [
            "colorName": StylingAttributeEvidence(
                attribute: "colorName", source: "ai_recognition",
                confirmationState: "ai_unconfirmed", confidence: 0, originalItemID: "top"
            )
        ]
        let assessor = FixedStyleCriticAssessor(output: [])
        _ = await StyleCritic(assessor: assessor).evaluate(
            candidate: candidate, garments: updated, ruleEvaluation: evaluation,
            visualReferences: [StyleCriticVisualReference(
                id: "photo-color-alias", garmentIDs: ["top", "bottom"],
                payloadReference: "opaque-photo"
            )]
        )
        let request = await assessor.receivedRequest
        let topEvidence = request?.evidence.first { $0.id == StyleCriticEvidenceIdentity.id(source: .garmentFact, components: ["top"]) }
        #expect(topEvidence?.statement.contains("假定红色") == false)
        #expect(topEvidence?.statement.contains("假定暖色") == false)
    }

    @Test func ruleVisualDifferenceHasExplanationAndDoesNotChangeRuleEvaluation() async throws {
        let (candidate, garments, evaluation) = try await fixture()
        let originalRuleEvaluation = evaluation
        let assessor = FixedStyleCriticAssessor(output: [
            StyleCriticModelAssessment(dimension: .color, visualScore: 95, confidence: 0.88,
                summary: "照片中颜色关系清晰。", evidenceIDs: [StyleCriticEvidenceIdentity.id(source: .visualReference, components: ["photo"]), StyleCriticEvidenceIdentity.id(source: .garmentFact, components: ["top"]), StyleCriticEvidenceIdentity.id(source: .garmentFact, components: ["bottom"])])
        ])
        let report = await StyleCritic(assessor: assessor).evaluate(
            candidate: candidate, garments: garments, ruleEvaluation: evaluation,
            visualReferences: [StyleCriticVisualReference(
                id: "photo", garmentIDs: ["top", "bottom"], payloadReference: "opaque-photo"
            )]
        )
        let color = report.dimensions.first { $0.dimension == .color }
        #expect(color?.difference != nil)
        #expect(color?.differenceExplanation?.contains("视觉评价") == true)
        #expect(color?.summary == "照片中颜色关系清晰。")
        #expect(evaluation == originalRuleEvaluation)
        #expect(report.isEligible == originalRuleEvaluation.isEligible)
        #expect(report.hasHardViolation == originalRuleEvaluation.hasHardViolation)
    }

    @Test func emptyOrUnassociatedImageReferenceDoesNotCallVisualProvider() async throws {
        let (candidate, garments, evaluation) = try await fixture()
        let assessor = FixedStyleCriticAssessor(output: [
            StyleCriticModelAssessment(dimension: .color, visualScore: 100, confidence: 1,
                summary: "没有图", evidenceIDs: ["empty"])
        ])
        let report = await StyleCritic(assessor: assessor).evaluate(
            candidate: candidate, garments: garments, ruleEvaluation: evaluation,
            visualReferences: [
                StyleCriticVisualReference(id: "empty", garmentIDs: ["top"], payloadReference: "  "),
                StyleCriticVisualReference(id: "foreign", garmentIDs: ["not-selected"], payloadReference: "image")
            ]
        )
        let wasCalled = await assessor.wasCalled()
        #expect(!wasCalled)
        #expect(report.dimensions.allSatisfy { $0.visualScore == nil })
        #expect(!report.providerUnavailable)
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


extension StyleCriticTests {

    @Test func duplicateVisualReferenceIDsAreAcceptedOnlyOnce() async throws {
        let (candidate, garments, evaluation) = try await fixture()
        let references = [
            StyleCriticVisualReference(
                id: "duplicate-payload", garmentIDs: ["top"],
                payloadReference: "payload-first"
            ),
            StyleCriticVisualReference(
                id: "duplicate-payload", garmentIDs: ["bottom"],
                payloadReference: "payload-second"
            ),
            StyleCriticVisualReference(
                id: "duplicate-garments", garmentIDs: ["top"],
                payloadReference: "garments-first"
            ),
            StyleCriticVisualReference(
                id: "duplicate-garments", garmentIDs: ["bottom"],
                payloadReference: "garments-second"
            ),
            StyleCriticVisualReference(
                id: " padded-id ", garmentIDs: ["top", "not-selected"],
                payloadReference: "trimmed-first"
            ),
            StyleCriticVisualReference(
                id: "padded-id", garmentIDs: ["bottom"],
                payloadReference: "trimmed-second"
            ),
            StyleCriticVisualReference(
                id: "unique-reference", garmentIDs: ["bottom", "not-selected"],
                payloadReference: "unique-payload"
            )
        ]
        let assessor = FixedStyleCriticAssessor(output: [
            StyleCriticModelAssessment(
                dimension: .color, visualScore: 91, confidence: 0.9,
                summary: "仅评价去重后的有效视觉引用。",
                evidenceIDs: [
                    StyleCriticEvidenceIdentity.id(source: .visualReference, components: ["duplicate-payload"]), StyleCriticEvidenceIdentity.id(source: .visualReference, components: ["duplicate-garments"]),
                    StyleCriticEvidenceIdentity.id(source: .visualReference, components: ["padded-id"]), StyleCriticEvidenceIdentity.id(source: .visualReference, components: ["unique-reference"])
                ]
            )
        ])
        let report = await StyleCritic(assessor: assessor).evaluate(
            candidate: candidate, garments: garments,
            ruleEvaluation: evaluation, visualReferences: references
        )

        let request = await assessor.receivedRequest
        let accepted = try #require(request?.visualReferences)
        #expect(accepted.map(\.id) == [
            StyleCriticEvidenceIdentity.id(source: .visualReference, components: ["duplicate-payload"]), StyleCriticEvidenceIdentity.id(source: .visualReference, components: ["duplicate-garments"]),
            StyleCriticEvidenceIdentity.id(source: .visualReference, components: ["padded-id"]), StyleCriticEvidenceIdentity.id(source: .visualReference, components: ["unique-reference"])
        ])
        #expect(accepted.map(\.payloadReference) == [
            "payload-first", "garments-first",
            "trimmed-first", "unique-payload"
        ])
        #expect(accepted.allSatisfy {
            Set($0.garmentIDs).isSubset(of: Set(candidate.garmentIDs))
        })
        #expect(accepted.first { $0.id == StyleCriticEvidenceIdentity.id(source: .visualReference, components: ["padded-id"]) }?.garmentIDs == ["top"])
        #expect(accepted.first { $0.id == StyleCriticEvidenceIdentity.id(source: .visualReference, components: ["unique-reference"]) }?.garmentIDs == ["bottom"])

        let color = report.dimensions.first { $0.dimension == .color }
        #expect(color?.visualScore == 91)
        #expect(color?.evidenceIDs == [
            StyleCriticEvidenceIdentity.id(source: .visualReference, components: ["unique-reference"]),
            StyleCriticEvidenceIdentity.id(source: .visualReference, components: ["duplicate-payload"]),
            StyleCriticEvidenceIdentity.id(source: .visualReference, components: ["duplicate-garments"]),
            StyleCriticEvidenceIdentity.id(source: .visualReference, components: ["padded-id"])
        ])
        #expect(color?.garmentIDs == ["bottom", "top"])
        #expect(report.dimensions.filter { $0.visualScore != nil }.count == 1)
        #expect(report.isEligible == evaluation.isEligible)
        #expect(report.hasHardViolation == evaluation.hasHardViolation)
    }

    @Test func knowledgeEvidenceSourceIsDistinctFromVisualReference() {
        #expect(StyleCriticEvidenceSource.knowledge != .visualReference)
    }

    @Test func nonFiniteModelScoresAreNeutralAndFiniteOutOfRangeScoresAreClamped() async throws {
        let (candidate, garments, evaluation) = try await fixture()
        let originalEvaluation = evaluation
        let visual = StyleCriticVisualReference(
            id: "c11-photo", garmentIDs: ["top", "bottom"], payloadReference: "c11-image"
        )

        for invalid in [Double.nan, Double.infinity, -Double.infinity] {
            let assessor = FixedStyleCriticAssessor(output: [
                StyleCriticModelAssessment(
                    dimension: .color, visualScore: invalid, confidence: 0.9,
                    summary: "非有限视觉分数", evidenceIDs: [StyleCriticEvidenceIdentity.id(source: .visualReference, components: ["c11-photo"])]
                ),
                StyleCriticModelAssessment(
                    dimension: .proportion, visualScore: 90, confidence: invalid,
                    summary: "非有限置信度", evidenceIDs: [StyleCriticEvidenceIdentity.id(source: .visualReference, components: ["c11-photo"])]
                )
            ])
            let report = await StyleCritic(assessor: assessor).evaluate(
                candidate: candidate, garments: garments, ruleEvaluation: evaluation,
                visualReferences: [visual]
            )
            let color = report.dimensions.first { $0.dimension == .color }
            let proportion = report.dimensions.first { $0.dimension == .proportion }
            #expect(color?.visualScore == nil)
            #expect(color?.confidence == 0)
            #expect(color?.evidenceIDs.isEmpty == true)
            #expect(proportion?.visualScore == 90)
            #expect(proportion?.confidence == 0)
            #expect(report.dimensions.allSatisfy { $0.visualScore.map { $0.isFinite } ?? true })
            #expect(report.dimensions.allSatisfy { $0.confidence.isFinite })
            #expect(report.isEligible == evaluation.isEligible)
            #expect(report.hasHardViolation == evaluation.hasHardViolation)
            #expect(evaluation == originalEvaluation)
        }

        let boundedAssessor = FixedStyleCriticAssessor(output: [
            StyleCriticModelAssessment(
                dimension: .color, visualScore: -12, confidence: -0.5,
                summary: "有限值低于下界", evidenceIDs: [StyleCriticEvidenceIdentity.id(source: .visualReference, components: ["c11-photo"])]
            ),
            StyleCriticModelAssessment(
                dimension: .material, visualScore: 130, confidence: 1.8,
                summary: "有限值高于上界", evidenceIDs: [StyleCriticEvidenceIdentity.id(source: .visualReference, components: ["c11-photo"])]
            )
        ])
        let bounded = await StyleCritic(assessor: boundedAssessor).evaluate(
            candidate: candidate, garments: garments, ruleEvaluation: evaluation,
            visualReferences: [visual]
        )
        #expect(bounded.dimensions.first { $0.dimension == .color }?.visualScore == 0)
        #expect(bounded.dimensions.first { $0.dimension == .color }?.confidence == 0)
        #expect(bounded.dimensions.first { $0.dimension == .material }?.visualScore == 100)
        #expect(bounded.dimensions.first { $0.dimension == .material }?.confidence == 1)
        #expect(evaluation == originalEvaluation)
    }



    @Test func visualReferenceDecodingDeduplicatesAndSortsGarmentIDsLikeDirectInitialization() throws {
        let expected = StyleCriticVisualReference(
            id: "visual-reference",
            garmentIDs: ["top-z", "bottom-a", "top-z", "middle-m"],
            payloadReference: "opaque-payload",
            description: "synthetic visual reference"
        )
        let encoded = try JSONEncoder().encode(expected)
        var object = try #require(JSONSerialization.jsonObject(with: encoded) as? [String: Any])
        object["garmentIDs"] = ["top-z", "middle-m", "top-z", "bottom-a"]
        let unorderedData = try JSONSerialization.data(withJSONObject: object)
        let decoded = try JSONDecoder().decode(StyleCriticVisualReference.self, from: unorderedData)

        #expect(decoded == expected)
        #expect(decoded.garmentIDs == ["bottom-a", "middle-m", "top-z"])
    }

}

extension StyleCriticTests {
    @Test func mutatedRuleScoresOutsideFiniteZeroToHundredRangeAreExcludedFromCriticAggregation() async throws {
        let (candidate, garments, evaluation) = try await fixture()
        let visual = StyleCriticVisualReference(id: "rule-score-range-photo", garmentIDs: ["top", "bottom"], payloadReference: "rule-score-range-image")
        let assessor = FixedStyleCriticAssessor(output: [
            StyleCriticModelAssessment(dimension: .color, visualScore: 84, confidence: 0.8, summary: "视觉观察", evidenceIDs: [StyleCriticEvidenceIdentity.id(source: .visualReference, components: ["rule-score-range-photo"])])
        ])
        for invalid in [Double.nan, Double.infinity, 101, -1] {
            var mutated = evaluation
            let index = try #require(mutated.dimensionScores.firstIndex { $0.dimension == .visualHarmony })
            mutated.dimensionScores[index].score = invalid
            let report = await StyleCritic(assessor: assessor).evaluate(candidate: candidate, garments: garments, ruleEvaluation: mutated, visualReferences: [visual])
            let color = report.dimensions.first { $0.dimension == .color }
            #expect(color?.ruleScore == nil)
            #expect(color?.visualScore == 84)
            #expect(color?.difference == nil)
            #expect(color?.differenceExplanation == nil)
            #expect(report.dimensions.first { $0.dimension == .overallHarmony }?.ruleScore?.isFinite == true)
        }
        var allInvalid = evaluation
        for dimension in [StylingScoreDimension.visualHarmony, .materialHarmony, .proportion, .simplicity] {
            if let index = allInvalid.dimensionScores.firstIndex(where: { $0.dimension == dimension }) {
                allInvalid.dimensionScores[index].score = 101
            }
        }
        let neutral = await StyleCritic(assessor: assessor).evaluate(candidate: candidate, garments: garments, ruleEvaluation: allInvalid, visualReferences: [visual])
        #expect(neutral.dimensions.first { $0.dimension == .overallHarmony }?.ruleScore == nil)
        #expect(neutral.dimensions.first { $0.dimension == .overallHarmony }?.difference == nil)
        #expect(neutral.dimensions.first { $0.dimension == .overallHarmony }?.differenceExplanation == nil)
    }
}

extension StyleCriticTests {
    @Test func styleCriticEvidenceIDsRemainUniqueAcrossSourceNamespaces() async throws {
        let (candidate, garments, baseEvaluation) = try await fixture()
        var evaluation = baseEvaluation
        evaluation.styleProfileEvidence = [
            StylingProfileEvidence(id: "xxx", domain: "history", scoreDelta: 0.5,
                confidence: 0.8, matchedFacts: ["top"], explanation: "个人档案匹配")
        ]
        let feedbackID = "feedback-v2-S12:personalStyle"
        evaluation.feedbackEvidence = [
            StylingFeedbackEvaluationEvidence(id: feedbackID, feedbackIDs: ["event-1"],
                target: StylingFeedbackTarget(level: .style, identifier: "日常"),
                dimension: .visualHarmony, scene: "日常", occurredAt: Date(),
                confidence: 0.8, scoreDelta: 0.5, explanation: "反馈证据")
        ]
        let visualID = StyleCriticEvidenceIdentity.id(source: .visualReference, components: ["garment-top"])
        let garmentID = StyleCriticEvidenceIdentity.id(source: .garmentFact, components: ["top"])
        let profileID = StyleCriticEvidenceIdentity.id(source: .personalProfile, components: ["xxx"])
        let profileCollisionVisualID = StyleCriticEvidenceIdentity.id(source: .visualReference, components: ["profile-xxx"])
        let assessor = FixedStyleCriticAssessor(output: [
            StyleCriticModelAssessment(dimension: .color, visualScore: 91, confidence: 0.9,
                summary: "命名空间隔离后仍可追溯。",
                evidenceIDs: [visualID, profileCollisionVisualID, garmentID, profileID, feedbackID])
        ])
        let report = await StyleCritic(assessor: assessor).evaluate(
            candidate: candidate, garments: garments, ruleEvaluation: evaluation,
            visualReferences: [
                StyleCriticVisualReference(id: "garment-top", garmentIDs: ["top", "bottom"], payloadReference: "opaque-photo"),
                StyleCriticVisualReference(id: "profile-xxx", garmentIDs: ["top"], payloadReference: "profile-photo")
            ]
        )
        let request = await assessor.receivedRequest
        let evidence = try #require(request?.evidence)
        #expect(Set(evidence.map(\.id)).count == evidence.count)
        #expect(evidence.contains { $0.id == visualID && $0.source == .visualReference })
        #expect(evidence.contains { $0.id == garmentID && $0.source == .garmentFact })
        #expect(evidence.contains { $0.id == profileID && $0.source == .personalProfile })
        #expect(evidence.contains { $0.id == feedbackID && $0.source == .feedback })
        #expect(request?.visualReferences.first?.id == visualID)
        #expect(request?.visualReferences.contains { $0.id == profileCollisionVisualID } == true)
        #expect(report.dimensions.first { $0.dimension == .color }?.visualScore == 91)
        #expect(report.dimensions.first { $0.dimension == .color }?.evidenceIDs == [feedbackID, garmentID, profileID, visualID, profileCollisionVisualID].sorted())
        #expect(report.dimensions.first { $0.dimension == .color }?.garmentIDs == ["bottom", "top"])
    }

    @Test func styleCriticAnchorEvidenceIDsDoNotCollideAcrossComponents() async throws {
        let (candidate, garments, baseEvaluation) = try await fixture()
        let anchors = [
            StylingAnchorEvidence(anchorID: "style-main", dimension: .visualHarmony,
                parameterKey: "color", expectedValue: "warm", observedValues: ["top:warm"],
                score: 82, confidence: 0.8, explanation: "第一条锚点证据"),
            StylingAnchorEvidence(anchorID: "style", dimension: .visualHarmony,
                parameterKey: "main-color", expectedValue: "cool", observedValues: ["bottom:cool"],
                score: 83, confidence: 0.8, explanation: "第二条锚点证据")
        ]
        let firstID = StyleCriticEvidenceIdentity.id(source: .anchor, components: ["style-main", "color"])
        let secondID = StyleCriticEvidenceIdentity.id(source: .anchor, components: ["style", "main-color"])
        #expect(firstID != secondID)
        func run(_ ordered: [StylingAnchorEvidence]) async throws -> (StyleCriticReport, [StyleCriticEvidence]) {
            var evaluation = baseEvaluation
            evaluation.anchorEvidence = ordered
            let assessor = FixedStyleCriticAssessor(output: [
                StyleCriticModelAssessment(dimension: .color, visualScore: 89, confidence: 0.9,
                    summary: "两条锚点证据均可分别引用。",
                    evidenceIDs: [firstID, secondID,
                        StyleCriticEvidenceIdentity.id(source: .visualReference, components: ["anchor-photo"])])
            ])
            let report = await StyleCritic(assessor: assessor).evaluate(
                candidate: candidate, garments: garments, ruleEvaluation: evaluation,
                visualReferences: [StyleCriticVisualReference(id: "anchor-photo",
                    garmentIDs: ["top", "bottom"], payloadReference: "anchor-image")]
            )
            let request = await assessor.receivedRequest
            return (report, try #require(request?.evidence))
        }
        let forward = try await run(anchors)
        let reverse = try await run(Array(anchors.reversed()))
        for evidence in [forward.1, reverse.1] {
            let anchorEvidence = evidence.filter { $0.source == .anchor }
            #expect(anchorEvidence.count == 2)
            #expect(Set(anchorEvidence.map(\.id)) == Set([firstID, secondID]))
            #expect(anchorEvidence.first { $0.id == firstID }?.statement.contains("第一条锚点证据") == true)
            #expect(anchorEvidence.first { $0.id == secondID }?.statement.contains("第二条锚点证据") == true)
            #expect(evidence.first { $0.id == firstID }?.garmentIDs == candidate.garmentIDs)
            #expect(evidence.first { $0.id == secondID }?.garmentIDs == candidate.garmentIDs)
        }
        #expect(forward.0.dimensions.first { $0.dimension == .color }?.visualScore == 89)
        #expect(reverse.0.dimensions.first { $0.dimension == .color }?.visualScore == 89)
        #expect(forward.0.dimensions.first { $0.dimension == .color }?.evidenceIDs ==
            reverse.0.dimensions.first { $0.dimension == .color }?.evidenceIDs)
        #expect(forward.0.dimensions.first { $0.dimension == .color }?.garmentIDs == ["bottom", "top"])
        #expect(reverse.0.dimensions.first { $0.dimension == .color }?.garmentIDs == ["bottom", "top"])
    }
}

extension StyleCriticTests {
    @Test func dimensionSpecificEvidenceCannotSupportAnotherDimensionButUnscopedFactsCan() async throws {
        let (candidate, garments, baseEvaluation) = try await fixture()
        var evaluation = baseEvaluation
        let scopedID = StyleCriticEvidenceIdentity.id(source: .styleBook, components: ["proportion-only-evidence"])
        evaluation.styleBookEvidence = [
            StylingStyleBookEvidence(
                id: "proportion-only-evidence", domain: "proportion", dimension: .proportion,
                score: 88, confidence: 0.8, garmentIDs: ["top"],
                observedFacts: ["top:confirmed-fit"], guidance: "仅支持比例维度。"
            )
        ]
        let visualID = StyleCriticEvidenceIdentity.id(source: .visualReference, components: ["dimension-gate-photo"])
        let topFactID = StyleCriticEvidenceIdentity.id(source: .garmentFact, components: ["top"])
        let assessor = FixedStyleCriticAssessor(output: [
            StyleCriticModelAssessment(
                dimension: .color, visualScore: 91, confidence: 0.9, summary: "颜色观察",
                evidenceIDs: [visualID, scopedID, topFactID]
            ),
            StyleCriticModelAssessment(
                dimension: .proportion, visualScore: 87, confidence: 0.85, summary: "比例观察",
                evidenceIDs: [visualID, scopedID, topFactID]
            )
        ])
        let report = await StyleCritic(assessor: assessor).evaluate(
            candidate: candidate, garments: garments, ruleEvaluation: evaluation,
            visualReferences: [StyleCriticVisualReference(
                id: "dimension-gate-photo", garmentIDs: ["top", "bottom"], payloadReference: "opaque-dimension-gate"
            )]
        )
        let color = try #require(report.dimensions.first { $0.dimension == .color })
        let proportion = try #require(report.dimensions.first { $0.dimension == .proportion })
        #expect(color.visualScore == 91)
        #expect(!color.evidenceIDs.contains(scopedID))
        #expect(color.evidenceIDs.contains(visualID))
        #expect(color.evidenceIDs.contains(topFactID))
        #expect(proportion.visualScore == 87)
        #expect(proportion.evidenceIDs.contains(scopedID))
        #expect(proportion.evidenceIDs.contains(visualID))
        #expect(proportion.evidenceIDs.contains(topFactID))
    }
}
