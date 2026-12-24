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
