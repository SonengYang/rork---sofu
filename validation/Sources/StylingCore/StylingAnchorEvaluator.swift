import Foundation

/// Converts only explicit, structured anchor design parameters into score evidence.
/// Free-form tips are retained for explanation but never classified by incidental keywords.
enum StylingAnchorEvaluator {
    private static func matchingFamilyWeight(for key: String, in weights: [FamilyWeight]) -> FamilyWeight? {
        let matches = weights.enumerated().filter { _, weight in
            normalized(weight.id) == key && weight.weight.isFinite && weight.weight >= 0.2
        }
        return matches.max { lhs, rhs in
            if lhs.element.weight != rhs.element.weight {
                return lhs.element.weight < rhs.element.weight
            }
            let lhsKey = normalized(lhs.element.id)
            let rhsKey = normalized(rhs.element.id)
            if lhsKey != rhsKey {
                return lhsKey > rhsKey
            }
            return lhs.offset > rhs.offset
        }?.element
    }

    static func anchorBonus(for principle: StylePrinciple, preferences: StylingPreferenceProfile) -> Double {
        guard let profile = principle.designProfile,
              let styleID = profile.styleID,
              let weights = preferences.styleFamilyWeights,
              let matched = matchingFamilyWeight(for: normalized(styleID), in: weights)
        else { return 0 }

        return 1.2 * min(1, max(0, matched.weight))
    }

    static func evidence(
        for principles: [StylePrinciple],
        candidate: StylingCandidate,
        garments: [StylingGarment],
        preferences: StylingPreferenceProfile
    ) -> [StylingAnchorEvidence] {
        let observedGarments = garments.map(confirmedAnchorFacts)
        var result: [StylingAnchorEvidence] = []
        for principle in principles {
            guard let profile = principle.designProfile else { continue }

            if let styleID = profile.styleID,
               let matched = matchingFamilyWeight(
                    for: normalized(styleID),
                    in: preferences.styleFamilyWeights ?? []
               ) {
                let bonus = 1.2 * min(1, max(0, matched.weight))
                result.append(StylingAnchorEvidence(
                    anchorID: principle.id,
                    dimension: .personalStyle,
                    parameterKey: "styleFamilyWeights",
                    expectedValue: styleID,
                    observedValues: ["\(styleID):\(matched.weight)"],
                    score: 75 + bonus,
                    confidence: 0.8,
                    explanation: "锚点 \(principle.id) 的 styleId=\(styleID) 与个人风格权重精确匹配，按原 anchorBonus 规则增加 +\(String(format: "%.2f", bonus)) 分。"
                ))
            } else if let styleID = profile.styleID {
                let cues = observedGarments.flatMap { $0.styleCues + ($0.legacyTags ?? []) }.map(normalized)
                if cues.contains(normalized(styleID)) || normalized(candidate.styleDirection) == normalized(styleID) {
                    result.append(StylingAnchorEvidence(
                        anchorID: principle.id,
                        dimension: .personalStyle,
                        parameterKey: "styleId",
                        expectedValue: styleID,
                        observedValues: [candidate.styleDirection] + cues.filter { $0 == normalized(styleID) },
                        score: 82,
                        confidence: 0.65,
                        explanation: "候选风格方向或衣物风格事实与锚点 styleId 精确匹配；未使用未匹配的关键词推断。"
                    ))
                }
            }

            if let strategy = profile.colorStrategy,
               let assessment = colorAssessment(strategy: strategy, garments: observedGarments) {
                result.append(evidence(principle, .visualHarmony, "colorStrategy", strategy, assessment))
            }
            if !profile.palette.isEmpty,
               let assessment = paletteAssessment(profile.palette, garments: observedGarments) {
                result.append(evidence(principle, .visualHarmony, "palette", profile.palette.joined(separator: "、"), assessment))
            }
            if let tendency = profile.materialTendency,
               let assessment = materialAssessment(tendency: tendency, garments: observedGarments) {
                result.append(evidence(principle, .materialHarmony, "materialTendency", tendency, assessment))
            }
            if let fitType = profile.fitType,
               let assessment = fitAssessment(fitType: fitType, garments: observedGarments) {
                result.append(evidence(principle, .proportion, "fitType", fitType, assessment))
            }
            if let level = profile.formalityLevel,
               let assessment = formalityAssessment(level: level, garments: observedGarments) {
                result.append(evidence(principle, .occasionFit, "formalityLevel", String(level), assessment))
            }
            if let density = profile.density,
               let assessment = densityAssessment(density: density, garments: garments) {
                result.append(evidence(principle, .simplicity, "density", density, assessment))
            }
        }
        return result
    }

    private static func confirmedAnchorFacts(_ source: StylingGarment) -> StylingGarment {
        var g = source
        if !StylingAttributeConfirmation.isConfirmed("style", for: source) { g.styleCues = [] }
        if !StylingAttributeConfirmation.isConfirmed("tags", for: source) { g.legacyTags = [] }
        if !StylingAttributeConfirmation.isConfirmed("color", aliases: ["colorName"], for: source) {
            g.colorHex = nil; g.colorFamily = nil; g.colorTone = nil
        }
        if !StylingAttributeConfirmation.isConfirmed("materialFeel", for: source) { g.materialFeel = nil }
        if !StylingAttributeConfirmation.isConfirmed("fabric", for: source) { g.fabric = nil }
        if !StylingAttributeConfirmation.isConfirmed("structure", for: source) { g.structure = nil }
        if !StylingAttributeConfirmation.isConfirmed("sheen", for: source) { g.sheen = nil }
        if !StylingAttributeConfirmation.isConfirmed("knit", for: source) { g.knit = nil }
        if !StylingAttributeConfirmation.isConfirmed("thickness", for: source) { g.thickness = nil }
        if !StylingAttributeConfirmation.isConfirmed("fit", for: source) { g.fit = nil }
        if !StylingAttributeConfirmation.isConfirmed("silhouette", for: source) { g.silhouette = nil }
        if !StylingAttributeConfirmation.isConfirmed("waistRise", for: source) { g.waistRise = nil }
        if !StylingAttributeConfirmation.isConfirmed("legLength", for: source) { g.legLength = nil }
        if !StylingAttributeConfirmation.isConfirmed("length", for: source) { g.length = nil }
        if !StylingAttributeConfirmation.isConfirmed("formality", for: source) { g.formality = nil }
        return g
    }

    private static func evidence(
        _ principle: StylePrinciple,
        _ dimension: StylingScoreDimension,
        _ key: String,
        _ expected: String,
        _ assessment: (Double, Double, String, [String])
    ) -> StylingAnchorEvidence {
        StylingAnchorEvidence(
            anchorID: principle.id,
            dimension: dimension,
            parameterKey: key,
            expectedValue: expected,
            observedValues: assessment.3,
            score: assessment.0,
            confidence: assessment.1,
            explanation: "锚点 \(principle.id) 的 \(key)=\(expected)：\(assessment.2)"
        )
    }

    private static func colorAssessment(
        strategy: String,
        garments: [StylingGarment]
    ) -> (Double, Double, String, [String])? {
        if strategy == "earth_tone" {
            let readableColors = garments.compactMap { garment -> (String, String)? in
                guard let family = garment.colorFamily else { return nil }
                let value = family.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !value.isEmpty else { return nil }
                return (garment.id, value)
            }.sorted { $0.0 < $1.0 }
            guard !readableColors.isEmpty else { return nil }
            let earth = readableColors.filter { _, family in
                ["棕", "驼", "卡其", "米", "咖", "橄榄", "军绿", "砖红", "焦糖"]
                    .contains(where: family.contains)
            }.count
            let score = earth >= max(1, readableColors.count / 2) ? 92.0 : 48.0
            return (
                score,
                0.78,
                "根据已确认且非空的 colorFamily 计算大地色覆盖率；缺失或未确认颜色不计入分母。",
                readableColors.map { "\($0.0):\($0.1)" }
            )
        }

        let colors = garments.compactMap { garment -> (String, Double, Double)? in
            guard let hex = garment.colorHex, let hsv = hsv(hex) else { return nil }
            return (garment.id, hsv.hue, hsv.saturation)
        }.sorted { $0.0 < $1.0 }
        guard colors.count >= 2 else { return nil }
        let distances = colors.indices.flatMap { i in
            colors.indices.filter { $0 > i }.map { j in
                let raw = abs(colors[i].1 - colors[j].1)
                return min(raw, 360 - raw)
            }
        }
        guard !distances.isEmpty else { return nil }
        let meanHue = distances.reduce(0, +) / Double(distances.count)
        let meanSaturation = colors.map { $0.2 }.reduce(0, +) / Double(colors.count)
        let score: Double
        switch strategy {
        case "analogous": score = meanHue <= 65 ? 94 : (meanHue <= 95 ? 72 : 42)
        case "monochrome": score = meanHue <= 32 ? 96 : (meanHue <= 55 ? 70 : 38)
        case "contrast", "high_contrast": score = meanHue >= 90 ? 92 : (meanHue >= 55 ? 70 : 42)
        case "low_saturation": score = meanSaturation <= 0.48 ? 94 : (meanSaturation <= 0.65 ? 70 : 40)
        case "low_contrast": score = meanHue <= 65 ? 92 : (meanHue <= 90 ? 68 : 42)
        case "pastel": score = meanSaturation <= 0.38 ? 92 : (meanSaturation <= 0.55 ? 68 : 40)
        default: return nil
        }
        return (score, 0.78, "根据已记录的色相距离与饱和度计算；未读取到的颜色不参与。", colors.map { "\($0.0):hue=\(Int($0.1.rounded())),sat=\(String(format: "%.2f", $0.2))" })
    }

    private static func paletteAssessment(
        _ palette: [String],
        garments: [StylingGarment]
    ) -> (Double, Double, String, [String])? {
        let actual = garments.compactMap { garment -> (String, String)? in
            guard let family = garment.colorFamily else { return nil }
            let trimmedFamily = family.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmedFamily.isEmpty else { return nil }
            return (garment.id, normalized(trimmedFamily))
        }
        guard !actual.isEmpty else { return nil }
        let expected = Set(palette.map(normalized))
        let matched = actual.filter { expected.contains($0.1) }
        let coverage = Double(matched.count) / Double(actual.count)
        return (coverage >= 0.6 ? 96 : (coverage >= 0.3 ? 78 : 48), 0.72,
            "以衣橱已确认的 colorFamily 与锚点 palette 精确匹配，覆盖率 \(Int((coverage * 100).rounded()))%。",
            actual.map { "\($0.0):\($0.1)" })
    }

    private static func materialAssessment(
        tendency: String,
        garments: [StylingGarment]
    ) -> (Double, Double, String, [String])? {
        let observed = garments.compactMap { garment -> (String, String)? in
            let fields = [
                ("materialFeel", garment.materialFeel), ("fabric", garment.fabric),
                ("structure", garment.structure), ("sheen", garment.sheen),
                ("knit", garment.knit), ("thickness", garment.thickness)
            ].compactMap { key, value -> String? in
                guard let value, !value.isEmpty else { return nil }
                return "\(key)=\(normalized(value))"
            }
            return fields.isEmpty ? nil : (garment.id, fields.joined(separator: ","))
        }
        guard !observed.isEmpty else { return nil }
        let values = garments.flatMap { garment in
            [garment.materialFeel, garment.fabric, garment.structure, garment.sheen, garment.knit, garment.thickness]
                .compactMap { $0 }.map(normalized)
        }
        guard !values.isEmpty else { return nil }
        let expected: [String]
        switch tendency {
        case "structured", "crisp": expected = ["crisp", "structured", "挺括", "硬挺"]
        case "drapey": expected = ["drape", "drapey", "垂坠", "fluid"]
        case "soft": expected = ["soft", "柔软", "软糯"]
        case "matte": expected = ["matte", "哑光"]
        case "suede": expected = ["suede", "麂皮", "翻毛"]
        case "natural": expected = ["棉", "麻", "亚麻", "羊毛", "真丝", "羊绒", "cotton", "linen", "wool", "silk", "cashmere"]
        case "breathable": expected = ["breathable", "透气", "棉", "麻", "亚麻", "linen", "cotton"]
        case "stretch": expected = ["stretch", "弹力", "氨纶", "elastane", "spandex"]
        case "chunky", "thick": expected = ["chunky", "粗针织", "厚实", "thick"]
        case "textured", "rugged": expected = ["textured", "肌理", "纹理", "rugged", "粗犷"]
        case "fuzzy": expected = ["fuzzy", "绒感", "毛绒"]
        case "technical": expected = ["technical", "机能", "防水", "防风"]
        case "washed": expected = ["washed", "水洗"]
        default: return nil
        }
        let matched = values.filter { value in expected.contains { value == normalized($0) } }
        guard !matched.isEmpty else { return nil }
        let coverage = Double(matched.count) / Double(values.count)
        return (coverage >= 0.5 ? 92 : 72, 0.7,
            "根据已记录的面料/触感/结构字段与结构化材质倾向精确匹配；未知材质不作推断。",
            observed.map { "\($0.0):\($0.1)" })
    }

    private static func fitAssessment(
        fitType: String,
        garments: [StylingGarment]
    ) -> (Double, Double, String, [String])? {
        let recipe = fitType.split(separator: ",", maxSplits: 1).first.map(String.init) ?? fitType
        let tokens = recipe.split(separator: "+").map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
        var checks: [(Bool, String, String)] = []
        for token in tokens {
            if token.hasPrefix("上"), let top = garments.first(where: { $0.role == .top }) {
                guard let fit = top.fit else { continue }
                let expected = String(token.dropFirst())
                let matched: Bool
                switch expected {
                case "修身", "贴身": matched = ["slim", "tight"].contains(normalized(fit))
                case "合身": matched = ["regular", "comfortable", "合身"].contains(normalized(fit))
                case "宽松": matched = ["loose", "oversized", "宽松"].contains(normalized(fit))
                case "微宽松": matched = ["loose", "regular", "微宽松"].contains(normalized(fit))
                default: continue
                }
                checks.append((matched, "top.fit", "\(top.id):\(fit)"))
            } else if token.hasPrefix("下"), let bottom = garments.first(where: { $0.role == .bottom }) {
                let expected = String(token.dropFirst())
                let observed: String?
                let matched: Bool
                switch expected {
                case "直筒":
                    observed = bottom.silhouette
                    guard let value = observed else { continue }
                    matched = normalized(value) == "straight"
                case "阔腿":
                    observed = bottom.silhouette ?? bottom.fit
                    guard let value = observed else { continue }
                    matched = normalized(value) == "wide" || normalized(value) == "loose"
                case "A字":
                    observed = bottom.silhouette
                    guard let value = observed else { continue }
                    matched = normalized(value) == "a" || normalized(value) == "a-line"
                case "高腰":
                    observed = bottom.waistRise
                    guard let value = observed else { continue }
                    matched = normalized(value) == "high"
                case "九分":
                    observed = bottom.legLength ?? bottom.length
                    guard let value = observed else { continue }
                    matched = ["cropped", "ankle", "九分"].contains(normalized(value))
                case "微喇":
                    observed = bottom.silhouette
                    guard let value = observed else { continue }
                    matched = ["flare", "微喇"].contains(normalized(value))
                case "锥形":
                    observed = bottom.silhouette
                    guard let value = observed else { continue }
                    matched = ["tapered", "锥形"].contains(normalized(value))
                default: continue
                }
                checks.append((matched, "bottom.\(expected)", "\(bottom.id):\(observed ?? "")"))
            }
        }
        guard !checks.isEmpty else { return nil }
        let score = Double(checks.filter { $0.0 }.count) / Double(checks.count) >= 0.5 ? 92.0 : 48.0
        return (score, 0.68, "只比较 fitType 中可解析的上/下装结构与衣物已记录版型；缺失字段跳过。",
            checks.map { "\($0.1)=\($0.2)" })
    }

    private static func formalityAssessment(
        level: Int,
        garments: [StylingGarment]
    ) -> (Double, Double, String, [String])? {
        let values = garments.compactMap { garment -> (String, Double)? in
            guard let formality = garment.formality else { return nil }
            return (garment.id, Double(formality))
        }.sorted { $0.0 < $1.0 }
        guard !values.isEmpty else { return nil }
        let average = values.map { $0.1 }.reduce(0, +) / Double(values.count)
        let distance = abs(average - Double(level))
        return (max(0, 100 - distance * 16), 0.65,
            "锚点正式度等级与衣橱已记录正式度的差值为 \(String(format: "%.2f", distance))。",
            values.map { "\($0.0):\(Int($0.1))" })
    }

    private static func densityAssessment(
        density: String,
        garments: [StylingGarment]
    ) -> (Double, Double, String, [String])? {
        let main = garments.filter { ![.shoes, .bag, .accessory].contains($0.role) }
        guard main.count >= 2 else { return nil }
        let hasLayer = main.contains { $0.role == .outerwear } && main.contains { $0.role == .top || $0.role == .onePiece }
        let score: Double
        switch density {
        case "minimal": score = main.count <= 3 ? 92 : 58
        case "moderate": score = (3...4).contains(main.count) ? 90 : 68
        case "layered":
            guard main.count >= 3 || hasLayer else { return nil }
            score = hasLayer ? 92 : 78
        default: return nil
        }
        return (score, 0.6, "根据候选中的主要衣物层数判断密度；鞋包配饰不计入主衣物层数。",
            main.map { "\($0.id):\($0.role.rawValue)" })
    }

    private static func hsv(_ hex: String) -> (hue: Double, saturation: Double)? {
        let raw = hex.trimmingCharacters(in: .whitespacesAndNewlines).replacingOccurrences(of: "#", with: "")
        guard raw.count == 6, let rgb = UInt32(raw, radix: 16) else { return nil }
        let red = Double((rgb >> 16) & 255) / 255
        let green = Double((rgb >> 8) & 255) / 255
        let blue = Double(rgb & 255) / 255
        let high = max(red, max(green, blue))
        let low = min(red, min(green, blue))
        let delta = high - low
        guard delta > 0, high > 0 else { return (0, 0) }
        let hue: Double
        if high == red { hue = (green - blue) / delta }
        else if high == green { hue = (blue - red) / delta + 2 }
        else { hue = (red - green) / delta + 4 }
        return ((hue * 60 + 360).truncatingRemainder(dividingBy: 360), delta / high)
    }

    private static func normalized(_ value: String) -> String {
        value.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    }
}
