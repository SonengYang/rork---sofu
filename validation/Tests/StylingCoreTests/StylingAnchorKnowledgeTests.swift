import Foundation
import Testing
@testable import StylingCore

struct StylingAnchorKnowledgeTests {
    @Test func legacyAnchorAdapterPreservesStructuredDesignParametersWithoutTipKeywordClassification() {
        let anchor = InspirationAnchor(
            id: "anchor-structured-01",
            anchorHash: "hash-01",
            gender: "unisex",
            category: "日系极简",
            scene: ["周末", "日常"],
            bodyType: ["直线型"],
            designParams: [
                "formality": "casual",
                "density": "layered",
                "colorStrategy": "analogous",
                "materialTendency": "structured",
                "formalityLevel": "3",
                "styleId": "cleanfit",
                "fitType": "上宽松+下直筒,松弛但有结构",
                "palette": "棕、卡其、驼色",
                "keywords": "cleanfit、极简、日系",
                "mixCompatible": "cleanfit,japanese_retro",
                "sockTip": "白色中筒袜"
            ],
            slots: [],
            tips: "通过高腰线、同色呼应和垂坠材质建立比例。"
        )

        let principle = LegacyStylingInputAdapter.principles(from: [anchor])[0]
        let profile = principle.designProfile

        #expect(profile?.category == "日系极简")
        #expect(profile?.gender == "unisex")
        #expect(profile?.scenes == ["周末", "日常"])
        #expect(profile?.bodyTypes == ["直线型"])
        #expect(profile?.colorStrategy == "analogous")
        #expect(profile?.materialTendency == "structured")
        #expect(profile?.formalityLevel == 3)
        #expect(profile?.styleID == "cleanfit")
        #expect(profile?.fitType == "上宽松+下直筒,松弛但有结构")
        #expect(profile?.palette == ["棕", "卡其", "驼色"])
        #expect(profile?.keywords == ["cleanfit", "极简", "日系"])
        #expect(profile?.mixCompatible == ["cleanfit", "japanese_retro"])
        #expect(profile?.sockTip == "白色中筒袜")
        #expect(principle.everydayTranslation == anchor.tips)
        #expect(principle.silhouetteRelationships == ["fitType:上宽松+下直筒,松弛但有结构"])
        #expect(principle.colorRelationships.contains("colorStrategy:analogous"))
        #expect(principle.colorRelationships.contains("palette:棕、卡其、驼色"))
        #expect(principle.materialRelationships == ["materialTendency:structured"])
    }

    @Test func anchorBonusUsesExactStyleFamilyEvidenceAndIsTraceableInEvaluation() async throws {
        let principle = StylePrinciple(
            id: "anchor-cleanfit",
            family: "日系极简",
            visualPrinciples: [],
            silhouetteRelationships: [],
            colorRelationships: [],
            materialRelationships: [],
            everydayTranslation: "保持简洁、利落与自然层次。",
            expression: .understated,
            designProfile: StyleAnchorDesignProfile(
                category: "日系极简",
                colorStrategy: "analogous",
                materialTendency: "structured",
                formalityLevel: 3,
                styleID: "cleanfit",
                fitType: "上宽松+下直筒",
                palette: ["棕", "驼"],
                keywords: ["cleanfit"]
            )
        )
        let garments = [
            StylingGarment(
                id: "anchor-top", name: "宽松棕色衬衫", role: .top,
                colorHex: "#D2691E", colorFamily: "棕", fit: "loose",
                fabric: "棉", materialFeel: "crisp", structure: "crisp", formality: 3
            ),
            StylingGarment(
                id: "anchor-bottom", name: "驼色直筒裤", role: .bottom,
                colorHex: "#CD853F", colorFamily: "驼", silhouette: "straight",
                fit: "regular", fabric: "羊毛", materialFeel: "crisp", structure: "crisp", formality: 3
            )
        ]
        let candidate = StylingCandidate(
            id: "anchor-look",
            garmentIDs: ["anchor-top", "anchor-bottom"],
            styleDirection: "日系极简",
            principleIDs: ["anchor-cleanfit"]
        )
        let preferences = StylingPreferenceProfile(
            styleFamilyWeights: [FamilyWeight(id: "Cleanfit", weight: 0.8)]
        )
        let evaluation = try await StylingRuleEvaluator().evaluate(
            candidate,
            garments: garments,
            preferences: preferences,
            body: nil,
            request: StylingRequest(stylePrinciples: [principle])
        )

        let personal = evaluation.dimensionScores.first { $0.dimension == .personalStyle }
        #expect((personal?.score ?? 0) > 75)
        #expect(personal?.explanation.contains("锚点风格偏好命中") == true)
        #expect(evaluation.anchorEvidence?.contains {
            $0.anchorID == "anchor-cleanfit"
                && $0.dimension == .personalStyle
                && $0.parameterKey == "styleFamilyWeights"
                && $0.expectedValue == "cleanfit"
                && $0.observedValues.contains("cleanfit:0.8")
        } == true)
        #expect(evaluation.anchorEvidence?.contains {
            $0.dimension == .visualHarmony && $0.parameterKey == "colorStrategy"
        } == true)
        #expect(evaluation.anchorEvidence?.contains {
            $0.dimension == .materialHarmony && $0.parameterKey == "materialTendency"
        } == true)
        #expect(evaluation.anchorEvidence?.contains {
            $0.dimension == .proportion && $0.parameterKey == "fitType"
        } == true)
        #expect(evaluation.anchorEvidence?.allSatisfy {
            !$0.explanation.isEmpty && !$0.observedValues.isEmpty
        } == true)
    }

    @Test func missingAnchorEvidenceIsNeutralAndDoesNotInventDimensionChanges() async throws {
        let principle = StylePrinciple(
            id: "anchor-no-evidence",
            family: "极简",
            visualPrinciples: ["colorStrategy:analogous", "materialTendency:structured", "fitType:上宽松+下直筒"],
            silhouetteRelationships: [],
            colorRelationships: [],
            materialRelationships: [],
            everydayTranslation: "高腰线、同色呼应、挺括层次",
            expression: .understated,
            designProfile: StyleAnchorDesignProfile(
                category: "极简",
                colorStrategy: "analogous",
                materialTendency: "structured",
                styleID: "cleanfit",
                fitType: "上宽松+下直筒"
            )
        )
        let garments = [
            StylingGarment(id: "unknown-top", name: "未知上衣", role: .top),
            StylingGarment(id: "unknown-bottom", name: "未知下装", role: .bottom)
        ]
        let candidate = StylingCandidate(
            id: "unknown-look",
            garmentIDs: ["unknown-top", "unknown-bottom"],
            styleDirection: "极简",
            principleIDs: ["anchor-no-evidence"]
        )
        let evaluator = StylingRuleEvaluator()
        let baseline = try await evaluator.evaluate(
            candidate, garments: garments, preferences: StylingPreferenceProfile(),
            body: nil, request: StylingRequest()
        )
        let withAnchor = try await evaluator.evaluate(
            candidate, garments: garments, preferences: StylingPreferenceProfile(),
            body: nil, request: StylingRequest(stylePrinciples: [principle])
        )

        #expect(withAnchor.anchorEvidence?.isEmpty == true)
        #expect(withAnchor.dimensionScores == baseline.dimensionScores)
        #expect(withAnchor.weightedScore == baseline.weightedScore)
    }

    @Test func unsupportedAnchorParameterValuesAreNotPromotedIntoScoringRules() {
        let anchor = InspirationAnchor(
            id: "anchor-unknown-parameter",
            anchorHash: nil,
            gender: nil,
            category: "新风格",
            scene: [],
            bodyType: nil,
            designParams: [
                "colorStrategy": "warm-and-cool-keyword-mix",
                "materialTendency": "silky-ish",
                "formalityLevel": "99"
            ],
            slots: [],
            tips: "暖色、真丝、显高"
        )
        let principle = LegacyStylingInputAdapter.principles(from: [anchor])[0]

        #expect(principle.designProfile?.colorStrategy == nil)
        #expect(principle.designProfile?.materialTendency == nil)
        #expect(principle.designProfile?.formalityLevel == nil)
        #expect(principle.colorRelationships.isEmpty)
        #expect(principle.materialRelationships.isEmpty)
        #expect(principle.silhouetteRelationships.isEmpty)
    }
}
