import Foundation
import Testing
@testable import StylingCore

/// B6 uses three independent, synthetic JSON payloads. No production library data is copied.
struct KnowledgeThreeLibraryIntegrationTests {
    private struct FixtureSet {
        let techniques: [TechniqueKnowledge]
        let accessories: [AccessoryKnowledgeRule]
        let anchors: [StyleAnchorKnowledge]
    }

    private func metadata(
        id: String,
        library: KnowledgeLibrary,
        name: String,
        category: String,
        styles: [String] = [],
        roles: [String] = [],
        relations: [KnowledgeRelation] = []
    ) -> KnowledgeEntryMetadata {
        KnowledgeEntryMetadata(
            id: id,
            library: library,
            schemaVersion: 1,
            dataVersion: "b6-fixture-1.0",
            name: name,
            category: category,
            tags: ["synthetic", "b6"],
            applicability: KnowledgeApplicability(
                garmentRoles: roles,
                styleExpressions: styles
            ),
            relations: relations,
            provenance: KnowledgeProvenance(source: "synthetic-b6-fixture")
        )
    }

    /// Encodes and decodes each library independently to exercise its JSON representation.
    private func fixtureSet() throws -> FixtureSet {
        let techniqueValues = [
            TechniqueKnowledge(
                metadata: metadata(
                    id: "b6-tech-layer-01",
                    library: .technique,
                    name: "轻层次组合",
                    category: "layering",
                    styles: ["quiet"],
                    roles: ["top"],
                    relations: [
                        KnowledgeRelation(targetLibrary: .anchor, targetID: "b6-anchor-open-01", relationType: "expands"),
                        KnowledgeRelation(targetLibrary: .accessory, targetID: "b6-accessory-rule-01", relationType: "complements")
                    ]
                ),
                techniqueGroup: "layering",
                how: "以轻薄内搭与外层形成可观察的层次关系。",
                applicableGarmentRoles: ["top"],
                visualObservations: ["top-01:role=top"],
                expectedEffects: ["层次更清晰"]
            ),
            TechniqueKnowledge(
                metadata: metadata(
                    id: "b6-tech-contrast-02",
                    library: .technique,
                    name: "对比关系参考",
                    category: "color",
                    styles: ["expressive"],
                    roles: ["top"]
                ),
                techniqueGroup: "color",
                how: "将对比关系作为可选审美参考。"
            )
        ]

        let accessoryValues = [
            AccessoryKnowledgeRule(
                metadata: metadata(
                    id: "b6-accessory-rule-01",
                    library: .accessory,
                    name: "通用配饰规则",
                    category: "accessory-rule",
                    relations: [
                        KnowledgeRelation(targetLibrary: .anchor, targetID: "b6-anchor-open-01", relationType: "complements")
                    ]
                ),
                triggerCondition: [
                    "scene": "commute, casual",
                    "weather": "dry"
                ],
                suggestedType: "small-bag",
                priorityLevel: 7,
                absenceTips: ["可将轻便包作为搭配参考。"]
            ),
            AccessoryKnowledgeRule(
                metadata: metadata(
                    id: "b6-accessory-rule-02",
                    library: .accessory,
                    name: "低优先级规则",
                    category: "accessory-rule"
                ),
                triggerCondition: ["scene": "casual"],
                suggestedType: "scarf",
                priorityLevel: 2
            ),
            AccessoryKnowledgeRule(
                metadata: metadata(
                    id: "b6-accessory-rule-03",
                    library: .accessory,
                    name: "同级稳定排序规则",
                    category: "accessory-rule"
                ),
                triggerCondition: ["scene": "commute"],
                suggestedType: "皮带",
                priorityLevel: 7
            )
        ]

        let anchorValues = [
            StyleAnchorKnowledge(
                metadata: metadata(
                    id: "b6-anchor-open-01",
                    library: .anchor,
                    name: "开放式比例参考",
                    category: "design-reference",
                    // Deliberately no style identity tag or style-expression restriction.
                    roles: ["top"],
                    relations: [
                        KnowledgeRelation(targetLibrary: .technique, targetID: "b6-tech-layer-01", relationType: "related")
                    ]
                ),
                tips: "作为开放参考，不定义使用者身份，也不排斥其他风格。"
            ),
            StyleAnchorKnowledge(
                metadata: metadata(
                    id: "b6-anchor-alt-02",
                    library: .anchor,
                    name: "另一种造型参考",
                    category: "design-reference",
                    styles: ["unrelated-style"]
                ),
                tips: "用于验证全库检索不会被当前风格标签收窄。"
            )
        ]

        let encoder = JSONEncoder()
        let decoder = JSONDecoder()
        return FixtureSet(
            techniques: try decoder.decode([TechniqueKnowledge].self, from: encoder.encode(techniqueValues)),
            accessories: try decoder.decode([AccessoryKnowledgeRule].self, from: encoder.encode(accessoryValues)),
            anchors: try decoder.decode([StyleAnchorKnowledge].self, from: encoder.encode(anchorValues))
        )
    }

    private func snapshot(from fixtures: FixtureSet) -> KnowledgeSnapshot {
        let manifest = KnowledgeManifest(
            manifestVersion: 1,
            releaseID: "b6-synthetic-integration",
            publishedAt: "2026-12-24",
            libraries: KnowledgeLibraryVersions(
                techniques: KnowledgeLibraryVersion(schemaVersion: 1, dataVersion: "b6-fixture-1.0", contentHash: "synthetic-techniques"),
                accessories: KnowledgeLibraryVersion(schemaVersion: 1, dataVersion: "b6-fixture-1.0", contentHash: "synthetic-accessories"),
                anchors: KnowledgeLibraryVersion(schemaVersion: 1, dataVersion: "b6-fixture-1.0", contentHash: "synthetic-anchors")
            )
        )
        return KnowledgeSnapshot(
            manifest: manifest,
            techniques: fixtures.techniques,
            accessories: fixtures.accessories,
            anchors: fixtures.anchors
        )
    }

    private func loadedRegistry(from snapshot: KnowledgeSnapshot) throws -> KnowledgeRegistry {
        let data = try JSONEncoder().encode(snapshot)
        return try KnowledgeLoader.load(from: data)
    }

    @Test
    func threeSyntheticLibrariesLoadIntoOneRegistryAndResolveCrossLibraryRelations() throws {
        let fixtures = try fixtureSet()
        let registry = try loadedRegistry(from: snapshot(from: fixtures))

        #expect(registry.techniques().map(\.id) == ["b6-tech-contrast-02", "b6-tech-layer-01"])
        #expect(registry.accessories().map(\.id) == [
            "b6-accessory-rule-01", "b6-accessory-rule-03", "b6-accessory-rule-02"
        ])
        #expect(registry.anchors().map(\.id) == ["b6-anchor-alt-02", "b6-anchor-open-01"])

        let related = try registry.related(to: "b6-tech-layer-01", in: .technique)
        #expect(related.map(\.id) == ["b6-accessory-rule-01", "b6-anchor-open-01"])
        #expect(related.map(\.library) == [.accessory, .anchor])
    }

    @Test
    func openRetrievalKeepsAllTechniquesAndAnchorsRegardlessOfPreferredStyle() throws {
        let registry = try loadedRegistry(from: snapshot(from: fixtureSet()))
        let context = KnowledgeRetrievalContext(preferredStyleExpressions: ["quiet"])

        let techniques = registry.searchTechniques(context: context)
        #expect(techniques.count == 2)
        #expect(Set(techniques.map(\.item.id)) == Set(["b6-tech-layer-01", "b6-tech-contrast-02"]))

        let anchors = registry.searchAnchors(context: context)
        #expect(anchors.count == 2)
        #expect(Set(anchors.map(\.item.id)) == Set(["b6-anchor-open-01", "b6-anchor-alt-02"]))
        #expect(anchors.first(where: { $0.item.id == "b6-anchor-open-01" })?.item.metadata.applicability.styleExpressions.isEmpty == true)
        #expect(anchors.allSatisfy { $0.item.metadata.library == .anchor })
    }

    @Test
    func techniqueAndAnchorEvidenceReachRecommendationReasonsWithExactTraceability() throws {
        let registry = try loadedRegistry(from: snapshot(from: fixtureSet()))
        let candidate = StylingCandidate(
            id: "b6-look-01",
            garmentIDs: ["top-01", "bottom-01"],
            styleDirection: "user-selected-direction"
        )
        let garments = [
            StylingGarment(id: "top-01", name: "合成上衣", role: .top),
            StylingGarment(id: "bottom-01", name: "合成下装", role: .bottom)
        ]

        let technique = try #require(registry.technique(id: "b6-tech-layer-01"))
        let anchor = try #require(registry.anchor(id: "b6-anchor-open-01"))
        let techniqueEvidence = try StylingKnowledgeEvidenceBuilder.build(
            metadata: technique.metadata,
            relatedGarmentIDs: ["top-01"],
            garments: garments,
            observedFacts: ["top-01:role=top"],
            dimension: .visualHarmony,
            explanation: "合成技巧与已观察上衣角色相符。"
        )
        let anchorEvidence = try StylingKnowledgeEvidenceBuilder.build(
            metadata: anchor.metadata,
            relatedGarmentIDs: ["top-01"],
            garments: garments,
            observedFacts: ["top-01:role=top"],
            dimension: .visualHarmony,
            explanation: "开放式锚点与已观察单品建立关联。"
        )

        var evaluation = StylingEvaluation(
            candidateID: candidate.id,
            findings: [],
            dimensionScores: [
                StylingDimensionScore(
                    dimension: .visualHarmony,
                    score: 82,
                    confidence: 0.85,
                    explanation: "基于现有评价结果。"
                )
            ],
            weightedScore: 82,
            confidence: 0.85,
            revisionSuggestions: []
        )
        evaluation.knowledgeEvidence = [techniqueEvidence, anchorEvidence]

        let reasons = StylingRecommendationReasonGenerator.generate(
            candidate: candidate,
            evaluation: evaluation,
            request: StylingRequest()
        )
        let techniqueReason = reasons.first {
            $0.sourceEvidenceIDs?.contains(StylingKnowledgeEvidenceBuilder.stableEvidenceID(library: .technique, knowledgeID: "b6-tech-layer-01", dataVersion: "b6-fixture-1.0")) == true
        }
        let anchorReason = reasons.first {
            $0.sourceEvidenceIDs?.contains(StylingKnowledgeEvidenceBuilder.stableEvidenceID(library: .anchor, knowledgeID: "b6-anchor-open-01", dataVersion: "b6-fixture-1.0")) == true
        }

        #expect(techniqueReason != nil)
        #expect(anchorReason != nil)
        #expect(techniqueReason?.evidenceGarmentIDs == ["top-01"])
        #expect(anchorReason?.evidenceGarmentIDs == ["top-01"])
        #expect(techniqueEvidence.reference.knowledgeID == "b6-tech-layer-01")
        #expect(techniqueEvidence.reference.dataVersion == "b6-fixture-1.0")
        #expect(techniqueEvidence.reference.relatedGarmentIDs == ["top-01"])
        #expect(anchorEvidence.reference.knowledgeID == "b6-anchor-open-01")
        #expect(anchorEvidence.reference.dataVersion == "b6-fixture-1.0")
        #expect(anchorEvidence.reference.relatedGarmentIDs == ["top-01"])
    }

    @Test
    func accessoryRuleLayerRetainsAndOrMatchingAndPriorityThenStableIDOrder() throws {
        let registry = try loadedRegistry(from: snapshot(from: fixtureSet()))
        let ordered = registry.searchAccessories(context: KnowledgeRetrievalContext())
        #expect(ordered.map(\.item.id) == [
            "b6-accessory-rule-01", "b6-accessory-rule-03", "b6-accessory-rule-02"
        ])
        #expect(ordered.map(\.item.priorityLevel) == [7, 7, 2])

        let rule = try #require(registry.accessory(id: "b6-accessory-rule-01"))
        #expect(try LegacyAccessoryConditionParser.matches(
            triggerCondition: rule.triggerCondition,
            observedValues: ["scene": "casual", "weather": "dry"]
        ))
        #expect(try LegacyAccessoryConditionParser.matches(
            triggerCondition: rule.triggerCondition,
            observedValues: ["scene": "commute", "weather": "dry"]
        ))
        #expect(try !LegacyAccessoryConditionParser.matches(
            triggerCondition: rule.triggerCondition,
            observedValues: ["scene": "casual", "weather": "rain"]
        ))
        #expect(try !LegacyAccessoryConditionParser.matches(
            triggerCondition: rule.triggerCondition,
            observedValues: ["scene": "other", "weather": "dry"]
        ))
        #expect(try !LegacyAccessoryConditionParser.matches(
            triggerCondition: rule.triggerCondition,
            observedValues: ["scene": "casual"]
        ))
    }

    @Test
    func freshLoaderReloadDoesNotReuseRemovedRecordsOrLeakRegistryState() throws {
        let originalSnapshot = snapshot(from: try fixtureSet())
        let originalRegistry = try loadedRegistry(from: originalSnapshot)
        #expect(originalRegistry.technique(id: "b6-tech-layer-01") != nil)

        var editedSnapshot = originalSnapshot
        editedSnapshot.techniques.removeAll { $0.id == "b6-tech-layer-01" }
        // Keep the edited snapshot internally valid: remove the reciprocal reference
        // to the deleted technique rather than weakening relation validation.
        if let anchorIndex = editedSnapshot.anchors.firstIndex(where: { $0.id == "b6-anchor-open-01" }) {
            editedSnapshot.anchors[anchorIndex].metadata.relations.removeAll {
                $0.targetLibrary == .technique && $0.targetID == "b6-tech-layer-01"
            }
        }
        let reloadedRegistry = try loadedRegistry(from: editedSnapshot)

        #expect(reloadedRegistry.technique(id: "b6-tech-layer-01") == nil)
        #expect(reloadedRegistry.techniques().map(\.id) == ["b6-tech-contrast-02"])
        // The first registry remains an immutable snapshot; the fresh load sees only new data.
        #expect(originalRegistry.technique(id: "b6-tech-layer-01") != nil)
        #expect(originalRegistry.techniques().count == 2)
    }

    @Test
    func accessoryAdvisorEvidenceRetainsVersionAndReachesRecommendationReason() throws {
        let registry = try loadedRegistry(from: snapshot(from: fixtureSet()))
        let rule = try #require(registry.accessory(id: "b6-accessory-rule-03"))
        let bag = StylingGarment(
            id: "b6-owned-belt", name: "皮带", role: .accessory,
            accessoryKind: .belt, isOwned: true,
            fieldEvidence: [
                "accessoryKind": StylingAttributeEvidence(
                    attribute: "accessoryKind", source: "manual",
                    confirmationState: "manually_confirmed", confidence: 1,
                    originalItemID: "b6-owned-belt"
                )
            ]
        )
        let coverage = AccessoryInventoryCoverage(
            state: .unknown, scope: "用户当前已录入衣橱"
        )
        let assessment = try #require(AccessoryInventoryAdvisor().assess(
            registry: registry, garments: [bag],
            observedValues: ["scene": "commute", "weather": "dry"],
            coverage: coverage
        ).first { $0.ruleID == rule.id })
        #expect(assessment.state == .availableToTry)
        #expect(assessment.matchedGarmentIDs == [bag.id])

        let knowledgeEvidence = try StylingKnowledgeEvidenceBuilder.build(
            metadata: rule.metadata,
            relatedGarmentIDs: [bag.id],
            garments: [bag],
            observedFacts: ["b6-owned-belt:role=accessory"],
            dimension: .visualHarmony,
            explanation: "配饰知识规则与已确认衣物建立关联。"
        )
        #expect(knowledgeEvidence.reference.knowledgeID == rule.id)
        #expect(knowledgeEvidence.reference.library == .accessory)
        #expect(knowledgeEvidence.reference.dataVersion == rule.metadata.dataVersion)
        #expect(knowledgeEvidence.reference.relatedGarmentIDs == [bag.id])
        #expect(knowledgeEvidence.reference.observationIDs == ["b6-owned-belt:role=accessory"])

        var evaluation = StylingEvaluation(
            candidateID: "b6-accessory-look", findings: [],
            dimensionScores: [StylingDimensionScore(
                dimension: .visualHarmony, score: 80, confidence: 0.8,
                explanation: "基于现有评价结果。"
            )],
            weightedScore: 80, confidence: 0.8, revisionSuggestions: []
        )
        evaluation.knowledgeEvidence = [knowledgeEvidence]
        let candidate = StylingCandidate(
            id: "b6-accessory-look", garmentIDs: [bag.id], styleDirection: "日常"
        )
        let reason = StylingRecommendationReasonGenerator.generate(
            candidate: candidate, evaluation: evaluation, request: StylingRequest()
        ).first {
            $0.sourceEvidenceIDs?.contains(
                StylingKnowledgeEvidenceBuilder.stableEvidenceID(library: .accessory, knowledgeID: "b6-accessory-rule-03", dataVersion: "b6-fixture-1.0")
            ) == true
        }
        #expect(reason != nil)
        #expect(reason?.evidenceGarmentIDs == [bag.id])
    }

}
