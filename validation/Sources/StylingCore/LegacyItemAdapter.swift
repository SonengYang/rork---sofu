import Foundation

/// Migration boundary: legacy Item remains the persisted source of truth while the new
/// styling engine consumes a normalized StylingGarment projection.
/// Ephemeral read-only view of the existing Item collection. This is not a second wardrobe store.
/// It keeps owned pieces, wish-list entries and unavailable pieces distinguishable at the engine boundary.
struct LegacyWardrobeSnapshot: Sendable {
    let garments: [StylingGarment]
    let totalCount: Int
    let rejectedIdentityCount: Int
    var ownedCount: Int { garments.filter(\.isOwned).count }
    var wishlistCount: Int { garments.filter { !$0.isOwned }.count }
    var unavailableOwnedCount: Int {
        garments.filter { $0.isOwned && $0.availability != .available }.count
    }
    var mutedOwnedCount: Int {
        garments.filter { $0.isOwned && $0.isMutedByUser }.count
    }
    /// Exact pool the candidate generator is allowed to consider before request-level exclusions.
    var candidatePool: [StylingGarment] {
        garments.filter { $0.isOwned && $0.isCategoryKnown && $0.availability == .available && !$0.isMutedByUser }
    }
}

enum LegacyItemAdapter {
    static func project(_ item: Item) -> StylingGarment {
        let unresolved = Set((item.unconfirmedAttributes ?? []).compactMap { marker -> String? in
            let normalized = marker.trimmingCharacters(in: .whitespacesAndNewlines)
            return normalized.isEmpty ? nil : normalized
        })
        func known<T>(_ value: T?, _ field: String) -> T? { unresolved.contains(field) ? nil : value }
        func isFieldUnconfirmed(_ field: String, aliases: [String] = []) -> Bool {
            ([field] + aliases).contains { unresolved.contains($0) }
        }
        func knownAccessoryAttribute(_ value: String?, field: String, aliases: [String] = []) -> String? {
            guard item.slot == .acc else { return nil }
            return isFieldUnconfirmed(field, aliases: aliases) ? nil : nonEmpty(value)
        }
        // Recognition UI uses "color"; older data may use "colorName".
        // Either unresolved marker protects the complete colour fact.
        let colorIsConfirmed = !unresolved.contains("color") && !unresolved.contains("colorName")

        let role: StylingGarmentRole
        // A one-piece override is authoritative only when the legacy tags fact is confirmed.
        if !unresolved.contains("tags") && item.isOnePiece {
            role = .onePiece
        } else {
            switch item.slot {
            case .top: role = .top
            case .bottom: role = .bottom
            case .outer: role = .outerwear
            case .shoes: role = .shoes
            case .bag: role = .bag
            case .acc: role = .accessory
            }
        }

        let availability: GarmentAvailability
        switch item.status {
        case .clean: availability = .available
        case .dirty: availability = .dirty
        case .washing: availability = .washing
        case .stored: availability = .stored
        }

        let fitObservation: GarmentFitObservation
        switch item.fitFeedback?.lowercased() {
        case "small": fitObservation = .tooSmall
        case "fit": fitObservation = .comfortable
        case "large": fitObservation = .tooLarge
        default:
            // fitExtreme is an AI/user-confirmed garment attribute in the legacy schema.
            // Do not infer "too large" from the generic fit="loose" value.
            let extreme = known(nonEmpty(item.fitExtreme), "fit")?.lowercased()
            fitObservation = (extreme == "oversize" || extreme == "oversized") ? .tooLarge : .unknown
        }

        let length: String?
        switch role {
        case .bottom: length = known(nonEmpty(item.legLength) ?? nonEmpty(item.length), "length")
        case .outerwear: length = known(nonEmpty(item.coatLength) ?? nonEmpty(item.length), "length")
        case .top, .onePiece: length = known(nonEmpty(item.length), "length")
        case .shoes, .bag, .accessory: length = known(nonEmpty(item.length), "length")
        }

        // Keep unresolved recognition output from leaking through legacy cue/tag channels.
        var cues = unresolved.contains("style") ? [] : item.style
        if let styleName = known(nonEmpty(item.styleName), "styleName") { cues.append(styleName) }
        if let kind = known(nonEmpty(item.kind), "kind") { cues.append(kind) }
        let rawSource = nonEmpty(item.source)
        let source = rawSource ?? "unknown"
        // PortedCoreTests contract: a wish-list entry is explicitly unowned and sourced from a product link.
        // Missing source on an unowned legacy item remains unknown rather than being guessed.
        let isWishlistEntry: Bool? = item.owned ? false : rawSource.map { $0 == "商品链接" }
        let normalizedSource = source.lowercased()
        let isManualSource = ["manual", "user", "user_confirmed", "manual_entry", "手动", "手动录入"].contains(normalizedSource)
        let evidenceKeys = ["color", "colorName", "fit", "fabric", "materialFeel", "silhouette", "length", "style", "styleName", "kind", "name", "tags", "formality", "warmth", "seasons", "occasions", "collar", "neckline", "structure", "sheen", "knit", "waistRise", "legLength", "coatLength", "jewelrySubtype", "metal", "hatStyle", "glassesStyle"]
        var fieldEvidence = Dictionary(uniqueKeysWithValues: evidenceKeys.compactMap { key -> (String, StylingAttributeEvidence)? in
            let aliases: [String] = key == "jewelrySubtype" ? ["jewelrySub"] : []
            let isUnconfirmed = isFieldUnconfirmed(key, aliases: aliases) || (key == "color" && unresolved.contains("colorName"))
            let hasValue: Bool
            switch key {
            case "color": hasValue = !item.color.isEmpty
            case "colorName": hasValue = !item.colorName.isEmpty
            case "fit": hasValue = item.fit != nil
            case "fabric": hasValue = item.fabric != nil || item.material != nil
            case "materialFeel": hasValue = item.materialFeel != nil
            case "silhouette": hasValue = item.silhouette != nil
            case "length": hasValue = item.length != nil || item.legLength != nil || item.coatLength != nil
            case "style": hasValue = !item.style.isEmpty
            case "styleName": hasValue = item.styleName != nil
            case "kind": hasValue = item.kind != nil
            case "name": hasValue = item.slot == .acc && !item.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            case "tags": hasValue = !item.tags.isEmpty
            case "jewelrySubtype": hasValue = item.slot == .acc && (nonEmpty(item.jewelrySub) != nil || isUnconfirmed)
            case "metal": hasValue = item.slot == .acc && (nonEmpty(item.metal) != nil || isUnconfirmed)
            case "hatStyle": hasValue = item.slot == .acc && (nonEmpty(item.hatStyle) != nil || isUnconfirmed)
            case "glassesStyle": hasValue = item.slot == .acc && (nonEmpty(item.glassesStyle) != nil || isUnconfirmed)
            case "formality": hasValue = true
            case "warmth": hasValue = item.warmth != nil
            case "seasons": hasValue = item.seasons != nil
            case "occasions": hasValue = item.occasions != nil
            case "collar": hasValue = item.collar != nil
            case "neckline": hasValue = item.neckline != nil
            case "structure": hasValue = item.structure != nil
            case "sheen": hasValue = item.sheen != nil
            case "knit": hasValue = item.knit != nil
            case "waistRise": hasValue = item.waistRise != nil
            case "legLength": hasValue = item.legLength != nil
            case "coatLength": hasValue = item.coatLength != nil
            default: hasValue = false
            }
            guard hasValue else { return nil }
            let state = isUnconfirmed ? "ai_unconfirmed" : (isManualSource ? "manually_confirmed" : "source_unverified")
            let confidence = isUnconfirmed ? 0.0 : (isManualSource ? 1.0 : 0.5)
            return (key, StylingAttributeEvidence(attribute: key, source: source, confirmationState: state, confidence: confidence, originalItemID: item.id))
        })
        if let isWishlistEntry {
            fieldEvidence["wishlistEntry"] = StylingAttributeEvidence(
                attribute: "wishlistEntry",
                source: rawSource ?? "owned-item-contract",
                confirmationState: "legacy_item_contract",
                confidence: 1,
                originalItemID: item.id
            )
        }
        if item.slot == .acc && (isFieldUnconfirmed("accessoryKind", aliases: ["accKind"]) || unresolved.contains("slot")) {
            fieldEvidence["accessoryKind"] = StylingAttributeEvidence(
                attribute: "accessoryKind",
                source: source,
                confirmationState: "ai_unconfirmed",
                confidence: 0,
                originalItemID: item.id
            )
        }

        let projected = StylingGarment(
            id: item.id,
            name: item.name,
            role: role,
            isCategoryKnown: !unresolved.contains("slot") && !unresolved.contains("tags"),
            colorHex: colorIsConfirmed ? nonEmpty(item.color) : nil,
            secondaryColorHex: colorIsConfirmed ? nonEmpty(item.color2) : nil,
            colorFamily: colorIsConfirmed ? nonEmpty(item.colorName) : nil,
            colorTone: colorIsConfirmed ? item.tone.rawValue : nil,
            garmentLine: known(nonEmpty(item.line), "line"),
            taste: item.taste,
            isAccent: item.isAccent,
            styleCues: Array(Set(cues)).sorted(),
            silhouette: known(nonEmpty(item.silhouette), "silhouette"),
            fit: known(nonEmpty(item.fit), "fit"),
            fitObservation: fitObservation,
            length: length,
            fabric: unresolved.contains("fabric") ? nil : (nonEmpty(item.material) ?? nonEmpty(item.fabric)),
            materialFeel: known(nonEmpty(item.materialFeel), "materialFeel"),
            garmentKind: known(nonEmpty(item.kind), "kind"),
            styleName: known(nonEmpty(item.styleName), "styleName"),
            legacyTags: unresolved.contains("tags") ? nil : item.tags,
            collar: known(nonEmpty(item.collar), "collar"),
            sleeve: known(nonEmpty(item.sleeve), "sleeve"),
            sleeveType: known(nonEmpty(item.sleeveType), "sleeveType"),
            neckline: known(nonEmpty(item.neckline), "neckline"),
            thickness: known(nonEmpty(item.thickness), "thickness"),
            waistRise: known(nonEmpty(item.waistRise), "waistRise"),
            legLength: known(nonEmpty(item.legLength), "legLength"),
            coatLength: known(nonEmpty(item.coatLength), "coatLength"),
            structure: known(nonEmpty(item.structure), "structure"),
            sheen: known(nonEmpty(item.sheen), "sheen"),
            knit: known(nonEmpty(item.knit), "knit"),
            ripped: known(item.ripped, "ripped"),
            jewelrySubtype: knownAccessoryAttribute(item.jewelrySub, field: "jewelrySubtype", aliases: ["jewelrySub"]),
            metal: knownAccessoryAttribute(item.metal, field: "metal"),
            hatStyle: knownAccessoryAttribute(item.hatStyle, field: "hatStyle"),
            glassesStyle: knownAccessoryAttribute(item.glassesStyle, field: "glassesStyle"),
            fitExtreme: known(nonEmpty(item.fitExtreme), "fit"),
            fitFeedback: item.fitFeedback,
            formality: known(item.formality, "formality"),
            warmthLevel: known(item.warmth, "warmth"),
            minimumComfortTemperature: known(item.minTemp, "minTemp"),
            maximumComfortTemperature: known(item.maxTemp, "maxTemp"),
            seasonTags: known(item.seasons, "seasons").map { splitTags($0) } ?? [],
            occasionTags: known(item.occasions, "occasions").map { splitTags($0) } ?? [],
            availability: availability,
            isOwned: item.owned,
            isMutedByUser: item.userDisliked == true,
            isWishlistEntry: isWishlistEntry,
            // Only explicitly unresolved recognition fields receive zero confidence.
            // Unmarked legacy values remain unscored for confidence rather than being called certain.
            fieldConfidence: Dictionary(uniqueKeysWithValues: unresolved.map { ($0, 0.0) }),
            fieldEvidence: fieldEvidence
        )
        return AccessoryInventoryClassifier.classify(projected)
    }

    static func project(_ items: [Item]) -> [StylingGarment] {
        let counts = Dictionary(grouping: items, by: \.id).mapValues(\.count)
        return items
            .filter { !$0.id.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && counts[$0.id] == 1 }
            .map(project)
    }

    static func snapshot(_ items: [Item]) -> LegacyWardrobeSnapshot {
        let projected = project(items)
        return LegacyWardrobeSnapshot(
            garments: projected,
            totalCount: items.count,
            rejectedIdentityCount: items.count - projected.count
        )
    }

    private static func nonEmpty(_ value: String?) -> String? {
        guard let value else { return nil }
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }

    private static func splitTags(_ value: String?) -> [String] {
        guard let value else { return [] }
        return value.split(whereSeparator: { $0 == "," || $0 == "，" || $0 == "/" || $0 == "、" })
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
    }
}
