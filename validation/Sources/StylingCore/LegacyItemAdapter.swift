import Foundation

/// Migration boundary: legacy Item remains the persisted source of truth while the new
/// styling engine consumes a normalized StylingGarment projection.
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
        case .bottom: length = item.legLength
        case .outerwear: length = item.coatLength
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
            fit: item.fit ?? item.fitExtreme,
            fitObservation: fitObservation,
            length: length,
            fabric: item.materialText,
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

    private static func splitTags(_ value: String?) -> [String] {
        guard let value else { return [] }
        return value.split(whereSeparator: { $0 == "," || $0 == "，" || $0 == "/" || $0 == "、" })
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
    }
}
