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
        self.confidence = min(1, max(0, confidence))
        self.sourceName = sourceName
        self.capturedAt = capturedAt
        self.validFrom = validFrom
        self.validUntil = validUntil
    }

    func isValid(at date: Date = Date()) -> Bool {
        if let validFrom, date < validFrom { return false }
        if let validUntil, date > validUntil { return false }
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
        return (minimumCelsius + maximumCelsius) / 2
    }
}

struct StylingPrecipitation: Codable, Hashable, Sendable {
    var probabilityPercent: Double?
    var amountMillimeters: Double?
    var isRaining: Bool?

    init(probabilityPercent: Double? = nil, amountMillimeters: Double? = nil, isRaining: Bool? = nil) {
        self.probabilityPercent = probabilityPercent.map { min(100, max(0, $0)) }
        self.amountMillimeters = amountMillimeters.map { max(0, $0) }
        self.isRaining = isRaining
    }
}

struct StylingWind: Codable, Hashable, Sendable {
    var speedKPH: Double?
    var gustKPH: Double?
    var beaufortForce: Int?

    init(speedKPH: Double? = nil, gustKPH: Double? = nil, beaufortForce: Int? = nil) {
        self.speedKPH = speedKPH.map { max(0, $0) }
        self.gustKPH = gustKPH.map { max(0, $0) }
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
        self.humidityPercent = humidityPercent.map { min(100, max(0, $0)) }
        self.precipitation = precipitation
        self.wind = wind
        self.observedAt = observedAt
        self.validUntil = validUntil
        self.fieldEvidence = fieldEvidence
    }

    func isFresh(at date: Date = Date()) -> Bool {
        validUntil.map { date <= $0 } ?? true
    }

    /// A field is usable only while both the weather snapshot and its own evidence are valid.
    /// Missing field evidence preserves the legacy snapshot-level validity behavior.
    func isFieldFresh(_ field: String, at date: Date = Date()) -> Bool {
        guard isFresh(at: date) else { return false }
        return fieldEvidence[field]?.isValid(at: date) ?? true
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
}

struct StylingVenueContext: Codable, Hashable, Sendable {
    var name: String?
    var venueType: String?
    var indoorOutdoor: StylingIndoorOutdoor
    var climateNotes: [String]
    var evidence: StylingSceneFieldEvidence?

    init(
        name: String? = nil,
        venueType: String? = nil,
        indoorOutdoor: StylingIndoorOutdoor = .unknown,
        climateNotes: [String] = [],
        evidence: StylingSceneFieldEvidence? = nil
    ) {
        self.name = name
        self.venueType = venueType
        self.indoorOutdoor = indoorOutdoor
        self.climateNotes = climateNotes
        self.evidence = evidence
    }
}

struct StylingOccasionContext: Codable, Hashable, Sendable {
    var name: String
    var activityType: String?
    var formalityTarget: Int?
    var dressCode: String?
    /// Descriptive requirements are guidance; only existing explicit user boundaries are hard constraints.
    var explicitRequirements: [String]
    var evidence: StylingSceneFieldEvidence?

    init(
        name: String,
        activityType: String? = nil,
        formalityTarget: Int? = nil,
        dressCode: String? = nil,
        explicitRequirements: [String] = [],
        evidence: StylingSceneFieldEvidence? = nil
    ) {
        self.name = name
        self.activityType = activityType
        self.formalityTarget = formalityTarget.map { min(5, max(1, $0)) }
        self.dressCode = dressCode
        self.explicitRequirements = explicitRequirements
        self.evidence = evidence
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
        mapped.sceneEnvironment = environment
        mapped.lifestyle.occasion = environment.occasion.name

        if let venue = environment.venue {
            mapped.lifestyle.venue = venue.venueType ?? venue.name
        }
        if let travel = environment.travel {
            mapped.lifestyle.commuteMode = travel.commuteMode
            mapped.lifestyle.activityLevel = travel.activityLevel
            mapped.lifestyle.expectedOutdoorExposureMinutes = travel.expectedOutdoorExposureMinutes
        }
        if let weather = environment.weather, weather.isFresh() {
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
}
