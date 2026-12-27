import Foundation

/// Evaluates relationships across the selected look. Every finding is tied to garment facts;
/// absent facts produce no score and never imply a styling defect.
enum StylingOutfitAestheticEvaluator {
    static func evaluate(
        candidate: StylingCandidate,
        garments: [StylingGarment],
        body: BodyProportionProfile?,
        preferences: StylingPreferenceProfile,
        profileEvidence: [StylingProfileEvidence]
    ) -> [StylingOutfitAestheticEvidence] {
        guard !garments.isEmpty else { return [] }
        var result: [StylingOutfitAestheticEvidence] = []

        let accents = garments.filter(\.isAccent)
        if !accents.isEmpty {
            result.append(make(
                id: "outfit-visual-center",
                domain: "visualCenter",
                dimension: .visualHarmony,
                score: accents.count == 1 ? 86 : 76,
                confidence: 0.78,
                garments: accents,
                facts: accents.map { "\($0.id):isAccent=true" },
                explanation: accents.count == 1
                    ? "当前有一个明确标记的视觉焦点（\(accents[0].id)）；这是视觉重心线索，不代表其他单品面积或画面位置已被测量。"
                    : "当前有多个明确标记的视觉重点（\(accents.map(\.id).joined(separator: "、"))）；可形成多焦点表达，不自动判为杂乱。"
            ))
        }

        let colorFacts = garments.compactMap { garment -> (StylingGarment, Double, Double)? in
            guard known(garment, "color"), let hex = garment.colorHex, let value = rgb(hex) else { return nil }
            return (garment, value.lightness, value.saturation)
        }
        if colorFacts.count >= 2 {
            let lightness = colorFacts.map(\.1)
            let saturation = colorFacts.map(\.2)
            let lightRange = (lightness.max() ?? 0) - (lightness.min() ?? 0)
            let saturationRange = (saturation.max() ?? 0) - (saturation.min() ?? 0)
            let score = lightRange >= 0.12 && lightRange <= 0.55 ? 84.0 : (lightRange > 0.75 ? 72.0 : 78.0)
            result.append(make(
                id: "outfit-color-hierarchy",
                domain: "colorHierarchy",
                dimension: .visualHarmony,
                score: score,
                confidence: 0.72,
                garments: colorFacts.map(\.0),
                facts: colorFacts.map { "\($0.0.id):lightness=\(format($0.1)),saturation=\(format($0.2))" },
                explanation: "整套颜色明度跨度为\(format(lightRange))、纯度跨度为\(format(saturationRange))；据此描述主次与对比潜力，不推算未提供的色块面积，也不把低对比或高对比定为唯一正确。"
            ))
        }

        let upper = garments.first { $0.role == .top }
        let lower = garments.first { $0.role == .bottom || $0.role == .onePiece }
        let outer = garments.first { $0.role == .outerwear }
        if let upper, let lower {
            let knownFit = [(known(upper, "fit") ? upper.fit : nil), (known(lower, "fit") ? lower.fit : nil)].compactMap { $0 }
            let knownLengths = [(known(upper, "length") ? upper.length : nil), (known(lower, "length") ? lower.length : nil), (outer.flatMap { known($0, "coatLength") ? $0.coatLength : nil })].compactMap { $0 }
            if !knownFit.isEmpty || !knownLengths.isEmpty {
                let fitContrast = Set(knownFit.map(normalized)).count > 1
                let lengthContrast = Set(knownLengths.map(normalized)).count > 1
                var facts = ["\(upper.id):fit=\((known(upper, "fit") ? upper.fit : nil) ?? "unknown"),length=\((known(upper, "length") ? upper.length : nil) ?? "unknown")",
                             "\(lower.id):fit=\((known(lower, "fit") ? lower.fit : nil) ?? "unknown"),waistRise=\((known(lower, "waistRise") ? lower.waistRise : nil) ?? "unknown")"]
                var ids = [upper.id, lower.id]
                if let outer {
                    facts.append("\(outer.id):coatLength=\((known(outer, "coatLength") ? outer.coatLength : nil) ?? "unknown"),fit=\((known(outer, "fit") ? outer.fit : nil) ?? "unknown")")
                    ids.append(outer.id)
                }
                result.append(make(
                    id: "outfit-silhouette-rhythm",
                    domain: "silhouetteRhythm",
                    dimension: .proportion,
                    score: fitContrast || lengthContrast ? 82 : 76,
                    confidence: 0.62,
                    garmentIDs: ids,
                    facts: facts,
                    explanation: "根据已记录的上下装版型与衣长差异观察廓形节奏；相近廓形可以简洁统一，差异廓形可以形成层次，两者都不自动优劣。"
                ))
            }
            if let body, body.confidence.isFinite, (0...1).contains(body.confidence), body.confidence >= 0.45, let ratio = body.torsoToLegs,
               ratio.isFinite, (0.55...1.8).contains(ratio) {
                let emphasis = body.preferredEmphasis.map(normalized)
                let avoid = body.avoidEmphasis.map(normalized)
                let waistKnown = known(lower, "waistRise") && lower.waistRise != nil
                    && known(upper, "length") && upper.length != nil
                if waistKnown && (!emphasis.isEmpty || !avoid.isEmpty) {
                    let waistRequested = emphasis.contains { $0.contains("waist") || $0.contains("腰") }
                    let waistAvoided = avoid.contains { $0.contains("waist") || $0.contains("腰") }
                    let waistEvidence = ["\(upper.id):length=\((known(upper, "length") ? upper.length : nil) ?? "unknown")",
                                         "\(lower.id):waistRise=\((known(lower, "waistRise") ? lower.waistRise : nil) ?? "unknown")",
                                         "torsoToLegs=\(format(ratio))"]
                    let adjustment = waistRequested ? 84.0 : (waistAvoided ? 72.0 : 78.0)
                    result.append(make(
                        id: "outfit-profile-proportion-context",
                        domain: "personalProportion",
                        dimension: .proportion,
                        score: adjustment,
                        confidence: min(0.88, body.confidence),
                        garmentIDs: [upper.id, lower.id],
                        facts: waistEvidence,
                        explanation: waistRequested
                            ? "身体档案明确偏好强调腰线，当前上衣长度与下装腰位可用于评估该表达；属于个人适配参考，不是身材类别模板。"
                            : (waistAvoided
                                ? "身体档案明确希望弱化腰线，当前衣长与腰位作为个人适配参考；不作身体优劣判断。"
                                : "结合已知身体比例和单品衣长、腰位记录；没有明确强调方向时保持中性观察。")
                    ))
                }
            }
        }

        let thickness = garments.compactMap { garment -> (StylingGarment, Int)? in
            guard known(garment, "thickness"), [.top, .outerwear].contains(garment.role), let raw = garment.thickness else { return nil }
            switch normalized(raw) {
            case "light", "thin", "轻薄", "薄": return (garment, 1)
            case "medium", "中等", "适中": return (garment, 2)
            case "heavy", "thick", "厚", "厚重": return (garment, 3)
            default: return nil
            }
        }
        let orderedThickness = thickness.sorted { lhs, rhs in
            let leftRole = lhs.0.role == .top ? 0 : 1
            let rightRole = rhs.0.role == .top ? 0 : 1
            if leftRole != rightRole { return leftRole < rightRole }
            if lhs.0.id != rhs.0.id { return lhs.0.id < rhs.0.id }
            return lhs.1 < rhs.1
        }
        let feelFamilies = Set(garments.compactMap { garment -> String? in
            let raw = normalized([
                known(garment, "materialFeel") ? garment.materialFeel : nil,
                known(garment, "structure") ? garment.structure : nil,
                known(garment, "sheen") ? garment.sheen : nil,
                known(garment, "knit") ? garment.knit : nil
            ].compactMap { $0 }.joined(separator: " "))
            guard !raw.isEmpty else { return nil }
            if ["crisp", "structured", "挺括", "硬挺"].contains(where: raw.contains) { return "structured" }
            if ["soft", "drapey", "fluid", "柔软", "垂坠"].contains(where: raw.contains) { return "fluid" }
            if ["textured", "肌理", "纹理", "粗糙"].contains(where: raw.contains) { return "textured" }
            if ["smooth", "sleek", "光滑", "细腻"].contains(where: raw.contains) { return "smooth" }
            return nil
        })
        if orderedThickness.count >= 2 || feelFamilies.count >= 2 {
            let ids = orderedThickness.map { $0.0.id }
            let progression = orderedThickness.count >= 2
                ? zip(orderedThickness, orderedThickness.dropFirst()).allSatisfy { pair in pair.0.1 <= pair.1.1 }
                : false
            let facts = orderedThickness.map { "\($0.0.id):thickness=\($0.1)" }
                + ["materialFeelFamilies=\(feelFamilies.sorted().joined(separator: ","))"]
            result.append(make(
                id: "outfit-material-layering",
                domain: "materialLayering",
                dimension: .materialHarmony,
                score: progression ? 84 : 78,
                confidence: orderedThickness.count >= 2 ? 0.7 : 0.55,
                garmentIDs: ids.isEmpty ? garments.filter {
                    (known($0, "materialFeel") && $0.materialFeel != nil)
                        || (known($0, "structure") && $0.structure != nil)
                        || (known($0, "sheen") && $0.sheen != nil)
                        || (known($0, "knit") && $0.knit != nil)
                }.map(\.id) : ids,
                facts: facts,
                explanation: orderedThickness.count >= 2
                    ? "依据已知厚薄和材质触感观察层次；厚度递增是一种可用结构，反向或混合层次也可能是有意表达，不作硬性扣分。"
                    : "已识别到不同材质触感，可形成肌理对比；缺少厚度资料时不推断垂坠或保暖表现。"
            ))
        }

        let cueFamilies = garments.map { garment in
            let cues = (known(garment, "style") ? garment.styleCues : [])
                + (known(garment, "tags") ? (garment.legacyTags ?? []) : [])
                + (known(garment, "styleName") ? [garment.styleName ?? ""].filter { !$0.isEmpty } : [])
            return (garment.id, Set(cues.map(normalized)))
        }.filter { !$0.1.isEmpty }
        let allCues = Set(cueFamilies.flatMap { $0.1 })
        if cueFamilies.count >= 2 && !allCues.isEmpty {
            let direction = normalized(candidate.styleDirection)
            let preferred = preferences.preferredStyleFamilies.map(normalized)
            let directionSupported = !direction.isEmpty && (
                allCues.contains { $0 == direction || direction.contains($0) || $0.contains(direction) }
                    || preferred.contains(direction)
            )
            result.append(make(
                id: "outfit-style-fusion",
                domain: "styleFusion",
                dimension: .visualHarmony,
                score: 80,
                confidence: 0.58,
                garmentIDs: cueFamilies.map(\.0),
                facts: cueFamilies.map { "\($0.0):styleCues=\($0.1.sorted().joined(separator: ","))" }
                    + ["candidateDirection=\(candidate.styleDirection)"],
                explanation: directionSupported
                    ? "不同单品的已记录风格线索能与本套造型方向建立联系；风格统一不要求所有单品标签完全相同。"
                    : "单品包含多种已记录风格线索；可作为混搭观察，不因标签不同自动扣分，也不臆测视觉效果。"
            ))
        }

        let continuityIDs = Set(["profile-history-style-track", "profile-dna-family-weight",
                                 "profile-dna-established-habits", "profile-growth-exploration",
                                 "profile-liked-reference-direction"])
        let continuity = profileEvidence.filter { continuityIDs.contains($0.id) }
        if !continuity.isEmpty {
            result.append(make(
                id: "outfit-profile-continuity",
                domain: "profileContinuity",
                dimension: .personalStyle,
                score: nil,
                confidence: continuity.map(\.confidence).max() ?? 0,
                garmentIDs: garments.map(\.id),
                facts: continuity.flatMap(\.matchedFacts),
                explanation: "整套造型与历史穿搭/StyleDNA存在可追溯关联；成长方向仅在已有匹配证据时作为弱探索参考，不重复增加个人偏好分。"
            ))
        }
        return result
    }

    private static func make(
        id: String, domain: String, dimension: StylingScoreDimension?, score: Double?,
        confidence: Double, garments: [StylingGarment], facts: [String], explanation: String
    ) -> StylingOutfitAestheticEvidence {
        make(id: id, domain: domain, dimension: dimension, score: score, confidence: confidence,
             garmentIDs: garments.map(\.id), facts: facts, explanation: explanation)
    }

    private static func make(
        id: String, domain: String, dimension: StylingScoreDimension?, score: Double?,
        confidence: Double, garmentIDs: [String], facts: [String], explanation: String
    ) -> StylingOutfitAestheticEvidence {
        StylingOutfitAestheticEvidence(id: id, domain: domain, dimension: dimension,
            score: score, confidence: confidence, garmentIDs: garmentIDs,
            observedFacts: facts, explanation: explanation)
    }


    /// Explicit zero-confidence/AI-unconfirmed metadata always wins over a populated legacy value.
    /// Older direct fixtures without provenance remain compatible; adapters with provenance
    /// must provide a positive-confidence record for the relevant field.
    private static func known(_ garment: StylingGarment, _ field: String) -> Bool {
        if field == "color" {
            return StylingAttributeConfirmation.isConfirmed("color", aliases: StylingAttributeConfirmation.canonicalAliases(for: "color"), for: garment)
        }
        return StylingAttributeConfirmation.isConfirmed(field, for: garment)
    }

    private static func rgb(_ raw: String) -> (lightness: Double, saturation: Double)? {
        var hex = raw.trimmingCharacters(in: CharacterSet.alphanumerics.inverted)
        if hex.count == 3 { hex = hex.map { "\($0)\($0)" }.joined() }
        guard hex.count == 6, let value = UInt64(hex, radix: 16) else { return nil }
        let r = Double((value >> 16) & 255) / 255
        let g = Double((value >> 8) & 255) / 255
        let b = Double(value & 255) / 255
        let maximum = max(r, g, b), minimum = min(r, g, b)
        let lightness = (maximum + minimum) / 2
        let delta = maximum - minimum
        let saturation = delta == 0 ? 0 : delta / (1 - abs(2 * lightness - 1))
        return (lightness, saturation)
    }

    private static func normalized(_ value: String) -> String {
        value.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    }

    private static func format(_ value: Double) -> String { String(format: "%.2f", value) }
}


extension StylingOutfitAestheticEvidence {
    /// Returns a copy with explicitly linked knowledge; aesthetic scores remain untouched.
    func attachingKnowledge(_ matches: [StylingKnowledgeMatchEvidence]) -> StylingOutfitAestheticEvidence? {
        guard matches.allSatisfy({ match in
            !match.reference.relatedGarmentIDs.isEmpty
                && Set(match.reference.relatedGarmentIDs).isSubset(of: Set(garmentIDs))
        }) else { return nil }
        var copy = self
        copy.knowledgeEvidence = matches.isEmpty ? nil : matches
        return copy
    }
}
