import Foundation
import Testing
@testable import StylingCore

struct StylingCoreTests {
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

    private func legacyWardrobeItem(_ id: String, slot: Slot = .top, owned: Bool = true) -> Item {
        Item(id: id, name: id, slot: slot, color: "#8B7355", colorName: "棕色",
            tone: .warm, isAccent: false, style: [], tags: [], formality: 3,
            minTemp: 5, maxTemp: 25, owned: owned, img: "symbol:tshirt")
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

    @Test func legacyItemAdapterMapsClothingStatusToAvailability() {
        var item = Item(id: "status-item", name: "状态测试上衣", slot: .top, color: "#FFFFFF", colorName: "白", tone: .warm, isAccent: false, style: [], tags: [], formality: 2, minTemp: 0, maxTemp: 0, owned: true, img: "status")
        item.status = .dirty
        #expect(LegacyItemAdapter.project(item).availability == .dirty)
        item.status = .washing
        #expect(LegacyItemAdapter.project(item).availability == .washing)
        item.status = .stored
        #expect(LegacyItemAdapter.project(item).availability == .stored)
        item.status = .clean
        #expect(LegacyItemAdapter.project(item).availability == .available)
    }

    @Test func singleBatchManualAndWishlistEntriesShareTheLegacyItemContract() {
        var singlePhoto = legacyWardrobeItem("single-photo")
        singlePhoto.source = "拍照识别"

        var batchFirst = legacyWardrobeItem("batch-first")
        batchFirst.source = "拍照识别"
        var batchSecond = legacyWardrobeItem("batch-second")
        batchSecond.source = "拍照识别"

        var manual = legacyWardrobeItem("manual-entry")
        manual.source = "手动"

        var wishlist = legacyWardrobeItem("wishlist-entry", owned: false)
        wishlist.source = "商品链接"

        let entries = [singlePhoto, batchFirst, batchSecond, manual, wishlist]
        let snapshot = LegacyItemAdapter.snapshot(entries)

        #expect(Set(entries.map(\.id)).count == entries.count)
        #expect(snapshot.totalCount == 5)
        #expect(snapshot.ownedCount == 4)
        #expect(snapshot.wishlistCount == 1)
        #expect(snapshot.candidatePool.map(\.id).sorted() == ["batch-first", "batch-second", "manual-entry", "single-photo"])
        #expect(entries.first(where: { $0.id == "manual-entry" })?.source == "手动")
        #expect(entries.first(where: { $0.id == "wishlist-entry" })?.owned == false)
    }

    @Test func confirmingAnUncertainAttributeMakesTheExistingItemEligibleAgain() async throws {
        var top = legacyWardrobeItem("confirmed-top")
        top.style = ["Cleanfit"]
        top.fit = "loose"
        top.unconfirmedAttributes = ["fit"]
        #expect(LegacyItemAdapter.project(top).fit == nil)

        // This models the persisted Item after the user changes/confirms that exact field.
        top.unconfirmedAttributes = nil
        let projectedTop = LegacyItemAdapter.project(top)
        var bottomItem = legacyWardrobeItem("confirmed-bottom", slot: .bottom)
        bottomItem.style = ["Cleanfit"]
        let bottom = LegacyItemAdapter.project(bottomItem)
        #expect(projectedTop.fit == "loose")
        #expect(projectedTop.isCategoryKnown)

        let candidates = try await StylingCandidateGenerator(maximumCandidates: 40).generate(
            garments: [projectedTop, bottom],
            preferences: StylingPreferenceProfile(preferredStyleFamilies: ["Cleanfit"]),
            body: nil,
            request: request(),
            principles: []
        )
        #expect(!candidates.isEmpty)
        #expect(candidates.contains { $0.garmentIDs.contains("confirmed-top") && $0.garmentIDs.contains("confirmed-bottom") })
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
        var clean = Item(id: "clean", name: "clean", slot: .top, color: "#8B7355", colorName: "棕", tone: .warm, isAccent: false, style: [], tags: [], formality: 3, minTemp: 5, maxTemp: 25, owned: true, img: "clean")
        var wish = Item(id: "wish", name: "wish", slot: .top, color: "#8B7355", colorName: "棕", tone: .warm, isAccent: false, style: [], tags: [], formality: 3, minTemp: 5, maxTemp: 25, owned: false, img: "wish")
        var dirty = Item(id: "dirty", name: "dirty", slot: .top, color: "#8B7355", colorName: "棕", tone: .warm, isAccent: false, style: [], tags: [], formality: 3, minTemp: 5, maxTemp: 25, owned: true, img: "dirty")
        var washing = Item(id: "washing", name: "washing", slot: .top, color: "#8B7355", colorName: "棕", tone: .warm, isAccent: false, style: [], tags: [], formality: 3, minTemp: 5, maxTemp: 25, owned: true, img: "washing")
        var stored = Item(id: "stored", name: "stored", slot: .top, color: "#8B7355", colorName: "棕", tone: .warm, isAccent: false, style: [], tags: [], formality: 3, minTemp: 5, maxTemp: 25, owned: true, img: "stored")
        var muted = Item(id: "muted", name: "muted", slot: .top, color: "#8B7355", colorName: "棕", tone: .warm, isAccent: false, style: [], tags: [], formality: 3, minTemp: 5, maxTemp: 25, owned: true, img: "muted")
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

    @Test func unconfirmedOnePieceTagDoesNotOverrideSlotDerivedRoleOrCategoryGate() {
        var item = legacyWardrobeItem("unconfirmed-onepiece-tag", slot: .top)
        item.tags = ["onepiece"]
        item.unconfirmedAttributes = ["tags"]

        let projected = LegacyItemAdapter.project(item)
        #expect(projected.role == .top)
        #expect(projected.legacyTags == nil)
        #expect(!projected.isCategoryKnown)
        #expect(LegacyItemAdapter.snapshot([item]).candidatePool.isEmpty)
    }

    @Test func confirmedOnePieceTagRemainsAuthoritative() {
        var item = legacyWardrobeItem("confirmed-onepiece-tag", slot: .top)
        item.tags = ["onepiece"]
        item.unconfirmedAttributes = []

        let projected = LegacyItemAdapter.project(item)
        #expect(projected.role == .onePiece)
        #expect(projected.isCategoryKnown)
        #expect(LegacyItemAdapter.snapshot([item]).candidatePool.map(\.id) == ["confirmed-onepiece-tag"])
    }

    @Test func legacyItemAdapterPreservesPerItemTaste() {
        var item = Item(id: "taste-item", name: "棕色针织上衣", slot: .top, color: "#8B4513", colorName: "棕", tone: .warm, isAccent: false, style: [], tags: [], formality: 2, minTemp: 0, maxTemp: 0, owned: true, img: "taste-item")
        let taste = ItemTaste(silhouette: 0.45, formality: 0.2, ornament: -0.1, energy: 0.3,
            color: "earth", texture: "natural", culture: "japanese", era: "contemporary")
        item.taste = taste
        let projected = LegacyItemAdapter.project(item)
        #expect(projected.taste == taste)
    }

    @Test func styleDNAAdapterPreservesNeverKeepAndGrowth() {
        let dna = StyleDNA(summary: ["常穿自然宽松的日常衣物"], signatures: ["偏爱直筒裤"],
            keep: ["保留宽松轮廓"], never: ["不穿裙子", "不穿高跟鞋"], palette: ["黑", "米色"],
            families: [FamilyWeight(id: "Cityboy", weight: 0.8)], growth: ["尝试轻薄叠穿"],
            updated: "2026-12-22", sources: 4,
            sourceBreakdown: [StyleEvidenceSource(kind: "own_photo", count: 4, updated: "2026-12-22")])
        let preferences = LegacyStylingInputAdapter.preferences(profile: Profile(), dna: dna)
        #expect(preferences.styleDNANever == ["不穿裙子", "不穿高跟鞋"])
        #expect(preferences.styleDNAKeep == ["保留宽松轮廓"])
        #expect(preferences.styleDNAGrowth == ["尝试轻薄叠穿"])
        #expect(preferences.likedColors == ["黑", "米色"])
        #expect(preferences.preferredStyleFamilies.contains("Cityboy"))
    }

    @Test func bodyAdapterUsesConfirmedLegAndArmMeasurements() {
        var profile = Profile()
        profile.height = 170; profile.legLengthCm = 98; profile.armLengthCm = 50
        let body = LegacyStylingInputAdapter.bodyProfile(from: profile)
        #expect(body?.preferredEmphasis.contains("measured_leg_proportion:short") == true)
        #expect(body?.preferredEmphasis.contains("measured_arm_proportion:short") == true)
        #expect(body?.confidence ?? 0 > 0.5)
    }

    @Test func neverRuleRejectsOnlyMatchingSkirtGarment() {
        let skirt = StylingGarment(id: "skirt", name: "黑色半身裙", role: .bottom)
        let trousers = StylingGarment(id: "trousers", name: "黑色直筒裤", role: .bottom)
        let preferences = StylingPreferenceProfile(styleDNANever: ["不穿裙子"])
        let a = StylingHardConstraintChecker.inspect(StylingCandidate(garmentIDs: ["skirt"], styleDirection: "日常"),
            garments: [skirt], preferences: preferences, request: StylingRequest())
        let b = StylingHardConstraintChecker.inspect(StylingCandidate(garmentIDs: ["trousers"], styleDirection: "日常"),
            garments: [trousers], preferences: preferences, request: StylingRequest())
        #expect(a.contains { $0.code == "style_dna_never" && $0.severity == .hard })
        #expect(!b.contains { $0.code == "style_dna_never" })
    }

    @Test func lifestyleAdapterPreservesCommuteOutdoorAndWindUnits() {
        let city = City(sky: "小雨", feelsLike: 10, humidity: 80, wind: 4, isUnknown: false)
        let input = FiveInput(items: [], occasion: .casual, intent: .relaxed, city: city,
            ctx: SixContext(occasion: .casual, intent: .relaxed, height: nil, bust: nil, waist: nil, hips: nil, coldest: nil),
            anchors: [], dateKey: "2026-12-22")
        let request = LegacyStylingInputAdapter.request(from: input, commuteMode: "publicTransit",
            commuteLength: "45分钟", outdoorTime: "户外步行30分钟")
        #expect(request.lifestyle.commuteMode == .publicTransit)
        #expect(request.lifestyle.activityLevel == .outdoorActivity)
        #expect(request.lifestyle.expectedOutdoorExposureMinutes == 30)
        #expect(request.lifestyle.weather.windForceBeaufort == 4)
        #expect(request.lifestyle.weather.windSpeedKPH == nil)
        #expect(request.lifestyle.weather.isRaining == true)
    }

    @Test func existingTasteCoordinatesReachStylingPreferences() {
        let taste = TasteProfile(
            scalars: ["silhouette": 0.65, "formality": -0.2],
            cats: ["color": ["earth": 4.0, "achromatic": 2.0], "texture": ["natural": 3.0]],
            signals: 8
        )
        let preferences = LegacyStylingInputAdapter.preferences(profile: Profile(), taste: taste)
        #expect(preferences.tasteScalars?["silhouette"] == 0.65)
        #expect(preferences.tasteCategories?["color"]?["earth"] == 4.0)
        #expect(preferences.tasteSignals == 8)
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

    @Test func anchorEvidenceIgnoresUnconfirmedGarmentFactsAndKeepsLegacyPayload() {
        let anchor = InspirationAnchor(id: "anchor-confirmation-gate", anchorHash: nil, gender: nil,
            category: "合成锚点", scene: ["日常"], bodyType: nil,
            designParams: ["colorStrategy": "analogous", "palette": "棕、驼",
                "materialTendency": "structured", "fitType": "上宽松+下直筒", "formalityLevel": "3", "styleId": "minimal"],
            slots: [], tips: "合成测试")
        let principles = LegacyStylingInputAdapter.principles(from: [anchor])
        func ev(_ key: String, _ id: String) -> StylingAttributeEvidence {
            StylingAttributeEvidence(attribute: key, source: "ai", confirmationState: "ai_unconfirmed", confidence: 0, originalItemID: id)
        }
        var top = StylingGarment(id: "anchor-top", name: "宽松棕色上衣", role: .top,
            colorHex: "#D2691E", colorFamily: "棕", colorTone: "warm", styleCues: ["minimal"],
            fit: "loose", fabric: "棉", materialFeel: "crisp", structure: "crisp", formality: 4)
        top.fieldEvidence = ["color": ev("color", top.id), "fit": ev("fit", top.id), "fabric": ev("fabric", top.id),
            "materialFeel": ev("materialFeel", top.id), "structure": ev("structure", top.id),
            "formality": ev("formality", top.id), "style": ev("style", top.id)]
        var bottom = StylingGarment(id: "anchor-bottom", name: "直筒驼色下装", role: .bottom,
            colorHex: "#8B4513", colorFamily: "驼", colorTone: "warm", silhouette: "straight",
            fit: "loose", fabric: "羊毛", legacyTags: ["minimal"], waistRise: "high", structure: "crisp", formality: 4)
        bottom.fieldEvidence = ["color": ev("color", bottom.id), "silhouette": ev("silhouette", bottom.id),
            "fit": ev("fit", bottom.id), "waistRise": ev("waistRise", bottom.id), "fabric": ev("fabric", bottom.id),
            "structure": ev("structure", bottom.id), "formality": ev("formality", bottom.id), "tags": ev("tags", bottom.id)]
        let blocked = StylingAnchorEvaluator.evidence(for: principles,
            candidate: StylingCandidate(garmentIDs: [top.id, bottom.id], styleDirection: "日常"),
            garments: [top, bottom], preferences: StylingPreferenceProfile())
        let legacy = StylingAnchorEvaluator.evidence(for: principles,
            candidate: StylingCandidate(garmentIDs: [top.id, bottom.id], styleDirection: "日常"),
            garments: [
                StylingGarment(id: top.id, name: top.name, role: .top, colorHex: top.colorHex, colorFamily: top.colorFamily,
                    colorTone: top.colorTone, styleCues: top.styleCues, fit: top.fit, fabric: top.fabric,
                    materialFeel: top.materialFeel, structure: top.structure, formality: top.formality),
                StylingGarment(id: bottom.id, name: bottom.name, role: .bottom, colorHex: bottom.colorHex,
                    colorFamily: bottom.colorFamily, colorTone: bottom.colorTone, silhouette: bottom.silhouette,
                    fit: bottom.fit, fabric: bottom.fabric, legacyTags: bottom.legacyTags, waistRise: bottom.waistRise,
                    structure: bottom.structure, formality: bottom.formality)
            ], preferences: StylingPreferenceProfile())
        #expect(blocked.isEmpty)
        #expect(!legacy.isEmpty)
    }

    @Test func unconfirmedLegacyAnchorRelationshipFactsDoNotChangeEvaluation() async throws {
        let principle = StylePrinciple(id: "legacy-anchor-confirmation", family: "松弛周末", visualPrinciples: [],
            silhouetteRelationships: ["silhouette:上松下紧"], colorRelationships: ["colorStrategy:analogous"],
            materialRelationships: ["materialTendency:structured"], everydayTranslation: "合成测试", expression: .understated)
        func ev(_ key: String, _ id: String) -> StylingAttributeEvidence {
            StylingAttributeEvidence(attribute: key, source: "ai", confirmationState: "ai_unconfirmed", confidence: 0, originalItemID: id)
        }
        var top = StylingGarment(id: "legacy-anchor-top", name: "宽松棕色衬衫", role: .top,
            colorHex: "#D2691E", colorFamily: "棕", styleCues: ["日常"], fit: "loose",
            fabric: "棉", legacyTags: ["棕"], structure: "crisp")
        top.colorTone = "warm"
        top.length = "short"
        top.materialFeel = "soft"
        top.sheen = "glossy"
        top.knit = "chunky"
        top.thickness = "heavy"
        top.styleName = "minimal"
        top.fieldEvidence = ["color": ev("color", top.id), "fit": ev("fit", top.id), "length": ev("length", top.id),
            "fabric": ev("fabric", top.id), "materialFeel": ev("materialFeel", top.id),
            "structure": ev("structure", top.id), "sheen": ev("sheen", top.id), "knit": ev("knit", top.id),
            "thickness": ev("thickness", top.id), "styleName": ev("styleName", top.id),
            "style": ev("style", top.id), "tags": ev("tags", top.id)]
        var bottom = StylingGarment(id: "legacy-anchor-bottom", name: "修身驼色长裤", role: .bottom,
            colorHex: "#8B4513", colorFamily: "驼", silhouette: "straight", fit: "slim",
            fabric: "羊毛", waistRise: "high", structure: "crisp")
        bottom.colorTone = "warm"
        bottom.legLength = "stacked"
        bottom.coatLength = "long"
        bottom.materialFeel = "structured"
        bottom.sheen = "matte"
        bottom.knit = "fine"
        bottom.thickness = "medium"
        bottom.fieldEvidence = ["color": ev("color", bottom.id), "silhouette": ev("silhouette", bottom.id),
            "fit": ev("fit", bottom.id), "fabric": ev("fabric", bottom.id), "materialFeel": ev("materialFeel", bottom.id),
            "waistRise": ev("waistRise", bottom.id), "legLength": ev("legLength", bottom.id),
            "coatLength": ev("coatLength", bottom.id), "structure": ev("structure", bottom.id),
            "sheen": ev("sheen", bottom.id), "knit": ev("knit", bottom.id), "thickness": ev("thickness", bottom.id)]
        let candidate = StylingCandidate(garmentIDs: [top.id, bottom.id], styleDirection: "松弛周末",
            principleIDs: ["legacy-anchor-confirmation"])
        let request = StylingRequest(stylePrinciples: [principle])
        let gated = try await StylingRuleEvaluator().evaluate(candidate, garments: [top, bottom],
            preferences: StylingPreferenceProfile(), body: nil, request: request)
        let legacy = try await StylingRuleEvaluator().evaluate(candidate, garments: [
            StylingGarment(id: top.id, name: top.name, role: .top),
            StylingGarment(id: bottom.id, name: bottom.name, role: .bottom)
        ], preferences: StylingPreferenceProfile(), body: nil, request: request)
        #expect(gated.dimensionScores == legacy.dimensionScores)
        #expect(gated.weightedScore == legacy.weightedScore)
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
        let preferences = LegacyStylingInputAdapter.preferences(profile: profile)
        #expect(preferences.comfortNotes.contains("avoid_lower_body_focus"))
        #expect(preferences.comfortNotes.contains("avoid_overwhelming_volume"))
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


    @Test func reusableShoesDoNotPenalizeDistinctOutfits() {
        let a = StylingCandidate(id: "a", garmentIDs: ["top1", "bottom1", "shoe"], styleDirection: "日常")
        let b = StylingCandidate(id: "b", garmentIDs: ["top2", "bottom2", "shoe"], styleDirection: "日常")
        let c = StylingCandidate(id: "c", garmentIDs: ["top3", "bottom3", "shoe2"], styleDirection: "日常")
        let evaluations = [a, b, c].map {
            StylingEvaluation(candidateID: $0.id, findings: [], dimensionScores: [], weightedScore: 80, confidence: 0.8, revisionSuggestions: [])
        }
        let ranked = StylingCandidateRanker(reusableGarmentIDs: ["shoe", "shoe2"]).rank(
            [c, b, a], evaluations: evaluations,
            request: StylingRequest(requestedLookCount: 2), weights: StylingWeights()
        )
        #expect(ranked.map(\.id) == ["a", "b"])
    }

    @Test func skippedOutfitCanReturnOnAnotherDay() async throws {
        let garments = [garment("shirt"), garment("trousers", role: .bottom), garment("shoe", role: .shoes)]
        let signature = "shirt|shoe|trousers"
        let today = try await StylingEngine().recommend(garments: garments, preferences: StylingPreferenceProfile(), request: StylingRequest(excludedOutfitSignatures: [signature]))
        let tomorrow = try await StylingEngine().recommend(garments: garments, preferences: StylingPreferenceProfile(), request: StylingRequest(recentOutfitSignatures: [signature]))
        #expect(today.candidates.isEmpty)
        #expect(tomorrow.candidates.contains { $0.signature == signature })
    }

    @Test func evaluatorScoresMaterialHarmonySeparatelyFromColor() async throws {
        let shirt = StylingGarment(id: "shirt", name: "挺括衬衫", role: .top, fabric: "棉", materialFeel: "挺括")
        let trousers = StylingGarment(id: "trousers", name: "垂坠长裤", role: .bottom, fabric: "粘胶", materialFeel: "垂坠")
        let candidate = StylingCandidate(garmentIDs: ["shirt", "trousers"], styleDirection: "日常")
        let result = try await StylingRuleEvaluator().evaluate(
            candidate, garments: [shirt, trousers],
            preferences: StylingPreferenceProfile(), body: nil, request: request()
        )
        #expect(result.dimensionScores.contains { $0.dimension == .materialHarmony })
        #expect(result.dimensionScores.contains { $0.dimension == .visualHarmony })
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

    @Test func outfitReasonOmitsUnconfirmedGarmentFacts() async throws {
        func unconfirmed(_ key: String, _ id: String) -> StylingAttributeEvidence {
            StylingAttributeEvidence(
                attribute: key, source: "ai_recognition",
                confirmationState: "ai_unconfirmed", confidence: 0, originalItemID: id
            )
        }
        var top = StylingGarment(
            id: "reason-top", name: "事实未确认的上衣", role: .top,
            colorHex: "#FF0000", colorFamily: "COLOR_SECRET",
            silhouette: "SILHOUETTE_SECRET", fit: "FIT_SECRET", length: "LENGTH_SECRET",
            fabric: "FABRIC_SECRET", materialFeel: "FEEL_SECRET"
        )
        top.fieldEvidence = [
            "fit": unconfirmed("fit", top.id),
            "silhouette": unconfirmed("silhouette", top.id),
            "length": unconfirmed("length", top.id),
            "colorName": unconfirmed("colorName", top.id),
            "fabric": unconfirmed("fabric", top.id),
            "materialFeel": unconfirmed("materialFeel", top.id)
        ]
        var bottom = StylingGarment(
            id: "reason-bottom", name: "事实未确认的下装", role: .bottom,
            colorHex: "#0000FF", colorFamily: "BOTTOM_COLOR_SECRET",
            silhouette: "BOTTOM_SHAPE_SECRET", fit: "BOTTOM_FIT_SECRET",
            length: "BOTTOM_LENGTH_SECRET",
            fabric: "BOTTOM_FABRIC_SECRET", materialFeel: "BOTTOM_FEEL_SECRET",
            waistRise: "WAIST_RISE_SECRET"
        )
        bottom.fieldEvidence = [
            "fit": unconfirmed("fit", bottom.id),
            "silhouette": unconfirmed("silhouette", bottom.id),
            "waistRise": unconfirmed("waistRise", bottom.id),
            "length": unconfirmed("length", bottom.id),
            "colorName": unconfirmed("colorName", bottom.id),
            "fabric": unconfirmed("fabric", bottom.id),
            "materialFeel": unconfirmed("materialFeel", bottom.id)
        ]

        let result = try await StylingRuleEvaluator().evaluate(
            StylingCandidate(garmentIDs: [top.id, bottom.id], styleDirection: "日常"),
            garments: [top, bottom], preferences: StylingPreferenceProfile(),
            body: nil, request: StylingRequest()
        )
        let reason = result.reason ?? ""
        for forbidden in [
            "FIT_SECRET", "SILHOUETTE_SECRET", "LENGTH_SECRET",
            "COLOR_SECRET", "FABRIC_SECRET", "FEEL_SECRET",
            "BOTTOM_FIT_SECRET", "BOTTOM_SHAPE_SECRET", "WAIST_RISE_SECRET",
            "BOTTOM_LENGTH_SECRET", "BOTTOM_COLOR_SECRET",
            "BOTTOM_FABRIC_SECRET", "BOTTOM_FEEL_SECRET"
        ] {
            #expect(!reason.contains(forbidden))
        }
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
            StylingGarment(id: "long-top", name: "长款上衣", role: .top, fit: "regular", length: "long"),
            StylingGarment(id: "low-bottom", name: "低腰长裤", role: .bottom, silhouette: "straight", waistRise: "low")
        ]
        let evaluator = StylingRuleEvaluator()
        let good = try await evaluator.evaluate(StylingCandidate(garmentIDs: ["short-top", "high-bottom"], styleDirection: "日常"),
            garments: balanced, preferences: StylingPreferenceProfile(), body: body, request: StylingRequest())
        let weak = try await evaluator.evaluate(StylingCandidate(garmentIDs: ["long-top", "low-bottom"], styleDirection: "日常"),
            garments: unbalanced, preferences: StylingPreferenceProfile(), body: body, request: StylingRequest())
        let goodScore = good.dimensionScores.first(where: { $0.dimension == .proportion })?.score ?? 0
        let weakScore = weak.dimensionScores.first(where: { $0.dimension == .proportion })?.score ?? 0
        #expect(goodScore > weakScore)
        #expect(good.dimensionScores.first(where: { $0.dimension == .proportion })?.explanation.contains("高腰直筒裤") == true)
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
        let likedScore = liked.dimensionScores.first(where: { $0.dimension == .personalStyle })?.score ?? 0
        let dislikedScore = disliked.dimensionScores.first(where: { $0.dimension == .personalStyle })?.score ?? 0
        #expect(likedScore > dislikedScore)
    }

    @Test func accessoriesDoNotDominateOccasionFormality() async throws {
        let shirt = StylingGarment(id: "shirt", name: "衬衫", role: .top, formality: 3)
        let trousers = StylingGarment(id: "trousers", name: "长裤", role: .bottom, formality: 3)
        let bag = StylingGarment(id: "bag", name: "正式手提包", role: .bag, formality: 5)
        let candidate = StylingCandidate(garmentIDs: ["shirt", "trousers", "bag"], styleDirection: "通勤")
        let structuredOccasion = StylingSceneEnvironment(
            occasion: StylingOccasionContext(name: "通勤", category: .businessMeeting)
        )
        let sceneRequest = StylingSceneEnvironmentAdapter.applying(structuredOccasion, to: request())
        let result = try await StylingRuleEvaluator().evaluate(
            candidate, garments: [shirt, trousers, bag],
            preferences: StylingPreferenceProfile(), body: nil, request: sceneRequest
        )
        let score = result.dimensionScores.first { $0.dimension == .occasionFit }
        #expect(score != nil)
        #expect((score?.score ?? 0) > 80)
    }
}


extension StylingCoreTests {
    @Test func snapshotQuarantinesDuplicateAndBlankItemIDsWithoutChangingSourceRecords() {
        let first = legacyWardrobeItem("duplicate-id")
        let second = legacyWardrobeItem("duplicate-id", slot: .bottom)
        let blank = legacyWardrobeItem("   ")
        let valid = legacyWardrobeItem("valid-id")

        let snapshot = LegacyItemAdapter.snapshot([first, second, blank, valid])

        #expect(snapshot.totalCount == 4)
        #expect(snapshot.rejectedIdentityCount == 3)
        #expect(snapshot.garments.map(\.id) == ["valid-id"])
        #expect(snapshot.candidatePool.map(\.id) == ["valid-id"])
        #expect(first.id == "duplicate-id")
        #expect(second.id == "duplicate-id")
        #expect(blank.id == "   ")
    }

    @Test func adapterHonorsRecognitionConfirmationMarkersAcrossEditableGarmentFields() {
        var item = legacyWardrobeItem("recognition-fields")
        item.color = "#FF0000"
        item.color2 = "#00FF00"
        item.colorName = "红色"
        item.fabric = "羊毛"
        item.fit = "slim"
        item.collar = "翻领"
        item.sleeve = "长袖"
        item.thickness = "厚"
        item.seasons = "冬季"
        item.occasions = "通勤"
        item.unconfirmedAttributes = ["color", "fabric", "fit", "collar", "sleeve", "thickness", "seasons", "occasions"]

        let unresolved = LegacyItemAdapter.project(item)
        #expect(unresolved.colorHex == nil)
        #expect(unresolved.secondaryColorHex == nil)
        #expect(unresolved.colorFamily == nil)
        #expect(unresolved.colorTone == nil)
        #expect(unresolved.fabric == nil)
        #expect(unresolved.fit == nil)
        #expect(unresolved.collar == nil)
        #expect(unresolved.sleeve == nil)
        #expect(unresolved.thickness == nil)
        #expect(unresolved.seasonTags.isEmpty)
        #expect(unresolved.occasionTags.isEmpty)
        #expect(unresolved.fieldConfidence["collar"] == 0)
        #expect(unresolved.fieldConfidence["sleeve"] == 0)

        item.unconfirmedAttributes = nil
        let confirmed = LegacyItemAdapter.project(item)
        #expect(confirmed.colorHex == "#FF0000")
        #expect(confirmed.secondaryColorHex == "#00FF00")
        #expect(confirmed.colorFamily == "红色")
        #expect(confirmed.fabric == "羊毛")
        #expect(confirmed.fit == "slim")
        #expect(confirmed.collar == "翻领")
        #expect(confirmed.sleeve == "长袖")
        #expect(confirmed.thickness == "厚")
        #expect(confirmed.seasonTags == ["冬季"])
        #expect(confirmed.occasionTags == ["通勤"])
    }

    @Test func candidateIDsResolveToOriginalOwnedItemsAcrossEveryWardrobeCategory() {
        let top = legacyWardrobeItem("original-top", slot: .top)
        let bottom = legacyWardrobeItem("original-bottom", slot: .bottom)
        let outer = legacyWardrobeItem("original-outer", slot: .outer)
        let shoes = legacyWardrobeItem("original-shoes", slot: .shoes)
        let bag = legacyWardrobeItem("original-bag", slot: .bag)
        let accessory = legacyWardrobeItem("original-accessory", slot: .acc)
        var dress = legacyWardrobeItem("original-dress")
        dress.tags = ["onepiece"]
        let originals = [top, bottom, outer, shoes, bag, accessory, dress]
        let candidate = StylingCandidate(garmentIDs: originals.map(\.id), styleDirection: "回溯测试")

        let resolved = LegacyStylingShadowRunner.resolveItems(for: candidate, from: originals)

        #expect(Set(resolved?.map(\.id) ?? []) == Set(originals.map(\.id)))
        #expect(resolved?.count == 7)
    }

    @Test func resolverRejectsAmbiguousDuplicateSourceIDs() {
        let owned = legacyWardrobeItem("ambiguous-id")
        let wishlistDuplicate = legacyWardrobeItem("ambiguous-id", owned: false)
        let unique = legacyWardrobeItem("unique-id")

        #expect(LegacyStylingShadowRunner.resolveItems(
            for: StylingCandidate(garmentIDs: ["ambiguous-id"], styleDirection: "测试"),
            from: [owned, wishlistDuplicate, unique]
        ) == nil)
        #expect(LegacyStylingShadowRunner.resolveItems(
            for: StylingCandidate(garmentIDs: ["unique-id"], styleDirection: "测试"),
            from: [unique]
        )?.map(\.id) == ["unique-id"])
    }

    @Test func resolverRejectsUnavailableMutedAndUnconfirmedCategoryItems() {
        var washing = legacyWardrobeItem("washing")
        washing.status = .washing
        var muted = legacyWardrobeItem("muted")
        muted.userDisliked = true
        var unconfirmed = legacyWardrobeItem("unconfirmed")
        unconfirmed.unconfirmedAttributes = ["slot"]
        let clean = legacyWardrobeItem("clean")
        let items = [washing, muted, unconfirmed, clean]

        for id in ["washing", "muted", "unconfirmed"] {
            #expect(LegacyStylingShadowRunner.resolveItems(
                for: StylingCandidate(garmentIDs: [id], styleDirection: "测试"),
                from: items
            ) == nil)
        }
        #expect(LegacyStylingShadowRunner.resolveItems(
            for: StylingCandidate(garmentIDs: ["clean"], styleDirection: "测试"),
            from: items
        )?.map(\.id) == ["clean"])
    }
}


extension StylingCoreTests {
    @Test func generatorBuildsCompleteSeparatesAndOnePieceFoundations() async throws {
        let top = garment("structure-top", role: .top)
        let bottom = garment("structure-bottom", role: .bottom)
        let dress = garment("structure-dress", role: .onePiece)
        let shoes = garment("structure-shoes", role: .shoes)

        let separates = try await StylingCandidateGenerator(maximumCandidates: 80).generate(
            garments: [top, bottom, shoes], preferences: StylingPreferenceProfile(), body: nil,
            request: StylingRequest(requestID: "separates"), principles: []
        )
        let onePiece = try await StylingCandidateGenerator(maximumCandidates: 80).generate(
            garments: [dress, shoes], preferences: StylingPreferenceProfile(), body: nil,
            request: StylingRequest(requestID: "one-piece"), principles: []
        )

        #expect(separates.contains { Set($0.garmentIDs) == Set(["structure-top", "structure-bottom", "structure-shoes"]) && $0.completeness == .complete })
        #expect(onePiece.contains { Set($0.garmentIDs) == Set(["structure-dress", "structure-shoes"]) && $0.completeness == .complete })
        #expect(onePiece.allSatisfy { !$0.garmentIDs.contains("structure-top") && !$0.garmentIDs.contains("structure-bottom") })
    }

    @Test func generatorMarksMissingFoundationAndFootwearAsPartialWithoutInventingItems() async throws {
        let top = garment("partial-top", role: .top)
        let shoe = garment("partial-shoe", role: .shoes)
        let topOnly = try await StylingCandidateGenerator(maximumCandidates: 30).generate(
            garments: [top, shoe], preferences: StylingPreferenceProfile(), body: nil,
            request: StylingRequest(requestID: "top-only"), principles: []
        )
        #expect(topOnly.contains { $0.garmentIDs.contains("partial-top") && $0.completeness == .partial && $0.missingRoles == [.bottom] })
        #expect(topOnly.allSatisfy { !$0.garmentIDs.contains("not-in-wardrobe") })

        let noShoes = try await StylingCandidateGenerator(maximumCandidates: 30).generate(
            garments: [top, garment("partial-bottom", role: .bottom)],
            preferences: StylingPreferenceProfile(), body: nil,
            request: StylingRequest(requestID: "no-shoes"), principles: []
        )
        #expect(noShoes.contains { $0.completeness == .partial && $0.missingRoles == [.shoes] })
        #expect(noShoes.allSatisfy { !$0.garmentIDs.contains("not-in-wardrobe") })
    }

    @Test func generatorAddsOuterwearBagAndAccessoriesOnlyFromOwnedPools() async throws {
        let top = garment("extras-top", role: .top)
        let bottom = garment("extras-bottom", role: .bottom)
        let shoes = garment("extras-shoes", role: .shoes)
        let outer = garment("extras-outer", role: .outerwear)
        let bag = garment("extras-bag", role: .bag)
        let accessory = garment("extras-accessory", role: .accessory)
        let candidates = try await StylingCandidateGenerator(maximumCandidates: 120).generate(
            garments: [top, bottom, shoes, outer, bag, accessory],
            preferences: StylingPreferenceProfile(), body: nil,
            request: StylingRequest(requestID: "extras"), principles: []
        )

        #expect(candidates.contains { Set($0.garmentIDs) == Set([top.id, bottom.id, shoes.id]) })
        #expect(candidates.contains { Set($0.garmentIDs) == Set([top.id, bottom.id, shoes.id, outer.id]) })
        #expect(candidates.contains { Set($0.garmentIDs) == Set([top.id, bottom.id, shoes.id, bag.id]) })
        #expect(candidates.contains { Set($0.garmentIDs) == Set([top.id, bottom.id, shoes.id, accessory.id]) })
        #expect(candidates.contains { Set($0.garmentIDs) == Set([top.id, bottom.id, shoes.id, outer.id, bag.id, accessory.id]) })
    }

    @Test func generatorSupportsExplicitThreeLayerOutfitsWithoutGuessingFromNames() async throws {
        let inner = StylingGarment(id: "layer-inner", name: "薄内搭", role: .top, legacyTags: ["内搭"])
        let middle = StylingGarment(id: "layer-middle", name: "毛衣中间层", role: .top, legacyTags: ["中间层"])
        let bottom = garment("layer-bottom", role: .bottom)
        let outer = garment("layer-outer", role: .outerwear)
        let shoes = garment("layer-shoes", role: .shoes)
        let candidates = try await StylingCandidateGenerator(maximumCandidates: 100).generate(
            garments: [inner, middle, bottom, outer, shoes],
            preferences: StylingPreferenceProfile(), body: nil,
            request: StylingRequest(requestID: "three-layer"), principles: []
        )

        #expect(candidates.contains { Set($0.garmentIDs) == Set([inner.id, middle.id, bottom.id, outer.id, shoes.id]) })
        #expect(!candidates.contains { $0.garmentIDs.contains(inner.id) && $0.garmentIDs.contains(middle.id) && $0.garmentIDs.contains("unowned-layer") })
    }

    @Test func generatorNeverCombinesDressWithSeparateFoundationOrDuplicatesRoleWithoutLayerEvidence() async throws {
        let dress = garment("invalid-dress", role: .onePiece)
        let top = garment("invalid-top", role: .top)
        let bottom = garment("invalid-bottom", role: .bottom)
        let unmarkedTop = garment("unmarked-top", role: .top)
        let shoes = garment("invalid-shoes", role: .shoes)
        let candidates = try await StylingCandidateGenerator(maximumCandidates: 120).generate(
            garments: [dress, top, bottom, unmarkedTop, shoes],
            preferences: StylingPreferenceProfile(), body: nil,
            request: StylingRequest(requestID: "no-invalid"), principles: []
        )

        #expect(candidates.allSatisfy { !($0.garmentIDs.contains(dress.id) && ($0.garmentIDs.contains(top.id) || $0.garmentIDs.contains(bottom.id))) })
        #expect(candidates.allSatisfy { $0.garmentIDs.filter { $0 == unmarkedTop.id }.count <= 1 })
        #expect(candidates.allSatisfy { Set($0.garmentIDs).count == $0.garmentIDs.count })
    }
}


extension StylingCoreTests {
    @Test func sameWardrobeSceneChangesCandidateExplorationOrder() async throws {
        let garments = [
            StylingGarment(id: "scene-light-top", name: "透气亚麻衬衫", role: .top, fabric: "亚麻", formality: 2, warmthLevel: 1, seasonTags: ["夏"]),
            StylingGarment(id: "scene-warm-top", name: "厚羊毛针织", role: .top, fabric: "羊毛", formality: 3, warmthLevel: 5, seasonTags: ["冬"]),
            StylingGarment(id: "scene-bottom", name: "长裤", role: .bottom, formality: 2),
            StylingGarment(id: "scene-shoe", name: "日常鞋", role: .shoes, formality: 2)
        ]
        let generator = StylingCandidateGenerator(maximumCandidates: 80)
        let hot = try await generator.generate(
            garments: garments, preferences: StylingPreferenceProfile(), body: nil,
            request: StylingRequest(requestID: "same-scene-wardrobe", lifestyle: StylingLifestyleContext(
                occasion: "日常", weather: StylingWeather(feelsLikeCelsius: 31, humidityPercent: 80)
            )), principles: []
        )
        let cold = try await generator.generate(
            garments: garments, preferences: StylingPreferenceProfile(), body: nil,
            request: StylingRequest(requestID: "same-scene-wardrobe", lifestyle: StylingLifestyleContext(
                occasion: "日常", weather: StylingWeather(feelsLikeCelsius: 4)
            )), principles: []
        )
        #expect(!hot.isEmpty && !cold.isEmpty)
        #expect(hot.first?.garmentIDs != cold.first?.garmentIDs)
        #expect(Set(hot.flatMap { $0.garmentIDs }) == Set(cold.flatMap { $0.garmentIDs }))
    }

    @Test func sameSceneDifferentBodyProfilesChangeExplorationWithoutExcludingItems() async throws {
        let shortTop = StylingGarment(id: "body-short-top", name: "短款上衣", role: .top, length: "短款")
        let regularTop = StylingGarment(id: "body-regular-top", name: "常规上衣", role: .top, length: "常规")
        let highRise = StylingGarment(id: "body-high-bottom", name: "高腰裤", role: .bottom, waistRise: "高腰")
        let midRise = StylingGarment(id: "body-mid-bottom", name: "中腰裤", role: .bottom, waistRise: "中腰")
        let shoe = garment("body-shoe", role: .shoes)
        let generator = StylingCandidateGenerator(maximumCandidates: 100)
        let longTorso = try await generator.generate(
            garments: [shortTop, regularTop, highRise, midRise, shoe],
            preferences: StylingPreferenceProfile(), body: BodyProportionProfile(torsoToLegs: 1.2, confidence: 0.9),
            request: StylingRequest(requestID: "same-body-scene"), principles: []
        )
        let shortTorso = try await generator.generate(
            garments: [shortTop, regularTop, highRise, midRise, shoe],
            preferences: StylingPreferenceProfile(), body: BodyProportionProfile(torsoToLegs: 0.75, confidence: 0.9),
            request: StylingRequest(requestID: "same-body-scene"), principles: []
        )
        #expect(!longTorso.isEmpty && !shortTorso.isEmpty)
        #expect(longTorso.first?.garmentIDs != shortTorso.first?.garmentIDs)
        #expect(Set(longTorso.flatMap { $0.garmentIDs }) == Set(shortTorso.flatMap { $0.garmentIDs }))
    }

    @Test func softStylePreferencesPrioritizeButNeverBecomeHardConstraints() async throws {
        let preferred = StylingGarment(id: "soft-preferred", name: "简约衬衫", role: .top, styleCues: ["Cleanfit"])
        let neutral = StylingGarment(id: "soft-neutral", name: "普通衬衫", role: .top)
        let bottom = garment("soft-bottom", role: .bottom)
        let shoe = garment("soft-shoe", role: .shoes)
        let candidates = try await StylingCandidateGenerator(maximumCandidates: 80).generate(
            garments: [neutral, preferred, bottom, shoe],
            preferences: StylingPreferenceProfile(
                preferredStyleFamilies: ["Cleanfit"],
                styleDNALikedDirections: ["Cleanfit"],
                styleDNAGrowth: ["尝试极繁风格"]
            ),
            body: nil, request: StylingRequest(requestID: "soft-preferences"), principles: []
        )
        #expect(candidates.contains { $0.garmentIDs.contains(neutral.id) })
        #expect(candidates.contains { $0.garmentIDs.contains(preferred.id) })
        #expect(candidates.first?.garmentIDs.contains(preferred.id) == true)
        let neutralCandidate = try #require(candidates.first { $0.garmentIDs.contains(neutral.id) })
        let evaluation = StylingHardConstraintChecker.inspect(
            neutralCandidate, garments: [neutral, preferred, bottom, shoe],
            preferences: StylingPreferenceProfile(preferredStyleFamilies: ["Cleanfit"]),
            request: StylingRequest(requestID: "soft-preferences")
        )
        #expect(!evaluation.contains { $0.severity == .hard })
    }

    @Test func unknownWeatherAndLowConfidenceBodyRemainNeutral() async throws {
        let shortTop = StylingGarment(id: "neutral-short", name: "短款", role: .top, length: "短款", warmthLevel: 1)
        let longTop = StylingGarment(id: "neutral-long", name: "常规", role: .top, length: "常规", warmthLevel: 5)
        let bottom = garment("neutral-bottom", role: .bottom)
        let shoe = garment("neutral-shoe", role: .shoes)
        let generator = StylingCandidateGenerator(maximumCandidates: 80)
        let unknown = try await generator.generate(
            garments: [shortTop, longTop, bottom, shoe],
            preferences: StylingPreferenceProfile(), body: nil,
            request: StylingRequest(requestID: "neutral-evidence"), principles: []
        )
        let lowConfidence = try await generator.generate(
            garments: [shortTop, longTop, bottom, shoe],
            preferences: StylingPreferenceProfile(),
            body: BodyProportionProfile(torsoToLegs: 1.2, confidence: 0.2),
            request: StylingRequest(requestID: "neutral-evidence"), principles: []
        )
        #expect(unknown.map(\.id) == lowConfidence.map(\.id))
    }
}


extension StylingCoreTests {
    @Test func hardConstraintPreFilterRejectsCandidatesBeforeScoringEligibility() {
        let ownedTop = garment("prefilter-owned-top")
        let bottom = garment("prefilter-bottom", role: .bottom)
        let shoes = garment("prefilter-shoes", role: .shoes)
        let unavailable = StylingGarment(
            id: "prefilter-washing", name: "洗护中的上衣", role: .top,
            availability: .washing
        )
        let valid = StylingCandidate(
            id: "prefilter-valid",
            garmentIDs: [ownedTop.id, bottom.id, shoes.id],
            styleDirection: "日常"
        )
        let invalid = StylingCandidate(
            id: "prefilter-invalid",
            garmentIDs: [unavailable.id, bottom.id, shoes.id],
            styleDirection: "日常"
        )
        let result = StylingCandidatePreFilter.eligibleCandidates(
            [invalid, valid],
            garments: [ownedTop, unavailable, bottom, shoes],
            preferences: StylingPreferenceProfile(),
            request: StylingRequest()
        )
        #expect(result.map { $0.id } == [valid.id])
    }

    @Test func preFilterRetainsLegalCandidatesWithSoftWeatherAndStyleMismatches() {
        let warmGarment = StylingGarment(
            id: "prefilter-warm", name: "厚外套", role: .outerwear,
            fabric: "羊毛", formality: 1, minimumComfortTemperature: 10, maximumComfortTemperature: 20
        )
        let top = garment("prefilter-soft-top")
        let bottom = garment("prefilter-soft-bottom", role: .bottom)
        let shoes = garment("prefilter-soft-shoes", role: .shoes)
        let candidate = StylingCandidate(
            id: "prefilter-soft-valid",
            garmentIDs: [warmGarment.id, top.id, bottom.id, shoes.id],
            styleDirection: "日常"
        )
        let request = StylingRequest(
            lifestyle: StylingLifestyleContext(
                occasion: "运动",
                weather: StylingWeather(feelsLikeCelsius: 32, isRaining: true)
            )
        )
        let result = StylingCandidatePreFilter.eligibleCandidates(
            [candidate],
            garments: [warmGarment, top, bottom, shoes],
            preferences: StylingPreferenceProfile(dislikedStyleFamilies: ["日常"]),
            request: request
        )
        #expect(result.map { $0.id } == [candidate.id])
    }

    @Test func evaluatorStillRechecksHardConstraintsAfterPreFilter() async throws {
        let top = garment("prefilter-recheck-top")
        let bottom = garment("prefilter-recheck-bottom", role: .bottom)
        let shoes = garment("prefilter-recheck-shoes", role: .shoes)
        let candidate = StylingCandidate(
            id: "prefilter-recheck",
            garmentIDs: [top.id, bottom.id, shoes.id],
            styleDirection: "日常"
        )
        let eligible = StylingCandidatePreFilter.eligibleCandidates(
            [candidate], garments: [top, bottom, shoes],
            preferences: StylingPreferenceProfile(), request: StylingRequest()
        )
        #expect(eligible.count == 1)

        let newlyUnavailable = StylingGarment(
            id: top.id, name: top.name, role: .top, availability: .washing
        )
        let evaluation = try await StylingRuleEvaluator().evaluate(
            candidate,
            garments: [newlyUnavailable, bottom, shoes],
            preferences: StylingPreferenceProfile(),
            body: nil,
            request: StylingRequest()
        )
        #expect(evaluation.hasHardViolation)
        #expect(evaluation.findings.contains { $0.code == "garment_unavailable" })
    }
}


private actor StylingEvaluationCallCounter {
    private(set) var count = 0
    func record() { count += 1 }
    func total() -> Int { count }
}

private struct FixedCandidateGenerator: StylingCandidateGenerating {
    let candidates: [StylingCandidate]
    func generate(
        garments: [StylingGarment],
        preferences: StylingPreferenceProfile,
        body: BodyProportionProfile?,
        request: StylingRequest,
        principles: [StylePrinciple]
    ) async throws -> [StylingCandidate] {
        candidates
    }
}

private struct CountingStylingEvaluator: StylingCandidateEvaluating {
    let counter: StylingEvaluationCallCounter
    func evaluate(
        _ candidate: StylingCandidate,
        garments: [StylingGarment],
        preferences: StylingPreferenceProfile,
        body: BodyProportionProfile?,
        request: StylingRequest
    ) async throws -> StylingEvaluation {
        await counter.record()
        return try await StylingRuleEvaluator().evaluate(
            candidate, garments: garments, preferences: preferences, body: body, request: request
        )
    }
}

extension StylingCoreTests {
    @Test func engineDoesNotInvokeEvaluatorForHardInvalidGeneratedCandidates() async throws {
        let validTop = garment("engine-prefilter-valid-top")
        let washingTop = StylingGarment(
            id: "engine-prefilter-washing-top", name: "洗护中", role: .top,
            availability: .washing
        )
        let bottom = garment("engine-prefilter-bottom", role: .bottom)
        let shoes = garment("engine-prefilter-shoes", role: .shoes)
        let valid = StylingCandidate(
            id: "engine-prefilter-valid",
            garmentIDs: [validTop.id, bottom.id, shoes.id],
            styleDirection: "日常"
        )
        let invalid = StylingCandidate(
            id: "engine-prefilter-invalid",
            garmentIDs: [washingTop.id, bottom.id, shoes.id],
            styleDirection: "日常"
        )
        let counter = StylingEvaluationCallCounter()
        let engine = StylingEngine(
            generator: FixedCandidateGenerator(candidates: [invalid, valid]),
            evaluator: CountingStylingEvaluator(counter: counter)
        )
        let result = try await engine.recommend(
            garments: [validTop, washingTop, bottom, shoes],
            preferences: StylingPreferenceProfile(),
            request: StylingRequest()
        )
        #expect(await counter.total() == 1)
        #expect(result.candidates.map { $0.id } == [valid.id])
        #expect(result.evaluations.map { $0.candidateID } == [valid.id])
    }
}


extension StylingCoreTests {
    @Test func largeWardrobeExplorationCoversEveryAvailableOptionalCategory() async throws {
        var garments: [StylingGarment] = []
        for index in 0..<15 {
            garments.append(StylingGarment(id: "fair-top-\(index)", name: "上衣\(index)", role: .top, styleCues: ["简约"]))
            garments.append(StylingGarment(id: "fair-bottom-\(index)", name: "下装\(index)", role: .bottom, styleCues: ["简约"]))
        }
        for index in 0..<4 {
            garments.append(StylingGarment(id: "fair-outer-\(index)", name: "外套\(index)", role: .outerwear))
            garments.append(StylingGarment(id: "fair-shoe-\(index)", name: "鞋\(index)", role: .shoes))
            garments.append(StylingGarment(id: "fair-bag-\(index)", name: "包\(index)", role: .bag))
            garments.append(StylingGarment(id: "fair-accessory-\(index)", name: "配饰\(index)", role: .accessory))
        }
        let candidates = try await StylingCandidateGenerator(maximumCandidates: 120).generate(
            garments: garments,
            preferences: StylingPreferenceProfile(),
            body: nil,
            request: StylingRequest(requestID: "large-wardrobe-fairness", requestedLookCount: 120),
            principles: []
        )
        #expect(candidates.count == 120)
        let usedIDs = Set(candidates.flatMap { $0.garmentIDs })
        #expect(usedIDs.contains { $0.hasPrefix("fair-outer-") })
        #expect(usedIDs.contains { $0.hasPrefix("fair-shoe-") })
        #expect(usedIDs.contains { $0.hasPrefix("fair-bag-") })
        #expect(usedIDs.contains { $0.hasPrefix("fair-accessory-") })
        #expect(usedIDs.contains { $0.hasPrefix("fair-top-") })
        #expect(usedIDs.contains { $0.hasPrefix("fair-bottom-") })
    }

    @Test func generatorRespectsConfiguredCandidateUpperBoundInLargeWardrobe() async throws {
        var garments: [StylingGarment] = []
        for index in 0..<24 {
            garments.append(StylingGarment(id: "cap-top-\(index)", name: "上衣\(index)", role: .top, styleCues: ["日常"]))
            garments.append(StylingGarment(id: "cap-bottom-\(index)", name: "下装\(index)", role: .bottom, styleCues: ["日常"]))
            garments.append(StylingGarment(id: "cap-shoe-\(index)", name: "鞋\(index)", role: .shoes))
        }
        let maximum = 180
        let generator = StylingCandidateGenerator(maximumCandidates: maximum)
        let candidates = try await generator.generate(
            garments: garments,
            preferences: StylingPreferenceProfile(),
            body: nil,
            request: StylingRequest(requestID: "candidate-budget-cap", requestedLookCount: maximum),
            principles: []
        )
        #expect(candidates.count <= maximum)
        #expect(candidates.count == maximum)
    }

    @Test func maximumCandidateBudgetAtIntMaxDoesNotOverflowPerBaseBudgetArithmetic() async throws {
        let garments = [
            StylingGarment(id: "intmax-top", name: "基础上衣", role: .top, styleCues: ["日常"]),
            StylingGarment(id: "intmax-bottom", name: "基础下装", role: .bottom, styleCues: ["日常"]),
            StylingGarment(id: "intmax-outer-a", name: "外套A", role: .outerwear),
            StylingGarment(id: "intmax-outer-b", name: "外套B", role: .outerwear),
            StylingGarment(id: "intmax-shoe-a", name: "鞋A", role: .shoes),
            StylingGarment(id: "intmax-shoe-b", name: "鞋B", role: .shoes),
            StylingGarment(id: "intmax-bag", name: "包", role: .bag),
            StylingGarment(id: "intmax-accessory", name: "配饰", role: .accessory)
        ]
        let generator = StylingCandidateGenerator(maximumCandidates: Int.max)
        let candidates = try await generator.generate(
            garments: garments,
            preferences: StylingPreferenceProfile(),
            body: nil,
            request: StylingRequest(requestID: "intmax-candidate-budget", requestedLookCount: 5),
            principles: []
        )

        #expect(!candidates.isEmpty)
        #expect(candidates.count <= 12)
        #expect(Set(candidates.map { $0.id }).count == candidates.count)
        #expect(Set(candidates.map { $0.signature + "::" + $0.styleDirection }).count == candidates.count)
        #expect(candidates.allSatisfy { Set($0.garmentIDs).count == $0.garmentIDs.count })
    }

    @Test func generatorProducesStableCandidateOrderForIdenticalInput() async throws {
        let garments = [
            StylingGarment(id: "stable-top-a", name: "上衣A", role: .top, styleCues: ["日常"]),
            StylingGarment(id: "stable-top-b", name: "上衣B", role: .top, styleCues: ["日常"]),
            StylingGarment(id: "stable-bottom-a", name: "下装A", role: .bottom, styleCues: ["日常"]),
            StylingGarment(id: "stable-bottom-b", name: "下装B", role: .bottom, styleCues: ["日常"]),
            StylingGarment(id: "stable-outer-a", name: "外套A", role: .outerwear),
            StylingGarment(id: "stable-outer-b", name: "外套B", role: .outerwear),
            StylingGarment(id: "stable-shoe-a", name: "鞋A", role: .shoes),
            StylingGarment(id: "stable-shoe-b", name: "鞋B", role: .shoes),
            StylingGarment(id: "stable-bag", name: "包", role: .bag),
            StylingGarment(id: "stable-accessory", name: "配饰", role: .accessory)
        ]
        let generator = StylingCandidateGenerator(maximumCandidates: 90)
        let request = StylingRequest(requestID: "stable-identical-input", requestedLookCount: 90)
        let first = try await generator.generate(
            garments: garments, preferences: StylingPreferenceProfile(), body: nil,
            request: request, principles: []
        )
        let second = try await generator.generate(
            garments: garments, preferences: StylingPreferenceProfile(), body: nil,
            request: request, principles: []
        )
        #expect(first.map { $0.id } == second.map { $0.id })
        #expect(first.map { $0.signature } == second.map { $0.signature })
    }

    @Test func candidateSignaturesRemainUniqueAcrossFairCategoryTraversal() async throws {
        let garments = [
            StylingGarment(id: "dedupe-top-a", name: "上衣A", role: .top, styleCues: ["日常"]),
            StylingGarment(id: "dedupe-top-b", name: "上衣B", role: .top, styleCues: ["日常"]),
            StylingGarment(id: "dedupe-bottom-a", name: "下装A", role: .bottom, styleCues: ["日常"]),
            StylingGarment(id: "dedupe-bottom-b", name: "下装B", role: .bottom, styleCues: ["日常"]),
            StylingGarment(id: "dedupe-shoe", name: "鞋", role: .shoes),
            StylingGarment(id: "dedupe-bag", name: "包", role: .bag),
            StylingGarment(id: "dedupe-accessory", name: "配饰", role: .accessory)
        ]
        let candidates = try await StylingCandidateGenerator(maximumCandidates: 120).generate(
            garments: garments, preferences: StylingPreferenceProfile(), body: nil,
            request: StylingRequest(requestID: "fair-deduplication", requestedLookCount: 120),
            principles: []
        )
        #expect(Set(candidates.map { $0.id }).count == candidates.count)
        #expect(Set(candidates.map { $0.signature + "::" + $0.styleDirection }).count == candidates.count)
    }
}


extension StylingCoreTests {
    private func explorationFixture(confirmationState: String?) -> [StylingGarment] {
        let evidence: [String: StylingAttributeEvidence]? = confirmationState.map { state in
            let confidence = state == "ai_unconfirmed" ? 0.0 : 1.0
            return [
                "warmth": StylingAttributeEvidence(attribute: "warmth", source: "synthetic",
                    confirmationState: state, confidence: confidence, originalItemID: "explore-feature-top"),
                "seasons": StylingAttributeEvidence(attribute: "seasons", source: "synthetic",
                    confirmationState: state, confidence: confidence, originalItemID: "explore-feature-top"),
                "fabric": StylingAttributeEvidence(attribute: "fabric", source: "synthetic",
                    confirmationState: state, confidence: confidence, originalItemID: "explore-feature-top"),
                "materialFeel": StylingAttributeEvidence(attribute: "materialFeel", source: "synthetic",
                    confirmationState: state, confidence: confidence, originalItemID: "explore-feature-top"),
                "style": StylingAttributeEvidence(attribute: "style", source: "synthetic",
                    confirmationState: state, confidence: confidence, originalItemID: "explore-feature-top"),
                "colorName": StylingAttributeEvidence(attribute: "colorName", source: "synthetic",
                    confirmationState: state, confidence: confidence, originalItemID: "explore-feature-top")
            ]
        }
        return [
            StylingGarment(
                id: "explore-feature-top", name: "普通上衣", role: .top,
                colorFamily: "红色",
                styleCues: ["极简"], fabric: "羊毛", materialFeel: "柔软",
                warmthLevel: 5, seasonTags: ["冬"],
                fieldEvidence: evidence
            ),
            StylingGarment(id: "explore-neutral-top", name: "基础上衣", role: .top),
            StylingGarment(id: "explore-bottom", name: "长裤", role: .bottom),
            StylingGarment(id: "explore-shoe", name: "日常鞋", role: .shoes)
        ]
    }

    private func explorationCandidates(_ garments: [StylingGarment]) async throws -> [StylingCandidate] {
        try await StylingCandidateGenerator(maximumCandidates: 80).generate(
            garments: garments,
            preferences: StylingPreferenceProfile(
                preferredStyleFamilies: ["极简"],
                styleDNALikedDirections: ["羊毛"],
                styleTrackColorWeights: ["红色": 0.5]
            ),
            body: nil,
            request: StylingRequest(
                requestID: "confirmed-exploration-facts",
                lifestyle: StylingLifestyleContext(weather: StylingWeather(feelsLikeCelsius: 4))
            ),
            principles: []
        )
    }

    @Test func unconfirmedExplorationFactsContributeZeroAndDoNotChangeOrder() async throws {
        let unconfirmed = try await explorationCandidates(explorationFixture(confirmationState: "ai_unconfirmed"))
        let neutral = try await explorationCandidates([
            StylingGarment(id: "explore-feature-top", name: "普通上衣", role: .top),
            StylingGarment(id: "explore-neutral-top", name: "基础上衣", role: .top),
            StylingGarment(id: "explore-bottom", name: "长裤", role: .bottom),
            StylingGarment(id: "explore-shoe", name: "日常鞋", role: .shoes)
        ])
        #expect(!unconfirmed.isEmpty && !neutral.isEmpty)
        #expect(unconfirmed.map(\.id) == neutral.map(\.id))
        #expect(unconfirmed.map(\.signature) == neutral.map(\.signature))
    }

    @Test func manuallyConfirmedExplorationFactsStillPrioritizeCandidate() async throws {
        let candidates = try await explorationCandidates(explorationFixture(confirmationState: "manually_confirmed"))
        #expect(!candidates.isEmpty)
        #expect(candidates.first?.garmentIDs.contains("explore-feature-top") == true)
    }

    @Test func legacyExplorationFactsWithoutConfidenceMetadataKeepHistoricalBehavior() async throws {
        let legacy = try await explorationCandidates(explorationFixture(confirmationState: nil))
        let manuallyConfirmed = try await explorationCandidates(explorationFixture(confirmationState: "manually_confirmed"))
        #expect(!legacy.isEmpty && !manuallyConfirmed.isEmpty)
        #expect(legacy.map(\.id) == manuallyConfirmed.map(\.id))
        #expect(legacy.map(\.signature) == manuallyConfirmed.map(\.signature))
    }
}


extension StylingCoreTests {
    private func preferenceGateGarment(confirmationState: String?) -> StylingGarment {
        let keys = [
            "style", "tags", "colorName", "fabric", "materialFeel", "structure",
            "sheen", "knit", "fit", "silhouette", "formality", "styleName"
        ]
        let evidence: [String: StylingAttributeEvidence]? = confirmationState.map { state in
            let confidence = state == "ai_unconfirmed" ? 0.0 : 1.0
            return Dictionary(uniqueKeysWithValues: keys.map { key in
                (key, StylingAttributeEvidence(
                    attribute: key, source: "synthetic",
                    confirmationState: state, confidence: confidence,
                    originalItemID: "preference-gate-top"
                ))
            })
        }
        return StylingGarment(
            id: "preference-gate-top", name: "普通上衣", role: .top,
            colorFamily: "红色",
            styleCues: ["极简"],
            silhouette: "wide", fit: "slim",
            fabric: "羊毛", materialFeel: "柔软",
            garmentKind: "上衣", styleName: "羊毛风", legacyTags: ["羊毛"],
            structure: "crisp", sheen: "glossy", knit: "chunky",
            fitExtreme: "oversized", formality: 5,
            fieldEvidence: evidence
        )
    }

    private func evaluatePreferenceGate(_ garment: StylingGarment) async throws -> StylingEvaluation {
        let preferences = StylingPreferenceProfile(
            preferredStyleFamilies: ["极简"],
            likedColors: ["红色"],
            styleDNAKeep: ["羊毛风"],
            preferredMaterials: ["羊毛"],
            tasteScalars: ["silhouette": -0.6, "formality": 1.0],
            tasteCategories: [
                "color": ["红色": 1.0],
                "texture": ["柔软": 1.0],
                "culture": ["极简": 1.0],
                "era": ["羊毛风": 1.0]
            ],
            tasteSignals: 10
        )
        return try await StylingRuleEvaluator().evaluate(
            StylingCandidate(garmentIDs: [garment.id], styleDirection: "日常"),
            garments: [garment], preferences: preferences,
            body: nil, request: StylingRequest()
        )
    }

    @Test func unconfirmedStyleColorAndMaterialFactsDoNotEarnSoftPreferenceOrTasteMatches() async throws {
        let unresolved = try await evaluatePreferenceGate(
            preferenceGateGarment(confirmationState: "ai_unconfirmed")
        )
        let neutral = try await evaluatePreferenceGate(
            StylingGarment(id: "preference-gate-top", name: "普通上衣", role: .top)
        )
        let unresolvedScore = unresolved.dimensionScores.first { $0.dimension == .personalStyle }?.score
        let neutralScore = neutral.dimensionScores.first { $0.dimension == .personalStyle }?.score
        #expect(unresolvedScore == neutralScore)
        #expect(!(unresolved.styleProfileEvidence ?? []).contains { $0.id == "profile-liked-colors" })
        #expect(!(unresolved.styleProfileEvidence ?? []).contains { $0.id == "profile-liked-materials" })
    }

    @Test func manuallyConfirmedStyleColorAndMaterialFactsParticipateInSoftPreferences() async throws {
        let confirmed = try await evaluatePreferenceGate(
            preferenceGateGarment(confirmationState: "manually_confirmed")
        )
        let neutral = try await evaluatePreferenceGate(
            StylingGarment(id: "preference-gate-top", name: "普通上衣", role: .top)
        )
        let confirmedScore = confirmed.dimensionScores.first { $0.dimension == .personalStyle }?.score ?? 0
        let neutralScore = neutral.dimensionScores.first { $0.dimension == .personalStyle }?.score ?? 0
        #expect(confirmedScore > neutralScore)
        #expect((confirmed.styleProfileEvidence ?? []).contains { $0.id == "profile-liked-colors" })
        #expect((confirmed.styleProfileEvidence ?? []).contains { $0.id == "profile-liked-materials" })
    }

    @Test func legacyPreferenceFactsWithoutConfirmationMetadataKeepHistoricalMatching() async throws {
        let legacy = try await evaluatePreferenceGate(
            preferenceGateGarment(confirmationState: nil)
        )
        let manuallyConfirmed = try await evaluatePreferenceGate(
            preferenceGateGarment(confirmationState: "manually_confirmed")
        )
        #expect(legacy.dimensionScores.first { $0.dimension == .personalStyle }?.score ==
                manuallyConfirmed.dimensionScores.first { $0.dimension == .personalStyle }?.score)
        #expect(legacy.styleProfileEvidence?.map(\.id) == manuallyConfirmed.styleProfileEvidence?.map(\.id))
    }
}


extension StylingCoreTests {
    private func sceneEvidence(
        source: StylingSceneEvidenceSource = .userSelected,
        confidence: Double = 1,
        validUntil: Date? = nil
    ) -> StylingSceneFieldEvidence {
        StylingSceneFieldEvidence(
            source: source, confidence: confidence,
            validUntil: validUntil
        )
    }

    private func styleBookOccasionEvidence(
        _ request: StylingRequest,
        garments: [StylingGarment]
    ) -> [StylingStyleBookEvidence] {
        StylingStyleBookEvaluator.evaluate(garments: garments, body: nil, request: request)
    }

    @Test func structuredWeddingCategoryOverridesConflictingDisplayOccasionText() {
        let garments = [
            StylingGarment(id: "wedding-top", name: "红色上衣", role: .top, colorFamily: "红色"),
            StylingGarment(id: "wedding-bottom", name: "蓝色长裤", role: .bottom, colorFamily: "蓝色")
        ]
        let request = StylingRequest(
            lifestyle: StylingLifestyleContext(occasion: "约会"),
            sceneEnvironment: StylingSceneEnvironment(
                occasion: StylingOccasionContext(
                    name: "约会", category: .wedding,
                    evidence: sceneEvidence()
                )
            )
        )
        let evidence = styleBookOccasionEvidence(request, garments: garments)
        #expect(evidence.contains { $0.id == "occasion-wedding-guest-colors" })
        #expect(!evidence.contains { $0.id == "occasion-date-soft-detail" })
    }

    @Test func structuredOutdoorActivityAndVenueCategoryOverrideDisplayVenueText() {
        let garments = [
            StylingGarment(id: "outdoor-linen-top", name: "亚麻上衣", role: .top, fabric: "亚麻"),
            StylingGarment(id: "outdoor-bottom", name: "长裤", role: .bottom)
        ]
        let request = StylingRequest(
            lifestyle: StylingLifestyleContext(occasion: "商务正装", venue: "办公室"),
            sceneEnvironment: StylingSceneEnvironment(
                occasion: StylingOccasionContext(
                    name: "商务正装", category: .outdoorActivity,
                    evidence: sceneEvidence()
                ),
                venue: StylingVenueContext(
                    name: "办公室", venueType: "室内会议室",
                    category: .outdoorAttraction,
                    evidence: sceneEvidence()
                )
            )
        )
        let evidence = styleBookOccasionEvidence(request, garments: garments)
        #expect(evidence.contains { $0.id == "occasion-outdoor-breathable" })
        #expect(!evidence.contains { $0.id == "occasion-client-interview-polish" })
    }

    @Test func missingStructuredOccasionRetainsLegacyTextMatching() {
        let garments = [
            StylingGarment(id: "legacy-wedding-top", name: "红色上衣", role: .top, colorFamily: "红色"),
            StylingGarment(id: "legacy-wedding-bottom", name: "蓝色长裤", role: .bottom, colorFamily: "蓝色")
        ]
        let missing = StylingRequest(lifestyle: StylingLifestyleContext(occasion: "婚礼"))
        let evidence = styleBookOccasionEvidence(missing, garments: garments)
        #expect(evidence.contains { $0.id == "occasion-wedding-guest-colors" })
    }

    @Test func unknownStructuredOccasionYieldsNoFreeTextOccasionEvidence() {
        let garments = [
            StylingGarment(id: "unknown-wedding-top", name: "红色上衣", role: .top, colorFamily: "红色"),
            StylingGarment(id: "unknown-wedding-bottom", name: "蓝色长裤", role: .bottom, colorFamily: "蓝色")
        ]
        let unknown = StylingRequest(
            lifestyle: StylingLifestyleContext(occasion: "婚礼"),
            sceneEnvironment: StylingSceneEnvironment(
                occasion: StylingOccasionContext(name: "其他", category: .unknown, evidence: sceneEvidence())
            )
        )
        let evidence = styleBookOccasionEvidence(unknown, garments: garments)
        #expect(!evidence.contains { $0.id == "occasion-wedding-guest-colors" })
        #expect(!evidence.contains { $0.id == "occasion-client-interview-polish" })
    }

    @Test func expiredOrLowConfidenceStructuredOccasionFallsBackToLegacyText() {
        let garments = [
            StylingGarment(id: "fallback-wedding-top", name: "红色上衣", role: .top, colorFamily: "红色"),
            StylingGarment(id: "fallback-wedding-bottom", name: "蓝色长裤", role: .bottom, colorFamily: "蓝色")
        ]
        let expired = StylingOccasionContext(
            name: "商务会议", category: .businessFormal,
            evidence: sceneEvidence(
                source: .aiEstimated, confidence: 0.95,
                validUntil: Date(timeIntervalSince1970: 1)
            )
        )
        let lowConfidence = StylingOccasionContext(
            name: "商务会议", category: .businessFormal,
            evidence: sceneEvidence(source: .aiEstimated, confidence: 0.3)
        )
        for occasion in [expired, lowConfidence] {
            let request = StylingRequest(
                lifestyle: StylingLifestyleContext(occasion: "婚礼"),
                sceneEnvironment: StylingSceneEnvironment(occasion: occasion)
            )
            let evidence = styleBookOccasionEvidence(request, garments: garments)
            #expect(evidence.contains { $0.id == "occasion-wedding-guest-colors" })
            #expect(!evidence.contains { $0.id == "occasion-client-interview-polish" })
        }
    }

    @Test func structuredFormalityOverridesDisplayTextForHairGuidance() {
        let request = StylingRequest(
            lifestyle: StylingLifestyleContext(occasion: "日常休闲"),
            sceneEnvironment: StylingSceneEnvironment(
                occasion: StylingOccasionContext(
                    name: "日常休闲", category: .commute,
                    formalityLevel: .businessCasual,
                    evidence: sceneEvidence()
                )
            ),
            appearance: StylingAppearanceProfile(
                hairLength: "long", finishingPreferences: ["hair"]
            )
        )
        let evidence = styleBookOccasionEvidence(request, garments: [])
        let hair = evidence.first { $0.id == "appearance-hair-length-occasion" }
        #expect(hair?.guidance.contains("正式场合") == true)
    }
}


extension StylingCoreTests {
    @Test func structuredOutdoorVenueOverridesConflictingLegacyVenueLabel() {
        let garments = [
            StylingGarment(id: "venue-linen-top", name: "棉麻上衣", role: .top, fabric: "棉麻"),
            StylingGarment(id: "venue-bottom", name: "长裤", role: .bottom)
        ]
        let request = StylingRequest(
            lifestyle: StylingLifestyleContext(occasion: "日常", venue: "办公室"),
            sceneEnvironment: StylingSceneEnvironment(
                occasion: StylingOccasionContext(
                    name: "日常", category: .everyday, evidence: sceneEvidence()
                ),
                venue: StylingVenueContext(
                    name: "办公室", venueType: "办公室", category: .outdoorAttraction,
                    evidence: sceneEvidence()
                )
            )
        )
        let evidence = styleBookOccasionEvidence(request, garments: garments)
        #expect(evidence.contains { $0.id == "occasion-outdoor-breathable" })
    }
}


extension StylingCoreTests {
    @Test func nonFiniteLegacyFeelsLikeTemperatureIsNeutral() async throws {
        let garment = StylingGarment(
            id: "finite-weather-garment", name: "外套", role: .outerwear,
            minimumComfortTemperature: 10, maximumComfortTemperature: 20
        )
        let candidate = StylingCandidate(garmentIDs: [garment.id], styleDirection: "日常")
        func lifestyleScore(_ temperature: Double?) async throws -> Double {
            let request = StylingRequest(
                lifestyle: StylingLifestyleContext(weather: StylingWeather(feelsLikeCelsius: temperature))
            )
            let result = try await StylingRuleEvaluator().evaluate(
                candidate, garments: [garment], preferences: StylingPreferenceProfile(),
                body: nil, request: request
            )
            return result.dimensionScores.first { $0.dimension == .lifestyleFit }?.score ?? 0
        }

        let neutral = try await lifestyleScore(nil)
        let positiveInfinity = try await lifestyleScore(.infinity)
        let notANumber = try await lifestyleScore(.nan)
        let finiteCold = try await lifestyleScore(5)

        #expect(positiveInfinity == neutral)
        #expect(notANumber == neutral)
        #expect(finiteCold < neutral)
    }

    @Test func legacyUnconfirmedAttributeMarkersAreTrimmedBeforeEveryConfirmationGate() {
        var item = legacyWardrobeItem("normalized-unconfirmed-markers")
        item.color = "#FF0000"
        item.color2 = "#00FF00"
        item.colorName = "红色"
        item.fit = "slim"
        item.unconfirmedAttributes = [" color ", "\tfit\n", "slot "]

        let unresolved = LegacyItemAdapter.project(item)
        #expect(unresolved.colorHex == nil)
        #expect(unresolved.secondaryColorHex == nil)
        #expect(unresolved.colorFamily == nil)
        #expect(unresolved.fit == nil)
        #expect(unresolved.isCategoryKnown == false)

        item.unconfirmedAttributes = [" colorName "]
        let unresolvedColorAlias = LegacyItemAdapter.project(item)
        #expect(unresolvedColorAlias.colorHex == nil)
        #expect(unresolvedColorAlias.secondaryColorHex == nil)
        #expect(unresolvedColorAlias.colorFamily == nil)

        item.unconfirmedAttributes = ["tags\t"]
        item.tags = ["onepiece"]
        let unresolvedTags = LegacyItemAdapter.project(item)
        #expect(unresolvedTags.role != .onePiece)
        #expect(unresolvedTags.isCategoryKnown == false)

        item.unconfirmedAttributes = [" \t\n "]
        let confirmed = LegacyItemAdapter.project(item)
        #expect(confirmed.colorHex == "#FF0000")
        #expect(confirmed.secondaryColorHex == "#00FF00")
        #expect(confirmed.colorFamily == "红色")
        #expect(confirmed.fit == "slim")
        #expect(confirmed.isCategoryKnown)
    }

    @Test func nonFiniteTasteScalarsAndCategoryWeightsAreIgnored() async throws {
        let garment = StylingGarment(
            id: "taste-finite-garment", name: "宽松红色上衣", role: .top,
            colorFamily: "红", fit: "loose"
        )
        let candidate = StylingCandidate(garmentIDs: [garment.id], styleDirection: "日常")
        let evaluator = StylingRuleEvaluator()

        func personalStyleScore(_ preferences: StylingPreferenceProfile) async throws -> Double {
            let result = try await evaluator.evaluate(
                candidate, garments: [garment], preferences: preferences, body: nil, request: StylingRequest()
            )
            return result.dimensionScores.first { $0.dimension == .personalStyle }?.score ?? .nan
        }

        let neutral = try await personalStyleScore(StylingPreferenceProfile())
        let mixed = try await personalStyleScore(StylingPreferenceProfile(
            tasteScalars: ["silhouette": .nan, "formality": .infinity],
            tasteCategories: ["color": ["红": 2.0, "蓝": .infinity]],
            tasteSignals: 10
        ))
        let allInvalid = try await personalStyleScore(StylingPreferenceProfile(
            tasteScalars: ["silhouette": .nan, "formality": .infinity],
            tasteCategories: ["color": ["红": .infinity, "蓝": -1.0]],
            tasteSignals: 10
        ))

        #expect(mixed.isFinite)
        #expect(allInvalid.isFinite)
        #expect(allInvalid == neutral)
    }
}


extension StylingCoreTests {
    @Test func tasteAffinityIsStableAcrossScalarAndCategoryDictionaryInsertionOrders() async throws {
        let scalarPairs: [(String, Double)] = [
            ("silhouette", 0.7), ("formality", 0.2), ("ornament", -0.3), ("energy", 0.5)
        ]
        let categoryPairs: [(String, [String: Double])] = [
            ("color", ["earth": 0.7, "bright": 0.2, "neutral": 0.1]),
            ("texture", ["natural": 0.6, "tech": 0.3, "smooth": 0.1]),
            ("culture", ["classic": 0.5, "street": 0.3, "minimal": 0.2]),
            ("era", ["modern": 0.6, "vintage": 0.25, "retro": 0.15])
        ]
        func dictionary<K: Hashable, V>(_ pairs: [(K, V)], reversed: Bool) -> [K: V] {
            Dictionary(uniqueKeysWithValues: reversed ? Array(pairs.reversed()) : pairs)
        }
        func categoryDictionary(reversed: Bool) -> [String: [String: Double]] {
            let pairs = categoryPairs.map { pair in
                (pair.0, dictionary(Array(pair.1), reversed: reversed))
            }
            return dictionary(pairs, reversed: reversed)
        }
        let taste = ItemTaste(
            silhouette: 0.65, formality: 0.1, ornament: -0.2, energy: 0.4,
            color: "earth", texture: "natural", culture: "classic", era: "modern"
        )
        let garment = StylingGarment(id: "taste-item", name: "偏好单品", role: .top, taste: taste)
        let candidate = StylingCandidate(garmentIDs: [garment.id], styleDirection: "日常")
        let evaluator = StylingRuleEvaluator()
        func evaluate(reversed: Bool) async throws -> StylingEvaluation {
            let preferences = StylingPreferenceProfile(
                tasteScalars: dictionary(scalarPairs, reversed: reversed),
                tasteCategories: categoryDictionary(reversed: reversed),
                tasteSignals: 10
            )
            return try await evaluator.evaluate(
                candidate, garments: [garment], preferences: preferences, body: nil, request: StylingRequest()
            )
        }
        let forward = try await evaluate(reversed: false)
        let reverse = try await evaluate(reversed: true)
        let forwardTaste = forward.dimensionScores.first { $0.dimension == .personalStyle }
        let reverseTaste = reverse.dimensionScores.first { $0.dimension == .personalStyle }
        #expect(forwardTaste != nil)
        #expect(reverseTaste != nil)
        #expect(forwardTaste?.score == reverseTaste?.score)
        #expect(forwardTaste?.confidence == reverseTaste?.confidence)
        #expect(forwardTaste?.explanation == reverseTaste?.explanation)
    }
}



extension StylingCoreTests {
    @Test func unconfirmedKindDoesNotLeakIntoGarmentKindOrEvidenceFacts() {
        var item = legacyWardrobeItem("unconfirmed-kind")
        item.kind = "衬衫"
        item.unconfirmedAttributes = ["kind"]

        let projected = LegacyItemAdapter.project(item)

        #expect(projected.garmentKind == nil)
        #expect(!StylingAttributeConfirmation.isConfirmed("kind", for: projected))
        #expect(projected.fieldEvidence?["kind"]?.source == "unknown")
        #expect(projected.fieldEvidence?["kind"]?.confirmationState == "ai_unconfirmed")
        #expect(projected.fieldEvidence?["kind"]?.confidence == 0)

        item.unconfirmedAttributes = nil
        let confirmed = LegacyItemAdapter.project(item)
        #expect(confirmed.garmentKind == "衬衫")
    }

    @Test func resolverRejectsUnconfirmedTagsAndCombinedCategoryMarkers() {
        var tagsUnknown = legacyWardrobeItem("tags-unknown")
        tagsUnknown.unconfirmedAttributes = ["tags"]
        var bothUnknown = legacyWardrobeItem("both-unknown")
        bothUnknown.unconfirmedAttributes = ["slot", "tags"]
        var slotUnknown = legacyWardrobeItem("slot-unknown")
        slotUnknown.unconfirmedAttributes = ["slot"]
        let duplicate = legacyWardrobeItem("duplicate-resolve")
        var candidateWithDuplicateIDs = StylingCandidate(
            garmentIDs: ["duplicate-resolve"], styleDirection: "测试"
        )
        candidateWithDuplicateIDs.garmentIDs = ["duplicate-resolve", "duplicate-resolve"]

        #expect(LegacyStylingShadowRunner.resolveItems(
            for: StylingCandidate(garmentIDs: ["tags-unknown"], styleDirection: "测试"),
            from: [tagsUnknown]
        ) == nil)
        #expect(LegacyStylingShadowRunner.resolveItems(
            for: StylingCandidate(garmentIDs: ["both-unknown"], styleDirection: "测试"),
            from: [bothUnknown]
        ) == nil)
        #expect(LegacyStylingShadowRunner.resolveItems(
            for: StylingCandidate(garmentIDs: ["slot-unknown"], styleDirection: "测试"),
            from: [slotUnknown]
        ) == nil)
        #expect(LegacyStylingShadowRunner.resolveItems(
            for: candidateWithDuplicateIDs, from: [duplicate]
        ) == nil)
        #expect(LegacyStylingShadowRunner.resolveItems(
            for: StylingCandidate(garmentIDs: ["confirmed-original"], styleDirection: "测试"),
            from: [legacyWardrobeItem("confirmed-original")]
        )?.map(\.id) == ["confirmed-original"])
        #expect(tagsUnknown.unconfirmedAttributes == ["tags"])
        #expect(bothUnknown.unconfirmedAttributes == ["slot", "tags"])
    }
}


extension StylingCoreTests {
    @Test func zeroCandidateBudgetReturnsNoCandidates() async throws {
        let generator = StylingCandidateGenerator(maximumCandidates: 0)
        let negativeGenerator = StylingCandidateGenerator(maximumCandidates: -1)
        let arguments: ([StylingGarment], StylingPreferenceProfile, BodyProportionProfile?, StylingRequest, [StylePrinciple]) = (
            [], StylingPreferenceProfile(), nil, StylingRequest(), []
        )
        let zero = try await generator.generate(
            garments: arguments.0, preferences: arguments.1, body: arguments.2,
            request: arguments.3, principles: arguments.4
        )
        let negative = try await negativeGenerator.generate(
            garments: arguments.0, preferences: arguments.1, body: arguments.2,
            request: arguments.3, principles: arguments.4
        )
        #expect(zero.isEmpty)
        #expect(negative.isEmpty)
    }
}

extension StylingCoreTests {
    @Test func excludedUnknownCategoryGarmentsDoNotBlockLegalPartialCandidates() async throws {
        let top = StylingGarment(id: "d200-top", name: "已确认上衣", role: .top)
        let shoes = StylingGarment(id: "d200-shoes", name: "已确认鞋履", role: .shoes)

        var mutedUnknown = StylingGarment(id: "d200-muted-unknown", name: "静音未知品类", role: .accessory, isCategoryKnown: false)
        mutedUnknown.isMutedByUser = true
        let muted = try await StylingCandidateGenerator(maximumCandidates: 40).generate(
            garments: [top, shoes, mutedUnknown], preferences: StylingPreferenceProfile(), body: nil,
            request: StylingRequest(requestID: "d200-muted"), principles: []
        )
        #expect(muted.contains { Set($0.garmentIDs) == Set([top.id, shoes.id]) && $0.completeness == .partial && $0.missingRoles == [.bottom] })

        let excludedUnknown = StylingGarment(id: "d200-excluded-unknown", name: "排除未知品类", role: .accessory, isCategoryKnown: false)
        let excluded = try await StylingCandidateGenerator(maximumCandidates: 40).generate(
            garments: [top, shoes, excludedUnknown], preferences: StylingPreferenceProfile(), body: nil,
            request: StylingRequest(requestID: "d200-excluded", excludedGarmentIDs: [excludedUnknown.id]), principles: []
        )
        #expect(excluded.contains { Set($0.garmentIDs) == Set([top.id, shoes.id]) && $0.completeness == .partial && $0.missingRoles == [.bottom] })

        let avoidedUnknown = StylingGarment(id: "d200-avoided-unknown", name: "明确回避未知品类", role: .accessory, isCategoryKnown: false)
        let avoided = try await StylingCandidateGenerator(maximumCandidates: 40).generate(
            garments: [top, shoes, avoidedUnknown],
            preferences: StylingPreferenceProfile(explicitlyAvoidedGarmentIDs: [avoidedUnknown.id]), body: nil,
            request: StylingRequest(requestID: "d200-avoided"), principles: []
        )
        #expect(avoided.contains { Set($0.garmentIDs) == Set([top.id, shoes.id]) && $0.completeness == .partial && $0.missingRoles == [.bottom] })
    }

    @Test func usableUnknownCategoryStillBlocksPartialButNotCompleteCandidates() async throws {
        let top = StylingGarment(id: "d200-usable-top", name: "上衣", role: .top)
        let bottom = StylingGarment(id: "d200-usable-bottom", name: "下装", role: .bottom)
        let shoes = StylingGarment(id: "d200-usable-shoes", name: "鞋履", role: .shoes)
        let unknown = StylingGarment(id: "d200-usable-unknown", name: "可用但未确认品类", role: .accessory, isCategoryKnown: false)

        let partialBlocked = try await StylingCandidateGenerator(maximumCandidates: 40).generate(
            garments: [top, shoes, unknown], preferences: StylingPreferenceProfile(), body: nil,
            request: StylingRequest(requestID: "d200-usable-unknown"), principles: []
        )
        #expect(partialBlocked.isEmpty)

        let complete = try await StylingCandidateGenerator(maximumCandidates: 40).generate(
            garments: [top, bottom, shoes, unknown], preferences: StylingPreferenceProfile(), body: nil,
            request: StylingRequest(requestID: "d200-complete"), principles: []
        )
        #expect(complete.contains { Set($0.garmentIDs) == Set([top.id, bottom.id, shoes.id]) && $0.completeness == .complete })
    }
}
