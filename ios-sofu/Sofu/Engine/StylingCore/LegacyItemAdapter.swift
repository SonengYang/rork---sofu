import Foundation

/// Migration boundary: legacy Item remains the persisted source of truth while the new
/// styling engine consumes a normalized StylingGarment projection.
/// Ephemeral read-only view of the existing Item collection. This is not a second wardrobe store.
/// It keeps owned pieces, wish-list entries and unavailable pieces distinguishable at the engine boundary.
struct LegacyWardrobeSnapshot: Sendable {
    let garments: [StylingGarment]

    var totalCount: Int { garments.count }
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
    nonisolated static func project(_ item: Item) -> StylingGarment {
        let unresolved = Set(item.unconfirmedAttributes ?? [])
        func known<T>(_ value: T?, _ field: String) -> T? { unresolved.contains(field) ? nil : value }

        let role: StylingGarmentRole
        if item.isOnePiece {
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
        case .clean: availability = item.isUnderlayerOnly ? .unavailable : .available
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

        var cues = item.style
        if let styleName = known(nonEmpty(item.styleName), "styleName") { cues.append(styleName) }
        if let kind = nonEmpty(item.kind), !kind.isEmpty { cues.append(kind) }

        return StylingGarment(
            id: item.id,
            name: item.name,
            role: role,
            isCategoryKnown: !unresolved.contains("slot"),
            colorHex: unresolved.contains("colorName") ? nil : nonEmpty(item.color),
            secondaryColorHex: unresolved.contains("colorName") ? nil : nonEmpty(item.color2),
            colorFamily: known(nonEmpty(item.colorName), "colorName"),
            colorTone: known(item.tone.rawValue, "colorName"),
            taste: item.taste,
            isAccent: item.isAccent,
            styleCues: Array(Set(cues)).sorted(),
            silhouette: known(nonEmpty(item.silhouette), "silhouette"),
            fit: known(nonEmpty(item.fit), "fit"),
            fitObservation: fitObservation,
            length: length,
            fabric: unresolved.contains("fabric") ? nil : (nonEmpty(item.material) ?? nonEmpty(item.fabric)),
            materialFeel: known(nonEmpty(item.materialFeel), "materialFeel"),
            garmentKind: item.kind,
            styleName: known(nonEmpty(item.styleName), "styleName"),
            legacyTags: item.tags,
            collar: item.collar,
            sleeve: item.sleeve,
            sleeveType: known(nonEmpty(item.sleeveType), "sleeveType"),
            neckline: known(nonEmpty(item.neckline), "neckline"),
            thickness: item.thickness,
            waistRise: item.waistRise,
            legLength: item.legLength,
            coatLength: item.coatLength,
            structure: item.structure,
            sheen: item.sheen,
            knit: item.knit,
            ripped: item.ripped,
            jewelrySubtype: known(nonEmpty(item.jewelrySub), "jewelrySub"),
            metal: known(nonEmpty(item.metal), "metal"),
            hatStyle: item.hatStyle,
            glassesStyle: item.glassesStyle,
            fitExtreme: known(nonEmpty(item.fitExtreme), "fit"),
            fitFeedback: item.fitFeedback,
            formality: item.formality,
            warmthLevel: item.warmth,
            minimumComfortTemperature: item.minTemp,
            maximumComfortTemperature: item.maxTemp,
            seasonTags: splitTags(item.seasons),
            occasionTags: splitTags(item.occasions),
            availability: availability,
            isOwned: item.owned,
            isMutedByUser: item.userDisliked == true,
            // Only explicitly unresolved recognition fields receive zero confidence.
            // Unmarked legacy values remain unscored for confidence rather than being called certain.
            fieldConfidence: Dictionary(uniqueKeysWithValues: unresolved.map { ($0, 0.0) })
        )
    }

    nonisolated static func project(_ items: [Item]) -> [StylingGarment] {
        items.map(project)
    }

    static func snapshot(_ items: [Item]) -> LegacyWardrobeSnapshot {
        LegacyWardrobeSnapshot(garments: project(items))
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
