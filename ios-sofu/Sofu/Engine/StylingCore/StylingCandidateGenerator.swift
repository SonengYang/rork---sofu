import Foundation

/// Deterministic wardrobe search. It creates outfit possibilities; it does not decide
/// whether a look is beautiful. That decision belongs to the evaluator/ranker stages.
struct StylingCandidateGenerator: StylingCandidateGenerating {
    var maximumCandidates: Int = 900

    func generateWithFeedback(
        garments: [StylingGarment],
        preferences: StylingPreferenceProfile,
        body: BodyProportionProfile?,
        request: StylingRequest,
        principles: [StylePrinciple]
    ) async throws -> StylingSearchResult {
        guard maximumCandidates > 0 else { return StylingSearchResult(candidates: []) }
        let usable = garments.filter {
            $0.isOwned && $0.availability == .available && !$0.isMutedByUser &&
            !request.excludedGarmentIDs.contains($0.id) &&
            !preferences.explicitlyAvoidedGarmentIDs.contains($0.id)
        }

        // A locked/preferred item is a user instruction, not a ranking hint.
        // If it cannot be used today, return no candidates rather than silently ignoring it.
        let usableByID = Dictionary(usable.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        guard request.preferredGarmentIDs.allSatisfy({ usableByID[$0] != nil }) else { return StylingSearchResult(candidates: []) }
        let required = request.preferredGarmentIDs.compactMap { usableByID[$0] }
        let requiredOnePieces = required.filter { $0.role == .onePiece }
        let requiredTops = required.filter { $0.role == .top }
        let requiredBottoms = required.filter { $0.role == .bottom }
        let requiredExtras = required.filter { ![.onePiece, .top, .bottom].contains($0.role) }

        // A one-piece garment cannot be combined with a separately locked top/bottom
        // foundation in this first version. Do not invent an impossible outfit structure.
        guard requiredOnePieces.count <= 1, requiredTops.count <= 1, requiredBottoms.count <= 1 else { return StylingSearchResult(candidates: []) }
        guard requiredOnePieces.isEmpty || (requiredTops.isEmpty && requiredBottoms.isEmpty) else { return StylingSearchResult(candidates: []) }

        // Rotate deterministic search order per request so the same early wardrobe
        // records do not monopolize the candidate budget on every recommendation.
        let onePieces = ordered(requiredOnePieces.isEmpty
            ? usable.filter { $0.role == .onePiece }
            : requiredOnePieces, requestID: request.requestID)
        let tops = ordered(usable.filter { $0.role == .top }, requestID: request.requestID)
        let bottoms = ordered(usable.filter { $0.role == .bottom }, requestID: request.requestID)
        let orderedCoats = ordered(usable.filter { $0.role == .outerwear }, requestID: request.requestID)
        let outerwear = layerBudget(orderedCoats)
        let shoes = ordered(usable.filter { $0.role == .shoes }, requestID: request.requestID)
        let bags = ordered(usable.filter { $0.role == .bag }, requestID: request.requestID)
        let accessories = ordered(usable.filter { $0.role == .accessory }, requestID: request.requestID)

        let directions = styleDirections(garments: usable, preferences: preferences, principles: principles, expression: request.expression)
        guard !directions.isEmpty else { return StylingSearchResult(candidates: []) }

        var results: [StylingCandidate] = []
        var seen = Set<String>()

        // Interleave foundations and traverse separates diagonally, so neither
        // dresses nor the first top monopolize a bounded candidate budget.
        let pieces = requiredTops.isEmpty && requiredBottoms.isEmpty ? onePieces : []
        let topChoices = requiredTops.isEmpty ? tops : requiredTops
        let bottomChoices = requiredBottoms.isEmpty ? bottoms : requiredBottoms
        let pairCount = requiredOnePieces.isEmpty ? topChoices.count * bottomChoices.count : 0
        // Give each foundation a turn before spending the remaining budget on variants.
        // Only retain productive bases, bounded by maximumCandidates.
        guard !pieces.isEmpty || pairCount > 0 else {
            // A dress cannot complete a pinned separate. Diagnose only after
            // availability filtering, without relaxing the lock or any skip.
            if !requiredTops.isEmpty && bottomChoices.isEmpty {
                return StylingSearchResult(candidates: [], emptyReason: "已锁定上装，缺少可用下装。可以向衣橱添加下装，或解除本次锁定。")
            }
            if !requiredBottoms.isEmpty && topChoices.isEmpty {
                return StylingSearchResult(candidates: [], emptyReason: "已锁定下装，缺少可用上装。可以向衣橱添加上装，或解除本次锁定。")
            }
            return StylingSearchResult(candidates: [], emptyReason: "当前条件下凑不齐一套。请检查可用的上装和下装，或连身单品。")
        }
        // Separate, bounded diagonal traversal. Keep the ordinary single-top
        // path available even when a confirmed mid is worn on its own.
        var inner: [StylingGarment] = [], middle: [StylingGarment] = [], coats: [StylingGarment] = []
        if pairCount > 0, !shoes.isEmpty, let t = request.lifestyle.weather.feelsLikeCelsius, t <= 10,
           tops.contains(where: { $0.legacyTags?.contains("中间层") == true }) {
            let pinned = requiredExtras.filter { $0.role == .outerwear }
            coats = layerBudget((pinned.isEmpty ? orderedCoats : pinned).filter {
                $0.legacyTags?.contains("外层") == true && $0.fitObservation != .tooSmall &&
                ($0.recordedFitTag == "微宽松" || $0.recordedFitTag == "Oversize") &&
                ($0.warmthLevel ?? 0) >= 4 &&
                $0.minimumComfortTemperature.map { Double($0) <= t } == true &&
                $0.maximumComfortTemperature.map { Double($0) >= t } == true
            })
            if !coats.isEmpty {
                let lock = requiredTops.first
                let lockedMid = lock?.legacyTags?.contains("中间层") == true
                inner = tops.filter {
                    (lock == nil || lockedMid || lock?.id == $0.id) &&
                    $0.legacyTags?.contains("内搭") == true && ($0.warmthLevel ?? 5) <= 2 &&
                    $0.fitObservation != .tooSmall && $0.recordedFitTag != "Oversize"
                }
                middle = tops.filter {
                    (!lockedMid || lock?.id == $0.id) && $0.legacyTags?.contains("中间层") == true &&
                    ($0.warmthLevel ?? 5) <= 3 && $0.fitObservation != .tooSmall &&
                    !["紧身", "修身", "Oversize"].contains($0.recordedFitTag ?? "")
                }
            }
        }
        let layeredCount = min(maximumCandidates, inner.count * middle.count * bottomChoices.count)
        var layeredIndex = 0
        var encounteredSkip = false
        var pending: [(base: [StylingGarment], offset: Int)] = []
        func expand(_ base: [StylingGarment], offset: Int, limit: Int) {
            appendVariants(
                base: base, offset: offset, limit: limit, outerwear: base.count == 3 ? coats : outerwear, shoes: shoes, bags: bags,
                accessories: accessories, requiredExtras: requiredExtras,
                directions: directions, principles: principles,
                request: request, into: &results, seen: &seen, encounteredSkip: &encounteredSkip
            )
        }
        // If the entire first-pass budget repeats skipped clothing, hold just
        // the last slot open. Keep its first variant in case no new body exists.
        var fallback: StylingCandidate?
        lazy var identity = StylingClothingIdentity(rolesByID:
            Dictionary(grouping: garments, by: \.id).compactMapValues {
                $0.count == 1 ? $0.first?.role : nil
            })
        lazy var skipped = identity.skipped(in: request)
        func repeats(_ candidate: StylingCandidate) -> Bool {
            guard let body = identity.clothing(candidate.garmentIDs) else { return false }
            return skipped.contains(body)
        }
        var pieceIndex = 0
        // Only front-load representatives when the regular pass cannot fit.
        // Keep the original diagonal index for each promoted pair so every
        // other ID combination remains reachable, even after exact skips.
        let stressed = pairCount > 0 && pairCount + pieces.count > maximumCandidates
        let topReps = stressed ? representatives(topChoices) : []
        let bottomReps = stressed ? representatives(bottomChoices) : []
        let repCount = topReps.count * bottomReps.count
        var promoted = Set<Int>()
        var pairIndex = 0
        var emitted = 0
        while pieceIndex < pieces.count || emitted < pairCount || layeredIndex < layeredCount {
            var bases: [[StylingGarment]] = []
            if pieceIndex < pieces.count {
                bases.append([pieces[pieceIndex]])
                pieceIndex += 1
            }
            if emitted < pairCount {
                let topIndex: Int, bottomIndex: Int
                if emitted < repCount && emitted < maximumCandidates && repCount < pairCount {
                    let row = emitted % topReps.count
                    topIndex = topReps[row]
                    bottomIndex = bottomReps[(emitted / topReps.count + row) % bottomReps.count]
                    let shift = (bottomIndex + bottomChoices.count - topIndex % bottomChoices.count) % bottomChoices.count
                    promoted.insert(shift * topChoices.count + topIndex)
                } else {
                    while promoted.contains(pairIndex) { pairIndex += 1 }
                    topIndex = pairIndex % topChoices.count
                    bottomIndex = (pairIndex / topChoices.count + topIndex) % bottomChoices.count
                    pairIndex += 1
                }
                emitted += 1
                bases.append([topChoices[topIndex], bottomChoices[bottomIndex]])
            }
            if layeredIndex < layeredCount {
                let i = layeredIndex % inner.count
                let row = layeredIndex / inner.count
                let j = (row + i) % middle.count
                let k = (row / middle.count + layeredIndex % (inner.count * middle.count)) % bottomChoices.count
                bases.append([inner[i], middle[j], bottomChoices[k]])
                layeredIndex += 1
            }
            for base in bases {
                // Once a reserve exists, bags and shoes cannot change a known
                // skipped foundation. Outerwear can, so still search those cases.
                if fallback != nil, outerwear.isEmpty,
                   let body = identity.clothing(base.map(\.id)), skipped.contains(body) { continue }
                let offset = results.count
                expand(base, offset: offset, limit: 1)
                guard results.count > offset else { continue }
                if results.count < maximumCandidates {
                    pending.append((base, offset))
                    continue
                }
                guard !request.excludedOutfitSignatures.isEmpty,
                      fallback == nil ? results.allSatisfy(repeats) : repeats(results[offset])
                else { return StylingSearchResult(candidates: results, reserve: fallback) }
                let variant = results.removeLast()
                if fallback == nil { fallback = variant }
            }
        }

        if let fallback { return StylingSearchResult(candidates: results + [fallback]) }
        for entry in pending {
            // The first pass already emitted one of the twelve variants per base.
            expand(entry.base, offset: entry.offset, limit: 11)
            if results.count >= maximumCandidates { break }
        }
        if results.isEmpty && encounteredSkip {
            return StylingSearchResult(candidates: [], emptyReason: "这次找到的组合当天已跳过。可以换一件单品再试。")
        }
        return StylingSearchResult(candidates: results)
    }

    private func appendVariants(
        base: [StylingGarment],
        offset: Int,
        limit: Int,
        outerwear: [StylingGarment],
        shoes: [StylingGarment],
        bags: [StylingGarment],
        accessories: [StylingGarment],
        requiredExtras: [StylingGarment],
        directions: [String],
        principles: [StylePrinciple],
        request: StylingRequest,
        into results: inout [StylingCandidate],
        seen: inout Set<String>,
        encounteredSkip: inout Bool
    ) {
        let startingCount = results.count
        guard results.count < maximumCandidates else { return }
        func options(for role: StylingGarmentRole, from pool: [StylingGarment], limit: Int) -> [StylingGarment?] {
            let locked = requiredExtras.filter { $0.role == role }
            if !locked.isEmpty { return locked.map(Optional.some) }
            let available = Array(pool.prefix(limit)).map(Optional.some)
            // Daily outfits include available footwear. Partial styling requires an explicit request mode.
            if role == .shoes { return available.isEmpty ? [nil] : available }
            return [nil] + available
        }
        let layered = base.count == 3
        let outerOptions = layered ? outerwear.map(Optional.some) : options(for: .outerwear, from: outerwear, limit: outerwear.count)
        let shoeOptions = options(for: .shoes, from: shoes, limit: 30)
        // Bags and accessories are deliberately optional. The generator does not
        // assume that more styling elements make an outfit better.
        let bagOptions = options(for: .bag, from: bags, limit: 8)
        let accessoryOptions = options(for: .accessory, from: accessories, limit: 8)

        // Mixed-radix traversal. Rotate each slot by the lower digits so early
        // variants change multiple slots, while every combination remains reachable.
        let count = shoeOptions.count * outerOptions.count * bagOptions.count * accessoryOptions.count
        let styleCount = min(3, directions.count)
        for pass in 0..<styleCount {
            for index in 0..<count {
                var stride = 1
                func pick(_ choices: [StylingGarment?]) -> StylingGarment? {
                    let digit = (index / stride) % choices.count
                    let rotation = (index % stride) + offset
                    stride *= choices.count
                    return choices[(digit + rotation) % choices.count]
                }
                let shoe = pick(shoeOptions)
                let outer = pick(outerOptions)
                let bag = pick(bagOptions)
                let accessory = pick(accessoryOptions)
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
                if request.excludedOutfitSignatures.contains(signature) {
                    encounteredSkip = true
                    continue
                }
                let transformations = selected.compactMap { garment -> StylingTransformation? in
                    guard garment.canReinterpretOversizedFit else { return nil }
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


                // Try different garment sets before revisiting one under another style.
                let styleDirection = directions[(offset + index + pass) % styleCount]
                let principleIDs = principles
                    .filter { styleLabelKey($0.family) == styleLabelKey(styleDirection) }
                    .map(\.id)
                let candidateSignature = signature + "::" + styleLabelKey(styleDirection)
                guard seen.insert(candidateSignature).inserted else { continue }
                let candidate = StylingCandidate(
                    id: Self.stableID(candidateSignature),
                    garmentIDs: ids,
                    styleDirection: styleDirection,
                    expression: request.expression,
                    transformations: transformations,
                    principleIDs: principleIDs,
                    explanation: layered ? "由内到外：\(base[0].explanationName(in: selected)) → \(base[1].explanationName(in: selected)) → \(outer?.explanationName(in: selected) ?? "")。" : transformations.isEmpty
                        ? "以现有衣物建立自然、适合当前生活情境的搭配。"
                        : "尝试把原本偏大的单品转化为有意的宽松轮廓，同时保持日常可穿性。",
                    generationSource: layered ? "wardrobe_layered" : "wardrobe_search"
                )
                results.append(candidate)
                if results.count >= maximumCandidates || results.count - startingCount >= limit { return }
            }
        }
    }

    private func styleDirections(
        garments: [StylingGarment],
        preferences: StylingPreferenceProfile,
        principles: [StylePrinciple],
        expression: StyleExpression
    ) -> [String] {
        let disliked = Set(preferences.dislikedStyleFamilies.map(styleLabelKey))
        // Blank metadata must not suppress the next source of directions.
        func allowed(_ label: String) -> Bool {
            let key = styleLabelKey(label)
            return !key.isEmpty && !disliked.contains(key)
        }
        var values = preferences.preferredStyleFamilies.filter(allowed)
        let allowedPrinciples = principles.filter { principle in
            guard allowed(principle.family) else { return false }
            switch expression {
            case .understated: return principle.expression == .understated
            case .distinctive: return principle.expression != .experimental
            case .experimental: return true
            }
        }
        values.append(contentsOf: allowedPrinciples.map(\.family))
        if values.isEmpty {
            values = garments.flatMap(\.styleCues).filter(allowed)
        }
        if values.isEmpty {
            // Do not silently fall back to a style the user explicitly dislikes.
            values = disliked.contains(styleLabelKey("自然日常")) ? [] : ["自然日常"]
        }
        var seen = Set<String>()
        return values
            .filter { seen.insert(styleLabelKey($0)).inserted }
            .prefix(6)
            .map { $0 }
    }

    // Compare only copies. The recorded cut already resolves legacy and editor
    // encodings, so the coarser raw fit must not reserve another search slot.
    private func budgetKey(_ item: StylingGarment) -> StylingGarment {
        var key = item
        key.id = ""
        key.name = ""
        // Recognition and manual review may list the same tags in different orders.
        key.seasonTags.sort()
        key.occasionTags.sort()
        if key.recordedFitTag != nil { key.fit = nil }
        return key
    }

    private func representatives(_ choices: [StylingGarment]) -> [Int] {
        var seen = Set<StylingGarment>()
        return choices.indices.filter { i in
            let key = choices[i]
            // Sparse records keep their own turn. Names alone prove nothing.
            let facts = [key.silhouette, key.fit, key.length, key.materialFeel, key.fabric, key.colorFamily]
            guard facts.contains(where: { value in
                guard let value else { return false }
                return !["", "unknown", "none", "未知", "不确定"].contains(
                    value.trimmingCharacters(in: .whitespacesAndNewlines).lowercased())
            }) else { return true }
            return seen.insert(budgetKey(key)).inserted
        }
    }

    // Apply the existing six-layer cap once per request, before expanding bases.
    // Only displace exact projected duplicates. Preserve thermal, fit and other
    // evidence, and keep original IDs for locks, exclusions and scoring.
    private func layerBudget(_ ordered: [StylingGarment]) -> [StylingGarment] {
        let limit = 6
        guard ordered.count > limit else { return ordered }
        var layers = Array(ordered.prefix(limit))
        var evidence = Set<StylingGarment>()
        var spare: [Int] = []
        for (index, item) in ordered.enumerated() {
            if !evidence.insert(budgetKey(item)).inserted {
                if index < limit { spare.append(index) }
            } else if index >= limit, let slot = spare.popLast() {
                layers[slot] = item
            }
            if evidence.count == limit { break }
        }
        return layers
    }

    private func ordered(_ garments: [StylingGarment], requestID: String) -> [StylingGarment] {
        guard garments.count > 1 else { return garments }
        // Compute the same lexical key once per item, not twice per comparison.
        let keys = garments.map { Self.stableID("\(requestID)|\($0.id)") }
        return garments.indices.sorted { keys[$0] < keys[$1] }.map { garments[$0] }
    }


    static func stableID(_ value: String) -> String {
        // Stable FNV-1a identifier; avoids random IDs changing between repeated requests.
        var hash: UInt64 = 14695981039346656037
        for byte in value.utf8 {
            hash ^= UInt64(byte)
            hash &*= 1099511628211
        }
        return String(hash, radix: 16)
    }
}
