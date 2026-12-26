import Foundation
import Testing
@testable import StylingCore

struct KnowledgeLoaderTests {
    private func snapshot() -> KnowledgeSnapshot {
        let anchor = StyleAnchorKnowledge(
            metadata: KnowledgeEntryMetadata(id: "anchor-load-1", library: .anchor, schemaVersion: 1,
                dataVersion: "1.0", name: "自然风格", category: "风格", provenance: KnowledgeProvenance(source: "fixture")),
            tips: "保持材质层次。"
        )
        let accessory = AccessoryKnowledgeRule(
            metadata: KnowledgeEntryMetadata(id: "accessory-load-1", library: .accessory, schemaVersion: 1,
                dataVersion: "1.0", name: "耳饰建议", category: "配饰",
                relations: [KnowledgeRelation(targetLibrary: .anchor, targetID: "anchor-load-1", relationType: "complements", strength: 0.8)],
                provenance: KnowledgeProvenance(source: "fixture")),
            triggerCondition: ["scene": "通勤"], suggestedType: "耳饰", priorityLevel: 3
        )
        let technique = TechniqueKnowledge(
            metadata: KnowledgeEntryMetadata(id: "technique-load-1", library: .technique, schemaVersion: 1,
                dataVersion: "1.0", name: "色彩呼应", category: "色彩",
                applicability: KnowledgeApplicability(scenes: ["通勤"], styleExpressions: ["极简"]),
                provenance: KnowledgeProvenance(source: "fixture")),
            techniqueGroup: "color", how: "通过配饰呼应上衣颜色。"
        )
        let manifest = KnowledgeManifest(manifestVersion: 1, releaseID: "fixture-release", publishedAt: "2026-12-24",
            libraries: KnowledgeLibraryVersions(
                techniques: KnowledgeLibraryVersion(schemaVersion: 1, dataVersion: "1.0", contentHash: "t"),
                accessories: KnowledgeLibraryVersion(schemaVersion: 1, dataVersion: "1.0", contentHash: "a"),
                anchors: KnowledgeLibraryVersion(schemaVersion: 1, dataVersion: "1.0", contentHash: "n")
            ))
        return KnowledgeSnapshot(manifest: manifest, techniques: [technique], accessories: [accessory], anchors: [anchor])
    }

    @Test func loaderRegistersAllThreeLibrariesAndPreservesPermanentIDs() throws {
        let data = try JSONEncoder().encode(snapshot())
        let registry = try KnowledgeLoader.load(from: data)
        #expect(registry.technique(id: "technique-load-1")?.id == "technique-load-1")
        #expect(registry.accessory(id: "accessory-load-1")?.id == "accessory-load-1")
        #expect(registry.anchor(id: "anchor-load-1")?.id == "anchor-load-1")
        #expect(registry.techniques().count == 1)
        #expect(registry.accessories().count == 1)
        #expect(registry.anchors().count == 1)
    }

    @Test func malformedPayloadFailsExplicitly() {
        #expect(throws: KnowledgeLoaderError.decodingFailed) {
            try KnowledgeLoader.load(from: Data("{not-json}".utf8))
        }
    }

    @Test func missingRelationTargetRejectsEntireSnapshot() throws {
        var value = snapshot()
        value.accessories[0].metadata.relations = [
            KnowledgeRelation(targetLibrary: .anchor, targetID: "missing-anchor", relationType: "related")
        ]
        let data = try JSONEncoder().encode(value)
        #expect(throws: KnowledgeRegistryError.missingRelationTarget(sourceID: "accessory-load-1", targetID: "missing-anchor")) {
            try KnowledgeLoader.load(from: data)
        }
    }

    @Test func relationLibraryMismatchFailsExplicitly() throws {
        var value = snapshot()
        value.accessories[0].metadata.relations = [
            KnowledgeRelation(targetLibrary: .technique, targetID: "anchor-load-1", relationType: "related")
        ]
        #expect(throws: KnowledgeRegistryError.relationLibraryMismatch(
            sourceID: "accessory-load-1", targetID: "anchor-load-1", expected: .technique, actual: .anchor
        )) {
            try KnowledgeRegistry(snapshot: value)
        }
    }

    @Test func invalidRelationMetadataFailsExplicitly() throws {
        var value = snapshot()
        value.accessories[0].metadata.relations = [
            KnowledgeRelation(targetLibrary: .anchor, targetID: "anchor-load-1", relationType: " ", strength: 1.5)
        ]
        #expect(throws: KnowledgeRegistryError.invalidRelation(sourceID: "accessory-load-1", targetID: "anchor-load-1")) {
            try KnowledgeRegistry(snapshot: value)
        }
    }
}


extension KnowledgeLoaderTests {
    @Test func relationStrengthFiniteRangeBoundariesAreEnforced() throws {
        for strength in [0.0, 1.0] {
            var value = snapshot()
            value.accessories[0].metadata.relations = [
                KnowledgeRelation(targetLibrary: .anchor, targetID: "anchor-load-1", relationType: "related", strength: strength)
            ]
            #expect(throws: Never.self) { try KnowledgeRegistry(snapshot: value) }
        }
        for strength in [Double.nan, Double.infinity, -Double.infinity, -0.001, 1.001] {
            var value = snapshot()
            value.accessories[0].metadata.relations = [
                KnowledgeRelation(targetLibrary: .anchor, targetID: "anchor-load-1", relationType: "related", strength: strength)
            ]
            #expect(throws: KnowledgeRegistryError.invalidRelation(sourceID: "accessory-load-1", targetID: "anchor-load-1")) {
                try KnowledgeRegistry(snapshot: value)
            }
        }
    }

    @Test func loaderRejectsDecodableSnapshotsWithInvalidRegistryData() throws {
        var invalidMetadata = snapshot()
        invalidMetadata.techniques[0].metadata.name = " "
        let metadataData = try JSONEncoder().encode(invalidMetadata)
        #expect(throws: KnowledgeRegistryError.invalidMetadata(id: "technique-load-1")) {
            try KnowledgeLoader.load(from: metadataData)
        }

        var invalidRelation = snapshot()
        invalidRelation.accessories[0].metadata.relations = [
            KnowledgeRelation(targetLibrary: .anchor, targetID: "missing-anchor", relationType: "related")
        ]
        let relationData = try JSONEncoder().encode(invalidRelation)
        #expect(throws: KnowledgeRegistryError.missingRelationTarget(sourceID: "accessory-load-1", targetID: "missing-anchor")) {
            try KnowledgeLoader.load(from: relationData)
        }

        var duplicateID = snapshot()
        duplicateID.anchors[0].metadata.id = "technique-load-1"
        let duplicateData = try JSONEncoder().encode(duplicateID)
        #expect(throws: KnowledgeRegistryError.duplicateID("technique-load-1")) {
            try KnowledgeLoader.load(from: duplicateData)
        }
    }

    @Test func verifiedLoaderRunsRegistryValidationAfterDigestVerification() throws {
        var value = snapshot()
        value.techniques[0].metadata.name = ""
        let updatedAt = "2026-12-24T00:00:00Z"
        var descriptors: [KnowledgeSourceDescriptor] = []
        for library in KnowledgeLibrary.allCases {
            let digest = try KnowledgeSnapshotVerifier.contentDigest(for: library, snapshot: value)
            descriptors.append(KnowledgeSourceDescriptor(
                sourceID: "fixture-\(library.rawValue)", library: library, schemaVersion: 1,
                dataVersion: "1.0", recordCount: 1, contentDigest: digest, updatedAt: updatedAt
            ))
            switch library {
            case .technique:
                value.manifest.libraries.techniques.recordCount = 1
                value.manifest.libraries.techniques.contentDigest = digest
                value.manifest.libraries.techniques.updatedAt = updatedAt
            case .accessory:
                value.manifest.libraries.accessories.recordCount = 1
                value.manifest.libraries.accessories.contentDigest = digest
                value.manifest.libraries.accessories.updatedAt = updatedAt
            case .anchor:
                value.manifest.libraries.anchors.recordCount = 1
                value.manifest.libraries.anchors.contentDigest = digest
                value.manifest.libraries.anchors.updatedAt = updatedAt
            }
        }
        let data = try JSONEncoder().encode(value)
        #expect(throws: KnowledgeRegistryError.invalidMetadata(id: "technique-load-1")) {
            try KnowledgeLoader.loadVerified(from: data, descriptors: descriptors)
        }
    }
}
