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
        garments.filter { $0.isOwned && $0.availability == .available && !$0.isMutedByUser }
    }
}

enum LegacyItemAdapter {
    static func project(_ item: Item) -> StylingGarment {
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
            let extreme = item.fitExtreme?.lowercased()
            fitObservation = (extreme == "oversize" || extreme == "oversized") ? .tooLarge : .unknown
        }

        let length: String?
        switch role {
        case .bottom: length = nonEmpty(item.legLength) ?? nonEmpty(item.length)
        case .outerwear: length = nonEmpty(item.coatLength) ?? nonEmpty(item.length)
        case .top, .onePiece: length = item.length
        case .shoes, .bag, .accessory: length = item.length
        }

        var cues = item.style
        if let styleName = item.styleName, !styleName.isEmpty { cues.append(styleName) }
        if let kind = item.kind, !kind.isEmpty { cues.append(kind) }

        return StylingGarment(
            id: item.id,
            name: item.name,
            role: role,
            colorHex: item.color,
            secondaryColorHex: item.color2,
            colorFamily: item.colorName,
            colorTone: item.tone.rawValue,
            taste: item.taste,
            isAccent: item.isAccent,
            styleCues: Array(Set(cues)).sorted(),
            silhouette: item.silhouette,
            fit: nonEmpty(item.fit),
            fitObservation: fitObservation,
            length: length,
            fabric: nonEmpty(item.material) ?? nonEmpty(item.fabric),
            materialFeel: item.materialFeel,
            garmentKind: item.kind,
            styleName: item.styleName,
            legacyTags: item.tags,
            collar: item.collar,
            sleeve: item.sleeve,
            sleeveType: item.sleeveType,
            neckline: item.neckline,
            thickness: item.thickness,
            waistRise: item.waistRise,
            legLength: item.legLength,
            coatLength: item.coatLength,
            structure: item.structure,
            sheen: item.sheen,
            knit: item.knit,
            ripped: item.ripped,
            jewelrySubtype: item.jewelrySub,
            metal: item.metal,
            hatStyle: item.hatStyle,
            glassesStyle: item.glassesStyle,
            fitExtreme: item.fitExtreme,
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
            // The legacy schema does not reliably record field provenance. Do not invent
            // confidence values; the new model keeps this empty until provenance is added.
            fieldConfidence: [:]
        )
    }

    static func project(_ items: [Item]) -> [StylingGarment] {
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
