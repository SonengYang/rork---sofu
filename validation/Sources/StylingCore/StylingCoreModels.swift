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
struct StylingGarment: Codable, Hashable, Sendable, Identifiable {
    var id: String
    var name: String
    var role: StylingGarmentRole
    var colorHex: String?
    var secondaryColorHex: String?
    var colorFamily: String?
    var isAccent: Bool
    var styleCues: [String]
    var silhouette: String?
    var fit: String?
    var recordedFitTag: String?
    var cyclingHeelPenalty: Double?
    var wetShoePenalty: Double?
    var fitObservation: GarmentFitObservation

    // A size report about footwear or accessories is not a clothing silhouette.
    var canReinterpretOversizedFit: Bool {
        guard fitObservation == .tooLarge else { return false }
        switch role {
        case .top, .bottom, .onePiece, .outerwear: return true
        case .shoes, .bag, .accessory: return false
        }
    }

    var length: String?
    var waistRise: String?
    var fabric: String?
    var materialFeel: String?
    var recordedStructure: String?
    var legacyTags: [String]? // Only verified layer markers cross this boundary.
    var formality: Int?
    var formalityMayBeDefault: Bool?
    var warmthLevel: Int?
    var minimumComfortTemperature: Int?
    var maximumComfortTemperature: Int?
    var seasonTags: [String]
    var occasionTags: [String]
    var availability: GarmentAvailability
    var isOwned: Bool
    var isMutedByUser: Bool
    /// Confidence is field-specific (0...1); unknown facts stay nil rather than being guessed.
    var fieldConfidence: [String: Double]

    init(
        id: String,
        name: String,
        role: StylingGarmentRole,
        colorHex: String? = nil,
        secondaryColorHex: String? = nil,
        colorFamily: String? = nil,
        isAccent: Bool = false,
        styleCues: [String] = [],
        silhouette: String? = nil,
        fit: String? = nil,
        fitObservation: GarmentFitObservation = .unknown,
        length: String? = nil,
        waistRise: String? = nil,
        fabric: String? = nil,
        materialFeel: String? = nil,
        formality: Int? = nil,
        warmthLevel: Int? = nil,
        minimumComfortTemperature: Int? = nil,
        maximumComfortTemperature: Int? = nil,
        seasonTags: [String] = [],
        occasionTags: [String] = [],
        availability: GarmentAvailability = .available,
        isOwned: Bool = true,
        isMutedByUser: Bool = false,
        fieldConfidence: [String: Double] = [:]
    ) {
        self.id = id
        self.name = name
        self.role = role
        self.colorHex = colorHex
        self.secondaryColorHex = secondaryColorHex
        self.colorFamily = colorFamily
        self.isAccent = isAccent
        self.styleCues = styleCues
        self.silhouette = silhouette
        self.fit = fit
        self.fitObservation = fitObservation
        self.length = length
        self.waistRise = waistRise
        self.fabric = fabric
        self.materialFeel = materialFeel
        self.formality = formality.map { min(5, max(1, $0)) }
        self.warmthLevel = warmthLevel.map { min(5, max(1, $0)) }
        self.minimumComfortTemperature = minimumComfortTemperature
        self.maximumComfortTemperature = maximumComfortTemperature
        self.seasonTags = seasonTags
        self.occasionTags = occasionTags
        self.availability = availability
        self.isOwned = isOwned
        self.isMutedByUser = isMutedByUser
        self.fieldConfidence = fieldConfidence.mapValues { min(1, max(0, $0)) }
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
    /// A style cue derived from an existing, explicitly measured profile. Unknown is nil.
    var measuredHigherWaistCue: Bool?
    var confidence: Double

    init(
        torsoToLegs: Double? = nil,
        shoulderToHip: Double? = nil,
        visualUpperBodyVolume: Double? = nil,
        visualLowerBodyVolume: Double? = nil,
        preferredEmphasis: [String] = [],
        avoidEmphasis: [String] = [],
        measuredHigherWaistCue: Bool? = nil,
        confidence: Double = 0
    ) {
        self.torsoToLegs = torsoToLegs
        self.shoulderToHip = shoulderToHip
        self.visualUpperBodyVolume = visualUpperBodyVolume
        self.visualLowerBodyVolume = visualLowerBodyVolume
        self.preferredEmphasis = preferredEmphasis
        self.avoidEmphasis = avoidEmphasis
        self.measuredHigherWaistCue = measuredHigherWaistCue
        self.confidence = min(1, max(0, confidence))
    }
}

struct StylingPreferenceProfile: Codable, Hashable, Sendable {
    var preferredStyleFamilies: [String]
    var dislikedStyleFamilies: [String]
    var likedColors: [String]
    var dislikedColors: [String]
    var preferredSilhouettes: [String]
    var preferredMaterials: [String]?
    var comfortNotes: [String]
    var explicitlyAvoidedGarmentIDs: Set<String>
    var defaultExpression: StyleExpression

    init(
        preferredStyleFamilies: [String] = [],
        dislikedStyleFamilies: [String] = [],
        likedColors: [String] = [],
        dislikedColors: [String] = [],
        preferredSilhouettes: [String] = [],
        preferredMaterials: [String]? = nil,
        comfortNotes: [String] = [],
        explicitlyAvoidedGarmentIDs: Set<String> = [],
        defaultExpression: StyleExpression = .understated
    ) {
        self.preferredStyleFamilies = preferredStyleFamilies
        self.dislikedStyleFamilies = dislikedStyleFamilies
        self.likedColors = likedColors
        self.dislikedColors = dislikedColors
        self.preferredSilhouettes = preferredSilhouettes
        self.preferredMaterials = preferredMaterials
        self.comfortNotes = comfortNotes
        self.explicitlyAvoidedGarmentIDs = explicitlyAvoidedGarmentIDs
        self.defaultExpression = defaultExpression
    }
}

// MARK: - Lifestyle context

struct StylingWeather: Codable, Hashable, Sendable {
    var feelsLikeCelsius: Double?
    var humidityPercent: Double?
    var precipitationProbability: Double?
    var windSpeedKPH: Double?
    var isRaining: Bool?

    init(
        feelsLikeCelsius: Double? = nil,
        humidityPercent: Double? = nil,
        precipitationProbability: Double? = nil,
        windSpeedKPH: Double? = nil,
        isRaining: Bool? = nil
    ) {
        self.feelsLikeCelsius = feelsLikeCelsius
        self.humidityPercent = humidityPercent.map { min(100, max(0, $0)) }
        self.precipitationProbability = precipitationProbability.map { min(100, max(0, $0)) }
        self.windSpeedKPH = windSpeedKPH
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

struct StylingRequest: Codable, Hashable, Sendable {
    var currentFormStyle: String?
    var requestID: String
    var userIntent: String?
    var lifestyle: StylingLifestyleContext
    var expression: StyleExpression
    var preferredGarmentIDs: Set<String>
    var excludedGarmentIDs: Set<String>
    var recentOutfitSignatures: Set<String>
    /// Only for recent history recorded without separately selected accessories.
    /// Exact full signatures remain the default for core callers and daily skips.
    var recentHistoryOmittedIDs: Set<String>
    /// Same-day rejected combinations are excluded completely; recently worn looks are only penalized.
    var excludedOutfitSignatures: Set<String>
    var requestedLookCount: Int

    init(
        requestID: String = UUID().uuidString,
        userIntent: String? = nil,
        lifestyle: StylingLifestyleContext = StylingLifestyleContext(),
        expression: StyleExpression = .understated,
        preferredGarmentIDs: Set<String> = [],
        excludedGarmentIDs: Set<String> = [],
        recentOutfitSignatures: Set<String> = [],
        recentHistoryOmittedIDs: Set<String> = [],
        excludedOutfitSignatures: Set<String> = [],
        requestedLookCount: Int = 3
    ) {
        self.requestID = requestID
        self.userIntent = userIntent
        self.lifestyle = lifestyle
        self.expression = expression
        self.preferredGarmentIDs = preferredGarmentIDs
        self.excludedGarmentIDs = excludedGarmentIDs
        self.recentOutfitSignatures = recentOutfitSignatures
        self.recentHistoryOmittedIDs = recentHistoryOmittedIDs
        self.excludedOutfitSignatures = excludedOutfitSignatures
        self.requestedLookCount = min(5, max(1, requestedLookCount))
    }

    private enum CodingKeys: String, CodingKey {
        case requestID, userIntent, lifestyle, expression, preferredGarmentIDs
        case recentHistoryOmittedIDs
        case excludedGarmentIDs, recentOutfitSignatures, excludedOutfitSignatures, requestedLookCount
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
            recentHistoryOmittedIDs: try container.decodeIfPresent(Set<String>.self, forKey: .recentHistoryOmittedIDs) ?? [],
            excludedOutfitSignatures: try container.decodeIfPresent(Set<String>.self, forKey: .excludedOutfitSignatures) ?? [],
            requestedLookCount: try container.decodeIfPresent(Int.self, forKey: .requestedLookCount) ?? 3
        )
    }
}

// MARK: - Styling knowledge and actions

/// A style anchor describes a transferable visual principle, not a fixed garment recipe.
struct StylePrinciple: Codable, Hashable, Sendable, Identifiable {
    var id: String
    var family: String
    var visualPrinciples: [String]
    var silhouetteRelationships: [String]
    var colorRelationships: [String]
    var materialRelationships: [String]
    var everydayTranslation: String
    var expression: StyleExpression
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
        self.confidence = min(1, max(0, confidence))
    }
}

/// Normalize only the recorded field, never garment names or descriptions.
/// Use the wardrobe codes for comparison, scoring and preference evidence.
nonisolated func plannerMaterialFeel(_ value: String?) -> String? {
    guard let key = value?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() else { return nil }
    switch key {
    case "drapey", "垂坠": return "drape"
    case "柔软", "软糯": return "soft"
    case "挺括": return "crisp"
    default: return key
    }
}

/// Only persisted material-feel codes, never a name, season or warmth inference.
nonisolated func recordedMaterialTag(_ value: String?) -> String? {
    switch value {
    case "crisp": return "挺括"
    case "drape": return "垂坠"
    case "soft": return "软糯"
    case "heavy": return "厚重"
    case "light": return "轻薄"
    case "glossy": return "光泽感"
    case "matte": return "哑光感"
    default: return nil
    }
}

/// The cut recorded in the wardrobe, independent of the wearer's size feedback.
nonisolated func styleFitTag(_ fit: String?, extreme: String?) -> String? {
    if extreme == "tight" { return "紧身" }
    if extreme == "oversize" { return "Oversize" }
    switch fit {
    case "slim": return "修身"
    case "regular": return "合身"
    case "loose": return "微宽松"
    default: return nil
    }
}

/// Shared with StyleProfileEngine so wardrobe and learned colors use the same vocabulary.
nonisolated func styleColorTag(_ n: String, isAccent: Bool) -> String? {
    func has(_ w: [String]) -> Bool { w.contains(where: n.contains) }
    if has(["藏青", "海军", "深蓝", "藏蓝"]) { return "藏青" }
    if has(["酒红", "勃艮第", "枣红"]) { return "酒红" }
    if has(["橄榄", "军绿", "墨绿"]) { return "橄榄绿" }
    if has(["黑"]) { return "黑" }
    if has(["米", "奶", "杏", "燕麦"]) { return "米色" }
    if has(["白"]) { return "白" }
    if has(["灰"]) { return "灰" }
    if has(["卡其", "驼"]) { return "卡其" }
    if has(["棕", "咖", "巧克力", "焦糖"]) { return "棕色" }
    if has(["浅蓝", "天蓝", "牛仔", "蓝"]) && !isAccent { return "浅蓝" }
    if isAccent || has(["红", "黄", "粉", "橙", "紫"]) { return "亮色" }
    return nil
}

/// Compare style labels without changing display text or joining distinct words.
nonisolated func styleLabelKey(_ label: String) -> String {
    label.split(whereSeparator: { $0.isWhitespace }).joined(separator: " ").lowercased()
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

    init(
        id: String = UUID().uuidString,
        garmentIDs: [String],
        styleDirection: String,
        expression: StyleExpression = .understated,
        transformations: [StylingTransformation] = [],
        principleIDs: [String] = [],
        explanation: String = "",
        generationSource: String = "wardrobe_search"
    ) {
        self.id = id
        self.garmentIDs = Array(Set(garmentIDs)).sorted()
        self.styleDirection = styleDirection
        self.expression = expression
        self.transformations = transformations
        self.principleIDs = principleIDs
        self.explanation = explanation
        self.generationSource = generationSource
    }

    var signature: String { garmentIDs.sorted().joined(separator: "|") }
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
    var occasionGarmentID: String?
    var matchedStyleGarmentID: String?
    var matchedColorGarmentID: String?
    var matchedFitGarmentID: String?
    var matchedMaterialGarmentID: String?

    init(dimension: StylingScoreDimension, score: Double, confidence: Double = 0.5, explanation: String = "") {
        self.dimension = dimension
        self.score = min(100, max(0, score))
        self.confidence = min(1, max(0, confidence))
        self.explanation = explanation
    }
}

struct StylingEvaluation: Codable, Hashable, Sendable {
    var candidateID: String
    var findings: [StylingConstraintFinding]
    var dimensionScores: [StylingDimensionScore]
    var weightedScore: Double
    var confidence: Double
    var revisionSuggestions: [String]

    var hasHardViolation: Bool {
        findings.contains { $0.severity == .hard }
    }

    var isEligible: Bool { !hasHardViolation }
}

struct StylingWeights: Codable, Hashable, Sendable {
    var values: [StylingScoreDimension: Double]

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
        let positive = values.mapValues { max(0, $0) }
        // Dictionary order varies across processes. Sum in declaration order.
        let total = StylingScoreDimension.allCases.reduce(0.0) { $0 + (positive[$1] ?? 0) }
        self.values = total > 0 ? positive.mapValues { $0 / total } : [:]
    }
}

struct StylingEngineResult: Codable, Hashable, Sendable {
    var requestID: String
    var candidates: [StylingCandidate]
    var evaluations: [StylingEvaluation]
    var diagnostics: [String]
    var usedFallback: Bool
    /// Custom scoring emphasis for explanations. Nil preserves the standard preview.
    var explanationDimension: StylingScoreDimension? = nil
}
