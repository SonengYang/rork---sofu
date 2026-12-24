import Foundation

/// Identifies one library payload within a published knowledge release.
struct KnowledgeSourceDescriptor: Codable, Hashable, Sendable {
    var sourceID: String
    var library: KnowledgeLibrary
    var schemaVersion: Int
    var dataVersion: String
    var recordCount: Int
    var contentDigest: String
    var updatedAt: String

    init(
        sourceID: String,
        library: KnowledgeLibrary,
        schemaVersion: Int,
        dataVersion: String,
        recordCount: Int,
        contentDigest: String,
        updatedAt: String
    ) {
        self.sourceID = sourceID
        self.library = library
        self.schemaVersion = schemaVersion
        self.dataVersion = dataVersion
        self.recordCount = recordCount
        self.contentDigest = contentDigest
        self.updatedAt = updatedAt
    }
}
