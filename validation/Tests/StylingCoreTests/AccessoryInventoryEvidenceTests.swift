import Foundation
import Testing
@testable import StylingCore

struct AccessoryInventoryEvidenceTests {
    private func item(
        _ id: String,
        owned: Bool = true,
        source: String? = "手动",
        status: ClothingStatus = .clean,
        name: String = "羊毛围巾",
        tag: String = "scarf"
    ) -> Item {
        var value = Item(
            id: id, name: name, slot: .acc, color: "#777777", colorName: "灰",
            source: source, tone: .neutral, isAccent: false, style: [], tags: [tag],
            formality: 2, minTemp: 0, maxTemp: 30, owned: owned, img: "synthetic"
        )
        value.status = status
        return value
    }

    private func ruleRecord(
        id: String = "synthetic-scarf-rule",
        suggestedType: String = "围巾",
        conditions: [String: String] = ["scene": "通勤"]
    ) -> LegacyAccessoryRuleRecord {
        LegacyAccessoryRuleRecord(
            id: id, name: "合成围巾规则", category: "颈部配饰",
            description: "仅用于测试。", tags: ["synthetic"],
            triggerCondition: conditions, suggestedType: suggestedType, priorityLevel: 3,
            absenceTips: ["可不佩戴"], visualObservations: [], expectedEffects: [],
            imagePromptModifier: nil,
            applicability: KnowledgeApplicability(scenes: ["通勤"]),
            relations: [],
            provenance: KnowledgeProvenance(source: "synthetic-test", reference: "fixture://\(id)")
        )
    }

    private func registry(
        record: LegacyAccessoryRuleRecord? = nil,
        dataVersion: String = "synthetic-v1"
    ) throws -> KnowledgeRegistry {
        let version = KnowledgeLibraryVersion(schemaVersion: 1, dataVersion: dataVersion, contentHash: "synthetic")
        let manifest = KnowledgeManifest(
            manifestVersion: 1, releaseID: "synthetic-inventory-evidence", publishedAt: "2026-12-24",
            libraries: KnowledgeLibraryVersions(techniques: version, accessories: version, anchors: version)
        )
        let adapted = try LegacyAccessoryRuleAdapter.adapt(
            record ?? ruleRecord(), schemaVersion: 1, dataVersion: dataVersion
        )
        return try KnowledgeRegistry(snapshot: KnowledgeSnapshot(manifest: manifest, accessories: [adapted]))
    }

    private func completeCoverage(id: String? = "coverage-confirmation-1") -> AccessoryInventoryCoverage {
        AccessoryInventoryCoverage(
            state: .complete,
            scope: "全部衣橱配饰",
            evidence: [
                AccessoryInventoryCoverageEvidence(
                    source: "synthetic-user-confirmation",
                    statement: "已逐项确认本次配饰库存范围完整。",
                    confirmationState: "manually_confirmed",
                    garmentIDs: ["fixture-inventory"],
                    id: id
                ),
                AccessoryInventoryCoverageEvidence(
                    source: "synthetic-user-confirmation",
                    statement: "收纳区域也已核对。",
                    confirmationState: "manually_confirmed",
                    garmentIDs: ["fixture-storage"],
                    id: "coverage-confirmation-2"
                )
            ]
        )
    }

    private func assessment(
        items: [Item] = [],
        coverage: AccessoryInventoryCoverage? = nil,
        record: LegacyAccessoryRuleRecord? = nil
    ) throws -> (KnowledgeRegistry, AccessoryInventoryAssessment) {
        let registry = try registry(record: record)
        let projected = LegacyItemAdapter.project(items)
        let result = AccessoryInventoryAdvisor().assess(
            registry: registry,
            garments: projected,
            observedValues: ["scene": "通勤"],
            coverage: coverage ?? completeCoverage()
        )
        return (registry, try #require(result.first))
    }

    private func build(
        items: [Item] = [],
        coverage: AccessoryInventoryCoverage? = nil,
        record: LegacyAccessoryRuleRecord? = nil
    ) throws -> AccessoryInventoryEvidence {
        let (registry, result) = try assessment(items: items, coverage: coverage, record: record)
        return try #require(AccessoryInventoryEvidenceBuilder.build(
            assessments: [result], rules: registry.accessories()
        ).first)
    }

    @Test func buildsNegativeEvidenceOnlyFromVerifiedMissingAssessment() throws {
        let unrelatedBelt = item("owned-belt", name: "皮带", tag: "belt")
        let evidence = try build(items: [unrelatedBelt])
        #expect(evidence.evidenceKind == .inventoryAbsent)
        #expect(evidence.assessmentState == .missing)
        #expect(evidence.matchedKind == .scarf)
        #expect(evidence.matchedGarmentIDs.isEmpty)
    }

    @Test func retainsDataVersionAndRuleProvenanceFromRegistry() throws {
        let evidence = try build(items: [item("owned-belt", name: "皮带", tag: "belt")])
        #expect(evidence.ruleID == "synthetic-scarf-rule")
        #expect(evidence.dataVersion == "synthetic-v1")
        #expect(evidence.ruleProvenance.source == "synthetic-test")
        #expect(evidence.ruleProvenance.reference == "fixture://synthetic-scarf-rule")
        #expect(evidence.triggerCondition == ["scene": "通勤"])
        #expect(evidence.suggestedType == "围巾")
    }

    @Test func referencesCoverageEvidenceByStableIDAndRetainsItsSourceFacts() throws {
        let evidence = try build(items: [item("owned-belt", name: "皮带", tag: "belt")])
        #expect(evidence.coverageReferences.map(\.coverageEvidenceID) == [
            "coverage-confirmation-1", "coverage-confirmation-2"
        ])
        let reference = try #require(evidence.coverageReferences.first)
        #expect(reference.source == "synthetic-user-confirmation")
        #expect(reference.confirmationState == "manually_confirmed")
        #expect(reference.statement == "已逐项确认本次配饰库存范围完整。")
        #expect(reference.scope == "全部衣橱配饰")
    }

    @Test func unknownCoverageCannotProduceNegativeEvidence() throws {
        let coverage = AccessoryInventoryCoverage(state: .unknown, scope: "全部衣橱配饰")
        let evidence = try build(coverage: coverage)
        #expect(evidence.evidenceKind == .indeterminate)
        #expect(evidence.assessmentState == .unknown)
    }

    @Test func incompleteCoverageCannotProduceNegativeEvidence() throws {
        let coverage = AccessoryInventoryCoverage(
            state: .incomplete, scope: "全部衣橱配饰",
            evidence: [AccessoryInventoryCoverageEvidence(
                source: "synthetic-audit", statement: "仍有区域未核对。",
                confirmationState: "manually_confirmed", id: "coverage-incomplete"
            )]
        )
        let evidence = try build(coverage: coverage)
        #expect(evidence.evidenceKind == .indeterminate)
        #expect(evidence.assessmentState == .unknown)
    }

    @Test func missingCoverageEvidenceIDCannotProduceTraceabilityClaim() throws {
        let evidence = try build(
            items: [item("owned-belt", name: "皮带", tag: "belt")],
            coverage: completeCoverage(id: nil)
        )
        #expect(evidence.evidenceKind == .indeterminate)
        #expect(evidence.assessmentState == .unknown)
        #expect(evidence.coverageReferences.count == 1)
    }

    @Test func nonMissingStatesNeverBecomeNegativeEvidence() throws {
        let available = try build(items: [item("available-scarf")])
        #expect(available.assessmentState == .availableToTry)
        #expect(available.evidenceKind == .inventoryPresent)

        let unavailable = try build(items: [item("dirty-scarf", status: .dirty)])
        #expect(unavailable.assessmentState == .ownedButUnavailable)
        #expect(unavailable.evidenceKind == .inventoryPresent)

        let wishlist = try build(items: [item("wishlist-scarf", owned: false, source: "商品链接")])
        #expect(wishlist.assessmentState == .wishlistOnly)
        #expect(wishlist.evidenceKind == .wishlistSignal)

        let unknown = try build(items: [item("unowned-unknown", owned: false, source: "拍照识别")])
        #expect(unknown.assessmentState == .unknown)
        #expect(unknown.evidenceKind == .indeterminate)
    }

    @Test func missingAssessmentWithUnmappedKindBecomesUnknownFact() throws {
        let (registry, original) = try assessment(items: [item("owned-belt", name: "皮带", tag: "belt")])
        var invalid = original
        invalid.matchedKind = nil
        let evidence = try #require(AccessoryInventoryEvidenceBuilder.build(
            assessments: [invalid], rules: registry.accessories()
        ).first)
        #expect(evidence.assessmentState == .unknown)
        #expect(evidence.evidenceKind == .indeterminate)
    }

    @Test func missingAssessmentWithMatchedGarmentIDBecomesUnknownFact() throws {
        let (registry, original) = try assessment(items: [item("owned-belt", name: "皮带", tag: "belt")])
        var invalid = original
        invalid.matchedGarmentIDs = ["unexpected-garment"]
        let evidence = try #require(AccessoryInventoryEvidenceBuilder.build(
            assessments: [invalid], rules: registry.accessories()
        ).first)
        #expect(evidence.assessmentState == .unknown)
        #expect(evidence.evidenceKind == .indeterminate)
    }

    @Test func legacyCoverageEvidencePayloadWithoutIDStillDecodes() throws {
        let original = AccessoryInventoryCoverageEvidence(
            source: "legacy-source", statement: "旧格式覆盖记录。",
            confirmationState: "manually_confirmed", garmentIDs: ["item-1"]
        )
        let encoded = try JSONEncoder().encode(original)
        var object = try #require(JSONSerialization.jsonObject(with: encoded) as? [String: Any])
        object.removeValue(forKey: "id")
        let legacyData = try JSONSerialization.data(withJSONObject: object)
        let decoded = try JSONDecoder().decode(AccessoryInventoryCoverageEvidence.self, from: legacyData)
        #expect(decoded.id == nil)
        #expect(decoded.source == "legacy-source")
        #expect(decoded.garmentIDs == ["item-1"])
    }

    @Test func doesNotModifyStylingEvaluationOrRanking() throws {
        let evaluation = StylingEvaluation(
            candidateID: "synthetic-candidate", findings: [],
            dimensionScores: [StylingDimensionScore(
                dimension: .visualHarmony, score: 81, confidence: 0.8, explanation: "合成评价"
            )],
            weightedScore: 81, confidence: 0.8, revisionSuggestions: []
        )
        let originalScore = evaluation.weightedScore
        let originalDimensions = evaluation.dimensionScores
        let originalFindings = evaluation.findings
        let adjustments = [
            StylingRankingAdjustment(
                candidateID: "synthetic-candidate", kind: .diversity,
                amount: 1, reason: "既有排序取舍", comparedCandidateID: "other"
            )
        ]
        let originalAmount = adjustments[0].amount
        let originalReason = adjustments[0].reason

        _ = try build(items: [item("owned-belt", name: "皮带", tag: "belt")])

        #expect(evaluation.weightedScore == originalScore)
        #expect(evaluation.dimensionScores == originalDimensions)
        #expect(evaluation.findings == originalFindings)
        #expect(adjustments[0].amount == originalAmount)
        #expect(adjustments[0].reason == originalReason)
    }

    @Test func missingOrDuplicateCoverageIDsRemainIndeterminateAcrossEvidenceBoundary() throws {
        let invalidCoverages = [
            AccessoryInventoryCoverage(state: .complete, scope: "全部衣橱配饰", evidence: [
                AccessoryInventoryCoverageEvidence(source: "synthetic-user-confirmation",
                    statement: "已核对。", confirmationState: "manually_confirmed")
            ]),
            AccessoryInventoryCoverage(state: .complete, scope: "全部衣橱配饰", evidence: [
                AccessoryInventoryCoverageEvidence(source: "synthetic-user-confirmation",
                    statement: "已核对。", confirmationState: "manually_confirmed", id: " \t ")
            ]),
            AccessoryInventoryCoverage(state: .complete, scope: "全部衣橱配饰", evidence: [
                AccessoryInventoryCoverageEvidence(source: "synthetic-user-confirmation",
                    statement: "已核对区域一。", confirmationState: "manually_confirmed", id: "duplicate"),
                AccessoryInventoryCoverageEvidence(source: "synthetic-user-confirmation",
                    statement: "已核对区域二。", confirmationState: "manually_confirmed", id: " duplicate ")
            ])
        ]
        for coverage in invalidCoverages {
            let (registry, assessment) = try assessment(
                items: [item("owned-belt", name: "皮带", tag: "belt")], coverage: coverage
            )
            #expect(assessment.state == .unknown)
            let evidence = try #require(AccessoryInventoryEvidenceBuilder.build(
                assessments: [assessment], rules: registry.accessories()
            ).first)
            #expect(evidence.assessmentState == .unknown)
            #expect(evidence.evidenceKind == .indeterminate)
        }
        let (registry, cleanAssessment) = try assessment(items: [item("owned-belt", name: "皮带", tag: "belt")])
        #expect(cleanAssessment.state == .missing)
        let cleanEvidence = try #require(AccessoryInventoryEvidenceBuilder.build(
            assessments: [cleanAssessment], rules: registry.accessories()
        ).first)
        #expect(cleanEvidence.assessmentState == .missing)
        #expect(cleanEvidence.evidenceKind == .inventoryAbsent)
    }


    @Test func inventoryEvidenceDecodingUsesCanonicalArrayOrderingLikeDirectInitialization() throws {
        let baseEvidence = try build(items: [item("owned-belt", name: "皮带", tag: "belt")])
        let expected = AccessoryInventoryEvidence(
            id: baseEvidence.id,
            ruleID: baseEvidence.ruleID,
            dataVersion: baseEvidence.dataVersion,
            ruleProvenance: baseEvidence.ruleProvenance,
            triggerCondition: baseEvidence.triggerCondition,
            suggestedType: baseEvidence.suggestedType,
            matchedKind: baseEvidence.matchedKind,
            matchedGarmentIDs: ["garment-z", "garment-a"],
            coverageReferences: [
                AccessoryInventoryCoverageReference(
                    coverageEvidenceID: "coverage-z", source: "synthetic",
                    confirmationState: "manually_confirmed", statement: "区域 Z", scope: "全部配饰"
                ),
                AccessoryInventoryCoverageReference(
                    coverageEvidenceID: "coverage-a", source: "synthetic",
                    confirmationState: "manually_confirmed", statement: "区域 A", scope: "全部配饰"
                )
            ],
            assessmentState: baseEvidence.assessmentState,
            evidenceKind: baseEvidence.evidenceKind
        )
        let encoded = try JSONEncoder().encode(expected)
        var object = try #require(JSONSerialization.jsonObject(with: encoded) as? [String: Any])
        object["matchedGarmentIDs"] = ["garment-z", "garment-a"]
        object["coverageReferences"] = [
            [
                "coverageEvidenceID": "coverage-z", "source": "synthetic",
                "confirmationState": "manually_confirmed", "statement": "区域 Z", "scope": "全部配饰"
            ],
            [
                "coverageEvidenceID": "coverage-a", "source": "synthetic",
                "confirmationState": "manually_confirmed", "statement": "区域 A", "scope": "全部配饰"
            ]
        ]
        let unorderedData = try JSONSerialization.data(withJSONObject: object)
        let decoded = try JSONDecoder().decode(AccessoryInventoryEvidence.self, from: unorderedData)

        #expect(decoded == expected)
        #expect(decoded.matchedGarmentIDs == ["garment-a", "garment-z"])
        #expect(decoded.coverageReferences.map(\.coverageEvidenceID) == ["coverage-a", "coverage-z"])
    }


    @Test func ambiguousGarmentIDsPreventVerifiedInventoryAbsence() throws {
        let (registry, original) = try assessment(
            items: [item("owned-belt", name: "皮带", tag: "belt")],
            coverage: completeCoverage()
        )
        #expect(original.state == .missing)
        #expect(original.matchedGarmentIDs.isEmpty)

        var forward = original
        forward.ambiguousGarmentIDs = ["ambiguous-z", "ambiguous-a"]
        let forwardEvidence = try #require(AccessoryInventoryEvidenceBuilder.build(
            assessments: [forward], rules: registry.accessories()
        ).first)
        #expect(forwardEvidence.assessmentState == .unknown)
        #expect(forwardEvidence.evidenceKind == .indeterminate)
        #expect(forwardEvidence.evidenceKind != .inventoryAbsent)

        var reversed = original
        reversed.ambiguousGarmentIDs = ["ambiguous-a", "ambiguous-z"]
        let reversedEvidence = try #require(AccessoryInventoryEvidenceBuilder.build(
            assessments: [reversed], rules: registry.accessories()
        ).first)
        #expect(reversedEvidence == forwardEvidence)

        var incomplete = original
        incomplete.state = .missing
        incomplete.ambiguousGarmentIDs = ["ambiguous-a"]
        incomplete.coverage = AccessoryInventoryCoverage(
            state: .incomplete,
            scope: "全部衣橱配饰",
            evidence: [
                AccessoryInventoryCoverageEvidence(
                    source: "synthetic-user-confirmation",
                    statement: "仍有区域未核对。",
                    confirmationState: "manually_confirmed",
                    id: "coverage-incomplete"
                )
            ]
        )
        let incompleteEvidence = try #require(AccessoryInventoryEvidenceBuilder.build(
            assessments: [incomplete], rules: registry.accessories()
        ).first)
        #expect(incompleteEvidence.assessmentState == .unknown)
        #expect(incompleteEvidence.evidenceKind == .indeterminate)
        #expect(incompleteEvidence.evidenceKind != .inventoryAbsent)
    }

}
