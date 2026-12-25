import Foundation
import Testing
@testable import StylingCore

struct StylingKnowledgeEvidenceBuilderTests {
    private func metadata(id: String = "technique-42", roles: [String] = ["top"]) -> KnowledgeEntryMetadata {
        KnowledgeEntryMetadata(id: id, library: .technique, schemaVersion: 1,
            dataVersion: "v3", name: "层次技巧", category: "layering",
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
