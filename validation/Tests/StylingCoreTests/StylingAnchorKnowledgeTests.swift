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


    @Test func anchorFamilyWeightWinnerAndEvidenceAreStableAcrossMatchingWeightOrders() {
        let principle = StylePrinciple(
            id: "anchor-family-weight-order",
            family: "日系极简",
            visualPrinciples: [],
            silhouetteRelationships: [],
            colorRelationships: [],
            materialRelationships: [],
            everydayTranslation: "测试锚点",
            expression: .understated,
            designProfile: StyleAnchorDesignProfile(category: "日系极简", styleID: "cleanfit")
        )
        let candidate = StylingCandidate(garmentIDs: [], styleDirection: "日常")
        let entries = [
            FamilyWeight(id: "Cleanfit", weight: 0.4),
            FamilyWeight(id: "cleanfit", weight: 0.8),
            FamilyWeight(id: "CLEANFIT", weight: 0.8),
            FamilyWeight(id: "Cleanfit", weight: 0.2),
            FamilyWeight(id: "cleanfit", weight: 0.199),
            FamilyWeight(id: "CLEANFIT", weight: .nan),
            FamilyWeight(id: "Cleanfit", weight: .infinity),
            FamilyWeight(id: "cleanfit", weight: -.infinity)
        ]
        let orders = [
            Array(entries.indices),
            Array(entries.indices.reversed()),
            [2, 5, 0, 7, 1, 4, 6, 3],
            [4, 1, 6, 3, 0, 7, 2, 5],
            [7, 3, 5, 2, 6, 0, 4, 1]
        ]

        for order in orders {
            let preferences = StylingPreferenceProfile(
                styleFamilyWeights: order.map { entries[$0] }
            )
            let bonus = StylingAnchorEvaluator.anchorBonus(for: principle, preferences: preferences)
            let evidence = StylingAnchorEvaluator.evidence(
                for: [principle],
                candidate: candidate,
                garments: [],
                preferences: preferences
            ).first {
                $0.anchorID == "anchor-family-weight-order"
                    && $0.parameterKey == "styleFamilyWeights"
            }

            #expect(bonus == 1.2 * 0.8)
            #expect(evidence?.anchorID == "anchor-family-weight-order")
            #expect(evidence?.parameterKey == "styleFamilyWeights")
            #expect(evidence?.expectedValue == "cleanfit")
            #expect(evidence?.observedValues == ["cleanfit:0.8"])
            #expect(evidence?.score == 75 + bonus)
            #expect(evidence?.confidence == 0.8)
        }

        let boundaryPrinciple = StylePrinciple(
            id: "anchor-family-weight-boundary",
            family: "日系极简",
            visualPrinciples: [],
            silhouetteRelationships: [],
            colorRelationships: [],
            materialRelationships: [],
            everydayTranslation: "测试边界",
            expression: .understated,
            designProfile: StyleAnchorDesignProfile(category: "日系极简", styleID: "boundary")
        )
        let boundaryPreferences = StylingPreferenceProfile(styleFamilyWeights: [
            FamilyWeight(id: "Boundary", weight: 0.2),
            FamilyWeight(id: "boundary", weight: 0.199)
        ])
        #expect(StylingAnchorEvaluator.anchorBonus(for: boundaryPrinciple, preferences: boundaryPreferences) == 1.2 * 0.2)
        #expect(StylingAnchorEvaluator.evidence(
            for: [boundaryPrinciple], candidate: candidate, garments: [], preferences: boundaryPreferences
        ).first(where: { $0.parameterKey == "styleFamilyWeights" })?.observedValues == ["boundary:0.2"])

        let invalidPreferences = StylingPreferenceProfile(styleFamilyWeights: [
            FamilyWeight(id: "Cleanfit", weight: .nan),
            FamilyWeight(id: "cleanfit", weight: .infinity),
            FamilyWeight(id: "CLEANFIT", weight: -.infinity),
            FamilyWeight(id: "Cleanfit", weight: 0.199)
        ])
        #expect(StylingAnchorEvaluator.anchorBonus(for: principle, preferences: invalidPreferences) == 0)
        #expect(StylingAnchorEvaluator.evidence(
            for: [principle], candidate: candidate, garments: [], preferences: invalidPreferences
        ).contains(where: { $0.parameterKey == "styleFamilyWeights" }) == false)
    }

    @Test func anchorColorAndFormalityEvidenceAreStableAcrossGarmentOrders() throws {
        let principle = StylePrinciple(
            id: "anchor-color-formality-order",
            family: "色彩测试",
            visualPrinciples: [],
            silhouetteRelationships: [],
            colorRelationships: [],
            materialRelationships: [],
            everydayTranslation: "测试颜色与正式度",
            expression: .understated,
            designProfile: StyleAnchorDesignProfile(
                category: "色彩测试",
                colorStrategy: "analogous",
                formalityLevel: 3
            )
        )
        let garments = [
            StylingGarment(id: "garment-01", name: "衣物一", role: .top, colorHex: "#D97E7E", formality: 1),
            StylingGarment(id: "garment-02", name: "衣物二", role: .bottom, colorHex: "#D9A962", formality: 2),
            StylingGarment(id: "garment-03", name: "衣物三", role: .outerwear, colorHex: "#CBD971", formality: 3),
            StylingGarment(id: "garment-04", name: "衣物四", role: .shoes, colorHex: "#7CD955", formality: 4),
            StylingGarment(id: "garment-05", name: "衣物五", role: .accessory, colorHex: "#6CD97E", formality: 5)
        ]
        let candidate = StylingCandidate(
            garmentIDs: garments.map { $0.id },
            styleDirection: "色彩测试",
            principleIDs: ["anchor-color-formality-order"]
        )
        let orders = [
            Array(garments.indices),
            Array(garments.indices.reversed()),
            [2, 4, 1, 3, 0],
            [1, 3, 0, 4, 2],
            [3, 0, 4, 2, 1]
        ]

        let baseline = StylingAnchorEvaluator.evidence(
            for: [principle], candidate: candidate, garments: garments,
            preferences: StylingPreferenceProfile()
        )
        let baselineColor = try #require(baseline.first {
            $0.dimension == .visualHarmony && $0.parameterKey == "colorStrategy"
        })
        let baselineFormality = try #require(baseline.first {
            $0.dimension == .occasionFit && $0.parameterKey == "formalityLevel"
        })

        #expect(baselineColor.score == 72)
        #expect(baselineColor.confidence == 0.78)
        #expect(baselineFormality.score == 100)
        #expect(baselineFormality.confidence == 0.65)
        #expect(baselineColor.observedValues == [
            "garment-01:hue=0,sat=0.42",
            "garment-02:hue=36,sat=0.55",
            "garment-03:hue=68,sat=0.48",
            "garment-04:hue=102,sat=0.61",
            "garment-05:hue=130,sat=0.50"
        ])
        #expect(baselineFormality.observedValues == [
            "garment-01:1", "garment-02:2", "garment-03:3", "garment-04:4", "garment-05:5"
        ])

        for order in orders {
            let reordered = order.map { garments[$0] }
            let evidence = StylingAnchorEvaluator.evidence(
                for: [principle], candidate: candidate, garments: reordered,
                preferences: StylingPreferenceProfile()
            )
            let color = try #require(evidence.first {
                $0.dimension == .visualHarmony && $0.parameterKey == "colorStrategy"
            })
            let formality = try #require(evidence.first {
                $0.dimension == .occasionFit && $0.parameterKey == "formalityLevel"
            })

            #expect(color.score == baselineColor.score)
            #expect(color.confidence == baselineColor.confidence)
            #expect(color.observedValues == baselineColor.observedValues)
            #expect(color.explanation == baselineColor.explanation)
            #expect(formality.score == baselineFormality.score)
            #expect(formality.confidence == baselineFormality.confidence)
            #expect(formality.observedValues == baselineFormality.observedValues)
            #expect(formality.explanation == baselineFormality.explanation)
        }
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

    @Test func earthToneCoverageIgnoresMissingAndUnconfirmedAdapterColors() {
        var unconfirmed = Item(
            id: "earth-unconfirmed",
            name: "未确认红色上衣",
            slot: .top,
            color: "#FF0000",
            colorName: "红色",
            tone: .warm,
            isAccent: false,
            style: [],
            tags: [],
            formality: 3,
            minTemp: 5,
            maxTemp: 25,
            owned: true,
            img: "fixture"
        )
        unconfirmed.unconfirmedAttributes = ["colorName"]

        let earth = Item(
            id: "earth-confirmed",
            name: "棕色上衣",
            slot: .top,
            color: "#8B7355",
            colorName: "棕色",
            tone: .warm,
            isAccent: false,
            style: [],
            tags: [],
            formality: 3,
            minTemp: 5,
            maxTemp: 25,
            owned: true,
            img: "fixture"
        )
        let missingA = Item(
            id: "earth-missing-a",
            name: "缺少颜色名称A",
            slot: .top,
            color: "#0000FF",
            colorName: "",
            tone: .warm,
            isAccent: false,
            style: [],
            tags: [],
            formality: 3,
            minTemp: 5,
            maxTemp: 25,
            owned: true,
            img: "fixture"
        )
        let missingB = Item(
            id: "earth-missing-b",
            name: "缺少颜色名称B",
            slot: .top,
            color: "#00FF00",
            colorName: "",
            tone: .warm,
            isAccent: false,
            style: [],
            tags: [],
            formality: 3,
            minTemp: 5,
            maxTemp: 25,
            owned: true,
            img: "fixture"
        )
        let garments = [earth, unconfirmed, missingA, missingB].map(LegacyItemAdapter.project)
        #expect(garments[0].colorFamily == "棕色")
        #expect(garments[1].colorFamily == nil)
        #expect(garments[2].colorFamily == nil)
        #expect(garments[3].colorFamily == nil)

        let principle = StylePrinciple(
            id: "earth-tone-provenance",
            family: "自然",
            visualPrinciples: [],
            silhouetteRelationships: [],
            colorRelationships: [],
            materialRelationships: [],
            everydayTranslation: "使用自然大地色。",
            expression: .understated,
            designProfile: StyleAnchorDesignProfile(category: "自然", colorStrategy: "earth_tone")
        )
        let candidate = StylingCandidate(
            id: "earth-tone-candidate",
            garmentIDs: garments.map(\.id),
            styleDirection: "自然"
        )
        let evidence = StylingAnchorEvaluator.evidence(
            for: [principle],
            candidate: candidate,
            garments: garments,
            preferences: StylingPreferenceProfile()
        )
        let color = evidence.first { $0.parameterKey == "colorStrategy" }
        #expect(color?.score == 92)
        #expect(color?.observedValues == ["earth-confirmed:棕色"])
    }

    @Test func legacyEarthToneCoverageRetainsHistoricalBehaviorWithoutMetadata() {
        let garments = [
            StylingGarment(
                id: "legacy-earth",
                name: "旧负载棕色上衣",
                role: .top,
                colorFamily: "棕色"
            ),
            StylingGarment(
                id: "legacy-blue",
                name: "旧负载蓝色下装",
                role: .bottom,
                colorFamily: "蓝色"
            )
        ]
        let principle = StylePrinciple(
            id: "legacy-earth-tone",
            family: "自然",
            visualPrinciples: [],
            silhouetteRelationships: [],
            colorRelationships: [],
            materialRelationships: [],
            everydayTranslation: "使用自然大地色。",
            expression: .understated,
            designProfile: StyleAnchorDesignProfile(category: "自然", colorStrategy: "earth_tone")
        )
        let evidence = StylingAnchorEvaluator.evidence(
            for: [principle],
            candidate: StylingCandidate(
                id: "legacy-earth-candidate",
                garmentIDs: garments.map(\.id),
                styleDirection: "自然"
            ),
            garments: garments,
            preferences: StylingPreferenceProfile()
        )
        #expect(evidence.first { $0.parameterKey == "colorStrategy" }?.score == 92)
    }

    @Test func earthToneProducesNoEvidenceWhenNoReadableColorFamilyExists() {
        let garments = [
            StylingGarment(id: "empty-color-a", name: "空颜色A", role: .top, colorFamily: " "),
            StylingGarment(id: "empty-color-b", name: "空颜色B", role: .bottom, colorFamily: nil)
        ]
        let principle = StylePrinciple(
            id: "empty-earth-tone",
            family: "自然",
            visualPrinciples: [],
            silhouetteRelationships: [],
            colorRelationships: [],
            materialRelationships: [],
            everydayTranslation: "使用自然大地色。",
            expression: .understated,
            designProfile: StyleAnchorDesignProfile(category: "自然", colorStrategy: "earth_tone")
        )
        let evidence = StylingAnchorEvaluator.evidence(
            for: [principle],
            candidate: StylingCandidate(
                id: "empty-earth-candidate",
                garmentIDs: garments.map(\.id),
                styleDirection: "自然"
            ),
            garments: garments,
            preferences: StylingPreferenceProfile()
        )
        #expect(!evidence.contains { $0.parameterKey == "colorStrategy" })
    }
}


extension StylingAnchorKnowledgeTests {
    @Test func anchorPaletteAssessmentExcludesWhitespaceColorsAndPreservesRealGarmentEvidence() {
        let principle = StylePrinciple(
            id: "palette-whitespace-boundary",
            family: "自然",
            visualPrinciples: [],
            silhouetteRelationships: [],
            colorRelationships: [],
            materialRelationships: [],
            everydayTranslation: "按已确认色系评估配色覆盖率。",
            expression: .understated,
            designProfile: StyleAnchorDesignProfile(category: "自然", palette: ["红", "蓝"])
        )
        func paletteEvidence(_ garments: [StylingGarment]) -> StylingAnchorEvidence? {
            StylingAnchorEvaluator.evidence(
                for: [principle],
                candidate: StylingCandidate(
                    id: "palette-whitespace-candidate",
                    garmentIDs: garments.map(\.id),
                    styleDirection: "自然"
                ),
                garments: garments,
                preferences: StylingPreferenceProfile()
            ).first { $0.parameterKey == "palette" }
        }

        let whitespaceOnly = paletteEvidence([
            StylingGarment(id: "blank-a", name: "空色A", role: .top, colorFamily: " \t "),
            StylingGarment(id: "blank-b", name: "空色B", role: .bottom, colorFamily: "\n")
        ])
        let mixedOneReal = paletteEvidence([
            StylingGarment(id: "blank-mixed", name: "空色", role: .top, colorFamily: "  "),
            StylingGarment(id: "real-red", name: "红色上衣", role: .bottom, colorFamily: "红")
        ])
        let multipleWhitespace = paletteEvidence([
            StylingGarment(id: "blank-a", name: "空色A", role: .top, colorFamily: " "),
            StylingGarment(id: "blank-b", name: "空色B", role: .bottom, colorFamily: "\t"),
            StylingGarment(id: "real-red", name: "红色上衣", role: .top, colorFamily: "红")
        ])
        let realColors = paletteEvidence([
            StylingGarment(id: "real-red", name: "红色上衣", role: .top, colorFamily: " 红 "),
            StylingGarment(id: "real-blue", name: "蓝色下装", role: .bottom, colorFamily: "蓝")
        ])

        #expect(whitespaceOnly == nil)
        #expect(mixedOneReal?.score == 96)
        #expect(mixedOneReal?.observedValues == ["real-red:红"])
        #expect(multipleWhitespace?.score == 96)
        #expect(multipleWhitespace?.observedValues == ["real-red:红"])
        #expect(realColors?.score == 96)
        #expect(realColors?.observedValues == ["real-red:红", "real-blue:蓝"])
    }
}
