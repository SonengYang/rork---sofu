import Foundation
import Testing
@testable import StylingCore

struct LegacyAccessoryRuleAdapterTests {
    private func record(
        id: String,
        priority: Int,
        conditions: [String: String] = ["neckline": "高领,半高领", "scene": "通勤"]
    ) -> LegacyAccessoryRuleRecord {
        LegacyAccessoryRuleRecord(
            id: id, name: "围巾建议", category: "颈部配饰",
            description: "根据领口与场景提供配饰建议。", tags: ["围巾"],
            triggerCondition: conditions, suggestedType: "围巾", priorityLevel: priority,
            absenceTips: ["可不佩戴"], visualObservations: ["颈部留白"],
            expectedEffects: ["平衡颈部比例"], imagePromptModifier: nil,
            applicability: KnowledgeApplicability(scenes: ["通勤"]),
            relations: [], provenance: KnowledgeProvenance(source: "legacy-fixture")
        )
    }

    @Test func preservesRawConditionsAndMapsPermanentIdentity() throws {
        let mapped = try LegacyAccessoryRuleAdapter.adapt(record(id: "accessory-rule-007", priority: 4), schemaVersion: 1, dataVersion: "1.0.0")
        #expect(mapped.id == "accessory-rule-007")
        #expect(mapped.metadata.library == .accessory)
        #expect(mapped.triggerCondition == ["neckline": "高领,半高领", "scene": "通勤"])
        #expect(mapped.priorityLevel == 4)
        #expect(mapped.suggestedType == "围巾")
    }

    @Test func differentConditionsAreANDAndCommaAlternativesAreOR() throws {
        let conditions = ["neckline": "高领,半高领", "scene": "通勤"]
        #expect(try LegacyAccessoryConditionParser.matches(triggerCondition: conditions, observedValues: ["neckline": "高领", "scene": "通勤"]))
        #expect(try LegacyAccessoryConditionParser.matches(triggerCondition: conditions, observedValues: ["neckline": "半高领", "scene": "通勤"]))
        #expect(!(try LegacyAccessoryConditionParser.matches(triggerCondition: conditions, observedValues: ["neckline": "圆领", "scene": "通勤"])))
        #expect(!(try LegacyAccessoryConditionParser.matches(triggerCondition: conditions, observedValues: ["neckline": "高领"])))
        #expect(!(try LegacyAccessoryConditionParser.matches(triggerCondition: conditions, observedValues: ["neckline": "高领", "scene": "约会"])))
    }

    @Test func rejectsEmptyOrMalformedConditionsInsteadOfTreatingThemAsNeutral() {
        #expect(throws: LegacyAccessoryRuleAdapterError.emptyCondition) {
            try LegacyAccessoryConditionParser.matches(triggerCondition: [:], observedValues: [:])
        }
        #expect(throws: LegacyAccessoryRuleAdapterError.emptyConditionValue(field: "neckline")) {
            try LegacyAccessoryConditionParser.alternatives(for: "高领,,半高领", field: "neckline")
        }
        #expect(throws: LegacyAccessoryRuleAdapterError.emptyConditionField) {
            try LegacyAccessoryConditionParser.matches(triggerCondition: [" ": "通勤"], observedValues: [" ": "通勤"])
        }
        #expect(throws: LegacyAccessoryRuleAdapterError.emptyConditionValue(field: "neckline")) {
            try LegacyAccessoryConditionParser.alternatives(for: " ", field: "neckline")
        }
    }

    @Test func priorityDescendingAndEqualPriorityStableIDAscending() throws {
        let rules = [
            try LegacyAccessoryRuleAdapter.adapt(record(id: "rule-z", priority: 2), schemaVersion: 1, dataVersion: "1.0.0"),
            try LegacyAccessoryRuleAdapter.adapt(record(id: "rule-b", priority: 5), schemaVersion: 1, dataVersion: "1.0.0"),
            try LegacyAccessoryRuleAdapter.adapt(record(id: "rule-a", priority: 5), schemaVersion: 1, dataVersion: "1.0.0"),
            try LegacyAccessoryRuleAdapter.adapt(record(id: "rule-c", priority: 1), schemaVersion: 1, dataVersion: "1.0.0")
        ]
        #expect(LegacyAccessoryRuleAdapter.ordered(rules).map(\.id) == ["rule-a", "rule-b", "rule-z", "rule-c"])
    }

    @Test func missingStableIDAndEmptyRequiredFieldsThrow() {
        #expect(throws: LegacyAccessoryRuleAdapterError.missingStableID) {
            try LegacyAccessoryRuleAdapter.adapt(record(id: " ", priority: 1), schemaVersion: 1, dataVersion: "1.0.0")
        }
        let invalid = LegacyAccessoryRuleRecord(
            id: "valid-id", name: "配饰", category: "配饰",
            description: "", tags: [], triggerCondition: ["neckline": "高领"],
            suggestedType: " ", priorityLevel: 1, absenceTips: [], visualObservations: [],
            expectedEffects: [], imagePromptModifier: nil, applicability: KnowledgeApplicability(),
            relations: [], provenance: KnowledgeProvenance(source: "legacy-fixture")
        )
        #expect(throws: LegacyAccessoryRuleAdapterError.invalidRequiredField("suggestedType")) {
            try LegacyAccessoryRuleAdapter.adapt(invalid, schemaVersion: 1, dataVersion: "1.0.0")
        }
    }


    @Test func purePipeORAlternativesMatchBothValues() throws {
        let raw = "高领|半高领"
        #expect(try LegacyAccessoryConditionParser.alternatives(for: raw, field: "neckline") == ["高领", "半高领"])
        #expect(try LegacyAccessoryConditionParser.matches(triggerCondition: ["neckline": raw], observedValues: ["neckline": "高领"]))
        #expect(try LegacyAccessoryConditionParser.matches(triggerCondition: ["neckline": raw], observedValues: ["neckline": "半高领"]))
    }

    @Test func pureCommaORAlternativesMatchBothValues() throws {
        let raw = "高领,半高领"
        #expect(try LegacyAccessoryConditionParser.alternatives(for: raw, field: "neckline") == ["高领", "半高领"])
        #expect(try LegacyAccessoryConditionParser.matches(triggerCondition: ["neckline": raw], observedValues: ["neckline": "高领"]))
        #expect(try LegacyAccessoryConditionParser.matches(triggerCondition: ["neckline": raw], observedValues: ["neckline": "半高领"]))
    }

    @Test func mixedPipeAndCommaAlternativesMatchAllValues() throws {
        let raw = "高领,半高领|圆领"
        #expect(try LegacyAccessoryConditionParser.alternatives(for: raw, field: "neckline") == ["高领", "半高领", "圆领"])
        for value in ["高领", "半高领", "圆领"] {
            #expect(try LegacyAccessoryConditionParser.matches(triggerCondition: ["neckline": raw], observedValues: ["neckline": value]))
        }
    }

    @Test func multipleConditionKeysRemainAND() throws {
        let conditions = ["neckline": "高领|半高领", "scene": "通勤,商务"]
        #expect(try LegacyAccessoryConditionParser.matches(triggerCondition: conditions, observedValues: ["neckline": "半高领", "scene": "商务"]))
        #expect(!(try LegacyAccessoryConditionParser.matches(triggerCondition: conditions, observedValues: ["neckline": "半高领", "scene": "约会"])))
        #expect(!(try LegacyAccessoryConditionParser.matches(triggerCondition: conditions, observedValues: ["neckline": "圆领", "scene": "通勤"])))
    }

    @Test func legacyPipeAndNewCommaProduceEquivalentMatches() throws {
        let pipe = ["neckline": "高领|半高领", "scene": "通勤"]
        let comma = ["neckline": "高领,半高领", "scene": "通勤"]
        let observations = [
            ["neckline": "高领", "scene": "通勤"],
            ["neckline": "半高领", "scene": "通勤"],
            ["neckline": "圆领", "scene": "通勤"],
            ["neckline": "高领", "scene": "约会"]
        ]
        for observed in observations {
            #expect(try LegacyAccessoryConditionParser.matches(triggerCondition: pipe, observedValues: observed)
                == LegacyAccessoryConditionParser.matches(triggerCondition: comma, observedValues: observed))
        }
    }

    @Test func trimsWhitespaceAroundAlternativesAndObservedValues() throws {
        #expect(try LegacyAccessoryConditionParser.alternatives(for: "  高领  | 半高领 , 圆领 ", field: "neckline") == ["高领", "半高领", "圆领"])
        #expect(try LegacyAccessoryConditionParser.matches(triggerCondition: [" neckline ": " 高领 | 半高领 "], observedValues: ["neckline": " 半高领 "]))
        #expect(!(try LegacyAccessoryConditionParser.matches(triggerCondition: ["neckline": "高领"], observedValues: ["neckline": "  \t " ])))
    }

    @Test func rejectsEmptyConditionValue() {
        for raw in ["", " ", "\t\n"] {
            #expect(throws: LegacyAccessoryRuleAdapterError.emptyConditionValue(field: "neckline")) {
                try LegacyAccessoryConditionParser.alternatives(for: raw, field: "neckline")
            }
        }
    }

    @Test func rejectsLeadingOrTrailingSeparators() {
        for raw in [",高领", "高领,", "|高领", "高领|"] {
            #expect(throws: LegacyAccessoryRuleAdapterError.emptyConditionValue(field: "neckline")) {
                try LegacyAccessoryConditionParser.alternatives(for: raw, field: "neckline")
            }
        }
    }

    @Test func rejectsRepeatedSeparators() {
        for raw in ["高领||半高领", "高领,,半高领", "高领,|半高领", "高领|,半高领"] {
            #expect(throws: LegacyAccessoryRuleAdapterError.emptyConditionValue(field: "neckline")) {
                try LegacyAccessoryConditionParser.alternatives(for: raw, field: "neckline")
            }
        }
    }

    @Test func missingObservedFieldDoesNotMatch() throws {
        #expect(!(try LegacyAccessoryConditionParser.matches(
            triggerCondition: ["neckline": "高领|半高领"],
            observedValues: ["scene": "通勤"]
        )))
    }

    @Test func unknownObservedValueDoesNotMatch() throws {
        #expect(!(try LegacyAccessoryConditionParser.matches(
            triggerCondition: ["neckline": "高领|半高领"],
            observedValues: ["neckline": "unknown"]
        )))
    }


    @Test func rejectsNonCanonicalStableIDInsteadOfTrimmingIt() {
        #expect(throws: LegacyAccessoryRuleAdapterError.nonCanonicalID) {
            try LegacyAccessoryRuleAdapter.adapt(record(id: " accessory-rule-001 ", priority: 1), schemaVersion: 1, dataVersion: "1.0.0")
        }
    }
}
