import Foundation

enum LegacyStyleAnchorAdapterError: Error, Equatable, Sendable {
    case missingStableID
    case nonCanonicalID
    case invalidRequiredField(String)
    case unsupportedLegacyStyleItemsFormat
    case invalidStructuredPayload
}

struct LegacyStyleAnchorRecord: Codable, Sendable {
    let id: String
    let anchorHash: String?
    let gender: String?
    let category: String
    let scene: [String]
    let bodyType: [String]?
    let designParams: [String: String]
    let slots: [LegacyStyleAnchorSlot]
    let tips: String
}

struct LegacyStyleAnchorSlot: Codable, Sendable {
    let slot: String
    let type: String
    let color: String
    let fit: String
}

enum LegacyStyleAnchorAdapter {
    /// Rejects the historical free-form style + items payload before decoding.
    /// Unknown or incomplete structured fields are errors rather than guessed mappings.
    static func decodeStructuredRecord(from data: Data) throws -> LegacyStyleAnchorRecord {
        let raw: Any
        do {
            raw = try JSONSerialization.jsonObject(with: data)
        } catch {
            throw LegacyStyleAnchorAdapterError.invalidStructuredPayload
        }
        guard let object = raw as? [String: Any] else {
            throw LegacyStyleAnchorAdapterError.invalidStructuredPayload
        }
        if object["style"] != nil || object["items"] != nil {
            throw LegacyStyleAnchorAdapterError.unsupportedLegacyStyleItemsFormat
        }
        do {
            return try JSONDecoder().decode(LegacyStyleAnchorRecord.self, from: data)
        } catch {
            throw LegacyStyleAnchorAdapterError.invalidStructuredPayload
        }
    }

    static func adapt(
        _ record: LegacyStyleAnchorRecord,
        schemaVersion: Int,
        dataVersion: String,
        provenance: KnowledgeProvenance
    ) throws -> StyleAnchorKnowledge {
        let normalizedID = record.id.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !normalizedID.isEmpty else { throw LegacyStyleAnchorAdapterError.missingStableID }
        guard normalizedID == record.id else { throw LegacyStyleAnchorAdapterError.nonCanonicalID }
        let id = record.id
        try require(record.category, field: "category")
        try require(record.tips, field: "tips")
        try require(provenance.source, field: "provenance.source")
        guard schemaVersion > 0 else {
            throw LegacyStyleAnchorAdapterError.invalidRequiredField("schemaVersion")
        }
        try require(dataVersion, field: "dataVersion")
        for (index, slot) in record.slots.enumerated() {
            try require(slot.slot, field: "slots[\(index)].slot")
            try require(slot.type, field: "slots[\(index)].type")
            try require(slot.color, field: "slots[\(index)].color")
            try require(slot.fit, field: "slots[\(index)].fit")
        }

        let metadata = KnowledgeEntryMetadata(
            id: id,
            library: .anchor,
            schemaVersion: schemaVersion,
            dataVersion: dataVersion,
            name: record.category,
            category: record.category,
            description: record.tips,
            applicability: KnowledgeApplicability(
                scenes: record.scene,
                bodyConditions: record.bodyType ?? []
            ),
            provenance: provenance
        )
        return StyleAnchorKnowledge(
            metadata: metadata,
            anchorHash: record.anchorHash,
            gender: record.gender,
            scene: record.scene,
            bodyType: record.bodyType ?? [],
            designParams: record.designParams,
            slots: record.slots.map {
                KnowledgeAnchorSlot(slot: $0.slot, type: $0.type, color: $0.color, fit: $0.fit)
            },
            tips: record.tips
        )
    }

    private static func require(_ value: String, field: String) throws {
        guard !value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            throw LegacyStyleAnchorAdapterError.invalidRequiredField(field)
        }
    }
}
