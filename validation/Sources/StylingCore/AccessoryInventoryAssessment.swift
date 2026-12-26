import Foundation

enum AccessoryInventoryState: String, Codable, CaseIterable, Sendable {
    case availableToTry
    case ownedButUnavailable
    case wishlistOnly
    case missing
    case unknown
}

enum AccessoryInventoryCoverageState: String, Codable, CaseIterable, Sendable {
    case complete
    case incomplete
    case unknown
}

/// A coverage fact is retained with its source, confirmation state and the inventory records it covers.
struct AccessoryInventoryCoverageEvidence: Codable, Hashable, Sendable {
    var id: String?
    var source: String
    var statement: String
    var confirmationState: String
    var garmentIDs: [String]

    init(
        source: String,
        statement: String,
        confirmationState: String,
        garmentIDs: [String] = [],
        id: String? = nil
    ) {
        self.id = id
        self.source = source
        self.statement = statement
        self.confirmationState = confirmationState
        self.garmentIDs = garmentIDs
    }
}

/// Coverage is explicit input, never inferred from the number of projected garments.
struct AccessoryInventoryCoverage: Codable, Hashable, Sendable {
    var state: AccessoryInventoryCoverageState
    var scope: String
    var evidence: [AccessoryInventoryCoverageEvidence]

    init(
        state: AccessoryInventoryCoverageState,
        scope: String,
        evidence: [AccessoryInventoryCoverageEvidence] = []
    ) {
        self.state = state
        self.scope = scope
        self.evidence = evidence
    }

    var isVerifiedComplete: Bool {
        let evidenceIDs = evidence.compactMap {
            $0.id?.trimmingCharacters(in: .whitespacesAndNewlines)
        }
        return state == .complete
            && !scope.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && !evidence.isEmpty
            && evidenceIDs.count == evidence.count
            && evidenceIDs.allSatisfy { !$0.isEmpty }
            && Set(evidenceIDs).count == evidenceIDs.count
            && evidence.allSatisfy {
                !$0.source.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                    && !$0.statement.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                    && $0.confirmationState == "manually_confirmed"
            }
    }
}

/// Read-only result. It retains the exact rule, coverage and garment evidence used for the decision.
struct AccessoryInventoryAssessment: Codable, Hashable, Sendable, Identifiable {
    var id: String { ruleID }
    var ruleID: String
    var suggestedType: String
    var matchedKind: StylingAccessoryKind?
    var state: AccessoryInventoryState
    var matchedGarmentIDs: [String]
    var ambiguousGarmentIDs: [String]
    var unavailableReasons: [String]
    var unknownReasons: [String]
    var triggerCondition: [String: String]
    var ruleProvenance: KnowledgeProvenance
    var coverage: AccessoryInventoryCoverage
    var garmentEvidence: [StylingAttributeEvidence]

    init(
        ruleID: String,
        suggestedType: String,
        matchedKind: StylingAccessoryKind?,
        state: AccessoryInventoryState,
        matchedGarmentIDs: [String] = [],
        ambiguousGarmentIDs: [String] = [],
        unavailableReasons: [String] = [],
        unknownReasons: [String] = [],
        triggerCondition: [String: String],
        ruleProvenance: KnowledgeProvenance,
        coverage: AccessoryInventoryCoverage,
        garmentEvidence: [StylingAttributeEvidence] = []
    ) {
        self.ruleID = ruleID
        self.suggestedType = suggestedType
        self.matchedKind = matchedKind
        self.state = state
        self.matchedGarmentIDs = matchedGarmentIDs.sorted()
        self.ambiguousGarmentIDs = ambiguousGarmentIDs.sorted()
        self.unavailableReasons = unavailableReasons.sorted()
        self.unknownReasons = unknownReasons.sorted()
        self.triggerCondition = triggerCondition
        self.ruleProvenance = ruleProvenance
        self.coverage = coverage
        self.garmentEvidence = garmentEvidence
    }

    private enum CodingKeys: String, CodingKey {
        case ruleID, suggestedType, matchedKind, state, matchedGarmentIDs
        case ambiguousGarmentIDs, unavailableReasons, unknownReasons
        case triggerCondition, ruleProvenance, coverage, garmentEvidence
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.init(
            ruleID: try container.decode(String.self, forKey: .ruleID),
            suggestedType: try container.decode(String.self, forKey: .suggestedType),
            matchedKind: try container.decodeIfPresent(StylingAccessoryKind.self, forKey: .matchedKind),
            state: try container.decode(AccessoryInventoryState.self, forKey: .state),
            matchedGarmentIDs: try container.decode([String].self, forKey: .matchedGarmentIDs),
            ambiguousGarmentIDs: try container.decode([String].self, forKey: .ambiguousGarmentIDs),
            unavailableReasons: try container.decode([String].self, forKey: .unavailableReasons),
            unknownReasons: try container.decode([String].self, forKey: .unknownReasons),
            triggerCondition: try container.decode([String: String].self, forKey: .triggerCondition),
            ruleProvenance: try container.decode(KnowledgeProvenance.self, forKey: .ruleProvenance),
            coverage: try container.decode(AccessoryInventoryCoverage.self, forKey: .coverage),
            garmentEvidence: try container.decodeIfPresent([StylingAttributeEvidence].self, forKey: .garmentEvidence) ?? []
        )
    }
}
