import Foundation
import Testing
import UIKit
@testable import Sofu

private actor ControlledAsyncResult<Value: Sendable> {
    private struct StartTimeout: Error, CustomStringConvertible {
        let valueType: String
        var description: String { "AI test analyzer for \(valueType) did not start within 20 seconds" }
    }

    private var continuation: CheckedContinuation<Value, Error>?
    private var started = false

    func wait() async throws -> Value {
        try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { continuation in
                guard !Task.isCancelled else {
                    continuation.resume(throwing: CancellationError())
                    return
                }
                self.continuation = continuation
                started = true
            }
        } onCancel: {
            Task { await self.cancelPendingWait() }
        }
    }

    func waitUntilStarted(
        timeout: Duration = .seconds(20),
        cancelling task: Task<Void, Never>
    ) async throws {
        let clock = ContinuousClock()
        let deadline = clock.now.advanced(by: timeout)
        do {
            while !started {
                try Task.checkCancellation()
                guard clock.now < deadline else {
                    throw StartTimeout(valueType: String(reflecting: Value.self))
                }
                try await Task.sleep(for: .milliseconds(25))
            }
        } catch {
            task.cancel()
            await task.value
            throw error
        }
    }

    func resume(_ value: Value) {
        guard let continuation else { return }
        self.continuation = nil
        continuation.resume(returning: value)
    }

    private func cancelPendingWait() {
        guard let continuation else { return }
        self.continuation = nil
        continuation.resume(throwing: CancellationError())
    }
}

struct StylingCoreTests {
    @MainActor private func testPhoto() -> UIImage {
        UIGraphicsImageRenderer(size: CGSize(width: 8, height: 8)).image { context in
            UIColor.white.setFill()
            context.cgContext.fill(CGRect(x: 0, y: 0, width: 8, height: 8))
        }
    }

    private func garment(
        _ id: String,
        role: StylingGarmentRole = .top,
        fit: GarmentFitObservation = .unknown,
        availability: GarmentAvailability = .available,
        owned: Bool = true,
        minTemp: Int? = nil,
        maxTemp: Int? = nil
    ) -> StylingGarment {
        StylingGarment(
            id: id,
            name: id,
            role: role,
            fitObservation: fit,
            minimumComfortTemperature: minTemp,
            maximumComfortTemperature: maxTemp,
            availability: availability,
            isOwned: owned
        )
    }

    private func legacyWardrobeItem(
        _ id: String,
        slot: Slot = .top,
        owned: Bool = true
    ) -> Item {
        Item(
            id: id, name: id, slot: slot, color: "#8B7355", colorName: "棕色",
            tone: .warm, isAccent: false, style: [], tags: [], formality: 3,
            minTemp: 5, maxTemp: 25, owned: owned, img: "symbol:tshirt"
        )
    }

    private func request(
        excluded: Set<String> = [],
        commute: CommuteMode = .unknown,
        feelsLike: Double? = nil
    ) -> StylingRequest {
        StylingRequest(
            lifestyle: StylingLifestyleContext(
                occasion: "日常",
                commuteMode: commute,
                weather: StylingWeather(feelsLikeCelsius: feelsLike)
            ),
            excludedGarmentIDs: excluded
        )
    }

    @Test func anchorColorSilhouetteAndMaterialRelationshipsAffectEvaluation() async throws {
        let principle = StylePrinciple(id: "anchor-test", family: "松弛周末", visualPrinciples: [],
            silhouetteRelationships: ["silhouette:上松下紧"], colorRelationships: ["colorStrategy:analogous"],
            materialRelationships: ["materialTendency:structured"], everydayTranslation: "测试", expression: .understated)
        let garments = [
            StylingGarment(id: "top", name: "宽松棕色衬衫", role: .top, colorHex: "#D2691E", colorFamily: "棕", fit: "loose", fabric: "棉", structure: "crisp"),
            StylingGarment(id: "bottom", name: "修身驼色长裤", role: .bottom, colorHex: "#8B4513", colorFamily: "驼", silhouette: "straight", fit: "slim", fabric: "羊毛", waistRise: "high", structure: "crisp"),
            StylingGarment(id: "shoes", name: "深棕鞋", role: .shoes, colorHex: "#654321", colorFamily: "深棕", fabric: "皮革")
        ]
        let candidate = StylingCandidate(garmentIDs: ["top", "bottom", "shoes"], styleDirection: "松弛周末", principleIDs: ["anchor-test"])
        let result = try await StylingRuleEvaluator().evaluate(candidate, garments: garments, preferences: StylingPreferenceProfile(), body: nil, request: StylingRequest(stylePrinciples: [principle]))
        #expect(result.dimensionScores.first(where: { $0.dimension == StylingScoreDimension.visualHarmony })?.explanation.contains("锚点关系参与评价") == true)
        #expect(result.dimensionScores.first(where: { $0.dimension == StylingScoreDimension.materialHarmony })?.explanation.contains("锚点关系参与评价") == true)
        #expect(result.dimensionScores.first(where: { $0.dimension == StylingScoreDimension.proportion })?.explanation.contains("锚点关系参与评价") == true)
    }

    @Test func oversizedGarmentIsAnOpportunityNotAnAutomaticRejection() {
        let shirt = garment("shirt", fit: .tooLarge)
        let candidate = StylingCandidate(garmentIDs: ["shirt"], styleDirection: "日常宽松")
        let findings = StylingHardConstraintChecker.inspect(
            candidate,
            garments: [shirt],
            preferences: StylingPreferenceProfile(),
            request: request()
        )

        #expect(!findings.contains { $0.severity == .hard })
        #expect(findings.contains { $0.code == "reinterpret_oversized_fit" && $0.severity == .advisory })
    }

    @Test func explicitUserExclusionIsHardConstraint() {
        let candidate = StylingCandidate(garmentIDs: ["shirt"], styleDirection: "日常")
        let findings = StylingHardConstraintChecker.inspect(
            candidate,
            garments: [garment("shirt")],
            preferences: StylingPreferenceProfile(),
            request: request(excluded: ["shirt"])
        )

        #expect(findings.contains { $0.code == "explicitly_excluded" && $0.severity == .hard })
    }

    @Test func unavailableGarmentIsRejected() {
        let candidate = StylingCandidate(garmentIDs: ["shirt"], styleDirection: "日常")
        let findings = StylingHardConstraintChecker.inspect(
            candidate,
            garments: [garment("shirt", availability: .washing)],
            preferences: StylingPreferenceProfile(),
            request: request()
        )

        #expect(findings.contains { $0.code == "garment_unavailable" && $0.severity == .hard })
    }

    @Test func weatherMismatchIsSoftAndCanBeSolvedByAnotherLayer() {
        let candidate = StylingCandidate(garmentIDs: ["shirt"], styleDirection: "日常")
        let findings = StylingHardConstraintChecker.inspect(
            candidate,
            garments: [garment("shirt", minTemp: 15, maxTemp: 25)],
            preferences: StylingPreferenceProfile(),
            request: request(feelsLike: 8)
        )

        #expect(findings.contains { $0.code == "below_comfort_temperature" && $0.severity == .soft })
        #expect(!findings.contains { $0.severity == .hard })
    }

    @Test func missingGarmentReferenceIsRejected() {
        let candidate = StylingCandidate(garmentIDs: ["missing"], styleDirection: "日常")
        let findings = StylingHardConstraintChecker.inspect(
            candidate,
            garments: [],
            preferences: StylingPreferenceProfile(),
            request: request()
        )

        #expect(findings.contains { $0.code == "unknown_garment" && $0.severity == .hard })
    }
    @Test func generatorCreatesMoreThanOneStyleReadingForSameGarments() async throws {
        let shirt = StylingGarment(id: "shirt", name: "宽松白衬衫", role: .top, styleCues: ["Cityboy"], fitObservation: .tooLarge)
        let trousers = StylingGarment(id: "trousers", name: "深色直筒裤", role: .bottom, styleCues: ["Cleanfit"])
        let shoes = StylingGarment(id: "shoes", name: "简洁运动鞋", role: .shoes)
        let preferences = StylingPreferenceProfile(preferredStyleFamilies: ["Cityboy", "Cleanfit"])
        let candidates = try await StylingCandidateGenerator(maximumCandidates: 80).generate(
            garments: [shirt, trousers, shoes],
            preferences: preferences,
            body: nil,
            request: request(),
            principles: []
        )

        #expect(candidates.contains { $0.styleDirection == "Cityboy" })
        #expect(candidates.contains { $0.styleDirection == "Cleanfit" })
        #expect(candidates.contains { $0.transformations.contains { $0.id == "reinterpret-oversized-shirt" } })
    }

    @Test func personalTasteScorePrefersTheUsersExistingItemTasteCoordinates() async throws {
        let likedTaste = ItemTaste(silhouette: 0.8, formality: 0, ornament: 0, energy: 0, color: "earth", texture: "natural", culture: "", era: "")
        let dislikedTaste = ItemTaste(silhouette: -0.8, formality: 0, ornament: 0, energy: 0, color: "bright", texture: "tech", culture: "", era: "")
        let preferences = StylingPreferenceProfile(tasteScalars: ["silhouette": 0.8], tasteCategories: [:], tasteSignals: 10)
        let evaluator = StylingRuleEvaluator()
        let liked = try await evaluator.evaluate(StylingCandidate(garmentIDs: ["liked"], styleDirection: "日常"),
            garments: [StylingGarment(id: "liked", name: "用户常选的宽松上衣", role: .top, taste: likedTaste)],
            preferences: preferences, body: nil, request: StylingRequest())
        let disliked = try await evaluator.evaluate(StylingCandidate(garmentIDs: ["disliked"], styleDirection: "日常"),
            garments: [StylingGarment(id: "disliked", name: "用户少选的修身上衣", role: .top, taste: dislikedTaste)],
            preferences: preferences, body: nil, request: StylingRequest())
        let likedScore = liked.dimensionScores.first(where: { $0.dimension == StylingScoreDimension.personalStyle })?.score ?? 0
        let dislikedScore = disliked.dimensionScores.first(where: { $0.dimension == StylingScoreDimension.personalStyle })?.score ?? 0
        #expect(likedScore > dislikedScore)
    }

    @Test func evaluationReasonNamesSpecificGarmentsAndTheirRelationships() async throws {
        let garments = [
            StylingGarment(id: "top", name: "短款棉质白衬衫", role: .top, colorHex: "#FFFFFF", colorFamily: "白", silhouette: "straight", fit: "slim", length: "short", fabric: "棉"),
            StylingGarment(id: "bottom", name: "高腰羊毛直筒裤", role: .bottom, colorHex: "#333333", colorFamily: "深灰", silhouette: "straight", fit: "regular", fabric: "羊毛", waistRise: "high"),
            StylingGarment(id: "outer", name: "深灰羊毛大衣", role: .outerwear, colorHex: "#555555", colorFamily: "灰", fabric: "羊毛")
        ]
        let candidate = StylingCandidate(garmentIDs: ["top", "bottom", "outer"], styleDirection: "干练日常")
        let result = try await StylingRuleEvaluator().evaluate(candidate, garments: garments, preferences: StylingPreferenceProfile(), body: nil, request: StylingRequest())
        #expect(result.reason?.contains("短款棉质白衬衫") == true)
        #expect(result.reason?.contains("高腰羊毛直筒裤") == true)
        #expect(result.reason?.contains("高腰线") == true)
        #expect(result.reason?.contains("深灰羊毛大衣") == true)
    }

    @Test func measuredLegRatioChangesProportionScoreAndNamesTheGarments() async throws {
        let body = BodyProportionProfile(torsoToLegs: 0.74, confidence: 0.85)
        let balanced = [
            StylingGarment(id: "short-top", name: "短款白上衣", role: .top, fit: "slim", length: "short"),
            StylingGarment(id: "high-bottom", name: "高腰直筒裤", role: .bottom, silhouette: "straight", waistRise: "high")
        ]
        let unbalanced = [
            StylingGarment(id: "long-top", name: "長款上衣", role: .top, fit: "regular", length: "long"),
            StylingGarment(id: "low-bottom", name: "低腰长裤", role: .bottom, silhouette: "straight", waistRise: "low")
        ]
        let evaluator = StylingRuleEvaluator()
        let good = try await evaluator.evaluate(StylingCandidate(garmentIDs: ["short-top", "high-bottom"], styleDirection: "日常"),
            garments: balanced, preferences: StylingPreferenceProfile(), body: body, request: StylingRequest())
        let weak = try await evaluator.evaluate(StylingCandidate(garmentIDs: ["long-top", "low-bottom"], styleDirection: "日常"),
            garments: unbalanced, preferences: StylingPreferenceProfile(), body: body, request: StylingRequest())
        let goodScore = good.dimensionScores.first(where: { $0.dimension == StylingScoreDimension.proportion })?.score ?? 0
        let weakScore = weak.dimensionScores.first(where: { $0.dimension == StylingScoreDimension.proportion })?.score ?? 0
        #expect(goodScore > weakScore)
        #expect(good.dimensionScores.first(where: { $0.dimension == StylingScoreDimension.proportion })?.explanation.contains("高腰直筒裤") == true)
    }

    @Test func evaluatorKeepsWeatherAndFitIssuesAsSoftFeedback() async throws {
        let shirt = StylingGarment(
            id: "shirt", name: "宽松白衬衫", role: .top,
            fitObservation: .tooLarge,
            minimumComfortTemperature: 15,
            maximumComfortTemperature: 28
        )
        let candidate = StylingCandidate(
            garmentIDs: ["shirt"],
            styleDirection: "自然日常",
            transformations: [StylingTransformation(
                id: "reinterpret-oversized-shirt",
                targetGarmentIDs: ["shirt"],
                action: "保留宽松轮廓",
                intendedVisualEffect: "自然宽松"
            )]
        )
        let evaluation = try await StylingRuleEvaluator().evaluate(
            candidate,
            garments: [shirt],
            preferences: StylingPreferenceProfile(),
            body: nil,
            request: request(feelsLike: 10)
        )

        #expect(evaluation.isEligible)
        #expect(evaluation.findings.contains { $0.code == "below_comfort_temperature" && $0.severity == .soft })
        #expect(evaluation.dimensionScores.contains { $0.dimension == .simplicity })
    }

    @Test func rankerAvoidsReturningNearIdenticalOutfits() {
        let a = StylingCandidate(id: "a", garmentIDs: ["top", "bottom", "shoes"], styleDirection: "Cityboy")
        let b = StylingCandidate(id: "b", garmentIDs: ["top", "bottom", "shoes", "bag"], styleDirection: "Cityboy")
        let c = StylingCandidate(id: "c", garmentIDs: ["top2", "bottom2", "shoes2"], styleDirection: "Cleanfit")
        let evaluations = [a, b, c].map {
            StylingEvaluation(candidateID: $0.id, findings: [], dimensionScores: [], weightedScore: 80, confidence: 0.8, revisionSuggestions: [])
        }
        let ranked = StylingCandidateRanker().rank(
            [a, b, c],
            evaluations: evaluations,
            request: StylingRequest(requestedLookCount: 2),
            weights: StylingWeights()
        )

        #expect(ranked.count == 2)
        #expect(Set(ranked.map(\.id)).count == 2)
        #expect(ranked.contains { $0.id == "c" })
    }

    @Test func engineReturnsOnlyCandidatesThatPassHardConstraints() async throws {
        let garments = [
            StylingGarment(id: "top", name: "白衬衫", role: .top),
            StylingGarment(id: "bottom", name: "黑裤子", role: .bottom),
            StylingGarment(id: "shoes", name: "运动鞋", role: .shoes),
            StylingGarment(id: "dirty-top", name: "待洗上衣", role: .top, availability: .dirty)
        ]
        let result = try await StylingEngine().recommend(
            garments: garments,
            preferences: StylingPreferenceProfile(),
            request: StylingRequest(requestedLookCount: 2)
        )

        #expect(!result.candidates.isEmpty)
        #expect(result.candidates.allSatisfy { !$0.garmentIDs.contains("dirty-top") })
        #expect(result.candidates.count == result.evaluations.count)
    }

    @Test func repeatedlyMutedGarmentIsHardConstraint() {
        let garment = StylingGarment(id: "shirt", name: "不想再推荐的上衣", role: .top, isMutedByUser: true)
        let candidate = StylingCandidate(garmentIDs: ["shirt"], styleDirection: "自然日常")
        let findings = StylingHardConstraintChecker.inspect(
            candidate,
            garments: [garment],
            preferences: StylingPreferenceProfile(),
            request: request()
        )

        #expect(findings.contains { $0.code == "muted_by_user" && $0.severity == .hard })
    }

    @Test func legacyAdapterPreservesUnknownCommuteAndWeatherInsteadOfGuessing() {
        let input = FiveInput(
            items: [],
            occasion: .casual,
            intent: .relaxed,
            city: .unknown,
            ctx: SixContext(occasion: .casual, intent: .relaxed, height: nil, bust: nil, waist: nil, hips: nil, coldest: nil),
            anchors: [],
            dateKey: "2026-12-15"
        )
        let request = LegacyStylingInputAdapter.request(from: input)

        #expect(request.lifestyle.commuteMode == .unknown)
        #expect(request.lifestyle.weather.feelsLikeCelsius == nil)
        #expect(request.expression == .understated)
    }

    @Test func legacyAdapterKeepsOversizedAsFitObservationAndDoesNotInventBodyRatios() {
        var profile = Profile()
        profile.bodyPains = ["petite", "legs"]
        let body = LegacyStylingInputAdapter.bodyProfile(from: profile)

        #expect(body == nil)
    }

    @Test func legacyAnchorAdapterTransfersPrinciplesButNotFixedGarmentRecipes() {
        let anchor = InspirationAnchor(
            id: "anchor-test",
            anchorHash: nil,
            gender: nil,
            category: "日系松弛",
            scene: ["日常"],
            bodyType: nil,
            designParams: ["colorStrategy": "lowContrast", "fitType": "上宽松+下直筒,松弛不垮", "palette": "浅灰、浅蓝、白", "materialTendency": "structured"],
            slots: [AnchorSlot(slot: "top", type: "白衬衫", color: "白", fit: "oversize")],
            tips: "保持自然层次"
        )
        let principles = LegacyStylingInputAdapter.principles(from: [anchor])

        #expect(principles.count == 1)
        #expect(principles[0].family == "日系松弛")
        #expect(principles[0].colorRelationships.contains("colorStrategy:lowContrast"))
        #expect(principles[0].silhouetteRelationships.contains("fitType:上宽松+下直筒,松弛不垮"))
        #expect(principles[0].colorRelationships.contains("palette:浅灰、浅蓝、白"))
        #expect(principles[0].materialRelationships.contains("materialTendency:structured"))
        #expect(!principles[0].visualPrinciples.contains("白衬衫"))
    }

    @Test func lockedGarmentMustAppearInEveryGeneratedCandidate() async throws {
        let garments = [
            garment("locked-shirt", role: .top),
            garment("other-shirt", role: .top),
            garment("trousers", role: .bottom),
            garment("shoes", role: .shoes)
        ]
        let lockedRequest = StylingRequest(preferredGarmentIDs: ["locked-shirt"], requestedLookCount: 3)
        let candidates = try await StylingCandidateGenerator(maximumCandidates: 100).generate(
            garments: garments,
            preferences: StylingPreferenceProfile(),
            body: nil,
            request: lockedRequest,
            principles: []
        )

        #expect(!candidates.isEmpty)
        #expect(candidates.allSatisfy { $0.garmentIDs.contains("locked-shirt") })
    }

    @Test func unavailableLockedGarmentDoesNotGetSilentlyReplaced() async throws {
        let garments = [
            garment("locked-shirt", role: .top, availability: .washing),
            garment("other-shirt", role: .top),
            garment("trousers", role: .bottom)
        ]
        let result = try await StylingEngine().recommend(
            garments: garments,
            preferences: StylingPreferenceProfile(),
            request: StylingRequest(preferredGarmentIDs: ["locked-shirt"])
        )

        #expect(result.candidates.isEmpty)
        #expect(result.diagnostics.contains { $0.contains("指定的单品当前不可用") })
    }

    @Test func sameDayRejectedOutfitIsExcludedBeforeRanking() async throws {
        let garments = [
            garment("shirt", role: .top),
            garment("trousers", role: .bottom)
        ]
        let request = StylingRequest(excludedOutfitSignatures: ["shirt|trousers"])
        let result = try await StylingEngine().recommend(
            garments: garments,
            preferences: StylingPreferenceProfile(),
            request: request
        )

        #expect(result.candidates.isEmpty)
    }

    @Test func legacyItemAdapterPreservesDetailedWardrobeAttributesWithoutCreatingANewWardrobeModel() {
        var item = Item(
            id: "detailed-item", name: "短款羊毛针织开衫", slot: .top,
            color: "#C8B69A", colorName: "燕麦", tone: .warm, isAccent: false,
            style: ["复古", "日常"], tags: ["long-sleeve", "knit", "onepiece"], formality: 2,
            minTemp: 8, maxTemp: 22, owned: true, img: "cardigan",
            fit: "regular", fitFeedback: "fit", styleName: "短款开衫",
            fabric: "羊毛", collar: "V领", sleeve: "长袖", thickness: "中厚",
            warmth: 4, kind: "开衫", waistRise: nil, structure: "soft",
            sheen: "matte", knit: "fine", neckline: "v",
            sleeveType: "set", length: "short", materialFeel: "soft"
        )

        item.taste = ItemTaste(silhouette: 0.45, formality: 0.2, ornament: -0.1, energy: 0.3, color: "earth", texture: "natural", culture: "japanese", era: "contemporary")
        let projected = LegacyItemAdapter.project(item)

        #expect(projected.id == item.id)
        #expect(projected.colorTone == "warm")
        #expect(projected.taste == item.taste)
        #expect(projected.garmentKind == "开衫")
        #expect(projected.styleName == "短款开衫")
        #expect(projected.legacyTags == ["long-sleeve", "knit", "onepiece"])
        #expect(projected.collar == "V领")
        #expect(projected.sleeve == "长袖")
        #expect(projected.sleeveType == "set")
        #expect(projected.neckline == "v")
        #expect(projected.thickness == "中厚")
        #expect(projected.structure == "soft")
        #expect(projected.sheen == "matte")
        #expect(projected.knit == "fine")
        #expect(projected.materialFeel == "soft")
        #expect(projected.fitFeedback == "fit")
        #expect(projected.fabric == "羊毛")
        #expect(projected.length == "short")
    }

    @MainActor @Test func singleBatchManualAndWishlistWritesUseTheExistingItemStore() throws {
        let payload = """
        {
          "isClothing": true,
          "name": "宽松白衬衫",
          "slot": "top",
          "colorName": "白色",
          "colorHex": "#FFFFFF",
          "tone": "neutral",
          "isAccent": false,
          "tags": ["white", "shirt"],
          "formality": 2,
          "minTemp": 10,
          "maxTemp": 28,
          "line": "unisex",
          "fit": "loose",
          "taste": {
            "silhouette": 0.4,
            "formality": 0.2,
            "ornament": 0.0,
            "energy": 0.1,
            "color": "neutral",
            "texture": "natural",
            "culture": "contemporary",
            "era": "contemporary"
          },
          "uncertain": [
            { "field": "fabric", "options": ["棉", "羊毛"] }
          ]
        }
        """
        let guess = try JSONDecoder().decode(GarmentGuess.self, from: Data(payload.utf8))
        let singleDraft = AddItemSheet.item(from: guess)
        let batchDrafts = [AddItemSheet.item(from: guess), AddItemSheet.item(from: guess)]
        #expect(singleDraft.source == "拍照识别")
        #expect(singleDraft.unconfirmedAttributes == ["fabric"])
        #expect(batchDrafts.count == 2)
        #expect(batchDrafts.allSatisfy { $0.source == "拍照识别" })

        let store = SofuStore()
        let singleID = store.addItemReturningId(singleDraft, image: nil, original: nil, recognized: true)
        let batchIDs = batchDrafts.map {
            store.addItemReturningId($0, image: nil, original: nil, recognized: true)
        }
        var manualDraft = legacyWardrobeItem("manual-draft")
        let manualID = store.addItemReturningId(manualDraft, image: nil, original: nil, recognized: false)

        let wishDraft = legacyWardrobeItem("draft-wishlist")
        let wishID1 = store.addWish(wishDraft, image: nil, advice: nil)
        let wishID2 = store.addWish(wishDraft, image: nil, advice: nil)

        #expect(!singleID.isEmpty)
        #expect(Set(batchIDs).count == 2)
        #expect(!batchIDs.contains(singleID))
        #expect(!manualID.isEmpty)
        #expect(wishID1 != wishID2)
        #expect(store.itemsById[singleID]?.owned == true)
        #expect(store.itemsById[singleID]?.source == "拍照识别")
        #expect(store.itemsById[manualID]?.owned == true)
        #expect(store.itemsById[manualID]?.source == "手动")
        #expect(store.itemsById[wishID1]?.owned == false)
        #expect(store.itemsById[wishID2]?.owned == false)
        #expect(store.owned.contains { $0.id == singleID })
        #expect(store.owned.contains { $0.id == manualID })
        #expect(!store.owned.contains { $0.id == wishID1 || $0.id == wishID2 })
        #expect(store.wishlist.contains { $0.id == wishID1 })
        #expect(store.wishlist.contains { $0.id == wishID2 })
    }

    @Test func persistedItemStatusFlagsMapToAllFourClothingStates() {
        var item = legacyWardrobeItem("persisted-status")
        item.status = .clean
        #expect(item.status == .clean)
        item.status = .dirty
        #expect(item.inHamper == true && item.laundry != true && item.stowed != true)
        #expect(item.status == .dirty)
        item.status = .washing
        #expect(item.laundry == true && item.inHamper != true && item.stowed != true)
        #expect(item.status == .washing)
        item.status = .stored
        #expect(item.stowed == true && item.laundry != true && item.inHamper != true)
        #expect(item.status == .stored)
        item.status = .clean
        #expect(item.status == .clean)
    }

    @Test func candidateGarmentIDsResolveOnlyToOriginalOwnedItems() {
        let owned = legacyWardrobeItem("owned-original")
        let wishlist = legacyWardrobeItem("wishlist-original", owned: false)
        let valid = StylingCandidate(garmentIDs: ["owned-original"], styleDirection: "日常简约")
        let wishOnly = StylingCandidate(garmentIDs: ["wishlist-original"], styleDirection: "日常简约")
        let missing = StylingCandidate(garmentIDs: ["deleted-item"], styleDirection: "日常简约")
        #expect(LegacyStylingShadowRunner.resolveItems(for: valid, from: [owned, wishlist])?.map(\.id) == ["owned-original"])
        #expect(LegacyStylingShadowRunner.resolveItems(for: wishOnly, from: [owned, wishlist]) == nil)
        #expect(LegacyStylingShadowRunner.resolveItems(for: missing, from: [owned, wishlist]) == nil)
    }

    @Test func generatedCandidatesAllResolveToOriginalOwnedLegacyItems() async throws {
        let items = [
            legacyWardrobeItem("owned-top", slot: .top),
            legacyWardrobeItem("owned-bottom", slot: .bottom),
            legacyWardrobeItem("owned-shoes", slot: .shoes),
            legacyWardrobeItem("wish-top", slot: .top, owned: false)
        ]
        let projected = LegacyItemAdapter.project(items)
        let candidates = try await StylingCandidateGenerator(maximumCandidates: 120).generate(
            garments: projected,
            preferences: StylingPreferenceProfile(),
            body: nil,
            request: StylingRequest(requestedLookCount: 12),
            principles: []
        )
        #expect(!candidates.isEmpty)
        for candidate in candidates {
            let resolved = LegacyStylingShadowRunner.resolveItems(for: candidate, from: items)
            #expect(resolved != nil)
            let resolvedIDs: Set<String>
            if let resolved {
                resolvedIDs = Set(resolved.map(\.id))
            } else {
                resolvedIDs = []
            }
            #expect(resolvedIDs.isSubset(of: Set(items.filter(\.owned).map(\.id))))
            #expect(resolved?.allSatisfy { original in
                items.first(where: { $0.id == original.id }) == original
            } == true)
        }
    }

    @Test func productionLegacyStylistRemainsIndependentOfShadowEngineCandidates() {
        let items = [
            legacyWardrobeItem("legacy-top", slot: .top),
            legacyWardrobeItem("legacy-bottom", slot: .bottom),
            legacyWardrobeItem("legacy-shoes", slot: .shoes)
        ]
        let city = City.unknown
        let legacy = Stylist(items: items, logs: [], city: city, date: DateKey.today)
        let recommendation = legacy.recommend(.commute)
        #expect(!recommendation.itemIds.isEmpty)
        #expect(Set(recommendation.itemIds).isSubset(of: Set(items.filter(\.owned).map(\.id))))
        // StylingCore is invoked only by LegacyStylingShadowRunner; this test exercises
        // the production Stylist output independently and never substitutes shadow candidates.
        let shadowCandidate = StylingCandidate(garmentIDs: ["not-a-legacy-production-id"], styleDirection: "shadow-only")
        #expect(LegacyStylingShadowRunner.resolveItems(for: shadowCandidate, from: items) == nil)
    }

    @Test func candidateGeneratorRejectsUnconfirmedCategory() async throws {
        let unknownTop = StylingGarment(id: "unknown-top", name: "未确认品类", role: .top, isCategoryKnown: false)
        let bottom = StylingGarment(id: "bottom", name: "下装", role: .bottom)
        let candidates = try await StylingCandidateGenerator(maximumCandidates: 50).generate(
            garments: [unknownTop, bottom],
            preferences: StylingPreferenceProfile(),
            body: nil,
            request: StylingRequest(),
            principles: []
        )
        #expect(candidates.isEmpty)
    }

    @Test func unresolvedFitDoesNotLeakThroughFitExtreme() {
        var item = legacyWardrobeItem("unconfirmed-fit")
        item.fit = "loose"
        item.fitExtreme = "oversize"
        item.unconfirmedAttributes = ["fit"]
        let projected = LegacyItemAdapter.project(item)
        #expect(projected.fit == nil)
        #expect(projected.fitExtreme == nil)
        #expect(projected.fitObservation == .unknown)
    }

    @Test func unconfirmedRecognitionFieldsDoNotBecomeStylingFacts() {
        var item = legacyWardrobeItem("uncertain")
        item.color = "#FF0000"
        item.colorName = "红色"
        item.fit = "slim"
        item.fabric = "羊毛"
        item.silhouette = "x"
        item.length = "short"
        item.unconfirmedAttributes = ["colorName", "fit", "fabric", "silhouette", "length", "slot"]
        let projected = LegacyItemAdapter.project(item)
        #expect(!projected.isCategoryKnown)
        #expect(projected.colorHex == nil)
        #expect(projected.colorFamily == nil)
        #expect(projected.colorTone == nil)
        #expect(projected.fit == nil)
        #expect(projected.fabric == nil)
        #expect(projected.silhouette == nil)
        #expect(projected.length == nil)
        #expect(projected.fieldConfidence["fabric"] == 0)
        #expect(projected.fieldConfidence["slot"] == 0)
    }

    @Test func legacyWardrobeSnapshotSeparatesOwnedWishlistAndUnavailableItems() {
        var clean = legacyWardrobeItem("clean")
        var wish = legacyWardrobeItem("wish", owned: false)
        var dirty = legacyWardrobeItem("dirty")
        var washing = legacyWardrobeItem("washing")
        var stored = legacyWardrobeItem("stored")
        var muted = legacyWardrobeItem("muted")
        dirty.status = .dirty
        washing.status = .washing
        stored.status = .stored
        muted.userDisliked = true

        let snapshot = LegacyItemAdapter.snapshot([clean, wish, dirty, washing, stored, muted])
        #expect(snapshot.totalCount == 6)
        #expect(snapshot.ownedCount == 5)
        #expect(snapshot.wishlistCount == 1)
        #expect(snapshot.unavailableOwnedCount == 3)
        #expect(snapshot.mutedOwnedCount == 1)
        #expect(snapshot.candidatePool.map(\.id) == ["clean"])
    }

    @Test func legacyItemAdapterPreservesUnknownAndRoleSpecificLengthAndFitSemantics() {
        var trouser = legacyWardrobeItem("trouser", slot: .bottom)
        trouser.legLength = nil
        trouser.length = "full"
        trouser.fit = nil
        trouser.fitExtreme = "oversize"
        trouser.material = " "
        trouser.fabric = "羊毛"
        let projected = LegacyItemAdapter.project(trouser)
        #expect(projected.length == "full")
        #expect(projected.fit == nil)
        #expect(projected.fitExtreme == "oversize")
        #expect(projected.fabric == "羊毛")
    }

    @Test func legacyItemAdapterMapsRealWardrobeCategoryColorMaterialSilhouetteAndLength() {
        var item = legacyWardrobeItem("real-trouser", slot: .bottom)
        item.color = "#3A4658"
        item.color2 = "#B9A27B"
        item.colorName = "藏青"
        item.tone = .cool
        item.material = "羊毛"
        item.fabric = "斜纹"
        item.materialFeel = "drape"
        item.silhouette = "wide"
        item.fit = "loose"
        item.legLength = "full"
        item.length = "regular"
        item.seasons = "秋冬/春"
        item.occasions = "通勤、约会"
        let projected = LegacyItemAdapter.project(item)
        #expect(projected.role == .bottom)
        #expect(projected.colorHex == "#3A4658")
        #expect(projected.secondaryColorHex == "#B9A27B")
        #expect(projected.colorFamily == "藏青")
        #expect(projected.colorTone == "cool")
        #expect(projected.fabric == "羊毛")
        #expect(projected.materialFeel == "drape")
        #expect(projected.silhouette == "wide")
        #expect(projected.fit == "loose")
        #expect(projected.length == "full")
        #expect(projected.seasonTags == ["秋冬", "春"])
        #expect(projected.occasionTags == ["通勤", "约会"])

        var dress = legacyWardrobeItem("real-dress", slot: .top)
        dress.tags = ["onepiece"]
        #expect(LegacyItemAdapter.project(dress).role == .onePiece)
    }

    @Test func legacyItemAdapterMapsClothingStatusToAvailability() {
        var item = Item(id: "status-item", name: "状态测试上衣", slot: .top, color: "#FFFFFF", colorName: "白", tone: .neutral, isAccent: false, style: [], tags: [], formality: 2, minTemp: 0, maxTemp: 0, owned: true, img: "status")
        item.status = .dirty
        #expect(LegacyItemAdapter.project(item).availability == .dirty)
        item.status = .washing
        #expect(LegacyItemAdapter.project(item).availability == .washing)
        item.status = .stored
        #expect(LegacyItemAdapter.project(item).availability == .stored)
        item.status = .clean
        #expect(LegacyItemAdapter.project(item).availability == .available)
    }

    @Test func legacyAdapterMapsStyleDNANeverAndPositiveIdentitySignals() {
        let dna = StyleDNA(
            summary: ["常穿自然宽松的日常衣物"],
            signatures: ["偏爱直筒裤"],
            keep: ["保留宽松轮廓"],
            never: ["不穿裙子", "不穿高跟鞋"],
            palette: ["黑", "米色"],
            families: [FamilyWeight(id: "Cityboy", weight: 0.8)],
            growth: ["尝试轻薄叠穿"],
            updated: "2026-12-22",
            sources: 4
        )
        let preferences = LegacyStylingInputAdapter.preferences(profile: Profile(), dna: dna)

        #expect(preferences.styleDNANever == ["不穿裙子", "不穿高跟鞋"])
        #expect(preferences.styleDNAKeep == ["保留宽松轮廓"])
        #expect(preferences.styleDNASignatures == ["偏爱直筒裤"])
        #expect(preferences.styleDNAGrowth == ["尝试轻薄叠穿"])
        #expect(preferences.likedColors == ["黑", "米色"])
        #expect(preferences.preferredStyleFamilies.contains("Cityboy"))
    }

    @Test func legacyAdapterPassesExplicitBoundariesWithoutExistingStyleDNA() {
        let preferences = LegacyStylingInputAdapter.preferences(
            profile: Profile(),
            dna: nil,
            explicitStyleBoundaries: ["不接受裙子"]
        )
        #expect(preferences.styleDNANever == ["不接受裙子"])
    }

    @Test func bodyAdapterUsesOnlyConfirmedMeasurementsAndPreservesRatios() {
        var profile = Profile()
        profile.height = 170
        profile.legLengthCm = 98
        profile.armLengthCm = 50
        profile.shoulder = 42
        profile.hips = 92
        profile.measured = ["shoulder", "hips"]

        let body = LegacyStylingInputAdapter.bodyProfile(from: profile)

        #expect(body != nil)
        #expect(body?.shoulderToHip != nil)
        #expect(body?.torsoToLegs != nil)
        #expect(body?.preferredEmphasis.contains("measured_leg_proportion:short") == true)
        #expect(body?.preferredEmphasis.contains("measured_arm_proportion:short") == true)
        #expect(body?.confidence ?? 0 > 0.5)
    }

    @Test func explicitStyleDNANeverRuleIsAHardConstraintOnlyForMatchingGarments() {
        let skirt = StylingGarment(id: "skirt", name: "黑色半身裙", role: .bottom)
        let trousers = StylingGarment(id: "trousers", name: "黑色直筒裤", role: .bottom)
        let preferences = StylingPreferenceProfile(styleDNANever: ["不穿裙子"])
        let skirtCandidate = StylingCandidate(garmentIDs: ["skirt"], styleDirection: "日常")
        let trouserCandidate = StylingCandidate(garmentIDs: ["trousers"], styleDirection: "日常")

        let skirtFindings = StylingHardConstraintChecker.inspect(
            skirtCandidate, garments: [skirt], preferences: preferences, request: StylingRequest()
        )
        let trouserFindings = StylingHardConstraintChecker.inspect(
            trouserCandidate, garments: [trousers], preferences: preferences, request: StylingRequest()
        )

        #expect(skirtFindings.contains { $0.code == "style_dna_never" && $0.severity == .hard })
        #expect(!trouserFindings.contains { $0.code == "style_dna_never" })
    }

    @Test func lifestyleAdapterKeepsCommuteOutdoorAndBeaufortSemantics() {
        let city = City(name: "上海", district: "", low: 8, high: 13, sky: "小雨", wind: 4)
        let input = FiveInput(
            items: [], occasion: .casual, intent: .relaxed, city: city,
            ctx: SixContext(occasion: .casual, intent: .relaxed, height: nil, bust: nil, waist: nil, hips: nil, coldest: nil),
            anchors: [], dateKey: "2026-12-22"
        )
        let request = LegacyStylingInputAdapter.request(
            from: input, commuteMode: "publicTransit", commuteLength: "45分钟", outdoorTime: "户外步行30分钟"
        )

        #expect(request.lifestyle.commuteMode == .publicTransit)
        #expect(request.lifestyle.activityLevel == .outdoorActivity)
        #expect(request.lifestyle.expectedOutdoorExposureMinutes == 30)
        #expect(request.lifestyle.weather.windForceBeaufort == 4)
        #expect(request.lifestyle.weather.windSpeedKPH == nil)
        #expect(request.lifestyle.weather.isRaining == true)
    }

    @Test func legacyAdapterPassesExistingTasteCoordinates() {
        let taste = TasteProfile(scalars: ["silhouette": 0.65], cats: ["color": ["earth": 4.0]], signals: 8)
        let preferences = LegacyStylingInputAdapter.preferences(profile: Profile(), taste: taste)
        #expect(preferences.tasteScalars?["silhouette"] == 0.65)
        #expect(preferences.tasteCategories?["color"]?["earth"] == 4.0)
        #expect(preferences.tasteSignals == 8)
    }

    @Test func legacyAdapterRecognizesExplicitOversizeAttributeWithoutGuessingFromLooseFit() {
        let oversize = Item(
            id: "oversize", name: "宽松衬衫", slot: .top, color: "#FFFFFF", colorName: "白",
            tone: .neutral, isAccent: false, style: [], tags: [], formality: 2,
            minTemp: 10, maxTemp: 28, owned: true, img: "shirt", fitExtreme: "oversize"
        )
        let looseOnly = Item(
            id: "loose", name: "宽松版衬衫", slot: .top, color: "#FFFFFF", colorName: "白",
            tone: .neutral, isAccent: false, style: [], tags: [], formality: 2,
            minTemp: 10, maxTemp: 28, owned: true, img: "shirt", fit: "loose"
        )

        #expect(LegacyItemAdapter.project(oversize).fitObservation == .tooLarge)
        #expect(LegacyItemAdapter.project(looseOnly).fitObservation == .unknown)
    }

    @Test func requestDecoderDefaultsNewFieldsForOlderPayloads() throws {
        let data = Data(#"{"requestID":"legacy-request"}"#.utf8)
        let decoded = try JSONDecoder().decode(StylingRequest.self, from: data)

        #expect(decoded.requestID == "legacy-request")
        #expect(decoded.excludedOutfitSignatures.isEmpty)
        #expect(decoded.requestedLookCount == 3)
    }

    @Test func generatorRespectsCandidateLimitForLargerWardrobes() async throws {
        let tops = (0..<18).map { garment("top-\($0)", role: .top) }
        let bottoms = (0..<18).map { garment("bottom-\($0)", role: .bottom) }
        let shoes = (0..<8).map { garment("shoe-\($0)", role: .shoes) }
        let candidates = try await StylingCandidateGenerator(maximumCandidates: 120).generate(
            garments: tops + bottoms + shoes,
            preferences: StylingPreferenceProfile(preferredStyleFamilies: ["日常", "Cityboy", "Cleanfit"]),
            body: nil,
            request: request(),
            principles: []
        )

        #expect(candidates.count <= 120)
        #expect(Set(candidates.map(\.id)).count == candidates.count)
    }


    @Test func sameSceneProducesSubstantivelyDifferentOutfits() async throws {
        let garments = [
            StylingGarment(id: "top-a", name: "白色宽松衬衫", role: .top, colorFamily: "白", fit: "loose", fabric: "棉"),
            StylingGarment(id: "top-b", name: "深蓝修身针织", role: .top, colorFamily: "深蓝", fit: "slim", fabric: "羊毛"),
            StylingGarment(id: "bottom-a", name: "卡其直筒裤", role: .bottom, colorFamily: "卡其", silhouette: "straight", fit: "regular", fabric: "棉"),
            StylingGarment(id: "bottom-b", name: "黑色阔腿裤", role: .bottom, colorFamily: "黑", silhouette: "wide", fit: "loose", fabric: "羊毛"),
            StylingGarment(id: "shoe-a", name: "白色运动鞋", role: .shoes, colorFamily: "白"),
            StylingGarment(id: "shoe-b", name: "黑色皮鞋", role: .shoes, colorFamily: "黑")
        ]
        let request = StylingRequest(requestedLookCount: 3)
        let candidates = try await StylingCandidateGenerator(maximumCandidates: 100).generate(
            garments: garments, preferences: StylingPreferenceProfile(), body: nil, request: request, principles: [])
        let evaluations = candidates.map {
            StylingEvaluation(candidateID: $0.id, findings: [], dimensionScores: [], weightedScore: 80, confidence: 0.8, revisionSuggestions: [])
        }
        let ranked = StylingCandidateRanker(reusableGarmentIDs: ["shoe-a", "shoe-b"]).rank(
            candidates, evaluations: evaluations, request: request, weights: StylingWeights())
        #expect(ranked.count >= 2)
        for i in ranked.indices {
            for j in ranked.indices where j > i {
                let a = ranked[i].diversityProfile!
                let b = ranked[j].diversityProfile!
                let changedCore = max(a.coreGarmentIDs.count, b.coreGarmentIDs.count) - a.coreGarmentIDs.intersection(b.coreGarmentIDs).count
                let changedDimensions = [a.silhouette != b.silhouette, a.palette != b.palette, a.materials != b.materials, a.layering != b.layering].filter { $0 }.count
                #expect(changedCore >= 2 || changedDimensions >= 2)
            }
        }
    }

    @Test func rankerRejectsSingleCoreGarmentSwap() {
        let first = StylingCandidate(id: "first", garmentIDs: ["top-a", "bottom-a", "shoes-a"], styleDirection: "日常")
        let shoeOnly = StylingCandidate(id: "shoe-only", garmentIDs: ["top-a", "bottom-a", "shoes-b"], styleDirection: "日常")
        let changedCore = StylingCandidate(id: "changed-core", garmentIDs: ["top-b", "bottom-b", "shoes-a"], styleDirection: "日常")
        let evaluations = [first, shoeOnly, changedCore].map {
            StylingEvaluation(candidateID: $0.id, findings: [], dimensionScores: [], weightedScore: 80, confidence: 0.8, revisionSuggestions: [])
        }
        let ranker = StylingCandidateRanker(reusableGarmentIDs: ["shoes-a", "shoes-b"])
        let ranked = ranker.rank([first, shoeOnly, changedCore], evaluations: evaluations,
            request: StylingRequest(requestedLookCount: 2), weights: StylingWeights())
        #expect(ranked.map(\.id).contains("changed-core"))
        #expect(!ranked.map(\.id).contains("shoe-only"))
    }

    @Test func rankerDoesNotPenalizeSharedReusableShoesAsOutfitSimilarity() {
        let first = StylingCandidate(
            id: "look-a",
            garmentIDs: ["top-a", "bottom-a", "shoes"],
            styleDirection: "Cityboy"
        )
        let second = StylingCandidate(
            id: "look-b",
            garmentIDs: ["top-b", "bottom-b", "shoes"],
            styleDirection: "Cleanfit"
        )
        let evaluations = [first, second].map {
            StylingEvaluation(
                candidateID: $0.id,
                findings: [],
                dimensionScores: [],
                weightedScore: 80,
                confidence: 0.8,
                revisionSuggestions: []
            )
        }
        let ranker = StylingCandidateRanker(
            overlapPenalty: 0.22,
            recentRepeatPenalty: 12,
            reusableGarmentIDs: ["shoes"]
        )

        let ranked = ranker.rank(
            [first, second],
            evaluations: evaluations,
            request: StylingRequest(requestedLookCount: 2),
            weights: StylingWeights()
        )

        #expect(ranked.count == 2)
        #expect(Set(ranked.map(\.id)) == ["look-a", "look-b"])
    }


    @Test func bodyEvidenceSourcePriorityIsSelfMeasuredThenManualConfirmedThenAIThenDefault() {
        let selfMeasured = BodyFieldEvidence(source: .selfMeasured, confidence: 1, userConfirmed: true, updatedAt: "2026-12-23")
        let manualConfirmed = BodyFieldEvidence(source: .manualConfirmed, confidence: 1, userConfirmed: true, updatedAt: "2026-12-23")
        let aiRecognized = BodyFieldEvidence(source: .aiRecognized, confidence: 1, userConfirmed: false, updatedAt: "2026-12-23")
        let defaultEstimate = BodyFieldEvidence(source: .defaultEstimate, confidence: 0.25, userConfirmed: false, updatedAt: "")

        #expect(BodyEvidenceSource.selfMeasured.priority > BodyEvidenceSource.manualConfirmed.priority)
        #expect(BodyEvidenceSource.manualConfirmed.priority > BodyEvidenceSource.aiRecognized.priority)
        #expect(BodyEvidenceSource.aiRecognized.priority > BodyEvidenceSource.defaultEstimate.priority)
        #expect(BodyProfileEvidence.preferred(selfMeasured, over: manualConfirmed))
        #expect(BodyProfileEvidence.preferred(manualConfirmed, over: aiRecognized))
        #expect(BodyProfileEvidence.preferred(aiRecognized, over: defaultEstimate))
    }

    @Test func newUserWithoutBodyEvidenceDegradesWithoutInventedShape() {
        let profile = Profile()
        #expect(BodyProfileEvidence.resolve(profile).measurements.isEmpty)
        #expect(LegacyStylingInputAdapter.bodyProfile(from: profile) == nil)
    }

    @Test func heightAloneDoesNotInferBodyShape() {
        var profile = Profile()
        profile.height = 172
        BodyProfileEvidence.markManualConfirmation("height", in: &profile)
        #expect(LegacyStylingInputAdapter.bodyProfile(from: profile) == nil)
        #expect(BodyProfileEvidence.resolve(profile).measurements["height"]?.evidence.source == .manualConfirmed)
    }

    @Test func confirmedBodyDescriptionWinsOverHigherConfidenceAI() {
        var profile = Profile()
        BodyProfileEvidence.confirmBodyDescription("肩胯比例接近", in: &profile)
        let ai = PortraitInfo(faceShape: "圆脸", hair: "短发", hairLength: "short", body: "肩部明显更宽", undertone: "neutral",
                              bodySource: "ai", bodyConfidence: 0.99, bodyUserConfirmed: false, bodyUpdatedAt: "2026-12-23")
        BodyProfileEvidence.applyAIObservation(ai, to: &profile)
        #expect(profile.bodyDescription == "肩胯比例接近")
        #expect(profile.bodyDescriptionSource == BodyEvidenceSource.manualConfirmed.rawValue)
        #expect(LegacyStylingInputAdapter.bodyProfile(from: profile)?.bodyDescription == "肩胯比例接近")
    }

    @Test func ownAndReferencePhotoEvidenceStayInSeparateCategories() {
        let mixed = StyleDNA(summary: ["本人常穿直筒裤"], signatures: ["本人偏爱深色"], keep: ["自然廓形"],
                             likedDirections: ["宽肩西装"], never: ["AI猜测禁忌"], palette: ["黑"],
                             families: [], growth: ["尝试宽肩西装"], updated: "2026-12-23", sources: 2)
        let ownOnly = mixed.normalizedForSources(ownPhotoCount: 1, likedReferenceCount: 0)
        let referenceOnly = mixed.normalizedForSources(ownPhotoCount: 0, likedReferenceCount: 1)
        #expect(ownOnly.summary == ["本人常穿直筒裤"])
        #expect(ownOnly.likedDirections?.isEmpty == true)
        #expect(referenceOnly.summary.isEmpty)
        #expect(referenceOnly.signatures.isEmpty)
        #expect(referenceOnly.likedDirections == ["宽肩西装"])
        #expect(referenceOnly.never.isEmpty)
    }

    @Test func explicitSkirtBoundarySynonymsMatchTheSameGarment() {
        let skirt = StylingGarment(id: "skirt", name: "黑色半身裙", role: .bottom, garmentKind: "半身裙")
        let aliases = [
            "不穿裙", "不穿裙子", "不穿半裙", "不接受裙", "不接受裙子",
            "拒绝裙", "拒绝裙装", "不要裙", "不要裙子", "不喜欢裙", "不喜欢裙子",
            "不想穿裙", "不想穿裙装", "避免裙", "避免裙装", "排除裙", "排除裙子",
            "裙装不考虑", "裙子不考虑", "不穿连衣裙", "不接受连衣裙"
        ]
        for boundary in aliases {
            #expect(StylingHardConstraintChecker.matchesStyleDNANever([boundary], garment: skirt))
        }
        let trousers = StylingGarment(id: "trousers", name: "直筒长裤", role: .bottom, garmentKind: "长裤")
        #expect(!aliases.contains { StylingHardConstraintChecker.matchesStyleDNANever([$0], garment: trousers) })
    }

    @Test func explicitNoSkirtBoundaryIsARealHardConstraint() {
        let skirt = StylingGarment(id: "skirt", name: "黑色半身裙", role: .bottom, garmentKind: "半身裙")
        let candidate = StylingCandidate(garmentIDs: ["skirt"], styleDirection: "日常")
        let findings = StylingHardConstraintChecker.inspect(
            candidate, garments: [skirt],
            preferences: StylingPreferenceProfile(styleDNANever: ["不接受裙子"]),
            request: StylingRequest()
        )
        #expect(findings.contains { $0.code == "style_dna_never" && $0.severity == .hard })
    }

    @Test func softLikedDirectionNeverCreatesHardConstraint() {
        let garment = StylingGarment(id: "skirt", name: "半身裙", role: .bottom)
        let candidate = StylingCandidate(garmentIDs: ["skirt"], styleDirection: "日常")
        let findings = StylingHardConstraintChecker.inspect(
            candidate, garments: [garment],
            preferences: StylingPreferenceProfile(styleDNAPreferences: ["喜欢裙装"]),
            request: StylingRequest()
        )
        #expect(!findings.contains { $0.severity == .hard && $0.code == "style_dna_never" })
    }

    @Test func deletedIncorrectStyleEvidenceCannotReturnOnReanalysis() {
        let original = StyleDNA(summary: ["常穿白衬衫"], signatures: ["错误：喜欢紧身衣"], keep: [],
                                likedDirections: ["紧身衣"], never: [], palette: ["白"],
                                families: [], growth: [], updated: "2026-12-01", sources: 1)
        let removed = original.applyingUserRemovals(["错误：喜欢紧身衣", "紧身衣"])
        let later = StyleDNA.mergingStable(current: removed, incoming: original, ownPhotoCount: 1, likedReferenceCount: 1)
            .applyingUserRemovals(["错误：喜欢紧身衣", "紧身衣"])
        #expect(!later.signatures.contains("错误：喜欢紧身衣"))
        #expect(later.likedDirections?.contains("紧身衣") != true)
    }

    @Test func workdayAndWeekendTracksChangeActualStylingCoreScore() async throws {
        let workdayGarment = StylingGarment(id: "minimal-top", name: "极简衬衫", role: .top, styleCues: ["极简"])
        let weekendGarment = StylingGarment(id: "retro-top", name: "复古衬衫", role: .top, styleCues: ["复古"])
        let workdayCandidate = StylingCandidate(garmentIDs: ["minimal-top"], styleDirection: "日常")
        let weekendCandidate = StylingCandidate(garmentIDs: ["retro-top"], styleDirection: "日常")
        let tracks = StyleTracks(
            workday: StyleTrack(kind: "workday", styles: ["极简": 1]),
            weekend: StyleTrack(kind: "weekend", styles: ["复古": 1])
        )
        // 2026-12-21 is Monday; 2026-12-26 is Saturday.
        let workdayTrack = tracks.track(for: "2026-12-21")
        let weekendTrack = tracks.track(for: "2026-12-26")
        #expect(workdayTrack.kind == "workday")
        #expect(weekendTrack.kind == "weekend")

        let workdayPreferences = LegacyStylingInputAdapter.preferences(profile: Profile(), track: workdayTrack)
        let weekendPreferences = LegacyStylingInputAdapter.preferences(profile: Profile(), track: weekendTrack)
        let evaluator = StylingRuleEvaluator()
        let workdayFavored = try await evaluator.evaluate(
            workdayCandidate, garments: [workdayGarment], preferences: workdayPreferences,
            body: nil, request: StylingRequest()
        )
        let workdayUnfavored = try await evaluator.evaluate(
            workdayCandidate, garments: [workdayGarment], preferences: weekendPreferences,
            body: nil, request: StylingRequest()
        )
        let weekendFavored = try await evaluator.evaluate(
            weekendCandidate, garments: [weekendGarment], preferences: weekendPreferences,
            body: nil, request: StylingRequest()
        )
        let weekendUnfavored = try await evaluator.evaluate(
            weekendCandidate, garments: [weekendGarment], preferences: workdayPreferences,
            body: nil, request: StylingRequest()
        )
        let score: (StylingEvaluation) -> Double = {
            $0.dimensionScores.first(where: { $0.dimension == .personalStyle })?.score ?? 0
        }
        #expect(score(workdayFavored) > score(workdayUnfavored))
        #expect(score(weekendFavored) > score(weekendUnfavored))
    }

    @Test func workdayAndWeekendPreferencesChangeActualCandidateRankOrder() async throws {
        let garments = [
            StylingGarment(id: "minimal-top", name: "极简衬衫", role: .top, styleCues: ["极简"]),
            StylingGarment(id: "minimal-bottom", name: "极简长裤", role: .bottom, styleCues: ["极简"]),
            StylingGarment(id: "retro-top", name: "复古衬衫", role: .top, styleCues: ["复古"]),
            StylingGarment(id: "retro-bottom", name: "复古长裤", role: .bottom, styleCues: ["复古"])
        ]
        let minimal = StylingCandidate(
            id: "workday-look", garmentIDs: ["minimal-top", "minimal-bottom"], styleDirection: "极简",
            diversityProfile: StylingDiversityProfile(
                coreGarmentIDs: ["minimal-top", "minimal-bottom"], silhouette: "straight",
                palette: "neutral", materials: "crisp", layering: "single"
            )
        )
        let retro = StylingCandidate(
            id: "weekend-look", garmentIDs: ["retro-top", "retro-bottom"], styleDirection: "复古",
            diversityProfile: StylingDiversityProfile(
                coreGarmentIDs: ["retro-top", "retro-bottom"], silhouette: "relaxed",
                palette: "earth", materials: "soft", layering: "layered"
            )
        )
        let candidates = [minimal, retro]
        let evaluator = StylingRuleEvaluator()
        let ranker = StylingCandidateRanker()
        let request = StylingRequest(requestedLookCount: 1)
        let tracks = StyleTracks(
            workday: StyleTrack(kind: "workday", styles: ["极简": 1]),
            weekend: StyleTrack(kind: "weekend", styles: ["复古": 1])
        )
        let workdayTrack = tracks.track(for: "2026-12-21")
        let weekendTrack = tracks.track(for: "2026-12-26")
        #expect(workdayTrack.kind == "workday")
        #expect(weekendTrack.kind == "weekend")
        let workdayPreferences = LegacyStylingInputAdapter.preferences(profile: Profile(), track: workdayTrack)
        let weekendPreferences = LegacyStylingInputAdapter.preferences(profile: Profile(), track: weekendTrack)

        var workdayEvaluations: [StylingEvaluation] = []
        var weekendEvaluations: [StylingEvaluation] = []
        for candidate in candidates {
            workdayEvaluations.append(try await evaluator.evaluate(
                candidate, garments: garments, preferences: workdayPreferences, body: nil, request: request
            ))
            weekendEvaluations.append(try await evaluator.evaluate(
                candidate, garments: garments, preferences: weekendPreferences, body: nil, request: request
            ))
        }
        let weights = StylingWeights()
        let workdayRanked = ranker.rank(candidates, evaluations: workdayEvaluations, request: request, weights: weights)
        let weekendRanked = ranker.rank(candidates, evaluations: weekendEvaluations, request: request, weights: weights)

        #expect(workdayRanked.first?.id == "workday-look")
        #expect(weekendRanked.first?.id == "weekend-look")
    }

    @MainActor @Test func explicitItemSwapFavoriteAndWearRecordPositiveFeedback() {
        let store = SofuStore()
        var originalTop = legacyWardrobeItem("original-top", slot: .top)
        var replacementTop = legacyWardrobeItem("replacement-top", slot: .top)
        var trousers = legacyWardrobeItem("trousers", slot: .bottom)
        var favoriteShoes = legacyWardrobeItem("favorite-shoes", slot: .shoes)
        let itemTaste = ItemTaste(silhouette: 0.6, formality: 0.4, ornament: 0.1, energy: 0.2,
                                  color: "earth", texture: "natural", culture: "western", era: "classic")
        originalTop.taste = itemTaste
        replacementTop.taste = itemTaste
        trousers.taste = itemTaste
        favoriteShoes.taste = itemTaste
        store.state.items = [originalTop, replacementTop, trousers, favoriteShoes]
        store.state.styleDNA = StyleDNA(
            summary: ["本人日常习惯"], signatures: [], keep: [], likedDirections: [],
            never: [], palette: [], families: [], growth: [],
            updated: "2026-12-23", sources: 1,
            sourceBreakdown: [StyleEvidenceSource(kind: "own_photo", count: 1, updated: "2026-12-23")]
        )
        let key = store.todayKey
        store.state.plans[key] = DayPlan(date: key, occasion: .casual, baseItemIds: ["original-top", "trousers"])

        store.swap(.top, to: "replacement-top")
        #expect(store.state.styleDNA?.sourceBreakdown?.first(where: { $0.kind == "user_feedback" })?.count == 1)

        store.setFavoriteItem("favorite-shoes")
        #expect(store.state.styleDNA?.sourceBreakdown?.first(where: { $0.kind == "user_feedback" })?.count == 2)

        store.toggleWear(key)
        #expect(store.state.styleDNA?.sourceBreakdown?.first(where: { $0.kind == "user_feedback" })?.count == 3)
        #expect(store.state.taste.signals > 0)
        #expect(store.state.logs.contains(where: { $0.date == key && $0.itemIds.contains("replacement-top") }))
    }

    @MainActor @Test func rejectingAnOutfitDoesNotLowerTheTasteOfItsIndividualGarments() {
        let store = SofuStore()
        var shirt = legacyWardrobeItem("shirt", slot: .top)
        var trousers = legacyWardrobeItem("trousers", slot: .bottom)
        var shoes = legacyWardrobeItem("shoes", slot: .shoes)
        let shirtTaste = ItemTaste(silhouette: 0.7, formality: 0.2, ornament: -0.2, energy: 0.1,
                                   color: "earth", texture: "natural", culture: "western", era: "classic")
        let shoeTaste = ItemTaste(silhouette: 0.4, formality: 0.3, ornament: -0.1, energy: 0.2,
                                  color: "achromatic", texture: "refined", culture: "western", era: "classic")
        shirt.taste = shirtTaste
        trousers.taste = shirtTaste
        shoes.taste = shoeTaste
        store.state.items = [shirt, trousers, shoes]
        store.state.taste = TasteProfile(
            scalars: ["silhouette": 0.62, "formality": 0.18],
            cats: ["color": ["earth": 3.0], "texture": ["natural": 2.0]],
            signals: 7
        )
        let tasteBefore = store.state.taste
        store.state.styleDNA = StyleDNA(
            summary: ["本人日常偏好"], signatures: ["常穿直筒裤"], keep: ["自然廓形"],
            likedDirections: ["复古西装"], never: [], palette: ["黑"], families: [],
            growth: ["尝试轻薄叠穿"], updated: "2026-12-23", sources: 2,
            sourceBreakdown: [StyleEvidenceSource(kind: "own_photo", count: 2, updated: "2026-12-23")]
        )
        let dnaBefore = store.state.styleDNA
        let key = store.displayKey
        store.state.plans[key] = DayPlan(
            date: key, occasion: .casual, baseItemIds: ["shirt", "trousers", "shoes"]
        )

        store.rejectToday()

        #expect(store.state.taste == tasteBefore)
        #expect(store.state.styleDNA == dnaBefore)
        #expect(store.state.styleDNA?.sourceBreakdown?.contains(where: { $0.kind == "user_feedback" }) != true)
        #expect(store.state.items.first(where: { $0.id == "shoes" })?.userDisliked != true)
        #expect(store.state.plans[key]?.rejected?.isEmpty == false)
        #expect(store.owned.contains(where: { $0.id == "shoes" }))
    }

    @MainActor @Test func storePhotoRemovalRevokesOnlyMatchingEvidenceAndKeepsOtherSources() {
        let store = SofuStore()
        store.state.profile.bodyPhotos = ["file:body-a.jpg", "file:body-b.jpg"]
        let first = StyleTagEvidence(
            date: "2026-12-20", source: "photo", scene: "weekend",
            tags: StyleTagSet(styles: ["复古"]), photoRef: "file:body-a.jpg"
        )
        let second = StyleTagEvidence(
            date: "2026-12-21", source: "photo", scene: "work",
            tags: StyleTagSet(styles: ["干练"]), photoRef: "file:body-b.jpg"
        )
        let journal = StyleTagEvidence(
            date: "2026-12-22", source: "journal", scene: "weekend",
            tags: StyleTagSet(styles: ["运动"]), journalEntryID: "day-1"
        )
        store.state.profile.preferredStyleTags = [first, second, journal]

        store.removeBodyPhoto("file:body-a.jpg")

        #expect(store.state.profile.bodyPhotos == ["file:body-b.jpg"])
        #expect(store.state.profile.preferredStyleTags?.contains(first) == false)
        #expect(store.state.profile.preferredStyleTags?.contains(second) == true)
        #expect(store.state.profile.preferredStyleTags?.contains(journal) == true)
    }

    @Test func replacingJournalEntryReplacesOnlyItsOwnShortTermEvidence() {
        let old = StyleTagEvidence(date: "2026-12-20", source: "journal", scene: "work",
            tags: StyleTagSet(styles: ["干练"]), journalEntryID: "day-a")
        let other = StyleTagEvidence(date: "2026-12-21", source: "journal", scene: "weekend",
            tags: StyleTagSet(styles: ["复古"]), journalEntryID: "day-b")
        let revised = StyleTagEvidence(date: "2026-12-20", source: "journal", scene: "work",
            tags: StyleTagSet(styles: ["极简"]), journalEntryID: "day-a")
        let result = StyleProfileEngine.replacingJournalEvidence(in: [old, other], with: revised)
        #expect(result.count == 2)
        #expect(result.contains(revised))
        #expect(!result.contains(old))
        #expect(result.contains(other))
    }

    @Test func dataUsePermissionsAreSeparatedByTheDataActuallySentToAI() {
        #expect(StyleDataUseAuthorization.mayAnalyzeOwnPortrait(portraitConsent: true))
        #expect(!StyleDataUseAuthorization.mayAnalyzeOwnPortrait(portraitConsent: false))
        #expect(StyleDataUseAuthorization.mayAnalyzeJournalOutfit(journalConsent: true))
        #expect(!StyleDataUseAuthorization.mayAnalyzeJournalOutfit(journalConsent: false))
        #expect(StyleDataUseAuthorization.mayAnalyzeLikedReferences(referencePhotoConsent: true))
        #expect(!StyleDataUseAuthorization.mayAnalyzeLikedReferences(referencePhotoConsent: false))
        #expect(StyleDataUseAuthorization.mayCheckPortraitChangeFromJournal(
            journalConsent: true, portraitConsent: true
        ))
        #expect(!StyleDataUseAuthorization.mayCheckPortraitChangeFromJournal(
            journalConsent: true, portraitConsent: false
        ))
        #expect(!StyleDataUseAuthorization.mayCheckPortraitChangeFromJournal(
            journalConsent: false, portraitConsent: true
        ))
    }

    @Test func removingOwnPhotoEvidenceRebuildsOnlyOwnPhotoDerivedStyleDNA() {
        let dna = StyleDNA(
            summary: ["从本人照片得出的描述"], signatures: ["常穿直筒裤"], keep: ["自然廓形"],
            likedDirections: ["喜欢复古西装"], never: ["不接受裙子"], palette: ["黑"],
            families: [FamilyWeight(id: "minimal", weight: 1)], growth: ["尝试轻薄叠穿"],
            updated: "2026-12-01", sources: 3,
            sourceBreakdown: [
                StyleEvidenceSource(kind: "own_photo", count: 2, updated: "2026-12-01"),
                StyleEvidenceSource(kind: "liked_reference", count: 1, updated: "2026-12-01")
            ]
        )
        let rebuilt = dna.removingOwnPhotoEvidence()
        #expect(rebuilt?.summary.isEmpty == true)
        #expect(rebuilt?.signatures.isEmpty == true)
        #expect(rebuilt?.keep.isEmpty == true)
        #expect(rebuilt?.palette.isEmpty == true)
        #expect(rebuilt?.likedDirections == ["喜欢复古西装"])
        #expect(rebuilt?.growth == ["尝试轻薄叠穿"])
        #expect(rebuilt?.never == ["不接受裙子"])
        #expect(rebuilt?.sourceBreakdown?.map(\.kind) == ["liked_reference"])
    }

    @Test func photoAndJournalEvidenceAttributionSurvivesCodableAndCanBeIndependentlyRemoved() throws {
        let photoA = StyleTagEvidence(date: "2026-12-20", source: "photo", scene: "work",
            tags: StyleTagSet(styles: ["干练"]), photoRef: "file:body-a.jpg")
        let photoB = StyleTagEvidence(date: "2026-12-21", source: "photo", scene: "weekend",
            tags: StyleTagSet(styles: ["复古"]), photoRef: "file:body-b.jpg")
        let journalA = StyleTagEvidence(date: "2026-12-22", source: "journal", scene: "weekend",
            tags: StyleTagSet(styles: ["运动"]), journalEntryID: "journal-a")
        let decoded = try JSONDecoder().decode([StyleTagEvidence].self,
                                               from: JSONEncoder().encode([photoA, photoB, journalA]))
        #expect(decoded == [photoA, photoB, journalA])
        let afterPhotoDelete = StyleProfileEngine.removingPhotoEvidence(decoded, photoRef: "file:body-a.jpg")
        #expect(!afterPhotoDelete.contains(photoA))
        #expect(afterPhotoDelete.contains(photoB))
        #expect(afterPhotoDelete.contains(journalA))
        let afterJournalDelete = StyleProfileEngine.removingJournalEvidence(afterPhotoDelete, entryIDs: ["journal-a"])
        #expect(afterJournalDelete == [photoB])
    }

    @Test func legacyStyleEvidenceWithoutAttributionStillDecodes() throws {
        let legacy = Data(#"[{"date":"2026-12-20","source":"photo","scene":"work","tags":{"styles":["干练"],"colors":[],"materials":[],"fits":[]}}]"#.utf8)
        let decoded = try JSONDecoder().decode([StyleTagEvidence].self, from: legacy)
        #expect(decoded.count == 1)
        #expect(decoded[0].photoRef == nil)
        #expect(decoded[0].journalEntryID == nil)
    }

    @Test func deletingOnePortraitPhotoRemovesOnlyItsAttributedStyleEvidence() {
        let deleted = StyleTagEvidence(
            date: "2026-12-20", source: "photo", scene: "weekend",
            tags: StyleTagSet(styles: ["复古"], colors: ["棕色"]), photoRef: "file:body-a.jpg"
        )
        let retained = StyleTagEvidence(
            date: "2026-12-21", source: "photo", scene: "work",
            tags: StyleTagSet(styles: ["干练"], colors: ["黑"]), photoRef: "file:body-b.jpg"
        )
        let journal = StyleTagEvidence(
            date: "2026-12-22", source: "journal", scene: "weekend",
            tags: StyleTagSet(styles: ["运动"]), photoRef: nil
        )

        let afterDelete = StyleProfileEngine.removingPhotoEvidence(
            [deleted, retained, journal], photoRef: "file:body-a.jpg"
        )

        #expect(!afterDelete.contains(deleted))
        #expect(afterDelete.contains(retained))
        #expect(afterDelete.contains(journal))
    }

    @Test func successfulPhotoReanalysisReplacesOnlyPhotoEvidenceAndKeepsJournalEvidence() {
        let oldPhoto = StyleTagEvidence(
            date: "2026-12-20", source: "photo", scene: "weekend",
            tags: StyleTagSet(styles: ["复古"]), photoRef: "file:old.jpg"
        )
        let journal = StyleTagEvidence(
            date: "2026-12-21", source: "journal", scene: "work",
            tags: StyleTagSet(styles: ["干练"])
        )
        let newPhoto = StyleTagEvidence(
            date: "2026-12-22", source: "photo", scene: "work",
            tags: StyleTagSet(styles: ["极简"]), photoRef: "file:remaining.jpg"
        )

        let replaced = StyleProfileEngine.replacingPhotoEvidence(
            in: [oldPhoto, journal], with: [newPhoto]
        )

        #expect(!replaced.contains(oldPhoto))
        #expect(replaced.contains(journal))
        #expect(replaced.contains(newPhoto))
    }

    @Test func journalEvidenceUpdatesArePerEntryAndDoNotChangeLongTermProfile() {
        let longTerm = StyleDNA(
            summary: ["本人长期习惯"], signatures: ["常穿直筒裤"], keep: ["自然廓形"],
            likedDirections: ["复古西装"], never: [], palette: ["黑"], families: [],
            growth: ["尝试轻薄叠穿"], updated: "2026-12-01", sources: 2
        )
        let first = StyleTagEvidence(
            date: "2026-12-20", source: "journal", scene: "weekend",
            tags: StyleTagSet(styles: ["复古"], colors: ["棕色"]), journalEntryID: "day-1"
        )
        let revised = StyleTagEvidence(
            date: "2026-12-20", source: "journal", scene: "weekend",
            tags: StyleTagSet(styles: ["极简"], colors: ["黑"]), journalEntryID: "day-1"
        )
        let otherDay = StyleTagEvidence(
            date: "2026-12-21", source: "journal", scene: "work",
            tags: StyleTagSet(styles: ["干练"]), journalEntryID: "day-2"
        )
        let updated = StyleProfileEngine.replacingJournalEvidence(
            in: [first, otherDay], with: revised
        )
        #expect(updated.count == 2)
        #expect(updated.contains(revised))
        #expect(!updated.contains(first))
        #expect(updated.contains(otherDay))
        #expect(longTerm.summary == ["本人长期习惯"])
        #expect(longTerm.signatures == ["常穿直筒裤"])
        #expect(longTerm.likedDirections == ["复古西装"])
        #expect(longTerm.updated == "2026-12-01")
    }

    @Test func withdrawingJournalConsentRemovesOnlyJournalDerivedShortTermEvidence() {
        let photo = StyleTagEvidence(
            date: "2026-12-20", source: "photo", scene: "work",
            tags: StyleTagSet(styles: ["极简"]), photoRef: "file:body-a.jpg"
        )
        let journal = StyleTagEvidence(
            date: "2026-12-21", source: "journal", scene: "weekend",
            tags: StyleTagSet(styles: ["复古"]), journalEntryID: "day-1"
        )
        let retained = StyleProfileEngine.removingJournalEvidence(
            [photo, journal], entryIDs: ["day-1"]
        )
        #expect(retained == [photo])
    }

    @Test func journalEvidenceCannotOverwriteLongTermStyleProfile() {
        let original = StyleDNA(summary: ["本人日常穿搭"], signatures: ["偏爱直筒裤"], keep: ["自然廓形"],
                                likedDirections: ["复古西装"], never: [], palette: ["黑"], families: [],
                                growth: ["尝试轻薄叠穿"], updated: "2026-12-01", sources: 2)
        let next = original.addingJournalEvidence(updated: "2026-12-23")
        #expect(next.summary == original.summary)
        #expect(next.signatures == original.signatures)
        #expect(next.likedDirections == original.likedDirections)
        #expect(next.palette == original.palette)
        #expect(next.updated == original.updated)
        #expect(next.sourceBreakdown?.first(where: { $0.kind == "journal" })?.count == 1)
    }

    @Test func manualProfileSurvivesNextAIReadRecommendationAndAccountRestore() throws {
        var state = AppState()
        BodyProfileEvidence.confirmBodyDescription("肩胯比例接近", in: &state.profile)
        BodyProfileEvidence.markManualConfirmation("height", in: &state.profile)
        let ai = PortraitInfo(faceShape: "圆脸", hair: "短发", hairLength: "short", body: "肩宽明显", undertone: "neutral",
                              bodySource: "ai", bodyConfidence: 0.98, bodyUserConfirmed: false, bodyUpdatedAt: "2026-12-23")
        BodyProfileEvidence.applyAIObservation(ai, to: &state.profile)
        let recommendationProfile = LegacyStylingInputAdapter.bodyProfile(from: state.profile)
        #expect(recommendationProfile?.bodyDescription == "肩胯比例接近")
        #expect(recommendationProfile?.bodyDescriptionSource == BodyEvidenceSource.manualConfirmed.rawValue)
        let restored = try JSONDecoder().decode(AppState.self, from: JSONEncoder().encode(state))
        #expect(restored.profile.bodyDescription == "肩胯比例接近")
        #expect(restored.profile.bodyEvidence["height"]?.source == .manualConfirmed)
        #expect(LegacyStylingInputAdapter.bodyProfile(from: restored.profile)?.bodyDescription == "肩胯比例接近")
    }

    @Test func removedStyleLinesAndExplicitBoundariesSurviveAccountRestore() throws {
        var state = AppState()
        state.removedStyleDNALines = ["错误的穿搭判断"]
        state.userStyleBoundaries = ["不接受裙子"]
        let restored = try JSONDecoder().decode(AppState.self, from: JSONEncoder().encode(state))
        #expect(restored.removedStyleDNALines == ["错误的穿搭判断"])
        #expect(restored.userStyleBoundaries == ["不接受裙子"])
        let dna = StyleDNA(summary: [], signatures: ["错误的穿搭判断"], keep: [],
                           likedDirections: ["错误的穿搭判断"], never: [], palette: [],
                           families: [], growth: [], updated: "2026-12-23", sources: 1)
        let merged = StyleDNA.mergingStable(current: dna.applyingUserRemovals(Set(restored.removedStyleDNALines)),
            incoming: dna, ownPhotoCount: 1, likedReferenceCount: 1)
            .applyingUserRemovals(Set(restored.removedStyleDNALines))
        #expect(!merged.signatures.contains("错误的穿搭判断"))
        #expect(merged.likedDirections?.contains("错误的穿搭判断") != true)
    }


    @Test func legacyAppStateWithoutNewOptionalConsentFieldsStillDecodes() throws {
        let legacy = Data(#"{"onboarded":true,"items":[],"logs":[],"plans":{},"profile":{}}"#.utf8)
        let restored = try JSONDecoder().decode(AppState.self, from: legacy)
        #expect(restored.onboarded)
        #expect(restored.journalConsent == nil)
        #expect(restored.portraitConsent == nil)
        #expect(restored.photoConsent == nil)
        #expect(restored.pendingPortraitJournalEntryId == nil)
    }

    private actor DownloadSpy: CloudSync.ImageDownloading {
        private(set) var requests: [CloudSync.ImageRequest] = []
        func download(_ request: CloudSync.ImageRequest) async throws -> Data {
            requests.append(request)
            return Data([0xFF, 0xD8, 0xFF, 0x00])
        }
    }

    @Test func cloudSyncApplyRestoresDownloadedPhotosAndPreservesConfirmedProfileRevocationsAndEvidence() async throws {
        let store = SofuStore()
        store.state = AppState()
        let account = AccountStore()
        let downloadedName = "body-12345678-1234-1234-1234-123456789abc.jpg"
        let snapshotName = "body-abcdef12-1234-1234-1234-123456789abc.jpg"
        var remote = AppState()
        remote.aiConsent = true
        remote.curatorConsent = false
        remote.photoConsent = true
        remote.portraitConsent = false
        remote.journalConsent = true
        remote.pendingPortrait = PortraitInfo(
            faceShape: "圆脸", hair: "短发", hairLength: "short", body: "待确认的肖像变化",
            undertone: "neutral", bodySource: "ai", bodyConfidence: 0.8,
            bodyUserConfirmed: false, bodyUpdatedAt: "2026-12-23"
        )
        remote.pendingPortraitPhoto = "file:\(downloadedName)"
        remote.pendingPortraitJournalEntryId = "pending-journal-entry"
        remote.profile.bodyPhotos = ["file:\(snapshotName)"]
        remote.profile.measured = ["height", "bust"]
        remote.profile.height = 178
        remote.profile.bust = 96
        remote.profile.bodyEvidence["height"] = BodyFieldEvidence(
            source: .manualConfirmed, confidence: 1, userConfirmed: true, updatedAt: "2026-12-23"
        )
        remote.profile.bodyEvidence["bust"] = BodyFieldEvidence(
            source: .manualConfirmed, confidence: 1, userConfirmed: true, updatedAt: "2026-12-23"
        )
        remote.profile.bodyDescription = "本人手动确认：肩胯比例接近"
        remote.profile.bodyDescriptionSource = BodyEvidenceSource.manualConfirmed.rawValue
        remote.profile.bodyDescriptionConfidence = 1
        remote.profile.bodyDescriptionConfirmed = true
        remote.profile.bodyDescriptionUpdatedAt = "2026-12-23"
        remote.removedStyleDNALines = ["错误的穿搭判断"]
        remote.userStyleBoundaries = ["不接受裙子"]
        remote.styleDNA = StyleDNA(
            summary: [], signatures: [], keep: [], likedDirections: ["复古西装"],
            never: [], palette: [], families: [], growth: ["尝试宽肩西装"],
            updated: "2026-12-23", sources: 1,
            sourceBreakdown: [StyleEvidenceSource(kind: "liked_reference", count: 1, updated: "2026-12-23")]
        )
        remote.profile.preferredStyleTags = [
            StyleTagEvidence(date: "2026-12-20", source: "photo", scene: "work",
                tags: StyleTagSet(styles: ["干练"]), photoRef: "file:\(snapshotName)"),
            StyleTagEvidence(date: "2026-12-21", source: "journal", scene: "weekend",
                tags: StyleTagSet(styles: ["复古"]), journalEntryID: "journal-entry-42")
        ]
        let snapshot = VaultSnapshot(
            meta: VaultMeta(version: 42, updatedAt: 1_798_000_000_000,
                            deviceId: "remote-device", bytes: CloudSync.encode(remote).count),
            data: CloudSync.encode(remote)
        )
        let spy = DownloadSpy()
        let cloud = CloudSync(store: store, account: account, imageDownloader: spy)

        try await cloud.apply(snapshot, uid: "cloud-restore-test", token: "test-token", showProgress: false)

        let requests = await spy.requests
        #expect(requests.count == 2)
        #expect(requests.allSatisfy { $0.token == "test-token" })
        #expect(Set(requests.map(\.name)) == Set([downloadedName, snapshotName]))
        #expect(store.state.profile.measured == ["height", "bust"])
        #expect(store.state.profile.height == 178)
        #expect(store.state.profile.bust == 96)
        #expect(store.state.profile.bodyEvidence["height"]?.source == .manualConfirmed)
        #expect(store.state.profile.bodyEvidence["bust"]?.userConfirmed == true)
        #expect(store.state.profile.bodyDescription == "本人手动确认：肩胯比例接近")
        #expect(store.state.profile.bodyDescriptionSource == BodyEvidenceSource.manualConfirmed.rawValue)
        #expect(store.state.profile.bodyDescriptionConfirmed == true)
        #expect(store.state.removedStyleDNALines == ["错误的穿搭判断"])
        #expect(store.state.userStyleBoundaries == ["不接受裙子"])
        #expect(store.state.aiConsent == true)
        #expect(store.state.curatorConsent == false)
        #expect(store.state.photoConsent == true)
        #expect(store.state.portraitConsent == false)
        #expect(store.state.journalConsent == true)
        #expect(store.state.pendingPortrait?.body == "待确认的肖像变化")
        #expect(store.state.pendingPortraitPhoto == "file:\(downloadedName)")
        #expect(store.state.pendingPortraitJournalEntryId == "pending-journal-entry")
        #expect(store.state.profile.bodyPhotos == ["file:\(snapshotName)"])
        #expect(store.state.profile.preferredStyleTags?.contains(where: { $0.photoRef == "file:\(snapshotName)" }) == true)
        #expect(store.state.profile.preferredStyleTags?.contains(where: { $0.journalEntryID == "journal-entry-42" }) == true)
        #expect(store.state.styleDNA?.likedDirections == ["复古西装"])
        #expect(store.state.styleDNA?.growth == ["尝试宽肩西装"])
        for name in [downloadedName, snapshotName] {
            let url = URL.documentsDirectory.appending(path: name)
            #expect(FileManager.default.fileExists(atPath: url.path()))
            let bytes = try Data(contentsOf: url)
            #expect(bytes == Data([0xFF, 0xD8, 0xFF, 0x00]))
            try? FileManager.default.removeItem(at: url)
        }
    }

    @Test func cloudSyncWholeSnapshotPreservesIndependentConsentAndPendingJournalState() throws {
        var state = AppState()
        state.aiConsent = true
        state.curatorConsent = false
        state.photoConsent = true
        state.portraitConsent = false
        state.journalConsent = true
        state.pendingPortraitJournalEntryId = "journal-entry-42"
        state.pendingPortraitPhoto = "file:body-test.jpg"
        state.profile.bodyPhotos = ["file:body-a.jpg", "file:body-b.jpg"]
        state.profile.measured = ["height"]
        state.profile.bodyEvidence["height"] = BodyFieldEvidence(
            source: .manualConfirmed, confidence: 1, userConfirmed: true, updatedAt: "2026-12-23"
        )
        state.profile.bodyDescription = "肩胯比例接近"
        state.profile.bodyDescriptionSource = BodyEvidenceSource.manualConfirmed.rawValue
        state.profile.bodyDescriptionConfidence = 1
        state.profile.bodyDescriptionConfirmed = true
        state.profile.bodyDescriptionUpdatedAt = "2026-12-23"
        state.removedStyleDNALines = ["错误的穿搭判断"]
        state.userStyleBoundaries = ["不接受裙子"]
        state.profile.preferredStyleTags = [
            StyleTagEvidence(date: "2026-12-20", source: "photo", scene: "work",
                             tags: StyleTagSet(styles: ["干练"]), photoRef: "file:body-a.jpg"),
            StyleTagEvidence(date: "2026-12-21", source: "journal", scene: "weekend",
                             tags: StyleTagSet(styles: ["复古"]), journalEntryID: "journal-entry-42")
        ]
        let snapshot = CloudSync.encode(state)
        let restored = try JSONDecoder().decode(AppState.self, from: snapshot)
        #expect(restored.aiConsent == true)
        #expect(restored.curatorConsent == false)
        #expect(restored.photoConsent == true)
        #expect(restored.portraitConsent == false)
        #expect(restored.journalConsent == true)
        #expect(restored.pendingPortraitJournalEntryId == "journal-entry-42")
        #expect(restored.pendingPortraitPhoto == "file:body-test.jpg")
        #expect(restored.profile.measured.contains("height"))
        #expect(restored.profile.bodyEvidence["height"]?.source == .manualConfirmed)
        #expect(restored.profile.bodyDescription == "肩胯比例接近")
        #expect(restored.profile.bodyDescriptionSource == BodyEvidenceSource.manualConfirmed.rawValue)
        #expect(restored.profile.bodyDescriptionConfirmed == true)
        #expect(restored.removedStyleDNALines == ["错误的穿搭判断"])
        #expect(restored.userStyleBoundaries == ["不接受裙子"])
        #expect(restored.profile.bodyPhotos == ["file:body-a.jpg", "file:body-b.jpg"])
        #expect(restored.profile.preferredStyleTags?.count == 2)
        #expect(restored.profile.preferredStyleTags?.contains(where: { $0.journalEntryID == "journal-entry-42" }) == true)
    }

    @Test func portraitAndJournalConsentRemainIndependentWhenOneIsWithdrawn() throws {
        var state = AppState()
        state.portraitConsent = false
        state.journalConsent = true
        state.photoConsent = true
        state.curatorConsent = true
        let restored = try JSONDecoder().decode(AppState.self, from: CloudSync.encode(state))
        #expect(restored.portraitConsent == false)
        #expect(restored.journalConsent == true)
        #expect(restored.photoConsent == true)
        #expect(restored.curatorConsent == true)
    }


    @Test func journalConsentWithdrawalDoesNotRevokeOtherAIConsents() {
        let store = SofuStore()
        store.state.journalConsent = true
        store.state.portraitConsent = true
        store.state.photoConsent = true
        store.state.curatorConsent = true
        store.state.aiConsent = true
        store.state.v8 = V8State()
        store.state.v8?.journalNotes["entry"] = JournalNote(praise: "不错", better: nil)
        store.setJournalConsent(false)
        #expect(store.state.journalConsent == false)
        #expect(store.state.portraitConsent == true)
        #expect(store.state.photoConsent == true)
        #expect(store.state.curatorConsent == true)
        #expect(store.state.aiConsent == true)
        #expect(store.state.v8?.journalNotes.isEmpty == true)
    }

    @Test func reEnablingPortraitConsentDoesNotRestoreDeletedAIProfileWithoutNewPhotos() {
        let store = SofuStore()
        store.state.portraitConsent = true
        store.state.profile.portraitInfo = PortraitInfo(
            faceShape: "圆脸", hair: "短发", hairLength: "short", body: "肩部明显更宽",
            undertone: "neutral", bodySource: "ai", bodyConfidence: 0.95,
            bodyUserConfirmed: false, bodyUpdatedAt: "2026-12-23"
        )
        store.state.profile.bodyDescription = "AI推测肩部明显更宽"
        store.state.profile.bodyDescriptionSource = BodyEvidenceSource.aiRecognized.rawValue
        store.state.profile.bodyPhotos = []
        store.state.styleDNA = StyleDNA(
            summary: ["AI识别的长期偏好"], signatures: ["错误风格"], keep: [],
            likedDirections: [], never: [], palette: [], families: [], growth: [],
            updated: "2026-12-23", sources: 1
        )
        let versionBeforeWithdrawal = store.state.profile.portraitVersion

        store.setPortraitConsent(false)
        #expect(store.state.profile.portraitInfo == nil)
        #expect(store.state.profile.bodyDescription == nil)
        #expect(store.state.styleDNA == nil)
        #expect(store.state.profile.portraitVersion == versionBeforeWithdrawal + 1)

        store.setPortraitConsent(true)
        #expect(store.state.profile.bodyPhotos.isEmpty)
        #expect(store.state.profile.portraitInfo == nil)
        #expect(store.state.profile.bodyDescription == nil)
        #expect(store.state.styleDNA == nil)
    }

    @Test func portraitConsentWithdrawalPreservesJournalAndReferencePermissions() {
        let store = SofuStore()
        store.state.portraitConsent = true
        store.state.journalConsent = true
        store.state.photoConsent = true
        store.state.curatorConsent = true
        store.state.aiConsent = true
        store.setPortraitConsent(false)
        #expect(store.state.portraitConsent == false)
        #expect(store.state.journalConsent == true)
        #expect(store.state.photoConsent == true)
        #expect(store.state.curatorConsent == true)
        #expect(store.state.aiConsent == true)
    }

    @Test func portraitWithdrawalRemovesOwnPhotoDNAButPreservesLikedReferencePreferencesAndData() {
        let store = SofuStore()
        store.state.portraitConsent = true
        store.state.photoConsent = true
        store.state.journalConsent = true
        store.state.curatorConsent = true
        store.state.aiConsent = true
        store.state.likePhotos = ["file:liked-reference.jpg"]
        store.state.styleDNA = StyleDNA(
            summary: ["本人照片习惯"], signatures: ["本人常穿直筒裤"], keep: ["自然廓形"],
            likedDirections: ["喜欢复古西装"], never: [], palette: ["黑"], families: [],
            growth: ["尝试宽肩西装"], updated: "2026-12-23", sources: 3,
            sourceBreakdown: [
                StyleEvidenceSource(kind: "own_photo", count: 2, updated: "2026-12-23"),
                StyleEvidenceSource(kind: "liked_reference", count: 1, updated: "2026-12-23")
            ]
        )
        store.state.profile.preferredStyleTags = [
            StyleTagEvidence(date: "2026-12-20", source: "photo", scene: "work",
                             tags: StyleTagSet(styles: ["干练"]), photoRef: "file:body-a.jpg"),
            StyleTagEvidence(date: "2026-12-21", source: "journal", scene: "weekend",
                             tags: StyleTagSet(styles: ["复古"]), journalEntryID: "journal-a")
        ]

        store.setPortraitConsent(false)

        #expect(store.state.styleDNA != nil)
        #expect(store.state.styleDNA?.summary.isEmpty == true)
        #expect(store.state.styleDNA?.signatures.isEmpty == true)
        #expect(store.state.styleDNA?.keep.isEmpty == true)
        #expect(store.state.styleDNA?.palette.isEmpty == true)
        #expect(store.state.styleDNA?.likedDirections == ["喜欢复古西装"])
        #expect(store.state.styleDNA?.growth == ["尝试宽肩西装"])
        #expect(store.state.styleDNA?.sourceBreakdown?.map(\.kind) == ["liked_reference"])
        #expect(store.state.likePhotos == ["file:liked-reference.jpg"])
        #expect(store.state.profile.preferredStyleTags?.contains(where: { $0.source == "journal" }) == true)
        #expect(store.state.profile.preferredStyleTags?.contains(where: { $0.source == "photo" }) != true)
        #expect(store.state.photoConsent == true)
        #expect(store.state.journalConsent == true)
        #expect(store.state.curatorConsent == true)
        #expect(store.state.aiConsent == true)
    }

    @Test func referencePhotoConsentWithdrawalPreservesPortraitAndJournalPermissions() {
        let store = SofuStore()
        store.state.photoConsent = true
        store.state.portraitConsent = true
        store.state.journalConsent = true
        store.state.curatorConsent = true
        store.state.aiConsent = true
        store.setPhotoConsent(false)
        #expect(store.state.photoConsent == false)
        #expect(store.state.portraitConsent == true)
        #expect(store.state.journalConsent == true)
        #expect(store.state.curatorConsent == true)
        #expect(store.state.aiConsent == true)
    }


    @MainActor @Test func explicitHardBoundaryBlocksMatchingGarmentFromRecommendationPool() async throws {
        let garments = [
            garment("white-shirt", role: .top),
            StylingGarment(id: "black-skirt", name: "黑色半身裙", role: .bottom, garmentKind: "半身裙"),
            garment("straight-trousers", role: .bottom),
            garment("sneakers", role: .shoes)
        ]
        let result = try await StylingEngine().recommend(
            garments: garments,
            preferences: StylingPreferenceProfile(styleDNANever: ["不接受裙子"]),
            request: StylingRequest(requestedLookCount: 5)
        )
        #expect(!result.candidates.isEmpty)
        #expect(result.candidates.allSatisfy { !$0.garmentIDs.contains("black-skirt") })
        #expect(result.evaluations.allSatisfy { !$0.hasHardViolation })
    }

    @MainActor @Test func explicitExcludedGarmentIsRemovedBeforeCandidateGeneration() async throws {
        let garments = [
            garment("shirt", role: .top),
            StylingGarment(id: "blocked-skirt", name: "半身裙", role: .bottom, garmentKind: "半身裙"),
            garment("trousers", role: .bottom),
            garment("shoes", role: .shoes)
        ]
        let result = try await StylingEngine().recommend(
            garments: garments,
            preferences: StylingPreferenceProfile(),
            request: StylingRequest(excludedGarmentIDs: ["blocked-skirt"], requestedLookCount: 5)
        )
        #expect(!result.candidates.isEmpty)
        #expect(result.candidates.allSatisfy { !$0.garmentIDs.contains("blocked-skirt") })
    }

    @MainActor @Test func softPreferenceDoesNotBlockMatchingGarmentFromRecommendationPool() async throws {
        let garments = [
            garment("shirt", role: .top),
            StylingGarment(id: "liked-skirt", name: "半身裙", role: .bottom, garmentKind: "半身裙")
        ]
        let result = try await StylingEngine().recommend(
            garments: garments,
            preferences: StylingPreferenceProfile(styleDNAPreferences: ["喜欢裙装"]),
            request: StylingRequest(requestedLookCount: 5)
        )
        #expect(result.candidates.contains { $0.garmentIDs.contains("liked-skirt") })
        #expect(result.evaluations.allSatisfy { !$0.hasHardViolation })
    }


    @Test func skirtBoundarySynonymsAllBlockSkirtGarmentsWithoutBlockingTrousers() {
        let skirt = StylingGarment(id: "synonym-skirt", name: "黑色半身裙", role: .bottom, garmentKind: "半身裙")
        let trousers = StylingGarment(id: "synonym-trousers", name: "黑色直筒裤", role: .bottom, garmentKind: "长裤")
        let aliases = [
            "不穿裙子", "不穿半裙", "不接受裙装", "拒绝裙装", "不要裙子",
            "不喜欢裙装", "不想穿裙装", "避免裙装", "排除裙装"
        ]

        #expect(aliases.allSatisfy {
            StylingHardConstraintChecker.matchesStyleDNANever([$0], garment: skirt)
        })
        #expect(aliases.allSatisfy {
            !StylingHardConstraintChecker.matchesStyleDNANever([$0], garment: trousers)
        })
    }



    @MainActor @Test func delayedJournalEvidenceCannotReturnAfterCalendarEntryDeletion() async throws {
        let store = SofuStore()
        let entryID = "journal-delete-race"
        let image = testPhoto()
        store.state.journalConsent = true
        store.state.personalization = true
        store.state.journal = [JournalEntry(id: entryID, date: "2026-12-20", img: "symbol:journal")]
        let existingEvidence = StyleTagEvidence(date: "2026-12-20", source: "journal", scene: "work",
            tags: StyleTagSet(styles: ["干练"]), journalEntryID: entryID)
        store.state.profile.preferredStyleTags = [existingEvidence]
        let gate = ControlledAsyncResult<StyleTagEvidence?>()
        store.journalEvidenceAnalyzer = { _, _, _ in try await gate.wait() }
        let task = Task { await store.refineStyleDNA(image, entryId: entryID) }
        try await gate.waitUntilStarted(cancelling: task)

        store.removeJournalPhoto(entryID)
        let late = StyleTagEvidence(date: "2026-12-20", source: "journal", scene: "work",
            tags: StyleTagSet(styles: ["干练"]), journalEntryID: entryID)
        await gate.resume(late)
        await task.value

        #expect(!store.state.journal.contains(where: { $0.id == entryID }))
        #expect(store.state.profile.preferredStyleTags?.contains(existingEvidence) != true)
        #expect(store.state.profile.preferredStyleTags?.contains(late) != true)
    }

    @MainActor @Test func replacingSameDayJournalPhotoClearsOldEvidenceAndRejectsLateAnalysis() async throws {
        let store = SofuStore()
        let entryID = "journal-replaced-race"
        let image = testPhoto()
        store.state.journalConsent = true
        store.state.personalization = true
        store.state.journal = [JournalEntry(id: entryID, date: "2026-12-20", img: "symbol:old")]
        let oldEvidence = StyleTagEvidence(date: "2026-12-20", source: "journal", scene: "work",
            tags: StyleTagSet(styles: ["干练"]), journalEntryID: entryID)
        store.state.profile.preferredStyleTags = [oldEvidence]
        let gate = ControlledAsyncResult<StyleTagEvidence? >()
        store.journalEvidenceAnalyzer = { _, _, _ in try await gate.wait() }
        let task = Task { await store.refineStyleDNA(image, entryId: entryID) }
        try await gate.waitUntilStarted(cancelling: task)

        // Suppress addJournalPhoto's independent background AI work, then re-enable consent
        // before releasing the stale request: only entry/photo identity can reject its result.
        store.state.journalConsent = false
        store.addJournalPhoto(image, date: DateKey.date("2026-12-20") ?? .now)
        let replacement = store.state.journal.first(where: { $0.date == "2026-12-20" })
        store.state.journalConsent = true
        let late = StyleTagEvidence(date: "2026-12-20", source: "journal", scene: "weekend",
            tags: StyleTagSet(styles: ["复古"]), journalEntryID: entryID)
        await gate.resume(late)
        await task.value

        #expect(replacement != nil)
        #expect(replacement?.id != entryID)
        #expect(store.state.profile.preferredStyleTags?.contains(oldEvidence) != true)
        #expect(store.state.profile.preferredStyleTags?.contains(late) != true)
    }



    @MainActor @Test func delayedJournalPraiseCannotReturnAfterCalendarEntryDeletion() async throws {
        let store = SofuStore()
        let entryID = "journal-praise-delete-race"
        let image = testPhoto()
        store.state.journalConsent = true
        store.state.journal = [JournalEntry(id: entryID, date: "2026-12-20", img: "symbol:journal")]
        let oldNote = JournalNote(praise: "旧点评", better: nil)
        store.v8.journalNotes[entryID] = oldNote
        let gate = ControlledAsyncResult<JournalNote?>()
        store.journalPraiseAnalyzer = { _, _, _, _ in try await gate.wait() }
        let task = Task { await store.readJournalPhoto(image, entryId: entryID, date: "2026-12-20") }
        try await gate.waitUntilStarted(cancelling: task)

        store.removeJournalPhoto(entryID)
        store.state.journalConsent = true
        let lateNote = JournalNote(praise: "迟到点评", better: nil)
        await gate.resume(lateNote)
        await task.value

        #expect(!store.state.journal.contains(where: { $0.id == entryID }))
        #expect(store.v8.journalNotes[entryID] == nil)
        #expect(!store.v8.praises.contains(where: { $0.text == lateNote.praise }))
    }

    @MainActor @Test func delayedJournalPraiseCannotAttachToSameDayReplacementPhoto() async throws {
        let store = SofuStore()
        let entryID = "journal-praise-replace-race"
        let image = testPhoto()
        store.state.journalConsent = true
        store.state.journal = [JournalEntry(id: entryID, date: "2026-12-20", img: "symbol:old-photo")]
        let oldNote = JournalNote(praise: "旧照片点评", better: nil)
        store.v8.journalNotes[entryID] = oldNote
        let gate = ControlledAsyncResult<JournalNote?>()
        store.journalPraiseAnalyzer = { _, _, _, _ in try await gate.wait() }
        let task = Task { await store.readJournalPhoto(image, entryId: entryID, date: "2026-12-20") }
        try await gate.waitUntilStarted(cancelling: task)

        // Suppress only the replacement's independently scheduled AI work, then restore consent
        // before releasing the old request so identity, not permission, rejects its late result.
        store.state.journalConsent = false
        store.addJournalPhoto(image, date: DateKey.date("2026-12-20") ?? .now)
        let replacement = store.state.journal.first(where: { $0.date == "2026-12-20" })
        store.state.journalConsent = true
        let lateNote = JournalNote(praise: "旧照片迟到点评", better: nil)
        await gate.resume(lateNote)
        await task.value

        #expect(replacement != nil)
        #expect(replacement?.id != entryID)
        #expect(store.v8.journalNotes[entryID] == nil)
        #expect(!store.v8.praises.contains(where: { $0.text == lateNote.praise }))
    }

    @MainActor @Test func portraitConsentWithdrawalRejectsControlledLateAIResponse() async throws {
        let store = SofuStore()
        let photo = testPhoto()
        guard let ref = SofuStore.saveImage(photo, prefix: "body") else {
            Issue.record("Could not save controlled portrait test photo")
            return
        }
        store.state.portraitConsent = true
        store.state.profile.bodyPhotos = [ref]
        let gate = ControlledAsyncResult<PortraitInfo>()
        store.portraitAnalyzer = { _ in try await gate.wait() }

        let task = Task { await store.analyzePortrait() }
        try await gate.waitUntilStarted(cancelling: task)
        let versionAtRequest = store.state.profile.portraitVersion

        store.setPortraitConsent(false)
        #expect(store.state.profile.portraitVersion == versionAtRequest + 1)
        #expect(store.state.profile.bodyPhotos.isEmpty)
        #expect(store.state.profile.portraitInfo == nil)

        await gate.resume(PortraitInfo(
            faceShape: "圆脸", hair: "短发", hairLength: "short", body: "肩宽明显",
            undertone: "neutral", bodySource: "ai", bodyConfidence: 0.95,
            bodyUserConfirmed: false, bodyUpdatedAt: "2026-12-23"
        ))
        await task.value

        #expect(store.state.portraitConsent == false)
        #expect(store.state.profile.portraitInfo == nil)
        #expect(store.state.profile.bodyPhotos.isEmpty)
        #expect(store.analyzingPortrait == false)
    }



    @MainActor @Test func cloudApplyAcrossDevicesPreservesConfirmedProfileRevocationsAndExistingPlans() async throws {
        let store = SofuStore()
        let today = store.todayKey
        let account = AccountStore()
        var remote = AppState()
        remote.onboarded = true
        remote.aiConsent = false
        remote.curatorConsent = false
        remote.photoConsent = true
        remote.portraitConsent = false
        remote.journalConsent = true
        remote.profile.reminderOn = true
        remote.profile.height = 178
        remote.profile.bust = 96
        remote.profile.measured = ["height", "bust"]
        remote.profile.bodyEvidence["height"] = BodyFieldEvidence(
            source: .manualConfirmed, confidence: 1, userConfirmed: true, updatedAt: "2026-12-23"
        )
        remote.profile.bodyDescription = "本人确认：肩胯比例接近"
        remote.profile.bodyDescriptionSource = BodyEvidenceSource.manualConfirmed.rawValue
        remote.profile.bodyDescriptionConfidence = 1
        remote.profile.bodyDescriptionConfirmed = true
        remote.profile.bodyDescriptionUpdatedAt = "2026-12-23"
        remote.removedStyleDNALines = ["已删除的错误标签"]
        remote.userStyleBoundaries = ["不接受裙子"]
        remote.profile.preferredStyleTags = [
            StyleTagEvidence(date: today, source: "journal", scene: "work",
                tags: StyleTagSet(styles: ["干练"]), journalEntryID: "retained-journal"),
            StyleTagEvidence(date: today, source: "photo", scene: "weekend",
                tags: StyleTagSet(styles: ["复古"]), photoRef: "file:retained-photo.jpg")
        ]
        let todayPlan = DayPlan(date: today, occasion: .casual, baseItemIds: ["today-original"])
        let display = DateKey.string(DateKey.tomorrow)
        let displayPlan = DayPlan(date: display, occasion: .business, baseItemIds: ["display-original"])
        remote.plans[today] = todayPlan
        remote.plans[display] = displayPlan
        let data = CloudSync.encode(remote)
        let snapshot = VaultSnapshot(
            meta: VaultMeta(version: 51, updatedAt: 1_798_000_000_000,
                deviceId: "another-device", bytes: data.count),
            data: data
        )
        let cloud = CloudSync(store: store, account: account, imageDownloader: DownloadSpy())

        try await cloud.apply(snapshot, uid: "cross-device-boundary-test", token: "test-token", showProgress: false)

        #expect(store.state.profile.height == 178)
        #expect(store.state.profile.bust == 96)
        #expect(store.state.profile.measured == ["height", "bust"])
        #expect(store.state.profile.bodyEvidence["height"]?.source == .manualConfirmed)
        #expect(store.state.profile.bodyDescription == "本人确认：肩胯比例接近")
        #expect(store.state.profile.bodyDescriptionConfirmed == true)
        #expect(store.state.removedStyleDNALines == ["已删除的错误标签"])
        #expect(store.state.userStyleBoundaries == ["不接受裙子"])
        #expect(store.state.aiConsent == false)
        #expect(store.state.curatorConsent == false)
        #expect(store.state.photoConsent == true)
        #expect(store.state.portraitConsent == false)
        #expect(store.state.journalConsent == true)
        #expect(store.state.profile.preferredStyleTags?.contains(where: { $0.journalEntryID == "retained-journal" }) == true)
        #expect(store.state.profile.preferredStyleTags?.contains(where: { $0.photoRef == "file:retained-photo.jpg" }) == true)
        #expect(store.state.plans[today]?.baseItemIds == ["today-original"])
        #expect(store.state.plans[display]?.baseItemIds == ["display-original"])
        // Notification permission is device-local; CloudSync.apply intentionally disables it on a new device.
        #expect(store.state.profile.reminderOn == false)
    }

    @MainActor @Test func legacySnapshotDefaultsDoNotEraseManualProfileOrCreateOverwritingPlans() throws {
        var original = AppState()
        original.onboarded = true
        original.profile.height = 181
        original.profile.bust = 98
        original.profile.measured = ["height", "bust"]
        original.profile.bodyEvidence["height"] = BodyFieldEvidence(
            source: .manualConfirmed, confidence: 1, userConfirmed: true, updatedAt: "2026-12-20"
        )
        original.profile.bodyDescription = "本人确认的肩胯比例"
        original.profile.bodyDescriptionSource = BodyEvidenceSource.manualConfirmed.rawValue
        original.profile.bodyDescriptionConfirmed = true
        let store = SofuStore()
        let key = store.todayKey
        original.plans[key] = DayPlan(date: key, occasion: .casual, baseItemIds: ["legacy-plan"])

        var object = try #require(JSONSerialization.jsonObject(with: JSONEncoder().encode(original)) as? [String: Any])
        object.removeValue(forKey: "journalConsent")
        object.removeValue(forKey: "portraitConsent")
        object.removeValue(forKey: "photoConsent")
        object.removeValue(forKey: "removedStyleDNALines")
        object.removeValue(forKey: "userStyleBoundaries")
        let legacyData = try JSONSerialization.data(withJSONObject: object)
        let decoded = try JSONDecoder().decode(AppState.self, from: legacyData)

        store.state = decoded
        store.migrateLoaded()
        store.ensurePlan()

        #expect(store.state.journalConsent == nil)
        #expect(store.state.portraitConsent == nil)
        #expect(store.state.photoConsent == nil)
        #expect(store.state.removedStyleDNALines.isEmpty)
        #expect(store.state.userStyleBoundaries.isEmpty)
        #expect(store.state.profile.height == 181)
        #expect(store.state.profile.bust == 98)
        #expect(store.state.profile.measured == ["height", "bust"])
        #expect(store.state.profile.bodyEvidence["height"]?.source == .manualConfirmed)
        #expect(store.state.profile.bodyDescription == "本人确认的肩胯比例")
        #expect(store.state.profile.bodyDescriptionConfirmed == true)
        #expect(store.state.plans[key]?.baseItemIds == ["legacy-plan"])
    }


}