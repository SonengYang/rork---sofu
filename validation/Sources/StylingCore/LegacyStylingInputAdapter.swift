import Foundation

/// Converts the existing app's daily recommendation context into the new styling vocabulary.
/// This is a one-way adapter: persisted legacy models remain unchanged during migration.
enum LegacyStylingInputAdapter {
    static func request(
        from input: FiveInput,
        city: City? = nil,
        requestedLookCount: Int = 3,
        commuteMode: String? = nil,
        commuteLength: String? = nil,
        outdoorTime: String? = nil
    ) -> StylingRequest {
        let weatherCity = city ?? input.city
        let rainWords = ["雨", "阵雨", "雷", "暴雨", "小雨", "中雨"]
        let isRaining: Bool? = weatherCity.isUnknown
            ? nil
            : rainWords.contains(where: weatherCity.sky.contains)

        let weather = StylingWeather(
            feelsLikeCelsius: weatherCity.isUnknown ? nil : Double(weatherCity.feelsLike),
            humidityPercent: weatherCity.humidity.map(Double.init),
            precipitationProbability: nil,
            windSpeedKPH: nil, // City.wind is a Beaufort scale value, not km/h.
            windForceBeaufort: weatherCity.isUnknown ? nil : weatherCity.wind,
            isRaining: isRaining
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
        if let locked = input.lockedItemId,
           !locked.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            preferredIDs.insert(locked)
        }

        let excludedIDs = input.avoid
        let recentSignatures = Set(input.recentOutfits.map { StylingCandidate.signature(forGarmentIDs: $0) })
        let rejectedSignatures = Set(input.excluding.map { StylingCandidate.signature(forGarmentIDs: $0) })

        let notes = [input.intent?.rawValue, input.occasionText]
            .compactMap { $0 }
            .filter { !$0.isEmpty }
            .joined(separator: "；")

        return StylingRequest(
            userIntent: notes.isEmpty ? nil : notes,
            lifestyle: StylingLifestyleContext(
                occasion: input.occasionText ?? input.occasion.rawValue,
                venue: nil,
                commuteMode: mapCommuteMode(from: commuteMode),
                activityLevel: activityLevel(from: outdoorTime),
                expectedOutdoorExposureMinutes: outdoorMinutes(from: outdoorTime, commuteLength: commuteLength),
                weather: weather,
                userNotes: notes.isEmpty ? nil : notes
            ),
            expression: expression,
            preferredGarmentIDs: preferredIDs,
            excludedGarmentIDs: excludedIDs,
            recentOutfitSignatures: recentSignatures,
            excludedOutfitSignatures: rejectedSignatures,
            requestedLookCount: requestedLookCount
        )
    }

    static func preferences(
        profile: Profile,
        track: StyleTrack? = nil,
        dna: StyleDNA? = nil,
        taste: TasteProfile? = nil,
        explicitStyleBoundaries: [String] = [],
        explicitlyAvoidedGarmentIDs: Set<String> = [],
        feedbackEvents: [StylingFeedbackEvent] = [],
        feedbackUserID: String? = nil,
        feedbackScene: String? = nil,
        feedbackAsOf: Date = Date()
    ) -> StylingPreferenceProfile {
        let trackStyles = track.map { StyleTrack.top($0.styles, 5) } ?? []
        let trackColors = track.map { StyleTrack.top($0.colors, 5) } ?? []
        let trackFits = track.map { StyleTrack.top($0.fits, 5) } ?? []
        let trackMaterials = track.map { StyleTrack.top($0.materials, 5) } ?? []
        // Raw photo/journal tags are observations, not stable preferences. Only the
        // date-selected, decayed StyleTrack is allowed to turn them into scoring weights.
        let styleFamilies = uniquePreservingOrder(trackStyles)
        let likedColors = uniquePreservingOrder(trackColors)
        let silhouettes = uniquePreservingOrder(trackFits)
        let materials = uniquePreservingOrder(trackMaterials)
        var ownPhotoCount = 0
        for source in dna?.sourceBreakdown ?? [] {
            guard ownPhotoCount < 2 else { break }
            guard source.kind == "own_photo", source.count >= 0 else { continue }
            ownPhotoCount = source.count >= 2 - ownPhotoCount ? 2 : ownPhotoCount + source.count
        }
        let hasStableOwnPhotoProfile = ownPhotoCount >= 2
        let dnaFamilies = hasStableOwnPhotoProfile
            ? (dna?.families ?? [])
                .filter { $0.weight >= 0.2 && $0.weight.isFinite }
                .sorted { lhs, rhs in
                    lhs.weight != rhs.weight ? lhs.weight > rhs.weight : lhs.id < rhs.id
                }
                .map(\.id)
            : []
        func stable(_ values: [String: Double]?) -> [String: Double]? {
            let accepted = (values ?? [:]).filter { !$0.key.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && $0.value.isFinite && $0.value >= 0.2 }
            return accepted.isEmpty ? nil : accepted
        }
        let feedback = StylingFeedbackLearner.learn(
            events: feedbackEvents, userID: feedbackUserID ?? "", scene: feedbackScene, asOf: feedbackAsOf
        )
        func merged(_ base: [String: Double]?, _ learned: [String: Double]) -> [String: Double]? {
            var values = base ?? [:]
            for (key, weight) in learned {
                values[key] = max(values[key] ?? 0, weight)
            }
            return stable(values)
        }
        let learnedTaste = feedback.tasteCategories.reduce(into: taste?.cats ?? [:]) { result, entry in
            var category = result[entry.key] ?? [:]
            for (key, value) in entry.value { category[key] = value }
            result[entry.key] = category
        }

        return StylingPreferenceProfile(
            preferredStyleFamilies: uniquePreservingOrder(styleFamilies + dnaFamilies),
            dislikedStyleFamilies: uniquePreservingOrder(feedback.negativeStyles.keys.sorted()),
            likedColors: uniquePreservingOrder(likedColors + (hasStableOwnPhotoProfile ? (dna?.palette ?? []) : []) + feedback.positiveColors.keys.sorted()),
            dislikedColors: feedback.negativeColors.keys.sorted(),
            preferredSilhouettes: silhouettes,
            comfortNotes: (profile.bodyPains ?? []).compactMap { concern in
                switch concern {
                case "legs": return "avoid_lower_body_focus"
                case "shoulders": return "avoid_shoulder_focus"
                case "belly": return "avoid_midsection_focus"
                case "pear": return "avoid_lower_body_volume"
                case "apple": return "avoid_midsection_volume"
                case "petite": return "avoid_overwhelming_volume"
                default: return nil
                }
            },
            explicitlyAvoidedGarmentIDs: explicitlyAvoidedGarmentIDs,
            styleDNANever: uniquePreservingOrder((dna?.never ?? []) + explicitStyleBoundaries),
            styleDNALikedDirections: dna?.likedDirections,
            styleDNAKeep: hasStableOwnPhotoProfile ? dna?.keep : nil,
            styleDNASignatures: hasStableOwnPhotoProfile ? dna?.signatures : nil,
            styleDNAGrowth: dna?.growth,
            styleDNASummary: hasStableOwnPhotoProfile ? dna?.summary : nil,
            styleFamilyWeights: dnaFamilies.isEmpty ? nil : (dna?.families ?? []).filter { $0.weight >= 0.2 && $0.weight.isFinite },
            styleTrackStyleWeights: merged(track?.styles, feedback.positiveStyles),
            styleTrackColorWeights: merged(track?.colors, feedback.positiveColors),
            styleTrackMaterialWeights: stable(track?.materials),
            styleTrackFitWeights: stable(track?.fits),
            preferredMaterials: materials,
            tasteScalars: taste?.scalars,
            tasteCategories: learnedTaste.isEmpty ? nil : learnedTaste,
            tasteSignals: taste?.signals,
            defaultExpression: .understated
        )
    }

    /// Only self-reported concerns are transferred. We deliberately do not infer body ratios
    /// from incomplete measurements or turn a user's concern into an objective body judgment.
    static func bodyProfile(from profile: Profile) -> BodyProportionProfile? {
        let measured = ProportionCalculator.from(profile)
        var emphasis: [String] = []
        if measured.legMeasured { emphasis.append("measured_leg_proportion:\(measured.legStatus)") }
        if measured.armMeasured { emphasis.append("measured_arm_proportion:\(measured.armStatus)") }
        if let shape = measured.shape { emphasis.append("measured_body_outline:\(shape)") }

        let shoulderToHip: Double? = {
            guard profile.measured.contains("shoulder"),
                  profile.measured.contains("hips"),
                  let shoulder = profile.shoulder,
                  shoulder > 0, profile.hips > 0 else { return nil }
            let ratio = Double(shoulder) / Double(profile.hips)
            return (0.45...1.35).contains(ratio) ? ratio : nil
        }()
        // legLengthCm is measured from navel to floor; convert it to torso/leg ratio.
        let torsoToLegs: Double? = measured.legRatio.map { (1 - $0) / $0 }
        let evidenceCount = [measured.legMeasured, measured.armMeasured, measured.shape != nil, shoulderToHip != nil]
            .filter { $0 }.count
        guard evidenceCount > 0 else { return nil }
        return BodyProportionProfile(
            torsoToLegs: torsoToLegs,
            shoulderToHip: shoulderToHip,
            preferredEmphasis: emphasis,
            avoidEmphasis: [],
            confidence: min(0.9, 0.35 + Double(evidenceCount) * 0.14)
        )
    }

    /// Converts anchor metadata into transferable style principles. Anchor slot recipes are
    /// intentionally not copied, so the new engine must still build looks from the user's closet.
    static func principles(from anchors: [InspirationAnchor]) -> [StylePrinciple] {
        anchors.map { anchor in
            let params = anchor.designParams
            let profile = StyleAnchorDesignProfile(
                category: anchor.category,
                gender: anchor.gender,
                scenes: anchor.scene,
                bodyTypes: anchor.bodyType ?? [],
                formality: accepted(params["formality"], values: ["casual", "curved", "formal", "linear", "organic", "relaxed", "smart_casual"]),
                density: accepted(params["density"], values: ["layered", "minimal", "moderate"]),
                colorStrategy: acceptedColorStrategy(params["colorStrategy"]),
                materialTendency: accepted(params["materialTendency"], values: ["breathable", "chunky", "crisp", "drapey", "fuzzy", "matte", "natural", "rugged", "soft", "stretch", "structured", "suede", "technical", "textured", "thick", "washed"]),
                formalityLevel: params["formalityLevel"].flatMap(Int.init).flatMap { (1...6).contains($0) ? $0 : nil },
                styleID: nonEmpty(params["styleId"]),
                fitType: supportedFitType(params["fitType"]),
                palette: splitList(params["palette"]),
                keywords: splitList(params["keywords"]),
                mixCompatible: splitList(params["mixCompatible"], separators: [",", "，", "、"]),
                sockTip: nonEmpty(params["sockTip"])
            )
            let general = params.keys.sorted().compactMap { key -> String? in
                guard let value = params[key], !value.isEmpty else { return nil }
                return "\(key):\(value)"
            }

            // Do not classify free-form tips by incidental keywords. The complete tip and
            // original design parameters remain available; only explicit structured fields
            // are eligible for dimension scoring by StylingAnchorEvaluator.
            return StylePrinciple(
                id: anchor.id,
                family: anchor.category,
                visualPrinciples: uniquePreservingOrder(general + [anchor.tips].filter { !$0.isEmpty }),
                silhouetteRelationships: profile.fitType.map { ["fitType:\($0)"] } ?? [],
                colorRelationships: uniquePreservingOrder([
                    profile.colorStrategy == nil ? nil : params["colorStrategy"].map { "colorStrategy:\($0)" },
                    profile.palette.isEmpty ? nil : params["palette"].map { "palette:\($0)" }
                ].compactMap { $0 }),
                materialRelationships: profile.materialTendency == nil ? [] : params["materialTendency"].map { ["materialTendency:\($0)"] } ?? [],
                everydayTranslation: anchor.tips,
                expression: .understated,
                designProfile: profile
            )
        }
    }

    private static func acceptedColorStrategy(_ value: String?) -> String? {
        guard let value = nonEmpty(value) else { return nil }
        let normalized = value.lowercased()
        if ["analogous", "contrast", "earth_tone", "high_contrast", "low_saturation", "monochrome", "pastel"].contains(normalized) {
            return normalized
        }
        if normalized == "lowcontrast" || normalized == "low_contrast" { return "low_contrast" }
        return nil
    }

    private static func supportedFitType(_ value: String?) -> String? {
        guard let value = nonEmpty(value) else { return nil }
        let recipe = value.split(separator: ",", maxSplits: 1).first.map(String.init) ?? value
        let tokens = recipe.split(separator: "+").map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
        guard !tokens.isEmpty else { return nil }
        let supportedUpper = ["上修身", "上合身", "上宽松", "上微宽松", "上贴身"]
        let supportedLower = ["下直筒", "下阔腿", "下A字", "下高腰", "下九分", "下微喇", "下锥形"]
        return tokens.allSatisfy { token in
            supportedUpper.contains(token) || supportedLower.contains(token)
        } ? value : nil
    }

    private static func accepted(_ value: String?, values: Set<String>) -> String? {
        guard let value else { return nil }
        let normalized = value.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return values.contains(normalized) ? normalized : nil
    }

    private static func nonEmpty(_ value: String?) -> String? {
        guard let value = value?.trimmingCharacters(in: .whitespacesAndNewlines), !value.isEmpty else { return nil }
        return value
    }

    private static func splitList(_ value: String?, separators: [String] = ["、", "，", ",", "/"]) -> [String] {
        guard let value else { return [] }
        return value.components(separatedBy: CharacterSet(charactersIn: separators.joined()))
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
    }

    private static func mapCommuteMode(from raw: String?) -> CommuteMode {
        guard let value = raw?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased(), !value.isEmpty else { return .unknown }
        switch value {
        case "walking", "walk", "步行", "走路": return .walking
        case "publictransit", "public_transit", "transit", "subway", "metro", "公交", "地铁", "公共交通": return .publicTransit
        case "driving", "car", "开车", "自驾": return .driving
        case "cycling", "bike", "bicycle", "骑行", "自行车": return .cycling
        case "motorcycle", "motorbike", "摩托", "电动车": return .motorcycle
        case "mixed", "mixedmode", "混合", "多种交通": return .mixed
        default: return .unknown
        }
    }

    private static func activityLevel(from raw: String?) -> ActivityLevel {
        guard let value = raw?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased(), !value.isEmpty else { return .unknown }
        guard !containsNegatedActivityPhrase(value) else { return .unknown }
        if ["outdoor", "outdooractivity", "户外", "户外活动", "徒步"].contains(where: value.contains) { return .outdoorActivity }
        if ["long", "extensive", "walking", "长时间步行", "大量步行"].contains(where: value.contains) { return .extensiveWalking }
        if ["seated", "desk", "久坐", "室内办公"].contains(where: value.contains) { return .mostlySeated }
        if ["light", "轻度", "少量活动"].contains(where: value.contains) { return .lightMovement }
        return .unknown
    }

    private static func containsNegatedActivityPhrase(_ value: String) -> Bool {
        let englishNegations = [" not ", " no ", " non ", " without "]
        let padded = " \(value) "
        if englishNegations.contains(where: padded.contains) { return true }
        if ["not-", "not_", "no-", "no_", "non-", "non_"].contains(where: value.hasPrefix) ||
            value.hasPrefix("not") || value.hasPrefix("no") || value.hasPrefix("non") {
            return true
        }
        return ["没有", "并非", "无", "非", "不"].contains(where: value.contains)
    }

    private static func outdoorMinutes(from outdoor: String?, commuteLength: String?) -> Int? {
        if let outdoor {
            return outdoorMinutes(in: outdoor)
        }
        guard let commuteLength else { return nil }
        return outdoorMinutes(in: commuteLength)
    }

    private static func outdoorMinutes(in source: String) -> Int? {
        let pattern = #"([0-9]+(?:\.[0-9]+)?)\s*(小时|hour(?:s)?|h|分钟|min(?:ute)?s?|m)"#
        guard let expression = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) else {
            return nil
        }
        let fullRange = NSRange(source.startIndex..<source.endIndex, in: source)
        let matches = expression.matches(in: source, range: fullRange)

        if !matches.isEmpty {
            var totalMinutes = 0
            for match in matches {
                guard let numberRange = Range(match.range(at: 1), in: source),
                      let unitRange = Range(match.range(at: 2), in: source),
                      let amount = Double(source[numberRange]),
                      amount.isFinite else {
                    return nil
                }
                guard amount > 0 else { continue }
                if numberRange.lowerBound > source.startIndex {
                    let previous = source[source.index(before: numberRange.lowerBound)]
                    guard previous != "-", previous != "−", previous != "." else { return nil }
                }

                let unit = source[unitRange].lowercased()
                let isHour = unit == "小时" || unit == "h" || unit.hasPrefix("hour")
                let converted = isHour ? amount * 60 : amount
                guard converted.isFinite else { return 1440 }
                let rounded = converted.rounded()
                if rounded >= Double(1440 - totalMinutes) {
                    return 1440
                }
                totalMinutes += Int(rounded)
            }
            return totalMinutes > 0 ? min(1440, totalMinutes) : nil
        }

        let trimmed = source.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let value = Int(trimmed), value > 0 else { return nil }
        return min(1440, value)
    }

    private static func uniquePreservingOrder(_ values: [String]) -> [String] {
        var seen = Set<String>()
        return values.filter { !$0.isEmpty && seen.insert($0).inserted }
    }
}
