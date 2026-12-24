import Foundation
import Testing
@testable import StylingCore

struct StylingRankingFactReuseTests {
    private func rankingCandidate(_ id: String, garments: [String], style: String = "minimal") -> StylingCandidate {
        StylingCandidate(id: id, garmentIDs: garments, styleDirection: style)
    }

    private func rankingEvaluation(_ id: String, score: Double = 80) -> StylingEvaluation {
        StylingEvaluation(
            candidateID: id, findings: [], dimensionScores: [],
            weightedScore: score, confidence: 1, revisionSuggestions: []
        )
    }

    @Test func nineHundredCandidatesFiveLooksPreserveStableLexicalOrder() {
        let candidates = (0..<900).map { index in
            rankingCandidate(String(format: "look-%04d", index), garments: ["top-\\(index)", "bottom-\\(index)"])
        }
        let evaluations = candidates.map { rankingEvaluation($0.id) }
        let result = StylingCandidateRanker().rank(
            candidates, evaluations: evaluations,
            request: StylingRequest(requestedLookCount: 5), weights: StylingWeights()
        )
        #expect(result.map(\\.id) == ["look-0000", "look-0001", "look-0002", "look-0003", "look-0004"])
        #expect(result.count == 5)
    }

    @Test func cachedDiversityFeatureSnapshotMatchesProfileComparisonExactly() {
        func row(_ id: String, _ dimension: StylingDiversityDimension, _ value: String, _ attribute: String) -> StylingDiversityEvidence {
            StylingDiversityEvidence(
                id: id, dimension: dimension, value: value, garmentID: "top",
                attribute: attribute, source: "manual",
                confirmationState: "manually_confirmed", confidence: 1, originalItemID: "top"
            )
        }
        let profile = StylingDiversityProfile(
            coreGarmentIDs: ["top"], silhouette: "", palette: "", materials: "", layering: "",
            styleDirection: nil,
            evidence: [
                row("core", .coreGarments, StylingGarmentRole.top.rawValue, "identity"),
                row("layer", .layering, StylingGarmentRole.top.rawValue, "role"),
                row("color", .color, "#FFFFFF", "color")
            ]
        )
        let other = StylingDiversityProfile(
            coreGarmentIDs: ["top"], silhouette: "", palette: "", materials: "", layering: "",
            styleDirection: nil,
            evidence: [
                row("core-b", .coreGarments, StylingGarmentRole.top.rawValue, "identity"),
                row("layer-b", .layering, StylingGarmentRole.top.rawValue, "role"),
                row("color-b", .color, "#F5F5F5", "color")
            ]
        )
        let direct = StylingDiversitySimilarityCalculator.compare(profile, other)
        let cached = StylingDiversitySimilarityCalculator.compare(
            StylingDiversitySimilarityCalculator.makeSnapshot(profile),
            StylingDiversitySimilarityCalculator.makeSnapshot(other)
        )
        #expect(cached == direct)
        #expect(cached.coreItemDifference == direct.coreItemDifference)
        #expect(cached.colorDifference == direct.colorDifference)
        #expect(cached.evidenceCoverage == direct.evidenceCoverage)
    }

    @Test func reusableGarmentOverlapUsesTheSameSetBasedJaccardScore() {
        let first = rankingCandidate("a-first", garments: ["top-shared", "bottom-a", "shoe-shared"])
        let second = rankingCandidate("b-second", garments: ["top-shared", "bottom-b", "shoe-shared"])
        let reusable: Set<String> = ["shoe-shared"]
        let result = StylingCandidateRanker(reusableGarmentIDs: reusable).rankWithAudit(
            [first, second],
            evaluations: [rankingEvaluation(first.id), rankingEvaluation(second.id)],
            request: StylingRequest(requestedLookCount: 2), weights: StylingWeights()
        )
        let lhs = Set(first.garmentIDs).subtracting(reusable)
        let rhs = Set(second.garmentIDs).subtracting(reusable)
        let expectedRatio = Double(lhs.intersection(rhs).count) / Double(lhs.union(rhs).count)
        let expectedPenalty = max(0, expectedRatio * 0.22 * 100)
        let actual = result.audit.adjustments.first {
            $0.candidateID == second.id && $0.kind == .similarity
        }
        #expect(actual?.amount == expectedPenalty)
        #expect(actual?.comparedCandidateID == first.id)
    }

    @Test func rankingAuditRecordsRemainExactlyStableAcrossRepeatedRuns() {
        let first = rankingCandidate("a-first", garments: ["top-a", "bottom-a"])
        let second = rankingCandidate("b-second", garments: ["top-a", "bottom-b"])
        let evaluations = [rankingEvaluation(first.id), rankingEvaluation(second.id)]
        let request = StylingRequest(recentOutfitSignatures: [second.signature], requestedLookCount: 2)
        let ranker = StylingCandidateRanker()
        let left = ranker.rankWithAudit([first, second], evaluations: evaluations, request: request, weights: StylingWeights())
        let right = ranker.rankWithAudit([first, second], evaluations: evaluations, request: request, weights: StylingWeights())
        #expect(left.candidates.map(\\.id) == right.candidates.map(\\.id))
        #expect(left.audit.orderedCandidateIDs == right.audit.orderedCandidateIDs)
        #expect(left.audit.adjustments == right.audit.adjustments)
    }

    @Test func sameInputKeepsCandidateAndAuditOrderStableAcrossMultipleRuns() {
        let candidates = [
            rankingCandidate("z-look", garments: ["top-z", "bottom-z"], style: "relaxed"),
            rankingCandidate("a-look", garments: ["top-a", "bottom-a"], style: "minimal"),
            rankingCandidate("m-look", garments: ["top-m", "bottom-m"], style: "classic")
        ]
        let evaluations = candidates.map { rankingEvaluation($0.id) }
        let request = StylingRequest(requestedLookCount: 3)
        let ranker = StylingCandidateRanker()
        let runs = (0..<5).map { _ in
            ranker.rankWithAudit(candidates, evaluations: evaluations, request: request, weights: StylingWeights())
        }
        let expectedIDs = runs[0].candidates.map(\\.id)
        for result in runs.dropFirst() {
            #expect(result.candidates.map(\\.id) == expectedIDs)
            #expect(result.audit.orderedCandidateIDs == runs[0].audit.orderedCandidateIDs)
            #expect(result.audit.adjustments == runs[0].audit.adjustments)
        }
    }
}
