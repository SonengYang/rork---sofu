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
            $0.isOwned && !$0.isCategoryKnown && $0.availability == .available && !$0.isMutedByUser &&
            !request.excludedGarmentIDs.contains($0.id) &&
            !preferences.explicitlyAvoidedGarmentIDs.contains($0.id)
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

        // Build each foundation family independently, then interleave them so a
        // large one-piece or separates pool cannot consume the search budget first.
        let onePieceBases = (requiredOnePieces.isEmpty ? onePieces : Array(requiredOnePieces.prefix(1)))
            .map { ([$0], [StylingGarmentRole]()) }

        let baseTopPool = tops.filter { !isExplicitMiddleLayer(confirmedExplorationFacts($0)) }
        let middleTopPool = tops.filter { isExplicitMiddleLayer(confirmedExplorationFacts($0)) }
        let topChoices = requiredTops.isEmpty
            ? baseTopPool
            : requiredTops.filter { !isExplicitMiddleLayer(confirmedExplorationFacts($0)) }
        let bottomChoices = requiredBottoms.isEmpty ? bottoms : requiredBottoms

        var separatesBases: [([StylingGarment], [StylingGarmentRole])] = []
        if !topChoices.isEmpty && !bottomChoices.isEmpty {
            let pairIndices = fairIndexCombinations(
                counts: [topChoices.count, bottomChoices.count],
                limit: maximumCandidates
            )
            for pair in pairIndices {
                separatesBases.append(([topChoices[pair[0]], bottomChoices[pair[1]]], []))
            }

            // Layered foundations are explored as a separate family and interleaved
            // with simple separates, rather than being appended behind all simple pairs.
            if !middleTopPool.isEmpty {
                let layeredIndices = fairIndexCombinations(
                    counts: [topChoices.count, middleTopPool.count, bottomChoices.count],
                    limit: maximumCandidates
                )
                let layeredBases = layeredIndices.map { index in
                    ([topChoices[index[0]], middleTopPool[index[1]], bottomChoices[index[2]]], [StylingGarmentRole]())
                }
                separatesBases = fairRoundRobin([separatesBases, layeredBases], limit: maximumCandidates)
            }
        } else if !topChoices.isEmpty {
            separatesBases = topChoices.map { ([$0], [.bottom]) }
        } else if !bottomChoices.isEmpty {
            separatesBases = bottomChoices.map { ([$0], [.top]) }
        }

        // A locked middle-layer top cannot silently disappear.
        if !requiredTops.isEmpty && requiredTops.allSatisfy({ isExplicitMiddleLayer(confirmedExplorationFacts($0)) }) {
            separatesBases.append(contentsOf: requiredTops.map { ([$0], [.top, .bottom]) })
        }

        bases = fairRoundRobin([onePieceBases, separatesBases], limit: maximumCandidates)

        // Stable signature deduplication before expansion.
        var baseSeen = Set<String>()
        bases = bases.filter { base, missing in
            let baseSignature = StylingCandidate.signature(forGarmentIDs: base.map(\.id))
            let missingSignature = missing.map { $0.rawValue }.sorted().joined(separator: "|")
            let key = "\(baseSignature.utf8.count):\(baseSignature)\(missingSignature.utf8.count):\(missingSignature)"
            return baseSeen.insert(key).inserted
        }

        let divisor = max(1, bases.count)
        let perBaseBudget = min(12, max(1, (maximumCandidates - 1) / divisor + 1))
        for (baseIndex, (base, missingRoles)) in bases.enumerated() {
            appendVariants(
                base: base, missingRoles: missingRoles, allowPartialCandidates: allowPartialCandidates,
                outerwear: outerwear, shoes: shoes, bags: bags,
                accessories: accessories, requiredExtras: requiredExtras,
                directions: directions, principles: principles,
                preferences: preferences, request: request, baseIndex: baseIndex,
                perBaseLimit: perBaseBudget, into: &results, seen: &seen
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
        baseIndex: Int,
        perBaseLimit: Int,
        into results: inout [StylingCandidate],
        seen: inout Set<String>
    ) {
        let startingCount = results.count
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

        // Rotate which optional category receives the earliest exploration slots.
        // Across bases this prevents outerwear, shoes, bags or accessories from being
        // starved by the fixed nesting order of a Cartesian product.
        let optionPools: [[StylingGarment?]] = [outerOptions, shoeOptions, bagOptions, accessoryOptions]
        let variantCount = max(1, perBaseLimit)
        let combinations = fairRotatingOptionIndices(
            counts: optionPools.map(\.count),
            limit: variantCount,
            rotation: baseIndex % optionPools.count
        )

        for indices in combinations {
            let selectedOptions = zip(optionPools, indices).map { pool, index in pool[index] }
            var selected = base
            for item in selectedOptions.compactMap({ $0 }) { selected.append(item) }
            guard selected.count <= 6 else { continue }
            guard request.preferredGarmentIDs.isSubset(of: Set(selected.map(\.id))) else { continue }
            let ids = selected.map(\.id).sorted()
            guard Set(ids).count == ids.count else { continue }
            let signature = StylingCandidate.signature(forGarmentIDs: ids)
            guard !request.excludedOutfitSignatures.contains(signature) else { continue }

            var candidateMissingRoles = missingRoles
            if selectedOptions[1] == nil && !candidateMissingRoles.contains(.shoes) {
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
                    diversityProfile: StylingDiversityEvidenceBuilder.build(for: selected, styleDirection: styleDirection),
                    completeness: completeness,
                    missingRoles: candidateMissingRoles
                )
                results.append(candidate)
                if results.count >= maximumCandidates || results.count - startingCount >= perBaseLimit { return }
            }
        }
    }

    /// Deterministic diagonal enumeration spreads a bounded search budget across
    /// all index dimensions instead of exhausting the first nested-loop category.
    private func fairIndexCombinations(
        counts: [Int],
        limit: Int,
        startingDiagonal: Int = 0
    ) -> [[Int]] {
        guard !counts.isEmpty, counts.allSatisfy({ $0 > 0 }), limit > 0 else { return [] }
        let maximumDiagonal = counts.reduce(0) { $0 + $1 - 1 }
        guard startingDiagonal <= maximumDiagonal else { return [] }
        var output: [[Int]] = []
        for diagonal in startingDiagonal...maximumDiagonal {
            var current = Array(repeating: 0, count: counts.count)
            func visit(_ dimension: Int, _ remaining: Int) {
                guard output.count < limit else { return }
                if dimension == counts.count {
                    if remaining == 0 { output.append(current) }
                    return
                }
                for index in 0..<counts[dimension] where index <= remaining {
                    current[dimension] = index
                    visit(dimension + 1, remaining - index)
                    if output.count >= limit { return }
                }
            }
            visit(0, diagonal)
            if output.count >= limit { break }
        }
        return output
    }

    private func fairRotatingOptionIndices(counts: [Int], limit: Int, rotation: Int) -> [[Int]] {
        guard !counts.isEmpty, counts.allSatisfy({ $0 > 0 }), limit > 0 else { return [] }
        var output = [[Int]]()
        let zero = Array(repeating: 0, count: counts.count)
        let order = (0..<counts.count).map { ($0 + rotation) % counts.count }
        if limit == 1 {
            if let dimension = order.first(where: { counts[$0] > 1 }) {
                var first = zero
                first[dimension] = 1
                return [first]
            }
            return [zero]
        }
        output.append(zero)
        if limit > 1 {
            var allFirstChoices = zero
            for dimension in 0..<counts.count where counts[dimension] > 1 {
                allFirstChoices[dimension] = 1
            }
            if allFirstChoices.contains(where: { $0 > 0 }) { output.append(allFirstChoices) }
        }
        for dimension in order {
            guard output.count < limit, counts[dimension] > 1 else { continue }
            var indices = zero
            indices[dimension] = 1
            if !output.contains(indices) { output.append(indices) }
        }
        // Enumerate the remaining diagonal combinations once. The previous
        // implementation regenerated the entire prefix for every diagonal,
        // repeatedly visiting combinations already considered in earlier rounds.
        // Starting at diagonal 2 preserves the existing zero/first-choice prefix
        // and the exact deterministic order of all later combinations.
        let remainingCount = limit - output.count
        if remainingCount > 0 {
            output.append(contentsOf: fairIndexCombinations(
                counts: counts,
                limit: remainingCount,
                startingDiagonal: 2
            ))
        }
        return output
    }

    private func fairRoundRobin<Element>(_ buckets: [[Element]], limit: Int) -> [Element] {
        guard limit > 0 else { return [] }
        var result: [Element] = []
        let maximumCount = buckets.map(\.count).max() ?? 0
        for index in 0..<maximumCount {
            for bucket in buckets where index < bucket.count {
                result.append(bucket[index])
                if result.count >= limit { return result }
            }
        }
        return result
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
            values.append(contentsOf: garments.flatMap { confirmedExplorationFacts($0).styleCues }.filter {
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
        // All garment-level search facts pass through the shared confirmation gate.
        // Request-side weather/scene and body-profile confidence remain unchanged.
        let observed = confirmedExplorationFacts(garment)
        var score = 0.0
        let weather = request.lifestyle.weather
        var temperature = weather.feelsLikeCelsius.flatMap { $0.isFinite ? $0 : nil }
        var humidity = weather.humidityPercent.flatMap { $0.isFinite && (0...100).contains($0) ? $0 : nil }
        var raining = weather.isRaining
        var precipitation = weather.precipitationProbability.flatMap { $0.isFinite && (0...100).contains($0) ? $0 : nil }

        if let sceneWeather = request.sceneEnvironment?.weather, sceneWeather.isFresh() {
            func hasUsableWeatherEvidence(_ field: String) -> Bool {
                guard sceneWeather.isFieldFresh(field),
                      let evidence = sceneWeather.fieldEvidence[field] else {
                    return false
                }
                return evidence.confidence.isFinite && (0...1).contains(evidence.confidence) && evidence.confidence >= 0.5
            }
            if hasUsableWeatherEvidence("feelsLikeRange"), let midpoint = sceneWeather.feelsLikeRange?.midpointCelsius {
                temperature = midpoint
            }
            if hasUsableWeatherEvidence("humidityPercent"), let value = sceneWeather.humidityPercent,
               value.isFinite, (0...100).contains(value) { humidity = value }
            if hasUsableWeatherEvidence("precipitation") {
                if let value = sceneWeather.precipitation?.isRaining { raining = value }
                if let value = sceneWeather.precipitation?.probabilityPercent,
                   value.isFinite, (0...100).contains(value) { precipitation = value }
            }
        }

        // Scene/weather signals only prioritize useful candidates. They never exclude garments.
        if let temperature, temperature.isFinite {
            if temperature <= 12, let warmth = observed.warmthLevel { score += Double(warmth) * 1.15 }
            if temperature >= 25, let warmth = observed.warmthLevel { score -= Double(warmth) * 0.9 }
            if temperature <= 12, containsAny(observed.seasonTags, ["冬", "winter", "秋冬"]) { score += 0.8 }
            if temperature >= 25, containsAny(observed.seasonTags, ["夏", "summer"]) { score += 0.8 }
        }
        if (raining == true || (precipitation ?? 0) >= 60) {
            let weatherText = searchableText(observed)
            if containsAny([weatherText], ["防水", "防泼水", "速干", "waterproof", "water-resistant", "quick-dry", "technical"]) { score += 1.5 }
            if role == .shoes && containsAny([weatherText], ["皮革", "麂皮", "suede"]) { score -= 0.25 }
        }
        if let humidity, humidity >= 70,
           containsAny([searchableText(observed)], ["透气", "亚麻", "棉麻", "网眼", "breathable", "linen", "mesh"]) {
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
        if occasionIsSupported, let target = occasion?.resolvedFormalityTarget, let formality = observed.formality {
            score -= Double(abs(formality - target)) * 0.65
        }
        if occasionIsSupported, let requirements = occasion?.requirements {
            if requirements.contains(.outerwear), role == .outerwear { score += 0.9 }
            if requirements.contains(.layering), role == .top && isExplicitMiddleLayer(observed) { score += 0.7 }
            if requirements.contains(.polishedFootwear), role == .shoes, let formality = observed.formality {
                score += Double(formality) * 0.25
            }
        }

        // Body profile contributes only when the overall profile has adequate confidence
        // and each ratio is finite/plausible. Missing values stay neutral.
        if let body, body.confidence.isFinite, (0...1).contains(body.confidence), body.confidence >= 0.55 {
            if role == .top, let ratio = body.torsoToLegs, ratio.isFinite, (0.55...1.8).contains(ratio) {
                let length = (observed.length ?? observed.coatLength ?? "").lowercased()
                if ratio >= 1.05 && containsAny([length], ["短", "cropped", "short"]) { score += 1.1 }
                if ratio <= 0.85 && containsAny([length], ["常规", "长", "regular", "long"]) { score += 0.8 }
            }
            if role == .bottom, let ratio = body.torsoToLegs, ratio.isFinite, (0.55...1.8).contains(ratio) {
                let rise = (observed.waistRise ?? "").lowercased()
                if ratio >= 1.05 && containsAny([rise], ["高", "high"]) { score += 1.1 }
                if ratio <= 0.85 && containsAny([rise], ["中", "低", "mid", "low"]) { score += 0.7 }
            }
            if role == .top, let ratio = body.shoulderToHip, ratio.isFinite, (0.65...1.45).contains(ratio) {
                let upper = searchableText(observed)
                if ratio >= 1.08 && containsAny([upper], ["柔软", "落肩", "垂坠", "soft", "drape"]) { score += 0.75 }
                if ratio <= 0.92 && containsAny([upper], ["挺括", "结构", "肩线", "structured", "crisp"]) { score += 0.55 }
            }
            if role == .bottom,
               let upperVolume = body.visualUpperBodyVolume,
               let lowerVolume = body.visualLowerBodyVolume,
               upperVolume.isFinite, lowerVolume.isFinite {
                let difference = upperVolume - lowerVolume
                if difference.isFinite && difference > 0.15 && containsAny([searchableText(observed)], ["阔腿", "a字", "宽松", "wide", "volume"]) { score += 0.65 }
                if difference.isFinite && difference < -0.15 && containsAny([searchableText(observed)], ["直筒", "修身", "straight", "slim"]) { score += 0.45 }
            }
            let emphasis = body.preferredEmphasis + body.avoidEmphasis
            if !emphasis.isEmpty && containsAny([searchableText(observed)], emphasis) { score += 0.35 }
        }

        // Long-term signals are soft search preferences. Growth is intentionally not read:
        // without independently grounded evidence it must not create a style/body inference.
        let itemText = searchableText(observed)
        let likedDirections = preferences.styleDNALikedDirections ?? []
        let keepSignals = (preferences.styleDNAKeep ?? []) + (preferences.styleDNASignatures ?? [])
        if containsAny([itemText], likedDirections) { score += 1.1 }
        if containsAny([itemText], keepSignals) { score += 0.65 }
        if containsAny(observed.styleCues, preferences.preferredStyleFamilies) { score += 0.7 }
        if let weight = preferences.styleFamilyWeights?
            .filter({ $0.id.caseInsensitiveCompare(observed.styleName ?? "") == .orderedSame && $0.weight.isFinite && $0.weight >= 0.2 })
            .map(\.weight).max() {
            score += min(1, max(0, weight))
        }
        if let weight = preferences.styleTrackFitWeights?.filter({ key, value in
            value.isFinite && value >= 0.2 && containsAny([itemText], [key])
        }).map(\.value).max() {
            score += min(0.8, max(0, weight))
        }
        if let weight = preferences.styleTrackColorWeights?.filter({ key, value in
            value.isFinite && value >= 0.2 && containsAny([observed.colorFamily ?? "", observed.colorTone ?? ""], [key])
        }).map(\.value).max() {
            score += min(0.5, max(0, weight))
        }
        return score
    }

    /// A local, read-only projection for exploration scoring. No source garment is mutated.
    private func confirmedExplorationFacts(_ source: StylingGarment) -> StylingGarment {
        var garment = source
        if !StylingAttributeConfirmation.isConfirmed("warmth", for: source) { garment.warmthLevel = nil }
        if !StylingAttributeConfirmation.isConfirmed("seasons", for: source) { garment.seasonTags = [] }
        if !StylingAttributeConfirmation.isConfirmed("formality", for: source) { garment.formality = nil }
        if !StylingAttributeConfirmation.isConfirmed("length", for: source) { garment.length = nil }
        if !StylingAttributeConfirmation.isConfirmed("coatLength", for: source) { garment.coatLength = nil }
        if !StylingAttributeConfirmation.isConfirmed("waistRise", for: source) { garment.waistRise = nil }
        if !StylingAttributeConfirmation.isConfirmed("fit", for: source) {
            garment.fit = nil
            garment.fitExtreme = nil
        }
        if !StylingAttributeConfirmation.isConfirmed("silhouette", for: source) { garment.silhouette = nil }
        if !StylingAttributeConfirmation.isConfirmed("fabric", for: source) { garment.fabric = nil }
        if !StylingAttributeConfirmation.isConfirmed("materialFeel", for: source) { garment.materialFeel = nil }
        if !StylingAttributeConfirmation.isConfirmed("structure", for: source) { garment.structure = nil }
        if !StylingAttributeConfirmation.isConfirmed("thickness", for: source) { garment.thickness = nil }
        if !StylingAttributeConfirmation.isConfirmed("styleName", for: source) { garment.styleName = nil }
        if !StylingAttributeConfirmation.isConfirmed("kind", for: source) { garment.garmentKind = nil }
        if !StylingAttributeConfirmation.isConfirmed("tags", for: source) { garment.legacyTags = [] }
        if !StylingAttributeConfirmation.isConfirmed("colorName", aliases: ["color"], for: source) { garment.colorFamily = nil }
        if !StylingAttributeConfirmation.isConfirmed("color", aliases: ["colorName"], for: source) { garment.colorTone = nil }
        if !StylingAttributeConfirmation.isConfirmed("occasions", for: source) { garment.occasionTags = [] }
        if !StylingAttributeConfirmation.isConfirmed("name", for: source) { garment.name = "" }

        // styleCues is a merged legacy projection: raw Item.style, styleName and kind.
        // Rebuild it source-by-source so an unresolved source cannot lend its cues.
        let styleConfirmed = StylingAttributeConfirmation.isConfirmed("style", for: source)
        let styleNameConfirmed = StylingAttributeConfirmation.isConfirmed("styleName", for: source)
        let kindConfirmed = StylingAttributeConfirmation.isConfirmed("kind", for: source)
        var cues = styleConfirmed ? source.styleCues : []
        if let styleName = source.styleName {
            if styleNameConfirmed { cues.append(styleName) }
            else { cues.removeAll { $0 == styleName } }
        }
        if let kind = source.garmentKind {
            if kindConfirmed { cues.append(kind) }
            else { cues.removeAll { $0 == kind } }
        }
        garment.styleCues = Array(Set(cues)).sorted()
        return garment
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
