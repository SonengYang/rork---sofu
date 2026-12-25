import Foundation

extension StylingGarment {
    // Keep the wardrobe name intact. Qualify collisions only inside this look.
    func explanationName(in items: [StylingGarment]) -> String {
        guard items.contains(where: { $0.id != id && $0.name == name }) else { return name }
        let label: String
        switch role {
        case .top:
            if items.contains(where: { $0.role == .top && $0.id != id }) {
                if legacyTags?.contains("中间层") == true { return name + "（中间层）" }
                if legacyTags?.contains("内搭") == true { return name + "（内搭）" }
            }
            label = "上装"
        case .bottom: label = "下装"
        case .onePiece: label = "连身装"
        case .outerwear: label = "外套"
        case .shoes: label = "鞋"
        case .bag: label = "包"
        case .accessory: label = "配饰"
        }
        return name + "（" + label + "）"
    }


    // Ranking and evaluation must agree when a legacy structure supplies the only evidence.
    var materialStructureGroup: String? {
        // Soft and draping fabrics belong to the existing broad harmony group.
        // Their personal preference tags remain distinct.
        switch materialFeel {
        case "crisp": return "structured"
        case "drape", "soft": return "fluid"
        default: break
        }
        switch recordedStructure {
        case "crisp": return "structured"
        case "soft": return "fluid"
        default: break
        }
        return nil
    }
}

/// A transparent, deterministic first-pass evaluator. Scores are decision support,
/// not claims of objective beauty. Unknown facts receive neutral treatment.
struct StylingRuleEvaluator: StylingCandidateEvaluating {
    var layersCoverCold: (@Sendable ([String]) -> Bool)?

    func evaluate(
        _ candidate: StylingCandidate,
        garments: [StylingGarment],
        preferences: StylingPreferenceProfile,
        body: BodyProportionProfile?,
        request: StylingRequest,
        weights: StylingWeights = StylingWeights()
    ) async throws -> StylingEvaluation {
        let byID = Dictionary(garments.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        return evaluate(candidate, byID: byID, preferences: preferences, body: body,
                        request: request, weights: weights)
    }

    func evaluate(
        _ candidate: StylingCandidate,
        byID: [String: StylingGarment],
        preferences: StylingPreferenceProfile,
        body: BodyProportionProfile?,
        request: StylingRequest,
        weights: StylingWeights
    ) -> StylingEvaluation {
        let items = candidate.garmentIDs.compactMap { byID[$0] }
        var selected = items
        if Set(items.map(\.name)).count < items.count {
            for i in items.indices { selected[i].name = items[i].explanationName(in: items) }
        }
        let findings = StylingHardConstraintChecker.inspect(
            candidate,
            byID: byID,
            preferences: preferences,
            request: request
        )

        let scores: [StylingDimensionScore] = [
            personalEvidence(candidate, garments: selected, preferences: preferences, currentFormStyle: request.currentFormStyle),
            score(.visualHarmony, visualHarmony(selected)),
            score(.materialHarmony, materialHarmony(selected)),
            score(.proportion, proportion(candidate, garments: selected, body: body)),
            score(.lifestyleFit, lifestyleFit(selected, context: request.lifestyle, layered: candidate.generationSource == "wardrobe_layered")),
            occasionFit(selected, occasion: request.lifestyle.occasion),
            score(.practicality, practicality(selected, context: request.lifestyle)),
            score(.wardrobeDiscovery, wardrobeDiscovery(candidate, garments: selected)),
            score(.simplicity, simplicity(selected)),
            score(.diversity, diversity(candidate, selected: selected, request: request))
        ]

        let values = weights.values
        let totalWeight = scores.reduce(0.0) { $0 + (values[$1.dimension] ?? 0) }
        let weighted = totalWeight > 0
            ? scores.reduce(0.0) { $0 + $1.score * (values[$1.dimension] ?? 0) } / totalWeight
            : scores.map(\.score).reduce(0, +) / Double(max(1, scores.count))

        var suggestions: [String] = []
        if findings.contains(where: { $0.code == "reinterpret_oversized_fit" }) {
            suggestions.append("检查宽松单品是否能通过自然垂坠、袖口整理或下装比例形成有意廓形。")
        }
        if findings.contains(where: { $0.severity == .soft }) {
            suggestions.append("检查天气、活动和舒适度问题；优先通过替换单品或增加合适层次解决。")
        }
        if selected.count > 5 {
            suggestions.append("尝试减少非必要单品，让整体更自然。")
        }

        let fieldConfidences = selected.flatMap { $0.fieldConfidence.values }
        let confidence = fieldConfidences.isEmpty
            ? 0.45
            : min(0.95, max(0.35, 0.35 + fieldConfidences.reduce(0, +) / Double(fieldConfidences.count) * 0.6))

        return StylingEvaluation(
            candidateID: candidate.id,
            findings: findings,
            dimensionScores: scores,
            weightedScore: findings.contains(where: { $0.severity == .hard }) ? 0 : weighted,
            confidence: confidence,
            revisionSuggestions: suggestions
        )
    }

    private func diversity(_ candidate: StylingCandidate, selected: [StylingGarment],
                           request: StylingRequest) -> (Double, String, Double) {
        if request.recentOutfitSignatures.contains(candidate.signature) {
            return (0, "与近期记录的整套单品完全相同，多样性分为 0，仍可推荐。", 0.9)
        }
        if !request.recentHistoryOmittedIDs.isEmpty, selected.count == candidate.garmentIDs.count {
            let main = selected.filter { $0.role != .accessory || !request.recentHistoryOmittedIDs.contains($0.id) }
            if !main.isEmpty, request.recentOutfitSignatures.contains(main.map(\.id).sorted().joined(separator: "|")) {
                return (0, "主件与近期记录相同，单独搭配的配饰不计入比较。多样性分为 0，仍可推荐。", 0.9)
            }
        }
        return (75, "与近期搭配记录没有完全重复。", 0.55)
    }

    private func score(_ dimension: StylingScoreDimension, _ result: (Double, String, Double)) -> StylingDimensionScore {
        StylingDimensionScore(
            dimension: dimension,
            score: result.0,
            confidence: result.2,
            explanation: result.1
        )
    }

    private func personalEvidence(
        _ candidate: StylingCandidate, garments: [StylingGarment], preferences: StylingPreferenceProfile, currentFormStyle: String?
    ) -> StylingDimensionScore {
        var basis = personalStyle(candidate, garments: garments, preferences: preferences, currentFormStyle: currentFormStyle)
        guard !preferences.likedColors.isEmpty || !preferences.preferredSilhouettes.isEmpty
                || preferences.preferredMaterials?.isEmpty == false,
              !preferences.dislikedStyleFamilies.map(styleLabelKey).contains(styleLabelKey(candidate.styleDirection))
        else { return basis }
        var evidence = [String]()
        for garment in garments where [.top, .bottom, .outerwear, .onePiece].contains(garment.role) {
            if basis.matchedColorGarmentID == nil,
               let name = garment.colorFamily?.trimmingCharacters(in: .whitespacesAndNewlines),
               !["", "未知", "不确定", "unknown"].contains(name.lowercased()),
               let tag = styleColorTag(name, isAccent: garment.isAccent),
               preferences.likedColors.contains(tag), !preferences.dislikedColors.contains(tag) {
                basis.matchedColorGarmentID = garment.id
                evidence.append("「\(garment.name)」的颜色（\(name)）与风格档案中的颜色偏好「\(tag)」相符。")
            }
            if basis.matchedFitGarmentID == nil,
               garment.fitObservation != .tooSmall, garment.fitObservation != .tooLarge,
               let tag = garment.recordedFitTag, preferences.preferredSilhouettes.contains(tag) {
                basis.matchedFitGarmentID = garment.id
                evidence.append("「\(garment.name)」记录的版型「\(tag)」与风格档案相符。")
            }
            if basis.matchedMaterialGarmentID == nil,
               let tag = recordedMaterialTag(garment.materialFeel),
               preferences.preferredMaterials?.contains(tag) == true {
                basis.matchedMaterialGarmentID = garment.id
                evidence.append("「\(garment.name)」记录的材质感「\(tag)」与风格档案相符。")
            }
        }
        // Color, cut and material share the existing single cue allowance, even across pieces.
        if !evidence.isEmpty {
            basis.score = min(100, basis.score + 5)
            if basis.matchedStyleGarmentID != nil { evidence.insert(basis.explanation, at: 0) }
            basis.explanation = evidence.joined()
        }
        return basis
    }

    private func personalStyle(
        _ candidate: StylingCandidate,
        garments: [StylingGarment],
        preferences: StylingPreferenceProfile, currentFormStyle: String?
    ) -> StylingDimensionScore {
        let form = currentFormStyle.map { styleLabelKey($0) }.flatMap { $0.isEmpty ? nil : $0 }
        let preferred = form.map { Set([$0]) } ?? Set(preferences.preferredStyleFamilies.map(styleLabelKey).filter { !$0.isEmpty })
        let disliked = preferences.dislikedStyleFamilies.map(styleLabelKey)
        let direction = styleLabelKey(candidate.styleDirection)
        if disliked.contains(direction) {
            return score(.personalStyle, (25, "该风格方向与用户明确表达的不喜欢偏好冲突。", 0.9))
        }
        guard !preferred.isEmpty else {
            return score(.personalStyle, (75, "没有足够的个人风格偏好信息，按中性分评估。", 0.35))
        }
        // The generator may propose the preference itself. Only a selected piece can corroborate it.
        var hasCue = false
        var partial: StylingDimensionScore?
        for garment in garments {
            for cue in garment.styleCues {
                let key = styleLabelKey(cue)
                guard !key.isEmpty else { continue }
                hasCue = true
                guard preferred.contains(key), !disliked.contains(key) else { continue }
                let label = cue.trimmingCharacters(in: .whitespacesAndNewlines)
                let reason = form != nil ? "「\(garment.name)」记录的风格「\(label)」与本次选择相符。" : "「\(garment.name)」记录的风格「\(label)」与个人偏好相符。"
                let aligned = key == direction
                var match = score(.personalStyle, (aligned ? 94 : 80, reason, aligned ? 0.9 : 0.65))
                match.matchedStyleGarmentID = garment.id
                if aligned { return match }
                if partial == nil { partial = match }
            }
        }
        if let partial { return partial }
        if form != nil { return score(.personalStyle, (75, "未找到与本次所选风格相符的单品记录，按中性分评估。", 0.35)) }
        if !hasCue { return score(.personalStyle, (75, "这套单品缺少风格记录，按中性分评估。", 0.35)) }
        return score(.personalStyle, (68, "这套单品的风格记录未匹配到个人偏好。", 0.55))
    }

    private func visualHarmony(_ garments: [StylingGarment]) -> (Double, String, Double) {
        let colors = garments.compactMap { garment -> (hue: Double, saturation: Double, name: String)? in
            guard let hex = garment.colorHex else { return nil }
            let raw = hex.trimmingCharacters(in: .whitespacesAndNewlines).replacingOccurrences(of: "#", with: "")
            guard raw.count == 6, let rgb = UInt32(raw, radix: 16) else { return nil }
            let r = Double((rgb >> 16) & 255) / 255
            let g = Double((rgb >> 8) & 255) / 255
            let b = Double(rgb & 255) / 255
            let high = max(r, max(g, b)), low = min(r, min(g, b))
            let delta = high - low
            guard delta > 0, high > 0 else { return (0, 0, garment.name) }
            let h: Double
            if high == r { h = (g - b) / delta }
            else if high == g { h = (b - r) / delta + 2 }
            else { h = (r - g) / delta + 4 }
            return ((h * 60 + 360).truncatingRemainder(dividingBy: 360), delta / high, garment.name)
        }
        guard colors.count >= 2 else { return (76, "颜色资料不足，保留中性评价。", 0.35) }
        let chromatic = colors.filter { $0.saturation >= 0.22 }
        var result = 84.0
        var notes: [String] = []
        if chromatic.count <= 1 {
            result += 5
            if let focus = chromatic.first {
                let base = colors.filter { $0.saturation < 0.22 }.map(\.name).joined(separator: "、")
                notes.append("「\(focus.name)」是主要色彩重点，\(base)的低饱和色作衬托。")
            } else {
                notes.append(colors.map(\.name).joined(separator: "、") + "都属于低饱和色，配色比较克制。")
            }
        }
        if chromatic.count >= 2 {
            var relationships: [Double] = []
            for i in chromatic.indices {
                for j in chromatic.indices where j > i {
                    let a = chromatic[i], b = chromatic[j]
                    let raw = abs(a.hue - b.hue)
                    let distance = min(raw, 360 - raw)
                    if distance <= 45 { relationships.append(5) }
                    else if distance >= 150 { relationships.append(2) }
                    else if a.saturation > 0.65 && b.saturation > 0.65 { relationships.append(-8) }
                    else { relationships.append(0) }
                }
            }
            result += relationships.reduce(0, +) / Double(max(1, relationships.count))
            let pieces = chromatic.map(\.name).joined(separator: "、")
            if relationships.contains(-8) { notes.append("\(pieces)中有高饱和色互相抢眼，配色有扣分。") }
            else if relationships.allSatisfy({ $0 == 5 }) { notes.append("\(pieces)色相接近，能形成同调呼应。") }
            else if relationships.contains(2) { notes.append("\(pieces)中有接近互补的颜色，视觉对比更明显。") }
            else { notes.append("\(pieces)色相有区分，没有强烈的高饱和冲突。") }
        }
        let accents = garments.filter(\.isAccent)
        if accents.count > 1 {
            result -= Double(accents.count - 1) * 3
            let names = accents.map(\.name).joined(separator: "、")
            notes.append("\(names)都标为亮色，多处亮色可能分散视觉重点，配色有扣分。")
        }
        return (clamp(result), notes.joined(separator: "；"), 0.55)
    }

    static let measuredHigherWaistReason = "根据你填写的比例，这套中有明确记录的高腰设计，能把视觉重心略往上提。"

    private func proportion(
        _ candidate: StylingCandidate,
        garments: [StylingGarment],
        body: BodyProportionProfile?
    ) -> (Double, String, Double) {
        if body?.measuredHigherWaistCue == true,
           garments.contains(where: { ($0.role == .bottom || $0.role == .onePiece) && $0.waistRise == "high" && $0.fitObservation != .tooSmall }) {
            // Bounded preference within the ratio dimension, never a filter or a size/fit judgment.
            return (78, Self.measuredHigherWaistReason, 0.60)
        }
        guard let body, body.confidence >= 0.35 else {
            return (72, "身体比例信息不足，采用中性评价，不推断用户身材短板。", 0.25)
        }
        var result = 78.0
        var notes: [String] = ["身体比例数据只作为轻度参考；在缺少统一比例策略标签时，不擅自推断身材问题。"]
        if garments.contains(where: { $0.canReinterpretOversizedFit }) {
            if candidate.transformations.contains(where: { $0.id.hasPrefix("reinterpret-oversized") }) {
                result += 5
                notes.append("偏大单品有可尝试的宽松造型处理方向")
            } else {
                notes.append("偏大单品仍需结合真实上身效果检查整体轮廓")
            }
        }
        return (clamp(result), notes.joined(separator: "；"), body.confidence)
    }

    // Every deduction below records the corresponding practical limitation.
    static let weatherBaseline = 88.0

    private func lifestyleFit(_ garments: [StylingGarment], context: StylingLifestyleContext, layered: Bool) -> (Double, String, Double) {
        var result = Self.weatherBaseline
        var notes: [String] = []
        if let temperature = context.weather.feelsLikeCelsius {
            for garment in garments {
                if let min = garment.minimumComfortTemperature, temperature < Double(min) {
                    if layered, garment.legacyTags?.contains("内搭") == true,
                       layersCoverCold?(garments.filter { $0.role != .accessory && $0.role != .bag }.map(\.id)) == true {
                        notes.append("\(garment.name)单穿可能偏薄，按记录叠穿后整套保暖量够用。")
                    } else {
                        result -= 9
                        notes.append("\(garment.name)可能偏薄")
                    }
                }
                if let max = garment.maximumComfortTemperature, temperature > Double(max) {
                    result -= 7
                    notes.append("\(garment.name)可能偏暖")
                }
            }
        }
        if context.weather.isRaining == true || (context.weather.precipitationProbability ?? 0) >= 60 {
            if let shoe = garments.first(where: { $0.role == .shoes && $0.wetShoePenalty != nil }),
               let penalty = shoe.wetShoePenalty, let fabric = shoe.fabric {
                result -= penalty
                notes.append("「\(shoe.name)」记录为\(fabric)，雨天请留意沾水，可备一双替换鞋")
            }
            if garments.contains(where: { $0.role == .bottom && isLightColor($0.colorFamily) }) {
                result -= 5
                notes.append("雨天浅色下装需要考虑泥水清洁")
            }
        }
        return (clamp(result), notes.isEmpty ? (context.weather.feelsLikeCelsius == nil ? "体感温度未知，无法核对冷暖。" : "已记录的温度范围未触发冷暖扣分。") : notes.joined(separator: "；"), context.weather.feelsLikeCelsius == nil ? 0.4 : 0.75)
    }

    static let unknownMaterialReason = "面料触感信息不足，不对未知材质作负面判断。"

    /// Material is a supporting styling signal, never a mandatory matching rule.
    /// Unknown or ambiguous fabric labels are ignored rather than guessed.
    private func materialHarmony(_ garments: [StylingGarment]) -> (Double, String, Double) {
        func profile(_ garment: StylingGarment) -> String? {
            if let group = garment.materialStructureGroup { return group }
            // Legacy labels can also occur in the editable fabric field.
            // Only accept standalone English descriptors, not substrings of
            // e.g. "unstructured" or "softshell". Ambiguous prose is neutral.
            for value in [garment.materialFeel, garment.fabric] {
                guard let raw = value?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased(),
                      !raw.isEmpty else { continue }
                switch raw {
                case "crisp", "structured": return "structured"
                case "soft", "drapey", "fluid": return "fluid"
                case "textured", "rough": return "textured"
                case "smooth", "sleek": return "smooth"
                default: break
                }
                guard !["不", "没", "无", "非", "未知", "可能", "疑似", "或", "?", "？"].contains(where: raw.contains)
                else { continue }
                let groups: [String] = [
                    (["挺括", "硬挺", "结构感"], "structured"),
                    (["柔软", "垂坠", "飘逸"], "fluid"),
                    (["粗糙", "肌理", "纹理"], "textured"),
                    (["光滑", "细腻"], "smooth")
                ].compactMap { words, group in words.contains(where: raw.contains) ? group : nil }
                if groups.count == 1 { return groups.first }
            }
            return nil
        }
        let profiles = garments.compactMap { garment -> (group: String, detail: String)? in
            guard let group = profile(garment) else { return nil }
            // Only label a specific feel when it actually drove this classification.
            let tag: String
            switch garment.materialFeel {
            case "crisp", "drape", "soft": tag = recordedMaterialTag(garment.materialFeel) ?? ""
            default:
                switch garment.recordedStructure {
                case "crisp": tag = "挺括"
                case "soft": tag = "软塌"
                default: tag = ""
                }
            }
            return (group, "「\(garment.name)」" + tag)
        }
        guard profiles.count >= 2 else { return (75, Self.unknownMaterialReason, 0.3) }
        let unique = Set(profiles.map(\.group))
        let pieces = profiles.map(\.detail).joined(separator: "、")
        if unique.count == 1 {
            return (82, "\(pieces)，面料触感方向一致。", 0.55)
        }
        if unique.count == 2 {
            return (86, "\(pieces)，面料触感形成对比。", 0.45)
        }
        return (78, "\(pieces)，面料触感变化较多。", 0.35)
    }

    private func occasionFit(_ garments: [StylingGarment], occasion: String) -> StylingDimensionScore {
        // Shoes and accessories complete the look but should not dominate the
        // formality estimate. The main clothing pieces carry most of the signal.
        let weighted = garments.compactMap { garment -> (Double, Double)? in
            guard let value = garment.formality else { return nil }
            let weight: Double
            switch garment.role {
            case .top, .bottom, .onePiece: weight = 1.0
            case .outerwear: weight = 0.8
            case .shoes: weight = 0.45
            case .bag: weight = 0.25
            case .accessory: weight = 0.15
            }
            return (Double(value), weight)
        }
        guard !weighted.isEmpty else { return score(.occasionFit, (72, "单品正式程度资料不足，保持中性评价。", 0.3)) }
        let totalWeight = weighted.reduce(0.0) { $0 + $1.1 }
        let average = weighted.reduce(0.0) { $0 + $1.0 * $1.1 } / totalWeight
        let target: Double
        switch occasion {
        case "通勤": target = 3.0
        case "见客户": target = 4.0 // OccasionBook.client
        case "商务正装", "面试", "婚礼": target = 4.5
        case "约会", "聚会": target = 2.8
        case "运动", "户外": target = 1.8
        default: target = 2.5
        }
        let distance = abs(average - target)
        var result = score(.occasionFit, (clamp(96 - distance * 15), "以主要衣物为主评估正式程度，鞋包配饰作为辅助参考。", 0.6))
        // Describe the most formal recorded clothing, never certify the entire look.
        if occasion == "见客户" {
            let clothing = garments.sorted { ($0.role == .top && $1.role != .top) }.filter {
                [.top, .bottom, .onePiece, .outerwear].contains($0.role) && $0.formality != nil
            }
            let rated = clothing.filter { $0.formalityMayBeDefault != true }
            if rated.isEmpty, let piece = clothing.first {
                result.occasionGarmentID = piece.id
                result.explanation = "见客户时，衣物正式度未确认，请核对着装要求。"
            } else if let piece = rated.max(by: { ($0.formality ?? 0) < ($1.formality ?? 0) }),
               let level = piece.formality {
                result.occasionGarmentID = piece.id
                result.explanation = Double(level) < target
                    ? "见客户时，「\(piece.name)」正式度 \(level)/5，偏日常，请核对着装要求。"
                    : "「\(piece.name)」正式度 \(level)/5，为见客户的搭配增加正式感。"
            }
        }
        return result
    }

    static let practicalityBaseline = 88.0
    static let draggingHemPenalty = 22.0

    private func practicality(_ garments: [StylingGarment], context: StylingLifestyleContext) -> (Double, String, Double) {
        var result = Self.practicalityBaseline
        var notes: [String] = []
        if context.commuteMode == .cycling || context.commuteMode == .motorcycle {
            if let long = garments.first(where: { ($0.role == .bottom || $0.role == .onePiece || $0.role == .outerwear) && $0.length == "floor" }) {
                result -= Self.draggingHemPenalty
                notes.append("「\(long.name)」记录为拖地长度，骑行时请留意衣摆或裤脚卷入车轮。")
            }
        }
        if context.commuteMode == .cycling,
           let heel = garments.first(where: { $0.role == .shoes && $0.cyclingHeelPenalty != nil }),
           let penalty = heel.cyclingHeelPenalty {
            result -= penalty
            notes.append("「\(heel.name)」骑行时踩踏可能不便，可换平底鞋。")
        }
        return (clamp(result), notes.isEmpty ? "没有发现明显的日常行动限制。" : notes.joined(separator: " "), 0.55)
    }

    private func wardrobeDiscovery(_ candidate: StylingCandidate, garments: [StylingGarment]) -> (Double, String, Double) {
        let oversizedCount = garments.filter { $0.canReinterpretOversizedFit }.count
        if oversizedCount > 0 && !candidate.transformations.isEmpty {
            return (91, "尝试让原本偏大的单品以新的风格关系重新进入日常衣橱。", 0.7)
        }
        return (70, "优先使用现有衣物；暂未识别到特别的闲置单品再发现机会。", 0.4)
    }

    private func simplicity(_ garments: [StylingGarment]) -> (Double, String, Double) {
        let accessoryCount = garments.filter { $0.role == .accessory }.count
        let count = garments.count
        var result = 90.0
        if count > 4 { result -= Double(count - 4) * 7 }
        if accessoryCount > 1 { result -= Double(accessoryCount - 1) * 8 }
        // Optional layers and finishing pieces cannot lift the existing
        // two-piece ceiling. Keep stronger clutter deductions without stacking.
        let baseCount = garments.filter { ![.outerwear, .bag, .accessory].contains($0.role) }.count
        if baseCount <= 2 { result = min(result, 87) }
        return (clamp(result), "不因增加配饰或叠穿而自动加分，优先保留必要元素。", 0.65)
    }

    private func isLightColor(_ value: String?) -> Bool {
        guard let value else { return false }
        let key = value.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return ["white", "cream", "ivory", "beige", "白", "米白", "奶油", "浅色"].contains(where: key.contains)
    }

    private func clamp(_ value: Double) -> Double { min(100, max(0, value)) }
}
