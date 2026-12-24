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
}
