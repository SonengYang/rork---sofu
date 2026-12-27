import Foundation
import Testing
@testable import StylingCore

struct StylingDiversityRankingTests {
    private func evidence(
        _ dimension: StylingDiversityDimension,
        _ value: String,
        id: String,
        attribute: String
    ) -> StylingDiversityEvidence {
        StylingDiversityEvidence(
            id: "\(dimension.rawValue):\(id):\(attribute)",
            dimension: dimension,
            value: value,
            garmentID: id,
            attribute: attribute,
            source: "manual",
            confirmationState: "manually_confirmed",
            confidence: 1,
            originalItemID: id
        )
    }

    private func candidate(
        _ id: String,
        garments: [String],
        color: String? = nil
    ) -> StylingCandidate {
        var rows: [StylingDiversityEvidence] = []
        for (index, garmentID) in garments.enumerated() {
            let role: StylingGarmentRole = index == 0 ? .top : .bottom
            rows.append(evidence(.coreGarments, role.rawValue, id: garmentID, attribute: "identity"))
            rows.append(evidence(.layering, role.rawValue, id: garmentID, attribute: "role"))
            if index == 0, let color {
                rows.append(evidence(.color, color, id: garmentID, attribute: "color"))
            }
        }
        let profile = StylingDiversityProfile(
            coreGarmentIDs: Set(garments),
            silhouette: "",
            palette: "",
            materials: "",
            layering: "",
            styleDirection: "极简",
            evidence: rows
        )
        return StylingCandidate(
            id: id,
            garmentIDs: garments,
            styleDirection: "极简",
            diversityProfile: profile
        )
    }

    private func evaluation(
        _ id: String,
        score: Double,
        eligible: Bool = true,
        feedbackEvidence: [StylingFeedbackEvaluationEvidence]? = nil
    ) -> StylingEvaluation {
        let weights = StylingWeights()
        let totalWeight = weights.values.values.reduce(0, +)
        let feedbackContribution = (feedbackEvidence ?? []).reduce(0.0) { total, item in
            total + item.scoreDelta * (weights.values[item.dimension] ?? 0)
        }
        let weightedScore = totalWeight > 0 ? score + feedbackContribution / totalWeight : score
        return StylingEvaluation(
            candidateID: id,
            findings: eligible ? [] : [StylingConstraintFinding(
                id: "hard-block",
                severity: .hard,
                code: "hard-block",
                message: "不满足硬约束",
                affectedGarmentIDs: [],
                canBeResolvedByTransformation: false
            )],
            dimensionScores: [],
            weightedScore: weightedScore,
            confidence: 1,
            revisionSuggestions: [],
            feedbackEvidence: feedbackEvidence
        )
    }

    @Test func hardIneligibleCandidateNeverEntersDiversitySelection() {
        let good = candidate("good", garments: ["top-a", "bottom-a"], color: "#FFFFFF")
        let blocked = candidate("blocked", garments: ["top-b", "bottom-b"], color: "#000000")
        let result = StylingCandidateRanker().rank(
            [good, blocked],
            evaluations: [evaluation("good", score: 80), evaluation("blocked", score: 100, eligible: false)],
            request: StylingRequest(requestedLookCount: 2),
            weights: StylingWeights()
        )
        #expect(result.map(\.id) == ["good"])
    }

    @Test func diversityCannotPromoteCandidateOutsideQualityProtectionWindow() {
        let best = candidate("best", garments: ["top-a", "bottom-a"], color: "#FFFFFF")
        let novelButWeak = candidate("novel", garments: ["top-b", "bottom-b"], color: "#000000")
        let result = StylingCandidateRanker().rank(
            [novelButWeak, best],
            evaluations: [evaluation("novel", score: 77.4), evaluation("best", score: 80)],
            request: StylingRequest(requestedLookCount: 2),
            weights: StylingWeights()
        )
        #expect(result.first?.id == "best")
    }

    @Test func evidenceBackedDiversityCanArbitrateWithinNarrowQualityWindow() {
        let first = candidate("first", garments: ["top-a", "bottom-a"], color: "#FFFFFF")
        let nearDuplicate = candidate("a-near", garments: ["top-b", "bottom-b"], color: "#FDFDFD")
        let distinct = candidate("z-distinct", garments: ["top-c", "bottom-c"], color: "#000000")
        let result = StylingCandidateRanker().rank(
            [first, nearDuplicate, distinct],
            evaluations: [
                evaluation("first", score: 90),
                evaluation("a-near", score: 89.8),
                evaluation("z-distinct", score: 89.8)
            ],
            request: StylingRequest(requestedLookCount: 3),
            weights: StylingWeights()
        )
        #expect(result.map(\.id).first == "first")
        #expect(result.count == 3)
        #expect(result[1].id == "z-distinct")
    }

    @Test func unknownDiversityEvidenceDoesNotApplyCoveragePenalty() {
        let first = StylingCandidate(id: "first", garmentIDs: ["top-a", "bottom-a"], styleDirection: "极简")
        let second = StylingCandidate(id: "second", garmentIDs: ["top-b", "bottom-b"], styleDirection: "街头")
        let result = StylingCandidateRanker().rankWithAudit(
            [first, second],
            evaluations: [evaluation("first", score: 90), evaluation("second", score: 90)],
            request: StylingRequest(requestedLookCount: 2),
            weights: StylingWeights()
        )
        #expect(result.candidates.map(\.id) == ["first", "second"])
        #expect(!result.audit.adjustments.contains { $0.kind == .diversity })
    }

    @Test func coverageAdjustmentIsBoundedAndAuditable() {
        let first = candidate("first", garments: ["top-a", "bottom-a"], color: "#FFFFFF")
        let second = candidate("second", garments: ["top-b", "bottom-b"], color: "#FDFDFD")
        let result = StylingCandidateRanker().rankWithAudit(
            [first, second],
            evaluations: [evaluation("first", score: 90), evaluation("second", score: 90)],
            request: StylingRequest(requestedLookCount: 2),
            weights: StylingWeights()
        )
        let adjustment = result.audit.adjustments.first { $0.kind == .diversity && $0.candidateID == "second" }
        #expect(adjustment != nil)
        #expect((adjustment?.amount ?? 0) > 0)
        #expect((adjustment?.amount ?? 0) <= 1.0)
        #expect(result.audit.orderedCandidateIDs == result.candidates.map(\.id))
    }

    @Test func insufficientOrUnknownDiversityEvidenceDoesNotStopSelection() {
        let one = StylingCandidate(id: "one", garmentIDs: ["same-top", "same-bottom"], styleDirection: "极简")
        let two = StylingCandidate(id: "two", garmentIDs: ["same-top", "same-bottom"], styleDirection: "极简")
        let three = StylingCandidate(id: "three", garmentIDs: ["same-top", "same-bottom"], styleDirection: "极简")
        let result = StylingCandidateRanker().rank(
            [one, two, three],
            evaluations: [evaluation("one", score: 90), evaluation("two", score: 90), evaluation("three", score: 90)],
            request: StylingRequest(requestedLookCount: 3),
            weights: StylingWeights()
        )
        #expect(result.count == 3)
        #expect(result.map(\.id) == ["one", "three", "two"])
    }

    @Test func identicalInputsProduceStableOrderAndRespectRequestedCount() {
        let items = [
            candidate("z", garments: ["top-z", "bottom-z"], color: "#333333"),
            candidate("a", garments: ["top-a", "bottom-a"], color: "#FFFFFF"),
            candidate("m", garments: ["top-m", "bottom-m"], color: "#777777")
        ]
        let evaluations = items.map { evaluation($0.id, score: 90) }
        let request = StylingRequest(requestedLookCount: 2)
        let ranker = StylingCandidateRanker()
        let first = ranker.rank(items, evaluations: evaluations, request: request, weights: StylingWeights())
        let second = ranker.rank(items, evaluations: evaluations, request: request, weights: StylingWeights())
        #expect(first.map(\.id) == second.map(\.id))
        #expect(first.count == 2)
    }

    @Test func emptyCandidatePoolReturnsEmptySelectionAndAudit() {
        let result = StylingCandidateRanker().rankWithAudit(
            [],
            evaluations: [],
            request: StylingRequest(requestedLookCount: 5),
            weights: StylingWeights()
        )
        #expect(result.candidates.isEmpty)
        #expect(result.audit.orderedCandidateIDs.isEmpty)
        #expect(result.audit.adjustments.isEmpty)
    }

    @Test func equalScoresUseStableCandidateIDTieBreakWithoutDiversityEvidence() {
        let candidates = [
            StylingCandidate(id: "z-look", garmentIDs: ["top-z", "bottom-z"], styleDirection: "方向Z"),
            StylingCandidate(id: "a-look", garmentIDs: ["top-a", "bottom-a"], styleDirection: "方向A"),
            StylingCandidate(id: "m-look", garmentIDs: ["top-m", "bottom-m"], styleDirection: "方向M")
        ]
        let evaluations = candidates.map { evaluation($0.id, score: 80) }
        let ranker = StylingCandidateRanker()
        let first = ranker.rank(
            candidates, evaluations: evaluations,
            request: StylingRequest(requestedLookCount: 3), weights: StylingWeights()
        )
        let second = ranker.rank(
            candidates.reversed(), evaluations: evaluations.reversed(),
            request: StylingRequest(requestedLookCount: 3), weights: StylingWeights()
        )
        #expect(first.map(\.id) == ["a-look", "m-look", "z-look"])
        #expect(second.map(\.id) == first.map(\.id))
    }

    @Test func rankingNeverExceedsExistingFiveLookRequestCap() {
        let candidates = (0..<8).map { index in
            StylingCandidate(
                id: "look-\(index)",
                garmentIDs: ["top-\(index)", "bottom-\(index)"],
                styleDirection: "方向\(index)"
            )
        }
        let evaluations = candidates.map { evaluation($0.id, score: 80) }
        let result = StylingCandidateRanker().rank(
            candidates,
            evaluations: evaluations,
            request: StylingRequest(requestedLookCount: 99),
            weights: StylingWeights()
        )
        #expect(result.count == 5)
        #expect(Set(result.map(\.id)).count == result.count)
    }

    @Test func auditUsesSameSelectedOrderAndRecordsContinuousDiversityAdjustment() {
        let first = candidate("first", garments: ["top-a", "bottom-a"], color: "#FFFFFF")
        let second = candidate("second", garments: ["top-b", "bottom-b"], color: "#000000")
        let result = StylingCandidateRanker().rankWithAudit(
            [first, second],
            evaluations: [evaluation("first", score: 90), evaluation("second", score: 90)],
            request: StylingRequest(requestedLookCount: 2),
            weights: StylingWeights()
        )
        #expect(result.audit.orderedCandidateIDs == result.candidates.map(\.id))
        #expect(result.audit.adjustments.contains { $0.kind == .diversity && $0.candidateID == "second" })
    }

    private func feedbackEvidence(_ id: String, delta: Double) -> StylingFeedbackEvaluationEvidence {
        StylingFeedbackEvaluationEvidence(
            id: "feedback-\(id)",
            feedbackIDs: [id],
            target: StylingFeedbackTarget(level: .style, identifier: "极简"),
            dimension: .personalStyle,
            scene: "通勤",
            occurredAt: Date(timeIntervalSince1970: 1_800_000_000),
            confidence: 1,
            scoreDelta: delta,
            explanation: "测试用独立反馈证据"
        )
    }

    @Test func negativePreferenceAppliesOnlyABoundedSoftPenaltyInsideQualityBand() {
        let liked = candidate("a-liked", garments: ["top-a", "bottom-a"], color: "#FFFFFF")
        let disliked = candidate("b-disliked", garments: ["top-b", "bottom-b"], color: "#000000")
        let result = StylingCandidateRanker().rankWithAudit(
            [disliked, liked],
            evaluations: [
                evaluation("a-liked", score: 90, feedbackEvidence: [feedbackEvidence("positive", delta: 1.5)]),
                evaluation("b-disliked", score: 90, feedbackEvidence: [feedbackEvidence("negative", delta: -1.5)])
            ],
            request: StylingRequest(requestedLookCount: 2),
            weights: StylingWeights()
        )
        #expect(result.candidates.map(\.id).first == "a-liked")
        let adjustment = result.audit.adjustments.first {
            $0.kind == .feedbackPreference && $0.candidateID == "b-disliked"
        }
        #expect(adjustment != nil)
        #expect((adjustment?.amount ?? 0) > 0)
        #expect((adjustment?.amount ?? 0) <= 0.25)
        #expect(adjustment?.reason.contains("正向偏好不产生排序奖励") == true)
        #expect(adjustment?.reason.contains("\\(") == false)
        #expect(adjustment?.reason.contains("0.25") == true)
    }

    @Test func positivePreferenceDoesNotCreateAnAdditiveRankingReward() {
        let first = candidate("a-first", garments: ["top-a", "bottom-a"], color: "#FFFFFF")
        let positivelyPreferred = candidate("b-preferred", garments: ["top-b", "bottom-b"], color: "#000000")
        let result = StylingCandidateRanker().rankWithAudit(
            [positivelyPreferred, first],
            evaluations: [
                evaluation("a-first", score: 90),
                evaluation("b-preferred", score: 90, feedbackEvidence: [feedbackEvidence("positive", delta: 1.5)])
            ],
            request: StylingRequest(requestedLookCount: 2),
            weights: StylingWeights()
        )
        #expect(result.candidates.map(\.id) == ["a-first", "b-preferred"])
        #expect(!result.audit.adjustments.contains {
            $0.kind == .feedbackPreference && $0.candidateID == "b-preferred"
        })
    }

    @Test func feedbackAndDiversityRemainSeparateAndFeedbackIsAppliedFirst() {
        let first = candidate("a-first", garments: ["top-a", "bottom-a"], color: "#FFFFFF")
        let second = candidate("b-second", garments: ["top-b", "bottom-b"], color: "#FDFDFD")
        let result = StylingCandidateRanker().rankWithAudit(
            [first, second],
            evaluations: [
                evaluation("a-first", score: 90),
                evaluation("b-second", score: 90, feedbackEvidence: [feedbackEvidence("negative", delta: -1.5)])
            ],
            request: StylingRequest(requestedLookCount: 2),
            weights: StylingWeights()
        )
        let feedbackIndex = result.audit.adjustments.firstIndex {
            $0.candidateID == "b-second" && $0.kind == .feedbackPreference
        }
        let diversityIndex = result.audit.adjustments.firstIndex {
            $0.candidateID == "b-second" && $0.kind == .diversity
        }
        #expect(feedbackIndex != nil)
        #expect(diversityIndex != nil)
        #expect((feedbackIndex ?? Int.max) < (diversityIndex ?? Int.min))
        #expect(result.audit.adjustments[feedbackIndex ?? 0].amount <= 0.25)
        #expect(result.audit.adjustments[diversityIndex ?? 0].amount <= 0.25)
    }

    @Test func feedbackCannotPromoteACandidateOutsideRuleQualityBand() {
        let best = candidate("a-best", garments: ["top-a", "bottom-a"], color: "#FFFFFF")
        let middle = candidate("b-middle", garments: ["top-b", "bottom-b"], color: "#777777")
        let weak = candidate("c-weak", garments: ["top-c", "bottom-c"], color: "#000000")
        let result = StylingCandidateRanker().rankWithAudit(
            [weak, middle, best],
            evaluations: [
                evaluation("a-best", score: 90),
                evaluation("b-middle", score: 87.5),
                evaluation("c-weak", score: 84.9, feedbackEvidence: [feedbackEvidence("negative", delta: -1.5)])
            ],
            request: StylingRequest(requestedLookCount: 2),
            weights: StylingWeights()
        )
        #expect(result.candidates.map(\.id) == ["a-best", "b-middle"])
        #expect(!result.audit.adjustments.contains {
            $0.candidateID == "c-weak" && $0.kind == .feedbackPreference
        })
    }

    @Test func hardConstraintCannotBeOverriddenByPositiveOrNegativeFeedback() {
        let legal = candidate("legal", garments: ["top-a", "bottom-a"], color: "#FFFFFF")
        let blocked = candidate("blocked-by-hard-rule", garments: ["top-b", "bottom-b"], color: "#000000")
        let result = StylingCandidateRanker().rankWithAudit(
            [blocked, legal],
            evaluations: [
                evaluation("legal", score: 80),
                evaluation(
                    "blocked-by-hard-rule",
                    score: 100,
                    eligible: false,
                    feedbackEvidence: [feedbackEvidence("positive", delta: 1.5), feedbackEvidence("negative", delta: -1.5)]
                )
            ],
            request: StylingRequest(requestedLookCount: 2),
            weights: StylingWeights()
        )
        #expect(result.candidates.map(\.id) == ["legal"])
        #expect(!result.audit.adjustments.contains {
            $0.candidateID == "blocked-by-hard-rule" && $0.kind == .feedbackPreference
        })
    }

    @Test func boundedTopKScanPreservesStableGreedyOrderAcrossLargeCandidatePools() {
        let candidates = (0..<64).map { index in
            StylingCandidate(
                id: String(format: "look-%02d", index),
                garmentIDs: ["top-" + String(index), "bottom-" + String(index)],
                styleDirection: "方向" + String(index)
            )
        }
        let evaluations = candidates.enumerated().map { index, item in
            evaluation(item.id, score: 100 - Double(index / 2))
        }
        let request = StylingRequest(requestedLookCount: 5)
        let ranker = StylingCandidateRanker()

        let forward = ranker.rank(
            candidates,
            evaluations: evaluations,
            request: request,
            weights: StylingWeights()
        )
        let reversed = ranker.rank(
            candidates.reversed(),
            evaluations: evaluations.reversed(),
            request: request,
            weights: StylingWeights()
        )

        #expect(forward.map(\.id) == ["look-00", "look-01", "look-02", "look-03", "look-04"])
        #expect(reversed.map(\.id) == forward.map(\.id))
        #expect(forward.count == 5)
        #expect(Set(forward.map(\.id)).count == 5)
    }


}


extension StylingDiversityRankingTests {
    @Test func feedbackPenaltyUsesInclusiveQualityProtectionWindowBoundary() {
        func result(subjectScore: Double) -> StylingRankingResult {
            let best = StylingCandidate(id: "best-quality", garmentIDs: ["best-top", "best-bottom"], styleDirection: "极简")
            let subject = StylingCandidate(id: "boundary-subject", garmentIDs: ["subject-top", "subject-bottom"], styleDirection: "通勤")
            let feedback = StylingFeedbackEvaluationEvidence(
                id: "feedback-boundary", feedbackIDs: ["feedback-boundary"],
                target: StylingFeedbackTarget(level: .style, identifier: "通勤"),
                dimension: .personalStyle, scene: "通勤",
                occurredAt: Date(timeIntervalSince1970: 1_800_000_000),
                confidence: 1, scoreDelta: -1.5, explanation: "negative preference fixture"
            )
            let request = StylingRequest(recentOutfitSignatures: [best.signature], requestedLookCount: 1)
            return StylingCandidateRanker(recentRepeatPenalty: 100).rankWithAudit(
                [best, subject],
                evaluations: [
                    evaluation("best-quality", score: 80),
                    evaluation("boundary-subject", score: subjectScore, feedbackEvidence: [feedback])
                ],
                request: request,
                weights: StylingWeights()
            )
        }

        let lowerBound = 80.0 - 2.5
        let exactlyAtBoundary = result(subjectScore: lowerBound)
        #expect(exactlyAtBoundary.candidates.map(\.id) == ["boundary-subject"])
        #expect(exactlyAtBoundary.audit.adjustments.contains {
            $0.candidateID == "boundary-subject" && $0.kind == .feedbackPreference && $0.amount == 0.25
        })

        let justBelowBoundary = result(subjectScore: lowerBound - 0.01)
        #expect(justBelowBoundary.candidates.map(\.id) == ["boundary-subject"])
        #expect(!justBelowBoundary.audit.adjustments.contains {
            $0.candidateID == "boundary-subject" && $0.kind == .feedbackPreference
        })

        let justAboveBoundary = result(subjectScore: lowerBound + 0.01)
        #expect(justAboveBoundary.candidates.map(\.id) == ["boundary-subject"])
        #expect(justAboveBoundary.audit.adjustments.contains {
            $0.candidateID == "boundary-subject" && $0.kind == .feedbackPreference && $0.amount == 0.25
        })
    }

    @Test func feedbackPenaltyIgnoresMutatedScoreDeltaOutsideGeneratedRange() {
        func penalty(for delta: Double) -> Double? {
            let look = candidate("feedback-range-look", garments: ["top-range", "bottom-range"])
            var report = evaluation(
                "feedback-range-look",
                score: 90,
                feedbackEvidence: [feedbackEvidence("range-event", delta: -1.5)]
            )
            var mutated = report.feedbackEvidence![0]
            mutated.scoreDelta = delta
            report.feedbackEvidence = [mutated]

            let result = StylingCandidateRanker().rankWithAudit(
                [look],
                evaluations: [report],
                request: StylingRequest(requestedLookCount: 1),
                weights: StylingWeights()
            )
            return result.audit.adjustments.first {
                $0.kind == .feedbackPreference && $0.candidateID == look.id
            }?.amount
        }

        let boundaryPenalty = penalty(for: -1.5)
        #expect(boundaryPenalty != nil)
        #expect((boundaryPenalty ?? 0) > 0)
        #expect((boundaryPenalty ?? 0) <= 0.25)
        #expect(penalty(for: -1.5001) == nil)
        #expect(penalty(for: -10) == nil)
        #expect(penalty(for: .nan) == nil)
        #expect(penalty(for: -.infinity) == nil)
    }
}
