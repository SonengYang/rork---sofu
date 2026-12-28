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
    ) async throws -> [(choice: Curation, items: [Item], candidate: StylingCandidate, evaluation: StylingEvaluation, shoeWarning: String?)] {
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
        let byID = Dictionary(uniqueKeysWithValues: wardrobe.garments.map { ($0.id, $0) })
        var accepted: [StylingDiversityProfile] = []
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
            if let profile = candidate.diversityProfile {
                guard !accepted.contains(where: { Self.onlyIDsChanged($0, profile, byID) }) else { return nil }
                accepted.append(profile)
            }
            // Keep the legacy travel advisory separate from engine findings and scores.
            var warning: String?
            if !input.city.isUnknown, input.city.sky.contains("雨"),
               let shoe = items.first(where: { $0.slot == .shoes }),
               let fabric = byID[shoe.id]?.fabric, TravelAdvisor.isDelicateShoeText(fabric) {
                warning = "【\(shoe.name)】怕水，带把伞或备一双鞋"
            }
            return (choice, items, candidate, evaluation, warning)
        }
    }

    /// Compare only replaced foundation pieces. Require a one-to-one match of
    /// complete projected facts, not just matching names or a shared palette.
    private static func onlyIDsChanged(_ a: StylingDiversityProfile, _ b: StylingDiversityProfile,
                                       _ byID: [String: StylingGarment]) -> Bool {
        guard a.layering == b.layering, a.silhouette == b.silhouette,
              a.palette == b.palette, a.materials == b.materials else { return false }
        func facts(_ id: String) -> StylingGarment? {
            guard var g = byID[id], g.colorFamily != nil, g.colorHex != nil,
                  g.silhouette != nil || g.fit != nil,
                  g.fabric != nil || g.materialFeel != nil else { return nil }
            g.id = ""
            return g
        }
        let removed = a.coreGarmentIDs.subtracting(b.coreGarmentIDs)
        let added = b.coreGarmentIDs.subtracting(a.coreGarmentIDs)
        guard !removed.isEmpty, removed.count == added.count else { return false }
        var unmatched = added.compactMap(facts)
        for id in removed {
            guard let item = facts(id), let i = unmatched.firstIndex(of: item) else { return false }
            unmatched.remove(at: i)
        }
        return unmatched.isEmpty
    }
}

extension LegacyStylingShadowRunner {
    /// Home acceptance path only. Keep engine order and never fill a spare slot with a colour swap.
    static func homeChoices(from rows: [(choice: Curation, items: [Item], candidate: StylingCandidate,
                                         evaluation: StylingEvaluation, shoeWarning: String?)]) -> [Curation] {
        var choices: [Curation] = []
        var first: [Item] = []
        for row in rows.prefix(2) {
            if !first.isEmpty {
                let slots: [Slot] = [.top, .bottom, .outer]
                var changedColours = 0
                var changedShape = false
                for slot in slots {
                    let a = first.filter { $0.slot == slot }
                    let b = row.items.filter { $0.slot == slot }
                    if a.count != b.count { changedShape = true; break }
                    for (old, new) in zip(a, b) where old.id != new.id {
                        let x = LegacyItemAdapter.project(old), y = LegacyItemAdapter.project(new)
                        if x.role != y.role { changedShape = true }
                        for (u, v) in [(x.silhouette, y.silhouette), (x.fit, y.fit), (x.length, y.length)] {
                            if let u, let v, !u.isEmpty, !v.isEmpty, u != v { changedShape = true }
                        }
                        if let u = x.colorFamily, let v = y.colorFamily, u != v { changedColours += 1; break }
                    }
                }
                guard changedShape || changedColours >= 2 else { continue }
            }
            var choice = row.choice
            choice.stylingScore = row.evaluation.weightedScore
            let warnings = [row.shoeWarning].compactMap { $0 } + row.evaluation.findings.map(\.message)
            for warning in warnings.reversed() where !warning.isEmpty && !choice.reason.contains(warning) {
                choice.reason = warning + "。" + choice.reason
            }
            choices.append(choice)
            first = row.items
        }
        return choices
    }
}
