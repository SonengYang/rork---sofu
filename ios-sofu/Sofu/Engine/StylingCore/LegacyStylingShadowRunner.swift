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
        let ownedByID = Dictionary(
            items.filter(\.owned).map { ($0.id, $0) },
            uniquingKeysWith: { first, _ in first }
        )
        guard !candidate.garmentIDs.isEmpty,
              candidate.garmentIDs.allSatisfy({ ownedByID[$0] != nil }) else { return nil }
        return candidate.garmentIDs.compactMap { ownedByID[$0] }
    }

    func run(
        input: FiveInput,
        profile: Profile,
        styleTrack: StyleTrack? = nil,
        dna: StyleDNA? = nil,
        taste: TasteProfile? = nil,
        explicitStyleBoundaries: [String] = [],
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
            dna: dna,
            taste: taste,
            explicitStyleBoundaries: explicitStyleBoundaries,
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
        dna: StyleDNA? = nil,
        taste: TasteProfile? = nil,
        explicitStyleBoundaries: [String] = [],
        commuteMode: String? = nil,
        commuteLength: String? = nil,
        outdoorTime: String? = nil,
        requestedLookCount: Int = 3
    ) async throws -> StylingEngineResult {
        let garments = wardrobe.garments
        let preferences = LegacyStylingInputAdapter.preferences(
            profile: profile,
            track: styleTrack ?? input.styleTrack,
            dna: dna,
            taste: taste,
            explicitStyleBoundaries: explicitStyleBoundaries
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

        let result = try await engine.recommend(
            garments: garments,
            preferences: preferences,
            body: body,
            request: request,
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
