import Foundation

/// Unconfirmed recognition output is accepted as input for precedence checks, never promoted to a fact.
struct AccessoryRecognitionInference: Codable, Hashable, Sendable {
    var accessoryKind: StylingAccessoryKind?
    var jewelrySubtype: String?
    var metal: String?
    var hatStyle: String?
    var glassesStyle: String?

    init(
        accessoryKind: StylingAccessoryKind? = nil,
        jewelrySubtype: String? = nil,
        metal: String? = nil,
        hatStyle: String? = nil,
        glassesStyle: String? = nil
    ) {
        self.accessoryKind = accessoryKind
        self.jewelrySubtype = jewelrySubtype
        self.metal = metal
        self.hatStyle = hatStyle
        self.glassesStyle = glassesStyle
    }
}

/// Normalizes the legacy accessory vocabulary and confirmation evidence.
/// This is a read-only projection: it does not alter wardrobe ownership, availability,
/// candidate eligibility, scoring, ranking, or knowledge retrieval.
enum AccessoryInventoryClassifier {
    private static let aiUnconfirmed = "ai_unconfirmed"
    private static let manuallyConfirmed = "manually_confirmed"

    private static let nameKeywords: [(StylingAccessoryKind, [String])] = [
        (.scarf, ["围巾", "披肩", "丝巾", "围脖"]),
        (.belt, ["皮带", "腰带", "腰封"]),
        (.watch, ["手表", "腕表", "表盘"]),
        (.hat, ["帽"]),
        (.jewelry, ["项链", "耳环", "耳钉", "戒指", "手链", "手镯", "胸针", "首饰", "吊坠"]),
        (.glasses, ["眼镜", "墨镜"]),
        (.tie, ["领带", "领结"])
    ]

    /// Maps a legacy Chinese suggested accessory label through the same vocabulary used for wardrobe classification.
    /// Ambiguous labels spanning multiple kinds are deliberately not guessed.
    static func kind(forSuggestedType rawValue: String) -> StylingAccessoryKind? {
        let value = rawValue.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !value.isEmpty else { return nil }
        let matches = nameKeywords.compactMap { kind, keywords in
            keywords.contains(where: { value.contains($0) }) ? kind : nil
        }
        let unique = Set(matches)
        guard unique.count == 1 else { return nil }
        return unique.first
    }

    static func classify(
        _ garment: StylingGarment,
        aiInference: AccessoryRecognitionInference? = nil
    ) -> StylingGarment {
        guard garment.role == .accessory else { return garment }

        var result = garment
        var evidence = result.fieldEvidence ?? [:]

        // An uncertain top-level slot cannot be promoted into a known accessory subtype.
        guard garment.isCategoryKnown else {
            let manuallyConfirmedKind = StylingAttributeConfirmation.normalizedState(evidence["accessoryKind"]?.confirmationState) == manuallyConfirmed
                && StylingAttributeConfirmation.isConfirmed("accessoryKind", for: garment)
            if !manuallyConfirmedKind {
                result.accessoryKind = nil
                let priorSource = evidence["accessoryKind"]?.source ?? "unknown"
                evidence["accessoryKind"] = StylingAttributeEvidence(
                    attribute: "accessoryKind",
                    source: priorSource,
                    confirmationState: aiUnconfirmed,
                    confidence: 0,
                    originalItemID: result.id
                )
            }
            if result.jewelrySubtype != nil || evidence["jewelrySubtype"] != nil || aiInference?.jewelrySubtype != nil {
            let manuallyConfirmedJewelrySubtype =
                StylingAttributeConfirmation.normalizedState(evidence["jewelrySubtype"]?.confirmationState) == manuallyConfirmed
                && StylingAttributeConfirmation.isConfirmed("jewelrySubtype", for: garment)
            if !manuallyConfirmedJewelrySubtype {
                result.jewelrySubtype = nil
                let priorSource = evidence["jewelrySubtype"]?.source ?? "unknown"
                evidence["jewelrySubtype"] = StylingAttributeEvidence(
                    attribute: "jewelrySubtype", source: priorSource,
                    confirmationState: aiUnconfirmed, confidence: 0, originalItemID: result.id
                )
            }
            }
            if result.metal != nil || evidence["metal"] != nil || aiInference?.metal != nil {
            let manuallyConfirmedMetal =
                StylingAttributeConfirmation.normalizedState(evidence["metal"]?.confirmationState) == manuallyConfirmed
                && StylingAttributeConfirmation.isConfirmed("metal", for: garment)
            if !manuallyConfirmedMetal {
                result.metal = nil
                let priorSource = evidence["metal"]?.source ?? "unknown"
                evidence["metal"] = StylingAttributeEvidence(
                    attribute: "metal", source: priorSource,
                    confirmationState: aiUnconfirmed, confidence: 0, originalItemID: result.id
                )
            }
            }
            if result.hatStyle != nil || evidence["hatStyle"] != nil || aiInference?.hatStyle != nil {
            let manuallyConfirmedHatStyle =
                StylingAttributeConfirmation.normalizedState(evidence["hatStyle"]?.confirmationState) == manuallyConfirmed
                && StylingAttributeConfirmation.isConfirmed("hatStyle", for: garment)
            if !manuallyConfirmedHatStyle {
                result.hatStyle = nil
                let priorSource = evidence["hatStyle"]?.source ?? "unknown"
                evidence["hatStyle"] = StylingAttributeEvidence(
                    attribute: "hatStyle", source: priorSource,
                    confirmationState: aiUnconfirmed, confidence: 0, originalItemID: result.id
                )
            }
            }
            if result.glassesStyle != nil || evidence["glassesStyle"] != nil || aiInference?.glassesStyle != nil {
            let manuallyConfirmedGlassesStyle =
                StylingAttributeConfirmation.normalizedState(evidence["glassesStyle"]?.confirmationState) == manuallyConfirmed
                && StylingAttributeConfirmation.isConfirmed("glassesStyle", for: garment)
            if !manuallyConfirmedGlassesStyle {
                result.glassesStyle = nil
                let priorSource = evidence["glassesStyle"]?.source ?? "unknown"
                evidence["glassesStyle"] = StylingAttributeEvidence(
                    attribute: "glassesStyle", source: priorSource,
                    confirmationState: aiUnconfirmed, confidence: 0, originalItemID: result.id
                )
            }
            }
            result.fieldEvidence = evidence.isEmpty ? nil : evidence
            return result
        }

        // An explicitly unresolved persisted field always stays unknown.
        if !StylingAttributeConfirmation.isConfirmed("accessoryKind", for: garment) { result.accessoryKind = nil }
        if !StylingAttributeConfirmation.isConfirmed("jewelrySubtype", for: garment) { result.jewelrySubtype = nil }
        if !StylingAttributeConfirmation.isConfirmed("metal", for: garment) { result.metal = nil }
        if !StylingAttributeConfirmation.isConfirmed("hatStyle", for: garment) { result.hatStyle = nil }
        if !StylingAttributeConfirmation.isConfirmed("glassesStyle", for: garment) { result.glassesStyle = nil }

        if result.accessoryKind == nil,
           StylingAttributeConfirmation.isConfirmed("accessoryKind", for: garment) {
            if let tagEvidence = evidence["tags"],
               StylingAttributeConfirmation.isConfirmed("tags", for: garment),
               let tag = result.legacyTags?.first(where: { StylingAccessoryKind(rawValue: $0) != nil }),
               let kind = StylingAccessoryKind(rawValue: tag) {
                result.accessoryKind = kind
                evidence["accessoryKind"] = StylingAttributeEvidence(
                    attribute: "accessoryKind",
                    source: tagEvidence.source,
                    confirmationState: tagEvidence.confirmationState,
                    confidence: tagEvidence.confidence,
                    originalItemID: result.id
                )
            } else if let nameEvidence = evidence["name"],
                      StylingAttributeConfirmation.isConfirmed("name", for: garment),
                      let nameMatch = uniqueNameKind(in: result.name) {
                result.accessoryKind = nameMatch
                evidence["accessoryKind"] = StylingAttributeEvidence(
                    attribute: "accessoryKind",
                    source: nameEvidence.source,
                    confirmationState: nameEvidence.confirmationState,
                    confidence: nameEvidence.confidence,
                    originalItemID: result.id
                )
            }
        }

        // If all available class signals are unconfirmed, retain an explicit unknown marker.
        if result.accessoryKind == nil,
           evidence["accessoryKind"] == nil,
           (!StylingAttributeConfirmation.isConfirmed("tags", for: garment)
                || !StylingAttributeConfirmation.isConfirmed("name", for: garment)) {
            evidence["accessoryKind"] = aiEvidence("accessoryKind", itemID: result.id)
        }

        // AI proposals are intentionally not committed as values. A manually confirmed
        // value wins over a conflicting proposal; an empty field remains unknown.
        if result.accessoryKind == nil,
           aiInference?.accessoryKind != nil,
           evidence["accessoryKind"] == nil {
            evidence["accessoryKind"] = aiEvidence("accessoryKind", itemID: result.id)
        }
        if result.jewelrySubtype == nil, aiInference?.jewelrySubtype != nil, evidence["jewelrySubtype"] == nil {
            evidence["jewelrySubtype"] = aiEvidence("jewelrySubtype", itemID: result.id)
        }
        if result.metal == nil, aiInference?.metal != nil, evidence["metal"] == nil {
            evidence["metal"] = aiEvidence("metal", itemID: result.id)
        }
        if result.hatStyle == nil, aiInference?.hatStyle != nil, evidence["hatStyle"] == nil {
            evidence["hatStyle"] = aiEvidence("hatStyle", itemID: result.id)
        }
        if result.glassesStyle == nil, aiInference?.glassesStyle != nil, evidence["glassesStyle"] == nil {
            evidence["glassesStyle"] = aiEvidence("glassesStyle", itemID: result.id)
        }

        result.fieldEvidence = evidence.isEmpty ? nil : evidence
        return result
    }

    private static func uniqueNameKind(in name: String) -> StylingAccessoryKind? {
        let matches = nameKeywords.compactMap { kind, keywords in
            keywords.contains(where: { name.contains($0) }) ? kind : nil
        }
        let unique = Set(matches)
        guard unique.count == 1 else { return nil }
        return unique.first
    }

    private static func aiEvidence(_ attribute: String, itemID: String) -> StylingAttributeEvidence {
        StylingAttributeEvidence(
            attribute: attribute,
            source: "ai_inference",
            confirmationState: aiUnconfirmed,
            confidence: 0,
            originalItemID: itemID
        )
    }
}
