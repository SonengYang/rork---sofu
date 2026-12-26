import Foundation
import Testing
@testable import StylingCore

struct KnowledgeRegistryTests {
    private func manifest(
        techniqueVersion: String = "1.0.0",
        accessoryVersion: String = "1.0.0",
        anchorVersion: String = "1.0.0"
    ) -> KnowledgeManifest {
        KnowledgeManifest(
            manifestVersion: 1,
            releaseID: "knowledge-test-release",
            publishedAt: "2026-12-24T00:00:00Z",
            libraries: KnowledgeLibraryVersions(
                techniques: KnowledgeLibraryVersion(schemaVersion: 1, dataVersion: techniqueVersion, contentHash: "sha256:techniques"),
                accessories: KnowledgeLibraryVersion(schemaVersion: 1, dataVersion: accessoryVersion, contentHash: "sha256:accessories"),
                anchors: KnowledgeLibraryVersion(schemaVersion: 1, dataVersion: anchorVersion, contentHash: "sha256:anchors")
            )
        )
    }

    private func metadata(
        id: String,
        library: KnowledgeLibrary,
        dataVersion: String = "1.0.0",
        schemaVersion: Int = 1
    ) -> KnowledgeEntryMetadata {
        KnowledgeEntryMetadata(
            id: id,
            library: library,
            schemaVersion: schemaVersion,
            dataVersion: dataVersion,
            name: "知识 \(id)",
            category: "测试分类",
            provenance: KnowledgeProvenance(source: "unit-test")
        )
    }

    private func snapshot() -> KnowledgeSnapshot {
        KnowledgeSnapshot(
            manifest: manifest(),
            techniques: [
                TechniqueKnowledge(
                    metadata: metadata(id: "technique-color-001", library: .technique),
                    techniqueGroup: "颜色",
                    how: "使用鞋包呼应上衣颜色。",
                    visualObservations: ["鞋包与上衣的颜色关系"]
                )
            ],
            accessories: [
                AccessoryKnowledgeRule(
                    metadata: metadata(id: "accessory-rule-002", library: .accessory),
                    triggerCondition: ["neckline": "高领,半高领", "scene": "通勤"],
                    suggestedType: "短项链",
                    priorityLevel: 2
                ),
                AccessoryKnowledgeRule(
                    metadata: metadata(id: "accessory-rule-001", library: .accessory),
                    triggerCondition: ["neckline": "高领"],
                    suggestedType: "耳饰",
                    priorityLevel: 2
                ),
                AccessoryKnowledgeRule(
                    metadata: metadata(id: "accessory-rule-003", library: .accessory),
                    triggerCondition: ["scene": "周末"],
                    suggestedType: "休闲包",
                    priorityLevel: 5
                )
            ],
            anchors: [
                StyleAnchorKnowledge(
                    metadata: metadata(id: "anchor-open-style-001", library: .anchor),
                    tips: "仅作为风格表达参考。"
                )
            ]
        )
    }

    @Test func registryProvidesAllThreeLibrariesAndStableIDLookups() throws {
        let registry = try KnowledgeRegistry(snapshot: snapshot())

        #expect(registry.techniques().map(\.id) == ["technique-color-001"])
        #expect(registry.accessories().map(\.id) == ["accessory-rule-003", "accessory-rule-001", "accessory-rule-002"])
        #expect(registry.anchors().map(\.id) == ["anchor-open-style-001"])
        #expect(registry.technique(id: "technique-color-001")?.how == "使用鞋包呼应上衣颜色。")
        #expect(registry.accessory(id: "accessory-rule-002")?.triggerCondition["neckline"] == "高领,半高领")
        #expect(registry.anchor(id: "anchor-open-style-001")?.tips == "仅作为风格表达参考。")
        #expect(registry.technique(id: "missing") == nil)
    }

    @Test func duplicateKnowledgeIDAcrossLibrariesIsRejected() throws {
        var value = snapshot()
        value.anchors[0].metadata.id = "technique-color-001"

        #expect(throws: KnowledgeRegistryError.duplicateID("technique-color-001")) {
            try KnowledgeRegistry(snapshot: value)
        }
    }

    @Test func wrongLibraryDeclarationIsRejected() throws {
        var value = snapshot()
        value.techniques[0].metadata.library = .anchor

        #expect(throws: KnowledgeRegistryError.wrongLibrary(
            id: "technique-color-001", expected: .technique, actual: .anchor
        )) {
            try KnowledgeRegistry(snapshot: value)
        }
    }

    @Test func schemaVersionMismatchIsRejected() throws {
        var value = snapshot()
        value.techniques[0].metadata.schemaVersion = 2

        #expect(throws: KnowledgeRegistryError.unsupportedSchemaVersion(
            id: "technique-color-001", expected: 1, actual: 2
        )) {
            try KnowledgeRegistry(snapshot: value)
        }
    }

    @Test func dataVersionMismatchIsRejected() throws {
        var value = snapshot()
        value.techniques[0].metadata.dataVersion = "1.1.0"

        #expect(throws: KnowledgeRegistryError.dataVersionMismatch(
            id: "technique-color-001", expected: "1.0.0", actual: "1.1.0"
        )) {
            try KnowledgeRegistry(snapshot: value)
        }
    }

    @Test func invalidManifestIsRejected() throws {
        var value = snapshot()
        value.manifest.releaseID = "  "

        #expect(throws: KnowledgeRegistryError.invalidManifest) {
            try KnowledgeRegistry(snapshot: value)
        }
    }

    @Test func emptyKnowledgeIDIsRejected() throws {
        var value = snapshot()
        value.techniques[0].metadata.id = "   "

        #expect(throws: KnowledgeRegistryError.emptyID(library: .technique)) {
            try KnowledgeRegistry(snapshot: value)
        }
    }

    @Test func accessoryTriggerTextIsPreservedWithoutReinterpretingLegacySeparators() throws {
        let registry = try KnowledgeRegistry(snapshot: snapshot())
        let rule = try #require(registry.accessory(id: "accessory-rule-002"))

        #expect(rule.triggerCondition["neckline"] == "高领,半高领")
        #expect(rule.triggerCondition["scene"] == "通勤")
        #expect(rule.priorityLevel == 2)
    }

    @Test func legacyStyleAndItemsStringPayloadIsNotSilentlyDecodedAsStructuredAnchor() {
        let legacy = """
        {
          "id": "legacy-anchor",
          "style": "旧风格",
          "items": "白衬衫+黑裤子",
          "tips": "旧格式"
        }
        """

        #expect(throws: DecodingError.self) {
            try JSONDecoder().decode(StyleAnchorKnowledge.self, from: Data(legacy.utf8))
        }
    }

    @Test func knowledgeSnapshotCodableRoundTripPreservesLibraryRecords() throws {
        let original = snapshot()
        let data = try JSONEncoder().encode(original)
        let decoded = try JSONDecoder().decode(KnowledgeSnapshot.self, from: data)
        let registry = try KnowledgeRegistry(snapshot: decoded)

        #expect(registry.techniques().count == 1)
        #expect(registry.accessories().count == 3)
        #expect(registry.anchors().count == 1)
        #expect(registry.accessory(id: "accessory-rule-002")?.triggerCondition["neckline"] == "高领,半高领")
    }

    @Test func knowledgeEvidenceRetainsEntryVersionAndActualGarmentIDs() {
        let evidence = KnowledgeEvidenceReference(
            knowledgeID: "technique-color-001",
            library: .technique,
            dataVersion: "1.0.0",
            relatedGarmentIDs: ["owned-top-17", "owned-shoes-08"],
            observationIDs: ["photo-observation-03"]
        )

        #expect(evidence.knowledgeID == "technique-color-001")
        #expect(evidence.library == .technique)
        #expect(evidence.dataVersion == "1.0.0")
        #expect(evidence.relatedGarmentIDs == ["owned-top-17", "owned-shoes-08"])
        #expect(evidence.observationIDs == ["photo-observation-03"])
    }

    @Test func emptyTechniqueGroupIsRejected() throws {
        var value = snapshot()
        value.techniques[0].techniqueGroup = " \n "
        #expect(throws: KnowledgeRegistryError.invalidBusinessField(
            id: "technique-color-001", field: "techniqueGroup"
        )) {
            try KnowledgeRegistry(snapshot: value)
        }
    }

    @Test func emptyTechniqueHowIsRejected() throws {
        var value = snapshot()
        value.techniques[0].how = "\t "
        #expect(throws: KnowledgeRegistryError.invalidBusinessField(
            id: "technique-color-001", field: "how"
        )) {
            try KnowledgeRegistry(snapshot: value)
        }
    }

    @Test func emptyAccessorySuggestedTypeIsRejected() throws {
        var value = snapshot()
        value.accessories[0].suggestedType = "  "
        #expect(throws: KnowledgeRegistryError.invalidBusinessField(
            id: "accessory-rule-002", field: "suggestedType"
        )) {
            try KnowledgeRegistry(snapshot: value)
        }
    }

    @Test func emptyAccessoryTriggerConditionIsRejected() throws {
        var value = snapshot()
        value.accessories[0].triggerCondition = [:]
        #expect(throws: KnowledgeRegistryError.invalidBusinessField(
            id: "accessory-rule-002", field: "triggerCondition"
        )) {
            try KnowledgeRegistry(snapshot: value)
        }
    }

    @Test func emptyAnchorTipsIsRejected() throws {
        var value = snapshot()
        value.anchors[0].tips = "\n  "
        #expect(throws: KnowledgeRegistryError.invalidBusinessField(
            id: "anchor-open-style-001", field: "tips"
        )) {
            try KnowledgeRegistry(snapshot: value)
        }
    }

    @Test func validKnowledgeRecordsStillRegisterWithOptionalFieldsEmpty() throws {
        let registry = try KnowledgeRegistry(snapshot: snapshot())
        #expect(registry.techniques().count == 1)
        #expect(registry.accessories().count == 3)
        #expect(registry.anchors().count == 1)
        #expect(registry.technique(id: "technique-color-001")?.visualObservations == ["鞋包与上衣的颜色关系"])
        #expect(registry.anchor(id: "anchor-open-style-001")?.slots.isEmpty == true)
    }

    @Test func emptyCustomConditionFieldIsRejected() throws {
        var value = snapshot()
        value.techniques[0].metadata.applicability.customConditions = [
            KnowledgeCondition(field: "  ", operation: .equals, values: ["red"])
        ]
        #expect(throws: KnowledgeRegistryError.invalidBusinessField(
            id: "technique-color-001",
            field: "applicability.customConditions[0].field"
        )) {
            try KnowledgeRegistry(snapshot: value)
        }
    }

    @Test func validCustomConditionAndValidAnchorSlotsStillRegister() throws {
        var value = snapshot()
        value.techniques[0].metadata.applicability.customConditions = [
            KnowledgeCondition(field: "colorFamily", operation: .oneOf, values: ["冷色"])
        ]
        value.anchors[0].slots = [
            KnowledgeAnchorSlot(slot: "上衣", type: "针织", color: "米白", fit: "宽松")
        ]
        let registry = try KnowledgeRegistry(snapshot: value)
        #expect(registry.technique(id: "technique-color-001")?.metadata.applicability.customConditions.count == 1)
        #expect(registry.anchor(id: "anchor-open-style-001")?.slots.count == 1)
    }

    @Test func blankAnchorSlotFieldIsRejected() throws {
        let blankSlots: [String: KnowledgeAnchorSlot] = [
            "slot": KnowledgeAnchorSlot(slot: "  ", type: "针织", color: "米白", fit: "宽松"),
            "type": KnowledgeAnchorSlot(slot: "上衣", type: "\t", color: "米白", fit: "宽松"),
            "color": KnowledgeAnchorSlot(slot: "上衣", type: "针织", color: "\n", fit: "宽松"),
            "fit": KnowledgeAnchorSlot(slot: "上衣", type: "针织", color: "米白", fit: "  ")
        ]
        for (field, slot) in blankSlots {
            var value = snapshot()
            value.anchors[0].slots = [slot]
            #expect(throws: KnowledgeRegistryError.invalidBusinessField(
                id: "anchor-open-style-001",
                field: "slots[0].\(field)"
            )) {
                try KnowledgeRegistry(snapshot: value)
            }
        }
    }


    @Test func nonCanonicalKnowledgeRecordIDIsRejectedWithoutNormalization() throws {
        var value = snapshot()
        value.techniques[0].metadata.id = " technique-color-001 "
        #expect(throws: KnowledgeRegistryError.invalidMetadata(id: " technique-color-001 ")) {
            try KnowledgeRegistry(snapshot: value)
        }
    }

    @Test func nonCanonicalRelationTargetIDIsRejectedWithoutNormalization() throws {
        var value = snapshot()
        value.accessories[0].metadata.relations = [
            KnowledgeRelation(
                targetLibrary: .anchor,
                targetID: " anchor-open-style-001 ",
                relationType: "complements"
            )
        ]
        #expect(throws: KnowledgeRegistryError.invalidRelation(
            sourceID: "accessory-rule-002",
            targetID: " anchor-open-style-001 "
        )) {
            try KnowledgeRegistry(snapshot: value)
        }
    }

    @Test func canonicalKnowledgeIDsStillLoadAndResolveRelations() throws {
        var value = snapshot()
        value.accessories[0].metadata.relations = [
            KnowledgeRelation(
                targetLibrary: .anchor,
                targetID: "anchor-open-style-001",
                relationType: "complements"
            )
        ]

        let registry = try KnowledgeRegistry(snapshot: value)
        let encoded = try JSONEncoder().encode(value)
        let loaded = try KnowledgeLoader.load(from: encoded)

        for current in [registry, loaded] {
            let hits = try current.related(to: "accessory-rule-002", in: .accessory)
            #expect(hits.count == 1)
            if case let .anchor(anchor)? = hits.first {
                #expect(anchor.id == "anchor-open-style-001")
            } else {
                #expect(Bool(false))
            }
        }
    }

}


extension KnowledgeRegistryTests {
    @Test func nonCanonicalRelationTypeIsRejectedWithoutNormalization() throws {
        var value = snapshot()
        value.accessories[0].metadata.relations = [
            KnowledgeRelation(targetLibrary: .anchor, targetID: "anchor-open-style-001", relationType: " complements ")
        ]
        #expect(throws: KnowledgeRegistryError.invalidRelation(sourceID: "accessory-rule-002", targetID: "anchor-open-style-001")) {
            try KnowledgeRegistry(snapshot: value)
        }
        value.accessories[0].metadata.relations = [
            KnowledgeRelation(targetLibrary: .anchor, targetID: "anchor-open-style-001", relationType: "complements")
        ]
        #expect(throws: Never.self) { try KnowledgeRegistry(snapshot: value) }
    }

    @Test func duplicateRelationIsRejectedButDifferentTypesAreAllowed() throws {
        var value = snapshot()
        let relation = KnowledgeRelation(targetLibrary: .anchor, targetID: "anchor-open-style-001", relationType: "complements")
        value.accessories[0].metadata.relations = [relation, relation]
        #expect(throws: KnowledgeRegistryError.invalidRelation(sourceID: "accessory-rule-002", targetID: "anchor-open-style-001")) {
            try KnowledgeRegistry(snapshot: value)
        }
        value.accessories[0].metadata.relations = [
            relation,
            KnowledgeRelation(targetLibrary: .anchor, targetID: "anchor-open-style-001", relationType: "contrasts")
        ]
        #expect(throws: Never.self) { try KnowledgeRegistry(snapshot: value) }
    }
}


extension KnowledgeRegistryTests {
    @Test func relationStrengthRejectsNonFiniteAndOutOfRangeValues() throws {
        for strength in [Double.nan, .infinity, -.infinity, -0.001, 1.001] {
            var value = snapshot()
            value.accessories[0].metadata.relations = [
                KnowledgeRelation(
                    targetLibrary: .anchor, targetID: "anchor-open-style-001",
                    relationType: "complements", strength: strength
                )
            ]
            #expect(throws: KnowledgeRegistryError.invalidRelation(
                sourceID: "accessory-rule-002", targetID: "anchor-open-style-001"
            )) {
                try KnowledgeRegistry(snapshot: value)
            }
        }

        for strength in [0.0, 1.0, nil] as [Double?] {
            var value = snapshot()
            value.accessories[0].metadata.relations = [
                KnowledgeRelation(
                    targetLibrary: .anchor, targetID: "anchor-open-style-001",
                    relationType: "complements", strength: strength
                )
            ]
            #expect(throws: Never.self) {
                try KnowledgeRegistry(snapshot: value)
            }
        }
    }
}


extension KnowledgeRegistryTests {
    @Test func testMalformedAccessoryTriggerConditionIsRejected() throws {
        let malformedConditions: [[String: String]] = [
            [" \t ": "通勤"],
            ["scene": " \t "],
            ["scene": ",通勤"],
            ["scene": "通勤,"],
            ["scene": "通勤,,周末"]
        ]

        for condition in malformedConditions {
            var value = snapshot()
            value.accessories[0].triggerCondition = condition
            #expect(throws: KnowledgeRegistryError.invalidBusinessField(
                id: "accessory-rule-002", field: "triggerCondition"
            )) {
                try KnowledgeRegistry(snapshot: value)
            }
        }
    }

    @Test func testRelationIdentityDoesNotCollideWhenComponentsContainSeparators() throws {
        var value = snapshot()
        value.anchors.append(
            StyleAnchorKnowledge(metadata: metadata(id: "a:b", library: .anchor), tips: "冒号目标一")
        )
        value.anchors.append(
            StyleAnchorKnowledge(metadata: metadata(id: "a", library: .anchor), tips: "冒号目标二")
        )
        value.accessories[0].metadata.relations = [
            KnowledgeRelation(targetLibrary: .anchor, targetID: "a:b", relationType: "c"),
            KnowledgeRelation(targetLibrary: .anchor, targetID: "a", relationType: "b:c")
        ]

        #expect(throws: Never.self) {
            try KnowledgeRegistry(snapshot: value)
        }

        let duplicate = value.accessories[0].metadata.relations[0]
        value.accessories[0].metadata.relations = [duplicate, duplicate]
        #expect(throws: KnowledgeRegistryError.invalidRelation(
            sourceID: "accessory-rule-002", targetID: "a:b"
        )) {
            try KnowledgeRegistry(snapshot: value)
        }
    }
}
