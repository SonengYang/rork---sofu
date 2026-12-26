import Foundation
import Testing
@testable import StylingCore

struct StylingKnowledgeEvidenceBuilderTests {
    private func metadata(id: String = "technique-42", roles: [String] = ["top"], dataVersion: String = "v3") -> KnowledgeEntryMetadata {
        KnowledgeEntryMetadata(id: id, library: .technique, schemaVersion: 1,
            dataVersion: dataVersion, name: "层次技巧", category: "layering",
            applicability: KnowledgeApplicability(garmentRoles: roles),
            provenance: KnowledgeProvenance(source: "test"))
    }

    @Test func buildsTraceableEvidenceFromExplicitObservedLinks() throws {
        let garment = StylingGarment(id: "top-1", name: "衬衫", role: .top)
        let evidence = try StylingKnowledgeEvidenceBuilder.build(metadata: metadata(),
            relatedGarmentIDs: ["top-1"], garments: [garment], observedFacts: ["top-1:role=top"],
            dimension: .visualHarmony, explanation: "适用角色与单品事实一致")
        #expect(evidence.reference.knowledgeID == "technique-42")
        #expect(evidence.reference.dataVersion == "v3")
        #expect(evidence.reference.relatedGarmentIDs == ["top-1"])
        #expect(evidence.reference.library == .technique)
    }

    @Test func missingEvidenceAndUnknownOrUnavailableItemsFailExplicitly() throws {
        let garment = StylingGarment(id: "top-1", name: "衬衫", role: .top)
        #expect(throws: StylingKnowledgeEvidenceBuilderError.emptyGarmentIDs) {
            try StylingKnowledgeEvidenceBuilder.build(metadata: metadata(), relatedGarmentIDs: [],
                garments: [garment], observedFacts: ["top-1:role=top"], explanation: "有证据")
        }
        #expect(throws: StylingKnowledgeEvidenceBuilderError.unknownGarment("missing")) {
            try StylingKnowledgeEvidenceBuilder.build(metadata: metadata(), relatedGarmentIDs: ["missing"],
                garments: [garment], observedFacts: ["missing:role=top"], explanation: "有证据")
        }
        let dirty = StylingGarment(id: "dirty", name: "脏衬衫", role: .top, availability: .dirty)
        #expect(throws: StylingKnowledgeEvidenceBuilderError.garmentNotEligible("dirty")) {
            try StylingKnowledgeEvidenceBuilder.build(metadata: metadata(), relatedGarmentIDs: ["dirty"],
                garments: [dirty], observedFacts: ["dirty:role=top"], explanation: "有证据")
        }
    }

    @Test func declaredRoleMismatchCannotCreateEvidence() {
        let garment = StylingGarment(id: "bottom-1", name: "裤子", role: .bottom)
        #expect(throws: StylingKnowledgeEvidenceBuilderError.applicabilityMismatch("bottom-1")) {
            try StylingKnowledgeEvidenceBuilder.build(metadata: metadata(), relatedGarmentIDs: ["bottom-1"],
                garments: [garment], observedFacts: ["bottom-1:role=bottom"], explanation: "不适用")
        }
    }
    @Test func emptyOrWhitespaceObservedFactsThrowEmptyObservedFact() {
        let garment = StylingGarment(id: "top-1", name: "衬衫", role: .top)
        #expect(throws: StylingKnowledgeEvidenceBuilderError.emptyObservedFact) {
            try StylingKnowledgeEvidenceBuilder.build(metadata: metadata(),
                relatedGarmentIDs: ["top-1"], garments: [garment],
                observedFacts: [""], explanation: "有证据")
        }
        #expect(throws: StylingKnowledgeEvidenceBuilderError.emptyObservedFact) {
            try StylingKnowledgeEvidenceBuilder.build(metadata: metadata(),
                relatedGarmentIDs: ["top-1"], garments: [garment],
                observedFacts: [" \t\n "], explanation: "有证据")
        }
    }

    @Test func observedFactsAreTrimmedInTraceableEvidence() throws {
        let garment = StylingGarment(id: "top-1", name: "衬衫", role: .top)
        let evidence = try StylingKnowledgeEvidenceBuilder.build(metadata: metadata(),
            relatedGarmentIDs: ["top-1"], garments: [garment],
            observedFacts: ["  top-1:role=top  ", "\ntop-1:color=blue\t"],
            dimension: .visualHarmony, explanation: "事实已观察")
        #expect(evidence.observedFacts == ["top-1:role=top", "top-1:color=blue"])
        #expect(evidence.reference.observationIDs == ["top-1:role=top", "top-1:color=blue"])
    }

}


extension StylingKnowledgeEvidenceBuilderTests {
    @Test func duplicateMatchingGarmentIdentityIsRejectedInsteadOfFirstWins() {
        let first = StylingGarment(id: "duplicate-top", name: "第一件衬衫", role: .top)
        let second = StylingGarment(id: "duplicate-top", name: "第二件衬衫", role: .top)
        #expect(throws: StylingKnowledgeEvidenceBuilderError.duplicateGarmentID("duplicate-top")) {
            try StylingKnowledgeEvidenceBuilder.build(
                metadata: metadata(), relatedGarmentIDs: ["duplicate-top"],
                garments: [first, second], observedFacts: ["duplicate-top:role=top"],
                explanation: "重复身份必须拒绝"
            )
        }
    }

    @Test func rejectsEmptyAndNonCanonicalKnowledgeIDs() {
        let garment = StylingGarment(id: "top-1", name: "衬衫", role: .top)
        for invalidID in ["", " technique-42 ", "\ttechnique-42", " \n "] {
            #expect(throws: StylingKnowledgeEvidenceBuilderError.emptyKnowledgeID) {
                try StylingKnowledgeEvidenceBuilder.build(metadata: metadata(id: invalidID),
                    relatedGarmentIDs: ["top-1"], garments: [garment],
                    observedFacts: ["top-1:role=top"], explanation: "已观察")
            }
        }
    }

    @Test func confidenceMustBeFiniteAndWithinClosedUnitInterval() throws {
        let garment = StylingGarment(id: "top-1", name: "衬衫", role: .top)
        for valid in [0.0, 0.7, 1.0] {
            let evidence = try StylingKnowledgeEvidenceBuilder.build(
                metadata: metadata(), relatedGarmentIDs: ["top-1"], garments: [garment],
                observedFacts: ["top-1:role=top"], confidence: valid, explanation: "合法置信度"
            )
            #expect(evidence.confidence == valid)
        }
        for invalid in [-0.01, 1.01, Double.nan, Double.infinity, -Double.infinity] {
            #expect(throws: StylingKnowledgeEvidenceBuilderError.invalidConfidence) {
                try StylingKnowledgeEvidenceBuilder.build(
                    metadata: metadata(), relatedGarmentIDs: ["top-1"], garments: [garment],
                    observedFacts: ["top-1:role=top"], confidence: invalid, explanation: "非法置信度"
                )
            }
        }
    }

}


extension StylingKnowledgeEvidenceBuilderTests {
    @Test func unknownCategoryAndAIUnconfirmedCategoryCannotBuildKnowledgeEvidence() throws {
        let unknown = StylingGarment(
            id: "unknown-category", name: "未知类别", role: .top,
            isCategoryKnown: false
        )
        #expect(throws: StylingKnowledgeEvidenceBuilderError.garmentNotEligible("unknown-category")) {
            try StylingKnowledgeEvidenceBuilder.build(
                metadata: metadata(), relatedGarmentIDs: ["unknown-category"],
                garments: [unknown], observedFacts: ["unknown-category:role=top"],
                explanation: "类别未确认"
            )
        }

        let aiUnconfirmed = StylingGarment(
            id: "ai-category", name: "AI识别类别", role: .top,
            isCategoryKnown: false, garmentKind: "衬衫",
            fieldEvidence: ["kind": StylingAttributeEvidence(
                attribute: "kind", source: "ai_recognition",
                confirmationState: "ai_unconfirmed", confidence: 0,
                originalItemID: "ai-category"
            )]
        )
        #expect(throws: StylingKnowledgeEvidenceBuilderError.garmentNotEligible("ai-category")) {
            try StylingKnowledgeEvidenceBuilder.build(
                metadata: metadata(), relatedGarmentIDs: ["ai-category"],
                garments: [aiUnconfirmed], observedFacts: ["ai-category:role=top"],
                explanation: "类别尚未确认"
            )
        }

        let manuallyConfirmed = StylingGarment(
            id: "manual-category", name: "手动确认类别", role: .top,
            isCategoryKnown: true, garmentKind: "衬衫",
            fieldEvidence: ["kind": StylingAttributeEvidence(
                attribute: "kind", source: "manual",
                confirmationState: "manually_confirmed", confidence: 1,
                originalItemID: "manual-category"
            )]
        )
        let evidence = try StylingKnowledgeEvidenceBuilder.build(
            metadata: metadata(), relatedGarmentIDs: ["manual-category"],
            garments: [manuallyConfirmed],
            observedFacts: ["manual-category:kind=衬衫"],
            explanation: "类别已手动确认"
        )
        #expect(evidence.reference.relatedGarmentIDs == ["manual-category"])
    }

    @Test func knowledgeEvidencePreservesExplicitObservationIDsSeparatelyFromGarmentLinks() throws {
        let linked = StylingGarment(id: "linked-top", name: "关联上衣", role: .top)
        let other = StylingGarment(id: "other-top", name: "另一件上衣", role: .top)
        let evidence = try StylingKnowledgeEvidenceBuilder.build(
            metadata: metadata(),
            relatedGarmentIDs: ["linked-top"],
            garments: [linked, other],
            observedFacts: ["other-top:role=top"],
            explanation: "调用方明确提供的观察事实"
        )

        #expect(evidence.reference.relatedGarmentIDs == ["linked-top"])
        #expect(evidence.reference.observationIDs == ["other-top:role=top"])
        #expect(evidence.observedFacts == ["other-top:role=top"])
        #expect(!evidence.observedFacts.contains("linked-top:role=top"))
    }
}

extension StylingKnowledgeEvidenceBuilderTests {
    @Test func dataVersionMustBeNonblankAndIsPreservedInTraceableEvidenceID() throws {
        let garment = StylingGarment(id: "top-1", name: "衬衫", role: .top)
        for invalidVersion in ["", "  \t\n "] {
            #expect(throws: StylingKnowledgeEvidenceBuilderError.emptyDataVersion) {
                try StylingKnowledgeEvidenceBuilder.build(
                    metadata: metadata(dataVersion: invalidVersion),
                    relatedGarmentIDs: ["top-1"], garments: [garment],
                    observedFacts: ["top-1:role=top"], explanation: "版本缺失"
                )
            }
        }

        let version = "v3.1+build"
        let evidence = try StylingKnowledgeEvidenceBuilder.build(
            metadata: metadata(dataVersion: version),
            relatedGarmentIDs: ["top-1"], garments: [garment],
            observedFacts: ["top-1:role=top"], explanation: "版本有效"
        )
        #expect(evidence.reference.dataVersion == version)
        #expect(evidence.id == "\(evidence.reference.library.rawValue):technique-42:\(version)")
    }
}
