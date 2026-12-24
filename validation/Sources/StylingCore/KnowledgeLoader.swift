import Foundation

enum KnowledgeLoaderError: Error, Equatable, Sendable {
    case decodingFailed
}

/// Loads only explicitly supplied data; it never locates production files or accesses a network.
enum KnowledgeLoader {
    static func decodeSnapshot(from data: Data) throws -> KnowledgeSnapshot {
        do {
            return try JSONDecoder().decode(KnowledgeSnapshot.self, from: data)
        } catch {
            throw KnowledgeLoaderError.decodingFailed
        }
    }

    static func load(from data: Data) throws -> KnowledgeRegistry {
        try KnowledgeRegistry(snapshot: decodeSnapshot(from: data))
    }

    /// Explicit opt-in verified path. The legacy load(from:) path remains unchanged.
    static func loadVerified(
        from data: Data,
        descriptors: [KnowledgeSourceDescriptor]
    ) throws -> KnowledgeRegistry {
        let snapshot = try decodeSnapshot(from: data)
        try KnowledgeSnapshotVerifier.verify(snapshot: snapshot, descriptors: descriptors)
        return try KnowledgeRegistry(snapshot: snapshot)
    }
}
