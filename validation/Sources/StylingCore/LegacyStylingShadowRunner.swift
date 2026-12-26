import Foundation

enum LegacyStylingShadowError: LocalizedError, Sendable {
    case candidateCannotResolveToOwnedItems(String)

    var errorDescription: String? {
        switch self {
        case .candidateCannotResolveToOwnedItems(let candidateID):
            return "StylingCore candidate \(candidateID) contains an item ID that cannot be resolved to an original owned Item."
        }
    }
}

/// Runs the rebuilt engine against the current app's daily-input models without changing
/// the user-facing recommendation flow. This is the safe shadow-mode integration boundary.
struct LegacyStylingShadowRunner: Sendable {
    var engine: StylingEngine

    init(engine: StylingEngine = StylingEngine()) {
        self.engine = engine
    }

    /// Resolve candidate IDs back to the original persisted Item records.
    /// Wishlist entries and missing IDs are deliberately not resolvable as wardrobe pieces.
    static func resolveItems(for candidate: StylingCandidate, from items: [Item]) -> [Item]? {
        // Duplicate source IDs are ambiguous even when only one copy is owned.
        // Never silently resolve to the first record.
        guard !candidate.garmentIDs.isEmpty,
              Set(candidate.garmentIDs).count == candidate.garmentIDs.count else { return nil }
        let counts = Dictionary(grouping: items, by: \.id).mapValues(\.count)
        let resolvableByID = Dictionary(
            items.filter {
                let unconfirmedAttributes = Set(
                    ($0.unconfirmedAttributes ?? []).map {
                        $0.trimmingCharacters(in: .whitespacesAndNewlines)
                    }.filter { !$0.isEmpty }
                )
                return !$0.id.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty &&
                    counts[$0.id] == 1 &&
                    $0.owned &&
                    $0.status == .clean &&
                    !unconfirmedAttributes.contains("slot") &&
                    !unconfirmedAttributes.contains("tags") &&
                    $0.userDisliked != true
            }.map { ($0.id, $0) },
            uniquingKeysWith: { first, _ in first }
        )
        guard candidate.garmentIDs.allSatisfy({ resolvableByID[$0] != nil }) else { return nil }
        return candidate.garmentIDs.compactMap { resolvableByID[$0] }
    }

    func run(
        input: FiveInput,
        profile: Profile,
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
    ) async throws -> StylingEngineResult {
        try await run(
            wardrobe: LegacyItemAdapter.snapshot(input.items),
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
            requestedLookCount: requestedLookCount
        )
    }

    func run(
        wardrobe: LegacyWardrobeSnapshot,
        input: FiveInput,
        profile: Profile,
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
    ) async throws -> StylingEngineResult {
        let garments = wardrobe.garments
        let preferences = LegacyStylingInputAdapter.preferences(
            profile: profile,
            track: styleTracks?.track(for: input.dateKey) ?? styleTrack ?? input.styleTrack,
            dna: dna,
            taste: taste,
            explicitStyleBoundaries: explicitStyleBoundaries,
            feedbackEvents: feedbackEvents,
            feedbackUserID: feedbackUserID,
            feedbackScene: input.occasion.rawValue,
            feedbackAsOf: feedbackAsOf
        )
        let body = LegacyStylingInputAdapter.bodyProfile(from: profile)
        let request = LegacyStylingInputAdapter.request(
            from: input,
            requestedLookCount: requestedLookCount,
            commuteMode: commuteMode,
            commuteLength: commuteLength,
            outdoorTime: outdoorTime
        )
        let principles = LegacyStylingInputAdapter.principles(from: input.anchors)

        var requestWithFeedback = request
        if !feedbackEvents.isEmpty {
            requestWithFeedback.feedbackLearningResult = StylingFeedbackLearner.learn(
                events: feedbackEvents,
                userID: feedbackUserID ?? "",
                scene: input.occasion.rawValue,
                asOf: feedbackAsOf
            )
        }
        let result = try await engine.recommend(
            garments: garments,
            preferences: preferences,
            body: body,
            request: requestWithFeedback,
            principles: principles
        )
        for candidate in result.candidates {
            guard Self.resolveItems(for: candidate, from: input.items) != nil else {
                throw LegacyStylingShadowError.candidateCannotResolveToOwnedItems(candidate.id)
            }
        }
        return result
    }
}
