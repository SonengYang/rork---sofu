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
        if let locked = input.lockedItemId, !locked.isEmpty {
            preferredIDs.insert(locked)
        }

        let excludedIDs = input.avoid
        let recentSignatures = Set(input.recentOutfits.map { $0.sorted().joined(separator: "|") })
        let rejectedSignatures = Set(input.excluding.map { $0.sorted().joined(separator: "|") })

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
        explicitlyAvoidedGarmentIDs: Set<String> = [],
        explicitStyleBoundaries: [String] = []
    ) -> StylingPreferenceProfile {
        let trackStyles = track.map { StyleTrack.top($0.styles, 5) } ?? []
        let evidenceStyles = (profile.preferredStyleTags ?? []).flatMap { $0.tags.styles }
        let styleFamilies = uniquePreservingOrder(trackStyles + evidenceStyles)

        let trackColors = track.map { StyleTrack.top($0.colors, 5) } ?? []
        let evidenceColors = (profile.preferredStyleTags ?? []).flatMap { $0.tags.colors }
        let likedColors = uniquePreservingOrder(trackColors + evidenceColors)

        let trackFits = track.map { StyleTrack.top($0.fits, 5) } ?? []
        let evidenceFits = (profile.preferredStyleTags ?? []).flatMap { $0.tags.fits }
        let silhouettes = uniquePreservingOrder(trackFits + evidenceFits)

        let trackMaterials = track.map { StyleTrack.top($0.materials, 5) } ?? []
        let evidenceMaterials = (profile.preferredStyleTags ?? []).flatMap { $0.tags.materials }
        let materials = uniquePreservingOrder(trackMaterials + evidenceMaterials)
        let dnaFamilies = (dna?.families ?? []).sorted { $0.weight > $1.weight }.map(\.id)

        return StylingPreferenceProfile(
            preferredStyleFamilies: uniquePreservingOrder(styleFamilies + dnaFamilies),
            dislikedStyleFamilies: [],
            likedColors: uniquePreservingOrder(likedColors + (dna?.palette ?? [])),
            dislikedColors: [],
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
            styleDNANever: uniquePreservingOrder(explicitStyleBoundaries + (dna?.never ?? [])),
            styleDNAKeep: dna?.keep,
            styleDNASignatures: dna?.signatures,
            styleDNAGrowth: dna?.growth,
            styleDNAPreferences: dna?.preferences,
            styleDNASummary: dna?.summary,
            styleFamilyWeights: dna?.families,
            preferredMaterials: materials,
            sceneStyleWeights: track?.styles,
            sceneColorWeights: track?.colors,
            sceneMaterialWeights: track?.materials,
            sceneFitWeights: track?.fits,
            tasteScalars: taste?.scalars,
            tasteCategories: taste?.cats,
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
        let unified = BodyProfileEvidence.resolve(profile)
        let descriptionConfidence = unified.descriptionEvidence?.confidence ?? 0
        guard evidenceCount > 0 || (unified.description != nil && descriptionConfidence >= 0.3) else { return nil }
        return BodyProportionProfile(
            torsoToLegs: torsoToLegs,
            shoulderToHip: shoulderToHip,
            preferredEmphasis: emphasis,
            avoidEmphasis: [],
            confidence: evidenceCount > 0 ? min(0.9, 0.35 + Double(evidenceCount) * 0.14) : min(0.55, descriptionConfidence),
            bodyDescription: unified.description,
            bodyDescriptionSource: unified.descriptionEvidence?.source.rawValue,
            bodyDescriptionConfidence: unified.descriptionEvidence?.confidence
        )
    }

    /// Converts anchor metadata into transferable style principles. Anchor slot recipes are
    /// intentionally not copied, so the new engine must still build looks from the user's closet.
    static func principles(from anchors: [InspirationAnchor]) -> [StylePrinciple] {
        anchors.map { anchor in
            let params = anchor.designParams
            let silhouette = values(for: ["silhouette", "proportion", "shape", "fit", "fitType", "length", "volume"], in: params)
            let colors = values(for: ["colorStrategy", "palette", "color", "contrast"], in: params)
            let materials = values(for: ["material", "materialTendency", "texture", "fabric", "finish"], in: params)
            let tip = anchor.tips.lowercased()
            let silhouetteTips = ["腰线", "比例", "廓形", "版型", "上松下紧", "上紧下松", "短上衣", "高腰", "裤脚", "衣长", "显高", "显瘦"].contains(where: tip.contains) ? [anchor.tips] : []
            let colorTips = ["配色", "颜色", "色系", "底色", "同色", "撞色", "呼应", "冷暖", "明度", "饱和"].contains(where: tip.contains) ? [anchor.tips] : []
            let materialTips = ["面料", "材质", "肌理", "质感", "针织", "羊毛", "真丝", "麂皮", "挺括", "垂坠"].contains(where: tip.contains) ? [anchor.tips] : []
            let general = params.keys.sorted().compactMap { key -> String? in
                guard let value = params[key], !value.isEmpty else { return nil }
                return "\(key):\(value)"
            }

            return StylePrinciple(
                id: anchor.id,
                family: anchor.category,
                visualPrinciples: uniquePreservingOrder(general + [anchor.tips].filter { !$0.isEmpty }),
                silhouetteRelationships: uniquePreservingOrder(silhouette + silhouetteTips),
                colorRelationships: uniquePreservingOrder(colors + colorTips),
                materialRelationships: uniquePreservingOrder(materials + materialTips),
                everydayTranslation: anchor.tips,
                expression: .understated
            )
        }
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
        if ["outdoor", "outdooractivity", "户外", "户外活动", "徒步"].contains(where: value.contains) { return .outdoorActivity }
        if ["long", "extensive", "walking", "长时间步行", "大量步行"].contains(where: value.contains) { return .extensiveWalking }
        if ["seated", "desk", "久坐", "室内办公"].contains(where: value.contains) { return .mostlySeated }
        if ["light", "轻度", "少量活动"].contains(where: value.contains) { return .lightMovement }
        return .unknown
    }

    private static func outdoorMinutes(from outdoor: String?, commuteLength: String?) -> Int? {
        let source = [outdoor, commuteLength].compactMap { $0 }.joined(separator: " ")
        let digits = source.split(whereSeparator: { !$0.isNumber }).compactMap { Int($0) }
        guard let value = digits.first, value > 0 else { return nil }
        if source.contains("小时") || source.lowercased().contains("hour") { return min(1440, value * 60) }
        return min(1440, value)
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
