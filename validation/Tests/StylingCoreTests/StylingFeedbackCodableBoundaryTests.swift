import Foundation
import Testing
@testable import StylingCore

struct StylingFeedbackCodableBoundaryTests {
    private let now = Date(timeIntervalSince1970: 1_800_000_000)

    private func eventPayload() throws -> [String: Any] {
        let event = StylingFeedbackEvent(
            feedbackID: "codable-event", userID: "user-1", candidateID: "candidate-1",
            outfitSignature: "top|bottom", garmentIDs: ["top", "bottom"], action: .liked,
            context: StylingFeedbackContext(lifestyle: StylingLifestyleContext(occasion: "通勤")),
            occurredAt: now, confidence: 0.8
        )
        return try #require(JSONSerialization.jsonObject(with: JSONEncoder().encode(event)) as? [String: Any])
    }

    private func garmentPayload() throws -> [String: Any] {
        let garment = StylingGarment(id: "top", name: "衬衫", role: .top)
        return try #require(JSONSerialization.jsonObject(with: JSONEncoder().encode(garment)) as? [String: Any])
    }

    private func decodeEvent(_ payload: [String: Any]) throws -> StylingFeedbackEvent {
        try JSONDecoder().decode(StylingFeedbackEvent.self, from: JSONSerialization.data(withJSONObject: payload))
    }

    private func decodeGarment(_ payload: [String: Any]) throws -> StylingGarment {
        try JSONDecoder().decode(StylingGarment.self, from: JSONSerialization.data(withJSONObject: payload))
    }

    @Test func invalidNestedFeedbackEnumsFailDecoding() throws {
        var action = try eventPayload()
        action["action"] = "not-an-action"
        #expect(throws: (any Error).self) { try decodeEvent(action) }
        var target = try eventPayload()
        var nested = try #require(target["target"] as? [String: Any])
        nested["level"] = "not-a-target-level"
        target["target"] = nested
        #expect(throws: (any Error).self) { try decodeEvent(target) }
    }

    @Test func missingFeedbackIdentityFailsSemanticValidationAndMissingFieldsKeepNeutralDefaults() throws {
        for key in ["feedbackID", "userID", "candidateID", "outfitSignature", "garmentIDs"] {
            var payload = try eventPayload()
            payload.removeValue(forKey: key)
            #expect(!(try decodeEvent(payload).hasValidIdentity))
        }
        var action = try eventPayload()
        action.removeValue(forKey: "action")
        #expect(try decodeEvent(action).action == .skipped)
        var confidence = try eventPayload()
        confidence.removeValue(forKey: "confidence")
        #expect(try decodeEvent(confidence).confidence == 0)
        var date = try eventPayload()
        date.removeValue(forKey: "occurredAt")
        #expect(try decodeEvent(date).occurredAt == .distantPast)
    }

    @Test func garmentRequiredFieldsAndInvalidEnumsFailDecoding() throws {
        for key in ["id", "name", "role"] {
            var payload = try garmentPayload()
            payload.removeValue(forKey: key)
            #expect(throws: (any Error).self) { try decodeGarment(payload) }
        }
        var role = try garmentPayload(); role["role"] = "invalid-role"
        #expect(throws: (any Error).self) { try decodeGarment(role) }
        var availability = try garmentPayload(); availability["availability"] = "invalid-availability"
        #expect(throws: (any Error).self) { try decodeGarment(availability) }
        var fit = try garmentPayload(); fit["fitObservation"] = "invalid-fit-observation"
        #expect(throws: (any Error).self) { try decodeGarment(fit) }
    }

    @Test func missingGarmentDefaultsAndNumericClampingRemainStable() throws {
        var payload = try garmentPayload()
        payload.removeValue(forKey: "availability")
        payload.removeValue(forKey: "isOwned")
        payload.removeValue(forKey: "fitObservation")
        let decoded = try decodeGarment(payload)
        #expect(decoded.availability == .available)
        #expect(decoded.isOwned)
        #expect(decoded.fitObservation == .unknown)
        var bounded = try garmentPayload()
        bounded["formality"] = 100
        bounded["warmthLevel"] = -100
        let clamped = try decodeGarment(bounded)
        #expect(clamped.formality == 5)
        #expect(clamped.warmthLevel == 1)
    }

    @Test func nonFiniteFieldConfidenceDecodesToZero() throws {
        let garment = StylingGarment(id: "top", name: "衬衫", role: .top, fieldConfidence: ["vision": .infinity])
        let encoder = JSONEncoder()
        encoder.nonConformingFloatEncodingStrategy = .convertToString(positiveInfinity: "Infinity", negativeInfinity: "-Infinity", nan: "NaN")
        let decoder = JSONDecoder()
        decoder.nonConformingFloatDecodingStrategy = .convertFromString(positiveInfinity: "Infinity", negativeInfinity: "-Infinity", nan: "NaN")
        let decoded = try decoder.decode(StylingGarment.self, from: encoder.encode(garment))
        #expect(decoded.fieldConfidence["vision"] == 0)
    }
    @Test func feedbackTargetDecodingNormalizesBlankIdentifierAndAttribute() throws {
        var payload = try eventPayload()
        let target = try #require(payload["target"] as? [String: Any])
        var changed = target
        changed["identifier"] = "  \n "
        changed["attribute"] = " \t "
        let blankDecoded = try JSONDecoder().decode(
            StylingFeedbackTarget.self,
            from: JSONSerialization.data(withJSONObject: changed)
        )
        #expect(blankDecoded.identifier == nil)
        #expect(blankDecoded.attribute == nil)

        changed["identifier"] = "  Cityboy  "
        changed["attribute"] = " silhouette "
        let populatedDecoded = try JSONDecoder().decode(
            StylingFeedbackTarget.self,
            from: JSONSerialization.data(withJSONObject: changed)
        )
        #expect(populatedDecoded.identifier == "Cityboy")
        #expect(populatedDecoded.attribute == "silhouette")
    }

}
