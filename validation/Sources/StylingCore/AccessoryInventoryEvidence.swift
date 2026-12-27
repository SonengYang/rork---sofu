import Foundation

/// Evidence kinds keep inventory presence, wishlist signals and verified absence distinct.
enum AccessoryInventoryEvidenceKind: String, Codable, CaseIterable, Hashable, Sendable {
    case inventoryPresent
    case wishlistSignal
    case inventoryAbsent
    case indeterminate
}

/// Stable reference to one coverage fact. References never use array offsets.
struct AccessoryInventoryCoverageReference: Codable, Hashable, Sendable, Identifiable {
    var coverageEvidenceID: String
    var source: String
    var confirmationState: String
    var statement: String
    var scope: String

    var id: String { coverageEvidenceID }
}

/// Independent inventory evidence. It is not a KnowledgeEvidence or recommendation reason.
struct AccessoryInventoryEvidence: Codable, Hashable, Sendable, Identifiable {
    var id: String
    var ruleID: String
    var dataVersion: String
    var ruleProvenance: KnowledgeProvenance
    var triggerCondition: [String: String]
    var suggestedType: String
    var matchedKind: StylingAccessoryKind?
    var matchedGarmentIDs: [String]
    var coverageReferences: [AccessoryInventoryCoverageReference]
    var assessmentState: AccessoryInventoryState
    var evidenceKind: AccessoryInventoryEvidenceKind

    init(
        id: String,
        ruleID: String,
        dataVersion: String,
        ruleProvenance: KnowledgeProvenance,
        triggerCondition: [String: String],
        suggestedType: String,
        matchedKind: StylingAccessoryKind?,
        matchedGarmentIDs: [String],
        coverageReferences: [AccessoryInventoryCoverageReference],
        assessmentState: AccessoryInventoryState,
        evidenceKind: AccessoryInventoryEvidenceKind
    ) {
        self.id = id
        self.ruleID = ruleID
        self.dataVersion = dataVersion
        self.ruleProvenance = ruleProvenance
        self.triggerCondition = triggerCondition
        self.suggestedType = suggestedType
        self.matchedKind = matchedKind
        self.matchedGarmentIDs = matchedGarmentIDs.sorted()
        self.coverageReferences = coverageReferences.sorted { $0.coverageEvidenceID < $1.coverageEvidenceID }
        self.assessmentState = assessmentState
        self.evidenceKind = evidenceKind
    }

    private enum CodingKeys: String, CodingKey {
        case id, ruleID, dataVersion, ruleProvenance, triggerCondition, suggestedType
        case matchedKind, matchedGarmentIDs, coverageReferences, assessmentState, evidenceKind
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.init(
            id: try container.decode(String.self, forKey: .id),
            ruleID: try container.decode(String.self, forKey: .ruleID),
            dataVersion: try container.decode(String.self, forKey: .dataVersion),
            ruleProvenance: try container.decode(KnowledgeProvenance.self, forKey: .ruleProvenance),
            triggerCondition: try container.decode([String: String].self, forKey: .triggerCondition),
            suggestedType: try container.decode(String.self, forKey: .suggestedType),
            matchedKind: try container.decodeIfPresent(StylingAccessoryKind.self, forKey: .matchedKind),
            matchedGarmentIDs: try container.decode([String].self, forKey: .matchedGarmentIDs),
            coverageReferences: try container.decode([AccessoryInventoryCoverageReference].self, forKey: .coverageReferences),
            assessmentState: try container.decode(AccessoryInventoryState.self, forKey: .assessmentState),
            evidenceKind: try container.decode(AccessoryInventoryEvidenceKind.self, forKey: .evidenceKind)
        )
    }
}

enum AccessoryInventoryEvidenceBuilderError: Error, Equatable, Sendable {
    case missingRegistryRule(String)
    case assessmentRuleMismatch(String)
    case invalidRuleDataVersion(String)
}

/// Builds an independent, read-only evidence trail from Advisor assessments and registered rule metadata.
enum AccessoryInventoryEvidenceBuilder {
    static func build(
        assessments: [AccessoryInventoryAssessment],
        rules: [AccessoryKnowledgeRule]
    ) throws -> [AccessoryInventoryEvidence] {
        try assessments.map { assessment in
            guard let rule = rules.first(where: { $0.id == assessment.ruleID }) else {
                throw AccessoryInventoryEvidenceBuilderError.missingRegistryRule(assessment.ruleID)
            }
            guard !rule.metadata.dataVersion.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
                throw AccessoryInventoryEvidenceBuilderError.invalidRuleDataVersion(assessment.ruleID)
            }
            guard rule.metadata.provenance == assessment.ruleProvenance,
                  rule.triggerCondition == assessment.triggerCondition,
                  rule.suggestedType == assessment.suggestedType else {
                throw AccessoryInventoryEvidenceBuilderError.assessmentRuleMismatch(assessment.ruleID)
            }

            let classifiedKind = AccessoryInventoryClassifier.kind(forSuggestedType: rule.suggestedType)
            let kindMatchesRule = classifiedKind == assessment.matchedKind
            let references = assessment.coverage.evidence.compactMap { item -> AccessoryInventoryCoverageReference? in
                guard let id = item.id?.trimmingCharacters(in: .whitespacesAndNewlines), !id.isEmpty else {
                    return nil
                }
                return AccessoryInventoryCoverageReference(
                    coverageEvidenceID: id,
                    source: item.source,
                    confirmationState: item.confirmationState,
                    statement: item.statement,
                    scope: assessment.coverage.scope
                )
            }
            let coverageIDs = references.map(\.coverageEvidenceID)
            let hasCompleteCoverageReferences = references.count == assessment.coverage.evidence.count
                && Set(coverageIDs).count == coverageIDs.count

            let absenceIsVerified = assessment.state == .missing
                && assessment.coverage.isVerifiedComplete
                && assessment.matchedKind != nil
                && kindMatchesRule
                && assessment.matchedGarmentIDs.isEmpty
                && assessment.ambiguousGarmentIDs.isEmpty
                && hasCompleteCoverageReferences

            let outputState: AccessoryInventoryState
            let kind: AccessoryInventoryEvidenceKind
            switch assessment.state {
            case .availableToTry, .ownedButUnavailable:
                outputState = assessment.state
                kind = .inventoryPresent
            case .wishlistOnly:
                outputState = .wishlistOnly
                kind = .wishlistSignal
            case .missing where absenceIsVerified:
                outputState = .missing
                kind = .inventoryAbsent
            case .missing, .unknown:
                outputState = .unknown
                kind = .indeterminate
            }

            return AccessoryInventoryEvidence(
                id: "accessory-inventory:\(assessment.ruleID):\(rule.metadata.dataVersion):\(kind.rawValue)",
                ruleID: assessment.ruleID,
                dataVersion: rule.metadata.dataVersion,
                ruleProvenance: rule.metadata.provenance,
                triggerCondition: rule.triggerCondition,
                suggestedType: rule.suggestedType,
                matchedKind: assessment.matchedKind,
                matchedGarmentIDs: assessment.matchedGarmentIDs,
                coverageReferences: references,
                assessmentState: outputState,
                evidenceKind: kind
            )
        }
    }
}
