import Foundation
import Testing
@testable import StylingCore

struct StylingDiversityEvidenceTests {
    private func field(
        _ attribute: String,
        source: String = "manual",
        state: String = "manually_confirmed",
        confidence: Double = 1,
        originalItemID: String = "top"
    ) -> StylingAttributeEvidence {
        StylingAttributeEvidence(
            attribute: attribute,
            source: source,
            confirmationState: state,
            confidence: confidence,
            originalItemID: originalItemID
        )
    }

    @Test func buildsUnifiedEvidenceAcrossCoreStyleColorSilhouetteMaterialAndLayering() {
        let top = StylingGarment(
            id: "top",
            name: "白色衬衫",
            role: .top,
            colorHex: "#FFFFFF",
            colorFamily: "白",
            styleCues: ["极简"],
            silhouette: "宽松",
            fit: "loose",
            length: "短款",
            fabric: "棉",
            materialFeel: "挺括",
            fieldEvidence: [
                "colorName": field("colorName"),
                "color": field("color"),
                "style": field("style"),
                "silhouette": field("silhouette"),
                "fit": field("fit"),
                "length": field("length"),
                "fabric": field("fabric"),
                "materialFeel": field("materialFeel")
            ]
        )
        let bottom = StylingGarment(
            id: "bottom",
            name: "黑色直筒裤",
            role: .bottom,
            colorFamily: "黑",
            silhouette: "直筒",
            fabric: "牛仔",
            fieldEvidence: [
                "colorName": field("colorName", originalItemID: "bottom"),
                "silhouette": field("silhouette", originalItemID: "bottom"),
                "fabric": field("fabric", originalItemID: "bottom")
            ]
        )
        let shoes = StylingGarment(id: "shoes", name: "日常鞋", role: .shoes)

        let profile = StylingDiversityEvidenceBuilder.build(
            for: [top, bottom, shoes],
            styleDirection: "极简"
        )
        let evidence = profile.evidence ?? []

        #expect(profile.styleDirection == "极简")
        #expect(profile.coreGarmentIDs == ["top", "bottom"])
        let expectedDimensions: Set<StylingDiversityDimension> = [
            .coreGarments, .styleDirection, .color, .silhouette, .material, .layering
        ]
        #expect(Set(evidence.map(\.dimension)).isSuperset(of: expectedDimensions))
        #expect(evidence.contains { $0.dimension == .styleDirection && $0.value == "极简" && $0.garmentID == "top" })
        #expect(evidence.contains { $0.dimension == .color && $0.value == "白" && $0.originalItemID == "top" })
        #expect(evidence.contains { $0.dimension == .silhouette && $0.value == "宽松" && $0.originalItemID == "top" })
        #expect(evidence.contains { $0.dimension == .material && $0.value == "挺括" && $0.originalItemID == "top" })
        #expect(evidence.contains { $0.dimension == .layering && $0.value == "shoes" && $0.originalItemID == "shoes" })
        #expect(evidence.allSatisfy { $0.isGrounded && $0.garmentID == $0.originalItemID })
    }

    @Test func aiUnconfirmedAndMissingAttributesDoNotCreateDiversityEvidence() {
        let garment = StylingGarment(
            id: "top",
            name: "AI待确认上衣",
            role: .top,
            colorFamily: "红",
            styleCues: ["街头"],
            silhouette: "修身",
            fabric: "皮革",
            fieldEvidence: [
                "colorName": field("colorName", source: "vision_ai", state: "ai_unconfirmed", confidence: 0),
                "silhouette": field("silhouette", source: "vision_ai", state: "ai_unconfirmed", confidence: 0),
                "fabric": field("fabric", source: "vision_ai", state: "ai_unconfirmed", confidence: 0),
                "style": field("style", source: "vision_ai", state: "ai_unconfirmed", confidence: 0)
            ]
        )
        let unknown = StylingGarment(
            id: "unknown",
            name: "属性未知下装",
            role: .bottom
        )

        let profile = StylingDiversityEvidenceBuilder.build(
            for: [garment, unknown],
            styleDirection: "街头"
        )
        let evidence = profile.evidence ?? []

        let attributeDimensions: Set<StylingDiversityDimension> = [.color, .silhouette, .material, .styleDirection]
        #expect(evidence.allSatisfy { !attributeDimensions.contains($0.dimension) })
        #expect(evidence.filter { $0.dimension == .coreGarments }.count == 2)
        #expect(evidence.allSatisfy { $0.dimension == .coreGarments || $0.dimension == .layering })
    }

    @Test func rejectsEvidenceWithMismatchedIdentityInvalidConfidenceOrUnknownState() {
        let garment = StylingGarment(
            id: "top",
            name: "证据异常上衣",
            role: .top,
            colorFamily: "蓝",
            silhouette: "宽松",
            fabric: "棉",
            fieldEvidence: [
                "colorName": field("colorName", originalItemID: "another-item"),
                "silhouette": field("silhouette", confidence: .nan),
                "fabric": field("fabric", state: "pending_review")
            ]
        )
        let profile = StylingDiversityEvidenceBuilder.build(for: [garment], styleDirection: "未证实风格")
        let evidence = profile.evidence ?? []

        #expect(!evidence.contains { [.color, .silhouette, .material, .styleDirection].contains($0.dimension) })
        #expect(evidence.allSatisfy { $0.originalItemID == garment.id })
    }

    @Test func styleDirectionRequiresMatchingItemLevelStyleEvidence() {
        let garment = StylingGarment(
            id: "top",
            name: "通勤衬衫",
            role: .top,
            styleCues: ["通勤"],
            fieldEvidence: [
                "style": field("style")
            ]
        )
        let unmatched = StylingDiversityEvidenceBuilder.build(for: [garment], styleDirection: "Cityboy")
        let matched = StylingDiversityEvidenceBuilder.build(for: [garment], styleDirection: "通勤")

        #expect(!(unmatched.evidence ?? []).contains { $0.dimension == .styleDirection })
        #expect((matched.evidence ?? []).contains { $0.dimension == .styleDirection && $0.value == "通勤" })
    }

    @Test func evidenceOrderingIsDeterministicAndOldProfilePayloadRemainsDecodable() throws {
        let top = StylingGarment(
            id: "top",
            name: "衬衫",
            role: .top,
            colorFamily: "白",
            fieldEvidence: ["colorName": field("colorName")]
        )
        let first = StylingDiversityEvidenceBuilder.build(for: [top], styleDirection: "日常")
        let second = StylingDiversityEvidenceBuilder.build(for: [top], styleDirection: "日常")
        #expect(first.evidence == second.evidence)

        let oldPayload = """
        {
          "coreGarmentIDs": ["top"],
          "silhouette": "top:loose",
          "palette": "white",
          "materials": "cotton",
          "layering": "tops:1|outer:0|onepiece:0"
        }
        """
        let decoded = try JSONDecoder().decode(StylingDiversityProfile.self, from: Data(oldPayload.utf8))
        #expect(decoded.coreGarmentIDs == ["top"])
        #expect(decoded.evidence == nil)
        #expect(decoded.styleDirection == nil)
    }

    @Test func legacyNonEmptyGarmentFactsRemainGroundedWithoutFieldMetadata() {
        let legacy = StylingGarment(
            id: "legacy-top",
            name: "旧负载白衬衫",
            role: .top,
            colorFamily: "白",
            styleCues: ["极简"],
            silhouette: "宽松",
            fabric: "棉"
        )
        let profile = StylingDiversityEvidenceBuilder.build(for: [legacy], styleDirection: "极简")
        let facts = profile.evidence ?? []

        #expect(facts.contains { $0.dimension == .color && $0.value == "白" && $0.isGrounded })
        #expect(facts.contains { $0.dimension == .silhouette && $0.value == "宽松" && $0.isGrounded })
        #expect(facts.contains { $0.dimension == .material && $0.value == "棉" && $0.isGrounded })
        #expect(facts.contains { $0.dimension == .styleDirection && $0.value == "极简" && $0.isGrounded })
        #expect(facts.filter { [.color, .silhouette, .material, .styleDirection].contains($0.dimension) }
            .allSatisfy { $0.source == "legacy_wardrobe_payload" && $0.confidence == 1 })
    }

    @Test func positiveFieldConfidenceCanGroundFactsWhenFieldEvidenceIsAbsent() {
        let garment = StylingGarment(
            id: "confidence-top",
            name: "有字段置信度的上衣",
            role: .top,
            colorFamily: "蓝",
            styleCues: ["通勤"],
            silhouette: "直筒",
            fabric: "羊毛",
            fieldConfidence: [
                "colorName": 0.8,
                "style": 0.7,
                "silhouette": 0.9,
                "fabric": 0.6
            ]
        )
        let profile = StylingDiversityEvidenceBuilder.build(for: [garment], styleDirection: "通勤")
        let facts = profile.evidence ?? []

        #expect(facts.contains { $0.dimension == .color && $0.value == "蓝" && $0.source == "field_confidence" })
        #expect(facts.contains { $0.dimension == .styleDirection && $0.value == "通勤" && $0.source == "field_confidence" })
        #expect(facts.contains { $0.dimension == .silhouette && $0.value == "直筒" && $0.source == "field_confidence" })
        #expect(facts.contains { $0.dimension == .material && $0.value == "羊毛" && $0.source == "field_confidence" })
    }

    @Test func aiUnconfirmedZeroConfidenceAndEmptyFactsAreNeverRevivedByFallback() {
        let garment = StylingGarment(
            id: "unconfirmed-top",
            name: "待确认上衣",
            role: .top,
            colorFamily: "红",
            styleCues: ["街头"],
            silhouette: "修身",
            length: " ",
            fabric: "皮革",
            fieldConfidence: [
                "colorName": 1,
                "style": 1,
                "silhouette": 1,
                "fabric": 1,
                "length": 0
            ],
            fieldEvidence: [
                "colorName": field("colorName", state: "ai_unconfirmed", confidence: 0, originalItemID: "unconfirmed-top"),
                "style": field("style", state: "ai_unconfirmed", confidence: 0, originalItemID: "unconfirmed-top"),
                "silhouette": field("silhouette", state: "ai_unconfirmed", confidence: 0, originalItemID: "unconfirmed-top"),
                "fabric": field("fabric", state: "ai_unconfirmed", confidence: 0, originalItemID: "unconfirmed-top"),
                "length": field("length", state: "manually_confirmed", confidence: 1, originalItemID: "unconfirmed-top")
            ]
        )
        let profile = StylingDiversityEvidenceBuilder.build(for: [garment], styleDirection: "街头")
        let facts = profile.evidence ?? []
        let attributeDimensions: Set<StylingDiversityDimension> = [.color, .silhouette, .material, .styleDirection]

        #expect(facts.allSatisfy { !attributeDimensions.contains($0.dimension) })
        #expect(!facts.contains { $0.attribute == "length" })
    }
}


extension StylingDiversityEvidenceTests {
    @Test func explicitCanonicalColorRejectionIsNotRestoredByConfirmedAlias() {
        let garment = StylingGarment(
            id: "alias-conflict-top", name: "白色上衣", role: .top,
            colorFamily: "白",
            fieldEvidence: [
                "color": field("color", state: "ai_unconfirmed", confidence: 0, originalItemID: "alias-conflict-top"),
                "colorName": field("colorName", originalItemID: "alias-conflict-top")
            ]
        )
        let profile = StylingDiversityEvidenceBuilder.build(for: [garment], styleDirection: "日常")
        #expect(!(profile.evidence ?? []).contains { $0.dimension == .color && $0.originalItemID == "alias-conflict-top" })
    }
}
