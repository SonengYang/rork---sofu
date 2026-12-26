import Foundation
import Testing
@testable import StylingCore

struct StylingStyleBookTests {
    @Test func outfitAestheticColorNameAliasRequiresConfirmedEvidence() {
        func evidence(_ key: String, _ id: String) -> StylingAttributeEvidence {
            StylingAttributeEvidence(
                attribute: key, source: "ai_recognition",
                confirmationState: "ai_unconfirmed", confidence: 0, originalItemID: id
            )
        }
        let zeroConfidence = [
            StylingGarment(
                id: "top", name: "上衣", role: .top, colorHex: "#000000",
                fieldConfidence: ["colorName": 0]
            ),
            StylingGarment(
                id: "bottom", name: "下装", role: .bottom, colorHex: "#FFFFFF",
                fieldConfidence: ["colorName": 0]
            )
        ]
        let zeroResult = StylingOutfitAestheticEvaluator.evaluate(
            candidate: StylingCandidate(garmentIDs: ["top", "bottom"], styleDirection: "日常"),
            garments: zeroConfidence, body: nil, preferences: StylingPreferenceProfile(),
            profileEvidence: []
        )
        #expect(!zeroResult.contains { $0.id == "outfit-color-hierarchy" })

        let unconfirmed = [
            StylingGarment(
                id: "top", name: "上衣", role: .top, colorHex: "#000000",
                fieldEvidence: ["colorName": evidence("colorName", "top")]
            ),
            StylingGarment(
                id: "bottom", name: "下装", role: .bottom, colorHex: "#FFFFFF",
                fieldEvidence: ["colorName": evidence("colorName", "bottom")]
            )
        ]
        let unconfirmedResult = StylingOutfitAestheticEvaluator.evaluate(
            candidate: StylingCandidate(garmentIDs: ["top", "bottom"], styleDirection: "日常"),
            garments: unconfirmed, body: nil, preferences: StylingPreferenceProfile(),
            profileEvidence: []
        )
        #expect(!unconfirmedResult.contains { $0.id == "outfit-color-hierarchy" })

        let legacy = StylingOutfitAestheticEvaluator.evaluate(
            candidate: StylingCandidate(garmentIDs: ["legacy-top", "legacy-bottom"], styleDirection: "日常"),
            garments: [
                StylingGarment(id: "legacy-top", name: "旧上衣", role: .top, colorHex: "#000000"),
                StylingGarment(id: "legacy-bottom", name: "旧下装", role: .bottom, colorHex: "#FFFFFF")
            ],
            body: nil, preferences: StylingPreferenceProfile(), profileEvidence: []
        )
        #expect(legacy.contains { $0.id == "outfit-color-hierarchy" })
    }

    @Test func structuredRulesAreInvokedAndTraceable() async throws {
        let garments=[
            StylingGarment(id:"top",name:"短棕衬衫",role:.top,colorFamily:"棕",colorTone:"warm",isAccent:true,fit:"loose",length:"short",fabric:"棉",materialFeel:"crisp",structure:"crisp"),
            StylingGarment(id:"bottom",name:"高腰裤",role:.bottom,colorFamily:"棕",colorTone:"warm",fit:"regular",fabric:"羊毛",materialFeel:"soft",waistRise:"high",structure:"soft"),
            StylingGarment(id:"shoe",name:"棕鞋",role:.shoes,colorFamily:"棕",colorTone:"warm"),
            StylingGarment(id:"bag",name:"黑包",role:.bag,colorFamily:"黑",colorTone:"neutral")
        ]
        let result=try await StylingRuleEvaluator().evaluate(
            StylingCandidate(garmentIDs:garments.map { $0.id },styleDirection:"日常"),
            garments:garments,preferences:StylingPreferenceProfile(),
            body:BodyProportionProfile(torsoToLegs:0.75,confidence:0.8),request:StylingRequest())
        let e=result.styleBookEvidence ?? []
        #expect(e.contains{$0.id=="color.maximum-three-families" && $0.score != nil})
        #expect(e.contains{$0.id=="color-single-accent-near-face"})
        #expect(e.contains{$0.id=="silhouette-short-top-high-rise"})
        #expect(e.contains{$0.id=="material-structured-soft-pair"})
        #expect(e.allSatisfy{!$0.guidance.isEmpty && $0.confidence>0})
    }

    @Test func portraitRulesUseOnlyExplicitFaceAndSkinFacts() async throws {
        let appearance=StylingAppearanceProfile(faceShape:"圆脸",hairLength:"medium",hairTexture:"straight",undertone:"warm",finishingPreferences:["hair","makeup"])
        let garment=StylingGarment(id:"top",name:"珊瑚上衣",role:.top,isAccent:true)
        let result=try await StylingRuleEvaluator().evaluate(
            StylingCandidate(garmentIDs:["top"],styleDirection:"日常"),garments:[garment],
            preferences:StylingPreferenceProfile(),body:nil,
            request:StylingRequest(lifestyle:StylingLifestyleContext(occasion:"约会"),appearance:appearance))
        let e=result.styleBookEvidence ?? []
        #expect(e.contains{$0.id=="appearance-face-shape-hair" && $0.guidance.contains("圆脸")})
        #expect(e.contains{$0.id=="appearance-makeup-balance-accent" && $0.guidance.contains("暖肤色")})
        #expect(e.filter{$0.id.hasPrefix("appearance-")}.allSatisfy{$0.score == nil})
    }

    @Test func missingFactsStayNeutral() async throws {
        let candidate=StylingCandidate(garmentIDs:["top","bottom"],styleDirection:"日常")
        let garments=[StylingGarment(id:"top",name:"上衣",role:.top),StylingGarment(id:"bottom",name:"下装",role:.bottom)]
        let evaluator=StylingRuleEvaluator()
        let a=try await evaluator.evaluate(candidate,garments:garments,preferences:StylingPreferenceProfile(),body:nil,request:StylingRequest())
        let b=try await evaluator.evaluate(candidate,garments:garments,preferences:StylingPreferenceProfile(),body:nil,request:StylingRequest(appearance:StylingAppearanceProfile()))
        #expect((b.styleBookEvidence ?? []).isEmpty)
        #expect(a.dimensionScores==b.dimensionScores)
        #expect(a.weightedScore==b.weightedScore)
    }

    @Test func rainRuleRequiresExplicitRainAndKnownSensitiveMaterial() async throws {
        let candidate=StylingCandidate(garmentIDs:["suede","canvas"],styleDirection:"日常")
        let garments=[StylingGarment(id:"suede",name:"麂皮外套",role:.outerwear,fabric:"麂皮"),StylingGarment(id:"canvas",name:"帆布鞋",role:.shoes,fabric:"帆布")]
        let dry=try await StylingRuleEvaluator().evaluate(candidate,garments:garments,preferences:StylingPreferenceProfile(),body:nil,request:StylingRequest())
        let wet=try await StylingRuleEvaluator().evaluate(candidate,garments:garments,preferences:StylingPreferenceProfile(),body:nil,request:StylingRequest(lifestyle:StylingLifestyleContext(weather:StylingWeather(isRaining:true))))
        #expect(!(dry.styleBookEvidence ?? []).contains{$0.id=="material-rain-sensitive"})
        #expect((wet.styleBookEvidence ?? []).contains{$0.id=="material-rain-sensitive"})
    }

    @Test func genderedLabelNeverBecomesExclusionAndUsesFitFacts() async throws {
        let garment=StylingGarment(id:"blazer",name:"男装西装",role:.outerwear,garmentLine:"men",fit:"regular",fitObservation:.comfortable)
        let result=try await StylingRuleEvaluator().evaluate(
            StylingCandidate(garmentIDs:["blazer"],styleDirection:"日常"),garments:[garment],
            preferences:StylingPreferenceProfile(),body:nil,request:StylingRequest())
        let evidence=result.styleBookEvidence?.first{$0.id=="gender-inclusive-fit-over-label"}
        #expect(evidence != nil)
        #expect(evidence?.guidance.contains("不作为排除条件")==true)
        #expect(!result.hasHardViolation)
    }


    @Test func styleBookDropsUnconfirmedAccessoryTagsDetailsAndCollarFacts() {
        func ev(_ key: String, _ id: String) -> StylingAttributeEvidence {
            StylingAttributeEvidence(attribute: key, source: "ai", confirmationState: "ai_unconfirmed", confidence: 0, originalItemID: id)
        }
        var shoe = StylingGarment(id: "projection-shoe", name: "鞋", role: .shoes, legacyTags: ["minimal"])
        shoe.fieldEvidence = ["tags": ev("tags", shoe.id)]
        var bag = StylingGarment(id: "projection-bag", name: "包", role: .bag, legacyTags: ["minimal"])
        bag.fieldEvidence = ["tags": ev("tags", bag.id)]
        var accessory = StylingGarment(id: "projection-accessory", name: "配饰", role: .accessory,
            legacyTags: ["floral"], jewelrySubtype: "chain_thick", hatStyle: "wide")
        accessory.fieldEvidence = ["tags": ev("tags", accessory.id),
            "jewelrySubtype": ev("jewelrySubtype", accessory.id), "hatStyle": ev("hatStyle", accessory.id)]
        var top = StylingGarment(id: "projection-top", name: "上衣", role: .top, collar: "spread", neckline: "v")
        top.fieldEvidence = ["collar": ev("collar", top.id), "neckline": ev("neckline", top.id)]
        let e = StylingStyleBookEvaluator.evaluate(garments: [shoe, bag, accessory, top], body: nil,
            request: StylingRequest(lifestyle: StylingLifestyleContext(occasion: "面试")))
        #expect(!e.contains { $0.id == "shoe-bag-style-echo" })
        let acc = e.first { $0.id == "accessory-one-focal-point" }
        #expect(acc?.score == 91)
        #expect(acc?.observedFacts.contains { $0.contains("chain_thick") || $0.contains("wide") || $0.contains("floral") } == false)
        #expect(e.first { $0.id == "occasion-client-interview-polish" }?.observedFacts.contains("recordedCollars=0") == true)
    }

    @Test func styleBookDropsUnconfirmedStyleCuesAndStyleNameFromShoeBagEcho() {
        let unconfirmed = StylingAttributeEvidence(
            attribute: "style", source: "ai_recognition",
            confirmationState: "ai_unconfirmed", confidence: 0, originalItemID: "shoe"
        )
        var shoe = StylingGarment(
            id: "shoe", name: "鞋", role: .shoes,
            styleCues: ["minimal"], styleName: "minimal"
        )
        shoe.fieldConfidence = ["style": 0, "styleName": 0]
        shoe.fieldEvidence = [
            "style": unconfirmed,
            "styleName": StylingAttributeEvidence(
                attribute: "styleName", source: "ai_recognition",
                confirmationState: "ai_unconfirmed", confidence: 0, originalItemID: "shoe"
            )
        ]
        var bag = StylingGarment(
            id: "bag", name: "包", role: .bag,
            styleCues: ["minimal"], styleName: "minimal"
        )
        bag.fieldConfidence = ["style": 0, "styleName": 0]
        bag.fieldEvidence = [
            "style": StylingAttributeEvidence(
                attribute: "style", source: "ai_recognition",
                confirmationState: "ai_unconfirmed", confidence: 0, originalItemID: "bag"
            ),
            "styleName": StylingAttributeEvidence(
                attribute: "styleName", source: "ai_recognition",
                confirmationState: "ai_unconfirmed", confidence: 0, originalItemID: "bag"
            )
        ]

        let rejected = StylingStyleBookEvaluator.evaluate(
            garments: [shoe, bag], body: nil, request: StylingRequest()
        )
        #expect(!rejected.contains { $0.id == "shoe-bag-style-echo" })

        let legacy = StylingStyleBookEvaluator.evaluate(
            garments: [
                StylingGarment(id: "legacy-shoe", name: "旧鞋", role: .shoes, styleCues: ["minimal"]),
                StylingGarment(id: "legacy-bag", name: "旧包", role: .bag, styleName: "minimal")
            ],
            body: nil, request: StylingRequest()
        )
        #expect(legacy.contains { $0.id == "shoe-bag-style-echo" })
    }

    @Test func colorRelationChangesAreScoredFromMeasuredValueAndChromaEvidence() async throws {
        let candidate = StylingCandidate(garmentIDs: ["top", "bottom"], styleDirection: "日常")
        func score(_ topHex: String, _ bottomHex: String) async throws -> StylingEvaluation {
            try await StylingRuleEvaluator().evaluate(candidate, garments: [
                StylingGarment(id: "top", name: "上衣", role: .top, colorHex: topHex, colorFamily: "棕"),
                StylingGarment(id: "bottom", name: "下装", role: .bottom, colorHex: bottomHex, colorFamily: "棕")
            ], preferences: StylingPreferenceProfile(), body: nil, request: StylingRequest())
        }
        let close = try await score("#806040", "#806044")
        let contrast = try await score("#F2E8D8", "#202020")
        let closeEvidence = close.styleBookEvidence ?? []
        let contrastEvidence = contrast.styleBookEvidence ?? []
        #expect(closeEvidence.contains { $0.id == "color-value-contrast" })
        #expect(contrastEvidence.first { $0.id == "color-value-contrast" }?.score != closeEvidence.first { $0.id == "color-value-contrast" }?.score)
        #expect(contrast.dimensionScores.first { $0.dimension == StylingScoreDimension.visualHarmony }?.explanation.contains("明度") == true)
    }

    @Test func silhouetteMaterialAndLayeringChangesHaveDistinctTraceableEvidence() async throws {
        let candidate = StylingCandidate(garmentIDs: ["top", "bottom", "coat"], styleDirection: "日常")
        func evaluate(_ topFit: String, _ topLength: String, _ bottomRise: String,
                      _ topThickness: String, _ coatThickness: String,
                      _ topFeel: String) async throws -> StylingEvaluation {
            try await StylingRuleEvaluator().evaluate(candidate, garments: [
                StylingGarment(id: "top", name: "内搭", role: .top, fit: topFit, length: topLength,
                    materialFeel: topFeel, thickness: topThickness),
                StylingGarment(id: "bottom", name: "裤子", role: .bottom, materialFeel: topFeel.contains("crisp") ? "crisp" : "soft", waistRise: bottomRise),
                StylingGarment(id: "coat", name: "外套", role: .outerwear, materialFeel: "structured", thickness: coatThickness, coatLength: "long")
            ], preferences: StylingPreferenceProfile(), body: BodyProportionProfile(torsoToLegs: 0.76, confidence: 0.8), request: StylingRequest())
        }
        let balanced = try await evaluate("regular", "short", "high", "light", "heavy", "soft drape")
        let looseLong = try await evaluate("oversized", "long", "low", "heavy", "light", "crisp structured")
        let a = balanced.styleBookEvidence ?? []
        let b = looseLong.styleBookEvidence ?? []
        #expect(a.contains { $0.id == "silhouette-length-waistline" })
        #expect(b.contains { $0.id == "silhouette-length-waistline" })
        #expect(a.contains { $0.id == "proportion-body-fit-joint" })
        #expect(a.contains { $0.id == "layering-thickness-progression" && $0.score == 90 })
        #expect(b.contains { $0.id == "layering-thickness-progression" && $0.score == 72 })
        #expect(a.contains { $0.id == "material-structured-soft-pair" })
        #expect(!b.contains { $0.id == "material-structured-soft-pair" })
    }

    @Test func shoeAndBagStyleEchoUsesObservedCuesAndMissingFactsRemainNeutral() async throws {
        let candidate = StylingCandidate(garmentIDs: ["shoe", "bag"], styleDirection: "日常")
        let matched = try await StylingRuleEvaluator().evaluate(candidate, garments: [
            StylingGarment(id: "shoe", name: "鞋", role: .shoes, styleCues: ["极简"]),
            StylingGarment(id: "bag", name: "包", role: .bag, styleCues: ["极简"])
        ], preferences: StylingPreferenceProfile(), body: nil, request: StylingRequest())
        let unmatched = try await StylingRuleEvaluator().evaluate(candidate, garments: [
            StylingGarment(id: "shoe", name: "鞋", role: .shoes),
            StylingGarment(id: "bag", name: "包", role: .bag)
        ], preferences: StylingPreferenceProfile(), body: nil, request: StylingRequest())
        #expect((matched.styleBookEvidence ?? []).contains { $0.id == "shoe-bag-style-echo" && $0.score == 90 })
        #expect(!(unmatched.styleBookEvidence ?? []).contains { $0.id == "shoe-bag-style-echo" })
        #expect(matched.dimensionScores.first { $0.dimension == .visualHarmony }?.score != nil)
    }

    @Test func wholeOutfitAestheticEvidenceExplainsVisualCenterColorRhythmAndMaterialLayers() async throws {
        let candidate = StylingCandidate(garmentIDs: ["top", "bottom", "coat"], styleDirection: "极简")
        let garments = [
            StylingGarment(id: "top", name: "短款上衣", role: .top, colorHex: "#E8E0D4",
                isAccent: true, styleCues: ["极简"], fit: "regular", length: "cropped",
                materialFeel: "soft drape", thickness: "light"),
            StylingGarment(id: "bottom", name: "直筒裤", role: .bottom, colorHex: "#333333",
                styleCues: ["通勤"], fit: "regular", thickness: "medium", waistRise: "high"),
            StylingGarment(id: "coat", name: "长外套", role: .outerwear, colorHex: "#777777",
                styleCues: ["极简"], materialFeel: "structured", thickness: "heavy", coatLength: "long")
        ]
        let result = try await StylingRuleEvaluator().evaluate(
            candidate, garments: garments, preferences: StylingPreferenceProfile(),
            body: nil, request: StylingRequest()
        )
        let evidence = result.outfitAestheticEvidence ?? []
        #expect(evidence.contains { $0.id == "outfit-visual-center" && $0.garmentIDs == ["top"] })
        #expect(evidence.contains { $0.id == "outfit-color-hierarchy" && $0.observedFacts.count == 3 })
        #expect(evidence.contains { $0.id == "outfit-silhouette-rhythm" })
        #expect(evidence.contains { $0.id == "outfit-material-layering" })
        #expect(evidence.contains { $0.id == "outfit-style-fusion" })
        #expect(result.dimensionScores.first { $0.dimension == .visualHarmony }?.explanation.contains("整套造型关系") == true)
    }

    @Test func wholeOutfitProfileContextChangesWithExplicitEmphasisButUnknownBodyStaysNeutral() async throws {
        let candidate = StylingCandidate(garmentIDs: ["top", "bottom"], styleDirection: "日常")
        let garments = [
            StylingGarment(id: "top", name: "短上衣", role: .top, fit: "regular", length: "cropped"),
            StylingGarment(id: "bottom", name: "高腰裤", role: .bottom, waistRise: "high")
        ]
        func run(_ body: BodyProportionProfile?) async throws -> StylingEvaluation {
            try await StylingRuleEvaluator().evaluate(
                candidate, garments: garments, preferences: StylingPreferenceProfile(),
                body: body, request: StylingRequest()
            )
        }
        let unknown = try await run(nil)
        let prefersWaist = try await run(BodyProportionProfile(
            torsoToLegs: 0.68, preferredEmphasis: ["腰线"], confidence: 0.82
        ))
        let avoidsWaist = try await run(BodyProportionProfile(
            torsoToLegs: 0.68, avoidEmphasis: ["腰线"], confidence: 0.82
        ))
        let unknownEvidence = unknown.outfitAestheticEvidence ?? []
        let preferredEvidence = prefersWaist.outfitAestheticEvidence ?? []
        let avoidedEvidence = avoidsWaist.outfitAestheticEvidence ?? []
        #expect(!unknownEvidence.contains { $0.id == "outfit-profile-proportion-context" })
        #expect(preferredEvidence.first { $0.id == "outfit-profile-proportion-context" }?.score == 84)
        #expect(avoidedEvidence.first { $0.id == "outfit-profile-proportion-context" }?.score == 72)
        #expect(!unknown.hasHardViolation && !prefersWaist.hasHardViolation && !avoidsWaist.hasHardViolation)
    }

    @Test func historicalContinuityAndGrowthAreExplainedWithoutDoubleScoring() async throws {
        let candidate = StylingCandidate(garmentIDs: ["top", "bottom"], styleDirection: "复古")
        let garments = [
            StylingGarment(id: "top", name: "复古衬衫", role: .top, styleCues: ["复古"]),
            StylingGarment(id: "bottom", name: "直筒裤", role: .bottom, styleCues: ["复古"])
        ]
        let preferences = StylingPreferenceProfile(
            styleDNAGrowth: ["尝试更轻松的混搭"],
            styleTrackStyleWeights: ["复古": 0.9]
        )
        let result = try await StylingRuleEvaluator().evaluate(
            candidate, garments: garments, preferences: preferences,
            body: nil, request: StylingRequest()
        )
        let continuity = result.outfitAestheticEvidence?.first { $0.id == "outfit-profile-continuity" }
        #expect(continuity != nil)
        #expect(continuity?.score == nil)
        #expect(continuity?.explanation.contains("不重复增加") == true)
        #expect(continuity?.observedFacts.contains("复古") == true)
    }

    @Test func wholeOutfitEvaluationIgnoresAIUnconfirmedColorAndStyleFacts() async throws {
        func uncertain(_ id: String, _ role: StylingGarmentRole, _ hex: String, _ cue: String) -> StylingGarment {
            StylingGarment(
                id: id, name: id, role: role, colorHex: hex, styleCues: [cue],
                fieldConfidence: ["color": 0, "style": 0],
                fieldEvidence: [
                    "color": StylingAttributeEvidence(attribute: "color", source: "ai_recognition",
                        confirmationState: "ai_unconfirmed", confidence: 0, originalItemID: id),
                    "style": StylingAttributeEvidence(attribute: "style", source: "ai_recognition",
                        confirmationState: "ai_unconfirmed", confidence: 0, originalItemID: id)
                ]
            )
        }
        let result = try await StylingRuleEvaluator().evaluate(
            StylingCandidate(garmentIDs: ["top", "bottom"], styleDirection: "复古"),
            garments: [
                uncertain("top", .top, "#000000", "复古"),
                uncertain("bottom", .bottom, "#FFFFFF", "复古")
            ],
            preferences: StylingPreferenceProfile(preferredStyleFamilies: ["复古"]),
            body: nil, request: StylingRequest()
        )
        let evidence = result.outfitAestheticEvidence ?? []
        #expect(!evidence.contains { $0.id == "outfit-color-hierarchy" })
        #expect(!evidence.contains { $0.id == "outfit-style-fusion" })
        #expect(!result.hasHardViolation)
    }

    @Test func wholeOutfitBodyEvaluationIgnoresUnconfirmedLengthAndWaistRise() async throws {
        let garments = [
            StylingGarment(id: "top", name: "短上衣", role: .top, length: "cropped",
                fieldConfidence: ["length": 0]),
            StylingGarment(id: "bottom", name: "高腰裤", role: .bottom, waistRise: "high",
                fieldConfidence: ["waistRise": 0])
        ]
        let result = try await StylingRuleEvaluator().evaluate(
            StylingCandidate(garmentIDs: ["top", "bottom"], styleDirection: "日常"),
            garments: garments, preferences: StylingPreferenceProfile(),
            body: BodyProportionProfile(torsoToLegs: 0.68, preferredEmphasis: ["腰线"], confidence: 0.9),
            request: StylingRequest()
        )
        let evidence = result.outfitAestheticEvidence ?? []
        #expect(!evidence.contains { $0.id == "outfit-profile-proportion-context" })
        #expect(!evidence.contains { $0.id == "outfit-silhouette-rhythm" })
        #expect(!result.hasHardViolation)
    }

    @Test func personalFitGuidanceUsesConfirmedBodyAndGarmentFactsOnly() async throws {
        let candidate = StylingCandidate(garmentIDs: ["top", "bottom"], styleDirection: "日常")
        let garments = [
            StylingGarment(id: "top", name: "短上衣", role: .top, fit: "regular", length: "cropped"),
            StylingGarment(id: "bottom", name: "高腰裤", role: .bottom, fit: "wide", waistRise: "high")
        ]
        let body = BodyProportionProfile(
            torsoToLegs: 0.68, shoulderToHip: 1.08,
            preferredEmphasis: ["腰线"], confidence: 0.86
        )
        let result = try await StylingRuleEvaluator().evaluate(
            candidate, garments: garments, preferences: StylingPreferenceProfile(),
            body: body, request: StylingRequest()
        )
        let evidence = result.personalFitEvidence ?? []
        let waist = evidence.first { $0.id == "personal-fit-waistline" }
        #expect(waist != nil)
        #expect(waist?.bodyFacts.contains("torsoToLegs=0.68") == true)
        #expect(waist?.garmentFacts.contains("top:length=cropped") == true)
        #expect(waist?.garmentFacts.contains("bottom:waistRise=high") == true)
        #expect(!result.hasHardViolation)
    }

    @Test func personalFitGuidanceStaysNeutralWhenBodyDataIsMissingOrLowConfidence() async throws {
        let candidate = StylingCandidate(garmentIDs: ["top", "bottom"], styleDirection: "日常")
        let garments = [
            StylingGarment(id: "top", name: "上衣", role: .top, fit: "slim", length: "short"),
            StylingGarment(id: "bottom", name: "裤子", role: .bottom, fit: "wide", waistRise: "high")
        ]
        for body in [nil, BodyProportionProfile(torsoToLegs: 0.68, preferredEmphasis: ["腰线"], confidence: 0.2)] {
            let result = try await StylingRuleEvaluator().evaluate(
                candidate, garments: garments, preferences: StylingPreferenceProfile(),
                body: body, request: StylingRequest()
            )
            #expect(!(result.personalFitEvidence ?? []).contains { $0.domain == "waistline" || $0.domain == "volumeBalance" })
            #expect(!result.hasHardViolation)
        }
    }

    @Test func personalFitGuidanceDoesNotUseUnconfirmedGarmentFields() async throws {
        let candidate = StylingCandidate(garmentIDs: ["top", "bottom"], styleDirection: "日常")
        let garments = [
            StylingGarment(id: "top", name: "短上衣", role: .top, length: "cropped",
                fieldConfidence: ["length": 0]),
            StylingGarment(id: "bottom", name: "高腰裤", role: .bottom, waistRise: "high",
                fieldEvidence: ["waistRise": StylingAttributeEvidence(
                    attribute: "waistRise", source: "ai_recognition",
                    confirmationState: "ai_unconfirmed", confidence: 0, originalItemID: "bottom"
                )])
        ]
        let result = try await StylingRuleEvaluator().evaluate(
            candidate, garments: garments, preferences: StylingPreferenceProfile(),
            body: BodyProportionProfile(torsoToLegs: 0.68, preferredEmphasis: ["腰线"], confidence: 0.9),
            request: StylingRequest()
        )
        #expect(!(result.personalFitEvidence ?? []).contains { $0.id == "personal-fit-waistline" })
        #expect(!result.hasHardViolation)
    }

    @Test func personalFitPreferencesAndGrowthRemainAdvisoryAndDoNotChangeScores() async throws {
        let candidate = StylingCandidate(garmentIDs: ["top", "bottom"], styleDirection: "日常")
        let garments = [
            StylingGarment(id: "top", name: "短上衣", role: .top, silhouette: "relaxed", fit: "regular", length: "cropped"),
            StylingGarment(id: "bottom", name: "直筒裤", role: .bottom, silhouette: "straight", fit: "regular")
        ]
        let baseline = try await StylingRuleEvaluator().evaluate(
            candidate, garments: garments, preferences: StylingPreferenceProfile(),
            body: nil, request: StylingRequest()
        )
        let preferences = StylingPreferenceProfile(
            preferredSilhouettes: ["relaxed"],
            styleDNAGrowth: ["尝试 relaxed 轮廓"]
        )
        let guided = try await StylingRuleEvaluator().evaluate(
            candidate, garments: garments, preferences: preferences,
            body: nil, request: StylingRequest()
        )
        let fitEvidence = guided.personalFitEvidence ?? []
        #expect(fitEvidence.contains { $0.domain == "silhouettePreference" })
        #expect(fitEvidence.contains { $0.domain == "growthExploration" })
        #expect(guided.dimensionScores.count == baseline.dimensionScores.count)
        #expect(guided.findings == baseline.findings)
        #expect(!guided.hasHardViolation)
        #expect(fitEvidence.allSatisfy { !$0.suggestion.isEmpty && $0.confidence <= 0.9 })
    }

    @Test func unconfirmedSilhouetteDoesNotEarnPersonalPreferenceBonus() async throws {
        let candidate = StylingCandidate(garmentIDs: ["top", "bottom"], styleDirection: "日常")
        let garments = [
            StylingGarment(id: "top", name: "上衣", role: .top, silhouette: "relaxed",
                fieldConfidence: ["silhouette": 0],
                fieldEvidence: ["silhouette": StylingAttributeEvidence(
                    attribute: "silhouette", source: "ai_recognition",
                    confirmationState: "ai_unconfirmed", confidence: 0, originalItemID: "top"
                )]),
            StylingGarment(id: "bottom", name: "裤子", role: .bottom)
        ]
        let result = try await StylingRuleEvaluator().evaluate(
            candidate, garments: garments,
            preferences: StylingPreferenceProfile(preferredSilhouettes: ["relaxed"]),
            body: nil, request: StylingRequest()
        )
        #expect(result.styleProfileEvidence?.contains { $0.id == "profile-liked-fits" } != true)
        #expect(result.dimensionScores.first { $0.dimension == StylingScoreDimension.personalStyle }?.score == 75)
    }

}


extension StylingStyleBookTests {
    @Test func knowledgeEvidenceCanBeAttachedWithoutChangingStyleBookScore() throws {
        let original = StylingStyleBookEvidence(id: "rule", domain: "color", dimension: .visualHarmony,
            score: 82, confidence: 0.8, garmentIDs: ["top"], observedFacts: ["top:white"], guidance: "色彩关系")
        let reference = KnowledgeEvidenceReference(knowledgeID: "anchor-1", library: .anchor,
            dataVersion: "v3", relatedGarmentIDs: ["top"])
        let match = StylingKnowledgeMatchEvidence(id: "anchor:anchor-1:v3", reference: reference,
            dimension: .visualHarmony, confidence: 0.7, observedFacts: ["top:role=top"], explanation: "适用角色命中")
        let attached = try #require(original.attachingKnowledge([match]))
        #expect(attached.score == original.score)
        #expect(attached.knowledgeEvidence?.first?.reference.knowledgeID == "anchor-1")
    }
}


extension StylingStyleBookTests {
    @Test func styleBookIgnoresUnconfirmedColorMaterialThicknessAndSilhouetteFacts() async throws {
        let garments = [
            StylingGarment(
                id: "top", name: "上衣", role: .top,
                colorHex: "#FF0000", colorFamily: "红色", colorTone: "warm",
                silhouette: "relaxed", fit: "oversized", length: "cropped",
                fabric: "麂皮", materialFeel: "crisp", thickness: "light",
                structure: "structured", sheen: "glossy", knit: "chunky",
                fieldConfidence: [
                    "color": 0, "fit": 0, "silhouette": 0, "length": 0,
                    "fabric": 0, "materialFeel": 0, "structure": 0,
                    "sheen": 0, "knit": 0, "thickness": 0
                ],
                fieldEvidence: [
                    "color": StylingAttributeEvidence(attribute: "color", source: "ai_recognition",
                        confirmationState: "ai_unconfirmed", confidence: 0, originalItemID: "top"),
                    "fit": StylingAttributeEvidence(attribute: "fit", source: "ai_recognition",
                        confirmationState: "ai_unconfirmed", confidence: 0, originalItemID: "top"),
                    "silhouette": StylingAttributeEvidence(attribute: "silhouette", source: "ai_recognition",
                        confirmationState: "ai_unconfirmed", confidence: 0, originalItemID: "top"),
                    "length": StylingAttributeEvidence(attribute: "length", source: "ai_recognition",
                        confirmationState: "ai_unconfirmed", confidence: 0, originalItemID: "top"),
                    "fabric": StylingAttributeEvidence(attribute: "fabric", source: "ai_recognition",
                        confirmationState: "ai_unconfirmed", confidence: 0, originalItemID: "top"),
                    "materialFeel": StylingAttributeEvidence(attribute: "materialFeel", source: "ai_recognition",
                        confirmationState: "ai_unconfirmed", confidence: 0, originalItemID: "top"),
                    "structure": StylingAttributeEvidence(attribute: "structure", source: "ai_recognition",
                        confirmationState: "ai_unconfirmed", confidence: 0, originalItemID: "top"),
                    "sheen": StylingAttributeEvidence(attribute: "sheen", source: "ai_recognition",
                        confirmationState: "ai_unconfirmed", confidence: 0, originalItemID: "top"),
                    "knit": StylingAttributeEvidence(attribute: "knit", source: "ai_recognition",
                        confirmationState: "ai_unconfirmed", confidence: 0, originalItemID: "top"),
                    "thickness": StylingAttributeEvidence(attribute: "thickness", source: "ai_recognition",
                        confirmationState: "ai_unconfirmed", confidence: 0, originalItemID: "top")
                ]
            ),
            StylingGarment(
                id: "bottom", name: "下装", role: .bottom,
                colorHex: "#0000FF", colorFamily: "蓝色", colorTone: "cool",
                fit: "slim", materialFeel: "soft", thickness: "heavy", waistRise: "high",
                fieldConfidence: ["color": 0, "fit": 0, "waistRise": 0, "materialFeel": 0, "thickness": 0],
                fieldEvidence: [
                    "color": StylingAttributeEvidence(attribute: "color", source: "ai_recognition",
                        confirmationState: "ai_unconfirmed", confidence: 0, originalItemID: "bottom"),
                    "fit": StylingAttributeEvidence(attribute: "fit", source: "ai_recognition",
                        confirmationState: "ai_unconfirmed", confidence: 0, originalItemID: "bottom"),
                    "waistRise": StylingAttributeEvidence(attribute: "waistRise", source: "ai_recognition",
                        confirmationState: "ai_unconfirmed", confidence: 0, originalItemID: "bottom"),
                    "materialFeel": StylingAttributeEvidence(attribute: "materialFeel", source: "ai_recognition",
                        confirmationState: "ai_unconfirmed", confidence: 0, originalItemID: "bottom"),
                    "thickness": StylingAttributeEvidence(attribute: "thickness", source: "ai_recognition",
                        confirmationState: "ai_unconfirmed", confidence: 0, originalItemID: "bottom")
                ]
            ),
            StylingGarment(
                id: "coat", name: "外套", role: .outerwear,
                materialFeel: "structured", thickness: "heavy",
                fieldConfidence: ["thickness": 0, "materialFeel": 0],
                fieldEvidence: [
                    "thickness": StylingAttributeEvidence(attribute: "thickness", source: "ai_recognition",
                        confirmationState: "ai_unconfirmed", confidence: 0, originalItemID: "coat"),
                    "materialFeel": StylingAttributeEvidence(attribute: "materialFeel", source: "ai_recognition",
                        confirmationState: "ai_unconfirmed", confidence: 0, originalItemID: "coat")
                ]
            )
        ]
        let result = try await StylingRuleEvaluator().evaluate(
            StylingCandidate(garmentIDs: garments.map(\.id), styleDirection: "日常"),
            garments: garments, preferences: StylingPreferenceProfile(),
            body: nil, request: StylingRequest()
        )
        let evidence = result.styleBookEvidence ?? []
        for id in [
            "color.maximum-three-families", "color-value-contrast",
            "silhouette-volume-balance", "silhouette-short-top-high-rise",
            "silhouette-length-waistline", "layering-thickness-progression",
            "material-structured-soft-pair", "material-single-gloss-focus"
        ] {
            #expect(!evidence.contains { $0.id == id })
        }
    }

    @Test func styleBookSkipsPairedEvidenceWhenEitherGarmentFactIsUnconfirmed() async throws {
        let garments = [
            StylingGarment(
                id: "shoe", name: "鞋", role: .shoes, colorTone: "warm",
                fieldConfidence: ["color": 0],
                fieldEvidence: ["color": StylingAttributeEvidence(
                    attribute: "color", source: "ai_recognition",
                    confirmationState: "ai_unconfirmed", confidence: 0, originalItemID: "shoe"
                )]
            ),
            StylingGarment(id: "bag", name: "包", role: .bag, colorTone: "cool"),
            StylingGarment(id: "top", name: "短上衣", role: .top, length: "cropped"),
            StylingGarment(
                id: "bottom", name: "高腰裤", role: .bottom, waistRise: "high",
                fieldEvidence: ["waistRise": StylingAttributeEvidence(
                    attribute: "waistRise", source: "ai_recognition",
                    confirmationState: "ai_unconfirmed", confidence: 0, originalItemID: "bottom"
                )]
            )
        ]
        let result = try await StylingRuleEvaluator().evaluate(
            StylingCandidate(garmentIDs: garments.map(\.id), styleDirection: "日常"),
            garments: garments, preferences: StylingPreferenceProfile(),
            body: nil, request: StylingRequest()
        )
        let evidence = result.styleBookEvidence ?? []
        #expect(!evidence.contains { $0.id == "color-shoe-bag-tone" })
        #expect(!evidence.contains { $0.id == "silhouette-length-waistline" })
    }

    @Test func styleBookKeepsManuallyConfirmedAndLegacyMetadataFreeFacts() async throws {
        let garments = [
            StylingGarment(
                id: "top", name: "挺括上衣", role: .top,
                colorFamily: "红色", materialFeel: "crisp",
                fieldEvidence: [
                    "colorName": StylingAttributeEvidence(attribute: "colorName", source: "manual",
                        confirmationState: "manually_confirmed", confidence: 1, originalItemID: "top"),
                    "materialFeel": StylingAttributeEvidence(attribute: "materialFeel", source: "manual",
                        confirmationState: "manually_confirmed", confidence: 1, originalItemID: "top")
                ]
            ),
            StylingGarment(
                id: "bottom", name: "柔软下装", role: .bottom,
                colorFamily: "蓝色", materialFeel: "soft"
            )
        ]
        let result = try await StylingRuleEvaluator().evaluate(
            StylingCandidate(garmentIDs: garments.map(\.id), styleDirection: "日常"),
            garments: garments, preferences: StylingPreferenceProfile(),
            body: nil, request: StylingRequest()
        )
        let evidence = result.styleBookEvidence ?? []
        #expect(evidence.contains { $0.id == "color.maximum-three-families" })
        #expect(evidence.contains { $0.id == "material-structured-soft-pair" })
    }
}


extension StylingStyleBookTests {
    @Test func nonFiniteAndOutOfRangeBodyRatiosDoNotProduceProportionEvidence() async throws {
        let garments = [
            StylingGarment(id: "ratio-top", name: "短款上衣", role: .top, fit: "regular", length: "short"),
            StylingGarment(id: "ratio-bottom", name: "高腰裤", role: .bottom, waistRise: "high")
        ]
        let candidate = StylingCandidate(garmentIDs: garments.map(\.id), styleDirection: "日常")
        for ratio in [Double.infinity, Double.nan, 2.0] {
            let result = try await StylingRuleEvaluator().evaluate(
                candidate, garments: garments, preferences: StylingPreferenceProfile(),
                body: BodyProportionProfile(torsoToLegs: ratio, confidence: 0.8), request: StylingRequest()
            )
            let evidence = result.styleBookEvidence ?? []
            #expect(!evidence.contains { $0.id == "proportion-body-fit-joint" })
            #expect(!evidence.contains { $0.id == "proportion-measured-body-context" })
        }

        let valid = try await StylingRuleEvaluator().evaluate(
            candidate, garments: garments, preferences: StylingPreferenceProfile(),
            body: BodyProportionProfile(torsoToLegs: 0.76, confidence: 0.8), request: StylingRequest()
        )
        let validEvidence = valid.styleBookEvidence ?? []
        #expect(validEvidence.contains { $0.id == "proportion-body-fit-joint" })
        #expect(validEvidence.contains { $0.id == "proportion-measured-body-context" })
    }
}


extension StylingStyleBookTests {

    @Test func styleBookLayeringEvidenceIsStableAcrossInputPermutations() {
        func evidence(_ garments: [StylingGarment]) -> StylingStyleBookEvidence? {
            StylingStyleBookEvaluator.evaluate(
                garments: garments, body: nil, request: StylingRequest()
            ).first { $0.id == "layering-thickness-progression" }
        }

        let lightTop = StylingGarment(
            id: "top-b", name: "轻薄上衣", role: .top, thickness: "轻薄"
        )
        let heavyTop = StylingGarment(
            id: "top-a", name: "厚重上衣", role: .top, thickness: "厚重"
        )
        let differentThickness = [
            [lightTop, heavyTop],
            [heavyTop, lightTop]
        ].compactMap(evidence)
        #expect(differentThickness.count == 2)
        #expect(differentThickness.allSatisfy { $0.garmentIDs == ["top-a", "top-b"] })
        #expect(differentThickness.allSatisfy {
            $0.observedFacts == ["top-a:thickness=3", "top-b:thickness=1"]
        })
        #expect(differentThickness.allSatisfy { $0.score == 90 })

        let sameThickness = [
            StylingGarment(id: "same-c", name: "中等上衣C", role: .top, thickness: "中等"),
            StylingGarment(id: "same-a", name: "中等上衣A", role: .top, thickness: "中等"),
            StylingGarment(id: "same-b", name: "中等上衣B", role: .top, thickness: "中等")
        ]
        let sameThicknessPermutations = [
            sameThickness,
            Array(sameThickness.reversed()),
            [sameThickness[1], sameThickness[2], sameThickness[0]]
        ].compactMap(evidence)
        #expect(sameThicknessPermutations.count == 3)
        #expect(sameThicknessPermutations.allSatisfy {
            $0.garmentIDs == ["same-a", "same-b", "same-c"]
        })
        #expect(sameThicknessPermutations.allSatisfy {
            $0.observedFacts == [
                "same-a:thickness=2", "same-b:thickness=2", "same-c:thickness=2"
            ]
        })
        #expect(sameThicknessPermutations.allSatisfy { $0.score == 90 })

        let outerwear = StylingGarment(
            id: "coat-a", name: "轻薄外套", role: .outerwear, thickness: "轻薄"
        )
        let mixedRole = [
            [outerwear, heavyTop],
            [heavyTop, outerwear]
        ].compactMap(evidence)
        #expect(mixedRole.count == 2)
        #expect(mixedRole.allSatisfy { $0.garmentIDs == ["top-a", "coat-a"] })
        #expect(mixedRole.allSatisfy {
            $0.observedFacts == ["top-a:thickness=3", "coat-a:thickness=1"]
        })
        #expect(mixedRole.allSatisfy { $0.score == 72 })
    }

    @Test func styleBookColorFamiliesExcludeWhitespaceAndKeepRealGarmentIDs() {
        func colorEvidence(_ garments: [StylingGarment]) -> StylingStyleBookEvidence? {
            StylingStyleBookEvaluator.evaluate(
                garments: garments, body: nil, request: StylingRequest()
            ).first { $0.id == "color.maximum-three-families" }
        }

        let whitespaceOnly = colorEvidence([
            StylingGarment(id: "blank-a", name: "空色A", role: .top, colorFamily: "  "),
            StylingGarment(id: "blank-b", name: "空色B", role: .bottom, colorFamily: "\t\n")
        ])
        let blankMixedWithOneRealColor = colorEvidence([
            StylingGarment(id: "blank-mixed", name: "空色", role: .top, colorFamily: " "),
            StylingGarment(id: "real-red", name: "红色下装", role: .bottom, colorFamily: "红")
        ])
        let multipleWhitespaceAndRealColors = colorEvidence([
            StylingGarment(id: "blank-a", name: "空色A", role: .top, colorFamily: " "),
            StylingGarment(id: "blank-b", name: "空色B", role: .outerwear, colorFamily: "\n"),
            StylingGarment(id: "real-red", name: "红色上衣", role: .top, colorFamily: " 红 "),
            StylingGarment(id: "real-blue", name: "蓝色下装", role: .bottom, colorFamily: "蓝")
        ])

        #expect(whitespaceOnly == nil)
        #expect(blankMixedWithOneRealColor == nil)
        #expect(multipleWhitespaceAndRealColors?.score == 92)
        #expect(multipleWhitespaceAndRealColors?.garmentIDs == ["real-red", "real-blue"])
        #expect(multipleWhitespaceAndRealColors?.observedFacts == ["real-red:红", "real-blue:蓝"])
    }
}


extension StylingStyleBookTests {
    @Test func styleBookGenderInclusiveEvidenceIgnoresMutatedInvalidBodyConfidence() throws {
        let garments = [
            StylingGarment(id: "line-top", name: "上衣", role: .top, garmentLine: "mens", fit: "regular")
        ]
        func confidence(_ body: BodyProportionProfile?) -> Double? {
            StylingStyleBookEvaluator.evaluate(
                garments: garments, body: body, request: StylingRequest()
            ).first { $0.id == "gender-inclusive-fit-over-label" }?.confidence
        }

        let neutral = try #require(confidence(nil))
        for invalid in [Double.nan, .infinity, -.infinity, -0.01, 1.01] {
            var body = BodyProportionProfile(torsoToLegs: 0.76, confidence: 0.8)
            body.confidence = invalid
            #expect(confidence(body) == neutral)
        }

        var validBody = BodyProportionProfile(torsoToLegs: 0.76, confidence: 0.8)
        validBody.confidence = 0.8
        #expect(confidence(validBody) == 0.69)
        #expect(confidence(validBody) != neutral)
    }
}


extension StylingStyleBookTests {
    @Test func styleBookGenderInclusiveEvidenceRequiresConfirmedGarmentLine() {
        let zeroConfidence = StylingGarment(
            id: "line-zero", name: "未确认线别", role: .top, garmentLine: "mens",
            fieldConfidence: ["line": 0]
        )
        let aiUnconfirmed = StylingGarment(
            id: "line-ai", name: "AI未确认线别", role: .top, garmentLine: "womens",
            fieldEvidence: ["line": StylingAttributeEvidence(
                attribute: "line", source: "ai_recognition",
                confirmationState: "ai_unconfirmed", confidence: 0, originalItemID: "line-ai"
            )]
        )
        let manuallyConfirmed = StylingGarment(
            id: "line-confirmed", name: "已确认线别", role: .top, garmentLine: "mens",
            fieldEvidence: ["line": StylingAttributeEvidence(
                attribute: "line", source: "manual",
                confirmationState: "manually_confirmed", confidence: 1, originalItemID: "line-confirmed"
            )]
        )
        let legacyWithoutEvidence = StylingGarment(
            id: "line-legacy", name: "旧数据线别", role: .top, garmentLine: "womens"
        )

        func evidence(_ garment: StylingGarment) -> StylingStyleBookEvidence? {
            StylingStyleBookEvaluator.evaluate(
                garments: [garment], body: nil, request: StylingRequest()
            ).first { $0.id == "gender-inclusive-fit-over-label" }
        }

        #expect(evidence(zeroConfidence) == nil)
        #expect(evidence(aiUnconfirmed) == nil)
        #expect(evidence(manuallyConfirmed)?.observedFacts == ["line-confirmed:line=mens", "line-confirmed:fit=unknown"])
        #expect(evidence(legacyWithoutEvidence)?.observedFacts.contains("line-legacy:line=womens") == true)
    }
}
