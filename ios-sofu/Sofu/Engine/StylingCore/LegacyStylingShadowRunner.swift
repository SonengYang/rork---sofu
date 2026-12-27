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

extension LegacyStylingShadowRunner {
    /// Read-only rehearsal for a single planning snapshot. Never persist or adopt this
    /// output without checking live inputs again. Professional scores are not SixScore.
    func preflight(
        plan: DayPlan, input: FiveInput, profile: Profile,
        dna: StyleDNA? = nil, taste: TasteProfile? = nil,
        explicitStyleBoundaries: [String] = [], commuteMode: String? = nil,
        commuteLength: String? = nil, outdoorTime: String? = nil
    ) async throws -> [(choice: Curation, items: [Item], candidate: StylingCandidate, evaluation: StylingEvaluation)] {
        guard !plan.worn, plan.date == input.dateKey, plan.occasion == input.occasion,
              plan.effectiveIntent == input.intent, plan.occasionText == input.occasionText,
              plan.lockedItemId == input.lockedItemId,
              Set(input.items.map(\.id)).count == input.items.count else { return [] }

        let wardrobe = LegacyItemAdapter.snapshot(input.items)
        let result = try await run(
            wardrobe: wardrobe, input: input, profile: profile, dna: dna, taste: taste,
            explicitStyleBoundaries: explicitStyleBoundaries, commuteMode: commuteMode,
            commuteLength: commuteLength, outdoorTime: outdoorTime, requestedLookCount: 2
        )
        let available = Set(wardrobe.candidatePool.map(\.id)).subtracting(input.avoid)
        let rejected = Set((Array(input.excluding) + (plan.rejected ?? [])).map { $0.sorted() })
        return result.candidates.compactMap { candidate in
            let ids = candidate.garmentIDs
            guard ids.allSatisfy(available.contains),
                  input.lockedItemId.map({ ids.contains($0) }) ?? true,
                  !rejected.contains(ids.sorted()),
                  let originals = Self.resolveItems(for: candidate, from: input.items),
                  let evaluation = result.evaluations.first(where: { $0.candidateID == candidate.id }),
                  !evaluation.hasHardViolation, evaluation.weightedScore.isFinite else { return nil }
            let core = originals.filter { $0.slot != .bag && $0.slot != .acc }
            guard core.contains(where: { $0.slot == .shoes }),
                  core.contains(where: { $0.isOnePiece }) ||
                    (core.contains(where: { $0.slot == .top }) && core.contains(where: { $0.slot == .bottom })),
                  !rejected.contains(core.map(\.id).sorted()) else { return nil }
            let items = Layering.wearOrder(originals)
            let choice = Curation(ids: items.map(\.id), reason: evaluation.reason ?? candidate.explanation,
                                  finishing: [], byAI: false)
            return (choice, items, candidate, evaluation)
        }
    }
}
