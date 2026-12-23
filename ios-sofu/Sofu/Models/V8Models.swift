import Foundation

// 8.0: reading each person, the taste gate, repeat limits, "换个感觉", gaps and budget.
// Everything here stays on this phone.

/// What the app has read about how this person dresses. Never shown as a label.
nonisolated struct UserReading: Codable, Sendable, Hashable {
    /// Persona id -> share (0…1, sums to 1). Changes smoothly over time.
    var mix: [String: Double]
    /// Items not worn for a long time (ids), worth bringing back.
    var neglected: [String]
    var updated: String
}

/// A sentence the app said, so it is not repeated within a week.
nonisolated struct SaidLine: Codable, Sendable, Hashable {
    var date: String
    var text: String
}

/// Makeup or hair used on a day (kind: makeup / hair).
nonisolated struct FinishUse: Codable, Sendable, Hashable {
    var date: String
    var kind: String
    var text: String
}

/// "换个感觉": when it was offered and how the user answered.
nonisolated struct RefreshState: Codable, Sendable, Hashable {
    var lastOffered: String?
    var lastDeclined: String?
    var declines: Int = 0
}

extension RefreshState {
    nonisolated init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        lastOffered = try c.decodeIfPresent(String.self, forKey: .lastOffered)
        lastDeclined = try c.decodeIfPresent(String.self, forKey: .lastDeclined)
        declines = try c.decodeIfPresent(Int.self, forKey: .declines) ?? 0
    }
}

/// One direction to try, built only from clothes the user owns.
nonisolated struct StyleDirection: Codable, Sendable, Hashable, Identifiable {
    var id: String
    /// One plain sentence, no style names.
    var line: String
    var itemIds: [String]
    /// What was done, e.g. "同色深浅，外套搭肩".
    var technique: String
    var hair: String
    var makeup: String
    /// For the stylist later: what this direction keeps doing.
    var keywords: [String]
}

nonisolated struct HairIdea: Codable, Sendable, Hashable, Identifiable {
    var id: String
    var name: String
    var why: String
    /// What to tell the barber / hairdresser.
    var barber: String
}

nonisolated struct DirectionSet: Codable, Sendable, Hashable {
    var date: String
    var directions: [StyleDirection]
    var hairs: [HairIdea]
}

/// The direction the user chose, followed slowly.
nonisolated struct ChosenDirection: Codable, Sendable, Hashable {
    var direction: StyleDirection
    var started: String
    /// Picks since starting: how often the new-direction look was chosen.
    var newPicks: Int = 0
    var oldPicks: Int = 0
}

extension ChosenDirection {
    nonisolated init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        direction = try c.decodeIfPresent(StyleDirection.self, forKey: .direction)
            ?? StyleDirection(id: "", line: "", itemIds: [], technique: "", hair: "", makeup: "", keywords: [])
        started = try c.decodeIfPresent(String.self, forKey: .started) ?? ""
        newPicks = try c.decodeIfPresent(Int.self, forKey: .newPicks) ?? 0
        oldPicks = try c.decodeIfPresent(Int.self, forKey: .oldPicks) ?? 0
    }
}

/// One style option for a missing piece.
nonisolated struct GapStyle: Codable, Sendable, Hashable, Identifiable {
    var id: String
    var name: String
    var points: String
    var price: String
    var keyword: String
    var image: String?
}

/// A piece worth adding.
nonisolated struct GapPick: Codable, Sendable, Hashable, Identifiable {
    var id: String
    var slot: String
    var category: String
    var color: String
    var fabric: String
    var fit: String
    var why: String
    var extraLooks: Int
    var size: String?
    var styles: [GapStyle]
    /// Share of the budget, 0…1 (set by the AI by priority).
    var share: Double
    /// User-edited budget for this piece, yuan.
    var budget: Int?
    /// The pasted wish item that fills this gap.
    var matchedItemId: String?
    var done: Bool = false
    var spent: Int?
}

extension GapPick {
    nonisolated init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decodeIfPresent(String.self, forKey: .id) ?? ""
        slot = try c.decodeIfPresent(String.self, forKey: .slot) ?? ""
        category = try c.decodeIfPresent(String.self, forKey: .category) ?? ""
        color = try c.decodeIfPresent(String.self, forKey: .color) ?? ""
        fabric = try c.decodeIfPresent(String.self, forKey: .fabric) ?? ""
        fit = try c.decodeIfPresent(String.self, forKey: .fit) ?? ""
        why = try c.decodeIfPresent(String.self, forKey: .why) ?? ""
        extraLooks = try c.decodeIfPresent(Int.self, forKey: .extraLooks) ?? 0
        size = try c.decodeIfPresent(String.self, forKey: .size)
        styles = try c.decodeIfPresent([GapStyle].self, forKey: .styles) ?? []
        share = try c.decodeIfPresent(Double.self, forKey: .share) ?? 0
        budget = try c.decodeIfPresent(Int.self, forKey: .budget)
        matchedItemId = try c.decodeIfPresent(String.self, forKey: .matchedItemId)
        done = try c.decodeIfPresent(Bool.self, forKey: .done) ?? false
        spent = try c.decodeIfPresent(Int.self, forKey: .spent)
    }
}

nonisolated struct GapPlan: Codable, Sendable, Hashable {
    var date: String
    /// "1000" / "3000" / "8000" / "none"
    var tier: String
    var picks: [GapPick]
}

/// A specific word about a journal outfit, and one optional idea.
nonisolated struct JournalNote: Codable, Sendable, Hashable {
    var praise: String
    var better: String?
}

nonisolated struct V8State: Codable, Sendable {
    var reading: UserReading?
    var praises: [SaidLine] = []
    /// Day -> outfit signature (sorted ids) the user picked.
    var outfits: [String: String] = [:]
    var finishes: [FinishUse] = []
    var refresh = RefreshState()
    var directionSet: DirectionSet?
    var direction: ChosenDirection?
    var gapPlan: GapPlan?
    var journalNotes: [String: JournalNote] = [:]
    /// Feedback from swaps: slot -> times the user swapped it.
    var swapCounts: [String: Int] = [:]
    /// 8.2: design-language vector, learned silently from what the user picks. Never asked.
    var designPrefs: [String: Double]?

    init() {}

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        reading = try? c.decodeIfPresent(UserReading.self, forKey: .reading)
        praises = (try? c.decodeIfPresent([SaidLine].self, forKey: .praises)) ?? []
        outfits = (try? c.decodeIfPresent([String: String].self, forKey: .outfits)) ?? [:]
        finishes = (try? c.decodeIfPresent([FinishUse].self, forKey: .finishes)) ?? []
        refresh = (try? c.decodeIfPresent(RefreshState.self, forKey: .refresh)) ?? RefreshState()
        directionSet = try? c.decodeIfPresent(DirectionSet.self, forKey: .directionSet)
        direction = try? c.decodeIfPresent(ChosenDirection.self, forKey: .direction)
        gapPlan = try? c.decodeIfPresent(GapPlan.self, forKey: .gapPlan)
        journalNotes = (try? c.decodeIfPresent([String: JournalNote].self, forKey: .journalNotes)) ?? [:]
        swapCounts = (try? c.decodeIfPresent([String: Int].self, forKey: .swapCounts)) ?? [:]
        designPrefs = try? c.decodeIfPresent([String: Double].self, forKey: .designPrefs)
    }
}
