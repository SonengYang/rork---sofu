import Foundation
import Testing
@testable import StylingCore

struct LegacyTechniqueAdapterTests {
    private func record(id: String = "technique-permanent-001") -> LegacyTechniqueRecord {
        LegacyTechniqueRecord(
            id: id, name: "高腰线", category: "比例技巧",
            techniqueGroup: "proportion", how: "通过上衣收束或下装腰线建立视觉重心。",
            description: "适用于需要明确腰线的搭配。",
            tags: ["比例", "腰线"], applicableGarmentRoles: ["top", "bottom"],
            visualObservations: ["腰线位置"], expectedEffects: ["优化上下身比例"],
            limitations: ["不适用于所有版型"], examples: ["短上衣搭配高腰裤"],
            applicability: KnowledgeApplicability(garmentRoles: ["top", "bottom"], scenes: ["日常"]),
            relations: [],
            provenance: KnowledgeProvenance(source: "legacy-fixture", reference: "source-row-1")
        )
    }

    @Test func mapsTechniqueFieldsAndPermanentIDWithoutGeneratingIdentity() throws {
        let mapped = try LegacyTechniqueAdapter.adapt(record(), schemaVersion: 1, dataVersion: "1.0.0")
        #expect(mapped.id == "technique-permanent-001")
        #expect(mapped.metadata.library == .technique)
        #expect(mapped.metadata.name == "高腰线")
        #expect(mapped.metadata.category == "比例技巧")
        #expect(mapped.techniqueGroup == "proportion")
        #expect(mapped.how == "通过上衣收束或下装腰线建立视觉重心。")
        #expect(mapped.applicableGarmentRoles == ["top", "bottom"])
        #expect(mapped.visualObservations == ["腰线位置"])
        #expect(mapped.expectedEffects == ["优化上下身比例"])
        #expect(mapped.limitations == ["不适用于所有版型"])
        #expect(mapped.examples == ["短上衣搭配高腰裤"])
        #expect(mapped.metadata.applicability.scenes == ["日常"])
        #expect(mapped.metadata.provenance.reference == "source-row-1")
    }

    @Test func repeatedAdaptationKeepsTheSameSourceIdentity() throws {
        let first = try LegacyTechniqueAdapter.adapt(record(), schemaVersion: 1, dataVersion: "1.0.0")
        let second = try LegacyTechniqueAdapter.adapt(record(), schemaVersion: 1, dataVersion: "1.0.0")
        #expect(first.id == second.id)
        #expect(first == second)
    }

    @Test func missingStableIDAndRequiredFieldsFailExplicitly() {
        #expect(throws: LegacyTechniqueAdapterError.missingStableID) {
            try LegacyTechniqueAdapter.adapt(record(id: "  "), schemaVersion: 1, dataVersion: "1.0.0")
        }
        var invalid = record()
        invalid = LegacyTechniqueRecord(
            id: invalid.id, name: " ", category: invalid.category,
            techniqueGroup: invalid.techniqueGroup, how: invalid.how,
            description: invalid.description, tags: invalid.tags,
            applicableGarmentRoles: invalid.applicableGarmentRoles,
            visualObservations: invalid.visualObservations, expectedEffects: invalid.expectedEffects,
            limitations: invalid.limitations, examples: invalid.examples,
            applicability: invalid.applicability, relations: invalid.relations, provenance: invalid.provenance
        )
        #expect(throws: LegacyTechniqueAdapterError.invalidRequiredField("name")) {
            try LegacyTechniqueAdapter.adapt(invalid, schemaVersion: 1, dataVersion: "1.0.0")
        }
    }

    @Test func rejectsNonCanonicalStableIDInsteadOfTrimmingIt() {
        #expect(throws: LegacyTechniqueAdapterError.nonCanonicalID) {
            try LegacyTechniqueAdapter.adapt(record(id: " technique-001 "), schemaVersion: 1, dataVersion: "1.0.0")
        }
    }
}
