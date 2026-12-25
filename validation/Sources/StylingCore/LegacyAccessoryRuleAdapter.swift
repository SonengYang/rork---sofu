import Foundation

enum LegacyAccessoryRuleAdapterError: Error, Equatable, Sendable {
    case missingStableID
    case nonCanonicalID
    case invalidRequiredField(String)
    case emptyCondition
    case emptyConditionField
    case emptyConditionValue(field: String)
}

/// The legacy trigger dictionary is retained verbatim in AccessoryKnowledgeRule.
/// Matching semantics are exposed separately: dictionary keys are AND; comma- and pipe-separated
/// alternatives within one value are OR. Comparisons remain exact after whitespace trimming.
enum LegacyAccessoryConditionParser {
    static func alternatives(for rawValue: String, field: String) throws -> [String] {
        let values = rawValue.split(omittingEmptySubsequences: false, whereSeparator: { $0 == "," || $0 == "|" })
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
        guard !values.isEmpty else {
            throw LegacyAccessoryRuleAdapterError.emptyConditionValue(field: field)
        }
        guard values.allSatisfy({ !$0.isEmpty }) else {
            throw LegacyAccessoryRuleAdapterError.emptyConditionValue(field: field)
        }
        return values
    }

    static func matches(
        triggerCondition: [String: String],
        observedValues: [String: String]
    ) throws -> Bool {
        guard !triggerCondition.isEmpty else {
            throw LegacyAccessoryRuleAdapterError.emptyCondition
        }
        for (field, rawExpected) in triggerCondition {
            let key = field.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !key.isEmpty else { throw LegacyAccessoryRuleAdapterError.emptyConditionField }
            let expected = try alternatives(for: rawExpected, field: key)
            guard let rawObserved = observedValues[key] else {
                return false
            }
            let observed = rawObserved.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !observed.isEmpty, expected.contains(observed) else {
                return false
            }
        }
        return true
    }
}

struct LegacyAccessoryRuleRecord: Sendable {
    let id: String
    let name: String
    let category: String
    let description: String
    let tags: [String]
    let triggerCondition: [String: String]
    let suggestedType: String
    let priorityLevel: Int
    let absenceTips: [String]
    let visualObservations: [String]
    let expectedEffects: [String]
    let imagePromptModifier: String?
    let applicability: KnowledgeApplicability
    let relations: [KnowledgeRelation]
    let provenance: KnowledgeProvenance
}

enum LegacyAccessoryRuleAdapter {
    static func adapt(
        _ record: LegacyAccessoryRuleRecord,
        schemaVersion: Int,
        dataVersion: String
    ) throws -> AccessoryKnowledgeRule {
        let normalizedID = record.id.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !normalizedID.isEmpty else { throw LegacyAccessoryRuleAdapterError.missingStableID }
        guard normalizedID == record.id else { throw LegacyAccessoryRuleAdapterError.nonCanonicalID }
        let id = record.id
        try require(record.name, field: "name")
        try require(record.category, field: "category")
        try require(record.suggestedType, field: "suggestedType")
        try require(record.provenance.source, field: "provenance.source")
        guard schemaVersion > 0 else {
            throw LegacyAccessoryRuleAdapterError.invalidRequiredField("schemaVersion")
        }
        try require(dataVersion, field: "dataVersion")
        guard !record.triggerCondition.isEmpty else {
            throw LegacyAccessoryRuleAdapterError.emptyCondition
        }
        for (field, value) in record.triggerCondition {
            guard !field.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
                throw LegacyAccessoryRuleAdapterError.emptyConditionField
            }
            _ = try LegacyAccessoryConditionParser.alternatives(for: value, field: field)
        }

        let metadata = KnowledgeEntryMetadata(
            id: id,
            library: .accessory,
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
        return AccessoryKnowledgeRule(
            metadata: metadata,
            triggerCondition: record.triggerCondition,
            suggestedType: record.suggestedType,
            priorityLevel: record.priorityLevel,
            absenceTips: record.absenceTips,
            visualObservations: record.visualObservations,
            expectedEffects: record.expectedEffects,
            imagePromptModifier: record.imagePromptModifier
        )
    }

    /// Preserves the legacy ordering contract: priority descending, then stable ID ascending.
    static func ordered(_ rules: [AccessoryKnowledgeRule]) -> [AccessoryKnowledgeRule] {
        rules.sorted {
            if $0.priorityLevel != $1.priorityLevel {
                return $0.priorityLevel > $1.priorityLevel
            }
            return $0.id < $1.id
        }
    }

    private static func require(_ value: String, field: String) throws {
        guard !value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            throw LegacyAccessoryRuleAdapterError.invalidRequiredField(field)
        }
    }
}
