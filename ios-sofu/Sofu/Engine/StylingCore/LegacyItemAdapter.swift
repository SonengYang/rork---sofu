import Foundation

/// Migration boundary: legacy Item remains the persisted source of truth while the new
/// styling engine consumes a normalized StylingGarment projection.
enum LegacyItemAdapter {
    static func project(_ item: Item) -> StylingGarment {
        let role: StylingGarmentRole
        // GarmentKind files dresses and jumpsuits in .top. A stale tag on
        // another slot cannot supply a clothing foundation.
        if item.slot == .top && item.isOnePiece {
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
            // ItemReviewForm records the garment's cut, not how it fits the wearer.
            // Preserve that design in fit below, independently of purchase feedback.
            fitObservation = .unknown
        }

        let length: String?
        switch role {
        // ItemAttrs records trouser length in legLength and skirt hems in length.
        // Use only a recorded value, never infer a floor hem from a style label.
        case .bottom:
            // Match ItemReviewForm.lengthKey after a category correction.
            length = ItemAttrs.isPants(item) ? (item.legLength ?? item.length) : item.length
        case .outerwear: length = item.coatLength
        case .top, .onePiece: length = item.length
        case .shoes, .bag, .accessory: length = item.length
        }

        var garment = StylingGarment(
            id: item.id,
            name: item.name,
            role: role,
            colorHex: item.color,
            secondaryColorHex: item.color2,
            colorFamily: item.colorName,
            isAccent: item.isAccent,
            // Recognition writes construction names to styleName; only style records style tags.
            styleCues: Array(Set(item.style)).sorted(),
            silhouette: item.silhouette,
            fit: item.fit ?? item.fitExtreme,
            fitObservation: fitObservation,
            length: length,
            // Recorded garment attribute only: no inference from a name, tag or category.
            waistRise: (role == .bottom || role == .onePiece) ? item.waistRise : nil,
            fabric: item.materialText,
            materialFeel: plannerMaterialFeel(item.materialFeel),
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
        // Layer exploration needs recorded attributes, never a name or fit feedback.
        let pending = Set((item.unconfirmedAttributes ?? []).map {
            $0.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        })
        if !item.layerNeedsReview && !pending.contains("warmth") && item.warmth.map({ (1...5).contains($0) }) != false {
            if item.confirmedMiddleLayer { garment.legacyTags = ["中间层"] }
            else if role == .top, item.kind == "shirt" { garment.legacyTags = ["内搭"] }
            else if role == .outerwear, pending.isDisjoint(with: ["fit", "fitextreme"]) {
                garment.legacyTags = ["外层"]
            }
        }
        // Manual drafts start at 3. Missing legacy provenance cannot distinguish
        // that placeholder from a rating. Keep the scoring input unchanged.
        if item.formalityMayBeDefault == true || !(1...5).contains(item.formality) || (item.formality == 3 && item.source != "拍照识别") {
            garment.formalityMayBeDefault = true
        }
        // A designed Oversize cut can also carry the general "loose" attribute.
        garment.recordedFitTag = styleFitTag(item.fit, extreme: item.fitExtreme)
        // ItemAttrs gives an explicit feel precedence over the older structure field.
        // Never turn a soft structure into a specific preference for drape or softness.
        switch role {
        case .top, .bottom, .onePiece, .outerwear:
            if let value = item.structure, value == "crisp" || value == "soft" {
                garment.recordedStructure = value
            }
        default: break
        }
        return garment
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

extension Item {
    nonisolated var hasLayerWarmthEvidence: Bool {
        (1...5).contains(warmth ?? 0) && minTemp <= maxTemp &&
        unconfirmedAttributes?.contains(where: {
            ["warmth", "mintemp", "maxtemp"].contains($0.trimmingCharacters(in: .whitespacesAndNewlines).lowercased())
        }) != true
    }

    // Only an explicit role can opt an item into a layered foundation. A stored
    // kind alone may have come from SlotRules or a migration based on the name.
    nonisolated static func isMiddleMarker(_ tag: String) -> Bool {
        switch tag.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() {
        case "中间层", "middle-layer", "mid-layer": return true
        default: return false
        }
    }

    nonisolated var layerKindNeedsReview: Bool {
        unconfirmedAttributes?.contains {
            ["slot", "kind"].contains($0.trimmingCharacters(in: .whitespacesAndNewlines).lowercased())
        } == true
    }

    nonisolated var layerNeedsReview: Bool {
        layerKindNeedsReview || unconfirmedAttributes?.contains {
            $0.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() == "tags"
        } == true
    }

    nonisolated var confirmedMiddleLayer: Bool {
        slot == .top && !isOnePiece && !layerNeedsReview && tags.contains(where: Self.isMiddleMarker)
    }

    nonisolated mutating func setMiddleLayer(_ enabled: Bool) {
        guard !enabled || (slot == .top && !isOnePiece && !layerNeedsReview) else { return }
        tags.removeAll(where: Self.isMiddleMarker)
        if enabled { tags.append("中间层") }
    }
}
