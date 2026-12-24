import Foundation
import Testing
@testable import StylingCore

struct KnowledgeManifestTests {
    @Test func optionalReleaseMetadataRoundTrips() throws {
        let version = KnowledgeLibraryVersion(schemaVersion: 1, dataVersion: "2.1", contentHash: "legacy",
            recordCount: 12, contentDigest: String(repeating: "a", count: 64), updatedAt: "2026-12-24T00:00:00Z")
        let manifest = KnowledgeManifest(manifestVersion: 1, releaseID: "synthetic", publishedAt: "2026-12-24",
            libraries: KnowledgeLibraryVersions(techniques: version, accessories: version, anchors: version))
        let decoded = try JSONDecoder().decode(KnowledgeManifest.self, from: JSONEncoder().encode(manifest))
        #expect(decoded.libraries.techniques.recordCount == 12)
        #expect(decoded.libraries.techniques.contentDigest == String(repeating: "a", count: 64))
        #expect(decoded.libraries.anchors.updatedAt == "2026-12-24T00:00:00Z")
    }

    @Test func legacyManifestWithoutNewMetadataStillDecodes() throws {
        let legacy = """
        {"manifestVersion":1,"releaseID":"legacy","publishedAt":"2026-12-24","libraries":{
          "techniques":{"schemaVersion":1,"dataVersion":"1.0","contentHash":"old-t"},
          "accessories":{"schemaVersion":1,"dataVersion":"1.0","contentHash":"old-a"},
          "anchors":{"schemaVersion":1,"dataVersion":"1.0","contentHash":"old-n"}
        }}
        """
        let decoded = try JSONDecoder().decode(KnowledgeManifest.self, from: Data(legacy.utf8))
        #expect(decoded.libraries.techniques.recordCount == nil)
        #expect(decoded.libraries.techniques.contentDigest == nil)
        #expect(decoded.libraries.anchors.contentHash == "old-n")
    }

    @Test func requiredManifestFieldsRemainRequired() {
        let malformed = Data(#"{"manifestVersion":1,"releaseID":"missing-libraries","publishedAt":"today"}"#.utf8)
        #expect(throws: DecodingError.self) { try JSONDecoder().decode(KnowledgeManifest.self, from: malformed) }
    }
}
