import Foundation

/// Dimensions represented by candidate-level diversity evidence.
/// Values describe observed wardrobe structure or source-attributed garment facts;
/// missing evidence is represented by the absence of a record, never by a guessed value.
enum StylingDiversityDimension: String, Codable, CaseIterable, Sendable {
    case coreGarments
    case styleDirection
    case color
    case silhouette
    case material
    case layering
}

/// One traceable diversity fact. Garment attributes must retain their original Item identity
/// and field-level provenance from the wardrobe adapter.
struct StylingDiversityEvidence: Codable, Hashable, Sendable, Identifiable {
    var id: String
    var dimension: StylingDiversityDimension
    var value: String
    var garmentID: String?
    var attribute: String
    var source: String
    var confirmationState: String
    var confidence: Double
    var originalItemID: String?

    var isGrounded: Bool {
        guard confidence.isFinite, confidence > 0, confidence <= 1,
              !source.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              !value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return false }
        let state = confirmationState.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return [
            "manually_confirmed", "user_confirmed", "confirmed", "verified",
            "source_unverified", "owned_candidate_item", "confirmed_category"
        ].contains(state)
    }
}

/// Builds a unified evidence profile from the exact garments selected by the generator.
/// Legacy summary strings remain available for compatibility, but are not proof of a fact.
/// Evidence records are stricter: they require a matching field-level source, state,
/// confidence and original Item ID. AI-unconfirmed or unattributed fields stay absent.
enum StylingDiversityEvidenceBuilder {
    static func build(
        for garments: [StylingGarment],
        styleDirection: String
    ) -> StylingDiversityProfile {
        var evidence: [StylingDiversityEvidence] = []
        let coreRoles: Set<StylingGarmentRole> = [.top, .bottom, .onePiece, .outerwear]

        for garment in garments.sorted(by: { $0.id < $1.id }) {
            if coreRoles.contains(garment.role) {
                evidence.append(record(
                    dimension: .coreGarments,
                    value: garment.role.rawValue,
                    garment: garment,
                    attribute: "identity",
                    source: "wardrobe_projection",
                    confirmationState: "owned_candidate_item",
                    confidence: 1
                ))
            }

            // Category/role is structural evidence from the normalized owned Item projection.
            if garment.isCategoryKnown {
                evidence.append(record(
                    dimension: .layering,
                    value: garment.role.rawValue,
                    garment: garment,
                    attribute: "role",
                    source: "wardrobe_projection",
                    confirmationState: "confirmed_category",
                    confidence: 1
                ))
            }

            appendAttribute(
                dimension: .color, value: garment.colorFamily,
                attribute: "colorName", garment: garment, into: &evidence
            )
            appendAttribute(
                dimension: .color, value: garment.colorHex,
                attribute: "color", garment: garment, into: &evidence
            )

            appendAttribute(
                dimension: .silhouette, value: garment.silhouette,
                attribute: "silhouette", garment: garment, into: &evidence
            )
            appendAttribute(
                dimension: .silhouette, value: garment.fit,
                attribute: "fit", garment: garment, into: &evidence
            )
            appendAttribute(
                dimension: .silhouette, value: garment.length,
                attribute: "length", garment: garment, into: &evidence
            )

            appendAttribute(
                dimension: .material, value: garment.materialFeel,
                attribute: "materialFeel", garment: garment, into: &evidence
            )
            appendAttribute(
                dimension: .material, value: garment.fabric,
                attribute: "fabric", garment: garment, into: &evidence
            )
            appendAttribute(
                dimension: .material, value: garment.structure,
                attribute: "structure", garment: garment, into: &evidence
            )
            appendAttribute(
                dimension: .material, value: garment.thickness,
                attribute: "thickness", garment: garment, into: &evidence
            )
            appendAttribute(
                dimension: .material, value: garment.sheen,
                attribute: "sheen", garment: garment, into: &evidence
            )
            appendAttribute(
                dimension: .material, value: garment.knit,
                attribute: "knit", garment: garment, into: &evidence
            )

            if let styleAttribute = matchingStyleAttribute(styleDirection, garment: garment),
               let styleEvidence = validEvidence(for: styleAttribute, garment: garment) {
                evidence.append(record(
                    dimension: .styleDirection,
                    value: styleDirection,
                    garment: garment,
                    attribute: styleAttribute,
                    source: styleEvidence.source,
                    confirmationState: styleEvidence.confirmationState,
                    confidence: styleEvidence.confidence
                ))
            }
        }

        evidence = evidence
            .filter(\.isGrounded)
            .sorted {
                if $0.dimension != $1.dimension { return $0.dimension.rawValue < $1.dimension.rawValue }
                if ($0.garmentID ?? "") != ($1.garmentID ?? "") { return ($0.garmentID ?? "") < ($1.garmentID ?? "") }
                if $0.attribute != $1.attribute { return $0.attribute < $1.attribute }
                return $0.value < $1.value
            }

        let core = Set(garments.filter { coreRoles.contains($0.role) }.map(\.id))
        let silhouette = garments.filter { coreRoles.contains($0.role) }
            .map { "\(String(describing: $0.role)):\($0.silhouette ?? $0.fit ?? $0.length ?? "-")" }
            .sorted().joined(separator: "|")
        let palette = garments.compactMap { $0.colorFamily ?? $0.colorHex }.sorted().joined(separator: "|")
        let materials = garments.compactMap { $0.materialFeel ?? $0.fabric ?? $0.structure }.sorted().joined(separator: "|")
        let layering = "tops:\(garments.filter { $0.role == .top }.count)|outer:\(garments.filter { $0.role == .outerwear }.count)|onepiece:\(garments.filter { $0.role == .onePiece }.count)"

        return StylingDiversityProfile(
            coreGarmentIDs: core,
            silhouette: silhouette,
            palette: palette,
            materials: materials,
            layering: layering,
            styleDirection: styleDirection,
            evidence: evidence
        )
    }

    private static func appendAttribute(
        dimension: StylingDiversityDimension,
        value: String?,
        attribute: String,
        garment: StylingGarment,
        into evidence: inout [StylingDiversityEvidence]
    ) {
        guard let value, !value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              let field = validEvidence(for: attribute, garment: garment) else { return }
        evidence.append(record(
            dimension: dimension,
            value: value,
            garment: garment,
            attribute: attribute,
            source: field.source,
            confirmationState: field.confirmationState,
            confidence: field.confidence
        ))
    }

    private static func validEvidence(
        for attribute: String,
        garment: StylingGarment
    ) -> StylingAttributeEvidence? {
        let aliases = StylingAttributeConfirmation.canonicalAliases(for: attribute)
        let keys = [attribute] + aliases
        guard StylingAttributeConfirmation.isConfirmed(attribute, aliases: aliases, for: garment) else {
            return nil
        }

        if let match = keys.compactMap({ key in
            garment.fieldEvidence?[key].map { (key, $0) }
        }).first {
            let (key, field) = match
            guard field.attribute == key,
                  field.originalItemID == garment.id,
                  field.confidence.isFinite,
                  field.confidence > 0,
                  field.confidence <= 1,
                  !field.source.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return nil }
            let state = field.confirmationState.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            guard [
                "manually_confirmed", "user_confirmed", "confirmed", "verified",
                "source_unverified"
            ].contains(state) else { return nil }
            return field
        }

        if let match = keys.compactMap({ key in
            garment.fieldConfidence[key].map { (key, $0) }
        }).first {
            let (key, confidence) = match
            guard confidence.isFinite, confidence > 0 else { return nil }
            return StylingAttributeEvidence(
                attribute: key,
                source: "field_confidence",
                confirmationState: "confirmed",
                confidence: min(1, max(0, confidence)),
                originalItemID: garment.id
            )
        }

        // Legacy garments predate field metadata. A non-empty stored value retains
        // its historical confirmed semantics; empty values are filtered by the caller.
        return StylingAttributeEvidence(
            attribute: attribute,
            source: "legacy_wardrobe_payload",
            confirmationState: "confirmed",
            confidence: 1,
            originalItemID: garment.id
        )
    }

    private static func matchingStyleAttribute(_ direction: String, garment: StylingGarment) -> String? {
        let expected = direction.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !expected.isEmpty else { return nil }
        if garment.styleCues.contains(where: {
            $0.trimmingCharacters(in: .whitespacesAndNewlines).caseInsensitiveCompare(expected) == .orderedSame
        }) {
            return "style"
        }
        if garment.styleName?.trimmingCharacters(in: .whitespacesAndNewlines)
            .caseInsensitiveCompare(expected) == .orderedSame {
            return "styleName"
        }
        return nil
    }

    private static func record(
        dimension: StylingDiversityDimension,
        value: String,
        garment: StylingGarment,
        attribute: String,
        source: String,
        confirmationState: String,
        confidence: Double
    ) -> StylingDiversityEvidence {
        StylingDiversityEvidence(
            id: "diversity-v1-" + [
                component(dimension.rawValue),
                component(garment.id),
                component(attribute),
                component(value)
            ].joined(),
            dimension: dimension,
            value: value,
            garmentID: garment.id,
            attribute: attribute,
            source: source,
            confirmationState: confirmationState,
            confidence: confidence,
            originalItemID: garment.id
        )
    }

    private static func component(_ value: String) -> String {
        guard !value.isEmpty else { return "N" }
        return "S\(value.utf8.count):\(value)"
    }
}
