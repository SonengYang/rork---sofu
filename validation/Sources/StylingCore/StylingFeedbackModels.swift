import Foundation

// MARK: - User feedback event model (09-01)

// Feedback events are immutable observations except for the explicit reversible state.
// They do not mutate wardrobe eligibility, hard constraints, or user-profile weights.
enum StylingFeedbackAction: String, Codable, CaseIterable, Sendable {
    case liked
    case disliked
    case favorited
    case skipped
    case worn
    case rated
}

enum StylingFeedbackTargetLevel: String, Codable, CaseIterable, Sendable {
    case outfit
    case garment
    case style
    case detail
    case scene
}

/// Distinguishes preference evidence from passive or usage observations.
enum StylingFeedbackSignalKind: String, Codable, Sendable {
    case positivePreference
    case negativePreference
    case neutralObservation
    case usageObservation
    case ratingPreference
}

struct StylingFeedbackInterpretation: Equatable, Sendable {
    let kind: StylingFeedbackSignalKind
    let preferenceSignal: Double?
    let target: StylingFeedbackTarget
    let scene: String
}

/// Identifies exactly what the user reacted to. A whole-outfit reaction stays at .outfit
/// unless the user explicitly selects a narrower target.
struct StylingFeedbackTarget: Codable, Hashable, Sendable {
    var level: StylingFeedbackTargetLevel
    var identifier: String?
    var attribute: String?

    init(level: StylingFeedbackTargetLevel = .outfit, identifier: String? = nil, attribute: String? = nil) {
        self.level = level
        self.identifier = Self.nonEmpty(identifier)
        self.attribute = Self.nonEmpty(attribute)
    }

    private static func nonEmpty(_ value: String?) -> String? {
        guard let value = value?.trimmingCharacters(in: .whitespacesAndNewlines), !value.isEmpty else { return nil }
        return value
    }

    private enum CodingKeys: String, CodingKey {
        case level, identifier, attribute
    }

    init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        self.init(
            level: try values.decode(StylingFeedbackTargetLevel.self, forKey: .level),
            identifier: try values.decodeIfPresent(String.self, forKey: .identifier),
            attribute: try values.decodeIfPresent(String.self, forKey: .attribute)
        )
    }
}

/// A versioned snapshot of the recommendation context. This is evidence provenance,
/// not a new source of truth for the current user's profile.
struct StylingFeedbackContext: Codable, Hashable, Sendable {
    var occasion: String
    var venue: String?
    var commuteMode: CommuteMode
    var activityLevel: ActivityLevel
    var feelsLikeCelsius: Double?
    var humidityPercent: Double?
    var isRaining: Bool?
    var profileVersion: String?

    init(lifestyle: StylingLifestyleContext = StylingLifestyleContext(), profileVersion: String? = nil) {
        occasion = lifestyle.occasion
        venue = lifestyle.venue
        commuteMode = lifestyle.commuteMode
        activityLevel = lifestyle.activityLevel
        feelsLikeCelsius = lifestyle.weather.feelsLikeCelsius
        humidityPercent = lifestyle.weather.humidityPercent
        isRaining = lifestyle.weather.isRaining
        self.profileVersion = profileVersion
    }
}

/// One user action on one recommendation or an explicitly selected part of it.
struct StylingFeedbackEvent: Codable, Hashable, Sendable, Identifiable {
    var feedbackID: String
    var userID: String
    var candidateID: String
    var outfitSignature: String
    var garmentIDs: [String]
    var action: StylingFeedbackAction
    var target: StylingFeedbackTarget
    var context: StylingFeedbackContext
    var occurredAt: Date
    var confidence: Double
    var rating: Int?
    var reason: String?
    var source: String
    var isReverted: Bool
    var revertedAt: Date?

    var id: String { feedbackID }

    init(
        feedbackID: String = UUID().uuidString,
        userID: String,
        candidateID: String,
        outfitSignature: String,
        garmentIDs: [String],
        action: StylingFeedbackAction,
        target: StylingFeedbackTarget = StylingFeedbackTarget(),
        context: StylingFeedbackContext = StylingFeedbackContext(),
        occurredAt: Date = Date(),
        confidence: Double = 1,
        rating: Int? = nil,
        reason: String? = nil,
        source: String = "user",
        isReverted: Bool = false,
        revertedAt: Date? = nil
    ) {
        self.feedbackID = feedbackID
        self.userID = userID
        self.candidateID = candidateID
        self.outfitSignature = outfitSignature
        self.garmentIDs = garmentIDs.sorted()
        self.action = action
        self.target = target
        self.context = context
        self.occurredAt = occurredAt
        self.confidence = confidence.isFinite ? min(1, max(0, confidence)) : 0
        self.rating = rating.map { min(5, max(1, $0)) }
        self.reason = reason
        self.source = source
        self.isReverted = isReverted
        self.revertedAt = revertedAt
    }

    /// Stable semantic checks are explicit so malformed or historical records are harmless.
    var hasValidIdentity: Bool {
        !feedbackID.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty &&
        !userID.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty &&
        !candidateID.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty &&
        !outfitSignature.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty &&
        !garmentIDs.isEmpty &&
        Set(garmentIDs).count == garmentIDs.count &&
        garmentIDs.allSatisfy { !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
    }


    /// Converts an action into a target-scoped soft signal. Skip and worn are observations,
    /// never inferred likes or dislikes. Confidence scales preference magnitude only.
    var interpretation: StylingFeedbackInterpretation {
        let kind: StylingFeedbackSignalKind
        let rawSignal: Double?
        switch action {
        case .liked:
            kind = .positivePreference
            rawSignal = 0.6
        case .disliked:
            kind = .negativePreference
            rawSignal = -0.7
        case .favorited:
            kind = .positivePreference
            rawSignal = 0.8
        case .skipped:
            kind = .neutralObservation
            rawSignal = nil
        case .worn:
            kind = .usageObservation
            rawSignal = nil
        case .rated:
            let ratingSignal = rating.map { Double($0 - 3) / 2 }
            kind = .ratingPreference
            rawSignal = ratingSignal == 0 ? nil : ratingSignal
        }
        return StylingFeedbackInterpretation(
            kind: kind,
            preferenceSignal: rawSignal.map { $0 * confidence },
            target: target,
            scene: context.occasion
        )
    }

    /// Reverted events stay auditable but cannot contribute to preference learning.
    var isEligibleForPreferenceLearning: Bool {
        !isReverted && interpretation.preferenceSignal != nil
    }

    /// Deduplicates click retries only when the full semantic target and context match.
    /// Different target levels and later intentional actions remain distinct.
    func isRepeatedSubmission(of other: StylingFeedbackEvent, within window: TimeInterval = 3) -> Bool {
        guard userID == other.userID,
              candidateID == other.candidateID,
              outfitSignature == other.outfitSignature,
              garmentIDs == other.garmentIDs,
              action == other.action,
              target == other.target,
              context == other.context,
              rating == other.rating,
              !isReverted,
              !other.isReverted else { return false }
        let tolerance = window.isFinite && window >= 0 ? window : 3
        return abs(occurredAt.timeIntervalSince(other.occurredAt)) <= tolerance
    }

    private enum CodingKeys: String, CodingKey {
        case feedbackID, userID, candidateID, outfitSignature, garmentIDs, action, target
        case context, occurredAt, confidence, rating, reason, source, isReverted, revertedAt
    }

    /// Missing optional fields in older snapshots receive neutral defaults. Invalid enum
    /// values still fail decoding rather than silently changing the meaning of an action.
    init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        self.init(
            feedbackID: try values.decodeIfPresent(String.self, forKey: .feedbackID) ?? "",
            userID: try values.decodeIfPresent(String.self, forKey: .userID) ?? "",
            candidateID: try values.decodeIfPresent(String.self, forKey: .candidateID) ?? "",
            outfitSignature: try values.decodeIfPresent(String.self, forKey: .outfitSignature) ?? "",
            garmentIDs: try values.decodeIfPresent([String].self, forKey: .garmentIDs) ?? [],
            action: try values.decodeIfPresent(StylingFeedbackAction.self, forKey: .action) ?? .skipped,
            target: try values.decodeIfPresent(StylingFeedbackTarget.self, forKey: .target) ?? StylingFeedbackTarget(),
            context: try values.decodeIfPresent(StylingFeedbackContext.self, forKey: .context) ?? StylingFeedbackContext(),
            occurredAt: try values.decodeIfPresent(Date.self, forKey: .occurredAt) ?? .distantPast,
            confidence: try values.decodeIfPresent(Double.self, forKey: .confidence) ?? 0,
            rating: try values.decodeIfPresent(Int.self, forKey: .rating),
            reason: try values.decodeIfPresent(String.self, forKey: .reason),
            source: try values.decodeIfPresent(String.self, forKey: .source) ?? "legacy_unknown",
            isReverted: try values.decodeIfPresent(Bool.self, forKey: .isReverted) ?? false,
            revertedAt: try values.decodeIfPresent(Date.self, forKey: .revertedAt)
        )
    }

    func resolvingCandidate(in candidates: [StylingCandidate]) -> StylingCandidate? {
        guard hasValidIdentity else { return nil }
        let matches = candidates.filter {
            $0.id == candidateID &&
            $0.signature == outfitSignature &&
            $0.garmentIDs == garmentIDs
        }
        return matches.count == 1 ? matches[0] : nil
    }

    /// Resolves only to the exact original owned Item records. Duplicate, missing, unavailable,
    /// muted, or malformed IDs fail closed; no normalized projection is substituted.
    func resolvingOriginalItems(from items: [Item]) -> [Item]? {
        guard hasValidIdentity, Set(garmentIDs).count == garmentIDs.count else { return nil }
        let grouped = Dictionary(grouping: items, by: \.id)
        guard grouped.values.allSatisfy({ $0.count == 1 }),
              garmentIDs.allSatisfy({ grouped[$0]?.count == 1 }) else { return nil }
        let byID = grouped.compactMapValues(\.first)
        let resolved = garmentIDs.compactMap { byID[$0] }
        guard resolved.count == garmentIDs.count,
              resolved.allSatisfy({ $0.owned && $0.status == .clean && $0.userDisliked != true }) else { return nil }
        return resolved
    }

    func reverted(at date: Date = Date()) -> StylingFeedbackEvent {
        var copy = self
        copy.isReverted = true
        copy.revertedAt = date
        return copy
    }
}

enum StylingFeedbackAppendResult: Equatable, Sendable {
    case inserted
    case duplicate
    case invalid
}

/// In-memory validation-layer ledger only. It defines deterministic identity/deduplication and
/// undo semantics; it is deliberately not a production persistence implementation.
/// Exact semantic identity used by the existing retry rule. Keep this list aligned
/// with StylingFeedbackEvent.isRepeatedSubmission(of:within:).
private struct StylingFeedbackDuplicateKey: Hashable {
    let userID: String
    let candidateID: String
    let outfitSignature: String
    let garmentIDs: [String]
    let action: StylingFeedbackAction
    let target: StylingFeedbackTarget
    let context: StylingFeedbackContext
    let rating: Int?

    init(_ event: StylingFeedbackEvent) {
        userID = event.userID
        candidateID = event.candidateID
        outfitSignature = event.outfitSignature
        garmentIDs = event.garmentIDs
        action = event.action
        target = event.target
        context = event.context
        rating = event.rating
    }
}

/// Incremental exact-equivalence deduplicator. It retains the original rule:
/// feedback IDs always deduplicate; semantic retries deduplicate only when both
/// events are not reverted and their timestamps are within the inclusive window.
struct StylingFeedbackDeduplicator {
    private var acceptedFeedbackIDs = Set<String>()
    private var acceptedDatesByKey: [StylingFeedbackDuplicateKey: [Date]] = [:]

    mutating func insertIfUnique(
        _ event: StylingFeedbackEvent,
        within window: TimeInterval = 3
    ) -> Bool {
        guard event.occurredAt.timeIntervalSinceReferenceDate.isFinite,
              !acceptedFeedbackIDs.contains(event.feedbackID) else { return false }

        if !event.isReverted {
            let key = StylingFeedbackDuplicateKey(event)
            let dates = acceptedDatesByKey[key] ?? []
            let tolerance = window.isFinite && window >= 0 ? window : 3
            let lower = event.occurredAt.timeIntervalSinceReferenceDate - tolerance
            var low = 0
            var high = dates.count
            while low < high {
                let middle = low + (high - low) / 2
                if dates[middle].timeIntervalSinceReferenceDate < lower {
                    low = middle + 1
                } else {
                    high = middle
                }
            }
            if low < dates.count,
               abs(dates[low].timeIntervalSince(event.occurredAt)) <= tolerance {
                return false
            }

            var updatedDates = dates
            updatedDates.insert(event.occurredAt, at: low)
            acceptedDatesByKey[key] = updatedDates
        }

        acceptedFeedbackIDs.insert(event.feedbackID)
        return true
    }
}

struct StylingFeedbackLedger: Codable, Hashable, Sendable {
    private(set) var events: [StylingFeedbackEvent]

    private enum CodingKeys: String, CodingKey {
        case events
    }

    init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        self.init(events: try values.decode([StylingFeedbackEvent].self, forKey: .events))
    }

    init(events: [StylingFeedbackEvent] = []) {
        var accepted: [StylingFeedbackEvent] = []
        var deduplicator = StylingFeedbackDeduplicator()
        for event in events where event.hasValidIdentity {
            if deduplicator.insertIfUnique(event) {
                accepted.append(event)
            }
        }
        self.events = accepted
    }

    @discardableResult
    mutating func append(_ event: StylingFeedbackEvent) -> StylingFeedbackAppendResult {
        guard event.hasValidIdentity,
              event.occurredAt.timeIntervalSinceReferenceDate.isFinite else { return .invalid }
        guard !events.contains(where: {
            $0.feedbackID == event.feedbackID || $0.isRepeatedSubmission(of: event)
        }) else { return .duplicate }
        events.append(event)
        return .inserted
    }

    @discardableResult
    mutating func revert(feedbackID: String, at date: Date = Date()) -> Bool {
        guard let index = events.firstIndex(where: { $0.feedbackID == feedbackID }) else { return false }
        guard !events[index].isReverted else { return false }
        events[index] = events[index].reverted(at: date)
        return true
    }

    func activeEvents(for userID: String) -> [StylingFeedbackEvent] {
        events.filter { $0.userID == userID && !$0.isReverted }
    }
}
