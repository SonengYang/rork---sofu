import Foundation
import Testing
@testable import StylingCore

struct LegacyStyleAnchorAdapterTests {
    private func record() -> LegacyStyleAnchorRecord {
        LegacyStyleAnchorRecord(
            id: "anchor-permanent-014", anchorHash: "stable-hash-014", gender: "unisex",
            category: "日系极简", scene: ["日常", "周末"], bodyType: ["直线型"],
            designParams: ["colorStrategy": "analogous", "materialTendency": "structured", "fitType": "上宽松+下直筒"],
            slots: [LegacyStyleAnchorSlot(slot: "top", type: "衬衫", color: "棕", fit: "宽松")],
            tips: "通过清晰腰线与材质层次建立整体比例。"
        )
    }

    @Test func mapsEveryStructuredAnchorFieldAndKeepsStableID() throws {
        let mapped = try LegacyStyleAnchorAdapter.adapt(
            record(), schemaVersion: 1, dataVersion: "1.0.0",
            provenance: KnowledgeProvenance(source: "legacy-fixture")
        )
        #expect(mapped.id == "anchor-permanent-014")
        #expect(mapped.anchorHash == "stable-hash-014")
        #expect(mapped.gender == "unisex")
        #expect(mapped.metadata.category == "日系极简")
        #expect(mapped.scene == ["日常", "周末"])
        #expect(mapped.bodyType == ["直线型"])
        #expect(mapped.designParams == ["colorStrategy": "analogous", "materialTendency": "structured", "fitType": "上宽松+下直筒"])
        #expect(mapped.slots == [KnowledgeAnchorSlot(slot: "top", type: "衬衫", color: "棕", fit: "宽松")])
        #expect(mapped.tips == "通过清晰腰线与材质层次建立整体比例。")
        #expect(mapped.metadata.applicability.scenes == ["日常", "周末"])
        #expect(mapped.metadata.applicability.bodyConditions == ["直线型"])
    }

    @Test func rejectsLegacyStyleAndItemsStringPayloadExplicitly() throws {
        let legacy = """
        {"id":"old-anchor-1","style":"日系","items":"白衬衫+黑裤子","tips":"自由文本"}
        """
        #expect(throws: LegacyStyleAnchorAdapterError.unsupportedLegacyStyleItemsFormat) {
            try LegacyStyleAnchorAdapter.decodeStructuredRecord(from: Data(legacy.utf8))
        }
    }

    @Test func malformedOrIncompleteStructuredAnchorFailsInsteadOfGuessing() throws {
        let missingCategory = """
        {"id":"anchor-1","anchorHash":"h1","gender":"unisex","scene":[],"bodyType":[],"designParams":{},"slots":[],"tips":"说明"}
        """
        #expect(throws: LegacyStyleAnchorAdapterError.invalidStructuredPayload) {
            try LegacyStyleAnchorAdapter.decodeStructuredRecord(from: Data(missingCategory.utf8))
        }
        let mappedRecord = LegacyStyleAnchorRecord(
            id: " ", anchorHash: nil, gender: nil, category: "类别", scene: [],
            bodyType: nil, designParams: [:], slots: [], tips: "说明"
        )
        #expect(throws: LegacyStyleAnchorAdapterError.missingStableID) {
            try LegacyStyleAnchorAdapter.adapt(mappedRecord, schemaVersion: 1, dataVersion: "1.0.0", provenance: KnowledgeProvenance(source: "fixture"))
        }
    }

    @Test func decodeRequiresStructuredFieldsAndNeverMapsStyleOrItemsByGuessing() throws {
        let structured = """
        {"id":"anchor-structured-1","anchorHash":"h1","gender":"unisex","category":"自然风格","scene":["日常"],"bodyType":[],"designParams":{"colorStrategy":"earth_tone"},"slots":[],"tips":"自然材质与低饱和色。"}
        """
        let decoded = try LegacyStyleAnchorAdapter.decodeStructuredRecord(from: Data(structured.utf8))
        #expect(decoded.id == "anchor-structured-1")
        #expect(decoded.category == "自然风格")
        #expect(decoded.designParams["colorStrategy"] == "earth_tone")
    }

    @Test func rejectsNonCanonicalStableIDInsteadOfTrimmingIt() throws {
        let original = record()
        let invalid = LegacyStyleAnchorRecord(
            id: " anchor-permanent-014 ", anchorHash: original.anchorHash, gender: original.gender,
            category: original.category, scene: original.scene, bodyType: original.bodyType,
            designParams: original.designParams, slots: original.slots, tips: original.tips
        )
        #expect(throws: LegacyStyleAnchorAdapterError.nonCanonicalID) {
            try LegacyStyleAnchorAdapter.adapt(invalid, schemaVersion: 1, dataVersion: "1.0.0",
                provenance: KnowledgeProvenance(source: "legacy-fixture"))
        }
    }
}



extension LegacyStyleAnchorAdapterTests {
    @Test func structuredAnchorPreservesSceneAndDesignParameterEntriesVerbatim() throws {
        let structured = """
        {"id":"anchor-boundary-01","anchorHash":"","gender":"unisex","category":"结构化锚点","scene":["日常","  ","周末","日常"],"bodyType":["直线型","直线型"],"designParams":{"colorStrategy":"earth_tone","":"保留原始空 key","fitType":""},"slots":[{"slot":"top","type":"衬衫","color":"棕","fit":"宽松"},{"slot":"top","type":"针织","color":"米色","fit":"合身"}],"tips":"保留明确说明。"}
        """
        let decoded = try LegacyStyleAnchorAdapter.decodeStructuredRecord(from: Data(structured.utf8))
        let mapped = try LegacyStyleAnchorAdapter.adapt(
            decoded, schemaVersion: 1, dataVersion: "1.0.0",
            provenance: KnowledgeProvenance(source: "fixture")
        )

        #expect(mapped.id == "anchor-boundary-01")
        #expect(mapped.anchorHash == "")
        #expect(mapped.scene == ["日常", "  ", "周末", "日常"])
        #expect(mapped.bodyType == ["直线型", "直线型"])
        #expect(mapped.designParams[""] == "保留原始空 key")
        #expect(mapped.designParams["fitType"] == "")
        #expect(mapped.slots.count == 2)
        #expect(mapped.slots[0].slot == "top")
        #expect(mapped.slots[1].type == "针织")
    }

    @Test func missingAnchorHashRemainsNilWithoutManufacturingIdentity() throws {
        let structured = """
        {"id":"anchor-no-hash","gender":"unisex","category":"自然风格","scene":["日常"],"bodyType":[],"designParams":{},"slots":[],"tips":"说明"}
        """
        let decoded = try LegacyStyleAnchorAdapter.decodeStructuredRecord(from: Data(structured.utf8))
        let mapped = try LegacyStyleAnchorAdapter.adapt(
            decoded, schemaVersion: 1, dataVersion: "1.0.0",
            provenance: KnowledgeProvenance(source: "fixture")
        )
        #expect(mapped.id == "anchor-no-hash")
        #expect(mapped.anchorHash == nil)
    }
}
