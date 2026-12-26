import Foundation

// MARK: - Stable vocabulary for the rebuilt styling engine

/// Garment roles are intentionally descriptive. They do not encode a fixed outfit formula.
enum StylingGarmentRole: String, Codable, CaseIterable, Sendable {
    case top
    case bottom
    case onePiece
    case outerwear
    case shoes
    case bag
    case accessory
}

/// Stable accessory vocabulary projected from the legacy wardrobe without changing its single accessory role.
enum StylingAccessoryKind: String, Codable, CaseIterable, Hashable, Sendable {
    case scarf
    case belt
    case watch
    case hat
    case jewelry
    case glasses
    case tie
}

enum GarmentAvailability: String, Codable, Sendable {
    case available
    case dirty
    case washing
    case stored
    case unavailable
}

enum GarmentFitObservation: String, Codable, Sendable {
    case unknown
    case tooSmall
    case comfortable
    case tooLarge
}

enum StyleExpression: String, Codable, CaseIterable, Sendable {
    /// Quiet, natural everyday expression. This is Sofu's default.
    case understated
    /// Clearly expresses the user's style without becoming costume-like.
    case distinctive
    /// Deliberately experimental, only when the user or occasion calls for it.
    case experimental
}

enum CommuteMode: String, Codable, Sendable {
    case walking
    case publicTransit
    case driving
    case cycling
    case motorcycle
    case mixed
    case unknown
}

enum ActivityLevel: String, Codable, Sendable {
    case mostlySeated
    case lightMovement
    case extensiveWalking
    case outdoorActivity
    case unknown
}

// MARK: - Normalized wardrobe facts

/// A normalized, read-only projection of a wardrobe item for styling decisions.
/// The original Item remains the source of truth during migration.
struct StylingAttributeEvidence: Codable, Hashable, Sendable {
    var attribute: String
    var source: String
    var confirmationState: String
    var confidence: Double
    var originalItemID: String
}

struct StylingGarment: Codable, Hashable, Sendable, Identifiable {
    var id: String
    var name: String
    var role: StylingGarmentRole
    /// Optional subtype for accessory-role garments; nil means the specific kind is not established.
    var accessoryKind: StylingAccessoryKind?
    var isCategoryKnown: Bool
    var colorHex: String?
    var secondaryColorHex: String?
    var colorFamily: String?
    var colorTone: String?
    /// Existing garment line label; descriptive only, never an exclusion gate.
    var garmentLine: String?
    var taste: ItemTaste?
    var isAccent: Bool
    var styleCues: [String]
    var silhouette: String?
    var fit: String?
    var fitObservation: GarmentFitObservation
    var length: String?
    var fabric: String?
    var materialFeel: String?
    /// Read-only legacy wardrobe detail projection. Item remains the persisted source of truth.
    var garmentKind: String?
    var styleName: String?
    var legacyTags: [String]?
    var collar: String?
    var sleeve: String?
    var sleeveType: String?
    var neckline: String?
    var thickness: String?
    var waistRise: String?
    var legLength: String?
    var coatLength: String?
    var structure: String?
    var sheen: String?
    var knit: String?
    var ripped: Bool?
    var jewelrySubtype: String?
    var metal: String?
    var hatStyle: String?
    var glassesStyle: String?
    var fitExtreme: String?
    var fitFeedback: String?
    var formality: Int?
    var warmthLevel: Int?
    var minimumComfortTemperature: Int?
    var maximumComfortTemperature: Int?
    var seasonTags: [String]
    var occasionTags: [String]
    var availability: GarmentAvailability
    var isOwned: Bool
    var isMutedByUser: Bool
    /// Derived from the legacy Item ownership/source contract. Nil means the source signal was absent in an older payload or is ambiguous.
    var isWishlistEntry: Bool?
    /// Confidence is field-specific (0...1); unknown facts stay nil rather than being guessed.
    var fieldConfidence: [String: Double]
    var fieldEvidence: [String: StylingAttributeEvidence]?

    private enum CodingKeys: String, CodingKey {
        case id, name, role, accessoryKind, isCategoryKnown, colorHex, secondaryColorHex, colorFamily, colorTone
        case garmentLine, taste, isAccent, styleCues, silhouette, fit, fitObservation, length, fabric, materialFeel
        case garmentKind, styleName, legacyTags, collar, sleeve, sleeveType, neckline, thickness, waistRise, legLength
        case coatLength, structure, sheen, knit, ripped, jewelrySubtype, metal, hatStyle, glassesStyle, fitExtreme, fitFeedback
        case formality, warmthLevel, minimumComfortTemperature, maximumComfortTemperature, seasonTags, occasionTags
        case availability, isOwned, isMutedByUser, isWishlistEntry, fieldConfidence, fieldEvidence
    }
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id); name = try c.decode(String.self, forKey: .name)
        role = try c.decode(StylingGarmentRole.self, forKey: .role)
        accessoryKind = try c.decodeIfPresent(StylingAccessoryKind.self, forKey: .accessoryKind)
        isCategoryKnown = try c.decodeIfPresent(Bool.self, forKey: .isCategoryKnown) ?? true
        colorHex = try c.decodeIfPresent(String.self, forKey: .colorHex); secondaryColorHex = try c.decodeIfPresent(String.self, forKey: .secondaryColorHex)
        colorFamily = try c.decodeIfPresent(String.self, forKey: .colorFamily); colorTone = try c.decodeIfPresent(String.self, forKey: .colorTone)
        garmentLine = try c.decodeIfPresent(String.self, forKey: .garmentLine); taste = try c.decodeIfPresent(ItemTaste.self, forKey: .taste)
        isAccent = try c.decodeIfPresent(Bool.self, forKey: .isAccent) ?? false; styleCues = try c.decodeIfPresent([String].self, forKey: .styleCues) ?? []
        silhouette = try c.decodeIfPresent(String.self, forKey: .silhouette); fit = try c.decodeIfPresent(String.self, forKey: .fit)
        fitObservation = try c.decodeIfPresent(GarmentFitObservation.self, forKey: .fitObservation) ?? .unknown
        length = try c.decodeIfPresent(String.self, forKey: .length); fabric = try c.decodeIfPresent(String.self, forKey: .fabric)
        materialFeel = try c.decodeIfPresent(String.self, forKey: .materialFeel); garmentKind = try c.decodeIfPresent(String.self, forKey: .garmentKind)
        styleName = try c.decodeIfPresent(String.self, forKey: .styleName); legacyTags = try c.decodeIfPresent([String].self, forKey: .legacyTags)
        collar = try c.decodeIfPresent(String.self, forKey: .collar); sleeve = try c.decodeIfPresent(String.self, forKey: .sleeve)
        sleeveType = try c.decodeIfPresent(String.self, forKey: .sleeveType); neckline = try c.decodeIfPresent(String.self, forKey: .neckline)
        thickness = try c.decodeIfPresent(String.self, forKey: .thickness); waistRise = try c.decodeIfPresent(String.self, forKey: .waistRise)
        legLength = try c.decodeIfPresent(String.self, forKey: .legLength); coatLength = try c.decodeIfPresent(String.self, forKey: .coatLength)
        structure = try c.decodeIfPresent(String.self, forKey: .structure); sheen = try c.decodeIfPresent(String.self, forKey: .sheen)
        knit = try c.decodeIfPresent(String.self, forKey: .knit); ripped = try c.decodeIfPresent(Bool.self, forKey: .ripped)
        jewelrySubtype = try c.decodeIfPresent(String.self, forKey: .jewelrySubtype); metal = try c.decodeIfPresent(String.self, forKey: .metal)
        hatStyle = try c.decodeIfPresent(String.self, forKey: .hatStyle); glassesStyle = try c.decodeIfPresent(String.self, forKey: .glassesStyle)
        fitExtreme = try c.decodeIfPresent(String.self, forKey: .fitExtreme); fitFeedback = try c.decodeIfPresent(String.self, forKey: .fitFeedback)
        formality = try c.decodeIfPresent(Int.self, forKey: .formality).map { min(5, max(1, $0)) }
        warmthLevel = try c.decodeIfPresent(Int.self, forKey: .warmthLevel).map { min(5, max(1, $0)) }
        minimumComfortTemperature = try c.decodeIfPresent(Int.self, forKey: .minimumComfortTemperature)
        maximumComfortTemperature = try c.decodeIfPresent(Int.self, forKey: .maximumComfortTemperature)
        seasonTags = try c.decodeIfPresent([String].self, forKey: .seasonTags) ?? []; occasionTags = try c.decodeIfPresent([String].self, forKey: .occasionTags) ?? []
        availability = try c.decodeIfPresent(GarmentAvailability.self, forKey: .availability) ?? .available
        isOwned = try c.decodeIfPresent(Bool.self, forKey: .isOwned) ?? true; isMutedByUser = try c.decodeIfPresent(Bool.self, forKey: .isMutedByUser) ?? false
        isWishlistEntry = try c.decodeIfPresent(Bool.self, forKey: .isWishlistEntry)
        let values = try c.decodeIfPresent([String: Double].self, forKey: .fieldConfidence) ?? [:]
        fieldConfidence = values.mapValues { $0.isFinite ? min(1, max(0, $0)) : 0 }
        fieldEvidence = try c.decodeIfPresent([String: StylingAttributeEvidence].self, forKey: .fieldEvidence)
    }
    init(
        id: String,
        name: String,
        role: StylingGarmentRole,
        accessoryKind: StylingAccessoryKind? = nil,
        isCategoryKnown: Bool = true,
        colorHex: String? = nil,
        secondaryColorHex: String? = nil,
        colorFamily: String? = nil,
        colorTone: String? = nil,
        garmentLine: String? = nil,
        taste: ItemTaste? = nil,
        isAccent: Bool = false,
        styleCues: [String] = [],
        silhouette: String? = nil,
        fit: String? = nil,
        fitObservation: GarmentFitObservation = .unknown,
        length: String? = nil,
        fabric: String? = nil,
        materialFeel: String? = nil,
        garmentKind: String? = nil,
        styleName: String? = nil,
        legacyTags: [String]? = nil,
        collar: String? = nil,
        sleeve: String? = nil,
        sleeveType: String? = nil,
        neckline: String? = nil,
        thickness: String? = nil,
        waistRise: String? = nil,
        legLength: String? = nil,
        coatLength: String? = nil,
        structure: String? = nil,
        sheen: String? = nil,
        knit: String? = nil,
        ripped: Bool? = nil,
        jewelrySubtype: String? = nil,
        metal: String? = nil,
        hatStyle: String? = nil,
        glassesStyle: String? = nil,
        fitExtreme: String? = nil,
        fitFeedback: String? = nil,
        formality: Int? = nil,
        warmthLevel: Int? = nil,
        minimumComfortTemperature: Int? = nil,
        maximumComfortTemperature: Int? = nil,
        seasonTags: [String] = [],
        occasionTags: [String] = [],
        availability: GarmentAvailability = .available,
        isOwned: Bool = true,
        isMutedByUser: Bool = false,
        isWishlistEntry: Bool? = false,
        fieldConfidence: [String: Double] = [:],
        fieldEvidence: [String: StylingAttributeEvidence]? = nil
    ) {
        self.id = id
        self.name = name
        self.role = role
        self.accessoryKind = accessoryKind
        self.isCategoryKnown = isCategoryKnown
        self.colorHex = colorHex
        self.secondaryColorHex = secondaryColorHex
        self.colorFamily = colorFamily
        self.colorTone = colorTone
        self.garmentLine = garmentLine
        self.taste = taste
        self.isAccent = isAccent
        self.styleCues = styleCues
        self.silhouette = silhouette
        self.fit = fit
        self.fitObservation = fitObservation
        self.length = length
        self.fabric = fabric
        self.materialFeel = materialFeel
        self.garmentKind = garmentKind
        self.styleName = styleName
        self.legacyTags = legacyTags
        self.collar = collar
        self.sleeve = sleeve
        self.sleeveType = sleeveType
        self.neckline = neckline
        self.thickness = thickness
        self.waistRise = waistRise
        self.legLength = legLength
        self.coatLength = coatLength
        self.structure = structure
        self.sheen = sheen
        self.knit = knit
        self.ripped = ripped
        self.jewelrySubtype = jewelrySubtype
        self.metal = metal
        self.hatStyle = hatStyle
        self.glassesStyle = glassesStyle
        self.fitExtreme = fitExtreme
        self.fitFeedback = fitFeedback
        self.formality = formality.map { min(5, max(1, $0)) }
        self.warmthLevel = warmthLevel.map { min(5, max(1, $0)) }
        self.minimumComfortTemperature = minimumComfortTemperature
        self.maximumComfortTemperature = maximumComfortTemperature
        self.seasonTags = seasonTags
        self.occasionTags = occasionTags
        self.availability = availability
        self.isOwned = isOwned
        self.isMutedByUser = isMutedByUser
        self.isWishlistEntry = isWishlistEntry
        self.fieldConfidence = fieldConfidence.mapValues { value in
            value.isFinite ? min(1, max(0, value)) : 0
        }
        self.fieldEvidence = fieldEvidence
    }
}

// MARK: - User understanding

struct BodyProportionProfile: Codable, Hashable, Sendable {
    /// Relative observations, not judgments or body-quality scores.
    var torsoToLegs: Double?
    var shoulderToHip: Double?
    var visualUpperBodyVolume: Double?
    var visualLowerBodyVolume: Double?
    var preferredEmphasis: [String]
    var avoidEmphasis: [String]
    var confidence: Double

    private enum CodingKeys: String, CodingKey {
        case torsoToLegs, shoulderToHip, visualUpperBodyVolume, visualLowerBodyVolume
        case preferredEmphasis, avoidEmphasis, confidence
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let decodedConfidence = try container.decode(Double.self, forKey: .confidence)
        self.init(
            torsoToLegs: try container.decodeIfPresent(Double.self, forKey: .torsoToLegs),
            shoulderToHip: try container.decodeIfPresent(Double.self, forKey: .shoulderToHip),
            visualUpperBodyVolume: try container.decodeIfPresent(Double.self, forKey: .visualUpperBodyVolume),
            visualLowerBodyVolume: try container.decodeIfPresent(Double.self, forKey: .visualLowerBodyVolume),
            preferredEmphasis: try container.decodeIfPresent([String].self, forKey: .preferredEmphasis) ?? [],
            avoidEmphasis: try container.decodeIfPresent([String].self, forKey: .avoidEmphasis) ?? [],
            confidence: decodedConfidence.isFinite ? decodedConfidence : 0
        )
    }

    init(
        torsoToLegs: Double? = nil,
        shoulderToHip: Double? = nil,
        visualUpperBodyVolume: Double? = nil,
        visualLowerBodyVolume: Double? = nil,
        preferredEmphasis: [String] = [],
        avoidEmphasis: [String] = [],
        confidence: Double = 0
    ) {
        self.torsoToLegs = torsoToLegs.flatMap { $0.isFinite ? $0 : nil }
        self.shoulderToHip = shoulderToHip.flatMap { $0.isFinite ? $0 : nil }
        self.visualUpperBodyVolume = visualUpperBodyVolume.flatMap { $0.isFinite ? $0 : nil }
        self.visualLowerBodyVolume = visualLowerBodyVolume.flatMap { $0.isFinite ? $0 : nil }
        self.preferredEmphasis = preferredEmphasis
        self.avoidEmphasis = avoidEmphasis
        self.confidence = confidence.isFinite ? min(1, max(0, confidence)) : 0
    }
}

struct StylingPreferenceProfile: Codable, Hashable, Sendable {
    var preferredStyleFamilies: [String]
    var dislikedStyleFamilies: [String]
    var likedColors: [String]
    var dislikedColors: [String]
    var preferredSilhouettes: [String]
    var comfortNotes: [String]
    var explicitlyAvoidedGarmentIDs: Set<String>
    /// Personal boundaries and positive identity cues from the existing StyleDNA record.
    var styleDNANever: [String]?
    var styleDNALikedDirections: [String]?
    var styleDNAKeep: [String]?
    var styleDNASignatures: [String]?
    var styleDNAGrowth: [String]?
    var styleDNASummary: [String]?
    var styleFamilyWeights: [FamilyWeight]?
    var styleTrackStyleWeights: [String: Double]?
    var styleTrackColorWeights: [String: Double]?
    var styleTrackMaterialWeights: [String: Double]?
    var styleTrackFitWeights: [String: Double]?
    var preferredMaterials: [String]?
    var tasteScalars: [String: Double]?
    var tasteCategories: [String: [String: Double]]?
    var tasteSignals: Double?
    var defaultExpression: StyleExpression

    init(
        preferredStyleFamilies: [String] = [],
        dislikedStyleFamilies: [String] = [],
        likedColors: [String] = [],
        dislikedColors: [String] = [],
        preferredSilhouettes: [String] = [],
        comfortNotes: [String] = [],
        explicitlyAvoidedGarmentIDs: Set<String> = [],
        styleDNANever: [String]? = nil,
        styleDNALikedDirections: [String]? = nil,
        styleDNAKeep: [String]? = nil,
        styleDNASignatures: [String]? = nil,
        styleDNAGrowth: [String]? = nil,
        styleDNASummary: [String]? = nil,
        styleFamilyWeights: [FamilyWeight]? = nil,
        styleTrackStyleWeights: [String: Double]? = nil,
        styleTrackColorWeights: [String: Double]? = nil,
        styleTrackMaterialWeights: [String: Double]? = nil,
        styleTrackFitWeights: [String: Double]? = nil,
        preferredMaterials: [String]? = nil,
        tasteScalars: [String: Double]? = nil,
        tasteCategories: [String: [String: Double]]? = nil,
        tasteSignals: Double? = nil,
        defaultExpression: StyleExpression = .understated
    ) {
        self.preferredStyleFamilies = preferredStyleFamilies
        self.dislikedStyleFamilies = dislikedStyleFamilies
        self.likedColors = likedColors
        self.dislikedColors = dislikedColors
        self.preferredSilhouettes = preferredSilhouettes
        self.comfortNotes = comfortNotes
        self.explicitlyAvoidedGarmentIDs = explicitlyAvoidedGarmentIDs
        self.styleDNANever = styleDNANever
        self.styleDNALikedDirections = styleDNALikedDirections
        self.styleDNAKeep = styleDNAKeep
        self.styleDNASignatures = styleDNASignatures
        self.styleDNAGrowth = styleDNAGrowth
        self.styleDNASummary = styleDNASummary
        self.styleFamilyWeights = styleFamilyWeights
        self.styleTrackStyleWeights = styleTrackStyleWeights
        self.styleTrackColorWeights = styleTrackColorWeights
        self.styleTrackMaterialWeights = styleTrackMaterialWeights
        self.styleTrackFitWeights = styleTrackFitWeights
        self.preferredMaterials = preferredMaterials
        self.tasteScalars = tasteScalars
        self.tasteCategories = tasteCategories
        self.tasteSignals = tasteSignals
        self.defaultExpression = defaultExpression
    }
}

// MARK: - Lifestyle context

struct StylingWeather: Codable, Hashable, Sendable {
    var feelsLikeCelsius: Double?
    var humidityPercent: Double?
    var precipitationProbability: Double?
    var windSpeedKPH: Double?
    /// Preserve the legacy Beaufort value without pretending it is km/h.
    var windForceBeaufort: Int?
    var isRaining: Bool?

    private enum CodingKeys: String, CodingKey {
        case feelsLikeCelsius, humidityPercent, precipitationProbability
        case windSpeedKPH, windForceBeaufort, isRaining
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.init(
            feelsLikeCelsius: try container.decodeIfPresent(Double.self, forKey: .feelsLikeCelsius),
            humidityPercent: try container.decodeIfPresent(Double.self, forKey: .humidityPercent),
            precipitationProbability: try container.decodeIfPresent(Double.self, forKey: .precipitationProbability),
            windSpeedKPH: try container.decodeIfPresent(Double.self, forKey: .windSpeedKPH),
            windForceBeaufort: try container.decodeIfPresent(Int.self, forKey: .windForceBeaufort),
            isRaining: try container.decodeIfPresent(Bool.self, forKey: .isRaining)
        )
    }

    init(
        feelsLikeCelsius: Double? = nil,
        humidityPercent: Double? = nil,
        precipitationProbability: Double? = nil,
        windSpeedKPH: Double? = nil,
        windForceBeaufort: Int? = nil,
        isRaining: Bool? = nil
    ) {
        self.feelsLikeCelsius = feelsLikeCelsius.flatMap { $0.isFinite ? $0 : nil }
        self.humidityPercent = humidityPercent.flatMap { $0.isFinite ? min(100, max(0, $0)) : nil }
        self.precipitationProbability = precipitationProbability.flatMap { $0.isFinite ? min(100, max(0, $0)) : nil }
        self.windSpeedKPH = windSpeedKPH.flatMap { $0.isFinite ? $0 : nil }
        self.windForceBeaufort = windForceBeaufort
        self.isRaining = isRaining
    }
}

struct StylingLifestyleContext: Codable, Hashable, Sendable {
    var occasion: String
    var venue: String?
    var commuteMode: CommuteMode
    var activityLevel: ActivityLevel
    var expectedOutdoorExposureMinutes: Int?
    var weather: StylingWeather
    var userNotes: String?

    init(
        occasion: String = "日常",
        venue: String? = nil,
        commuteMode: CommuteMode = .unknown,
        activityLevel: ActivityLevel = .unknown,
        expectedOutdoorExposureMinutes: Int? = nil,
        weather: StylingWeather = StylingWeather(),
        userNotes: String? = nil
    ) {
        self.occasion = occasion
        self.venue = venue
        self.commuteMode = commuteMode
        self.activityLevel = activityLevel
        self.expectedOutdoorExposureMinutes = expectedOutdoorExposureMinutes
        self.weather = weather
        self.userNotes = userNotes
    }
}

/// Explicit portrait/profile facts used only for optional hair and makeup guidance.
struct StylingAppearanceProfile: Codable, Hashable, Sendable {
    var faceShape: String?
    var hairDescription: String?
    var hairLength: String?
    var hairTexture: String?
    var undertone: String?
    var facialHair: String?
    var gender: String?
    var finishingPreferences: Set<String>
    init(faceShape: String? = nil, hairDescription: String? = nil, hairLength: String? = nil,
         hairTexture: String? = nil, undertone: String? = nil, facialHair: String? = nil,
         gender: String? = nil, finishingPreferences: Set<String> = []) {
        self.faceShape=faceShape; self.hairDescription=hairDescription; self.hairLength=hairLength
        self.hairTexture=hairTexture; self.undertone=undertone; self.facialHair=facialHair
        self.gender=gender; self.finishingPreferences=finishingPreferences
    }
}

struct StylingRequest: Codable, Hashable, Sendable {
    var requestID: String
    var userIntent: String?
    var lifestyle: StylingLifestyleContext
    var expression: StyleExpression
    var preferredGarmentIDs: Set<String>
    var excludedGarmentIDs: Set<String>
    var recentOutfitSignatures: Set<String>
    /// Same-day rejected combinations are excluded completely; recently worn looks are only penalized.
    var excludedOutfitSignatures: Set<String>
    var requestedLookCount: Int
    /// Structured scene facts are transient request input; legacy lifestyle remains compatible.
    var sceneEnvironment: StylingSceneEnvironment?
    /// Transient anchor principles used by evaluation; not persisted user data.
    var stylePrinciples: [StylePrinciple]
    var appearance: StylingAppearanceProfile?
    /// Explicit, independently traceable feedback projection; nil preserves legacy behavior.
    var feedbackLearningResult: StylingFeedbackLearningResult? = nil

    init(
        requestID: String = UUID().uuidString,
        userIntent: String? = nil,
        lifestyle: StylingLifestyleContext = StylingLifestyleContext(),
        expression: StyleExpression = .understated,
        preferredGarmentIDs: Set<String> = [],
        excludedGarmentIDs: Set<String> = [],
        recentOutfitSignatures: Set<String> = [],
        excludedOutfitSignatures: Set<String> = [],
        requestedLookCount: Int = 3,
        sceneEnvironment: StylingSceneEnvironment? = nil,
        stylePrinciples: [StylePrinciple] = [],
        appearance: StylingAppearanceProfile? = nil,
        feedbackLearningResult: StylingFeedbackLearningResult? = nil
    ) {
        self.requestID = requestID
        self.userIntent = userIntent
        self.lifestyle = lifestyle
        self.expression = expression
        self.preferredGarmentIDs = preferredGarmentIDs
        self.excludedGarmentIDs = excludedGarmentIDs
        self.recentOutfitSignatures = recentOutfitSignatures
        self.excludedOutfitSignatures = excludedOutfitSignatures
        self.requestedLookCount = min(5, max(1, requestedLookCount))
        self.sceneEnvironment = sceneEnvironment
        self.stylePrinciples = stylePrinciples
        self.appearance = appearance
        self.feedbackLearningResult = feedbackLearningResult
    }

    private enum CodingKeys: String, CodingKey {
        case requestID, userIntent, lifestyle, expression, preferredGarmentIDs
        case excludedGarmentIDs, recentOutfitSignatures, excludedOutfitSignatures, requestedLookCount, sceneEnvironment, stylePrinciples, appearance, feedbackLearningResult
    }

    /// Requests are transient today, but tolerant decoding keeps future cached/API payloads
    /// compatible when new request controls are added.
    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.init(
            requestID: try container.decodeIfPresent(String.self, forKey: .requestID) ?? UUID().uuidString,
            userIntent: try container.decodeIfPresent(String.self, forKey: .userIntent),
            lifestyle: try container.decodeIfPresent(StylingLifestyleContext.self, forKey: .lifestyle) ?? StylingLifestyleContext(),
            expression: try container.decodeIfPresent(StyleExpression.self, forKey: .expression) ?? .understated,
            preferredGarmentIDs: try container.decodeIfPresent(Set<String>.self, forKey: .preferredGarmentIDs) ?? [],
            excludedGarmentIDs: try container.decodeIfPresent(Set<String>.self, forKey: .excludedGarmentIDs) ?? [],
            recentOutfitSignatures: try container.decodeIfPresent(Set<String>.self, forKey: .recentOutfitSignatures) ?? [],
            excludedOutfitSignatures: try container.decodeIfPresent(Set<String>.self, forKey: .excludedOutfitSignatures) ?? [],
            requestedLookCount: try container.decodeIfPresent(Int.self, forKey: .requestedLookCount) ?? 3,
            sceneEnvironment: try container.decodeIfPresent(StylingSceneEnvironment.self, forKey: .sceneEnvironment),
            stylePrinciples: try container.decodeIfPresent([StylePrinciple].self, forKey: .stylePrinciples) ?? [],
            appearance: try container.decodeIfPresent(StylingAppearanceProfile.self, forKey: .appearance),
            feedbackLearningResult: try container.decodeIfPresent(StylingFeedbackLearningResult.self, forKey: .feedbackLearningResult)
        )
    }
}

// MARK: - Styling knowledge and actions

/// A style anchor describes a transferable visual principle, not a fixed garment recipe.
/// Structured, source-preserving projection of an InspirationAnchor's designParams.
/// Unknown keys and unsupported values are deliberately not converted into inferred rules.
struct StyleAnchorDesignProfile: Codable, Hashable, Sendable {
    var category: String
    var gender: String?
    var scenes: [String]
    var bodyTypes: [String]
    var formality: String?
    var density: String?
    var colorStrategy: String?
    var materialTendency: String?
    var formalityLevel: Int?
    var styleID: String?
    var fitType: String?
    var palette: [String]
    var keywords: [String]
    var mixCompatible: [String]
    var sockTip: String?

    init(
        category: String,
        gender: String? = nil,
        scenes: [String] = [],
        bodyTypes: [String] = [],
        formality: String? = nil,
        density: String? = nil,
        colorStrategy: String? = nil,
        materialTendency: String? = nil,
        formalityLevel: Int? = nil,
        styleID: String? = nil,
        fitType: String? = nil,
        palette: [String] = [],
        keywords: [String] = [],
        mixCompatible: [String] = [],
        sockTip: String? = nil
    ) {
        self.category = category
        self.gender = gender
        self.scenes = scenes
        self.bodyTypes = bodyTypes
        self.formality = formality
        self.density = density
        self.colorStrategy = colorStrategy
        self.materialTendency = materialTendency
        self.formalityLevel = formalityLevel
        self.styleID = styleID
        self.fitType = fitType
        self.palette = palette
        self.keywords = keywords
        self.mixCompatible = mixCompatible
        self.sockTip = sockTip
    }
}

struct StylePrinciple: Codable, Hashable, Sendable, Identifiable {
    var id: String
    var family: String
    var visualPrinciples: [String]
    var silhouetteRelationships: [String]
    var colorRelationships: [String]
    var materialRelationships: [String]
    var everydayTranslation: String
    var expression: StyleExpression
    var designProfile: StyleAnchorDesignProfile? = nil
}

/// A traceable anchor contribution to a concrete scoring dimension.
struct StylingAnchorEvidence: Codable, Hashable, Sendable {
    var anchorID: String
    var dimension: StylingScoreDimension
    var parameterKey: String
    var expectedValue: String
    var observedValues: [String]
    var score: Double
    var confidence: Double
    var explanation: String
}

/// A transformation is a possible styling move, not an instruction that must always be applied.
struct StylingTransformation: Codable, Hashable, Sendable, Identifiable {
    var id: String
    var targetGarmentIDs: [String]
    var action: String
    var intendedVisualEffect: String
    var conditions: [String]
    var cautions: [String]
    var confidence: Double

    init(
        id: String,
        targetGarmentIDs: [String],
        action: String,
        intendedVisualEffect: String,
        conditions: [String] = [],
        cautions: [String] = [],
        confidence: Double = 0.5
    ) {
        self.id = id
        self.targetGarmentIDs = targetGarmentIDs
        self.action = action
        self.intendedVisualEffect = intendedVisualEffect
        self.conditions = conditions
        self.cautions = cautions
        self.confidence = confidence.isFinite ? min(1, max(0, confidence)) : 0
    }

    private enum CodingKeys: String, CodingKey {
        case id, targetGarmentIDs, action, intendedVisualEffect, conditions, cautions, confidence
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.id = try container.decode(String.self, forKey: .id)
        self.targetGarmentIDs = try container.decode([String].self, forKey: .targetGarmentIDs)
        self.action = try container.decode(String.self, forKey: .action)
        self.intendedVisualEffect = try container.decode(String.self, forKey: .intendedVisualEffect)
        self.conditions = try container.decode([String].self, forKey: .conditions)
        self.cautions = try container.decode([String].self, forKey: .cautions)
        let decodedConfidence = try container.decode(Double.self, forKey: .confidence)
        self.confidence = decodedConfidence.isFinite ? min(1, max(0, decodedConfidence)) : 0
    }
}

struct StylingDiversityProfile: Codable, Hashable, Sendable {
    /// Foundation pieces only; shoes, bags and accessories may be reused.
    var coreGarmentIDs: Set<String>
    /// Legacy summaries retained for backward compatibility. New diversity comparisons
    /// must use evidence, not infer certainty from these display/search strings.
    var silhouette: String
    var palette: String
    var materials: String
    var layering: String
    /// Candidate direction is descriptive; supporting evidence is stored separately.
    var styleDirection: String? = nil
    /// Only source-attributed, item-linked facts suitable for evidence-aware comparison.
    /// Optional to keep previously encoded candidate profiles decodable.
    var evidence: [StylingDiversityEvidence]? = nil
}

enum StylingOutfitCompleteness: String, Codable, Sendable {
    case complete
    case partial
}

struct StylingCandidate: Codable, Hashable, Sendable, Identifiable {
    var id: String
    var garmentIDs: [String]
    var styleDirection: String
    var expression: StyleExpression
    var transformations: [StylingTransformation]
    var principleIDs: [String]
    var explanation: String
    var generationSource: String
    var diversityProfile: StylingDiversityProfile?
    /// Explicit structure status. Optional for backward-compatible decoding of older candidates.
    var completeness: StylingOutfitCompleteness?
    /// Missing wardrobe roles; only populated when the generator deliberately emits a partial look.
    var missingRoles: [StylingGarmentRole]?

    init(
        id: String = UUID().uuidString,
        garmentIDs: [String],
        styleDirection: String,
        expression: StyleExpression = .understated,
        transformations: [StylingTransformation] = [],
        principleIDs: [String] = [],
        explanation: String = "",
        generationSource: String = "wardrobe_search",
        diversityProfile: StylingDiversityProfile? = nil,
        completeness: StylingOutfitCompleteness? = nil,
        missingRoles: [StylingGarmentRole]? = nil
    ) {
        self.id = id
        self.garmentIDs = Array(Set(garmentIDs)).sorted()
        self.styleDirection = styleDirection
        self.expression = expression
        self.transformations = transformations
        self.principleIDs = principleIDs
        self.explanation = explanation
        self.generationSource = generationSource
        self.diversityProfile = diversityProfile
        self.completeness = completeness
        self.missingRoles = missingRoles
    }

    private enum CodingKeys: String, CodingKey {
        case id, garmentIDs, styleDirection, expression, transformations, principleIDs
        case explanation, generationSource, diversityProfile, completeness, missingRoles
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.init(
            id: try container.decode(String.self, forKey: .id),
            garmentIDs: try container.decode([String].self, forKey: .garmentIDs),
            styleDirection: try container.decode(String.self, forKey: .styleDirection),
            expression: try container.decode(StyleExpression.self, forKey: .expression),
            transformations: try container.decode([StylingTransformation].self, forKey: .transformations),
            principleIDs: try container.decode([String].self, forKey: .principleIDs),
            explanation: try container.decode(String.self, forKey: .explanation),
            generationSource: try container.decode(String.self, forKey: .generationSource),
            diversityProfile: try container.decodeIfPresent(StylingDiversityProfile.self, forKey: .diversityProfile),
            completeness: try container.decodeIfPresent(StylingOutfitCompleteness.self, forKey: .completeness),
            missingRoles: try container.decodeIfPresent([StylingGarmentRole].self, forKey: .missingRoles)
        )
    }

    static func signature(forGarmentIDs garmentIDs: [String]) -> String {
        garmentIDs.sorted().map {
            $0.replacingOccurrences(of: "\\", with: "\\\\")
                .replacingOccurrences(of: "|", with: "\\|")
        }.joined(separator: "|")
    }
    var signature: String { Self.signature(forGarmentIDs: garmentIDs) }
}

// MARK: - Constraint and evaluation model

enum StylingConstraintSeverity: String, Codable, Sendable {
    case hard
    case soft
    case advisory
}

struct StylingConstraintFinding: Codable, Hashable, Sendable, Identifiable {
    var id: String
    var severity: StylingConstraintSeverity
    var code: String
    var message: String
    var affectedGarmentIDs: [String]
    var canBeResolvedByTransformation: Bool
}

enum StylingScoreDimension: String, Codable, CaseIterable, Sendable {
    case personalStyle
    case visualHarmony
    case materialHarmony
    case proportion
    case lifestyleFit
    case occasionFit
    case practicality
    case wardrobeDiscovery
    case simplicity
    case diversity
}

struct StylingDimensionScore: Codable, Hashable, Sendable {
    var dimension: StylingScoreDimension
    var score: Double
    var confidence: Double
    var explanation: String

    private enum CodingKeys: String, CodingKey {
        case dimension, score, confidence, explanation
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.init(
            dimension: try container.decode(StylingScoreDimension.self, forKey: .dimension),
            score: try container.decode(Double.self, forKey: .score),
            confidence: try container.decode(Double.self, forKey: .confidence),
            explanation: try container.decode(String.self, forKey: .explanation)
        )
    }

    init(dimension: StylingScoreDimension, score: Double, confidence: Double = 0.5, explanation: String = "") {
        self.dimension = dimension
        let finiteScore = score.isFinite ? score : 50.0
        let finiteConfidence = confidence.isFinite ? confidence : 0.5
        self.score = min(100, max(0, finiteScore))
        self.confidence = min(1, max(0, finiteConfidence))
        self.explanation = explanation
    }
}

/// Evidence from one named StyleBook rule. Nil score denotes guidance-only advice.
struct StylingStyleBookEvidence: Codable, Hashable, Sendable, Identifiable {
    var id: String
    var domain: String
    var dimension: StylingScoreDimension?
    var score: Double?
    var confidence: Double
    var garmentIDs: [String]
    var observedFacts: [String]
    var guidance: String
    /// Optional linked knowledge; legacy payloads decode with no knowledge evidence.
    var knowledgeEvidence: [StylingKnowledgeMatchEvidence]? = nil
}

struct StylingProfileEvidence: Codable, Hashable, Sendable, Identifiable {
    var id: String
    var domain: String
    var scoreDelta: Double
    var confidence: Double
    var matchedFacts: [String]
    var explanation: String
}

struct StylingOutfitAestheticEvidence: Codable, Hashable, Sendable, Identifiable {
    var id: String
    var domain: String
    var dimension: StylingScoreDimension?
    /// Structural assessment only; nil means the available facts do not support a score.
    var score: Double?
    var confidence: Double
    var garmentIDs: [String]
    var observedFacts: [String]
    var explanation: String
    /// Optional linked knowledge; this does not change the structural assessment.
    var knowledgeEvidence: [StylingKnowledgeMatchEvidence]? = nil
}

/// Personal fit guidance is advisory only. Each suggestion links to confirmed body and garment facts;
/// it never changes eligibility, hard constraints, or rule/visual scores.
struct StylingPersonalFitEvidence: Codable, Hashable, Sendable, Identifiable {
    var id: String
    var domain: String
    var confidence: Double
    var garmentIDs: [String]
    var bodyFacts: [String]
    var garmentFacts: [String]
    var preferenceFacts: [String]
    var suggestion: String
}

struct StylingEvaluation: Codable, Hashable, Sendable {
    var candidateID: String
    var findings: [StylingConstraintFinding]
    var dimensionScores: [StylingDimensionScore]
    var weightedScore: Double
    var confidence: Double
    var revisionSuggestions: [String]
    /// Garment-specific explanation grounded in the selected wardrobe facts.
    var reason: String? = nil
    /// Optional for backward-compatible decoding of previously persisted evaluations.
    var anchorEvidence: [StylingAnchorEvidence]? = nil
    var styleBookEvidence: [StylingStyleBookEvidence]? = nil
    var styleProfileEvidence: [StylingProfileEvidence]? = nil
    /// Whole-outfit relationships; optional to preserve decoding of prior evaluation snapshots.
    var outfitAestheticEvidence: [StylingOutfitAestheticEvidence]? = nil
    /// Optional, evidence-linked personal fit guidance; advisory only.
    var personalFitEvidence: [StylingPersonalFitEvidence]? = nil
    /// User-feedback evidence is separate from profile, rule, anchor and knowledge evidence.
    var feedbackEvidence: [StylingFeedbackEvaluationEvidence]? = nil
    /// Optional, traceable knowledge references; never consumed as score deltas.
    var knowledgeEvidence: [StylingKnowledgeMatchEvidence]? = nil

    var hasHardViolation: Bool {
        findings.contains { $0.severity == .hard }
    }

    var isEligible: Bool { !hasHardViolation }
}

struct StylingWeights: Codable, Hashable, Sendable {
    var values: [StylingScoreDimension: Double]

    private enum CodingKeys: String, CodingKey {
        case values
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.init(values: try container.decode([StylingScoreDimension: Double].self, forKey: .values))
    }

    init(values: [StylingScoreDimension: Double] = [
        .personalStyle: 0.22,
        .visualHarmony: 0.17,
        .materialHarmony: 0.08,
        .proportion: 0.12,
        .lifestyleFit: 0.14,
        .occasionFit: 0.10,
        .practicality: 0.10,
        .wardrobeDiscovery: 0.05,
        .simplicity: 0.05,
        .diversity: 0.02
    ]) {
        let finite = values.filter { $0.value.isFinite }.mapValues { max(0, $0) }
        // Dictionary iteration order is not stable. Scale and sum in canonical
        // dimension order so finite extreme values cannot overflow the total.
        let dimensions = finite.keys.sorted { $0.rawValue < $1.rawValue }
        let maximum = dimensions.reduce(0.0) { max($0, finite[$1] ?? 0) }
        guard maximum > 0 else {
            self.values = [:]
            return
        }
        let scaledTotal = dimensions.reduce(0.0) {
            $0 + (finite[$1] ?? 0) / maximum
        }
        guard scaledTotal.isFinite, scaledTotal > 0 else {
            self.values = [:]
            return
        }
        self.values = finite.mapValues { ($0 / maximum) / scaledTotal }
    }
}

struct StylingEngineResult: Codable, Hashable, Sendable {
    var requestID: String
    var candidates: [StylingCandidate]
    var evaluations: [StylingEvaluation]
    var diagnostics: [String]
    var usedFallback: Bool
    /// Optional for backward-compatible decoding of previously persisted results.
    var rankingAudit: StylingRankingAudit? = nil
    /// Reasons are keyed by candidate ID and each entry links to an actual dimension score.
    var recommendationReasons: [String: [StylingReasonEvidence]]? = nil
}
