import Foundation

/// Stable migration boundary matching Sofu's legacy daily recommendation inputs.
/// This layer only adapts legacy values and delegates to the existing StylingEngine pipeline.
struct LegacyRecommendationFacade: Sendable {
    var runner: LegacyStylingShadowRunner

    init(runner: LegacyStylingShadowRunner = LegacyStylingShadowRunner()) {
        self.runner = runner
    }

    func recommend(
        input: FiveInput?,
        profile: Profile?,
        styleTrack: StyleTrack? = nil,
        styleTracks: StyleTracks? = nil,
        dna: StyleDNA? = nil,
        taste: TasteProfile? = nil,
        explicitStyleBoundaries: [String] = [],
        feedbackEvents: [StylingFeedbackEvent] = [],
        feedbackUserID: String? = nil,
        feedbackAsOf: Date = Date(),
        commuteMode: String? = nil,
        commuteLength: String? = nil,
        outdoorTime: String? = nil,
        requestedLookCount: Int = 3
    ) async -> LegacyRecommendationResponse {
        guard let input else {
            return .failure(.missingInput("FiveInput 缺失，无法建立推荐请求。"))
        }
        guard let profile else {
            return .failure(.missingInput("Profile 缺失，无法执行个人画像适配。"))
        }
        guard !input.dateKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            return .failure(.invalidInput("dateKey 不能为空。"))
        }
        guard !input.items.isEmpty else {
            return .failure(.noUsableWardrobe("衣橱为空，没有可供推荐的单品。"))
        }
        guard input.items.allSatisfy({ !$0.id.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }) else {
            return .failure(.invalidInput("衣橱中存在空 Item ID，已停止推荐以避免错误回溯。"))
        }
        guard requestedLookCount > 0 else {
            return .failure(.invalidInput("requestedLookCount 必须大于 0。"))
        }

        do {
            let result = try await runner.run(
                input: input,
                profile: profile,
                styleTrack: styleTrack,
                styleTracks: styleTracks,
                dna: dna,
                taste: taste,
                explicitStyleBoundaries: explicitStyleBoundaries,
                feedbackEvents: feedbackEvents,
                feedbackUserID: feedbackUserID,
                feedbackAsOf: feedbackAsOf,
                commuteMode: commuteMode,
                commuteLength: commuteLength,
                outdoorTime: outdoorTime,
                requestedLookCount: min(5, requestedLookCount)
            )
            return result.candidates.isEmpty ? .noCandidates(result) : .success(result)
        } catch {
            return .failure(.engineFailure(error.localizedDescription))
        }
    }
}

enum LegacyRecommendationFailure: Equatable, Sendable {
    case missingInput(String)
    case invalidInput(String)
    case noUsableWardrobe(String)
    case engineFailure(String)

    var message: String {
        switch self {
        case .missingInput(let value), .invalidInput(let value),
             .noUsableWardrobe(let value), .engineFailure(let value):
            return value
        }
    }
}

/// A non-throwing response keeps App callers from having to interpret engine exceptions.
/// Empty candidates remain distinguishable from invalid input and execution failure.
struct LegacyRecommendationResponse: Sendable {
    enum Status: Sendable {
        case success
        case noCandidates
        case failed
    }

    let status: Status
    let result: StylingEngineResult?
    let failure: LegacyRecommendationFailure?

    var candidates: [StylingCandidate] { result?.candidates ?? [] }
    var evaluations: [StylingEvaluation] { result?.evaluations ?? [] }
    var rankingAudit: StylingRankingAudit? { result?.rankingAudit }
    var recommendationReasons: [String: [StylingReasonEvidence]] {
        result?.recommendationReasons ?? [:]
    }
    var diagnostics: [String] {
        result?.diagnostics ?? failure.map { [$0.message] } ?? []
    }

    static func success(_ result: StylingEngineResult) -> Self {
        Self(status: .success, result: result, failure: nil)
    }

    static func noCandidates(_ result: StylingEngineResult) -> Self {
        Self(status: .noCandidates, result: result, failure: nil)
    }

    static func failure(_ failure: LegacyRecommendationFailure) -> Self {
        Self(status: .failed, result: nil, failure: failure)
    }
}
