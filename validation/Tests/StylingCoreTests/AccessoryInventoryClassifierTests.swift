import Foundation
import Testing
@testable import StylingCore

struct AccessoryInventoryClassifierTests {
    private func item(
        id: String,
        name: String,
        tag: String? = nil,
        source: String? = "手动",
        jewelrySub: String? = nil,
        metal: String? = nil,
        hatStyle: String? = nil,
        glassesStyle: String? = nil,
        unconfirmed: [String]? = nil
    ) -> Item {
        Item(
            id: id,
            name: name,
            slot: .acc,
            color: "#777777",
            colorName: "灰",
            source: source,
            tone: .neutral,
            isAccent: false,
            style: [],
            tags: tag.map { [$0] } ?? [],
            formality: 2,
            minTemp: 0,
            maxTemp: 30,
            owned: true,
            img: "synthetic",
            jewelrySub: jewelrySub,
            metal: metal,
            hatStyle: hatStyle,
            glassesStyle: glassesStyle,
            unconfirmedAttributes: unconfirmed
        )
    }

    private func accessoryRule(_ id: String, priority: Int) -> AccessoryKnowledgeRule {
        AccessoryKnowledgeRule(
            metadata: KnowledgeEntryMetadata(
                id: id,
                library: .accessory,
                schemaVersion: 1,
                dataVersion: "synthetic-accessories-v1",
                name: "合成配饰规则",
                category: "synthetic",
                tags: ["synthetic"],
                applicability: KnowledgeApplicability(),
                provenance: KnowledgeProvenance(source: "synthetic-test")
            ),
            triggerCondition: ["scene": "commute"],
            suggestedType: "synthetic-accessory",
            priorityLevel: priority
        )
    }

    private func registry() throws -> KnowledgeRegistry {
        let version = KnowledgeLibraryVersion(
            schemaVersion: 1,
            dataVersion: "synthetic-accessories-v1",
            contentHash: "synthetic"
        )
        let manifest = KnowledgeManifest(
            manifestVersion: 1,
            releaseID: "synthetic-accessory-inventory",
            publishedAt: "2026-12-24",
            libraries: KnowledgeLibraryVersions(
                techniques: version,
                accessories: version,
                anchors: version
            )
        )
        return try KnowledgeRegistry(snapshot: KnowledgeSnapshot(
            manifest: manifest,
            accessories: [
                accessoryRule("synthetic-rule-z", priority: 2),
                accessoryRule("synthetic-rule-b", priority: 5),
                accessoryRule("synthetic-rule-a", priority: 5)
            ]
        ))
    }

    @Test
    func projectsAllSevenLegacyAccessoryKindsThroughTheRealClassifier() {
        let fixtures: [(String, String, String, StylingAccessoryKind)] = [
            ("scarf-01", "羊毛围巾", "scarf", .scarf),
            ("belt-01", "皮革腰带", "belt", .belt),
            ("watch-01", "简约手表", "watch", .watch),
            ("hat-01", "棒球帽", "hat", .hat),
            ("jewelry-01", "珍珠项链", "jewelry", .jewelry),
            ("glasses-01", "方框眼镜", "glasses", .glasses),
            ("tie-01", "商务领带", "tie", .tie)
        ]
        let projected = fixtures.map { fixture in
            AccessoryInventoryClassifier.classify(LegacyItemAdapter.project(item(
                id: fixture.0, name: fixture.1, tag: fixture.2
            )))
        }

        #expect(projected.map { $0.accessoryKind } == fixtures.map { Optional($0.3) })
        #expect(projected.allSatisfy { $0.role == .accessory })
        #expect(projected.allSatisfy { $0.fieldEvidence?["accessoryKind"]?.originalItemID == $0.id })
    }

    @Test
    func legacyTagClassificationPrecedesConflictingNameKeywords() {
        let projected = LegacyItemAdapter.project(item(
            id: "tag-priority-01",
            name: "珍珠项链",
            tag: "scarf"
        ))
        #expect(projected.accessoryKind == .scarf)
        #expect(projected.fieldEvidence?["accessoryKind"]?.source == "手动")
        #expect(projected.fieldEvidence?["accessoryKind"]?.confirmationState == "manually_confirmed")
    }

    @Test
    func nameClassificationRequiresExactlyOneUniqueAccessoryKind() {
        let singleKind = LegacyItemAdapter.project(item(
            id: "name-single-kind", name: "羊毛围巾"
        ))
        #expect(singleKind.accessoryKind == .scarf)

        let multipleKeywordsSameKind = LegacyItemAdapter.project(item(
            id: "name-same-kind", name: "围巾披肩丝巾"
        ))
        #expect(multipleKeywordsSameKind.accessoryKind == .scarf)

        let ambiguousKinds = LegacyItemAdapter.project(item(
            id: "name-ambiguous-kinds", name: "围巾项链"
        ))
        #expect(ambiguousKinds.accessoryKind == nil)

    }

    @Test
    func manuallyConfirmedAccessoryAttributesWinOverConflictingAIInference() {
        let garment = LegacyItemAdapter.project(item(
            id: "manual-priority-01",
            name: "手动确认首饰",
            tag: "jewelry",
            source: "手动",
            jewelrySub: "chain_fine",
            metal: "gold",
            hatStyle: "wide",
            glassesStyle: "thin"
        ))
        let result = AccessoryInventoryClassifier.classify(
            garment,
            aiInference: AccessoryRecognitionInference(
                accessoryKind: .scarf,
                jewelrySubtype: "ear_stud",
                metal: "silver",
                hatStyle: "baseball",
                glassesStyle: "round"
            )
        )

        #expect(result.accessoryKind == .jewelry)
        #expect(result.jewelrySubtype == "chain_fine")
        #expect(result.metal == "gold")
        #expect(result.hatStyle == "wide")
        #expect(result.glassesStyle == "thin")
        #expect(result.fieldEvidence == garment.fieldEvidence)
        #expect(result.fieldEvidence?["accessoryKind"]?.confirmationState == "manually_confirmed")
        #expect(result.fieldEvidence?["jewelrySubtype"]?.confirmationState == "manually_confirmed")
        #expect(result.fieldEvidence?["metal"]?.confirmationState == "manually_confirmed")
        #expect(result.fieldEvidence?["hatStyle"]?.confirmationState == "manually_confirmed")
        #expect(result.fieldEvidence?["glassesStyle"]?.confirmationState == "manually_confirmed")
    }

    @Test
    func unknownAccessoryKindRemainsUnknownWithoutLegacyClassificationSignals() {
        let projected = LegacyItemAdapter.project(item(
            id: "unknown-kind-01",
            name: "未分类配饰"
        ))
        #expect(projected.role == .accessory)
        #expect(projected.accessoryKind == nil)
    }

    @Test func zeroConfidenceLegacySignalsAndSecondaryAttributesRemainUnknown() {
        func ev(_ key: String, _ id: String) -> StylingAttributeEvidence {
            StylingAttributeEvidence(attribute: key, source: "manual-import", confirmationState: "manually_confirmed",
                confidence: 0, originalItemID: id)
        }
        var g = StylingGarment(id: "zero-confidence-accessory", name: "羊毛围巾", role: .accessory,
            legacyTags: ["scarf"], jewelrySubtype: "chain_fine", metal: "gold", hatStyle: "wide", glassesStyle: "round")
        g.fieldEvidence = ["name": ev("name", g.id), "tags": ev("tags", g.id),
            "jewelrySubtype": ev("jewelrySubtype", g.id), "metal": ev("metal", g.id),
            "hatStyle": ev("hatStyle", g.id), "glassesStyle": ev("glassesStyle", g.id)]
        let result = AccessoryInventoryClassifier.classify(g)
        #expect(result.accessoryKind == nil)
        #expect(result.jewelrySubtype == nil)
        #expect(result.metal == nil)
        #expect(result.hatStyle == nil)
        #expect(result.glassesStyle == nil)
    }

    @Test
    func unconfirmedAIKindAndSecondaryAttributesRemainUnknown() {
        let unconfirmedKind = LegacyItemAdapter.project(item(
            id: "ai-kind-unknown-01",
            name: "珍珠项链",
            tag: "jewelry",
            source: "ai",
            unconfirmed: ["name", "tags", "accKind"]
        ))
        #expect(unconfirmedKind.accessoryKind == nil)
        #expect(unconfirmedKind.fieldEvidence?["accessoryKind"]?.confirmationState == "ai_unconfirmed")
        let unconfirmedSlot = LegacyItemAdapter.project(item(
            id: "ai-slot-unknown-01",
            name: "珍珠项链",
            tag: "jewelry",
            source: "ai",
            unconfirmed: ["slot"]
        ))
        #expect(unconfirmedSlot.isCategoryKnown == false)
        #expect(unconfirmedSlot.accessoryKind == nil)
        #expect(unconfirmedSlot.fieldEvidence?["accessoryKind"]?.confirmationState == "ai_unconfirmed")
        let unconfirmedByNameAndTags = LegacyItemAdapter.project(item(
            id: "ai-kind-unknown-02",
            name: "丝巾",
            tag: "scarf",
            source: "ai",
            unconfirmed: ["name", "tags"]
        ))
        #expect(unconfirmedByNameAndTags.accessoryKind == nil)
        #expect(unconfirmedByNameAndTags.fieldEvidence?["accessoryKind"]?.confirmationState == "ai_unconfirmed")

        let unconfirmedDetails = LegacyItemAdapter.project(item(
            id: "ai-details-unknown-01",
            name: "未确认配饰",
            tag: "jewelry",
            source: "ai",
            jewelrySub: "chain_fine",
            metal: "silver",
            hatStyle: "baseball",
            glassesStyle: "round",
            unconfirmed: ["jewelrySub", "metal", "hatStyle", "glassesStyle"]
        ))
        #expect(unconfirmedDetails.jewelrySubtype == nil)
        #expect(unconfirmedDetails.metal == nil)
        #expect(unconfirmedDetails.hatStyle == nil)
        #expect(unconfirmedDetails.glassesStyle == nil)
        #expect(unconfirmedDetails.fieldEvidence?["jewelrySubtype"]?.confirmationState == "ai_unconfirmed")
        #expect(unconfirmedDetails.fieldEvidence?["metal"]?.confirmationState == "ai_unconfirmed")
        #expect(unconfirmedDetails.fieldEvidence?["hatStyle"]?.confirmationState == "ai_unconfirmed")
        #expect(unconfirmedDetails.fieldEvidence?["glassesStyle"]?.confirmationState == "ai_unconfirmed")
    }

    @Test
    func unconfirmedSecondaryAttributesWithoutStoredValuesKeepUnknownEvidence() {
        let projected = LegacyItemAdapter.project(item(
            id: "ai-empty-details-01",
            name: "未填写配饰属性",
            source: "ai",
            unconfirmed: ["jewelrySub", "metal", "hatStyle", "glassesStyle"]
        ))
        #expect(projected.jewelrySubtype == nil)
        #expect(projected.metal == nil)
        #expect(projected.hatStyle == nil)
        #expect(projected.glassesStyle == nil)
        for key in ["jewelrySubtype", "metal", "hatStyle", "glassesStyle"] {
            #expect(projected.fieldEvidence?[key]?.attribute == key)
            #expect(projected.fieldEvidence?[key]?.source == "ai")
            #expect(projected.fieldEvidence?[key]?.confirmationState == "ai_unconfirmed")
            #expect(projected.fieldEvidence?[key]?.confidence == 0)
            #expect(projected.fieldEvidence?[key]?.originalItemID == "ai-empty-details-01")
        }
    }

    @Test
    func unconfirmedInferenceProposalIsRecordedButNeverPromotedToKnownValues() {
        let garment = StylingGarment(id: "proposal-unknown-01", name: "未分类配饰", role: .accessory)
        let result = AccessoryInventoryClassifier.classify(
            garment,
            aiInference: AccessoryRecognitionInference(
                accessoryKind: .jewelry,
                jewelrySubtype: "chain_fine",
                metal: "gold",
                hatStyle: "beret",
                glassesStyle: "round"
            )
        )
        #expect(result.accessoryKind == nil)
        #expect(result.jewelrySubtype == nil)
        #expect(result.metal == nil)
        #expect(result.hatStyle == nil)
        #expect(result.glassesStyle == nil)
        #expect(result.fieldEvidence?["accessoryKind"]?.confirmationState == "ai_unconfirmed")
        #expect(result.fieldEvidence?["jewelrySubtype"]?.confirmationState == "ai_unconfirmed")
        #expect(result.fieldEvidence?["metal"]?.confirmationState == "ai_unconfirmed")
        #expect(result.fieldEvidence?["hatStyle"]?.confirmationState == "ai_unconfirmed")
        #expect(result.fieldEvidence?["glassesStyle"]?.confirmationState == "ai_unconfirmed")
    }

    @Test
    func accessorySecondaryAttributesCarryIndependentSourceAndItemEvidence() {
        let projected = LegacyItemAdapter.project(item(
            id: "manual-details-01",
            name: "合成首饰",
            tag: "jewelry",
            jewelrySub: "chain_fine",
            metal: "silver",
            hatStyle: "baseball",
            glassesStyle: "round"
        ))
        for key in ["jewelrySubtype", "metal", "hatStyle", "glassesStyle"] {
            #expect(projected.fieldEvidence?[key]?.confirmationState == "manually_confirmed")
            #expect(projected.fieldEvidence?[key]?.source == "手动")
            #expect(projected.fieldEvidence?[key]?.originalItemID == "manual-details-01")
        }
        #expect(projected.jewelrySubtype == "chain_fine")
        #expect(projected.metal == "silver")
        #expect(projected.hatStyle == "baseball")
        #expect(projected.glassesStyle == "round")
        for key in ["jewelrySubtype", "metal", "hatStyle", "glassesStyle"] {
            #expect(projected.fieldEvidence?[key]?.attribute == key)
            #expect(projected.fieldEvidence?[key]?.confidence == 1)
        }
    }

    @Test
    func accessoryClassificationDoesNotNarrowTheRealKnowledgeRegistry() throws {
        let registry = try registry()
        let before = registry.searchAccessories(context: KnowledgeRetrievalContext())
        let after = registry.searchAccessories(context: KnowledgeRetrievalContext(
            scenes: ["wedding"],
            garmentRoles: ["shoes"],
            preferredStyleExpressions: ["experimental"]
        ))
        #expect(before.map { $0.item.id } == ["synthetic-rule-a", "synthetic-rule-b", "synthetic-rule-z"])
        #expect(after.map { $0.item.id } == before.map(\.item.id))
        #expect(after.count == 3)
        #expect(after.map { $0.item.priorityLevel } == [5, 5, 2])
    }

    @Test
    func classifierLeavesNonAccessoryRolesUnchanged() {
        let garment = StylingGarment(id: "top-unknown-01", name: "帽子图案上衣", role: .top)
        let result = AccessoryInventoryClassifier.classify(
            garment,
            aiInference: AccessoryRecognitionInference(accessoryKind: .hat)
        )
        #expect(result == garment)
        #expect(result.accessoryKind == nil)
    }

    @Test
    func accessoryKindAdditionRemainsBackwardCompatibleWithOlderGarmentPayloads() throws {
        let garment = StylingGarment(id: "legacy-decode-01", name: "旧配饰", role: .accessory, accessoryKind: .scarf)
        let encoded = try JSONEncoder().encode(garment)
        var object = try #require(JSONSerialization.jsonObject(with: encoded) as? [String: Any])
        object.removeValue(forKey: "accessoryKind")
        let legacyPayload = try JSONSerialization.data(withJSONObject: object)
        let decoded = try JSONDecoder().decode(StylingGarment.self, from: legacyPayload)
        #expect(decoded.accessoryKind == nil)
        #expect(decoded.id == garment.id)
        #expect(decoded.role == .accessory)
    }
}


extension AccessoryInventoryClassifierTests {
    @Test func unknownCategoryPreservesOnlyNormalizedManualAccessoryKindConfirmation() {
        func garment(state: String) -> StylingGarment {
            StylingGarment(
                id: "normalized-manual-kind", name: "待确认配饰", role: .accessory,
                accessoryKind: .jewelry, isCategoryKnown: false,
                fieldEvidence: ["accessoryKind": StylingAttributeEvidence(
                    attribute: "accessoryKind", source: "manual", confirmationState: state,
                    confidence: 1, originalItemID: "normalized-manual-kind"
                )]
            )
        }
        let normalizedManual = AccessoryInventoryClassifier.classify(
            garment(state: "  MANUALLY_CONFIRMED  "),
            aiInference: AccessoryRecognitionInference(accessoryKind: .scarf)
        )
        #expect(normalizedManual.accessoryKind == .jewelry)

        let unconfirmed = AccessoryInventoryClassifier.classify(
            garment(state: " AI_UNCONFIRMED "),
            aiInference: AccessoryRecognitionInference(accessoryKind: .scarf)
        )
        #expect(unconfirmed.accessoryKind == nil)
        #expect(unconfirmed.fieldEvidence?["accessoryKind"]?.confirmationState == "ai_unconfirmed")
    }
}



extension AccessoryInventoryClassifierTests {
    @Test func unknownTopLevelCategoryQuarantinesUnconfirmedSecondaryAttributes() {
        let source = item(
            id: "unknown-slot-secondaries",
            name: "未确认配饰",
            source: "ai",
            jewelrySub: "chain_fine",
            metal: "silver",
            hatStyle: "baseball",
            glassesStyle: "round",
            unconfirmed: ["slot"]
        )
        let projected = LegacyItemAdapter.project(source)

        #expect(!projected.isCategoryKnown)
        #expect(projected.jewelrySubtype == nil)
        #expect(projected.metal == nil)
        #expect(projected.hatStyle == nil)
        #expect(projected.glassesStyle == nil)
        for key in ["jewelrySubtype", "metal", "hatStyle", "glassesStyle"] {
            #expect(projected.fieldEvidence?[key]?.confirmationState == "ai_unconfirmed")
            #expect(projected.fieldEvidence?[key]?.confidence == 0)
            #expect(projected.fieldEvidence?[key]?.source == "ai_inference")
            #expect(!StylingAttributeConfirmation.isConfirmed(key, for: projected))
        }
    }

    @Test func manuallyConfirmedSecondaryAttributesSurviveUnknownTopLevelCategory() {
        let source = item(
            id: "manual-secondaries-unknown-slot",
            name: "手动确认二级属性",
            source: "手动",
            jewelrySub: "chain_fine",
            metal: "gold",
            hatStyle: "wide",
            glassesStyle: "thin",
            unconfirmed: ["slot"]
        )
        let projected = LegacyItemAdapter.project(source)

        #expect(!projected.isCategoryKnown)
        #expect(projected.jewelrySubtype == "chain_fine")
        #expect(projected.metal == "gold")
        #expect(projected.hatStyle == "wide")
        #expect(projected.glassesStyle == "thin")
        for key in ["jewelrySubtype", "metal", "hatStyle", "glassesStyle"] {
            #expect(projected.fieldEvidence?[key]?.confirmationState == "manually_confirmed")
            #expect(StylingAttributeConfirmation.isConfirmed(key, for: projected))
        }
    }
}
