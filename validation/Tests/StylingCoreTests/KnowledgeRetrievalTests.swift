import Foundation
import Testing
@testable import StylingCore

struct KnowledgeRetrievalTests {
    private func registry() throws -> KnowledgeRegistry {
        let techniques = [
            TechniqueKnowledge(metadata: KnowledgeEntryMetadata(id: "technique-a", library: .technique, schemaVersion: 1,
                dataVersion: "1", name: "比例技巧", category: "廓形",
                applicability: KnowledgeApplicability(scenes: ["通勤"], styleExpressions: ["极简"]),
                provenance: KnowledgeProvenance(source: "fixture")), techniqueGroup: "shape", how: "建立比例。"),
            TechniqueKnowledge(metadata: KnowledgeEntryMetadata(id: "technique-b", library: .technique, schemaVersion: 1,
                dataVersion: "1", name: "层次技巧", category: "层次",
                applicability: KnowledgeApplicability(scenes: ["周末"], styleExpressions: ["复古"]),
                provenance: KnowledgeProvenance(source: "fixture")), techniqueGroup: "layering", how: "增加层次。")
        ]
        let accessories = [
            AccessoryKnowledgeRule(metadata: KnowledgeEntryMetadata(id: "accessory-z", library: .accessory, schemaVersion: 1,
                dataVersion: "1", name: "耳饰Z", category: "配饰", provenance: KnowledgeProvenance(source: "fixture")),
                triggerCondition: ["scene": "通勤"], suggestedType: "耳饰", priorityLevel: 2),
            AccessoryKnowledgeRule(metadata: KnowledgeEntryMetadata(id: "accessory-a", library: .accessory, schemaVersion: 1,
                dataVersion: "1", name: "包A", category: "配饰", provenance: KnowledgeProvenance(source: "fixture")),
                triggerCondition: ["scene": "周末"], suggestedType: "包", priorityLevel: 2),
            AccessoryKnowledgeRule(metadata: KnowledgeEntryMetadata(id: "accessory-high", library: .accessory, schemaVersion: 1,
                dataVersion: "1", name: "腰带", category: "配饰", provenance: KnowledgeProvenance(source: "fixture")),
                triggerCondition: ["scene": "日常"], suggestedType: "腰带", priorityLevel: 9)
        ]
        let anchors = [
            StyleAnchorKnowledge(metadata: KnowledgeEntryMetadata(id: "anchor-minimal", library: .anchor, schemaVersion: 1,
                dataVersion: "1", name: "极简参考", category: "风格",
                applicability: KnowledgeApplicability(styleExpressions: ["极简"]), provenance: KnowledgeProvenance(source: "fixture")),
                tips: "简洁。"),
            StyleAnchorKnowledge(metadata: KnowledgeEntryMetadata(id: "anchor-bohemian", library: .anchor, schemaVersion: 1,
                dataVersion: "1", name: "波西米亚参考", category: "风格",
                applicability: KnowledgeApplicability(styleExpressions: ["波西米亚"]), provenance: KnowledgeProvenance(source: "fixture")),
                tips: "自由层次。")
        ]
        let manifest = KnowledgeManifest(manifestVersion: 1, releaseID: "retrieval-fixture", publishedAt: "2026-12-24",
            libraries: KnowledgeLibraryVersions(
                techniques: KnowledgeLibraryVersion(schemaVersion: 1, dataVersion: "1", contentHash: "t"),
                accessories: KnowledgeLibraryVersion(schemaVersion: 1, dataVersion: "1", contentHash: "a"),
                anchors: KnowledgeLibraryVersion(schemaVersion: 1, dataVersion: "1", contentHash: "n")))
        return try KnowledgeRegistry(snapshot: KnowledgeSnapshot(manifest: manifest, techniques: techniques, accessories: accessories, anchors: anchors))
    }

    @Test func preferredStyleChangesRankingWithoutFilteringOtherAnchors() throws {
        let results = try registry().searchAnchors(context: KnowledgeRetrievalContext(preferredStyleExpressions: ["极简"]))
        #expect(results.count == 2)
        #expect(results.first?.item.id == "anchor-minimal")
        #expect(results.map(\.item.id).contains("anchor-bohemian"))
        #expect(results.first?.preferenceScore == 1)
        #expect(results.last?.preferenceScore == 0)
    }

    @Test func sceneContextRanksWithoutNarrowingTechniqueLibrary() throws {
        let results = try registry().searchTechniques(context: KnowledgeRetrievalContext(scenes: ["通勤"]))
        #expect(results.count == 2)
        #expect(results.map(\.item.id) == ["technique-a", "technique-b"])
        #expect(results.first?.applicabilityScore == 8)
    }

    @Test func accessorySearchPreservesPriorityAndStableIDOrder() throws {
        let results = try registry().searchAccessories(context: KnowledgeRetrievalContext(preferredStyleExpressions: ["unused"]))
        #expect(results.map(\.item.id) == ["accessory-high", "accessory-a", "accessory-z"])
        #expect(results.map(\.item.priorityLevel) == [9, 2, 2])
    }

    @Test func emptyContextReturnsEveryRecordInStableOrder() throws {
        let value = try registry()
        #expect(value.searchTechniques(context: KnowledgeRetrievalContext()).map(\.item.id) == ["technique-a", "technique-b"])
        #expect(value.searchAccessories(context: KnowledgeRetrievalContext()).map(\.item.id) == ["accessory-high", "accessory-a", "accessory-z"])
        #expect(value.searchAnchors(context: KnowledgeRetrievalContext()).map(\.item.id) == ["anchor-bohemian", "anchor-minimal"])
    }

    @Test func relatedKnowledgeReturnsExactTargetsInStableOrder() throws {
        let base = try registry()
        let source = TechniqueKnowledge(metadata: KnowledgeEntryMetadata(
            id: "technique-source", library: .technique, schemaVersion: 1, dataVersion: "1",
            name: "源技巧", category: "技巧",
            relations: [
                KnowledgeRelation(targetLibrary: .anchor, targetID: "anchor-minimal", relationType: "expands"),
                KnowledgeRelation(targetLibrary: .accessory, targetID: "accessory-a", relationType: "complements")
            ], provenance: KnowledgeProvenance(source: "fixture")), techniqueGroup: "source", how: "source")
        let value = try KnowledgeRegistry(snapshot: KnowledgeSnapshot(
            manifest: base.manifest, techniques: base.techniques() + [source],
            accessories: base.accessories(), anchors: base.anchors()))
        let related = try value.related(to: "technique-source", in: .technique)
        #expect(related.map(\.id) == ["accessory-a", "anchor-minimal"])
        #expect(related.map(\.library) == [.accessory, .anchor])
    }

    @Test func unknownSourceThrowsInsteadOfReturningEmptySuccess() throws {
        #expect(throws: KnowledgeRegistryError.unknownKnowledgeSource(library: .anchor, id: "missing")) {
            try registry().related(to: "missing", in: .anchor)
        }
    }
}
