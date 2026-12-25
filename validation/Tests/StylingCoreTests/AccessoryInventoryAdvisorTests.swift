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
        conditions: [String: String] = ["scene": "通勤"]
    ) -> LegacyAccessoryRuleRecord {
        LegacyAccessoryRuleRecord(
            id: id, name: "合成围巾规则", category: "颈部配饰",
            description: "仅用于测试。", tags: ["synthetic"],
            triggerCondition: conditions, suggestedType: suggestedType, priorityLevel: 3,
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
