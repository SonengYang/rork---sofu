import Foundation

/// Runs the rebuilt engine against the current app's daily-input models without changing
/// the user-facing recommendation flow. This is the safe shadow-mode integration boundary.
struct LegacyStylingShadowRunner: Sendable {
    var engine: StylingEngine

    init(engine: StylingEngine = StylingEngine()) {
        self.engine = engine
    }

    static var outfitPlanner: Self {
        Self(engine: StylingEngine(ranker: StylingCandidateRanker(distinctOutfits: true)))
    }

    func run(
        input: FiveInput,
        profile: Profile,
        styleTrack: StyleTrack? = nil,
        personalizationEnabled: Bool = true,
        noGuidance: Bool = false,
        requestedLookCount: Int = 3,
        measuredHigherWaistCue: Bool? = nil,
        currentFormStyle: String? = nil
    ) async throws -> StylingEngineResult {
        let garments = LegacyStylingInputAdapter.garments(from: input)
        let preferences = LegacyStylingInputAdapter.preferences(
            profile: profile,
            track: styleTrack ?? input.styleTrack,
            personalizationEnabled: personalizationEnabled
        )
        let body = LegacyStylingInputAdapter.bodyProfile(from: profile, measuredHigherWaistCue: measuredHigherWaistCue)
        var request = LegacyStylingInputAdapter.request(
            from: input,
            requestedLookCount: requestedLookCount
        )
        request.currentFormStyle = currentFormStyle
        let principles = LegacyStylingInputAdapter.principles(from: input.anchors)

        // Only the existing heat component breaks planner ties. The combined
        // wornPenalty also contains history, rain and mobility adjustments.
        var engine = self.engine
        if var planner = engine.ranker as? StylingCandidateRanker, planner.distinctOutfits,
           !input.city.isUnknown, let humidity = input.city.humidity, (0...100).contains(humidity),
           TravelAdvisor.Context(mode: nil, length: nil, outdoor: nil, humidity: humidity,
                                 sky: input.city.sky, warmest: input.city.warmest).muggy {
            for item in input.items {
                let adjustment = TravelAdvisor.muggyAdjustment(item)
                if adjustment != 0 { planner.muggyAdjustments[item.id] = adjustment }
            }
            engine.ranker = planner
        }
        var result = try await engine.recommend(
            garments: garments,
            preferences: preferences,
            body: body,
            request: request,
            principles: principles
        )
        // Guidance is independent of learned preferences and never affects ranking.
        if !noGuidance {
            LegacyTechniqueAdvice.annotate(&result, garments: garments, principles: principles)
        }
        return result
    }
}
