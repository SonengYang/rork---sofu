import Foundation

enum KnowledgeRegistryError: Error, Equatable, Sendable {
    case invalidManifest
    case emptyID(library: KnowledgeLibrary)
    case duplicateID(String)
    case wrongLibrary(id: String, expected: KnowledgeLibrary, actual: KnowledgeLibrary)
    case unsupportedSchemaVersion(id: String, expected: Int, actual: Int)
    case dataVersionMismatch(id: String, expected: String, actual: String)
    case invalidMetadata(id: String)
    case invalidBusinessField(id: String, field: String)
    case missingRelationTarget(sourceID: String, targetID: String)
    case relationLibraryMismatch(sourceID: String, targetID: String, expected: KnowledgeLibrary, actual: KnowledgeLibrary)
    case invalidRelation(sourceID: String, targetID: String)
    case unknownKnowledgeSource(library: KnowledgeLibrary, id: String)
}

struct KnowledgeRegistry: KnowledgeProviding, Sendable {
    let manifest: KnowledgeManifest

    private let techniqueIndex: [String: TechniqueKnowledge]
    private let accessoryIndex: [String: AccessoryKnowledgeRule]
    private let anchorIndex: [String: StyleAnchorKnowledge]

    init(snapshot: KnowledgeSnapshot) throws {
        guard snapshot.manifest.manifestVersion > 0,
              !snapshot.manifest.releaseID.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              !snapshot.manifest.publishedAt.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        else {
            throw KnowledgeRegistryError.invalidManifest
        }

        var allIDs = Set<String>()
        var techniques: [String: TechniqueKnowledge] = [:]
        var accessories: [String: AccessoryKnowledgeRule] = [:]
        var anchors: [String: StyleAnchorKnowledge] = [:]

        for item in snapshot.techniques {
            try Self.validate(item.metadata, expectedLibrary: .technique, manifest: snapshot.manifest, allIDs: &allIDs)
            try Self.validateRequiredText(item.techniqueGroup, field: "techniqueGroup", id: item.id)
            try Self.validateRequiredText(item.how, field: "how", id: item.id)
            techniques[item.id] = item
        }
        for item in snapshot.accessories {
            try Self.validate(item.metadata, expectedLibrary: .accessory, manifest: snapshot.manifest, allIDs: &allIDs)
            try Self.validateRequiredText(item.suggestedType, field: "suggestedType", id: item.id)
            guard !item.triggerCondition.isEmpty else {
                throw KnowledgeRegistryError.invalidBusinessField(id: item.id, field: "triggerCondition")
            }
            for (field, value) in item.triggerCondition {
                guard !field.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
                    throw KnowledgeRegistryError.invalidBusinessField(id: item.id, field: "triggerCondition")
                }
                do {
                    _ = try LegacyAccessoryConditionParser.alternatives(for: value, field: field)
                } catch {
                    throw KnowledgeRegistryError.invalidBusinessField(id: item.id, field: "triggerCondition")
                }
            }
            accessories[item.id] = item
        }
        for item in snapshot.anchors {
            try Self.validate(item.metadata, expectedLibrary: .anchor, manifest: snapshot.manifest, allIDs: &allIDs)
            try Self.validateRequiredText(item.tips, field: "tips", id: item.id)
            for (index, slot) in item.slots.enumerated() {
                try Self.validateRequiredText(slot.slot, field: "slots[\(index)].slot", id: item.id)
                try Self.validateRequiredText(slot.type, field: "slots[\(index)].type", id: item.id)
                try Self.validateRequiredText(slot.color, field: "slots[\(index)].color", id: item.id)
                try Self.validateRequiredText(slot.fit, field: "slots[\(index)].fit", id: item.id)
            }
            anchors[item.id] = item
        }

        try KnowledgeValidator.validateRelations(snapshot: snapshot)

        self.manifest = snapshot.manifest
        self.techniqueIndex = techniques
        self.accessoryIndex = accessories
        self.anchorIndex = anchors
    }

    /// Returns the currently registered snapshot without changing registry state.
    func knowledgeSnapshot() -> KnowledgeSnapshot {
        KnowledgeSnapshot(
            manifest: manifest,
            techniques: techniques(),
            accessories: accessories(),
            anchors: anchors()
        )
    }

    func techniques() -> [TechniqueKnowledge] {
        techniqueIndex.values.sorted { $0.id < $1.id }
    }

    /// Legacy accessory ordering is retained: priority descending, then stable ID ascending.
    func accessories() -> [AccessoryKnowledgeRule] {
        accessoryIndex.values.sorted {
            if $0.priorityLevel != $1.priorityLevel {
                return $0.priorityLevel > $1.priorityLevel
            }
            return $0.id < $1.id
        }
    }

    func anchors() -> [StyleAnchorKnowledge] {
        anchorIndex.values.sorted { $0.id < $1.id }
    }

    func technique(id: String) -> TechniqueKnowledge? { techniqueIndex[id] }
    func accessory(id: String) -> AccessoryKnowledgeRule? { accessoryIndex[id] }
    func anchor(id: String) -> StyleAnchorKnowledge? { anchorIndex[id] }

    // MARK: - Additive open retrieval

    /// Context changes ranking only. Every technique remains searchable.
    func searchTechniques(context: KnowledgeRetrievalContext) -> [KnowledgeSearchResult<TechniqueKnowledge>] {
        techniques().map { item in
            KnowledgeSearchResult(
                item: item,
                preferenceScore: Self.preferenceScore(item.metadata, context: context),
                applicabilityScore: Self.applicabilityScore(item.metadata, context: context)
            )
        }.sorted {
            if $0.applicabilityScore != $1.applicabilityScore { return $0.applicabilityScore > $1.applicabilityScore }
            if $0.preferenceScore != $1.preferenceScore { return $0.preferenceScore > $1.preferenceScore }
            return $0.item.id < $1.item.id
        }
    }

    /// Preference signals are metadata only; legacy priority/ID order remains authoritative.
    func searchAccessories(context: KnowledgeRetrievalContext) -> [KnowledgeSearchResult<AccessoryKnowledgeRule>] {
        accessories().map { item in
            KnowledgeSearchResult(
                item: item,
                preferenceScore: Self.preferenceScore(item.metadata, context: context),
                applicabilityScore: Self.applicabilityScore(item.metadata, context: context)
            )
        }
    }

    /// Context changes ranking only. Every anchor remains searchable, including other styles.
    func searchAnchors(context: KnowledgeRetrievalContext) -> [KnowledgeSearchResult<StyleAnchorKnowledge>] {
        anchors().map { item in
            KnowledgeSearchResult(
                item: item,
                preferenceScore: Self.preferenceScore(item.metadata, context: context),
                applicabilityScore: Self.applicabilityScore(item.metadata, context: context)
            )
        }.sorted {
            if $0.applicabilityScore != $1.applicabilityScore { return $0.applicabilityScore > $1.applicabilityScore }
            if $0.preferenceScore != $1.preferenceScore { return $0.preferenceScore > $1.preferenceScore }
            return $0.item.id < $1.item.id
        }
    }

    func related(to sourceID: String, in library: KnowledgeLibrary) throws -> [KnowledgeSearchHit] {
        guard let source = metadata(id: sourceID, in: library) else {
            throw KnowledgeRegistryError.unknownKnowledgeSource(library: library, id: sourceID)
        }
        return source.relations.sorted {
            if $0.relationType != $1.relationType { return $0.relationType < $1.relationType }
            if $0.targetLibrary.rawValue != $1.targetLibrary.rawValue {
                return $0.targetLibrary.rawValue < $1.targetLibrary.rawValue
            }
            return $0.targetID < $1.targetID
        }.compactMap { relation in
            hit(id: relation.targetID, in: relation.targetLibrary)
        }
    }

    private func metadata(id: String, in library: KnowledgeLibrary) -> KnowledgeEntryMetadata? {
        switch library {
        case .technique: techniqueIndex[id]?.metadata
        case .accessory: accessoryIndex[id]?.metadata
        case .anchor: anchorIndex[id]?.metadata
        }
    }

    private func hit(id: String, in library: KnowledgeLibrary) -> KnowledgeSearchHit? {
        switch library {
        case .technique: techniqueIndex[id].map(KnowledgeSearchHit.technique)
        case .accessory: accessoryIndex[id].map(KnowledgeSearchHit.accessory)
        case .anchor: anchorIndex[id].map(KnowledgeSearchHit.anchor)
        }
    }

    private static func preferenceScore(_ metadata: KnowledgeEntryMetadata, context: KnowledgeRetrievalContext) -> Int {
        Set(metadata.applicability.styleExpressions).intersection(context.preferredStyleExpressions).count
    }

    private static func applicabilityScore(_ metadata: KnowledgeEntryMetadata, context: KnowledgeRetrievalContext) -> Int {
        let applicability = metadata.applicability
        return Set(applicability.scenes).intersection(context.scenes).count * 8
            + Set(applicability.garmentRoles).intersection(context.garmentRoles).count * 4
            + Set(applicability.bodyConditions).intersection(context.bodyConditions).count * 2
            + Set(applicability.materialConditions).intersection(context.materials).count
            + Set(applicability.colorConditions).intersection(context.colors).count
    }

    private static func validateRequiredText(_ value: String, field: String, id: String) throws {
        guard !value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            throw KnowledgeRegistryError.invalidBusinessField(id: id, field: field)
        }
    }

    private static func validate(
        _ metadata: KnowledgeEntryMetadata,
        expectedLibrary: KnowledgeLibrary,
        manifest: KnowledgeManifest,
        allIDs: inout Set<String>
    ) throws {
        let id = metadata.id.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !id.isEmpty else { throw KnowledgeRegistryError.emptyID(library: expectedLibrary) }
        guard id == metadata.id else {
            throw KnowledgeRegistryError.invalidMetadata(id: metadata.id)
        }
        guard metadata.library == expectedLibrary else {
            throw KnowledgeRegistryError.wrongLibrary(id: metadata.id, expected: expectedLibrary, actual: metadata.library)
        }
        guard allIDs.insert(id).inserted else {
            throw KnowledgeRegistryError.duplicateID(id)
        }
        guard metadata.schemaVersion > 0,
              !metadata.dataVersion.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              !metadata.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              !metadata.category.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              !metadata.provenance.source.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        else {
            throw KnowledgeRegistryError.invalidMetadata(id: metadata.id)
        }

        for (index, condition) in metadata.applicability.customConditions.enumerated() {
            try Self.validateRequiredText(
                condition.field,
                field: "applicability.customConditions[\(index)].field",
                id: metadata.id
            )
        }

        let expectedVersion = manifest.libraries.version(for: expectedLibrary)
        guard metadata.schemaVersion == expectedVersion.schemaVersion else {
            throw KnowledgeRegistryError.unsupportedSchemaVersion(
                id: metadata.id,
                expected: expectedVersion.schemaVersion,
                actual: metadata.schemaVersion
            )
        }
        guard metadata.dataVersion == expectedVersion.dataVersion else {
            throw KnowledgeRegistryError.dataVersionMismatch(
                id: metadata.id,
                expected: expectedVersion.dataVersion,
                actual: metadata.dataVersion
            )
        }
    }
}
