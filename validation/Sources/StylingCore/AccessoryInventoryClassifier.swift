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
            // A manually confirmed subtype remains authoritative even if another category
            // signal is unresolved. AI or unverified values are never promoted.
            if evidence["accessoryKind"]?.confirmationState != manuallyConfirmed {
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
            if aiInference?.jewelrySubtype != nil, result.jewelrySubtype == nil, evidence["jewelrySubtype"] == nil {
                evidence["jewelrySubtype"] = aiEvidence("jewelrySubtype", itemID: result.id)
            }
            if aiInference?.metal != nil, result.metal == nil, evidence["metal"] == nil {
                evidence["metal"] = aiEvidence("metal", itemID: result.id)
            }
            if aiInference?.hatStyle != nil, result.hatStyle == nil, evidence["hatStyle"] == nil {
                evidence["hatStyle"] = aiEvidence("hatStyle", itemID: result.id)
            }
            if aiInference?.glassesStyle != nil, result.glassesStyle == nil, evidence["glassesStyle"] == nil {
                evidence["glassesStyle"] = aiEvidence("glassesStyle", itemID: result.id)
            }
            result.fieldEvidence = evidence.isEmpty ? nil : evidence
            return result
        }

        // An explicitly unresolved persisted field always stays unknown.
        if evidence["accessoryKind"]?.confirmationState == aiUnconfirmed {
            result.accessoryKind = nil
        }
        if evidence["jewelrySubtype"]?.confirmationState == aiUnconfirmed { result.jewelrySubtype = nil }
        if evidence["metal"]?.confirmationState == aiUnconfirmed { result.metal = nil }
        if evidence["hatStyle"]?.confirmationState == aiUnconfirmed { result.hatStyle = nil }
        if evidence["glassesStyle"]?.confirmationState == aiUnconfirmed { result.glassesStyle = nil }

        if result.accessoryKind == nil,
           evidence["accessoryKind"]?.confirmationState != aiUnconfirmed {
            if let tagEvidence = evidence["tags"],
               tagEvidence.confirmationState != aiUnconfirmed,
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
                      nameEvidence.confirmationState != aiUnconfirmed,
                      let match = nameKeywords.first(where: { pair in
                          pair.1.contains(where: { result.name.contains($0) })
                      }) {
                result.accessoryKind = match.0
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
           (evidence["tags"]?.confirmationState == aiUnconfirmed
                || evidence["name"]?.confirmationState == aiUnconfirmed) {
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
