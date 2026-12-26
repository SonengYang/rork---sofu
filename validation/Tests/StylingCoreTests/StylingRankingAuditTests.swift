import Foundation
import Testing
@testable import StylingCore

struct StylingRankingAuditTests {
    @Test func rankingAuditExplainsEveryAppliedSelectionAdjustment() {
        let first = StylingCandidate(
            id: "first-look",
            garmentIDs: ["top-a", "bottom-a"],
            styleDirection: "极简",
            diversityProfile: StylingDiversityProfile(
                coreGarmentIDs: ["top-a", "bottom-a"],
                silhouette: "slim|straight",
                palette: "white|black",
                materials: "cotton|denim",
                layering: "one-layer"
            )
        )
        let second = StylingCandidate(
            id: "second-look",
            garmentIDs: ["top-b", "bottom-b"],
            styleDirection: "极简",
            diversityProfile: StylingDiversityProfile(
                coreGarmentIDs: ["top-b", "bottom-b"],
                silhouette: "loose|wide",
                palette: "blue|grey",
                materials: "linen|wool",
                layering: "two-layer"
            )
        )
        let evaluations = [
            StylingEvaluation(candidateID: first.id, findings: [], dimensionScores: [], weightedScore: 90, confidence: 0.9, revisionSuggestions: []),
            StylingEvaluation(candidateID: second.id, findings: [], dimensionScores: [], weightedScore: 80, confidence: 0.9, revisionSuggestions: [])
        ]
        let request = StylingRequest(
            recentOutfitSignatures: [second.signature],
            requestedLookCount: 2
        )

        let result = StylingCandidateRanker().rankWithAudit(
            [first, second],
            evaluations: evaluations,
            request: request,
            weights: StylingWeights()
        )

        #expect(result.candidates.map(\.id) == ["first-look", "second-look"])
        #expect(result.audit.orderedCandidateIDs == result.candidates.map(\.id))
        #expect(result.audit.adjustments.contains { $0.candidateID == "second-look" && $0.kind == .recentRepeat && $0.amount == 12 })
        #expect(result.audit.adjustments.contains { $0.candidateID == "second-look" && $0.kind == .repeatedStyleDirection && $0.amount == 4 })
        #expect(result.audit.adjustments.allSatisfy { !$0.reason.isEmpty })
        #expect(result.audit.adjustments.allSatisfy { adjustment in result.candidates.contains(where: { $0.id == adjustment.candidateID }) })
    }

    @Test func endToEndSceneRecommendationCarriesScoresReasonsAndRankingAudit() async throws {
        let garments = [
            StylingGarment(
                id: "top-short", name: "短款白衬衫", role: .top,
                colorHex: "#FFFFFF", colorFamily: "白", styleCues: ["极简"],
                fit: "slim", length: "short", fabric: "棉", materialFeel: "挺括",
                formality: 3
            ),
            StylingGarment(
                id: "top-loose", name: "宽松蓝衬衫", role: .top,
                colorHex: "#6688AA", colorFamily: "蓝", styleCues: ["极简"],
                fit: "loose", length: "long", fabric: "棉", materialFeel: "挺括",
                formality: 3
            ),
            StylingGarment(
                id: "bottom-high", name: "高腰直筒裤", role: .bottom,
                colorHex: "#222222", colorFamily: "黑", silhouette: "straight",
                fit: "regular", fabric: "牛仔", materialFeel: "挺括", waistRise: "high",
                formality: 3
            ),
            StylingGarment(
                id: "bottom-wide", name: "宽腿长裤", role: .bottom,
                colorHex: "#777777", colorFamily: "灰", silhouette: "wide",
                fit: "loose", fabric: "羊毛", materialFeel: "挺括", waistRise: "mid",
                formality: 3
            ),
            StylingGarment(
                id: "daily-shoes", name: "日常皮鞋", role: .shoes,
                colorFamily: "黑", formality: 3
            )
        ]
        let preferences = StylingPreferenceProfile(preferredStyleFamilies: ["极简"])
        let body = BodyProportionProfile(
            torsoToLegs: 0.74,
            shoulderToHip: 1.1,
            confidence: 0.88
        )
        let evidence = StylingSceneFieldEvidence(source: .weatherAPI, confidence: 0.92)
        let environment = StylingSceneEnvironment(
            occasion: StylingOccasionContext(
                name: "工作日通勤",
                category: .commute,
                formalityTarget: 3,
                evidence: StylingSceneFieldEvidence(source: .userSelected, confidence: 1)
            ),
            venue: StylingVenueContext(
                venueType: "办公室",
                category: .office,
                indoorOutdoor: .indoor,
                evidence: StylingSceneFieldEvidence(source: .userSelected, confidence: 1)
            ),
            weather: StylingSceneWeather(
                feelsLikeRange: StylingTemperatureRange(minimumCelsius: 15, maximumCelsius: 21),
                humidityPercent: 70,
                precipitation: StylingPrecipitation(probabilityPercent: 20, isRaining: false),
                fieldEvidence: [
                    "feelsLikeRange": evidence,
                    "humidityPercent": evidence,
                    "precipitation": evidence
                ]
            ),
            season: StylingSeasonContext(season: .autumn),
            travel: StylingTravelContext(
                commuteMode: .publicTransit,
                activityLevel: .lightMovement,
                expectedOutdoorExposureMinutes: 20,
                evidence: ["expectedOutdoorExposureMinutes": StylingSceneFieldEvidence(source: .userSelected, confidence: 1)]
            )
        )
        let baseRequest = StylingRequest(requestID: "scene-ranking-e2e", requestedLookCount: 3)
        let generated = try await StylingCandidateGenerator().generate(
            garments: garments,
            preferences: preferences,
            body: body,
            request: baseRequest,
            principles: []
        )
        #expect(generated.count >= 2)

        let request = StylingSceneEnvironmentAdapter.applying(
            environment,
            to: StylingRequest(
                requestID: "scene-ranking-e2e",
                recentOutfitSignatures: [generated[0].signature],
                requestedLookCount: 3
            )
        )
        let result = try await StylingEngine().recommend(
            garments: garments,
            preferences: preferences,
            body: body,
            request: request
        )

        #expect(!result.candidates.isEmpty)
        #expect(result.candidates.count == result.evaluations.count)
        let selectedIDs = result.candidates.map { candidate in candidate.id }
        #expect(result.rankingAudit?.orderedCandidateIDs == selectedIDs)
        let auditAdjustmentsAreTraceable = result.rankingAudit?.adjustments.allSatisfy { adjustment in
            result.candidates.contains(where: { candidate in candidate.id == adjustment.candidateID })
                && !adjustment.reason.isEmpty
        } ?? false
        #expect(auditAdjustmentsAreTraceable)

        guard let candidate = result.candidates.first,
              let evaluation = result.evaluations.first(where: { $0.candidateID == candidate.id }),
              let reasons = result.recommendationReasons?[candidate.id] else {
            Issue.record("Expected the selected candidate to carry an evaluation and evidence-backed reasons.")
            return
        }
        let dimensions = Set<StylingScoreDimension>(reasons.map { reason in reason.dimension })
        #expect(dimensions.contains(StylingScoreDimension.personalStyle))
        #expect(dimensions.contains(StylingScoreDimension.proportion))
        #expect(dimensions.contains(StylingScoreDimension.lifestyleFit))
        #expect(dimensions.contains(StylingScoreDimension.occasionFit))
        #expect(dimensions.contains(StylingScoreDimension.materialHarmony))
        for reason in reasons {
            let matched = evaluation.dimensionScores.first { $0.dimension == reason.dimension }
            if matched == nil || reason.score != matched!.score || reason.confidence != matched!.confidence
                || reason.explanation != matched!.explanation || reason.confidence < 0.5
                || reason.supportingGarmentIDs != candidate.garmentIDs {
                print("TASK10_REASON_DIAGNOSTIC kind=\(String(describing: reason.reasonKind)) dimension=\(reason.dimension.rawValue) score=\(reason.score) expectedScore=\(String(describing: matched?.score)) confidence=\(reason.confidence) expectedConfidence=\(String(describing: matched?.confidence)) explanationMatches=\(reason.explanation == matched?.explanation) garmentIDsMatch=\(reason.supportingGarmentIDs == candidate.garmentIDs) reasonGarments=\(reason.supportingGarmentIDs) candidateGarments=\(candidate.garmentIDs)")
            }
        }
        #expect(reasons.allSatisfy { reason in
            guard let score = evaluation.dimensionScores.first(where: { $0.dimension == reason.dimension }) else { return false }
            return reason.score == score.score
                && reason.confidence == score.confidence
                && reason.explanation == score.explanation
                && reason.confidence >= 0.5
                && reason.supportingGarmentIDs == candidate.garmentIDs
        })
    }

    @Test func missingBodyAndSceneEvidenceStayNeutralAndDoNotProduceUnsupportedReasons() async throws {
        let garments = [
            StylingGarment(id: "plain-top", name: "基础上衣", role: .top, styleCues: ["日常"]),
            StylingGarment(id: "plain-bottom", name: "基础裤装", role: .bottom),
            StylingGarment(id: "plain-shoes", name: "日常鞋", role: .shoes)
        ]
        let environment = StylingSceneEnvironment(
            occasion: StylingOccasionContext(name: "未知场合"),
            weather: StylingSceneWeather(humidityPercent: 99)
        )
        let request = StylingSceneEnvironmentAdapter.applying(environment, to: StylingRequest(requestedLookCount: 1))
        let result = try await StylingEngine().recommend(
            garments: garments,
            preferences: StylingPreferenceProfile(),
            body: nil,
            request: request
        )

        guard let candidate = result.candidates.first,
              let evaluation = result.evaluations.first(where: { $0.candidateID == candidate.id }) else {
            Issue.record("Expected a neutral fallback candidate from the available wardrobe.")
            return
        }
        let proportion = evaluation.dimensionScores.first { $0.dimension == .proportion }
        let lifestyle = evaluation.dimensionScores.first { $0.dimension == .lifestyleFit }
        let occasion = evaluation.dimensionScores.first { $0.dimension == .occasionFit }
        #expect(proportion?.confidence == 0.25)
        #expect(lifestyle?.confidence == 0.25)
        #expect(occasion?.confidence == 0.3)

        let reasons = result.recommendationReasons?[candidate.id] ?? []
        #expect(!reasons.contains { $0.dimension == .proportion })
        #expect(!reasons.contains { $0.dimension == .lifestyleFit })
        #expect(!reasons.contains { $0.dimension == .occasionFit })
        #expect(reasons.allSatisfy { reason in
            evaluation.dimensionScores.contains(where: {
                $0.dimension == reason.dimension && $0.score == reason.score && $0.confidence == reason.confidence
            })
        })
    }
}


extension StylingRankingAuditTests {
    @Test func negativeRecentRepeatPenaltyIsClampedIdenticallyInSelectionAndAudit() {
        let first = StylingCandidate(
            id: "negative-repeat-first",
            garmentIDs: ["top-a", "bottom-a"],
            styleDirection: "极简"
        )
        let repeated = StylingCandidate(
            id: "negative-repeat-second",
            garmentIDs: ["top-b", "bottom-b"],
            styleDirection: "复古"
        )
        let evaluations = [
            StylingEvaluation(
                candidateID: first.id, findings: [], dimensionScores: [],
                weightedScore: 90, confidence: 0.9, revisionSuggestions: []
            ),
            StylingEvaluation(
                candidateID: repeated.id, findings: [], dimensionScores: [],
                weightedScore: 80, confidence: 0.9, revisionSuggestions: []
            )
        ]
        let request = StylingRequest(
            recentOutfitSignatures: [repeated.signature],
            requestedLookCount: 2
        )
        let baseline = StylingCandidateRanker().rankWithAudit(
            [first, repeated], evaluations: evaluations,
            request: request, weights: StylingWeights()
        )
        let negativePenalty = StylingCandidateRanker(recentRepeatPenalty: -5).rankWithAudit(
            [first, repeated], evaluations: evaluations,
            request: request, weights: StylingWeights()
        )
        let repeatAdjustment = negativePenalty.audit.adjustments.first {
            $0.candidateID == repeated.id && $0.kind == .recentRepeat
        }

        #expect(negativePenalty.candidates.map(\.id) == baseline.candidates.map(\.id))
        #expect(repeatAdjustment?.amount == 0)
        #expect(negativePenalty.audit.orderedCandidateIDs == negativePenalty.candidates.map(\.id))
    }
}


extension StylingRankingAuditTests {
    @Test func nonFiniteRankerConfigurationCannotCorruptSelectionScoresAndAudit() {
        let first = StylingCandidate(id: "rank-guard-a", garmentIDs: ["shared", "top-a"], styleDirection: "极简")
        let second = StylingCandidate(id: "rank-guard-b", garmentIDs: ["shared", "top-b"], styleDirection: "复古")
        let evaluations = [
            StylingEvaluation(candidateID: first.id, findings: [], dimensionScores: [], weightedScore: 90, confidence: 0.9, revisionSuggestions: []),
            StylingEvaluation(candidateID: second.id, findings: [], dimensionScores: [], weightedScore: 80, confidence: 0.9, revisionSuggestions: [])
        ]
        let request = StylingRequest(recentOutfitSignatures: [second.signature], requestedLookCount: 2)
        for invalid in [Double.nan, Double.infinity, -Double.infinity] {
            var ranker = StylingCandidateRanker()
            ranker.overlapPenalty = invalid
            ranker.recentRepeatPenalty = invalid
            ranker.qualityProtectionWindow = invalid
            ranker.maximumCoveragePenalty = invalid
            ranker.maximumFeedbackPenalty = invalid
            let result = ranker.rankWithAudit(
                [first, second], evaluations: evaluations, request: request, weights: StylingWeights()
            )
            #expect(result.candidates.map(\.id) == ["rank-guard-a", "rank-guard-b"])
            #expect(result.audit.adjustments.allSatisfy { $0.amount.isFinite })
            #expect(result.audit.adjustments.allSatisfy { !$0.reason.isEmpty })
        }
    }
}

extension StylingRankingAuditTests {
    @Test func finiteOutOfRangeWeightedScoresUseNeutralRankingFallback() {
        let invalidHigh = StylingCandidate(id: "rank-invalid-high", garmentIDs: ["top-a", "bottom-a"], styleDirection: "A")
        let invalidLow = StylingCandidate(id: "rank-invalid-low", garmentIDs: ["top-b", "bottom-b"], styleDirection: "B")
        let valid = StylingCandidate(id: "rank-valid", garmentIDs: ["top-c", "bottom-c"], styleDirection: "C")
        for invalidScore in [101.0, -1.0] {
            let evaluations = [
                StylingEvaluation(candidateID: invalidHigh.id, findings: [], dimensionScores: [], weightedScore: invalidScore, confidence: 0.9, revisionSuggestions: []),
                StylingEvaluation(candidateID: invalidLow.id, findings: [], dimensionScores: [], weightedScore: invalidScore, confidence: 0.9, revisionSuggestions: []),
                StylingEvaluation(candidateID: valid.id, findings: [], dimensionScores: [], weightedScore: 80, confidence: 0.9, revisionSuggestions: [])
            ]
            let selected = StylingCandidateRanker().rank([invalidHigh, invalidLow, valid], evaluations: evaluations, request: StylingRequest(requestedLookCount: 1), weights: StylingWeights())
            #expect(selected.map(\.id) == [valid.id])
        }
    }

    @Test func rankerFeedbackContributionIgnoresMutatedScoreDeltasOutsideOriginalRange() {
        let feedbackCandidate = StylingCandidate(id: "feedback-range-a", garmentIDs: ["top-a", "bottom-a"], styleDirection: "A")
        let comparisonCandidate = StylingCandidate(id: "feedback-range-b", garmentIDs: ["top-b", "bottom-b"], styleDirection: "B")
        func evaluation(_ candidate: StylingCandidate, score: Double, feedback: [StylingFeedbackEvaluationEvidence] = []) -> StylingEvaluation {
            StylingEvaluation(candidateID: candidate.id, findings: [], dimensionScores: [], weightedScore: score, confidence: 0.9, revisionSuggestions: [], feedbackEvidence: feedback)
        }
        let baseline = [evaluation(feedbackCandidate, score: 80.1), evaluation(comparisonCandidate, score: 80.0)]
        let baselineOrder = StylingCandidateRanker().rank([feedbackCandidate, comparisonCandidate], evaluations: baseline, request: StylingRequest(requestedLookCount: 2), weights: StylingWeights()).map(\.id)
        #expect(baselineOrder.first == feedbackCandidate.id)
        let mutatedEvidence = StylingFeedbackEvaluationEvidence(id: "mutated-out-of-range", feedbackIDs: ["mutated-event"], target: StylingFeedbackTarget(level: .style, identifier: "A"), dimension: .personalStyle, scene: "通勤", occurredAt: Date(), confidence: 0.9, scoreDelta: 1.5001, explanation: "mutated")
        let mutated = [evaluation(feedbackCandidate, score: 80.1, feedback: [mutatedEvidence]), evaluation(comparisonCandidate, score: 80.0)]
        let order = StylingCandidateRanker().rank([feedbackCandidate, comparisonCandidate], evaluations: mutated, request: StylingRequest(requestedLookCount: 2), weights: StylingWeights()).map(\.id)
        #expect(order == baselineOrder)
    }
}
