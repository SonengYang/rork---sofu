import Foundation

enum TravelPackingRequirement: String, Codable, Hashable, Sendable {
    case required
    case optional
}

enum TravelPackingMissingCertainty: String, Codable, Hashable, Sendable {
    case confirmed
    case unknown
}

enum TravelPackingPlannerError: Error, Equatable {
    case invalidTripDuration(Int)
    case dailyPlanCountMismatch(expected: Int, actual: Int)
    case invalidDayNumber(Int)
    case duplicateDayNumber(Int)
    case duplicateGarmentID(String)
    case candidateReferencesUnknownGarment(String)
}

struct TravelPackingDayInput: Codable, Hashable, Sendable {
    var dayNumber: Int
    var occasion: StylingOccasionContext?
    /// The weather container is required; individual measurements may remain nil.
    var weather: StylingWeather
    var season: StylingSeasonContext?
    var venue: StylingVenueContext?
    var travel: StylingTravelContext?

    init(
        dayNumber: Int,
        occasion: StylingOccasionContext? = nil,
        weather: StylingWeather,
        season: StylingSeasonContext? = nil,
        venue: StylingVenueContext? = nil,
        travel: StylingTravelContext? = nil
    ) {
        self.dayNumber = dayNumber
        self.occasion = occasion
        self.weather = weather
        self.season = season
        self.venue = venue
        self.travel = travel
    }
}

struct TravelPackingRequest: Codable, Hashable, Sendable {
    var tripDays: Int
    var destination: StylingDestinationContext?
    var dailyPlans: [TravelPackingDayInput]
    /// Existing request-scoped boundaries, recent history and attributed feedback.
    var requestTemplate: StylingRequest
    /// The existing engine supports at most five ranked looks per request.
    var requestedLookCountPerDay: Int

    init(
        tripDays: Int,
        destination: StylingDestinationContext? = nil,
        dailyPlans: [TravelPackingDayInput],
        requestTemplate: StylingRequest = StylingRequest(),
        requestedLookCountPerDay: Int = 3
    ) {
        self.tripDays = tripDays
        self.destination = destination
        self.dailyPlans = dailyPlans
        self.requestTemplate = requestTemplate
        self.requestedLookCountPerDay = min(5, max(1, requestedLookCountPerDay))
    }

    private enum CodingKeys: String, CodingKey {
        case tripDays, destination, dailyPlans, requestTemplate, requestedLookCountPerDay
    }

    /// Keep decoded requests on the same bounded path as programmatic construction.
    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.init(
            tripDays: try container.decode(Int.self, forKey: .tripDays),
            destination: try container.decodeIfPresent(StylingDestinationContext.self, forKey: .destination),
            dailyPlans: try container.decode([TravelPackingDayInput].self, forKey: .dailyPlans),
            requestTemplate: try container.decodeIfPresent(StylingRequest.self, forKey: .requestTemplate) ?? StylingRequest(),
            requestedLookCountPerDay: try container.decodeIfPresent(Int.self, forKey: .requestedLookCountPerDay) ?? 3
        )
    }
}

struct TravelPackingEvidenceReference: Codable, Hashable, Sendable {
    var candidateID: String
    var evaluationCandidateID: String
    /// Exact source evidence IDs carried by existing recommendation reasons.
    var reasonSourceEvidenceIDs: [String]
}

struct TravelPackingItem: Codable, Hashable, Sendable, Identifiable {
    var id: String { garmentID }
    var garmentID: String
    var role: StylingGarmentRole
    var requirement: TravelPackingRequirement
    var plannedDays: [Int]
    var primaryDays: [Int]
    var alternativeDays: [Int]
    var evidenceReferences: [TravelPackingEvidenceReference]
}

struct TravelPackingGroup: Codable, Hashable, Sendable {
    var role: StylingGarmentRole
    var items: [TravelPackingItem]
}

struct TravelPackingDayResult: Codable, Hashable, Sendable {
    var dayNumber: Int
    /// First candidate after the existing engine's eligibility, evaluation and ranking.
    var primaryCandidateID: String?
    /// Remaining ranked, eligible candidates.
    var alternativeCandidateIDs: [String]
    var candidateIDsInRankOrder: [String]
    var evaluations: [StylingEvaluation]
    var recommendationReasons: [String: [StylingReasonEvidence]]
    /// Copied only from the primary candidate's existing missingRoles field.
    var primaryMissingRoles: [StylingGarmentRole]
}

struct TravelPackingMissingHint: Codable, Hashable, Sendable, Identifiable {
    var id: String
    var role: StylingGarmentRole?
    var suggestedType: String?
    var certainty: TravelPackingMissingCertainty
    var dayNumbers: [Int]
    var sourceCandidateIDs: [String]
    var sourceEvidenceIDs: [String]
    var message: String
}

struct TravelPackingResult: Codable, Hashable, Sendable {
    var requestID: String
    var tripDays: Int
    var groups: [TravelPackingGroup]
    var days: [TravelPackingDayResult]
    var missingHints: [TravelPackingMissingHint]
}
