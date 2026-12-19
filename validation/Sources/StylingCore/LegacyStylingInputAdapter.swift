import Foundation

extension StyleTrack {
    // The legacy weekday track contains both evidence and a contextual prior.
    // Share the producer's contribution, never exclude a style by its name.
    nonisolated static var workdayStylePrior: (keys: [String], weight: Double) {
        (["极简", "干练"], 0.3)
    }

    // Keep the legacy daily track intact. Both the planner and the profile
    // read the evidence before contextual boosts and saturation.
    nonisolated var personalTags: (styles: [String], colors: [String], materials: [String], fits: [String]) {
        var observedStyles = stylesBeforePrior ?? styles
        var observedColors = colorsBeforePrior ?? colors
        var observedFits = fitsBeforePrior ?? fits
        // Mixed tracks constructed without a pre-boost snapshot.
        if kind == "workday" {
            if stylesBeforePrior == nil {
                let prior = Self.workdayStylePrior
                for key in prior.keys { observedStyles[key, default: 0] -= prior.weight }
            }
            if colorsBeforePrior == nil {
                for key in ["黑", "白", "灰"] { observedColors[key, default: 0] -= 0.2 }
            }
            if fitsBeforePrior == nil {
                for key in ["合身", "修身"] { observedFits[key, default: 0] -= 0.3 }
            }
        }
        return (Self.top(observedStyles, 5), Self.top(observedColors, 5),
                Self.top(materials, 5), Self.top(observedFits, 5))
    }

    nonisolated var profileWords: [String] {
        let tags = personalTags
        return Array(tags.styles.prefix(2)) + Array(tags.colors.prefix(2))
            + Array(tags.materials.prefix(1)) + Array(tags.fits.prefix(1))
    }
}

/// Converts the existing app's daily recommendation context into the new styling vocabulary.
/// This is a one-way adapter: persisted legacy models remain unchanged during migration.
enum LegacyStylingInputAdapter {
    // Exact values from TravelAdvisor.modes. An occasion alone says nothing about transport.
    static func commuteMode(_ mode: String?) -> CommuteMode {
        switch mode {
        case "步行": return .walking
        case "地铁公交": return .publicTransit
        case "开车": return .driving
        case "骑行": return .cycling
        default: return .unknown
        }
    }

    // WeatherService.sky describes the forecast day, not a live observation.
    // Lightning alone and unrecognized descriptions provide no rain evidence.
    private static func dailyRain(_ city: City) -> Bool? {
        guard !city.isUnknown else { return nil }
        switch city.sky.trimmingCharacters(in: .whitespacesAndNewlines) {
        case "毛毛雨", "小雨", "中雨", "大雨", "冻雨", "雷阵雨", "阵雨", "暴雨", "雨": return true
        case "晴", "多云", "阴", "雾", "小雪", "中雪", "大雪": return false
        default: return nil
        }
    }

    // Rotation seed only, never a cache key. Keep the plan's local business day
    // verbatim. Weather, item attributes and preferences still flow into scoring.
    private static func rotationSeed(_ input: FiveInput) -> String {
        // Frame variable-length fields so user text cannot collide with ID boundaries.
        func frame(_ values: [String]) -> String {
            values.map { "\($0.utf8.count):\($0)" }.joined()
        }
        let rejected = input.excluding.map { frame($0.sorted()) }.sorted()
        let fields = [
            input.dateKey, input.occasion.rawValue, input.occasionText ?? "",
            input.intent?.rawValue ?? "", commuteMode(input.commuteMode).rawValue,
            input.lockedItemId ?? "", String(input.salt),
            frame(input.items.map(\.id).sorted()), frame(input.avoid.sorted()), frame(rejected)
        ]
        return StylingCandidateGenerator.stableID(frame(fields))
    }

    // An explicit lock applies only to this request. Keep the stored item mute,
    // ownership and availability intact; the generator still enforces the latter two.
    static func garments(from input: FiveInput) -> [StylingGarment] {
        input.items.map { item in
            var garment = LegacyItemAdapter.project(item)
            garment.wetShoePenalty = TravelAdvisor.recordedWetShoePenalty(item)
            if commuteMode(input.commuteMode) == .cycling, garment.role == .shoes {
                garment.cyclingHeelPenalty = TravelAdvisor.cyclingHeelPenalty(item)
            }
            if garment.id == input.lockedItemId {
                garment.isMutedByUser = false
            }
            return garment
        }
    }

    static func request(
        from input: FiveInput,
        city: City? = nil,
        requestedLookCount: Int = 3
    ) -> StylingRequest {
        let weatherCity = city ?? input.city
        let weather = StylingWeather(
            feelsLikeCelsius: weatherCity.isUnknown ? nil : Double(weatherCity.feelsLike),
            humidityPercent: weatherCity.humidity.flatMap { (0...100).contains($0) ? Double($0) : nil },
            precipitationProbability: nil,
            windSpeedKPH: nil, // City.wind is a Beaufort scale value, not km/h.
            isRaining: dailyRain(weatherCity)
        )

        let expression: StyleExpression
        switch input.intent {
        case .bold:
            // “出挑” means a more visible expression, not permission to become costume-like.
            expression = .distinctive
        case .sharp, .relaxed, .gentle, .lively, .lowkey, .none:
            expression = .understated
        }

        var preferredIDs = Set<String>()
        if let locked = input.lockedItemId, !locked.isEmpty {
            preferredIDs.insert(locked)
        }

        let excludedIDs = input.avoid.subtracting(preferredIDs)
        let recentSignatures = Set(input.recentOutfits.map { $0.sorted().joined(separator: "|") })
        let rejectedSignatures = Set(input.excluding.map { $0.sorted().joined(separator: "|") })

        // V10 stores purpose labels here, V11 also stores the original sentence.
        // Keep prose in notes without replacing the plan's structured occasion.
        let label = input.occasionText?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let isLabel = Occasion(rawValue: label) != nil || ["运动", "户外", "逛街", "旅行"].contains(label)
        let notes = [input.intent?.rawValue, input.occasionText]
            .compactMap { $0 }
            .filter { !$0.isEmpty }
            .joined(separator: "；")

        return StylingRequest(
            requestID: rotationSeed(input),
            userIntent: notes.isEmpty ? nil : notes,
            lifestyle: StylingLifestyleContext(
                occasion: isLabel ? label : input.occasion.rawValue,
                venue: nil,
                commuteMode: commuteMode(input.commuteMode),
                activityLevel: .unknown,
                expectedOutdoorExposureMinutes: nil,
                weather: weather,
                userNotes: notes.isEmpty ? nil : notes
            ),
            expression: expression,
            preferredGarmentIDs: preferredIDs,
            excludedGarmentIDs: excludedIDs,
            recentOutfitSignatures: recentSignatures,
            // Match SofuStore.wearInputs(mainIds:) without rewriting historical IDs.
            recentHistoryOmittedIDs: recentSignatures.isEmpty ? [] : Set(input.items.filter { Jewelry.isDecided($0) }.map(\.id)),
            excludedOutfitSignatures: rejectedSignatures,
            requestedLookCount: requestedLookCount
        )
    }

    static func preferences(
        profile: Profile,
        track: StyleTrack? = nil,
        personalizationEnabled: Bool = true,
        explicitlyAvoidedGarmentIDs: Set<String> = []
    ) -> StylingPreferenceProfile {
        // Photo evidence may remain on Profile after learning is switched off.
        // Guidance controls suggestions separately, not permission to use learned taste.
        guard personalizationEnabled else {
            return StylingPreferenceProfile(explicitlyAvoidedGarmentIDs: explicitlyAvoidedGarmentIDs)
        }
        // Never re-add raw photos when the dated track already applied decay.
        let tags = track?.personalTags
        let photos = profile.preferredStyleTags ?? []
        let styleFamilies = tags?.styles ?? uniquePreservingOrder(photos.flatMap { $0.tags.styles })
        let likedColors = tags?.colors ?? uniquePreservingOrder(photos.flatMap { $0.tags.colors })
        let silhouettes = tags?.fits ?? uniquePreservingOrder(photos.flatMap { $0.tags.fits })

        return StylingPreferenceProfile(
            preferredStyleFamilies: styleFamilies,
            dislikedStyleFamilies: [],
            likedColors: likedColors,
            dislikedColors: [],
            preferredSilhouettes: silhouettes,
            // The dated track includes photo and liked-day evidence, with no material prior.
            preferredMaterials: tags?.materials,
            comfortNotes: [],
            explicitlyAvoidedGarmentIDs: explicitlyAvoidedGarmentIDs,
            defaultExpression: .understated
        )
    }

    /// The App can supply one cue from its existing measured-proportion calculator.
    /// A concern or visual estimate alone does not establish a measured proportion.
    static func bodyProfile(from profile: Profile, measuredHigherWaistCue: Bool? = nil) -> BodyProportionProfile? {
        let concerns = uniquePreservingOrder(profile.bodyPains ?? [])
        guard !concerns.isEmpty || measuredHigherWaistCue == true else { return nil }
        return BodyProportionProfile(
            preferredEmphasis: [],
            avoidEmphasis: concerns.map { "user_concern:\($0)" },
            measuredHigherWaistCue: measuredHigherWaistCue,
            confidence: 0.25
        )
    }

    /// Converts anchor metadata into transferable style principles. Anchor slot recipes are
    /// intentionally not copied, so the new engine must still build looks from the user's closet.
    static func principles(from anchors: [InspirationAnchor]) -> [StylePrinciple] {
        anchors.map { anchor in
            let params = anchor.designParams
            let silhouette = values(for: ["silhouette", "proportion", "shape", "fitType", "formality"], in: params)
            let colors = values(for: ["colorStrategy", "palette", "color", "contrast"], in: params)
            let materials = values(for: ["material", "texture", "fabric", "finish"], in: params)
            let general = params.keys.sorted().compactMap { key -> String? in
                guard let value = params[key], !value.isEmpty else { return nil }
                return "\(key):\(value)"
            }

            return StylePrinciple(
                id: anchor.id,
                family: anchor.category,
                visualPrinciples: uniquePreservingOrder(general + [anchor.tips].filter { !$0.isEmpty }),
                silhouetteRelationships: silhouette,
                colorRelationships: colors,
                materialRelationships: materials,
                everydayTranslation: anchor.tips,
                expression: .understated
            )
        }
    }

    private static func values(for keys: [String], in dictionary: [String: String]) -> [String] {
        keys.compactMap { key in
            guard let value = dictionary[key], !value.isEmpty else { return nil }
            return "\(key):\(value)"
        }
    }

    private static func uniquePreservingOrder(_ values: [String]) -> [String] {
        var seen = Set<String>()
        return values.filter { !$0.isEmpty && seen.insert($0).inserted }
    }
}
