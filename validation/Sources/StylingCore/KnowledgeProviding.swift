import Foundation

/// Read-only, concurrency-safe access to a validated knowledge snapshot.
/// Implementations must not infer user identity from style anchors.
protocol KnowledgeProviding: Sendable {
    var manifest: KnowledgeManifest { get }
    func techniques() -> [TechniqueKnowledge]
    func accessories() -> [AccessoryKnowledgeRule]
    func anchors() -> [StyleAnchorKnowledge]
    func technique(id: String) -> TechniqueKnowledge?
    func accessory(id: String) -> AccessoryKnowledgeRule?
    func anchor(id: String) -> StyleAnchorKnowledge?
}
