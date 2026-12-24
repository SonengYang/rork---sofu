import Foundation

/// Explicit opt-in facade for loading only snapshots that pass B5 verification.
enum KnowledgeVerifiedSnapshotLoader {
    static func load(from data: Data, descriptors: [KnowledgeSourceDescriptor]) throws -> KnowledgeRegistry {
        try KnowledgeLoader.loadVerified(from: data, descriptors: descriptors)
    }
}
