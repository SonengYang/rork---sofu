import Testing
@testable import StylingCore

private struct CancelAfterSearch: StylingCandidateGenerating {
    func generateWithFeedback(garments: [StylingGarment], preferences: StylingPreferenceProfile,
                              body: BodyProportionProfile?, request: StylingRequest,
                              principles: [StylePrinciple]) async throws -> StylingSearchResult {
        let batch = try await StylingCandidateGenerator().generateWithFeedback(
            garments: garments, preferences: preferences, body: body, request: request, principles: principles)
        #expect(batch.candidates.count == 2)
        withUnsafeCurrentTask { $0?.cancel() }
        return batch
    }
}

private actor RecordingEvaluator: StylingCandidateEvaluating {
    private(set) var ids: [String] = []
    private(set) var wardrobes: [[String]] = []
    let cancelFirst: Bool

    init(cancelFirst: Bool) { self.cancelFirst = cancelFirst }

    func evaluate(_ candidate: StylingCandidate, garments: [StylingGarment],
                  preferences: StylingPreferenceProfile, body: BodyProportionProfile?,
                  request: StylingRequest, weights: StylingWeights) async throws -> StylingEvaluation {
        ids.append(candidate.id)
        wardrobes.append(garments.map(\.id))
        let score = try await StylingRuleEvaluator().evaluate(candidate, garments: garments,
            preferences: preferences, body: body, request: request, weights: weights)
        if cancelFirst && ids.count == 1 { withUnsafeCurrentTask { $0?.cancel() } }
        return score
    }
}

struct EvaluationCancellationTests {
    private let items = [
        StylingGarment(id: "shoe", name: "平底鞋", role: .shoes),
        StylingGarment(id: "shirt", name: "衬衫", role: .top),
        StylingGarment(id: "pants", name: "长裤", role: .bottom),
        StylingGarment(id: "knit", name: "针织衫", role: .top)
    ]
    private let request = StylingRequest(requestID: "restart", requestedLookCount: 2)

    @Test func cancellationAfterSearchStopsIndexedRun() async {
        let task = Task {
            try await StylingEngine(generator: CancelAfterSearch()).recommend(
                garments: items, preferences: .init(), request: request)
        }
        await #expect(throws: CancellationError.self) { try await task.value }
    }

    @Test func customEvaluatorStopsBetweenCandidatesAndRestartMatchesIndex() async throws {
        let interrupted = RecordingEvaluator(cancelFirst: true)
        let task = Task {
            try await StylingEngine(evaluator: interrupted).recommend(
                garments: items, preferences: .init(), request: request)
        }
        await #expect(throws: CancellationError.self) { try await task.value }
        #expect(await interrupted.ids.count == 1)

        let recorder = RecordingEvaluator(cancelFirst: false)
        let batch = try await StylingCandidateGenerator().generate(
            garments: items, preferences: .init(), body: nil, request: request, principles: [])
        let custom = try await StylingEngine(evaluator: recorder).recommend(
            garments: items, preferences: .init(), request: request)
        let indexed = try await StylingEngine().recommend(garments: items, preferences: .init(), request: request)
        #expect(await recorder.ids == batch.map(\.id))
        #expect(await recorder.wardrobes == Array(repeating: items.map(\.id), count: batch.count))
        #expect(custom == indexed)
    }
}
