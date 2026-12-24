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

    // Additive open-retrieval API. Context changes ranking only and never filters records.
    func searchTechniques(context: KnowledgeRetrievalContext) -> [KnowledgeSearchResult<TechniqueKnowledge>]
    func searchAccessories(context: KnowledgeRetrievalContext) -> [KnowledgeSearchResult<AccessoryKnowledgeRule>]
    func searchAnchors(context: KnowledgeRetrievalContext) -> [KnowledgeSearchResult<StyleAnchorKnowledge>]
    func related(to sourceID: String, in library: KnowledgeLibrary) throws -> [KnowledgeSearchHit]
}

struct KnowledgeRetrievalContext: Sendable, Hashable {
    var scenes: [String]
    var garmentRoles: [String]
    var bodyConditions: [String]
    var materials: [String]
    var colors: [String]
    var preferredStyleExpressions: [String]

    init(
        scenes: [String] = [],
        garmentRoles: [String] = [],
        bodyConditions: [String] = [],
        materials: [String] = [],
        colors: [String] = [],
        preferredStyleExpressions: [String] = []
    ) {
        self.scenes = scenes
        self.garmentRoles = garmentRoles
        self.bodyConditions = bodyConditions
        self.materials = materials
        self.colors = colors
        self.preferredStyleExpressions = preferredStyleExpressions
    }
}

struct KnowledgeSearchResult<Item: Sendable>: Sendable {
    let item: Item
    let preferenceScore: Int
    let applicabilityScore: Int
}

enum KnowledgeSearchHit: Sendable {
    case technique(TechniqueKnowledge)
    case accessory(AccessoryKnowledgeRule)
    case anchor(StyleAnchorKnowledge)

    var id: String {
        switch self {
        case .technique(let item): item.id
        case .accessory(let item): item.id
        case .anchor(let item): item.id
        }
    }

    var library: KnowledgeLibrary {
        switch self {
        case .technique: .technique
        case .accessory: .accessory
        case .anchor: .anchor
        }
    }
}


extension KnowledgeProviding {
    /// Additive snapshot view. Existing providers inherit this implementation;
    /// it does not change their normal loading or retrieval path.
    func knowledgeSnapshot() -> KnowledgeSnapshot {
        KnowledgeSnapshot(
            manifest: manifest,
            techniques: techniques(),
            accessories: accessories(),
            anchors: anchors()
        )
    }
}
