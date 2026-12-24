import Foundation

/// A traceable reference from an evaluation/reason to its source knowledge and actual items.
/// Empty garment IDs are representable at this model layer; evidence builders must only emit
/// item-linked evidence when the corresponding wardrobe items were actually observed.
struct KnowledgeEvidenceReference: Codable, Hashable, Sendable {
    var knowledgeID: String
    var library: KnowledgeLibrary
    var dataVersion: String
    var relatedGarmentIDs: [String]
    var observationIDs: [String]

    init(
        knowledgeID: String,
        library: KnowledgeLibrary,
        dataVersion: String,
        relatedGarmentIDs: [String],
        observationIDs: [String] = []
    ) {
        self.knowledgeID = knowledgeID
        self.library = library
        self.dataVersion = dataVersion
        self.relatedGarmentIDs = relatedGarmentIDs
        self.observationIDs = observationIDs
    }
}


/// A knowledge match is descriptive evidence, not a score or eligibility decision.
struct StylingKnowledgeMatchEvidence: Codable, Hashable, Sendable, Identifiable {
    var id: String
    var reference: KnowledgeEvidenceReference
    var dimension: StylingScoreDimension?
    var confidence: Double
    var observedFacts: [String]
    var explanation: String

    init(
        id: String,
        reference: KnowledgeEvidenceReference,
        dimension: StylingScoreDimension? = nil,
        confidence: Double,
        observedFacts: [String],
        explanation: String
    ) {
        self.id = id
        self.reference = reference
        self.dimension = dimension
        self.confidence = confidence.isFinite ? min(1, max(0, confidence)) : 0
        self.observedFacts = observedFacts
        self.explanation = explanation
    }
}
