import Foundation

enum StylingKnowledgeEvidenceBuilderError: Error, Equatable, Sendable {
    case emptyKnowledgeID
    case emptyDataVersion
    case emptyGarmentIDs
    case emptyObservedFacts
    case emptyObservedFact
    case duplicateGarmentID(String)
    case unknownGarment(String)
    case garmentNotEligible(String)
    case applicabilityMismatch(String)
    case invalidConfidence
}

/// Converts caller-supplied, already-observed links into traceable knowledge evidence.
/// It does not infer colors/materials/body facts, load a knowledge store, score a look, or rank it.
enum StylingKnowledgeEvidenceBuilder {
    static func stableEvidenceID(library: KnowledgeLibrary, knowledgeID: String, dataVersion: String) -> String {
        func component(_ value: String) -> String {
            value.isEmpty ? "N" : "S\(value.utf8.count):\(value)"
        }
        return "knowledge-v1-" + [library.rawValue, knowledgeID, dataVersion].map(component).joined()
    }

    static func build(
        metadata: KnowledgeEntryMetadata,
        relatedGarmentIDs: [String],
        garments: [StylingGarment],
        observedFacts: [String],
        dimension: StylingScoreDimension? = nil,
        confidence: Double = 0.7,
        explanation: String
    ) throws -> StylingKnowledgeMatchEvidence {
        guard confidence.isFinite, (0...1).contains(confidence) else {
            throw StylingKnowledgeEvidenceBuilderError.invalidConfidence
        }
        let normalizedKnowledgeID = metadata.id.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !normalizedKnowledgeID.isEmpty, normalizedKnowledgeID == metadata.id else {
            throw StylingKnowledgeEvidenceBuilderError.emptyKnowledgeID
        }
        guard !metadata.dataVersion.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            throw StylingKnowledgeEvidenceBuilderError.emptyDataVersion
        }
        guard !relatedGarmentIDs.isEmpty else { throw StylingKnowledgeEvidenceBuilderError.emptyGarmentIDs }
        guard !observedFacts.isEmpty else { throw StylingKnowledgeEvidenceBuilderError.emptyObservedFacts }
        let cleanObservedFacts = observedFacts.map {
            $0.trimmingCharacters(in: .whitespacesAndNewlines)
        }
        guard cleanObservedFacts.allSatisfy({ !$0.isEmpty }) else {
            throw StylingKnowledgeEvidenceBuilderError.emptyObservedFact
        }
        let garmentsByID = Dictionary(grouping: garments, by: \.id)
        var seen = Set<String>()
        for id in relatedGarmentIDs {
            guard seen.insert(id).inserted else { throw StylingKnowledgeEvidenceBuilderError.duplicateGarmentID(id) }
            let matches = garmentsByID[id] ?? []
            guard !matches.isEmpty else {
                throw StylingKnowledgeEvidenceBuilderError.unknownGarment(id)
            }
            guard matches.count == 1, let garment = matches.first else {
                throw StylingKnowledgeEvidenceBuilderError.duplicateGarmentID(id)
            }
            guard garment.isOwned && garment.isCategoryKnown && garment.availability == .available && !garment.isMutedByUser else {
                throw StylingKnowledgeEvidenceBuilderError.garmentNotEligible(id)
            }
            if !metadata.applicability.garmentRoles.isEmpty,
               !metadata.applicability.garmentRoles.contains(garment.role.rawValue) {
                throw StylingKnowledgeEvidenceBuilderError.applicabilityMismatch(id)
            }
        }
        let cleanExplanation = explanation.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleanExplanation.isEmpty else { throw StylingKnowledgeEvidenceBuilderError.emptyObservedFacts }
        let sortedIDs = relatedGarmentIDs.sorted()
        let reference = KnowledgeEvidenceReference(
            knowledgeID: metadata.id, library: metadata.library, dataVersion: metadata.dataVersion,
            relatedGarmentIDs: sortedIDs, observationIDs: cleanObservedFacts
        )
        return StylingKnowledgeMatchEvidence(
            id: stableEvidenceID(library: metadata.library, knowledgeID: metadata.id, dataVersion: metadata.dataVersion),
            reference: reference, dimension: dimension, confidence: confidence,
            observedFacts: cleanObservedFacts, explanation: cleanExplanation
        )
    }
}
