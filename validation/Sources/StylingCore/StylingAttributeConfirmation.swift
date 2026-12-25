import Foundation

/// Shared confirmation gate for garment facts consumed by deterministic styling logic.
/// Legacy payloads without confidence metadata retain their historical confirmed behavior.
enum StylingAttributeConfirmation {
    static func isConfirmed(
        _ attribute: String,
        aliases: [String] = [],
        for garment: StylingGarment
    ) -> Bool {
        let keys = [attribute] + aliases

        if let evidence = keys.compactMap({ garment.fieldEvidence?[$0] }).first {
            return evidence.confidence.isFinite && evidence.confidence > 0 && evidence.confirmationState != "ai_unconfirmed"
        }

        if let confidence = keys.compactMap({ garment.fieldConfidence[$0] }).first {
            return confidence > 0
        }

        // Old payloads predate per-field provenance. Do not reverse their established semantics.
        return true
    }
}
