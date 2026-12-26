import Foundation
import Testing
@testable import StylingCore

struct StylingIntegrationTests {
    @Test func lockedItemAndRejectedOutfitFlowFromLegacyInput() async throws {
        let shirt = Item(id: "shirt", name: "宽松白衬衫", slot: .top, color: "#FFFFFF", colorName: "白", tone: .neutral, isAccent: false, style: ["日系"], tags: [], formality: 2, minTemp: 10, maxTemp: 28, owned: true, img: "shirt", fitFeedback: "large")
        let trousers = Item(id: "trousers", name: "深色直筒裤", slot: .bottom, color: "#333333", colorName: "深灰", tone: .neutral, isAccent: false, style: ["极简"], tags: [], formality: 2, minTemp: 5, maxTemp: 30, owned: true, img: "trousers")
        let shoes = Item(id: "shoes", name: "日常鞋", slot: .shoes, color: "#222222", colorName: "黑", tone: .neutral, isAccent: false, style: [], tags: [], formality: 2, minTemp: 0, maxTemp: 35, owned: true, img: "shoes")
        let rejected: Set<[String]> = [["shirt", "trousers", "shoes"]]
        let input = FiveInput(
            items: [shirt, trousers, shoes], occasion: .casual, intent: .relaxed,
            city: .unknown,
            ctx: SixContext(occasion: .casual, intent: .relaxed, height: nil, bust: nil, waist: nil, hips: nil, coldest: nil),
            anchors: [], dateKey: "2026-12-15", excluding: rejected,
            lockedItemId: "shirt"
        )
        let request = LegacyStylingInputAdapter.request(from: input)
        #expect(request.preferredGarmentIDs == ["shirt"])
        #expect(request.excludedOutfitSignatures.contains("shirt|shoes|trousers"))

        let projected = LegacyItemAdapter.project(input.items)
        #expect(projected.first(where: { $0.id == "shirt" })?.fitObservation == .tooLarge)
        let result = try await LegacyStylingShadowRunner().run(input: input, profile: Profile())
        #expect(result.candidates.isEmpty) // The only available complete look was explicitly rejected today.
    }

    @Test func lockedItemIsNeverSilentlyDroppedByCandidateGeneration() async throws {
        let garments = [
            StylingGarment(id: "locked-top", name: "用户指定上衣", role: .top),
            StylingGarment(id: "other-top", name: "备用上衣", role: .top),
            StylingGarment(id: "bottom", name: "裤子", role: .bottom),
            StylingGarment(id: "shoes", name: "鞋", role: .shoes)
        ]
        let result = try await StylingEngine().recommend(
            garments: garments,
            preferences: StylingPreferenceProfile(),
            request: StylingRequest(preferredGarmentIDs: ["locked-top"])
        )
        #expect(!result.candidates.isEmpty)
        #expect(result.candidates.allSatisfy { $0.garmentIDs.contains("locked-top") })
    }

    @Test func unavailableLockedItemReturnsExplicitDiagnostic() async throws {
        let garments = [
            StylingGarment(id: "locked-top", name: "待洗上衣", role: .top, availability: .washing),
            StylingGarment(id: "bottom", name: "裤子", role: .bottom)
        ]
        let result = try await StylingEngine().recommend(
            garments: garments,
            preferences: StylingPreferenceProfile(),
            request: StylingRequest(preferredGarmentIDs: ["locked-top"])
        )
        #expect(result.candidates.isEmpty)
        #expect(result.diagnostics.contains { $0.contains("指定的单品当前不可用") })
    }

    @Test func sameDayRejectedCombinationNeverReturns() async throws {
        let garments = [
            StylingGarment(id: "top", name: "上衣", role: .top),
            StylingGarment(id: "bottom", name: "裤子", role: .bottom),
            StylingGarment(id: "shoes", name: "鞋", role: .shoes)
        ]
        let result = try await StylingEngine().recommend(
            garments: garments,
            preferences: StylingPreferenceProfile(),
            request: StylingRequest(excludedOutfitSignatures: ["bottom|shoes|top"])
        )
        #expect(result.candidates.isEmpty)
    }

    @Test func rejectingAnOutfitDoesNotExcludeItsShoesFromOtherCandidates() async throws {
        let garments = [
            StylingGarment(id: "top-a", name: "上衣A", role: .top),
            StylingGarment(id: "top-b", name: "上衣B", role: .top),
            StylingGarment(id: "bottom-a", name: "裤子A", role: .bottom),
            StylingGarment(id: "bottom-b", name: "裤子B", role: .bottom),
            StylingGarment(id: "daily-shoes", name: "日常鞋", role: .shoes)
        ]
        let rejectedSignature = "bottom-a|daily-shoes|top-a"
        let candidates = try await StylingCandidateGenerator().generate(
            garments: garments,
            preferences: StylingPreferenceProfile(preferredStyleFamilies: ["日常"]),
            body: nil,
            request: StylingRequest(
                excludedOutfitSignatures: [rejectedSignature],
                requestedLookCount: 3
            ),
            principles: []
        )

        #expect(!candidates.isEmpty)
        #expect(candidates.allSatisfy { $0.garmentIDs.contains("daily-shoes") })
        #expect(candidates.allSatisfy { $0.signature != rejectedSignature })
        #expect(candidates.contains { $0.garmentIDs.contains("top-b") })
    }


    @Test func shadowRunnerUsesStyleTrackAndProjectsOnlyOwnedWardrobeItems() async throws {
        let top = Item(
            id: "owned-top", name: "白衬衫", slot: .top,
            color: "#FFFFFF", colorName: "白", tone: .neutral,
            isAccent: false, style: ["极简"], tags: [],
            formality: 2, minTemp: 5, maxTemp: 30, owned: true, img: "top"
        )
        let bottom = Item(
            id: "owned-bottom", name: "深色直筒裤", slot: .bottom,
            color: "#222222", colorName: "黑", tone: .neutral,
            isAccent: false, style: ["Cityboy"], tags: [],
            formality: 2, minTemp: 0, maxTemp: 35, owned: true, img: "bottom"
        )
        let wish = Item(
            id: "wishlist-shoes", name: "愿望鞋", slot: .shoes,
            color: "#333333", colorName: "灰", tone: .neutral,
            isAccent: false, style: [], tags: [],
            formality: 2, minTemp: 0, maxTemp: 35, owned: false, img: "wish"
        )
        let input = FiveInput(
            items: [top, bottom, wish],
            occasion: .casual,
            intent: .relaxed,
            city: .unknown,
            ctx: SixContext(
                occasion: .casual, intent: .relaxed,
                height: nil, bust: nil, waist: nil, hips: nil, coldest: nil
            ),
            anchors: [],
            dateKey: "2026-12-22",
            styleTrack: StyleTrack(styles: ["Cityboy": 0.95], colors: ["黑": 0.8], fits: ["直筒": 0.9])
        )

        let result = try await LegacyStylingShadowRunner().run(
            input: input,
            profile: Profile()
        )

        #expect(!result.candidates.isEmpty)
        #expect(result.candidates.contains { $0.styleDirection == "Cityboy" })
        #expect(result.candidates.allSatisfy { !$0.garmentIDs.contains("wishlist-shoes") })
        #expect(result.candidates.allSatisfy { $0.garmentIDs.contains("owned-top") && $0.garmentIDs.contains("owned-bottom") })
    }

}

extension StylingIntegrationTests {
    private func endToEndWardrobeItems() -> [Item] {
        [
            Item(id: "e2e-top-white", name: "白色宽松衬衫", slot: .top, color: "#FFFFFF", colorName: "白", tone: .neutral, isAccent: false, style: ["Cityboy", "极简"], tags: [], formality: 3, minTemp: 8, maxTemp: 28, owned: true, img: "top-white", fit: "loose", fabric: "棉"),
            Item(id: "e2e-top-blue", name: "蓝色合身衬衫", slot: .top, color: "#334E68", colorName: "蓝", tone: .cool, isAccent: false, style: ["通勤"], tags: [], formality: 4, minTemp: 8, maxTemp: 28, owned: true, img: "top-blue", fit: "regular", fabric: "棉"),
            Item(id: "e2e-bottom-black", name: "黑色直筒裤", slot: .bottom, color: "#222222", colorName: "黑", tone: .neutral, isAccent: false, style: ["极简"], tags: [], formality: 3, minTemp: 5, maxTemp: 30, owned: true, img: "bottom-black", fit: "straight", fabric: "棉"),
            Item(id: "e2e-bottom-beige", name: "米色阔腿裤", slot: .bottom, color: "#C8B89A", colorName: "米", tone: .warm, isAccent: false, style: ["休闲"], tags: [], formality: 2, minTemp: 10, maxTemp: 32, owned: true, img: "bottom-beige", fit: "loose", fabric: "亚麻"),
            Item(id: "e2e-outer-rain", name: "轻薄防水外套", slot: .outer, color: "#52616B", colorName: "灰", tone: .cool, isAccent: false, style: ["机能"], tags: [], formality: 2, minTemp: 5, maxTemp: 24, owned: true, img: "outer-rain", fabric: "防水面料", warmth: 2),
            Item(id: "e2e-outer-wool", name: "羊毛长外套", slot: .outer, color: "#665B50", colorName: "棕", tone: .warm, isAccent: false, style: ["通勤"], tags: [], formality: 4, minTemp: -5, maxTemp: 16, owned: true, img: "outer-wool", fabric: "羊毛", warmth: 5),
            Item(id: "e2e-shoes-sneaker", name: "日常运动鞋", slot: .shoes, color: "#FFFFFF", colorName: "白", tone: .neutral, isAccent: false, style: ["休闲"], tags: [], formality: 2, minTemp: 0, maxTemp: 35, owned: true, img: "shoes-sneaker"),
            Item(id: "e2e-shoes-leather", name: "黑色皮鞋", slot: .shoes, color: "#222222", colorName: "黑", tone: .neutral, isAccent: false, style: ["通勤"], tags: [], formality: 4, minTemp: 0, maxTemp: 35, owned: true, img: "shoes-leather"),
            Item(id: "e2e-bag", name: "深色通勤包", slot: .bag, color: "#333333", colorName: "黑", tone: .neutral, isAccent: false, style: ["极简"], tags: [], formality: 3, minTemp: 0, maxTemp: 35, owned: true, img: "bag"),
            Item(id: "e2e-accessory", name: "银色配饰", slot: .acc, color: "#AAAAAA", colorName: "银", tone: .cool, isAccent: true, style: ["极简"], tags: [], formality: 3, minTemp: 0, maxTemp: 35, owned: true, img: "accessory"),
            Item(id: "e2e-wishlist", name: "未购买的鞋", slot: .shoes, color: "#AA0000", colorName: "红", tone: .warm, isAccent: false, style: ["出挑"], tags: [], formality: 3, minTemp: 0, maxTemp: 35, owned: false, img: "wishlist")
        ]
    }

    private func endToEndAnchor() -> InspirationAnchor {
        InspirationAnchor(
            id: "e2e-cityboy-anchor",
            category: "Cityboy",
            designParams: [
                "styleId": "Cityboy",
                "colorStrategy": "low_contrast",
                "palette": "白、黑、灰",
                "materialTendency": "matte",
                "fitType": "上宽松+下直筒",
                "formalityLevel": "2",
                "density": "moderate"
            ],
            slots: [],
            tips: "以低对比配色和松紧平衡建立轻松、克制的日常层次。"
        )
    }

    private func endToEndScene(isRainy: Bool, category: StylingOccasionCategory) -> StylingSceneEnvironment {
        let evidence = StylingSceneFieldEvidence(source: .userSelected, confidence: 1)
        let weatherEvidence = StylingSceneFieldEvidence(source: .weatherAPI, confidence: 0.95)
        return StylingSceneEnvironment(
            occasion: StylingOccasionContext(
                name: isRainy ? "雨天通勤" : "日常休闲",
                category: category,
                formalityLevel: category == .businessMeeting ? .businessCasual : .casual,
                requirements: isRainy ? [.outerwear] : [],
                evidence: evidence
            ),
            venue: StylingVenueContext(category: category == .businessMeeting ? .office : .outdoorAttraction),
            weather: StylingSceneWeather(
                feelsLikeRange: StylingTemperatureRange(
                    minimumCelsius: isRainy ? 8 : 25,
                    maximumCelsius: isRainy ? 12 : 29
                ),
                humidityPercent: isRainy ? 85 : 45,
                precipitation: StylingPrecipitation(probabilityPercent: isRainy ? 90 : 5, isRaining: isRainy),
                fieldEvidence: [
                    "feelsLikeRange": weatherEvidence,
                    "humidityPercent": weatherEvidence,
                    "precipitation": weatherEvidence
                ]
            )
        )
    }

    private func runEndToEnd(
        items: [Item],
        profile: Profile,
        scene: StylingSceneEnvironment,
        requestID: String
    ) async throws -> (StylingEngineResult, [Item], [StylingGarment]) {
        let input = FiveInput(
            items: items,
            occasion: .casual,
            intent: .relaxed,
            city: .unknown,
            ctx: SixContext(occasion: .casual, intent: .relaxed, height: profile.height, bust: nil, waist: nil, hips: profile.hips, coldest: nil),
            anchors: [endToEndAnchor()],
            dateKey: "2026-12-24"
        )
        let snapshot = LegacyItemAdapter.snapshot(input.items)
        var request = LegacyStylingInputAdapter.request(from: input, requestedLookCount: 5)
        request.requestID = requestID
        request = StylingSceneEnvironmentAdapter.applying(scene, to: request)
        let track = StyleTrack(
            styles: ["Cityboy": 0.92],
            colors: ["黑": 0.82, "白": 0.72],
            fits: ["直筒": 0.88],
            materials: ["棉": 0.65]
        )
        let dna = StyleDNA(
            summary: ["偏好克制、低对比的日常造型"],
            signatures: ["低对比配色"],
            keep: ["直筒廓形"],
            never: [],
            likedDirections: ["Cityboy"],
            palette: ["黑", "白"],
            families: [FamilyWeight(id: "Cityboy", weight: 0.92)],
            growth: ["尝试新的层次"],
            updated: "2026-12-24",
            sources: 2,
            sourceBreakdown: [StyleEvidenceSource(kind: "own_photo", count: 2, updated: "2026-12-24")]
        )
        let preferences = LegacyStylingInputAdapter.preferences(
            profile: profile,
            track: track,
            dna: dna,
            taste: TasteProfile(signals: 2)
        )
        let body = LegacyStylingInputAdapter.bodyProfile(from: profile)
        let principles = LegacyStylingInputAdapter.principles(from: input.anchors)
        let result = try await StylingEngine().recommend(
            garments: snapshot.garments,
            preferences: preferences,
            body: body,
            request: request,
            principles: principles
        )
        for candidate in result.candidates {
            guard LegacyStylingShadowRunner.resolveItems(for: candidate, from: input.items) != nil else {
                Issue.record("End-to-end recommendation did not resolve to unique, owned, clean source Items: \(candidate.id)")
                continue
            }
        }
        return (result, input.items, snapshot.garments)
    }

    @Test func completeLegacyWardrobeToRankedReasonsAndOriginalItemsPipeline() async throws {
        let profile = Profile(
            height: 172, legLengthCm: 103, shoulder: 44, hips: 94,
            measured: ["shoulder", "hips"]
        )
        let (result, sourceItems, projected) = try await runEndToEnd(
            items: endToEndWardrobeItems(),
            profile: profile,
            scene: endToEndScene(isRainy: true, category: .businessMeeting),
            requestID: "e2e-complete-pipeline"
        )

        #expect(!result.candidates.isEmpty)
        #expect(result.candidates.count <= 5)
        #expect(result.evaluations.map(\.candidateID) == result.candidates.map(\.id))
        #expect(result.rankingAudit?.orderedCandidateIDs == result.candidates.map(\.id))
        #expect(Set(result.recommendationReasons?.keys.map { $0 } ?? []) == Set(result.candidates.map(\.id)))
        #expect(result.candidates.allSatisfy { !$0.garmentIDs.contains("e2e-wishlist") })
        #expect(result.candidates.contains { $0.principleIDs.contains("e2e-cityboy-anchor") })

        for candidate in result.candidates {
            let resolved = try #require(LegacyStylingShadowRunner.resolveItems(for: candidate, from: sourceItems))
            #expect(Set(resolved.map(\.id)) == Set(candidate.garmentIDs))
            #expect(resolved.allSatisfy { item in item.owned })
            #expect(resolved.allSatisfy { $0.status == .clean })
            let evaluation = try #require(result.evaluations.first { $0.candidateID == candidate.id })
            #expect(!evaluation.hasHardViolation)
            #expect(!evaluation.findings.contains { $0.severity == .hard })
            #expect(!evaluation.dimensionScores.isEmpty)
            #expect(evaluation.anchorEvidence?.isEmpty == false)
            #expect(evaluation.styleBookEvidence?.isEmpty == false)
            #expect(evaluation.styleProfileEvidence?.isEmpty == false)
            #expect(result.recommendationReasons?[candidate.id]?.isEmpty == false)
            #expect(!candidate.explanation.isEmpty)
            #expect(projected.contains { $0.id == candidate.garmentIDs.first })
        }
    }

    @Test func endToEndResultsRespondToDifferentScenesAndPersonalProfiles() async throws {
        let items = endToEndWardrobeItems().filter(\.owned)
        let longTorsoProfile = Profile(
            height: 170, legLengthCm: 96, shoulder: 42, hips: 96,
            measured: ["shoulder", "hips"]
        )
        let shortTorsoProfile = Profile(
            height: 170, legLengthCm: 110, shoulder: 42, hips: 96,
            measured: ["shoulder", "hips"]
        )
        let rainyBusiness = try await runEndToEnd(
            items: items, profile: longTorsoProfile,
            scene: endToEndScene(isRainy: true, category: .businessMeeting),
            requestID: "e2e-rainy-business"
        ).0
        let warmCasual = try await runEndToEnd(
            items: items, profile: longTorsoProfile,
            scene: endToEndScene(isRainy: false, category: .everyday),
            requestID: "e2e-warm-casual"
        ).0
        let otherProfile = try await runEndToEnd(
            items: items, profile: shortTorsoProfile,
            scene: endToEndScene(isRainy: true, category: .businessMeeting),
            requestID: "e2e-other-profile"
        ).0

        #expect(!rainyBusiness.candidates.isEmpty && !warmCasual.candidates.isEmpty && !otherProfile.candidates.isEmpty)
        #expect(rainyBusiness.candidates.map(\.id) != warmCasual.candidates.map(\.id))
        #expect(rainyBusiness.candidates.map(\.id) != otherProfile.candidates.map(\.id))
        #expect(rainyBusiness.evaluations.contains { evaluation in
            evaluation.dimensionScores.contains { $0.dimension == .occasionFit && $0.confidence > 0.5 }
        })
        #expect(otherProfile.evaluations.contains { evaluation in
            evaluation.dimensionScores.contains { $0.dimension == .proportion && $0.confidence > 0.5 }
        })
    }

    @Test func endToEndSceneAndProfileCandidateOrderIsReproducible() async throws {
        let items = endToEndWardrobeItems().filter(\.owned)
        let profile = Profile(
            height: 170, legLengthCm: 96, shoulder: 42, hips: 96,
            measured: ["shoulder", "hips"]
        )
        let scene = endToEndScene(isRainy: true, category: .businessMeeting)
        let first = try await runEndToEnd(
            items: items, profile: profile, scene: scene,
            requestID: "e2e-regression-repeatable"
        ).0
        let second = try await runEndToEnd(
            items: items, profile: profile, scene: scene,
            requestID: "e2e-regression-repeatable"
        ).0

        #expect(first.candidates.map(\.id) == second.candidates.map(\.id))
        #expect(first.candidates.map(\.signature) == second.candidates.map(\.signature))
        #expect(first.evaluations.map(\.candidateID) == second.evaluations.map(\.candidateID))
        #expect(first.rankingAudit?.orderedCandidateIDs == second.rankingAudit?.orderedCandidateIDs)
        #expect(first.candidates.count <= 5)
        #expect(second.candidates.count <= 5)
    }

    @Test func endToEndWardrobeScaleAndMissingCategoryRemainGroundedAndNeutral() async throws {
        let completeItems = endToEndWardrobeItems().filter(\.owned)
        let smallWardrobe = Array(completeItems.prefix(3))
        let mediumWardrobe = Array(completeItems.prefix(6))
        let largeWardrobe = completeItems
        let profile = Profile()
        let scene = endToEndScene(isRainy: false, category: .everyday)

        for (index, items) in [smallWardrobe, mediumWardrobe, largeWardrobe].enumerated() {
            let (result, sourceItems, _) = try await runEndToEnd(
                items: items, profile: profile, scene: scene,
                requestID: "e2e-wardrobe-size-\(index)"
            )
            #expect(result.candidates.count <= 5)
            for candidate in result.candidates {
                let resolved = try #require(LegacyStylingShadowRunner.resolveItems(for: candidate, from: sourceItems))
                #expect(Set(resolved.map(\.id)) == Set(candidate.garmentIDs))
            }
        }

        let missingShoes = completeItems.filter { $0.slot != .shoes }
        let (partialResult, partialSource, _) = try await runEndToEnd(
            items: missingShoes, profile: profile, scene: scene,
            requestID: "e2e-missing-shoes"
        )
        #expect(!partialResult.candidates.isEmpty)
        #expect(partialResult.candidates.allSatisfy { candidate in
            candidate.garmentIDs.allSatisfy { id in partialSource.contains { $0.id == id && $0.owned } }
        })
        #expect(partialResult.candidates.contains { $0.completeness == .partial && $0.missingRoles?.contains(.shoes) == true })

        let unknownFacts = [
            StylingGarment(id: "neutral-unknown-top", name: "属性未知上衣", role: .top, colorHex: nil, colorFamily: nil, fabric: nil, materialFeel: nil),
            StylingGarment(id: "neutral-unknown-bottom", name: "属性未知下装", role: .bottom, colorHex: nil, colorFamily: nil, fabric: nil, materialFeel: nil)
        ]
        let neutral = try await StylingEngine().recommend(
            garments: unknownFacts,
            preferences: StylingPreferenceProfile(),
            request: StylingRequest(requestID: "e2e-no-evidence-neutral")
        )
        #expect(!neutral.candidates.isEmpty)
        #expect(neutral.candidates.allSatisfy { $0.garmentIDs.allSatisfy { id in unknownFacts.contains { $0.id == id } } })
        #expect(neutral.evaluations.allSatisfy { evaluation in
            evaluation.dimensionScores.filter { [.visualHarmony, .materialHarmony].contains($0.dimension) }
                .allSatisfy { $0.confidence < 0.7 }
        })
    }
}


extension StylingIntegrationTests {
    @Test func optionalKnowledgeEvidenceDoesNotChangeEligibilityOrWeightedScore() {
        let before = StylingEvaluation(candidateID: "knowledge-neutral", findings: [],
            dimensionScores: [StylingDimensionScore(dimension: .visualHarmony, score: 77, confidence: 0.8)],
            weightedScore: 73, confidence: 0.8, revisionSuggestions: [])
        var after = before
        let reference = KnowledgeEvidenceReference(knowledgeID: "tip-1", library: .technique,
            dataVersion: "v1", relatedGarmentIDs: ["top"])
        after.knowledgeEvidence = [StylingKnowledgeMatchEvidence(id: "tip-1", reference: reference,
            dimension: .visualHarmony, confidence: 0.7, observedFacts: ["top:role=top"], explanation: "适用关系")]
        #expect(after.weightedScore == before.weightedScore)
        #expect(after.isEligible == before.isEligible)
        #expect(after.dimensionScores == before.dimensionScores)
    }
}


private struct R39FixedCandidateGenerator: StylingCandidateGenerating {
    let candidate: StylingCandidate

    func generate(
        garments: [StylingGarment],
        preferences: StylingPreferenceProfile,
        body: BodyProportionProfile?,
        request: StylingRequest,
        principles: [StylePrinciple]
    ) async throws -> [StylingCandidate] {
        [candidate]
    }
}

private struct R39FixedEvaluator: StylingCandidateEvaluating {
    let weightedScore: Double

    func evaluate(
        _ candidate: StylingCandidate,
        garments: [StylingGarment],
        preferences: StylingPreferenceProfile,
        body: BodyProportionProfile?,
        request: StylingRequest
    ) async throws -> StylingEvaluation {
        StylingEvaluation(
            candidateID: candidate.id,
            findings: [],
            dimensionScores: [
                StylingDimensionScore(dimension: .visualHarmony, score: 81, confidence: 0.8)
            ],
            weightedScore: weightedScore,
            confidence: 0.8,
            revisionSuggestions: []
        )
    }
}

extension StylingIntegrationTests {
    @Test func blankLockedGarmentIDIsNotPromotedToPreferredGarment() {
        for blankID in [" ", "\t", "\n", " \t\n"] {
            let fixture = FiveInput(
                items: [], occasion: .casual, intent: .relaxed, city: .unknown,
                ctx: SixContext(occasion: .casual, intent: .relaxed, height: nil, bust: nil, waist: nil, hips: nil, coldest: nil),
                anchors: [], dateKey: "2026-12-26", lockedItemId: blankID
            )
            let request = LegacyStylingInputAdapter.request(from: fixture)
            #expect(request.preferredGarmentIDs.isEmpty)
        }

        let originalID = " shirt "
        let fixture = FiveInput(
            items: [], occasion: .casual, intent: .relaxed, city: .unknown,
            ctx: SixContext(occasion: .casual, intent: .relaxed, height: nil, bust: nil, waist: nil, hips: nil, coldest: nil),
            anchors: [], dateKey: "2026-12-26", lockedItemId: originalID
        )
        #expect(LegacyStylingInputAdapter.request(from: fixture).preferredGarmentIDs == [originalID])
    }

    @Test func zeroWeightConfigurationPreservesEvaluatorWeightedScore() async throws {
        let candidate = StylingCandidate(
            id: "r39-zero-weight-look",
            garmentIDs: ["r39-zero-top", "r39-zero-bottom"],
            styleDirection: "日常"
        )
        let engine = StylingEngine(
            generator: R39FixedCandidateGenerator(candidate: candidate),
            evaluator: R39FixedEvaluator(weightedScore: 73),
            weights: StylingWeights(values: [:])
        )
        let result = try await engine.recommend(
            garments: [
                StylingGarment(id: "r39-zero-top", name: "上衣", role: .top),
                StylingGarment(id: "r39-zero-bottom", name: "下装", role: .bottom)
            ],
            preferences: StylingPreferenceProfile(),
            request: StylingRequest(requestedLookCount: 1)
        )

        #expect(result.candidates.map(\.id) == [candidate.id])
        #expect(result.evaluations.count == 1)
        #expect(result.evaluations.first?.weightedScore == 73)
    }

    @Test func engineReportsWhenEveryGeneratedCandidateFailsHardConstraints() async throws {
        let candidate = StylingCandidate(
            id: "r39-hard-rejected-look",
            garmentIDs: ["r39-unavailable-top", "r39-hard-bottom"],
            styleDirection: "日常"
        )
        let engine = StylingEngine(
            generator: R39FixedCandidateGenerator(candidate: candidate),
            evaluator: R39FixedEvaluator(weightedScore: 73)
        )
        let result = try await engine.recommend(
            garments: [
                StylingGarment(id: "r39-unavailable-top", name: "不可用上衣", role: .top, availability: .unavailable),
                StylingGarment(id: "r39-hard-bottom", name: "下装", role: .bottom)
            ],
            preferences: StylingPreferenceProfile(),
            request: StylingRequest(requestedLookCount: 1)
        )

        #expect(result.candidates.isEmpty)
        #expect(result.evaluations.isEmpty)
        #expect(result.diagnostics.contains("候选均未通过硬性约束，未输出不安全或不可用的搭配。"))
        #expect(result.recommendationReasons?.isEmpty == true)
        #expect(!result.usedFallback)
    }
}


extension StylingIntegrationTests {
    @Test func mutatedWeightsCannotProduceNonFiniteWeightedScoresOrRanking() async throws {
        let garments = [
            StylingGarment(id: "weight-top-a", name: "上衣A", role: .top, colorFamily: "白"),
            StylingGarment(id: "weight-top-b", name: "上衣B", role: .top, colorFamily: "蓝"),
            StylingGarment(id: "weight-bottom-a", name: "下装A", role: .bottom, colorFamily: "黑"),
            StylingGarment(id: "weight-bottom-b", name: "下装B", role: .bottom, colorFamily: "灰")
        ]
        var weights = StylingWeights()
        weights.values[.personalStyle] = .infinity
        weights.values[.visualHarmony] = .nan
        weights.values[.proportion] = -.infinity
        weights.values[.materialHarmony] = Double.greatestFiniteMagnitude
        weights.values[.lifestyleFit] = Double.greatestFiniteMagnitude
        let result = try await StylingEngine(weights: weights).recommend(
            garments: garments, preferences: StylingPreferenceProfile(),
            request: StylingRequest(requestedLookCount: 3)
        )
        #expect(result.evaluations.allSatisfy { $0.weightedScore.isFinite })
        #expect(result.evaluations.allSatisfy {
            $0.dimensionScores.allSatisfy { $0.score.isFinite && $0.confidence.isFinite }
        })
        #expect(result.candidates.map(\.id).count == Set(result.candidates.map(\.id)).count)
    }
}

extension StylingIntegrationTests {
    @Test func candidateSignaturesDoNotCollideWhenGarmentIDsContainSeparators() {
        let a = StylingCandidate(id: "sig-a", garmentIDs: ["a|b", "c"], styleDirection: "日常")
        let b = StylingCandidate(id: "sig-b", garmentIDs: ["a", "b|c"], styleDirection: "日常")
        let reordered = StylingCandidate(id: "sig-c", garmentIDs: ["c", "a|b"], styleDirection: "日常")
        #expect(a.signature != b.signature)
        #expect(a.signature == reordered.signature)
        #expect(StylingCandidate.signature(forGarmentIDs: ["uuid-bottom", "uuid-top"]) == "uuid-bottom|uuid-top")
        var input = FiveInput(items: [], occasion: .casual, intent: .relaxed, city: .unknown, ctx: SixContext(occasion: .casual, intent: .relaxed, height: nil, bust: nil, waist: nil, hips: nil, coldest: nil), anchors: [], dateKey: "2026-12-26", excluding: Set([["a", "b|c"]]))
        input.recentOutfits = Set([["a|b", "c"]])
        let request = LegacyStylingInputAdapter.request(from: input)
        #expect(request.recentOutfitSignatures == [a.signature])
        #expect(request.excludedOutfitSignatures == [b.signature])
    }
    @Test func candidateGeneratorReturnsNoCandidatesForNonPositiveMaximumBudget() async throws {
        let gs = [StylingGarment(id: "budget-top", name: "上衣", role: .top), StylingGarment(id: "budget-bottom", name: "下装", role: .bottom), StylingGarment(id: "budget-shoes", name: "鞋", role: .shoes)]
        for budget in [0, -1] { let result = try await StylingCandidateGenerator(maximumCandidates: budget).generate(garments: gs, preferences: StylingPreferenceProfile(), body: nil, request: StylingRequest(), principles: []); #expect(result.isEmpty) }
        let positive = try await StylingCandidateGenerator(maximumCandidates: 1).generate(garments: gs, preferences: StylingPreferenceProfile(), body: nil, request: StylingRequest(), principles: [])
        #expect(!positive.isEmpty)
    }
    @Test func generatedCandidatesNeverContainDuplicateGarmentIDs() async throws {
        let top = StylingGarment(id: "duplicate-top", name: "首条上衣", role: .top, colorFamily: "白")
        let bottom = StylingGarment(id: "duplicate-bottom", name: "下装", role: .bottom)
        let shoes = StylingGarment(id: "duplicate-shoes", name: "鞋", role: .shoes)
        for gs in [[top, bottom, shoes], [top, StylingGarment(id: top.id, name: "冲突重复记录", role: .bottom, colorFamily: "红"), bottom, shoes]] {
            let result = try await StylingCandidateGenerator().generate(garments: gs, preferences: StylingPreferenceProfile(), body: nil, request: StylingRequest(requestedLookCount: 3), principles: [])
            #expect(!result.isEmpty)
            #expect(result.allSatisfy { $0.garmentIDs.count == Set($0.garmentIDs).count })
            #expect(result.allSatisfy { $0.garmentIDs.filter { $0 == top.id }.count <= 1 })
        }
    }
    @Test func mutatedEvaluationScoresCannotProduceNonFiniteRankingOrOrder() async throws {
        let cs = [StylingCandidate(id: "score-a", garmentIDs: ["ta", "ba"], styleDirection: "A"), StylingCandidate(id: "score-b", garmentIDs: ["tb", "bb"], styleDirection: "B"), StylingCandidate(id: "score-c", garmentIDs: ["tc", "bc"], styleDirection: "C")]
        let bad: [Double] = [.nan, .infinity, -.infinity]
        let es = cs.enumerated().map { i, c in var e = StylingEvaluation(candidateID: c.id, findings: [], dimensionScores: [StylingDimensionScore(dimension: .visualHarmony, score: 80)], weightedScore: bad[i], confidence: 0.8, revisionSuggestions: []); e.dimensionScores[0].score = bad[i]; return e }
        let ranker = StylingCandidateRanker(), req = StylingRequest(requestedLookCount: 3)
        let forward = ranker.rank(cs, evaluations: es, request: req, weights: StylingWeights())
        let reverse = ranker.rank(Array(cs.reversed()), evaluations: Array(es.reversed()), request: req, weights: StylingWeights())
        #expect(forward.map(\.id) == reverse.map(\.id))
        for invalid in bad {
            let fixed = StylingCandidate(id: "zero-weight-invalid", garmentIDs: ["zero-top", "zero-bottom"], styleDirection: "日常")
            let engine = StylingEngine(generator: R39FixedCandidateGenerator(candidate: fixed), evaluator: R39FixedEvaluator(weightedScore: invalid), weights: StylingWeights(values: [:]))
            let result = try await engine.recommend(garments: [StylingGarment(id: "zero-top", name: "上衣", role: .top), StylingGarment(id: "zero-bottom", name: "下装", role: .bottom)], preferences: StylingPreferenceProfile(), request: StylingRequest(requestedLookCount: 1))
            #expect(result.evaluations.first?.weightedScore == 50)
            #expect(result.evaluations.first?.weightedScore.isFinite == true)
        }
    }
}
