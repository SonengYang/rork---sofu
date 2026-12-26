import Foundation

/// Shared confirmation gate for garment facts consumed by deterministic styling logic.
/// Legacy payloads without confidence metadata retain their historical confirmed behavior.
enum StylingAttributeConfirmation {
    static func normalizedState(_ state: String?) -> String? {
        state?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    }

    /// Canonical aliases shared by every color-fact consumer.
    static func canonicalAliases(for attribute: String) -> [String] {
        switch attribute {
        case "color":
            return ["colorName", "colorFamily"]
        case "colorName":
            return ["colorFamily"]
        default:
            return []
        }
    }

    static func isConfirmed(
        _ attribute: String,
        aliases: [String] = [],
        for garment: StylingGarment
    ) -> Bool {
        let keys = [attribute] + aliases

        for key in keys {
            guard let evidence = garment.fieldEvidence?[key] else { continue }
            let state = normalizedState(evidence.confirmationState) ?? ""
            let allowedStates: Set<String> = [
                "manually_confirmed", "user_confirmed", "confirmed", "verified", "source_unverified"
            ]
            return evidence.attribute == key
                && evidence.originalItemID == garment.id
                && !evidence.source.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                && evidence.confidence.isFinite
                && evidence.confidence > 0
                && evidence.confidence <= 1
                && allowedStates.contains(state)
        }

        if let confidence = keys.compactMap({ garment.fieldConfidence[$0] }).first {
            return confidence.isFinite && confidence > 0 && confidence <= 1
        }

        // Old payloads predate per-field provenance. Do not reverse their established semantics.
        return true
    }
}
