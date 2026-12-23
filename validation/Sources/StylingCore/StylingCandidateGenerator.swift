import Foundation

/// Deterministic wardrobe search. It creates outfit possibilities; it does not decide
/// whether a look is beautiful. That decision belongs to the evaluator/ranker stages.
struct StylingCandidateGenerator: StylingCandidateGenerating {
    var maximumCandidates: Int = 900

    func generate(
        garments: [StylingGarment],
        preferences: StylingPreferenceProfile,
        body: BodyProportionProfile?,
        request: StylingRequest,
        principles: [StylePrinciple]
    ) async throws -> [StylingCandidate] {
        guard maximumCandidates > 0 else { return [] }
        let usable = garments.filter {
            $0.isOwned && $0.isCategoryKnown && $0.availability == .available && !$0.isMutedByUser &&
            !request.excludedGarmentIDs.contains($0.id) &&
            !preferences.explicitlyAvoidedGarmentIDs.contains($0.id)
        }
        // An owned, available item with an unknown category is not evidence that
        // the wardrobe lacks a role. In that case do not label any generated look
        // as partial or infer a missing category from incomplete classification.
        let allowPartialCandidates = !garments.contains {
            $0.isOwned && !$0.isCategoryKnown && $0.availability == .available
        }

        let usableByID = Dictionary(usable.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        guard request.preferredGarmentIDs.allSatisfy({ usableByID[$0] != nil }) else { return [] }
        let required = request.preferredGarmentIDs.compactMap { usableByID[$0] }
        let requiredOnePieces = required.filter { $0.role == .onePiece }
        let requiredTops = required.filter { $0.role == .top }
        let requiredBottoms = required.filter { $0.role == .bottom }
        let requiredExtras = required.filter { ![.onePiece, .top, .bottom].contains($0.role) }

        guard requiredOnePieces.count <= 1, requiredTops.count <= 2, requiredBottoms.count <= 1 else { return [] }
        guard requiredOnePieces.isEmpty || (requiredTops.isEmpty && requiredBottoms.isEmpty) else { return [] }

        let onePieces = ordered(requiredOnePieces.isEmpty
            ? usable.filter { $0.role == .onePiece }
            : requiredOnePieces, requestID: request.requestID, role: .onePiece, body: body, request: request, preferences: preferences)
        let tops = ordered(usable.filter { $0.role == .top }, requestID: request.requestID, role: .top, body: body, request: request, preferences: preferences)
        let bottoms = ordered(usable.filter { $0.role == .bottom }, requestID: request.requestID, role: .bottom, body: body, request: request, preferences: preferences)
        let outerwear = ordered(usable.filter { $0.role == .outerwear }, requestID: request.requestID, role: .outerwear, body: body, request: request, preferences: preferences)
        let shoes = ordered(usable.filter { $0.role == .shoes }, requestID: request.requestID, role: .shoes, body: body, request: request, preferences: preferences)
        let bags = ordered(usable.filter { $0.role == .bag }, requestID: request.requestID, role: .bag, body: body, request: request, preferences: preferences)
        let accessories = ordered(usable.filter { $0.role == .accessory }, requestID: request.requestID, role: .accessory, body: body, request: request, preferences: preferences)

        let directions = styleDirections(garments: usable, preferences: preferences, principles: principles, expression: request.expression)
        guard !directions.isEmpty else { return [] }

        var results: [StylingCandidate] = []
        var seen = Set<String>()
        var bases: [([StylingGarment], [StylingGarmentRole])] = []

        // A one-piece garment is a complete foundation on its own.
        if requiredOnePieces.isEmpty {
            bases.append(contentsOf: onePieces.map { ([$0], []) })
        } else if let piece = onePieces.first {
            bases.append(([piece], []))
        }

        // Separates need a top and bottom for a complete foundation. If the wardrobe
        // genuinely lacks one side, retain the real owned piece as a partial look and
        // explicitly record the missing role instead of fabricating a replacement.
        let baseTopPool = tops.filter { !isExplicitMiddleLayer($0) }
        let middleTopPool = tops.filter(isExplicitMiddleLayer)
        let topChoices = requiredTops.isEmpty ? baseTopPool : requiredTops.filter { !isExplicitMiddleLayer($0) }
        let bottomChoices = requiredBottoms.isEmpty ? bottoms : requiredBottoms

        if !topChoices.isEmpty && !bottomChoices.isEmpty {
            for top in topChoices {
                for bottom in bottomChoices {
                    bases.append(([top, bottom], []))
                    // A third clothing layer is emitted only when the wardrobe record
                    // explicitly marks a second top as a middle layer. No name guessing.
                    for middle in middleTopPool where middle.id != top.id {
                        bases.append(([top, middle, bottom], []))
                    }
                }
            }
        } else if !topChoices.isEmpty {
            bases.append(contentsOf: topChoices.map { ([$0], [.bottom]) })
        } else if !bottomChoices.isEmpty {
            bases.append(contentsOf: bottomChoices.map { ([$0], [.top]) })
        }

        // A locked middle-layer top cannot silently disappear; without a foundation
        // top and bottom it is only represented as a partial structure.
        if !requiredTops.isEmpty && requiredTops.allSatisfy(isExplicitMiddleLayer) {
            bases.append(contentsOf: requiredTops.map { ([$0], [.top, .bottom]) })
        }

        // Stable order and signature deduplication keep bounded search deterministic.
        var baseSeen = Set<String>()
        bases = bases.filter { base, missing in
            let key = base.map(\.id).sorted().joined(separator: "|") + "::" + missing.map(\.rawValue).sorted().joined(separator: "|")
            return baseSeen.insert(key).inserted
        }

        for (base, missingRoles) in bases {
            appendVariants(
                base: base, missingRoles: missingRoles, allowPartialCandidates: allowPartialCandidates,
                outerwear: outerwear, shoes: shoes, bags: bags,
                accessories: accessories, requiredExtras: requiredExtras,
                directions: directions, principles: principles,
                preferences: preferences, request: request, into: &results, seen: &seen
            )
            if results.count >= maximumCandidates { return results }
        }
        return results
    }

    private func isExplicitMiddleLayer(_ garment: StylingGarment) -> Bool {
        let markers = (garment.legacyTags ?? []).map { $0.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() }
        return markers.contains("中间层") || markers.contains("middle-layer") || markers.contains("mid-layer")
    }

    private func appendVariants(
        base: [StylingGarment],
        missingRoles: [StylingGarmentRole],
        allowPartialCandidates: Bool,
        outerwear: [StylingGarment],
        shoes: [StylingGarment],
        bags: [StylingGarment],
        accessories: [StylingGarment],
        requiredExtras: [StylingGarment],
        directions: [String],
        principles: [StylePrinciple],
        preferences: StylingPreferenceProfile,
        request: StylingRequest,
        into results: inout [StylingCandidate],
        seen: inout Set<String>
    ) {
        let startingCount = results.count
        let perBaseLimit = 12
        guard results.count < maximumCandidates else { return }
        func options(for role: StylingGarmentRole, from pool: [StylingGarment], limit: Int) -> [StylingGarment?] {
            let locked = requiredExtras.filter { $0.role == role }
            if !locked.isEmpty { return locked.map(Optional.some) }
            let available = Array(pool.prefix(limit)).map(Optional.some)
            // Footwear is part of a complete daily outfit. If the wardrobe has none,
            // retain the real foundation as partial and expose the missing shoe role.
            if role == .shoes { return available.isEmpty ? [nil] : available }
            return [nil] + available
        }
        let outerOptions = options(for: .outerwear, from: outerwear, limit: 6)
        let shoeOptions = options(for: .shoes, from: shoes, limit: 30)
        // Bags and accessories are deliberately optional. The generator does not
        // assume that more styling elements make an outfit better.
        let bagOptions = options(for: .bag, from: bags, limit: 8)
        let accessoryOptions = options(for: .accessory, from: accessories, limit: 8)

        for outer in outerOptions {
            for shoe in shoeOptions {
                for bag in bagOptions {
                    for accessory in accessoryOptions {
                        var selected = base
                        if let outer { selected.append(outer) }
                        if let shoe { selected.append(shoe) }
                        if let bag { selected.append(bag) }
                        if let accessory { selected.append(accessory) }
                        guard selected.count <= 6 else { continue }
                        guard request.preferredGarmentIDs.isSubset(of: Set(selected.map(\.id))) else { continue }
                        let ids = selected.map(\.id).sorted()
                        guard Set(ids).count == ids.count else { continue }
                        let signature = ids.joined(separator: "|")
                        guard !request.excludedOutfitSignatures.contains(signature) else { continue }
                        var candidateMissingRoles = missingRoles
                        if shoe == nil && !candidateMissingRoles.contains(.shoes) {
                            candidateMissingRoles.append(.shoes)
                        }
                        candidateMissingRoles = Array(Set(candidateMissingRoles)).sorted { $0.rawValue < $1.rawValue }
                        guard candidateMissingRoles.isEmpty || allowPartialCandidates else { continue }
                        let completeness: StylingOutfitCompleteness = candidateMissingRoles.isEmpty ? .complete : .partial
                        let transformations = selected.compactMap { garment -> StylingTransformation? in
                            guard garment.fitObservation == .tooLarge else { return nil }
                            return StylingTransformation(
                                id: "reinterpret-oversized-\(garment.id)",
                                targetGarmentIDs: [garment.id],
                                action: "尝试有意保留宽松轮廓，并通过袖口、衣摆或下装比例整理整体造型",
                                intendedVisualEffect: "让偏大的版型成为自然、协调的风格表达",
                                conditions: ["活动舒适", "符合用户偏好", "整体比例协调"],
                                cautions: ["不强制塞衣角或卷袖", "若穿着不舒适则不采用"],
                                confidence: 0.65
                            )
                        }

                        // Keep several plausible style readings for the same garments.
                        // An item is not permanently assigned to one style family.
                        for styleDirection in directions.prefix(3) {
                            let principleIDs = principles
                                .filter { normalized($0.family) == normalized(styleDirection) }
                                .map(\.id)
                            let candidateSignature = signature + "::" + normalized(styleDirection)
                            guard seen.insert(candidateSignature).inserted else { continue }
                            let candidate = StylingCandidate(
                                id: stableID(candidateSignature),
                                garmentIDs: ids,
                                styleDirection: styleDirection,
                                expression: request.expression,
                                transformations: transformations,
                                principleIDs: principleIDs,
                                explanation: {
                                    let baseReason = transformations.isEmpty
                                        ? "以现有衣物建立自然、适合当前生活情境的搭配。"
                                        : "尝试把原本偏大的单品转化为有意的宽松轮廓，同时保持日常可穿性。"
                                    guard !candidateMissingRoles.isEmpty else { return baseReason }
                                    let missingNames = candidateMissingRoles.map { role -> String in
                                        switch role {
                                        case .top: "上衣"
                                        case .bottom: "下装"
                                        case .onePiece: "连衣裙/连体单品"
                                        case .outerwear: "外套"
                                        case .shoes: "鞋履"
                                        case .bag: "包"
                                        case .accessory: "配饰"
                                        }
                                    }
                                    return "部分搭配：衣橱当前缺少\(missingNames.joined(separator: "、"))。\(baseReason)"
                                }(),
                                generationSource: "wardrobe_search",
                                diversityProfile: diversityProfile(for: selected),
                                completeness: completeness,
                                missingRoles: candidateMissingRoles
                            )
                            results.append(candidate)
                                if results.count >= maximumCandidates || results.count - startingCount >= perBaseLimit { return }
                        }
                    }
                }
            }
        }
    }

    private func diversityProfile(for garments: [StylingGarment]) -> StylingDiversityProfile {
        let core = Set(garments.filter { [.top, .bottom, .onePiece, .outerwear].contains($0.role) }.map(\.id))
        let silhouette = garments.filter { [.top, .bottom, .onePiece, .outerwear].contains($0.role) }
            .map { "\(String(describing: $0.role)):\($0.silhouette ?? $0.fit ?? $0.length ?? "-")" }
            .sorted().joined(separator: "|")
        let palette = garments.compactMap { $0.colorFamily ?? $0.colorHex }.sorted().joined(separator: "|")
        let materials = garments.compactMap { $0.materialFeel ?? $0.fabric ?? $0.structure }.sorted().joined(separator: "|")
        let layering = "tops:\(garments.filter { $0.role == .top }.count)|outer:\(garments.filter { $0.role == .outerwear }.count)|onepiece:\(garments.filter { $0.role == .onePiece }.count)"
        return StylingDiversityProfile(coreGarmentIDs: core, silhouette: silhouette, palette: palette, materials: materials, layering: layering)
    }

    private func styleDirections(
        garments: [StylingGarment],
        preferences: StylingPreferenceProfile,
        principles: [StylePrinciple],
        expression: StyleExpression
    ) -> [String] {
        let disliked = Set(preferences.dislikedStyleFamilies.map(normalized))
        var values: [String] = []
        values.append(contentsOf: preferences.preferredStyleFamilies.filter {
            !disliked.contains(normalized($0))
        })
        values.append(contentsOf: (preferences.styleDNALikedDirections ?? []).filter {
            !disliked.contains(normalized($0))
        })
        let weightedFamilies = (preferences.styleFamilyWeights ?? [])
            .filter { $0.weight.isFinite && $0.weight >= 0.2 && !disliked.contains(normalized($0.id)) }
            .sorted { $0.weight == $1.weight ? $0.id < $1.id : $0.weight > $1.weight }
            .map(\.id)
        values.append(contentsOf: weightedFamilies)
        // styleDNAGrowth is deliberately excluded from candidate inference until each
        // growth statement has independent, attributable evidence.
        let allowedPrinciples = principles.filter { principle in
            guard !disliked.contains(normalized(principle.family)) else { return false }
            switch expression {
            case .understated: return principle.expression == .understated
            case .distinctive: return principle.expression != .experimental
            case .experimental: return true
            }
        }
        values.append(contentsOf: allowedPrinciples.map(\.family))
        if values.isEmpty {
            values.append(contentsOf: garments.flatMap(\.styleCues).filter {
                !disliked.contains(normalized($0))
            })
        }
        if values.isEmpty {
            // Do not silently fall back to a style the user explicitly dislikes.
            values = disliked.contains(normalized("自然日常")) ? [] : ["自然日常"]
        }
        var seen = Set<String>()
        return values.filter { !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
            .filter { seen.insert(normalized($0)).inserted }
            .prefix(6)
            .map { $0 }
    }

    /// Exploration priority is advisory: it changes search order, never eligibility.
    /// Unknown or low-confidence evidence contributes exactly zero.
    private func ordered(
        _ garments: [StylingGarment],
        requestID: String,
        role: StylingGarmentRole,
        body: BodyProportionProfile?,
        request: StylingRequest,
        preferences: StylingPreferenceProfile
    ) -> [StylingGarment] {
        garments.sorted {
            let left = explorationScore($0, role: role, body: body, request: request, preferences: preferences)
            let right = explorationScore($1, role: role, body: body, request: request, preferences: preferences)
            if left != right { return left > right }
            return stableID("\(requestID)|\($0.id)") < stableID("\(requestID)|\($1.id)")
        }
    }

    private func explorationScore(
        _ garment: StylingGarment,
        role: StylingGarmentRole,
        body: BodyProportionProfile?,
        request: StylingRequest,
        preferences: StylingPreferenceProfile
    ) -> Double {
        var score = 0.0
        let weather = request.lifestyle.weather
        var temperature = weather.feelsLikeCelsius
        var humidity = weather.humidityPercent
        var raining = weather.isRaining
        var precipitation = weather.precipitationProbability

        if let sceneWeather = request.sceneEnvironment?.weather, sceneWeather.isFresh() {
            if sceneWeather.isFieldFresh("feelsLikeRange"), let midpoint = sceneWeather.feelsLikeRange?.midpointCelsius {
                temperature = midpoint
            }
            if sceneWeather.isFieldFresh("humidityPercent"), let value = sceneWeather.humidityPercent { humidity = value }
            if sceneWeather.isFieldFresh("precipitation") {
                if let value = sceneWeather.precipitation?.isRaining { raining = value }
                if let value = sceneWeather.precipitation?.probabilityPercent { precipitation = value }
            }
        }

        // Scene/weather signals only prioritize useful candidates. They never exclude garments.
        if let temperature, temperature.isFinite {
            if temperature <= 12, let warmth = garment.warmthLevel { score += Double(warmth) * 1.15 }
            if temperature >= 25, let warmth = garment.warmthLevel { score -= Double(warmth) * 0.9 }
            if temperature <= 12, containsAny(garment.seasonTags, ["冬", "winter", "秋冬"]) { score += 0.8 }
            if temperature >= 25, containsAny(garment.seasonTags, ["夏", "summer"]) { score += 0.8 }
        }
        if (raining == true || (precipitation ?? 0) >= 60) {
            let weatherText = searchableText(garment)
            if containsAny([weatherText], ["防水", "防泼水", "速干", "waterproof", "water-resistant", "quick-dry", "technical"]) { score += 1.5 }
            if role == .shoes && containsAny([weatherText], ["皮革", "麂皮", "suede"]) { score -= 0.25 }
        }
        if let humidity, humidity >= 70,
           containsAny([searchableText(garment)], ["透气", "亚麻", "棉麻", "网眼", "breathable", "linen", "mesh"]) {
            score += 0.8
        }

        // Structured occasion wins. The free-form legacy label is display-only.
        let occasion = request.sceneEnvironment?.occasion
        let occasionEvidence = occasion?.evidence
        let occasionIsSupported = occasion != nil && (
            occasionEvidence == nil ||
            (occasionEvidence?.source == .userSelected) ||
            ((occasionEvidence?.confidence ?? 0) >= 0.5 && (occasionEvidence?.isValid() ?? false))
        )
        if occasionIsSupported, let target = occasion?.resolvedFormalityTarget, let formality = garment.formality {
            score -= Double(abs(formality - target)) * 0.65
        }
        if occasionIsSupported, let requirements = occasion?.requirements {
            if requirements.contains(.outerwear), role == .outerwear { score += 0.9 }
            if requirements.contains(.layering), role == .top && isExplicitMiddleLayer(garment) { score += 0.7 }
            if requirements.contains(.polishedFootwear), role == .shoes, let formality = garment.formality {
                score += Double(formality) * 0.25
            }
        }

        // Body profile contributes only when the overall profile has adequate confidence
        // and each ratio is finite/plausible. Missing values stay neutral.
        if let body, body.confidence >= 0.55 {
            if role == .top, let ratio = body.torsoToLegs, ratio.isFinite, (0.55...1.8).contains(ratio) {
                let length = (garment.length ?? garment.coatLength ?? "").lowercased()
                if ratio >= 1.05 && containsAny([length], ["短", "cropped", "short"]) { score += 1.1 }
                if ratio <= 0.85 && containsAny([length], ["常规", "长", "regular", "long"]) { score += 0.8 }
            }
            if role == .bottom, let ratio = body.torsoToLegs, ratio.isFinite, (0.55...1.8).contains(ratio) {
                let rise = (garment.waistRise ?? "").lowercased()
                if ratio >= 1.05 && containsAny([rise], ["高", "high"]) { score += 1.1 }
                if ratio <= 0.85 && containsAny([rise], ["中", "低", "mid", "low"]) { score += 0.7 }
            }
            if role == .top, let ratio = body.shoulderToHip, ratio.isFinite, (0.65...1.45).contains(ratio) {
                let upper = searchableText(garment)
                if ratio >= 1.08 && containsAny([upper], ["柔软", "落肩", "垂坠", "soft", "drape"]) { score += 0.75 }
                if ratio <= 0.92 && containsAny([upper], ["挺括", "结构", "肩线", "structured", "crisp"]) { score += 0.55 }
            }
            if role == .bottom,
               let upperVolume = body.visualUpperBodyVolume,
               let lowerVolume = body.visualLowerBodyVolume,
               upperVolume.isFinite, lowerVolume.isFinite {
                let difference = upperVolume - lowerVolume
                if difference > 0.15 && containsAny([searchableText(garment)], ["阔腿", "a字", "宽松", "wide", "volume"]) { score += 0.65 }
                if difference < -0.15 && containsAny([searchableText(garment)], ["直筒", "修身", "straight", "slim"]) { score += 0.45 }
            }
            let emphasis = body.preferredEmphasis + body.avoidEmphasis
            if !emphasis.isEmpty && containsAny([searchableText(garment)], emphasis) { score += 0.35 }
        }

        // Long-term signals are soft search preferences. Growth is intentionally not read:
        // without independently grounded evidence it must not create a style/body inference.
        let itemText = searchableText(garment)
        let likedDirections = preferences.styleDNALikedDirections ?? []
        let keepSignals = (preferences.styleDNAKeep ?? []) + (preferences.styleDNASignatures ?? [])
        if containsAny([itemText], likedDirections) { score += 1.1 }
        if containsAny([itemText], keepSignals) { score += 0.65 }
        if containsAny(garment.styleCues, preferences.preferredStyleFamilies) { score += 0.7 }
        if let weight = preferences.styleFamilyWeights?
            .filter({ $0.id.caseInsensitiveCompare(garment.styleName ?? "") == .orderedSame && $0.weight.isFinite })
            .map(\.weight).max() {
            score += min(1, max(0, weight))
        }
        if let weight = preferences.styleTrackFitWeights?.filter({ key, value in
            value.isFinite && containsAny([itemText], [key])
        }).map(\.value).max() {
            score += min(0.8, max(0, weight))
        }
        if let weight = preferences.styleTrackColorWeights?.filter({ key, value in
            value.isFinite && containsAny([garment.colorFamily ?? "", garment.colorTone ?? ""], [key])
        }).map(\.value).max() {
            score += min(0.5, max(0, weight))
        }
        return score
    }

    private func searchableText(_ garment: StylingGarment) -> String {
        ([garment.name, garment.garmentKind, garment.styleName, garment.fit, garment.fitExtreme,
          garment.silhouette, garment.length, garment.coatLength, garment.waistRise,
          garment.fabric, garment.materialFeel, garment.structure, garment.thickness,
          garment.seasonTags.joined(separator: " "), garment.occasionTags.joined(separator: " "),
          garment.legacyTags?.joined(separator: " ")].compactMap { $0 })
            .joined(separator: " ").lowercased()
    }

    private func containsAny(_ haystacks: [String], _ needles: [String]) -> Bool {
        let values = haystacks.map { $0.lowercased() }
        return needles.contains { needle in
            let term = needle.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            return !term.isEmpty && values.contains { $0.contains(term) }
        }
    }

    private func normalized(_ value: String) -> String {
        value.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    }

    private func stableID(_ value: String) -> String {
        // Stable FNV-1a identifier; avoids random IDs changing between repeated requests.
        var hash: UInt64 = 14695981039346656037
        for byte in value.utf8 {
            hash ^= UInt64(byte)
            hash &*= 1099511628211
        }
        return String(hash, radix: 16)
    }
}
