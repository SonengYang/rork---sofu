import Foundation

enum KnowledgeRegistryError: Error, Equatable, Sendable {
    case invalidManifest
    case emptyID(library: KnowledgeLibrary)
    case duplicateID(String)
    case wrongLibrary(id: String, expected: KnowledgeLibrary, actual: KnowledgeLibrary)
    case unsupportedSchemaVersion(id: String, expected: Int, actual: Int)
    case dataVersionMismatch(id: String, expected: String, actual: String)
    case invalidMetadata(id: String)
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
            techniques[item.id] = item
        }
        for item in snapshot.accessories {
            try Self.validate(item.metadata, expectedLibrary: .accessory, manifest: snapshot.manifest, allIDs: &allIDs)
            accessories[item.id] = item
        }
        for item in snapshot.anchors {
            try Self.validate(item.metadata, expectedLibrary: .anchor, manifest: snapshot.manifest, allIDs: &allIDs)
            anchors[item.id] = item
        }

        self.manifest = snapshot.manifest
        self.techniqueIndex = techniques
        self.accessoryIndex = accessories
        self.anchorIndex = anchors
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

    private static func validate(
        _ metadata: KnowledgeEntryMetadata,
        expectedLibrary: KnowledgeLibrary,
        manifest: KnowledgeManifest,
        allIDs: inout Set<String>
    ) throws {
        let id = metadata.id.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !id.isEmpty else { throw KnowledgeRegistryError.emptyID(library: expectedLibrary) }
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
