import Foundation

/// Independent, read-only inventory advice. This type is intentionally not called by the styling pipeline.
struct AccessoryInventoryAdvisor: Sendable {
    func assess(
        registry: KnowledgeRegistry,
        garments: [StylingGarment],
        observedValues: [String: String],
        coverage: AccessoryInventoryCoverage
    ) -> [AccessoryInventoryAssessment] {
        registry.accessories().compactMap { rule in
            let missingContextFields = rule.triggerCondition.keys
                .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                .filter { field in
                    guard let observed = observedValues[field] else { return true }
                    return observed.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                }
                .sorted()
            if !missingContextFields.isEmpty {
                return assessment(
                    rule,
                    kind: AccessoryInventoryClassifier.kind(forSuggestedType: rule.suggestedType),
                    state: .unknown,
                    reason: "missing_rule_context:" + missingContextFields.joined(separator: ","),
                    coverage: coverage
                )
            }

            let matches: Bool
            do {
                matches = try LegacyAccessoryConditionParser.matches(
                    triggerCondition: rule.triggerCondition,
                    observedValues: observedValues
                )
            } catch {
                return assessment(
                    rule,
                    kind: AccessoryInventoryClassifier.kind(forSuggestedType: rule.suggestedType),
                    state: .unknown,
                    reason: "invalid_rule_condition",
                    coverage: coverage
                )
            }
            guard matches else { return nil }

            guard let kind = AccessoryInventoryClassifier.kind(forSuggestedType: rule.suggestedType) else {
                return assessment(rule, kind: nil, state: .unknown, reason: "unmapped_suggested_type", coverage: coverage)
            }

            let ambiguous = garments.filter { garment in
                !garment.isCategoryKnown
                    || (garment.role == .accessory
                        && (garment.accessoryKind == nil
                            || !StylingAttributeConfirmation.isConfirmed("accessoryKind", for: garment)))
            }
            let matching = garments.filter {
                $0.role == .accessory && $0.isCategoryKnown && $0.accessoryKind == kind
                    && StylingAttributeConfirmation.isConfirmed("accessoryKind", for: $0)
            }
            let owned = matching.filter(\.isOwned)
            let available = owned.filter { $0.availability == .available && !$0.isMutedByUser }
            let unavailable = owned.filter { $0.availability != .available || $0.isMutedByUser }

            if !available.isEmpty {
                return assessment(
                    rule, kind: kind, state: .availableToTry,
                    matched: available, ambiguous: [], coverage: coverage
                )
            }
            if !unavailable.isEmpty {
                var reasons: [String] = []
                for garment in unavailable {
                    if garment.availability != .available { reasons.append(garment.availability.rawValue) }
                    if garment.isMutedByUser { reasons.append("mutedByUser") }
                }
                return assessment(
                    rule, kind: kind, state: .ownedButUnavailable,
                    matched: unavailable, ambiguous: [], unavailableReasons: reasons, coverage: coverage
                )
            }

            let unownedMatching = matching.filter { !$0.isOwned }
            let wishlist = unownedMatching.filter { $0.isWishlistEntry == true }
            if !wishlist.isEmpty {
                return assessment(
                    rule, kind: kind, state: .wishlistOnly,
                    matched: wishlist, ambiguous: [], coverage: coverage
                )
            }

            let nonWishlistOrUnresolvedUnowned = unownedMatching.contains {
                $0.isWishlistEntry == false || $0.isWishlistEntry == nil
            }
            if nonWishlistOrUnresolvedUnowned {
                return assessment(
                    rule, kind: kind, state: .unknown,
                    matched: unownedMatching,
                    ambiguous: [],
                    reason: "unowned_item_is_not_confirmed_wishlist",
                    coverage: coverage
                )
            }

            if !ambiguous.isEmpty {
                return assessment(
                    rule, kind: kind, state: .unknown,
                    ambiguous: ambiguous,
                    reason: "unclassified_inventory_items",
                    coverage: coverage
                )
            }

            guard coverage.isVerifiedComplete else {
                let reason = coverage.state == .incomplete
                    ? "inventory_coverage_incomplete"
                    : "inventory_coverage_unverified"
                return assessment(rule, kind: kind, state: .unknown, reason: reason, coverage: coverage)
            }

            return assessment(rule, kind: kind, state: .missing, coverage: coverage)
        }
    }

    private func assessment(
        _ rule: AccessoryKnowledgeRule,
        kind: StylingAccessoryKind?,
        state: AccessoryInventoryState,
        matched: [StylingGarment] = [],
        ambiguous: [StylingGarment] = [],
        unavailableReasons: [String] = [],
        reason: String? = nil,
        coverage: AccessoryInventoryCoverage
    ) -> AccessoryInventoryAssessment {
        let evidence = (matched + ambiguous)
            .flatMap { Array(($0.fieldEvidence ?? [:]).values) }
            .sorted { lhs, rhs in
                if lhs.originalItemID != rhs.originalItemID {
                    return lhs.originalItemID < rhs.originalItemID
                }
                if lhs.attribute != rhs.attribute { return lhs.attribute < rhs.attribute }
                if lhs.source != rhs.source { return lhs.source < rhs.source }
                if lhs.confirmationState != rhs.confirmationState {
                    return lhs.confirmationState < rhs.confirmationState
                }
                if lhs.confidence.isNaN || rhs.confidence.isNaN {
                    if lhs.confidence.isNaN != rhs.confidence.isNaN {
                        return !lhs.confidence.isNaN
                    }
                    return lhs.confidence.bitPattern < rhs.confidence.bitPattern
                }
                if lhs.confidence != rhs.confidence {
                    return lhs.confidence < rhs.confidence
                }
                return lhs.confidence.bitPattern < rhs.confidence.bitPattern
            }
        return AccessoryInventoryAssessment(
            ruleID: rule.id,
            suggestedType: rule.suggestedType,
            matchedKind: kind,
            state: state,
            matchedGarmentIDs: matched.map(\.id),
            ambiguousGarmentIDs: ambiguous.map(\.id),
            unavailableReasons: unavailableReasons,
            unknownReasons: reason.map { [$0] } ?? [],
            triggerCondition: rule.triggerCondition,
            ruleProvenance: rule.metadata.provenance,
            coverage: coverage,
            garmentEvidence: evidence
        )
    }
}
