import Foundation

enum StylingSceneEvidenceSource: String, Codable, Hashable, Sendable {
    case userSelected
    case weatherAPI
    case systemDerived
    case aiEstimated
    case legacy
}

/// Evidence is attached per field so one source's confidence never leaks into unrelated facts.
struct StylingSceneFieldEvidence: Codable, Hashable, Sendable {
    var source: StylingSceneEvidenceSource
    var confidence: Double
    var sourceName: String?
    var capturedAt: Date?
    var validFrom: Date?
    var validUntil: Date?

    init(
        source: StylingSceneEvidenceSource,
        confidence: Double,
        sourceName: String? = nil,
        capturedAt: Date? = nil,
        validFrom: Date? = nil,
        validUntil: Date? = nil
    ) {
        self.source = source
        self.confidence = confidence.isFinite ? min(1, max(0, confidence)) : 0
        self.sourceName = sourceName
        self.capturedAt = capturedAt
        self.validFrom = validFrom
        self.validUntil = validUntil
    }

    private enum CodingKeys: String, CodingKey { case source, confidence, sourceName, capturedAt, validFrom, validUntil }
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        source = try c.decode(StylingSceneEvidenceSource.self, forKey: .source)
        let v = try c.decode(Double.self, forKey: .confidence)
        confidence = v.isFinite ? min(1, max(0, v)) : 0
        sourceName = try c.decodeIfPresent(String.self, forKey: .sourceName)
        capturedAt = try c.decodeIfPresent(Date.self, forKey: .capturedAt)
        validFrom = try c.decodeIfPresent(Date.self, forKey: .validFrom)
        validUntil = try c.decodeIfPresent(Date.self, forKey: .validUntil)
    }
    func isValid(at date: Date = Date()) -> Bool {
        guard confidence.isFinite, (0...1).contains(confidence), date.timeIntervalSinceReferenceDate.isFinite else { return false }
        if let validFrom {
            guard validFrom.timeIntervalSinceReferenceDate.isFinite else { return false }
            if date < validFrom { return false }
        }
        if let validUntil {
            guard validUntil.timeIntervalSinceReferenceDate.isFinite else { return false }
            if date > validUntil { return false }
        }
        return true
    }
}

struct StylingTemperatureRange: Codable, Hashable, Sendable {
    var minimumCelsius: Double
    var maximumCelsius: Double

    init(minimumCelsius: Double, maximumCelsius: Double) {
        self.minimumCelsius = minimumCelsius
        self.maximumCelsius = maximumCelsius
    }

    var isValid: Bool {
        minimumCelsius.isFinite && maximumCelsius.isFinite && minimumCelsius <= maximumCelsius
    }

    var midpointCelsius: Double? {
        guard isValid else { return nil }
        let midpoint = minimumCelsius + (maximumCelsius - minimumCelsius) / 2
        return midpoint.isFinite ? midpoint : nil
    }
}

struct StylingPrecipitation: Codable, Hashable, Sendable {
    var probabilityPercent: Double?
    var amountMillimeters: Double?
    var isRaining: Bool?

    private enum CodingKeys: String, CodingKey { case probabilityPercent, amountMillimeters, isRaining }
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let p = try c.decodeIfPresent(Double.self, forKey: .probabilityPercent)
        let a = try c.decodeIfPresent(Double.self, forKey: .amountMillimeters)
        probabilityPercent = p.flatMap { $0.isFinite ? min(100, max(0, $0)) : nil }
        amountMillimeters = a.flatMap { $0.isFinite ? max(0, $0) : nil }
        isRaining = try c.decodeIfPresent(Bool.self, forKey: .isRaining)
    }
    init(probabilityPercent: Double? = nil, amountMillimeters: Double? = nil, isRaining: Bool? = nil) {
        self.probabilityPercent = probabilityPercent.flatMap { $0.isFinite ? min(100, max(0, $0)) : nil }
        self.amountMillimeters = amountMillimeters.flatMap { $0.isFinite ? max(0, $0) : nil }
        self.isRaining = isRaining
    }
}

struct StylingWind: Codable, Hashable, Sendable {
    var speedKPH: Double?
    var gustKPH: Double?
    var beaufortForce: Int?

    private enum CodingKeys: String, CodingKey { case speedKPH, gustKPH, beaufortForce }
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let a = try c.decodeIfPresent(Double.self, forKey: .speedKPH)
        let b = try c.decodeIfPresent(Double.self, forKey: .gustKPH)
        let f = try c.decodeIfPresent(Int.self, forKey: .beaufortForce)
        speedKPH = a.flatMap { $0.isFinite ? max(0, $0) : nil }
        gustKPH = b.flatMap { $0.isFinite ? max(0, $0) : nil }
        beaufortForce = f.map { min(12, max(0, $0)) }
    }
    init(speedKPH: Double? = nil, gustKPH: Double? = nil, beaufortForce: Int? = nil) {
        self.speedKPH = speedKPH.flatMap { $0.isFinite ? max(0, $0) : nil }
        self.gustKPH = gustKPH.flatMap { $0.isFinite ? max(0, $0) : nil }
        self.beaufortForce = beaufortForce.map { min(12, max(0, $0)) }
    }
}

struct StylingSceneWeather: Codable, Hashable, Sendable {
    var temperatureRange: StylingTemperatureRange?
    var feelsLikeRange: StylingTemperatureRange?
    var humidityPercent: Double?
    var precipitation: StylingPrecipitation?
    var wind: StylingWind?
    var observedAt: Date?
    var validUntil: Date?
    var fieldEvidence: [String: StylingSceneFieldEvidence]

    private enum CodingKeys: String, CodingKey { case temperatureRange, feelsLikeRange, humidityPercent, precipitation, wind, observedAt, validUntil, fieldEvidence }
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        temperatureRange = try c.decodeIfPresent(StylingTemperatureRange.self, forKey: .temperatureRange)
        feelsLikeRange = try c.decodeIfPresent(StylingTemperatureRange.self, forKey: .feelsLikeRange)
        let h = try c.decodeIfPresent(Double.self, forKey: .humidityPercent)
        humidityPercent = h.flatMap { $0.isFinite ? min(100, max(0, $0)) : nil }
        precipitation = try c.decodeIfPresent(StylingPrecipitation.self, forKey: .precipitation)
        wind = try c.decodeIfPresent(StylingWind.self, forKey: .wind)
        observedAt = try c.decodeIfPresent(Date.self, forKey: .observedAt)
        validUntil = try c.decodeIfPresent(Date.self, forKey: .validUntil)
        fieldEvidence = try c.decodeIfPresent([String: StylingSceneFieldEvidence].self, forKey: .fieldEvidence) ?? [:]
    }
    init(
        temperatureRange: StylingTemperatureRange? = nil,
        feelsLikeRange: StylingTemperatureRange? = nil,
        humidityPercent: Double? = nil,
        precipitation: StylingPrecipitation? = nil,
        wind: StylingWind? = nil,
        observedAt: Date? = nil,
        validUntil: Date? = nil,
        fieldEvidence: [String: StylingSceneFieldEvidence] = [:]
    ) {
        self.temperatureRange = temperatureRange
        self.feelsLikeRange = feelsLikeRange
        self.humidityPercent = humidityPercent.flatMap { $0.isFinite ? min(100, max(0, $0)) : nil }
        self.precipitation = precipitation
        self.wind = wind
        self.observedAt = observedAt
        self.validUntil = validUntil
        self.fieldEvidence = fieldEvidence
    }

    func isFresh(at date: Date = Date()) -> Bool {
        guard date.timeIntervalSinceReferenceDate.isFinite else { return false }
        guard let validUntil else { return true }
        guard validUntil.timeIntervalSinceReferenceDate.isFinite else { return false }
        return date <= validUntil
    }

    /// Structured weather facts are usable only when their own field evidence exists
    /// and both the snapshot and field-level validity windows are current.
    func isFieldFresh(_ field: String, at date: Date = Date()) -> Bool {
        guard isFresh(at: date), let evidence = fieldEvidence[field] else { return false }
        return evidence.isValid(at: date)
    }

    func freshFieldEvidence(at date: Date = Date()) -> [String: StylingSceneFieldEvidence] {
        guard isFresh(at: date) else { return [:] }
        return fieldEvidence.filter { $0.value.isValid(at: date) }
    }
}

enum StylingIndoorOutdoor: String, Codable, Hashable, Sendable {
    case indoor
    case outdoor
    case mixed
    case unknown
}

/// Destination identity is kept separate from the venue inside that destination.
/// Coordinates and time zone are optional; absent or invalid values remain unknown.
struct StylingDestinationContext: Codable, Hashable, Sendable {
    var city: String?
    var region: String?
    var countryCode: String?
    var latitude: Double?
    var longitude: Double?
    var timeZoneIdentifier: String?
    var evidence: StylingSceneFieldEvidence?

    init(
        city: String? = nil,
        region: String? = nil,
        countryCode: String? = nil,
        latitude: Double? = nil,
        longitude: Double? = nil,
        timeZoneIdentifier: String? = nil,
        evidence: StylingSceneFieldEvidence? = nil
    ) {
        self.city = city
        self.region = region
        self.countryCode = countryCode?.uppercased()
        let validCoordinates = latitude.map { $0.isFinite && (-90...90).contains($0) } == true
            && longitude.map { $0.isFinite && (-180...180).contains($0) } == true
        self.latitude = validCoordinates ? latitude : nil
        self.longitude = validCoordinates ? longitude : nil
        self.timeZoneIdentifier = timeZoneIdentifier.flatMap { TimeZone(identifier: $0) == nil ? nil : $0 }
        self.evidence = evidence
    }

    private enum CodingKeys: String, CodingKey {
        case city, region, countryCode, latitude, longitude, timeZoneIdentifier, evidence
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.init(
            city: try container.decodeIfPresent(String.self, forKey: .city),
            region: try container.decodeIfPresent(String.self, forKey: .region),
            countryCode: try container.decodeIfPresent(String.self, forKey: .countryCode),
            latitude: try container.decodeIfPresent(Double.self, forKey: .latitude),
            longitude: try container.decodeIfPresent(Double.self, forKey: .longitude),
            timeZoneIdentifier: try container.decodeIfPresent(String.self, forKey: .timeZoneIdentifier),
            evidence: try container.decodeIfPresent(StylingSceneFieldEvidence.self, forKey: .evidence)
        )
    }
}

enum StylingVenueCategory: String, Codable, Hashable, Sendable {
    case office
    case restaurant
    case cafe
    case shoppingMall
    case home
    case outdoorAttraction
    case transitHub
    case school
    case hotel
    case eventSpace
    case unknown

    /// Category supplies only a conservative indoor/outdoor default.
    /// Explicit venue exposure always takes precedence.
    var defaultIndoorOutdoor: StylingIndoorOutdoor {
        switch self {
        case .office, .restaurant, .cafe, .shoppingMall, .home, .school, .hotel, .eventSpace:
            return .indoor
        case .outdoorAttraction:
            return .outdoor
        case .transitHub:
            return .mixed
        case .unknown:
            return .unknown
        }
    }
}

struct StylingVenueContext: Codable, Hashable, Sendable {
    var name: String?
    /// Original provider/user label retained for display only.
    var venueType: String?
    var category: StylingVenueCategory?
    var indoorOutdoor: StylingIndoorOutdoor
    var climateNotes: [String]
    var evidence: StylingSceneFieldEvidence?

    /// Explicit indoor/outdoor input wins; category is only a fallback.
    var resolvedIndoorOutdoor: StylingIndoorOutdoor {
        indoorOutdoor == .unknown ? (category ?? .unknown).defaultIndoorOutdoor : indoorOutdoor
    }

    init(
        name: String? = nil,
        venueType: String? = nil,
        category: StylingVenueCategory? = nil,
        indoorOutdoor: StylingIndoorOutdoor = .unknown,
        climateNotes: [String] = [],
        evidence: StylingSceneFieldEvidence? = nil
    ) {
        self.name = name
        self.venueType = venueType
        self.category = category
        self.indoorOutdoor = indoorOutdoor
        self.climateNotes = climateNotes
        self.evidence = evidence
    }
}

enum StylingOccasionCategory: String, Codable, Hashable, Sendable {
    case everyday
    case commute
    case businessMeeting
    case businessFormal
    case interview
    case wedding
    case date
    case socialGathering
    case sports
    case outdoorActivity
    case travel
    case unknown

    /// Default guidance only. It never creates a hard constraint.
    var defaultFormalityLevel: StylingFormalityLevel? {
        switch self {
        case .everyday, .sports, .outdoorActivity: return .casual
        case .commute, .date, .socialGathering, .travel: return .smartCasual
        case .businessMeeting: return .businessCasual
        case .businessFormal, .interview, .wedding: return .formal
        case .unknown: return nil
        }
    }
}

enum StylingFormalityLevel: String, Codable, Hashable, Sendable {
    case casual
    case smartCasual
    case businessCasual
    case formal
    case blackTie
    case unknown

    var score: Int? {
        switch self {
        case .casual: return 1
        case .smartCasual: return 2
        case .businessCasual: return 3
        case .formal: return 4
        case .blackTie: return 5
        case .unknown: return nil
        }
    }
}

/// Structured clothing intensity, separate from the display label and occasion name.
enum StylingAttireIntensity: String, Codable, Hashable, Sendable {
    case relaxed
    case everyday
    case polished
    case professional
    case ceremonial
    case athletic
    case unknown

    var formalityLevel: StylingFormalityLevel? {
        switch self {
        case .relaxed: return .casual
        case .everyday: return .smartCasual
        case .polished: return .businessCasual
        case .professional: return .formal
        case .ceremonial: return .blackTie
        case .athletic: return .casual
        case .unknown: return nil
        }
    }
}

/// Occasion requirements are advisory signals. They never create hard exclusions.
enum StylingOccasionRequirement: String, Codable, Hashable, Sendable {
    case outerwear
    case footwear
    case polishedFootwear
    case layering
}

struct StylingOccasionContext: Codable, Hashable, Sendable {
    /// Human-readable label for display only; never parsed for evaluator decisions.
    var name: String
    var category: StylingOccasionCategory?
    var formalityLevel: StylingFormalityLevel?
    var attireIntensity: StylingAttireIntensity?
    var requirements: [StylingOccasionRequirement]?
    var activityType: String?
    /// Legacy numeric target remains supported for existing callers and stored payloads.
    var formalityTarget: Int?
    var dressCode: String?
    /// Descriptive requirements are guidance; only existing explicit user boundaries are hard constraints.
    var explicitRequirements: [String]
    var evidence: StylingSceneFieldEvidence?

    var resolvedCategory: StylingOccasionCategory { category ?? .unknown }

    var resolvedFormalityTarget: Int? {
        if let formalityTarget { return min(5, max(1, formalityTarget)) }
        return (formalityLevel ?? attireIntensity?.formalityLevel ?? resolvedCategory.defaultFormalityLevel)?.score
    }

    init(
        name: String,
        category: StylingOccasionCategory? = nil,
        formalityLevel: StylingFormalityLevel? = nil,
        attireIntensity: StylingAttireIntensity? = nil,
        requirements: [StylingOccasionRequirement]? = nil,
        activityType: String? = nil,
        formalityTarget: Int? = nil,
        dressCode: String? = nil,
        explicitRequirements: [String] = [],
        evidence: StylingSceneFieldEvidence? = nil
    ) {
        self.name = name
        self.category = category
        self.formalityLevel = formalityLevel
        self.attireIntensity = attireIntensity
        self.requirements = requirements
        self.activityType = activityType
        self.formalityTarget = formalityTarget.map { min(5, max(1, $0)) }
        self.dressCode = dressCode
        self.explicitRequirements = explicitRequirements
        self.evidence = evidence
    }

    private enum CodingKeys: String, CodingKey {
        case name, category, formalityLevel, attireIntensity, requirements
        case activityType, formalityTarget, dressCode, explicitRequirements, evidence
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        name = try container.decode(String.self, forKey: .name)
        category = try container.decodeIfPresent(StylingOccasionCategory.self, forKey: .category)
        formalityLevel = try container.decodeIfPresent(StylingFormalityLevel.self, forKey: .formalityLevel)
        attireIntensity = try container.decodeIfPresent(StylingAttireIntensity.self, forKey: .attireIntensity)
        requirements = try container.decodeIfPresent([StylingOccasionRequirement].self, forKey: .requirements)
        activityType = try container.decodeIfPresent(String.self, forKey: .activityType)
        let decodedFormalityTarget = try container.decodeIfPresent(Int.self, forKey: .formalityTarget)
        formalityTarget = decodedFormalityTarget.map { min(5, max(1, $0)) }
        dressCode = try container.decodeIfPresent(String.self, forKey: .dressCode)
        explicitRequirements = try container.decodeIfPresent([String].self, forKey: .explicitRequirements) ?? []
        evidence = try container.decodeIfPresent(StylingSceneFieldEvidence.self, forKey: .evidence)
    }
}

enum StylingSeason: String, Codable, Hashable, Sendable {
    case spring
    case summer
    case autumn
    case winter
    case rainySeason
    case drySeason
    case unknown
}

enum StylingHemisphere: String, Codable, Hashable, Sendable {
    case northern
    case southern
    case equatorial
    case unknown
}

struct StylingSeasonContext: Codable, Hashable, Sendable {
    var season: StylingSeason
    var hemisphere: StylingHemisphere
    var effectiveDate: Date?
    var evidence: StylingSceneFieldEvidence?

    init(
        season: StylingSeason = .unknown,
        hemisphere: StylingHemisphere = .unknown,
        effectiveDate: Date? = nil,
        evidence: StylingSceneFieldEvidence? = nil
    ) {
        self.season = season
        self.hemisphere = hemisphere
        self.effectiveDate = effectiveDate
        self.evidence = evidence
    }
}

struct StylingTravelContext: Codable, Hashable, Sendable {
    var commuteMode: CommuteMode
    var activityLevel: ActivityLevel
    var expectedOutdoorExposureMinutes: Int?
    var evidence: [String: StylingSceneFieldEvidence]

    private enum CodingKeys: String, CodingKey {
        case commuteMode, activityLevel, expectedOutdoorExposureMinutes, evidence
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.init(
            commuteMode: try container.decode(CommuteMode.self, forKey: .commuteMode),
            activityLevel: try container.decode(ActivityLevel.self, forKey: .activityLevel),
            expectedOutdoorExposureMinutes: try container.decodeIfPresent(Int.self, forKey: .expectedOutdoorExposureMinutes),
            evidence: try container.decode([String: StylingSceneFieldEvidence].self, forKey: .evidence)
        )
    }

    init(
        commuteMode: CommuteMode = .unknown,
        activityLevel: ActivityLevel = .unknown,
        expectedOutdoorExposureMinutes: Int? = nil,
        evidence: [String: StylingSceneFieldEvidence] = [:]
    ) {
        self.commuteMode = commuteMode
        self.activityLevel = activityLevel
        self.expectedOutdoorExposureMinutes = expectedOutdoorExposureMinutes.map { min(1440, max(0, $0)) }
        self.evidence = evidence
    }
}

struct StylingSceneEnvironment: Codable, Hashable, Sendable {
    var occasion: StylingOccasionContext
    var destination: StylingDestinationContext?
    var venue: StylingVenueContext?
    var weather: StylingSceneWeather?
    var season: StylingSeasonContext?
    var travel: StylingTravelContext?

    init(
        occasion: StylingOccasionContext,
        destination: StylingDestinationContext? = nil,
        venue: StylingVenueContext? = nil,
        weather: StylingSceneWeather? = nil,
        season: StylingSeasonContext? = nil,
        travel: StylingTravelContext? = nil
    ) {
        self.occasion = occasion
        self.destination = destination
        self.venue = venue
        self.weather = weather
        self.season = season
        self.travel = travel
    }
}

/// Projects structured facts into the legacy-compatible request fields while retaining
/// the complete evidence-rich scene object for the evaluator and future app integration.
enum StylingSceneEnvironmentAdapter {
    static func applying(_ environment: StylingSceneEnvironment, to request: StylingRequest) -> StylingRequest {
        var mapped = request
        let effective = merging(existing: request.sceneEnvironment, incoming: environment)
        mapped.sceneEnvironment = effective
        mapped.lifestyle.occasion = effective.occasion.name

        if let venue = effective.venue {
            mapped.lifestyle.venue = venue.venueType ?? venue.name
        }
        if let travel = effective.travel {
            mapped.lifestyle.commuteMode = travel.commuteMode
            mapped.lifestyle.activityLevel = travel.activityLevel
            mapped.lifestyle.expectedOutdoorExposureMinutes = travel.expectedOutdoorExposureMinutes
        }
        if let weather = effective.weather, weather.isFresh() {
            var legacyWeather = mapped.lifestyle.weather
            if weather.isFieldFresh("feelsLikeRange"),
               let range = weather.feelsLikeRange, let midpoint = range.midpointCelsius {
                legacyWeather.feelsLikeCelsius = midpoint
            }
            if weather.isFieldFresh("humidityPercent"), let humidity = weather.humidityPercent {
                legacyWeather.humidityPercent = humidity
            }
            if weather.isFieldFresh("precipitation"),
               let probability = weather.precipitation?.probabilityPercent {
                legacyWeather.precipitationProbability = probability
            }
            if weather.isFieldFresh("wind"), let speed = weather.wind?.speedKPH {
                legacyWeather.windSpeedKPH = speed
            }
            if weather.isFieldFresh("wind"), let force = weather.wind?.beaufortForce {
                legacyWeather.windForceBeaufort = force
            }
            if weather.isFieldFresh("precipitation"), let raining = weather.precipitation?.isRaining {
                legacyWeather.isRaining = raining
            }
            mapped.lifestyle.weather = legacyWeather
        }
        return mapped
    }

    private static func merging(
        existing: StylingSceneEnvironment?,
        incoming: StylingSceneEnvironment
    ) -> StylingSceneEnvironment {
        guard let existing else { return incoming }
        return StylingSceneEnvironment(
            occasion: preferExistingUserSelection(
                existing.occasion, incoming.occasion,
                existingEvidence: existing.occasion.evidence,
                incomingEvidence: incoming.occasion.evidence
            ),
            destination: preferExistingUserSelection(
                existing.destination, incoming.destination,
                existingEvidence: existing.destination?.evidence,
                incomingEvidence: incoming.destination?.evidence
            ),
            venue: preferExistingUserSelection(
                existing.venue, incoming.venue,
                existingEvidence: existing.venue?.evidence,
                incomingEvidence: incoming.venue?.evidence
            ),
            weather: mergingWeather(existing: existing.weather, incoming: incoming.weather),
            season: preferExistingUserSelection(
                existing.season, incoming.season,
                existingEvidence: existing.season?.evidence,
                incomingEvidence: incoming.season?.evidence
            ),
            travel: mergingTravel(existing: existing.travel, incoming: incoming.travel)
        )
    }

    private static func preferExistingUserSelection<Value>(
        _ existing: Value,
        _ incoming: Value,
        existingEvidence: StylingSceneFieldEvidence?,
        incomingEvidence: StylingSceneFieldEvidence?
    ) -> Value {
        if existingEvidence?.source == .userSelected,
           incomingEvidence?.source != .userSelected {
            return existing
        }
        return incoming
    }

    private static func preferExistingUserSelection<Value>(
        _ existing: Value?,
        _ incoming: Value?,
        existingEvidence: StylingSceneFieldEvidence?,
        incomingEvidence: StylingSceneFieldEvidence?
    ) -> Value? {
        guard let existing else { return incoming }
        guard let incoming else { return existing }
        if existingEvidence?.source == .userSelected,
           incomingEvidence?.source != .userSelected {
            return existing
        }
        return incoming
    }

    private static func mergingTravel(
        existing: StylingTravelContext?,
        incoming: StylingTravelContext?
    ) -> StylingTravelContext? {
        guard let existing else { return incoming }
        guard var incoming else { return existing }
        for field in ["commuteMode", "activityLevel", "expectedOutdoorExposureMinutes"] {
            let oldEvidence = existing.evidence[field]
            let newEvidence = incoming.evidence[field]
            if oldEvidence?.source == .userSelected, newEvidence?.source != .userSelected {
                switch field {
                case "commuteMode": incoming.commuteMode = existing.commuteMode
                case "activityLevel": incoming.activityLevel = existing.activityLevel
                case "expectedOutdoorExposureMinutes":
                    incoming.expectedOutdoorExposureMinutes = existing.expectedOutdoorExposureMinutes
                default: break
                }
                incoming.evidence[field] = oldEvidence
            }
        }
        return incoming
    }

    private static func mergingWeather(
        existing: StylingSceneWeather?,
        incoming: StylingSceneWeather?
    ) -> StylingSceneWeather? {
        guard let existing else { return incoming }
        guard let incoming else { return existing }

        func select<Value>(
            field: String,
            existingValue: Value?,
            incomingValue: Value?,
            existingEvidence: StylingSceneFieldEvidence?,
            incomingEvidence: StylingSceneFieldEvidence?
        ) -> (Value?, StylingSceneFieldEvidence?) {
            let oldIsFresh = existingEvidence?.isValid() == true && existing.isFieldFresh(field)
            let newIsFresh = incomingEvidence?.isValid() == true && incoming.isFieldFresh(field)
            if oldIsFresh, existingEvidence?.source == .userSelected,
               incomingEvidence?.source != .userSelected {
                return (existingValue, existingEvidence)
            }
            if newIsFresh { return (incomingValue, incomingEvidence) }
            if oldIsFresh { return (existingValue, existingEvidence) }
            return (nil, nil)
        }

        let temperature = select(
            field: "temperatureRange",
            existingValue: existing.temperatureRange,
            incomingValue: incoming.temperatureRange,
            existingEvidence: existing.fieldEvidence["temperatureRange"],
            incomingEvidence: incoming.fieldEvidence["temperatureRange"]
        )
        let feelsLike = select(
            field: "feelsLikeRange",
            existingValue: existing.feelsLikeRange,
            incomingValue: incoming.feelsLikeRange,
            existingEvidence: existing.fieldEvidence["feelsLikeRange"],
            incomingEvidence: incoming.fieldEvidence["feelsLikeRange"]
        )
        let humidity = select(
            field: "humidityPercent",
            existingValue: existing.humidityPercent,
            incomingValue: incoming.humidityPercent,
            existingEvidence: existing.fieldEvidence["humidityPercent"],
            incomingEvidence: incoming.fieldEvidence["humidityPercent"]
        )
        let precipitation = select(
            field: "precipitation",
            existingValue: existing.precipitation,
            incomingValue: incoming.precipitation,
            existingEvidence: existing.fieldEvidence["precipitation"],
            incomingEvidence: incoming.fieldEvidence["precipitation"]
        )
        let wind = select(
            field: "wind",
            existingValue: existing.wind,
            incomingValue: incoming.wind,
            existingEvidence: existing.fieldEvidence["wind"],
            incomingEvidence: incoming.fieldEvidence["wind"]
        )

        var evidence: [String: StylingSceneFieldEvidence] = [:]
        for (key, value) in [
            ("temperatureRange", temperature.1),
            ("feelsLikeRange", feelsLike.1),
            ("humidityPercent", humidity.1),
            ("precipitation", precipitation.1),
            ("wind", wind.1)
        ] {
            if let value { evidence[key] = value }
        }
        return StylingSceneWeather(
            temperatureRange: temperature.0,
            feelsLikeRange: feelsLike.0,
            humidityPercent: humidity.0,
            precipitation: precipitation.0,
            wind: wind.0,
            observedAt: incoming.observedAt ?? existing.observedAt,
            validUntil: nil,
            fieldEvidence: evidence
        )
    }
}
