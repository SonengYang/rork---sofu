import Foundation
import Testing
@testable import StylingCore

/// Measurement-only baseline. No elapsed-time assertions or CI performance gates.
/// Results are emitted to the Swift test log as median/max milliseconds.
struct StylingPerformanceBaselineTests {
    private struct TimingSummary {
        let medianMilliseconds: Double
        let maximumMilliseconds: Double
    }

    private func summarize(_ nanoseconds: [UInt64]) -> TimingSummary {
        let sorted = nanoseconds.sorted()
        let median: Double
        if sorted.isEmpty {
            median = 0
        } else if sorted.count.isMultiple(of: 2) {
            median = (Double(sorted[sorted.count / 2 - 1]) + Double(sorted[sorted.count / 2])) / 2_000_000
        } else {
            median = Double(sorted[sorted.count / 2]) / 1_000_000
        }
        return TimingSummary(
            medianMilliseconds: median,
            maximumMilliseconds: Double(sorted.last ?? 0) / 1_000_000
        )
    }

    private func measure(
        repetitions: Int,
        operation: () async throws -> Void
    ) async throws -> TimingSummary {
        var samples: [UInt64] = []
        for _ in 0..<repetitions {
            let start = DispatchTime.now().uptimeNanoseconds
            try await operation()
            samples.append(DispatchTime.now().uptimeNanoseconds - start)
        }
        return summarize(samples)
    }

    private func wardrobe(count: Int) -> [StylingGarment] {
        let roles: [StylingGarmentRole] = [
            .top, .bottom, .outerwear, .shoes, .bag, .accessory, .onePiece
        ]
        return (0..<count).map { index in
            StylingGarment(
                id: "perf-garment-\(index)",
                name: "基准单品\(index)",
                role: roles[index % roles.count],
                isOwned: true
            )
        }
    }

    private func feedbackEvents(count: Int, asOf: Date) -> [StylingFeedbackEvent] {
        let base = asOf.addingTimeInterval(-86_400)
        return (0..<count).map { index in
            // Distinct semantic targets exercise the full duplicate-search path.
            StylingFeedbackEvent(
                feedbackID: "perf-feedback-\(index)",
                userID: "performance-baseline-user",
                candidateID: "perf-candidate-\(index)",
                outfitSignature: "perf-outfit-\(index)",
                garmentIDs: ["perf-garment-\(index % 500)"],
                action: .liked,
                target: StylingFeedbackTarget(level: .style, identifier: "style-\(index)"),
                context: StylingFeedbackContext(lifestyle: StylingLifestyleContext(occasion: "日常")),
                occurredAt: base.addingTimeInterval(Double(index) * 5),
                confidence: 0.8
            )
        }
    }

    @Test func emitsStageTimingsForLargeWardrobesCandidateBudgetsAndFeedbackVolumes() async throws {
        let repetitions = 3
        let requestedLookCounts = [1, 3, 5]
        let candidateBudgets = [120, 180, 900]
        let wardrobeSizes = [50, 200, 500]
        let preferences = StylingPreferenceProfile(
            preferredStyleFamilies: ["日常", "Cityboy", "Cleanfit"]
        )
        let requestBase = StylingRequest()
        let body: BodyProportionProfile? = nil
        let principles: [StylePrinciple] = []
        let evaluator = StylingRuleEvaluator()
        let weights = StylingWeights()

        print("PERF_BASELINE_BEGIN repetitions=\(repetitions) wardrobes=\(wardrobeSizes) budgets=\(candidateBudgets) requestedLooks=\(requestedLookCounts)")

        for wardrobeSize in wardrobeSizes {
            let garments = wardrobe(count: wardrobeSize)
            let byID = Dictionary(uniqueKeysWithValues: garments.map { ($0.id, $0) })

            for budget in candidateBudgets {
                var generatedCandidates: [StylingCandidate] = []
                let generator = StylingCandidateGenerator(maximumCandidates: budget)
                let generationTiming = try await measure(repetitions: repetitions) {
                    generatedCandidates = try await generator.generate(
                        garments: garments,
                        preferences: preferences,
                        body: body,
                        request: requestBase,
                        principles: principles
                    )
                }

                #expect(!generatedCandidates.isEmpty)
                #expect(generatedCandidates.count <= budget)
                let coveredGarmentIDs = Set(generatedCandidates.flatMap(\.garmentIDs))
                let coveredRoles = Set(coveredGarmentIDs.compactMap { byID[$0]?.role.rawValue })
                print(
                    "PERF_STAGE stage=candidate_generation wardrobe=\(wardrobeSize) budget=\(budget) " +
                    "median_ms=\(String(format: "%.3f", generationTiming.medianMilliseconds)) " +
                    "max_ms=\(String(format: "%.3f", generationTiming.maximumMilliseconds)) " +
                    "candidate_count=\(generatedCandidates.count) " +
                    "covered_garments=\(coveredGarmentIDs.count) covered_roles=\(coveredRoles.sorted())"
                )

                var evaluations: [StylingEvaluation] = []
                let evaluationTiming = try await measure(repetitions: repetitions) {
                    let evaluationContext = StylingRuleEvaluationContext(garments: garments)
                    var current: [StylingEvaluation] = []
                    current.reserveCapacity(generatedCandidates.count)
                    for candidate in generatedCandidates {
                        current.append(try await evaluator.evaluate(
                            candidate,
                            garments: garments,
                            preferences: preferences,
                            body: body,
                            request: requestBase,
                            context: evaluationContext
                        ))
                    }
                    evaluations = current
                }
                #expect(evaluations.count == generatedCandidates.count)
                print(
                    "PERF_STAGE stage=evaluation wardrobe=\(wardrobeSize) budget=\(budget) " +
                    "median_ms=\(String(format: "%.3f", evaluationTiming.medianMilliseconds)) " +
                    "max_ms=\(String(format: "%.3f", evaluationTiming.maximumMilliseconds)) " +
                    "candidate_count=\(generatedCandidates.count) evaluation_calls=\(evaluations.count)"
                )

                for requestedCount in requestedLookCounts {
                    let rankingRequest = StylingRequest(requestedLookCount: requestedCount)
                    let ranker = StylingCandidateRanker(
                        reusableGarmentIDs: Set(garments.filter {
                            [.shoes, .bag, .accessory].contains($0.role)
                        }.map(\.id))
                    )
                    var ranked: [StylingCandidate] = []
                    let rankingTiming = try await measure(repetitions: repetitions) {
                        ranked = ranker.rank(
                            generatedCandidates,
                            evaluations: evaluations,
                            request: rankingRequest,
                            weights: weights
                        )
                    }
                    #expect(ranked.count <= requestedCount)
                    let comparisonUpperBoundEstimate = requestedCount
                        * generatedCandidates.count
                        * max(1, Int(ceil(log2(Double(max(2, generatedCandidates.count))))))
                    print(
                        "PERF_STAGE stage=ranking wardrobe=\(wardrobeSize) budget=\(budget) requested=\(requestedCount) " +
                        "median_ms=\(String(format: "%.3f", rankingTiming.medianMilliseconds)) " +
                        "max_ms=\(String(format: "%.3f", rankingTiming.maximumMilliseconds)) " +
                        "candidate_count=\(generatedCandidates.count) ranked_count=\(ranked.count) " +
                        "sort_comparison_upper_bound_estimate=\(comparisonUpperBoundEstimate)"
                    )
                }
            }
        }

        let asOf = Date(timeIntervalSince1970: 1_800_000_000)
        for eventCount in [100, 500, 1_000, 5_000] {
            let events = feedbackEvents(count: eventCount, asOf: asOf)
            let ledgerTiming = try await measure(repetitions: repetitions) {
                let ledger = StylingFeedbackLedger(events: events)
                #expect(ledger.events.count == eventCount)
            }
            let learningTiming = try await measure(repetitions: repetitions) {
                let learned = StylingFeedbackLearner.learn(
                    events: events,
                    userID: "performance-baseline-user",
                    scene: "日常",
                    asOf: asOf
                )
                #expect(learned.records.count == eventCount)
            }
            print(
                "PERF_STAGE stage=feedback_deduplication events=\(eventCount) " +
                "median_ms=\(String(format: "%.3f", ledgerTiming.medianMilliseconds)) " +
                "max_ms=\(String(format: "%.3f", ledgerTiming.maximumMilliseconds)) " +
                "accepted_events=\(eventCount)"
            )
            print(
                "PERF_STAGE stage=feedback_learning events=\(eventCount) " +
                "median_ms=\(String(format: "%.3f", learningTiming.medianMilliseconds)) " +
                "max_ms=\(String(format: "%.3f", learningTiming.maximumMilliseconds)) " +
                "learned_records=\(eventCount)"
            )
        }

        print("PERF_BASELINE_END")
    }
    @Test func sharedEvaluationContextProducesExactlyIdenticalRuleEvaluation() async throws {
        let garments = wardrobe(count: 50)
        let preferences = StylingPreferenceProfile(
            preferredStyleFamilies: ["日常", "Cityboy", "Cleanfit"]
        )
        let request = StylingRequest()
        let generator = StylingCandidateGenerator(maximumCandidates: 120)
        let candidates = try await generator.generate(
            garments: garments,
            preferences: preferences,
            body: nil,
            request: request,
            principles: []
        )
        #expect(!candidates.isEmpty)

        let evaluator = StylingRuleEvaluator()
        let candidate = candidates[0]
        let uncached = try await evaluator.evaluate(
            candidate,
            garments: garments,
            preferences: preferences,
            body: nil,
            request: request
        )
        let context = StylingRuleEvaluationContext(garments: garments)
        let cached = try await evaluator.evaluate(
            candidate,
            garments: garments,
            preferences: preferences,
            body: nil,
            request: request,
            context: context
        )

        #expect(cached == uncached)
        #expect(cached.findings == uncached.findings)
        #expect(cached.dimensionScores == uncached.dimensionScores)
        #expect(cached.anchorEvidence == uncached.anchorEvidence)
        #expect(cached.styleBookEvidence == uncached.styleBookEvidence)
        #expect(cached.styleProfileEvidence == uncached.styleProfileEvidence)
        #expect(cached.outfitAestheticEvidence == uncached.outfitAestheticEvidence)
        #expect(cached.personalFitEvidence == uncached.personalFitEvidence)
        #expect(cached.feedbackEvidence == uncached.feedbackEvidence)
    }

}
