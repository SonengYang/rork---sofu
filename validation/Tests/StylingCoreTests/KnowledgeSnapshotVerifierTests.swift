import Foundation
import Testing
@testable import StylingCore

struct KnowledgeSnapshotVerifierTests {
    private func snapshot() throws -> KnowledgeSnapshot {
        let libraries = KnowledgeLibraryVersions(
            techniques: KnowledgeLibraryVersion(schemaVersion: 1, dataVersion: "1.0", contentHash: "legacy-tech"),
            accessories: KnowledgeLibraryVersion(schemaVersion: 1, dataVersion: "1.0", contentHash: "legacy-accessory"),
            anchors: KnowledgeLibraryVersion(schemaVersion: 1, dataVersion: "1.0", contentHash: "legacy-anchor")
        )
        let manifest = KnowledgeManifest(manifestVersion: 1, releaseID: "synthetic-release",
            publishedAt: "2026-12-24T00:00:00Z", libraries: libraries)
        return KnowledgeSnapshot(manifest: manifest)
    }

    private func preparedSnapshot() throws -> (KnowledgeSnapshot, [KnowledgeSourceDescriptor]) {
        var value = try snapshot()
        let updated = "2026-12-24T00:00:00Z"
        let descriptors = try KnowledgeLibrary.allCases.map { library -> KnowledgeSourceDescriptor in
            let digest = try KnowledgeSnapshotVerifier.contentDigest(for: library, snapshot: value)
            let descriptor = KnowledgeSourceDescriptor(sourceID: "fixture-\(library.rawValue)", library: library,
                schemaVersion: 1, dataVersion: "1.0", recordCount: 0, contentDigest: digest, updatedAt: updated)
            switch library {
            case .technique:
                value.manifest.libraries.techniques.recordCount = 0
                value.manifest.libraries.techniques.contentDigest = digest
                value.manifest.libraries.techniques.updatedAt = updated
            case .accessory:
                value.manifest.libraries.accessories.recordCount = 0
                value.manifest.libraries.accessories.contentDigest = digest
                value.manifest.libraries.accessories.updatedAt = updated
            case .anchor:
                value.manifest.libraries.anchors.recordCount = 0
                value.manifest.libraries.anchors.contentDigest = digest
                value.manifest.libraries.anchors.updatedAt = updated
            }
            return descriptor
        }
        // Recompute after all manifest metadata is populated; record bodies are unchanged.
        return (value, descriptors)
    }

    @Test func syntheticSnapshotPassesDigestCountAndVersionVerification() throws {
        let (value, descriptors) = try preparedSnapshot()
        #expect(throws: Never.self) { try KnowledgeSnapshotVerifier.verify(snapshot: value, descriptors: descriptors) }
        let data = try JSONEncoder().encode(value)
        let registry = try KnowledgeLoader.loadVerified(from: data, descriptors: descriptors)
        #expect(registry.techniques().isEmpty)
        #expect(registry.accessories().isEmpty)
        #expect(registry.anchors().isEmpty)
    }

    @Test func missingOrDuplicateDescriptorsFailExplicitly() throws {
        let (value, descriptors) = try preparedSnapshot()
        #expect(throws: KnowledgeSnapshotVerificationError.missingDescriptor(.anchor)) {
            try KnowledgeSnapshotVerifier.verify(snapshot: value, descriptors: Array(descriptors.dropLast()))
        }
        #expect(throws: KnowledgeSnapshotVerificationError.duplicateDescriptor(.technique)) {
            try KnowledgeSnapshotVerifier.verify(snapshot: value, descriptors: descriptors + [descriptors[0]])
        }
    }

    @Test func recordCountAndDigestMismatchFailExplicitly() throws {
        var (value, descriptors) = try preparedSnapshot()
        descriptors[0].recordCount = 1
        #expect(throws: KnowledgeSnapshotVerificationError.manifestMismatch(.technique)) {
            try KnowledgeSnapshotVerifier.verify(snapshot: value, descriptors: descriptors)
        }
        descriptors[0].recordCount = 0
        descriptors[0].contentDigest = String(repeating: "0", count: 64)
        value.manifest.libraries.techniques.contentDigest = descriptors[0].contentDigest
        #expect(throws: KnowledgeSnapshotVerificationError.digestMismatch(.technique, expected: descriptors[0].contentDigest, actual: try KnowledgeSnapshotVerifier.contentDigest(for: .technique, snapshot: value))) {
            try KnowledgeSnapshotVerifier.verify(snapshot: value, descriptors: descriptors)
        }
    }

    @Test func legacyManifestPayloadStillDecodesButCannotUseVerifiedPath() throws {
        let (value, descriptors) = try preparedSnapshot()
        var object = try #require(JSONSerialization.jsonObject(with: JSONEncoder().encode(value)) as? [String: Any])
        var libraries = try #require(object["manifest"] as? [String: Any])
        var versions = try #require(libraries["libraries"] as? [String: Any])
        for key in ["techniques", "accessories", "anchors"] {
            var entry = try #require(versions[key] as? [String: Any])
            entry.removeValue(forKey: "recordCount")
            entry.removeValue(forKey: "contentDigest")
            entry.removeValue(forKey: "updatedAt")
            versions[key] = entry
        }
        libraries["libraries"] = versions
        object["manifest"] = libraries
        let legacyData = try JSONSerialization.data(withJSONObject: object)
        #expect(throws: Never.self) { _ = try KnowledgeLoader.decodeSnapshot(from: legacyData) }
        #expect(throws: KnowledgeSnapshotVerificationError.manifestMetadataMissing(.technique)) {
            try KnowledgeLoader.loadVerified(from: legacyData, descriptors: descriptors)
        }
    }

    @Test func versionPolicyAllowsUpgradeAndIndependentLibraryUpdates() throws {
        let current = KnowledgeSourceDescriptor(sourceID: "old", library: .technique, schemaVersion: 1,
            dataVersion: "1.2", recordCount: 0, contentDigest: String(repeating: "a", count: 64), updatedAt: "old")
        var proposed = current
        proposed.dataVersion = "1.3"
        proposed.contentDigest = String(repeating: "b", count: 64)
        #expect(try KnowledgeVersionPolicy.evaluate(current: current, proposed: proposed, supportedSchemaVersion: 1) == .install)
        proposed.dataVersion = "1.2.0"
        proposed.contentDigest = String(repeating: "a", count: 64)
        #expect(try KnowledgeVersionPolicy.evaluate(current: current, proposed: proposed, supportedSchemaVersion: 1) == .unchanged)
        proposed.contentDigest = String(repeating: "c", count: 64)
        #expect(throws: KnowledgeVersionPolicyError.sameVersionContentConflict(version: "1.2.0")) {
            try KnowledgeVersionPolicy.evaluate(current: current, proposed: proposed, supportedSchemaVersion: 1)
        }
        proposed.dataVersion = "1.1"
        #expect(throws: KnowledgeVersionPolicyError.downgrade(current: "1.2", proposed: "1.1")) {
            try KnowledgeVersionPolicy.evaluate(current: current, proposed: proposed, supportedSchemaVersion: 1)
        }
    }

    @Test func unsupportedSchemaAndMalformedVersionAreRejected() throws {
        let proposed = KnowledgeSourceDescriptor(sourceID: "new", library: .anchor, schemaVersion: 2,
            dataVersion: "2.0", recordCount: 0, contentDigest: String(repeating: "a", count: 64), updatedAt: "now")
        #expect(throws: KnowledgeVersionPolicyError.schemaMismatch(expected: 1, actual: 2)) {
            try KnowledgeVersionPolicy.evaluate(current: nil, proposed: proposed, supportedSchemaVersion: 1)
        }
        var malformed = proposed
        malformed.schemaVersion = 1
        malformed.dataVersion = "latest"
        #expect(throws: KnowledgeVersionPolicyError.invalidVersion("latest")) {
            try KnowledgeVersionPolicy.evaluate(current: nil, proposed: malformed, supportedSchemaVersion: 1)
        }
    }
}


extension KnowledgeSnapshotVerifierTests {
    @Test func actualRecordCountMismatchFailsClosedForEachKnowledgeLibrary() throws {
        let baseSnapshot = try snapshot()
        let updatedAt = "2026-12-24T00:00:00Z"

        func metadata(_ library: KnowledgeLibrary, _ id: String) -> KnowledgeEntryMetadata {
            KnowledgeEntryMetadata(
                id: id, library: library, schemaVersion: 1, dataVersion: "1.0",
                name: id, category: "fixture",
                provenance: KnowledgeProvenance(source: "synthetic-test")
            )
        }

        let complete = KnowledgeSnapshot(
            manifest: baseSnapshot.manifest,
            techniques: [
                TechniqueKnowledge(metadata: metadata(.technique, "technique-1"),
                    techniqueGroup: "layering", how: "fixture")
            ],
            accessories: [
                AccessoryKnowledgeRule(metadata: metadata(.accessory, "accessory-1"),
                    triggerCondition: [:], suggestedType: "scarf", priorityLevel: 1)
            ],
            anchors: [
                StyleAnchorKnowledge(metadata: metadata(.anchor, "anchor-1"), tips: "fixture")
            ]
        )

        var prepared = complete
        var descriptors: [KnowledgeSourceDescriptor] = []
        for library in KnowledgeLibrary.allCases {
            let digest = try KnowledgeSnapshotVerifier.contentDigest(for: library, snapshot: complete)
            descriptors.append(KnowledgeSourceDescriptor(
                sourceID: "fixture-\(library.rawValue)", library: library,
                schemaVersion: 1, dataVersion: "1.0", recordCount: 1,
                contentDigest: digest, updatedAt: updatedAt
            ))
            switch library {
            case .technique:
                prepared.manifest.libraries.techniques.recordCount = 1
                prepared.manifest.libraries.techniques.contentDigest = digest
                prepared.manifest.libraries.techniques.updatedAt = updatedAt
            case .accessory:
                prepared.manifest.libraries.accessories.recordCount = 1
                prepared.manifest.libraries.accessories.contentDigest = digest
                prepared.manifest.libraries.accessories.updatedAt = updatedAt
            case .anchor:
                prepared.manifest.libraries.anchors.recordCount = 1
                prepared.manifest.libraries.anchors.contentDigest = digest
                prepared.manifest.libraries.anchors.updatedAt = updatedAt
            }
        }

        for library in KnowledgeLibrary.allCases {
            var mismatched = prepared
            switch library {
            case .technique: mismatched.techniques = []
            case .accessory: mismatched.accessories = []
            case .anchor: mismatched.anchors = []
            }
            #expect(throws: KnowledgeSnapshotVerificationError.recordCountMismatch(
                library, expected: 1, actual: 0
            )) {
                try KnowledgeSnapshotVerifier.verify(snapshot: mismatched, descriptors: descriptors)
            }
        }
    }
}


extension KnowledgeSnapshotVerifierTests {
    @Test func descriptorInvalidFieldMatrixIsRejected() throws {
        let (value, descriptors) = try preparedSnapshot()
        for field in ["emptySource", "blankSource", "zeroSchema", "emptyVersion", "blankVersion",
                      "negativeCount", "shortDigest", "nonHexDigest", "emptyUpdatedAt", "blankUpdatedAt"] {
            var invalid = descriptors[0]
            switch field {
            case "emptySource": invalid.sourceID = ""
            case "blankSource": invalid.sourceID = "  "
            case "zeroSchema": invalid.schemaVersion = 0
            case "emptyVersion": invalid.dataVersion = ""
            case "blankVersion": invalid.dataVersion = " "
            case "negativeCount": invalid.recordCount = -1
            case "shortDigest": invalid.contentDigest = "abc"
            case "nonHexDigest": invalid.contentDigest = String(repeating: "g", count: 64)
            case "emptyUpdatedAt": invalid.updatedAt = ""
            case "blankUpdatedAt": invalid.updatedAt = " "
            default: break
            }
            var candidates = descriptors
            candidates[0] = invalid
            #expect(throws: KnowledgeSnapshotVerificationError.invalidDescriptor(.technique)) {
                try KnowledgeSnapshotVerifier.verify(snapshot: value, descriptors: candidates)
            }
        }
    }

    @Test func manifestDescriptorFieldMismatchesAreRejectedIndividually() throws {
        let (base, descriptors) = try preparedSnapshot()
        for field in ["schema", "version", "count", "digest", "updatedAt"] {
            var value = base
            switch field {
            case "schema": value.manifest.libraries.techniques.schemaVersion = 2
            case "version": value.manifest.libraries.techniques.dataVersion = "1.1"
            case "count": value.manifest.libraries.techniques.recordCount = 1
            case "digest": value.manifest.libraries.techniques.contentDigest = String(repeating: "b", count: 64)
            case "updatedAt": value.manifest.libraries.techniques.updatedAt = "different"
            default: break
            }
            #expect(throws: KnowledgeSnapshotVerificationError.manifestMismatch(.technique)) {
                try KnowledgeSnapshotVerifier.verify(snapshot: value, descriptors: descriptors)
            }
        }
    }

    @Test func contentDigestIsStableAcrossLibraryInputReorderingAndTracksContent() throws {
        let base = try snapshot()
        func metadata(_ library: KnowledgeLibrary, _ id: String) -> KnowledgeEntryMetadata {
            KnowledgeEntryMetadata(id: id, library: library, schemaVersion: 1, dataVersion: "1.0",
                name: id, category: "fixture", provenance: KnowledgeProvenance(source: "test"))
        }
        var value = KnowledgeSnapshot(
            manifest: base.manifest,
            techniques: [
                TechniqueKnowledge(metadata: metadata(.technique, "tech-a"), techniqueGroup: "a", how: "a"),
                TechniqueKnowledge(metadata: metadata(.technique, "tech-b"), techniqueGroup: "b", how: "b"),
                TechniqueKnowledge(metadata: metadata(.technique, "tech-c"), techniqueGroup: "c", how: "c")
            ],
            accessories: [
                AccessoryKnowledgeRule(metadata: metadata(.accessory, "acc-a"), triggerCondition: ["x": "a"], suggestedType: "a", priorityLevel: 2),
                AccessoryKnowledgeRule(metadata: metadata(.accessory, "acc-b"), triggerCondition: ["x": "b"], suggestedType: "b", priorityLevel: 2),
                AccessoryKnowledgeRule(metadata: metadata(.accessory, "acc-c"), triggerCondition: ["x": "c"], suggestedType: "c", priorityLevel: 5)
            ],
            anchors: [
                StyleAnchorKnowledge(metadata: metadata(.anchor, "anchor-a"), tips: "a"),
                StyleAnchorKnowledge(metadata: metadata(.anchor, "anchor-b"), tips: "b")
            ]
        )
        var original: [KnowledgeLibrary: String] = [:]
        for library in KnowledgeLibrary.allCases {
            original[library] = try KnowledgeSnapshotVerifier.contentDigest(for: library, snapshot: value)
            switch library {
            case .technique: value.techniques.reverse()
            case .accessory: value.accessories.reverse()
            case .anchor: value.anchors.reverse()
            }
            #expect(try KnowledgeSnapshotVerifier.contentDigest(for: library, snapshot: value) == original[library])
        }
        let beforeChange = try KnowledgeSnapshotVerifier.contentDigest(for: .technique, snapshot: value)
        value.techniques[0].how = "changed"
        #expect(try KnowledgeSnapshotVerifier.contentDigest(for: .technique, snapshot: value) != beforeChange)
    }

    @Test func dottedVersionComparisonUsesNumericComponentsAndTrailingZeroFill() throws {
        let digest = String(repeating: "a", count: 64)
        func descriptor(_ version: String) -> KnowledgeSourceDescriptor {
            KnowledgeSourceDescriptor(sourceID: "fixture", library: .technique, schemaVersion: 1,
                dataVersion: version, recordCount: 0, contentDigest: digest, updatedAt: "now")
        }
        for pair in [("1.2", "1.2.0"), ("1.2.0", "1.2.0.0"), ("01.002", "1.2")] {
            #expect(try KnowledgeVersionPolicy.evaluate(
                current: descriptor(pair.0), proposed: descriptor(pair.1), supportedSchemaVersion: 1
            ) == .unchanged)
        }
        #expect(try KnowledgeVersionPolicy.evaluate(
            current: descriptor("1.2"), proposed: descriptor("1.2.1"), supportedSchemaVersion: 1
        ) == .install)
    }

    @Test func malformedDottedVersionsAreRejectedForCurrentAndProposed() throws {
        let digest = String(repeating: "a", count: 64)
        func descriptor(_ version: String) -> KnowledgeSourceDescriptor {
            KnowledgeSourceDescriptor(sourceID: "fixture", library: .technique, schemaVersion: 1,
                dataVersion: version, recordCount: 0, contentDigest: digest, updatedAt: "now")
        }
        for version in ["1..2", ".1", "1.", "18446744073709551616", "-1", ""] {
            #expect(throws: KnowledgeVersionPolicyError.invalidVersion(version)) {
                try KnowledgeVersionPolicy.evaluate(current: nil, proposed: descriptor(version), supportedSchemaVersion: 1)
            }
            #expect(throws: KnowledgeVersionPolicyError.invalidVersion(version)) {
                try KnowledgeVersionPolicy.evaluate(current: descriptor(version), proposed: descriptor("1.0"), supportedSchemaVersion: 1)
            }
        }
    }
}


extension KnowledgeSnapshotVerifierTests {
    @Test func everyLibraryRequiresExactlyOneDescriptor() throws {
        let (value, descriptors) = try preparedSnapshot()
        for library in KnowledgeLibrary.allCases {
            let missing = descriptors.filter { $0.library != library }
            #expect(throws: KnowledgeSnapshotVerificationError.missingDescriptor(library)) {
                try KnowledgeSnapshotVerifier.verify(snapshot: value, descriptors: missing)
            }
            let existing = try #require(descriptors.first { $0.library == library })
            #expect(throws: KnowledgeSnapshotVerificationError.duplicateDescriptor(library)) {
                try KnowledgeSnapshotVerifier.verify(snapshot: value, descriptors: descriptors + [existing])
            }
        }
    }
}
