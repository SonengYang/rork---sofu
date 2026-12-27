import Foundation
import Testing
@testable import StylingCore

struct AccessoryInventoryAdvisorTests {
    private func item(
        _ id: String,
        owned: Bool = true,
        source: String? = "手动",
        status: ClothingStatus = .clean,
        name: String = "羊毛围巾",
        tag: String = "scarf",
        unconfirmed: [String]? = nil
    ) -> Item {
        var value = Item(
            id: id, name: name, slot: .acc, color: "#777777", colorName: "灰",
            source: source, tone: .neutral, isAccent: false, style: [], tags: [tag],
            formality: 2, minTemp: 0, maxTemp: 30, owned: owned, img: "synthetic",
            unconfirmedAttributes: unconfirmed
        )
        value.status = status
        return value
    }

    private func ruleRecord(
        id: String = "synthetic-scarf-rule",
        suggestedType: String = "围巾",
        conditions: [String: String] = ["scene": "通勤"],
        priority: Int = 3
    ) -> LegacyAccessoryRuleRecord {
        LegacyAccessoryRuleRecord(
            id: id, name: "合成围巾规则", category: "颈部配饰",
            description: "仅用于测试。", tags: ["synthetic"],
            triggerCondition: conditions, suggestedType: suggestedType, priorityLevel: priority,
            absenceTips: ["可不佩戴"], visualObservations: [], expectedEffects: [],
            imagePromptModifier: nil,
            applicability: KnowledgeApplicability(scenes: ["通勤"]),
            relations: [], provenance: KnowledgeProvenance(source: "synthetic-test", reference: "fixture://\(id)")
        )
    }

    private func registry(
        records: [LegacyAccessoryRuleRecord]? = nil
    ) throws -> KnowledgeRegistry {
        let version = KnowledgeLibraryVersion(schemaVersion: 1, dataVersion: "synthetic-v1", contentHash: "synthetic")
        let manifest = KnowledgeManifest(
            manifestVersion: 1, releaseID: "synthetic-inventory", publishedAt: "2026-12-24",
            libraries: KnowledgeLibraryVersions(techniques: version, accessories: version, anchors: version)
        )
        let adapted = try (records ?? [ruleRecord()]).map {
            try LegacyAccessoryRuleAdapter.adapt($0, schemaVersion: 1, dataVersion: "synthetic-v1")
        }
        return try KnowledgeRegistry(snapshot: KnowledgeSnapshot(manifest: manifest, accessories: adapted))
    }

    private func completeCoverage() -> AccessoryInventoryCoverage {
        AccessoryInventoryCoverage(
            state: .complete,
            scope: "全部衣橱配饰",
            evidence: [
                AccessoryInventoryCoverageEvidence(
                    source: "synthetic-user-confirmation",
                    statement: "已逐项确认本次配饰库存范围完整。",
                    confirmationState: "manually_confirmed",
                    garmentIDs: ["fixture-inventory"],
                    id: "coverage-confirmation-1"
                )
            ]
        )
    }

    private func unknownCoverage() -> AccessoryInventoryCoverage {
        AccessoryInventoryCoverage(state: .unknown, scope: "全部衣橱配饰")
    }

    private func assess(
        _ items: [Item] = [],
        records: [LegacyAccessoryRuleRecord]? = nil,
        coverage: AccessoryInventoryCoverage? = nil,
        observed: [String: String] = ["scene": "通勤"]
    ) throws -> [AccessoryInventoryAssessment] {
        let garments = items.map { LegacyItemAdapter.project($0) }
        return AccessoryInventoryAdvisor().assess(
            registry: try registry(records: records),
            garments: garments,
            observedValues: observed,
            coverage: coverage ?? completeCoverage()
        )
    }

    @Test func availableOwnedAccessoryMapsToAvailableToTry() throws {
        let result = try #require(assess([item("owned-scarf")]).first)
        #expect(result.state == .availableToTry)
        #expect(result.matchedGarmentIDs == ["owned-scarf"])
    }

    @Test func dirtyOwnedAccessoryMapsToOwnedButUnavailable() throws {
        let result = try #require(assess([item("dirty-scarf", status: .dirty)]).first)
        #expect(result.state == .ownedButUnavailable)
        #expect(result.unavailableReasons.contains("dirty"))
    }

    @Test func washingOwnedAccessoryMapsToOwnedButUnavailable() throws {
        let result = try #require(assess([item("washing-scarf", status: .washing)]).first)
        #expect(result.state == .ownedButUnavailable)
        #expect(result.unavailableReasons.contains("washing"))
    }

    @Test func storedOwnedAccessoryMapsToOwnedButUnavailable() throws {
        let result = try #require(assess([item("stored-scarf", status: .stored)]).first)
        #expect(result.state == .ownedButUnavailable)
        #expect(result.unavailableReasons.contains("stored"))
    }

    @Test func mutedOwnedAccessoryPreservesMutedReason() throws {
        var muted = item("muted-scarf")
        muted.userDisliked = true
        let result = try #require(assess([muted]).first)
        #expect(result.state == .ownedButUnavailable)
        #expect(result.unavailableReasons.contains("mutedByUser"))
    }

    @Test func wishlistAccessoryMapsToWishlistOnly() throws {
        let result = try #require(assess([item("wishlist-scarf", owned: false, source: "商品链接")]).first)
        #expect(result.state == .wishlistOnly)
        #expect(result.matchedGarmentIDs == ["wishlist-scarf"])
        #expect(result.garmentEvidence.contains { $0.attribute == "wishlistEntry" && $0.source == "商品链接" })
    }

    @Test func completeInventoryWithoutMatchingAccessoryMapsToMissing() throws {
        let unrelated = item("owned-belt", name: "皮带", tag: "belt")
        let result = try #require(assess([unrelated]).first)
        #expect(result.state == .missing)
        #expect(result.coverage.isVerifiedComplete)
    }

    @Test func incompleteInventoryWithoutMatchingAccessoryMapsToUnknown() throws {
        let result = try #require(assess([], coverage: AccessoryInventoryCoverage(
            state: .incomplete, scope: "全部衣橱配饰",
            evidence: [AccessoryInventoryCoverageEvidence(
                source: "synthetic-audit", statement: "仍有收纳区域未核对。",
                confirmationState: "manually_confirmed"
            )]
        )).first)
        #expect(result.state == .unknown)
        #expect(result.unknownReasons.contains("inventory_coverage_incomplete"))
        #expect(result.coverage.state == .incomplete)
        #expect(result.coverage.evidence.count == 1)
    }

    @Test func unknownInventoryCoverageDoesNotProduceMissing() throws {
        let result = try #require(assess([], coverage: unknownCoverage()).first)
        #expect(result.state == .unknown)
        #expect(result.unknownReasons.contains("inventory_coverage_unverified"))
    }

    @Test func zeroConfidenceAccessoryKindIsAmbiguousAndNeverMatched() throws {
        var g = StylingGarment(id: "zero-confidence-kind", name: "围巾", role: .accessory,
            accessoryKind: .scarf, isOwned: true)
        g.fieldEvidence = ["accessoryKind": StylingAttributeEvidence(attribute: "accessoryKind",
            source: "manual-import", confirmationState: "manually_confirmed", confidence: 0, originalItemID: g.id)]
        let result = try #require(AccessoryInventoryAdvisor().assess(registry: registry(), garments: [g],
            observedValues: ["scene": "通勤"], coverage: completeCoverage()).first)
        #expect(result.state == .unknown)
        #expect(result.matchedGarmentIDs.isEmpty)
        #expect(result.ambiguousGarmentIDs == ["zero-confidence-kind"])
    }

    @Test func unconfirmedAccessoryKindRemainsUnknown() throws {
        let uncertain = item(
            "uncertain-scarf", source: "AI", unconfirmed: ["name", "tags", "accKind"]
        )
        let result = try #require(assess([uncertain]).first)
        #expect(result.state == .unknown)
        #expect(result.ambiguousGarmentIDs == ["uncertain-scarf"])
    }

    @Test func unconfirmedSecondaryAttributesDoNotBecomeConfirmedMatches() throws {
        let uncertain = item("uncertain-kind", unconfirmed: ["accKind"])
        let result = try #require(assess([uncertain]).first)
        #expect(result.state == .unknown)
        #expect(result.matchedGarmentIDs.isEmpty)
    }

    @Test func unknownAccessoryKindDoesNotCountAsMissing() throws {
        let unclassified = item("unclassified", name: "未知配饰", tag: "unknown-tag")
        let result = try #require(assess([unclassified]).first)
        #expect(result.state == .unknown)
        #expect(result.state != .missing)
    }

    @Test func availableOwnedAccessoryTakesPrecedenceOverWishlist() throws {
        let result = try #require(assess([
            item("wishlist-scarf", owned: false, source: "商品链接"),
            item("available-scarf")
        ]).first)
        #expect(result.state == .availableToTry)
        #expect(result.matchedGarmentIDs == ["available-scarf"])
    }

    @Test func availableOwnedAccessoryTakesPrecedenceOverUnavailableDuplicates() throws {
        let result = try #require(assess([
            item("dirty-scarf", status: .dirty),
            item("available-scarf")
        ]).first)
        #expect(result.state == .availableToTry)
        #expect(result.matchedGarmentIDs == ["available-scarf"])
    }

    @Test func ownedUnavailableTakesPrecedenceOverWishlist() throws {
        let result = try #require(assess([
            item("wishlist-scarf", owned: false, source: "商品链接"),
            item("dirty-scarf", status: .dirty)
        ]).first)
        #expect(result.state == .ownedButUnavailable)
    }

    @Test func unmatchedKnowledgeRuleDoesNotProduceMissing() throws {
        let result = try assess([], observed: ["scene": "约会"])
        #expect(result.isEmpty)
    }

    @Test func missingRuleContextRemainsUnknown() throws {
        let result = try #require(assess([], observed: [:]).first)
        #expect(result.state == .unknown)
        #expect(result.unknownReasons.contains("missing_rule_context:scene"))
    }

    @Test func blankObservedRuleContextRemainsUnknown() throws {
        for blank in ["", "   ", "\t\n"] {
            let result = try #require(assess([], observed: ["scene": blank]).first)
            #expect(result.state == .unknown)
            #expect(result.unknownReasons.contains("missing_rule_context:scene"))
            #expect(result.state != .missing)
        }
    }

    @Test func observedValuesWithSurroundingWhitespaceStillMatch() throws {
        let result = try #require(assess([], observed: ["scene": "  通勤  "]).first)
        #expect(result.state == .missing)
        #expect(result.state != .unknown)
    }

    @Test func ambiguousSuggestedTypeRemainsUnknown() throws {
        let records = [ruleRecord(suggestedType: "配饰")]
        let result = try #require(assess([], records: records).first)
        #expect(result.state == .unknown)
        #expect(result.unknownReasons.contains("unmapped_suggested_type"))
    }

    @Test func manualConfirmationWinsOverAIInference() throws {
        let confirmed = item("manual-scarf", source: "手动", tag: "scarf")
        let result = try #require(assess([confirmed]).first)
        #expect(result.state == .availableToTry)
        #expect(result.garmentEvidence.contains {
            $0.attribute == "accessoryKind" && $0.confirmationState == "manually_confirmed"
        })
    }

    @Test func nonWishlistUnownedAccessoryDoesNotBecomeWishlistOrMissing() throws {
        let result = try #require(assess([
            item("unowned-not-wishlist", owned: false, source: "拍照识别")
        ]).first)
        #expect(result.state == .unknown)
        #expect(result.state != .wishlistOnly)
        #expect(result.state != .missing)
    }

    @Test func missingWishlistSourceSignalRemainsUnknown() throws {
        let result = try #require(assess([
            item("unowned-source-unknown", owned: false, source: nil)
        ]).first)
        #expect(result.state == .unknown)
    }

    @Test func assessmentPreservesOriginalGarmentIDsAndRuleEvidence() throws {
        let result = try #require(assess([item("evidence-scarf")]).first)
        #expect(result.ruleID == "synthetic-scarf-rule")
        #expect(result.ruleProvenance.source == "synthetic-test")
        #expect(result.ruleProvenance.reference == "fixture://synthetic-scarf-rule")
        #expect(result.triggerCondition == ["scene": "通勤"])
        #expect(result.matchedGarmentIDs == ["evidence-scarf"])
        #expect(result.garmentEvidence.contains { $0.originalItemID == "evidence-scarf" })
        #expect(result.coverage == completeCoverage())
    }

    @Test func wishlistSignalDefaultsFalseForNewGarmentsAndLegacyPayloadRemainsDecodable() throws {
        let fresh = StylingGarment(id: "fresh", name: "fresh", role: .accessory)
        #expect(fresh.isWishlistEntry == false)
        let encoded = try JSONEncoder().encode(fresh)
        var object = try #require(JSONSerialization.jsonObject(with: encoded) as? [String: Any])
        object.removeValue(forKey: "isWishlistEntry")
        let legacyData = try JSONSerialization.data(withJSONObject: object)
        let decoded = try JSONDecoder().decode(StylingGarment.self, from: legacyData)
        #expect(decoded.isWishlistEntry == nil)
    }


    @Test func garmentEvidenceOrderingIsStableAcrossFieldEvidenceInsertionOrdersAndCodableRoundTrip() throws {
        let rows: [(key: String, evidence: StylingAttributeEvidence)] = [
            ("a-kind", StylingAttributeEvidence(attribute: "accessoryKind", source: "manual-kind",
                confirmationState: "manually_confirmed", confidence: 1, originalItemID: "a-scarf")),
            ("a-color-z", StylingAttributeEvidence(attribute: "color", source: "z-source",
                confirmationState: "manually_confirmed", confidence: 0.5, originalItemID: "a-scarf")),
            ("a-color-a-verified", StylingAttributeEvidence(attribute: "color", source: "a-source",
                confirmationState: "verified", confidence: 0.8, originalItemID: "a-scarf")),
            ("a-color-a-high", StylingAttributeEvidence(attribute: "color", source: "a-source",
                confirmationState: "manually_confirmed", confidence: 0.9, originalItemID: "a-scarf")),
            ("a-color-a-low", StylingAttributeEvidence(attribute: "color", source: "a-source",
                confirmationState: "manually_confirmed", confidence: 0.7, originalItemID: "a-scarf")),
            ("a-metal", StylingAttributeEvidence(attribute: "metal", source: "manual-metal",
                confirmationState: "manually_confirmed", confidence: 1, originalItemID: "a-scarf")),
            ("b-kind", StylingAttributeEvidence(attribute: "accessoryKind", source: "manual-kind",
                confirmationState: "manually_confirmed", confidence: 1, originalItemID: "b-scarf")),
            ("b-color", StylingAttributeEvidence(attribute: "color", source: "manual-color",
                confirmationState: "manually_confirmed", confidence: 1, originalItemID: "b-scarf")),
            ("b-style", StylingAttributeEvidence(attribute: "style", source: "manual-style",
                confirmationState: "manually_confirmed", confidence: 1, originalItemID: "b-scarf"))
        ]
        let orders = [
            Array(rows.indices),
            Array(rows.indices.reversed()),
            [3, 8, 0, 4, 2, 7, 1, 6, 5],
            [6, 2, 5, 0, 8, 3, 1, 7, 4],
            [4, 1, 7, 2, 6, 0, 5, 8, 3]
        ]
        let expected = [
            "a-scarf|accessoryKind|manual-kind|manually_confirmed|1.00",
            "a-scarf|color|a-source|manually_confirmed|0.70",
            "a-scarf|color|a-source|manually_confirmed|0.90",
            "a-scarf|color|a-source|verified|0.80",
            "a-scarf|color|z-source|manually_confirmed|0.50",
            "a-scarf|metal|manual-metal|manually_confirmed|1.00",
            "b-scarf|accessoryKind|manual-kind|manually_confirmed|1.00",
            "b-scarf|color|manual-color|manually_confirmed|1.00",
            "b-scarf|style|manual-style|manually_confirmed|1.00"
        ]

        for order in orders {
            let aFields = Dictionary(uniqueKeysWithValues: order.compactMap { index -> (String, StylingAttributeEvidence)? in
                let row = rows[index]
                return row.evidence.originalItemID == "a-scarf" ? (row.key, row.evidence) : nil
            })
            let bFields = Dictionary(uniqueKeysWithValues: order.compactMap { index -> (String, StylingAttributeEvidence)? in
                let row = rows[index]
                return row.evidence.originalItemID == "b-scarf" ? (row.key, row.evidence) : nil
            })
            let garments = [
                StylingGarment(id: "b-scarf", name: "围巾 B", role: .accessory,
                    accessoryKind: .scarf, fieldEvidence: bFields),
                StylingGarment(id: "a-scarf", name: "围巾 A", role: .accessory,
                    accessoryKind: .scarf, fieldEvidence: aFields)
            ]
            let result = try #require(AccessoryInventoryAdvisor().assess(
                registry: registry(), garments: garments,
                observedValues: ["scene": "通勤"], coverage: completeCoverage()
            ).first)

            #expect(result.state == .availableToTry)
            #expect(result.matchedGarmentIDs == ["a-scarf", "b-scarf"])
            #expect(result.garmentEvidence.map {
                "\($0.originalItemID)|\($0.attribute)|\($0.source)|\($0.confirmationState)|\(String(format: "%.2f", $0.confidence))"
            } == expected)
            #expect(result.garmentEvidence.count == rows.count)
            #expect(result.garmentEvidence.allSatisfy {
                $0.originalItemID == "a-scarf" || $0.originalItemID == "b-scarf"
            })

            let encoded = try JSONEncoder().encode(result)
            let decoded = try JSONDecoder().decode(AccessoryInventoryAssessment.self, from: encoded)
            #expect(decoded.garmentEvidence == result.garmentEvidence)
            #expect(decoded == result)
        }
    }

    @Test func allSevenSuggestedAccessoryKindsReuseClassifierVocabulary() {
        let fixtures: [(String, StylingAccessoryKind)] = [
            ("围巾", .scarf), ("腰带", .belt), ("手表", .watch), ("帽子", .hat),
            ("项链", .jewelry), ("眼镜", .glasses), ("领带", .tie)
        ]
        for (value, expected) in fixtures {
            #expect(AccessoryInventoryClassifier.kind(forSuggestedType: value) == expected)
        }
        #expect(AccessoryInventoryClassifier.kind(forSuggestedType: "未定义配件") == nil)
    }

    @Test func coverageWithoutOrWithDuplicateStableIDsRemainsUnknown() throws {
        let missingID = AccessoryInventoryCoverage(state: .complete, scope: "全部衣橱配饰", evidence: [
            AccessoryInventoryCoverageEvidence(source: "synthetic-user-confirmation",
                statement: "已核对。", confirmationState: "manually_confirmed")
        ])
        let whitespaceID = AccessoryInventoryCoverage(state: .complete, scope: "全部衣橱配饰", evidence: [
            AccessoryInventoryCoverageEvidence(source: "synthetic-user-confirmation",
                statement: "已核对。", confirmationState: "manually_confirmed", id: " \t ")
        ])
        let duplicateIDs = AccessoryInventoryCoverage(state: .complete, scope: "全部衣橱配饰", evidence: [
            AccessoryInventoryCoverageEvidence(source: "synthetic-user-confirmation",
                statement: "已核对区域一。", confirmationState: "manually_confirmed", id: "same-id"),
            AccessoryInventoryCoverageEvidence(source: "synthetic-user-confirmation",
                statement: "已核对区域二。", confirmationState: "manually_confirmed", id: " same-id ")
        ])
        for coverage in [missingID, whitespaceID, duplicateIDs] {
            let result = try #require(assess([], coverage: coverage).first)
            #expect(result.state == .unknown)
            #expect(!result.coverage.isVerifiedComplete)
        }
        let clean = try #require(assess([]).first)
        #expect(clean.state == .missing)
        #expect(clean.coverage.isVerifiedComplete)
    }
}



extension AccessoryInventoryAdvisorTests {
    @Test func matchingAccessoryRulesKeepIndependentInventoryAndProvenance() throws {
        let scarf = ruleRecord(id: "rule-scarf", suggestedType: "围巾")
        let belt = ruleRecord(id: "rule-belt", suggestedType: "腰带")
        let missingContext = ruleRecord(
            id: "rule-missing-context", suggestedType: "手表",
            conditions: ["scene": "通勤", "venue": "office"]
        )
        let results = try assess(
            [
                item("inventory-scarf", name: "羊毛围巾", tag: "scarf"),
                item("inventory-belt", name: "皮革腰带", tag: "belt")
            ],
            records: [scarf, belt, missingContext]
        )
        let byID = Dictionary(uniqueKeysWithValues: results.map { ($0.ruleID, $0) })

        #expect(byID["rule-scarf"]?.state == .availableToTry)
        #expect(byID["rule-scarf"]?.matchedGarmentIDs == ["inventory-scarf"])
        #expect(byID["rule-scarf"]?.ruleProvenance.reference == "fixture://rule-scarf")
        #expect(byID["rule-belt"]?.state == .availableToTry)
        #expect(byID["rule-belt"]?.matchedGarmentIDs == ["inventory-belt"])
        #expect(byID["rule-belt"]?.ruleProvenance.reference == "fixture://rule-belt")
        #expect(byID["rule-missing-context"]?.state == .unknown)
        #expect(byID["rule-missing-context"]?.unknownReasons.contains("missing_rule_context:venue") == true)
        #expect(byID["rule-scarf"]?.state != .unknown)
    }

    @Test func multipleUnclassifiedInventoryItemsKeepMissingAssessmentUnknown() throws {
        let first = item("unclassified-one", name: "未知配饰一", tag: "unknown-one", unconfirmed: ["slot"])
        let second = item("unclassified-two", name: "未知配饰二", tag: "unknown-two", unconfirmed: ["slot"])
        let result = try #require(assess([first, second]).first)
        #expect(result.state == .unknown)
        #expect(Set(result.ambiguousGarmentIDs) == ["unclassified-one", "unclassified-two"])
        #expect(result.state != .missing)
    }

    @Test func changingRulePriorityDoesNotChangeEachRulesInventoryFacts() throws {
        let scarfLow = ruleRecord(id: "priority-scarf", suggestedType: "围巾", priority: 1)
        let beltHigh = ruleRecord(id: "priority-belt", suggestedType: "腰带", priority: 5)
        let garments = [item("priority-scarf-item", name: "羊毛围巾", tag: "scarf"),
                        item("priority-belt-item", name: "皮革腰带", tag: "belt")]
        let original = try assess(garments, records: [scarfLow, beltHigh])
        let reordered = try assess(garments, records: [
            ruleRecord(id: "priority-scarf", suggestedType: "围巾", priority: 5),
            ruleRecord(id: "priority-belt", suggestedType: "腰带", priority: 1)
        ])
        let originalFacts = Dictionary(uniqueKeysWithValues: original.map {
            ($0.ruleID, ($0.state, $0.matchedGarmentIDs, $0.ruleProvenance))
        })
        let reorderedFacts = Dictionary(uniqueKeysWithValues: reordered.map {
            ($0.ruleID, ($0.state, $0.matchedGarmentIDs, $0.ruleProvenance))
        })
        #expect(originalFacts["priority-scarf"]?.0 == reorderedFacts["priority-scarf"]?.0)
        #expect(originalFacts["priority-scarf"]?.1 == reorderedFacts["priority-scarf"]?.1)
        #expect(originalFacts["priority-belt"]?.0 == reorderedFacts["priority-belt"]?.0)
        #expect(originalFacts["priority-belt"]?.1 == reorderedFacts["priority-belt"]?.1)
    }
}


extension AccessoryInventoryAdvisorTests {
    @Test func assessmentDecodingUsesCanonicalArrayOrderingLikeDirectInitialization() throws {
        let expected = AccessoryInventoryAssessment(
            ruleID: "decode-order-rule",
            suggestedType: "围巾",
            matchedKind: .scarf,
            state: .missing,
            matchedGarmentIDs: ["garment-z", "garment-a"],
            ambiguousGarmentIDs: ["ambiguous-z", "ambiguous-a"],
            unavailableReasons: ["reason-z", "reason-a"],
            unknownReasons: ["unknown-z", "unknown-a"],
            triggerCondition: ["scene": "通勤"],
            ruleProvenance: KnowledgeProvenance(
                source: "synthetic-test",
                reference: "fixture://decode-order"
            ),
            coverage: completeCoverage()
        )
        let encoded = try JSONEncoder().encode(expected)
        var object = try #require(JSONSerialization.jsonObject(with: encoded) as? [String: Any])
        object["matchedGarmentIDs"] = ["garment-z", "garment-a"]
        object["ambiguousGarmentIDs"] = ["ambiguous-z", "ambiguous-a"]
        object["unavailableReasons"] = ["reason-z", "reason-a"]
        object["unknownReasons"] = ["unknown-z", "unknown-a"]
        let unorderedData = try JSONSerialization.data(withJSONObject: object)
        let decoded = try JSONDecoder().decode(AccessoryInventoryAssessment.self, from: unorderedData)

        #expect(decoded == expected)
        #expect(decoded.matchedGarmentIDs == ["garment-a", "garment-z"])
        #expect(decoded.ambiguousGarmentIDs == ["ambiguous-a", "ambiguous-z"])
        #expect(decoded.unavailableReasons == ["reason-a", "reason-z"])
        #expect(decoded.unknownReasons == ["unknown-a", "unknown-z"])
    }
}


extension AccessoryInventoryAdvisorTests {
    @Test func nonFiniteEvidenceConfidenceUsesDeterministicOrdering() throws {
        let nanLowBitPattern = Double(bitPattern: 0x7ff8000000000001)
        let nanHighBitPattern = Double(bitPattern: 0x7ff8000000000002)
        let evidenceRows: [(String, Double)] = [
            ("nan-low", nanLowBitPattern),
            ("nan-high", nanHighBitPattern),
            ("negative-infinity", -Double.infinity),
            ("positive-infinity", Double.infinity),
            ("finite-low", 0.25),
            ("finite-high", 0.75)
        ]
        let expectedBitPatterns: [UInt64] = [
            (-Double.infinity).bitPattern,
            0.25.bitPattern,
            0.75.bitPattern,
            Double.infinity.bitPattern,
            nanLowBitPattern.bitPattern,
            nanHighBitPattern.bitPattern
        ]
        let insertionOrders = [
            Array(evidenceRows.indices),
            Array(evidenceRows.indices.reversed()),
            [3, 0, 5, 2, 1, 4],
            [4, 2, 1, 5, 0, 3]
        ]

        for order in insertionOrders {
            var fields: [String: StylingAttributeEvidence] = [
                "kind": StylingAttributeEvidence(
                    attribute: "accessoryKind",
                    source: "manual-kind",
                    confirmationState: "manually_confirmed",
                    confidence: 1,
                    originalItemID: "non-finite-scarf"
                )
            ]
            for index in order {
                let row = evidenceRows[index]
                fields[row.0] = StylingAttributeEvidence(
                    attribute: "color",
                    source: "synthetic-source",
                    confirmationState: "manually_confirmed",
                    confidence: row.1,
                    originalItemID: "non-finite-scarf"
                )
            }
            let garment = StylingGarment(
                id: "non-finite-scarf",
                name: "测试围巾",
                role: .accessory,
                accessoryKind: .scarf,
                fieldEvidence: fields
            )
            let result = try #require(AccessoryInventoryAdvisor().assess(
                registry: try registry(),
                garments: [garment],
                observedValues: ["scene": "通勤"],
                coverage: completeCoverage()
            ).first)

            let colorEvidence = result.garmentEvidence.filter { $0.attribute == "color" }
            #expect(colorEvidence.count == evidenceRows.count)
            #expect(colorEvidence.map { $0.confidence.bitPattern } == expectedBitPatterns)
        }
    }
}
extension AccessoryInventoryAdvisorTests {
    @Test func mixedWishlistAndUnconfirmedUnownedAccessoryRemainsUnknownInEitherOrder() throws {
        let wishlist = item("mixed-wishlist", owned: false, source: "商品链接")
        let nonWishlist = item("mixed-not-wishlist", owned: false, source: "拍照识别")
        let unresolved = item("mixed-unresolved", owned: false, source: nil)

        for items in [
            [wishlist, nonWishlist],
            [nonWishlist, wishlist],
            [wishlist, unresolved],
            [unresolved, wishlist]
        ] {
            let result = try #require(assess(items).first)
            #expect(result.state == .unknown)
            #expect(result.unknownReasons.contains("unowned_item_is_not_confirmed_wishlist"))
            #expect(Set(result.matchedGarmentIDs) == Set(items.map(\.id)))
            #expect(result.state != .wishlistOnly)
        }
    }
}
