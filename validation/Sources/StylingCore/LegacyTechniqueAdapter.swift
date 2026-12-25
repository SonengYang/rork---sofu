import Foundation

enum LegacyTechniqueAdapterError: Error, Equatable, Sendable {
    case missingStableID
    case nonCanonicalID
    case invalidRequiredField(String)
}

/// Explicit legacy projection. The caller must provide the permanent source ID;
/// this adapter never manufactures an identity from position or runtime state.
struct LegacyTechniqueRecord: Sendable {
    let id: String
    let name: String
    let category: String
    let techniqueGroup: String
    let how: String
    let description: String
    let tags: [String]
    let applicableGarmentRoles: [String]
    let visualObservations: [String]
    let expectedEffects: [String]
    let limitations: [String]
    let examples: [String]
    let applicability: KnowledgeApplicability
    let relations: [KnowledgeRelation]
    let provenance: KnowledgeProvenance
}

enum LegacyTechniqueAdapter {
    static func adapt(
        _ record: LegacyTechniqueRecord,
        schemaVersion: Int,
        dataVersion: String
    ) throws -> TechniqueKnowledge {
        let normalizedID = record.id.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !normalizedID.isEmpty else { throw LegacyTechniqueAdapterError.missingStableID }
        guard normalizedID == record.id else { throw LegacyTechniqueAdapterError.nonCanonicalID }
        let id = record.id
        try require(record.name, field: "name")
        try require(record.category, field: "category")
        try require(record.techniqueGroup, field: "techniqueGroup")
        try require(record.how, field: "how")
        try require(record.provenance.source, field: "provenance.source")
        guard schemaVersion > 0 else {
            throw LegacyTechniqueAdapterError.invalidRequiredField("schemaVersion")
        }
        try require(dataVersion, field: "dataVersion")

        let metadata = KnowledgeEntryMetadata(
            id: id,
            library: .technique,
            schemaVersion: schemaVersion,
            dataVersion: dataVersion,
            name: record.name,
            category: record.category,
            description: record.description,
            tags: record.tags,
            applicability: record.applicability,
            relations: record.relations,
            provenance: record.provenance
        )
        return TechniqueKnowledge(
            metadata: metadata,
            techniqueGroup: record.techniqueGroup,
            how: record.how,
            applicableGarmentRoles: record.applicableGarmentRoles,
            visualObservations: record.visualObservations,
            expectedEffects: record.expectedEffects,
            limitations: record.limitations,
            examples: record.examples
        )
    }

    private static func require(_ value: String, field: String) throws {
        guard !value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            throw LegacyTechniqueAdapterError.invalidRequiredField(field)
        }
    }
}
