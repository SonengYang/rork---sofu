import Foundation
import Testing
@testable import StylingCore

struct StylingHardConstraintConfirmationTests {
    @Test func unconfirmedStyleDNANeverAttributesDoNotTriggerHardConstraint() {
        let garment = StylingGarment(
            id: "uncertain-top",
            name: "普通上衣",
            role: .top,
            colorFamily: "红色",
            fit: "紧身",
            styleName: "紧身风格",
            legacyTags: ["紧身"],
            collar: "露肩",
            sleeve: "无袖",
            neckline: "露肩",
            fieldConfidence: [
                "fit": 0,
                "styleName": 0,
                "collar": 0,
                "sleeve": 0,
                "neckline": 0,
                "color": 0,
                "colorName": 0,
                "tags": 0
            ],
            fieldEvidence: [
                "fit": StylingAttributeEvidence(
                    attribute: "fit",
                    source: "ai_recognition",
                    confirmationState: "ai_unconfirmed",
                    confidence: 0,
                    originalItemID: "uncertain-top"
                ),
                "styleName": StylingAttributeEvidence(
                    attribute: "styleName",
                    source: "ai_recognition",
                    confirmationState: "ai_unconfirmed",
                    confidence: 0,
                    originalItemID: "uncertain-top"
                )
            ]
        )
        let candidate = StylingCandidate(garmentIDs: ["uncertain-top"], styleDirection: "日常")
        let preferences = StylingPreferenceProfile(
            styleDNANever: ["不穿紧身", "不穿露肩", "不穿无袖"]
        )

        let findings = StylingHardConstraintChecker.inspect(
            candidate,
            garments: [garment],
            preferences: preferences,
            request: StylingRequest()
        )

        #expect(!findings.contains { $0.code == "style_dna_never" && $0.severity == .hard })
    }

    @Test func manuallyConfirmedAndLegacyMetadataFreeFactsStillHonorStyleDNANever() {
        let manual = StylingGarment(
            id: "manual-top",
            name: "手动确认上衣",
            role: .top,
            fit: "紧身",
            fieldEvidence: [
                "fit": StylingAttributeEvidence(
                    attribute: "fit",
                    source: "manual",
                    confirmationState: "manually_confirmed",
                    confidence: 1,
                    originalItemID: "manual-top"
                )
            ]
        )
        let legacy = StylingGarment(id: "legacy-top", name: "旧版上衣", role: .top, fit: "紧身")
        let preferences = StylingPreferenceProfile(styleDNANever: ["不穿紧身"])

        for garment in [manual, legacy] {
            let findings = StylingHardConstraintChecker.inspect(
                StylingCandidate(garmentIDs: [garment.id], styleDirection: "日常"),
                garments: [garment],
                preferences: preferences,
                request: StylingRequest()
            )
            #expect(findings.contains { $0.code == "style_dna_never" && $0.severity == .hard })
        }
    }

    @Test func explicitGarmentExclusionRemainsHardConstraint() {
        let garment = StylingGarment(id: "explicitly-avoided", name: "上衣", role: .top)
        let findings = StylingHardConstraintChecker.inspect(
            StylingCandidate(garmentIDs: [garment.id], styleDirection: "日常"),
            garments: [garment],
            preferences: StylingPreferenceProfile(),
            request: StylingRequest(excludedGarmentIDs: [garment.id])
        )

        #expect(findings.contains { $0.code == "explicitly_excluded" && $0.severity == .hard })
    }
}
