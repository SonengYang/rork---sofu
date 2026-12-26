import Foundation

enum KnowledgeValidator {
    private struct RelationIdentity: Hashable {
        let targetLibrary: KnowledgeLibrary
        let targetID: String
        let relationType: String
    }

    static func validateRelations(snapshot: KnowledgeSnapshot) throws {
        var index: [String: KnowledgeLibrary] = [:]
        for item in snapshot.techniques { index[item.id] = .technique }
        for item in snapshot.accessories { index[item.id] = .accessory }
        for item in snapshot.anchors { index[item.id] = .anchor }

        let records: [(String, [KnowledgeRelation])] =
            snapshot.techniques.map { ($0.id, $0.metadata.relations) } +
            snapshot.accessories.map { ($0.id, $0.metadata.relations) } +
            snapshot.anchors.map { ($0.id, $0.metadata.relations) }

        for (sourceID, relations) in records {
            var seen = Set<RelationIdentity>()
            for relation in relations {
                let targetID = relation.targetID.trimmingCharacters(in: .whitespacesAndNewlines)
                let relationType = relation.relationType.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !targetID.isEmpty, targetID == relation.targetID,
                      !relationType.isEmpty, relationType == relation.relationType,
                      relation.strength.map({ $0.isFinite && (0.0...1.0).contains($0) }) ?? true
                else {
                    throw KnowledgeRegistryError.invalidRelation(sourceID: sourceID, targetID: relation.targetID)
                }
                let key = RelationIdentity(
                    targetLibrary: relation.targetLibrary,
                    targetID: targetID,
                    relationType: relationType
                )
                guard seen.insert(key).inserted else {
                    throw KnowledgeRegistryError.invalidRelation(sourceID: sourceID, targetID: targetID)
                }
                guard let actual = index[targetID] else {
                    throw KnowledgeRegistryError.missingRelationTarget(sourceID: sourceID, targetID: targetID)
                }
                guard actual == relation.targetLibrary else {
                    throw KnowledgeRegistryError.relationLibraryMismatch(
                        sourceID: sourceID, targetID: targetID,
                        expected: relation.targetLibrary, actual: actual
                    )
                }
            }
        }
    }
}
