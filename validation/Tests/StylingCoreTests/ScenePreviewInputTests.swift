import Foundation
import Testing
@testable import StylingCore

struct ScenePreviewInputTests {
    #if DEBUG
    @Test func lockedSuedeWithManualStyleKeepsRainAndCyclingEvidence() async throws {
        var base = fixture(nil, length: "full")
        base.lockedItemId = "shoe"
        base.city.forDate = base.dateKey
        base.items[0].name = "复古衬衫"
        base.items[0].style = ["复古"]
        var flats = base.items[2]
        flats.id = "flats"
        flats.name = "平底鞋"
        base.items.append(flats)
        base.items[2].name = "细跟鞋"
        base.items[2].tags = ["stiletto"]
        let form = try #require(StylingPreviewResults.FormStyle("复古", choices: [(id: "a", tags: ["复古"])]))
        for (fabric, sky, wet) in [("麂皮", "小雨", true), ("Suede", "小雨", true),
                                   ("not suede", "小雨", false), ("Suede", "晴", false)] {
            base.items[2].fabric = fabric
            base.city.sky = sky
            let dated = StylingPreviewResults.datedInput(base)
            let trip = StylingPreviewResults.trip(dated, mode: "骑行", length: "20分钟内", outdoor: nil)
            let input = StylingPreviewResults.sceneInput(dated, travel: trip)
            let result = try await LegacyStylingShadowRunner.outfitPlanner.run(input: input, profile: Profile(),
                personalizationEnabled: false, currentFormStyle: form.label)
            let card = try #require(StylingPreviewResults.shadow(result, formStyle: form, trip: (trip, input.items))
                .withTripAdvice(trip, items: input.items).markingVariants(of: input).looks.first)
            let scores = try #require(result.evaluations.first?.dimensionScores)
            let weather = try #require(scores.first { $0.dimension == .lifestyleFit })
            let text = card.reasons.joined()
            print("WET LOCK", fabric, sky, card.ids, weather.score, card.score ?? 0, text)
            #expect(Set(card.ids) == ["shirt", "pants", "shoe"])
            #expect(text.contains("「复古衬衫」记录的风格「复古」与本次选择相符"))
            #expect(text.contains("「细跟鞋」骑行"))
            #expect(weather.score == (wet ? 84 : 88))
            #expect(text.contains("沾水") == wet)
        }
    }

    @Test func sceneFormalityWithLockedShoes() async throws {
        var base = fixture(nil, length: "full")
        base.lockedItemId = "shoe"
        base.items[0].name = "通勤衬衫"
        base.items[0].source = "拍照识别"
        for (id, name, level) in [("casual", "休闲上衣", 2), ("formal", "正装衬衫", 4)] {
            var top = base.items[0]
            top.id = id
            top.name = name
            top.formality = level
            base.items.append(top)
        }
        func check(_ scene: Occasion, _ expected: String, fallback: Occasion? = nil, limited: Bool = false, holdShirt: Bool = false) async throws {
            var input = base
            if holdShirt { input.lockedItemId = "shirt" }
            if limited { input.items = Array(input.items.prefix(3)) }
            input.occasion = scene
            input.ctx.occasion = scene
            let trip = StylingPreviewResults.trip(input, mode: nil, length: nil, outdoor: nil)
            let prepared = StylingPreviewResults.sceneInput(input, travel: trip, fallbackOccasion: fallback)
            if let fallback {
                #expect(prepared.occasionText == (fallback == scene ? input.occasionText : nil))
                #expect(prepared.intent == .relaxed)
            }
            let result = try await LegacyStylingShadowRunner.outfitPlanner.run(input: prepared, profile: Profile())
            let card = try #require(StylingPreviewResults.shadow(result).looks.first)
            let candidate = try #require(result.candidates.first { Set($0.garmentIDs) == Set(card.ids) })
            let fit = try #require(result.evaluations.first { $0.candidateID == candidate.id }?
                .dimensionScores.first { $0.dimension == .occasionFit })
            let text = card.reasons.joined()
            print(scene.rawValue, card.ids, fit.score, text)
            if scene == .client {
                #expect(text.contains(expected == "formal" ? "正式度 4/5" : "正式度 3/5"))
                #expect(text.contains(expected == "formal" ? "「正装衬衫」" : "「通勤衬衫」"))
                #expect(text.contains("偏日常") == (expected == "shirt"))
            }
            #expect(Set(card.ids) == Set([expected, "pants", "shoe"]))
        }
        try await check(.commute, "shirt")
        try await check(.client, "formal")
        try await check(.interview, "formal")
        try await check(.casual, "casual")
        // applyV11 can repopulate cleared plan text from the same day's earlier brief.
        base.occasionText = "面试"
        base.intent = .relaxed
        try await check(.interview, "formal", fallback: .interview)
        try await check(.casual, "casual", fallback: .interview)
        base.occasionText = "休闲"
        try await check(.client, "formal", fallback: .casual)
        base.intent = nil
        base.occasionText = nil
        try await check(.client, "shirt", limited: true)
        base.items[0].fitExtreme = "oversize"
        try await check(.client, "shirt", holdShirt: true)
    }

    @Test func manualDefaultsAreNotDressCodeEvidenceInRain() async throws {
        var base = fixture(nil, length: "full")
        base.occasion = .client
        base.ctx.occasion = .client
        base.lockedItemId = "shoe"
        base.city.forDate = base.dateKey
        base.items[2].fabric = "麂皮"
        for source in ["手动", nil, "拍照识别"] {
            base.items[0].source = source
            base.items[0].formalityMayBeDefault = source == "拍照识别" ? true : nil
            let trip = StylingPreviewResults.trip(base, mode: "步行", length: nil, outdoor: nil)
            let input = StylingPreviewResults.sceneInput(base, travel: trip)
            let result = try await LegacyStylingShadowRunner.outfitPlanner.run(input: input, profile: Profile())
            let look = try #require(StylingPreviewResults.shadow(result, trip: (trip, input.items))
                .withTripAdvice(trip, items: input.items).looks.first)
            let text = look.reasons.joined()
            print("client rain", text)
            #expect(look.ids.contains("shoe") && text.contains("沾水"))
            #expect(!text.contains("3/5") && !text.contains("偏日常"))
            #expect(text.contains("正式度未确认"))
        }
    }

    @Test func datedRainFollowsRecordedShoeFabricAndKeepsLockedFallback() async throws {
        var base = fixture(nil, length: "full")
        base.lockedItemId = nil
        base.items[2].name = "棕色短靴"
        base.items[2].fabric = "麂皮"
        var other = base.items[2]
        other.id = "shoe2"
        other.name = "普通短靴"
        other.fabric = nil
        base.items.append(other)
        func check(_ sky: String, dated: Bool = true, risk: Bool, expected: String) async throws {
            base.city = City(forDate: dated ? base.dateKey : "2026-05-17", sky: sky,
                             feelsLike: 21, humidity: 55, wind: 1, isUnknown: false)
            let daily = StylingPreviewResults.datedInput(base)
            let trip = StylingPreviewResults.trip(daily, mode: "步行", length: "20分钟内", outdoor: nil)
            let input = StylingPreviewResults.sceneInput(daily, travel: trip)
            let result = try await LegacyStylingShadowRunner.outfitPlanner.run(input: input, profile: Profile(), noGuidance: true)
            let card = try #require(StylingPreviewResults.shadow(result, noGuidance: true, trip: (trip, input.items))
                .withTripAdvice(trip, items: input.items).markingVariants(of: input).looks.first)
            let weather = try #require(result.evaluations.first { $0.candidateID == result.candidates.first?.id }?
                .dimensionScores.first { $0.dimension == .lifestyleFit })
            let text = card.reasons.joined()
            print("rain shoe", sky, dated, card.ids, weather.score, card.score ?? -1, text)
            #expect(card.ids.contains(expected))
            #expect(weather.score == (risk ? 84 : 88))
            #expect(text.contains("「棕色短靴」") && text.contains("沾水") || !risk)
            #expect(text.contains("沾水") == risk)
        }
        try await check("小雨", risk: false, expected: "shoe2")
        base.lockedItemId = "shoe"
        try await check("小雨", risk: true, expected: "shoe")
        try await check("晴", risk: false, expected: "shoe")
        try await check("小雨", dated: false, risk: false, expected: "shoe")
        try await check("未知", risk: false, expected: "shoe")
        base.items[2].material = "皮革"
        try await check("小雨", risk: false, expected: "shoe")
        base.items[2].material = "非麂皮"
        try await check("小雨", risk: false, expected: "shoe")
        base.items[2].material = "帆布"
        base.items.removeLast()
        base.lockedItemId = nil
        try await check("雷阵雨", risk: true, expected: "shoe")
    }

    @Test func cyclingRanksEquivalentFlatsBeforeHeelsRegardlessOfID() async throws {
        var base = fixture(nil, length: "full")
        var second = base.items[2]
        second.id = "shoe2"
        base.items.append(second)
        func run(_ mode: String?) async throws -> (String, Double, Double) {
            let input = StylingPreviewResults.sceneInput(base, mode: mode)
            let result = try await LegacyStylingShadowRunner.outfitPlanner.run(input: input, profile: Profile())
            let candidate = try #require(result.candidates.first)
            #expect(!input.excluding.contains(candidate.garmentIDs.sorted()))
            let evaluation = try #require(result.evaluations.first { $0.candidateID == candidate.id })
            let practical = try #require(evaluation.dimensionScores.first { $0.dimension == .practicality })
            let shoe = try #require(candidate.garmentIDs.first { $0.hasPrefix("shoe") })
            print("shoe comparison", mode ?? "unknown", shoe, practical.score, evaluation.weightedScore)
            return (shoe, practical.score, evaluation.weightedScore)
        }
        for heel in [2, 3] {
            let flat = 5 - heel
            base.items[heel].tags = ["stiletto"]
            base.items[flat].tags = []
            base.lockedItemId = nil
            let bike = try await run("骑行")
            #expect(bike.0 == base.items[flat].id && bike.1 == 88)
            base.lockedItemId = base.items[heel].id
            let locked = try await run("骑行")
            #expect(locked.0 == base.items[heel].id && locked.1 == 83 && locked.2 < bike.2)
            for mode: String? in ["开车", nil] {
                let control = try await run(mode)
                #expect(control.1 == 88 && control.2 == bike.2)
            }
        }
        base.items.remove(at: 2)
        base.lockedItemId = nil
        let only = try await run("骑行")
        #expect(only.0 == "shoe2" && only.1 == 83)
        var alternate = base.items[0]
        alternate.id = "second-shirt"
        base.items.append(alternate)
        base.excluding = [["shirt", "pants", "shoe2"].sorted()]
        let swapped = try await run("骑行")
        #expect(swapped.0 == "shoe2" && swapped.1 == 83)
    }

    @Test func cyclingHeelWarningFollowsTheActualLockedShoe() async throws {
        var base = fixture(nil, length: "full")
        var heel = base.items[2]
        heel.id = "heel"
        heel.name = "黑色细跟鞋"
        heel.tags = ["stiletto"]
        base.items.append(heel)
        for (mode, lock, floor, warns) in [
            ("骑行", "heel", false, true), ("开车", "heel", false, false),
            ("骑行", "shoe", false, false), ("骑行", "heel", true, true)
        ] {
            base.lockedItemId = lock
            base.items[1].legLength = floor ? "floor" : "full"
            let trip = StylingPreviewResults.trip(base, mode: mode, length: "20分钟内", outdoor: nil)
            let input = StylingPreviewResults.sceneInput(base, travel: trip)
            let result = try await LegacyStylingShadowRunner.outfitPlanner.run(input: input, profile: Profile(), noGuidance: true)
            let card = try #require(StylingPreviewResults.shadow(result, noGuidance: true, trip: (trip, input.items))
                .withTripAdvice(trip, items: input.items).markingVariants(of: input).looks.first)
            let text = card.reasons.joined()
            print("cycle fixture", mode, lock, input.wornPenalty["heel"] ?? 0, card.score ?? -1, text)
            #expect(card.ids.contains(lock) && card.reasons.count <= 2)
            #expect(text.contains("「黑色细跟鞋」骑行") == warns)
            #expect(text.contains("拖地") == floor)
            #expect(text.components(separatedBy: "踩踏").count == (warns ? 2 : 1))
            if warns { #expect(text.contains("骑行") && !text.contains("没有发现明显的日常行动限制")) }
        }
    }

    @Test func plannerKeepsSelectedCoatFitWhenWalkingAdviceReplacesLineTwo() async throws {
        var base = fixture(nil, length: "full")
        base.city = City(forDate: base.dateKey, sky: "晴", feelsLike: 8, humidity: 55, wind: 1, isUnknown: false)
        base.items[0].name = "薄衬衫"
        base.items[1].minTemp = 5
        base.items[1].waistRise = "high"
        base.items[2].minTemp = 5
        base.items[2].name = "高跟鞋"
        var coat = base.items[0]
        coat.id = "winter-coat"
        coat.slot = .outer
        coat.name = "羊毛外套"
        coat.minTemp = 2
        coat.fitFeedback = "small"
        base.items.append(coat)
        base.lockedItemId = coat.id
        let trip = StylingPreviewResults.trip(base, mode: "步行", length: "1小时以上", outdoor: nil)
        for feedback in ["small", "fit", nil] {
            base.items[3].fitFeedback = feedback
            let input = StylingPreviewResults.sceneInput(base, travel: trip)
            let result = try await LegacyStylingShadowRunner.outfitPlanner.run(
                input: input, profile: Profile(), noGuidance: true, measuredHigherWaistCue: true)
            let evaluation = try #require(result.evaluations.first)
            let tight = evaluation.findings.first { $0.code == "check_tight_fit_comfort" }
            #expect((tight?.affectedGarmentIDs == [coat.id]) == (feedback == "small"))
            let final = StylingPreviewResults.shadow(result, noGuidance: true, trip: (trip, input.items))
                .withTripAdvice(trip, items: input.items)
            let card = try #require(final.looks.first)
            let text = card.reasons.joined()
            #expect(card.ids.contains(coat.id) && card.score == evaluation.weightedScore)
            #expect(text.contains("偏小") == (feedback == "small"), "\(text)")
            if let tight {
                #expect(tight.message.contains(coat.name))
                #expect(text.contains(tight.message))
            }
            #expect(text.contains("薄衬衫可能偏薄") && text.contains("高跟鞋") && text.contains("高腰"))
            #expect(card.reasons.count <= 2)
        }
    }
    #endif

    @Test func rejectionBelongsToTheLocalPlanEvenAcrossMidnight() async throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try #require(TimeZone(secondsFromGMT: 8 * 3600))
        let before = try #require(calendar.date(from: DateComponents(year: 2026, month: 5, day: 18, hour: 23, minute: 59)))
        let format = DateFormatter()
        format.locale = Locale(identifier: "en_US_POSIX")
        format.timeZone = calendar.timeZone
        format.dateFormat = "yyyy-MM-dd"
        let today = format.string(from: before)
        let tomorrow = format.string(from: before.addingTimeInterval(120))
        var rejected = fixture(nil)
        rejected.dateKey = today
        rejected.excluding = [["pants", "shirt", "shoe"]]
        let runner = LegacyStylingShadowRunner()
        func signatures(_ key: String, saved: FiveInput, mute: Bool = false) async throws -> [String] {
            let plan = StylingPreviewResults.matchingPlan(in: [key: saved], for: key, date: \.dateKey)
            var input = fixture(nil)
            input.dateKey = key
            input.excluding = plan?.excluding ?? []
            input.items[0].userDisliked = mute
            let result = try await runner.run(input: input, profile: Profile())
            return result.candidates.map(\.signature)
        }
        #expect(try await signatures(today, saved: rejected).isEmpty)
        #expect(try await signatures(tomorrow, saved: rejected) == ["pants|shirt|shoe"])
        #expect(try await signatures(tomorrow, saved: rejected, mute: true).isEmpty)
        rejected.dateKey = tomorrow
        #expect(try await signatures(tomorrow, saved: rejected).isEmpty)
    }

    @Test func freeTextDoesNotEraseTheRecordedInterview() async throws {
        var input = fixture(nil)
        input.occasion = .interview
        input.ctx.occasion = .interview
        let runner = LegacyStylingShadowRunner()
        let baseline = try await runner.run(input: input, profile: Profile())
        let expected = try #require(baseline.evaluations.first?.dimensionScores.first { $0.dimension == .occasionFit })
        for text in ["下午两点去面试", "   "] {
            input.occasionText = text
            let request = LegacyStylingInputAdapter.request(from: input)
            #expect(request.lifestyle.occasion == "面试")
            if text == "下午两点去面试" { #expect(request.lifestyle.userNotes == text) }
            let result = try await runner.run(input: input, profile: Profile())
            #expect(result.candidates.map(\.signature) == baseline.candidates.map(\.signature))
            #expect(result.evaluations.first?.dimensionScores.first { $0.dimension == .occasionFit } == expected)
        }
        input.occasion = .casual
        for label in ["运动", "户外", "逛街", "旅行", "聚会"] {
            input.occasionText = label
            #expect(LegacyStylingInputAdapter.request(from: input).lifestyle.occasion == label)
        }
    }

    @Test func olderRequestsKeepExactHistory() throws {
        let data = Data(#"{"recentOutfitSignatures":["pants|shirt|shoe"]}"#.utf8)
        let request = try JSONDecoder().decode(StylingRequest.self, from: data)
        #expect(request.recentHistoryOmittedIDs.isEmpty)
        #expect(request.recentOutfitSignatures == ["pants|shirt|shoe"])
    }

    @Test func inventoryKindsDoNotBecomeRankedStyleDirections() async throws {
        let runner = LegacyStylingShadowRunner()
        for (index, kind) in ["shirt", "trousers", "flats", "coat"].enumerated() {
            var input = fixture(nil, length: nil)
            input.lockedItemId = nil
            input.items[2].name = "平底鞋"
            if index == 3 {
                var coat = input.items[0]
                coat.id = "coat"
                coat.name = "羊毛大衣"
                coat.slot = .outer
                coat.warmth = 4
                coat.fabric = "羊毛"
                input.items.append(coat)
            }
            if index >= 2 { input.lockedItemId = input.items[index].id }
            let baseline = try await runner.run(input: input, profile: Profile())
            input.items[index].kind = kind
            let ranked = try await runner.run(input: input, profile: Profile())
            let first = try #require(ranked.candidates.first)
            #expect(first.garmentIDs.contains(input.items[index].id))
            #expect(first.styleDirection == "自然日常")
            #expect(ranked == baseline)

            input.items[index].styleName = "经典款"
            let named = try await runner.run(input: input, profile: Profile())
            #expect(named == baseline)
            input.items[index].style = ["复古"]
            let tagged = try await runner.run(input: input, profile: Profile())
            #expect(tagged.candidates.first?.styleDirection == "复古")
            #expect(LegacyItemAdapter.project(input.items[index]).styleCues == ["复古"])
        }
    }

    @Test func bagCategoryDoesNotSupplyAStyleDirection() async throws {
        var input = fixture(nil, length: nil)
        input.lockedItemId = nil
        let runner = LegacyStylingShadowRunner()
        let plain = try await runner.run(input: input, profile: Profile())
        let direction = try #require(plain.candidates.first?.styleDirection)
        var bag = input.items[0]
        bag.id = "bag"
        bag.name = "托特包"
        bag.slot = .bag
        bag.kind = "tote"
        input.items.append(bag)
        let optional = try await runner.run(input: input, profile: Profile())
        #expect(optional.candidates.map(\.styleDirection) == [direction])
        for (slot, tag, name) in [(Slot.bag, "tote", "托特包"), (.acc, "belt", "腰带"), (.acc, "jewelry", "耳环")] {
            var extra = bag
            extra.slot = slot
            extra.id = tag
            extra.name = name
            extra.kind = slot == .bag ? tag : nil
            extra.tags = slot == .acc ? [tag] : []
            extra.decidedAccessory = tag == "jewelry"
            #expect(LegacyItemAdapter.project(extra).role == (slot == .bag ? .bag : .accessory))
            var locked = input
            locked.items[3] = extra
            locked.lockedItemId = tag
            let result = try await runner.run(input: locked, profile: Profile())
            let look = try #require(result.candidates.first)
            #expect(Set(look.garmentIDs) == ["pants", "shirt", "shoe", tag])
            #expect(look.styleDirection == direction)
            #expect(result.evaluations.first?.dimensionScores.first { $0.dimension == .personalStyle }?.score == 75)
            locked.items.removeFirst()
            let incomplete = try await runner.run(input: locked, profile: Profile())
            #expect(incomplete.candidates.isEmpty)
        }
        bag.style = ["复古"]
        #expect(LegacyItemAdapter.project(bag).styleCues == ["复古"])
    }

    @Test func legacyHistoryComparesOnlyRecordedPieces() async throws {
        var base = fixture(nil)
        var earrings = base.items[0]
        earrings.id = "ear"
        earrings.name = "耳环"
        earrings.slot = .acc
        earrings.decidedAccessory = true
        base.items.append(earrings)
        base.lockedItemId = earrings.id
        let main = ["pants", "shirt", "shoe"]
        let full = (main + ["ear"]).sorted()
        let runner = LegacyStylingShadowRunner()
        let plain = try await runner.run(input: base, profile: Profile())
        let look = try #require(plain.candidates.first)
        #expect(look.garmentIDs.sorted() == full)
        let before = try #require(plain.evaluations.first)
        base.recentOutfits = [main]
        let repeated = try await runner.run(input: base, profile: Profile())
        let after = try #require(repeated.evaluations.first)
        let diversity = try #require(after.dimensionScores.first { $0.dimension == .diversity })
        #expect(diversity.score == 0)
        #expect(diversity.explanation.contains("主件"))
        #expect(after.isEligible)
        let cost = 75 * (try #require(StylingWeights().values[.diversity]))
        #expect(abs(before.weightedScore - after.weightedScore - cost) < 1e-10)

        let garments = LegacyStylingInputAdapter.garments(from: base)
        func exact(_ ids: [String]) async throws -> Double {
            let request = StylingRequest(recentOutfitSignatures: [ids.joined(separator: "|")])
            let result = try await StylingRuleEvaluator().evaluate(look, garments: garments,
                preferences: .init(), body: nil, request: request)
            return try #require(result.dimensionScores.first { $0.dimension == .diversity }).score
        }
        #expect(try await exact(main) == 75)
        #expect(try await exact(full) == 0)
        for old in [["pants", "other", "shoe"], main + ["deleted"], ["pants", "shirt"], ["shoe"]] {
            base.recentOutfits = [old]
            let different = try await runner.run(input: base, profile: Profile())
            #expect(different.evaluations.first?.weightedScore == before.weightedScore)
        }
        base.recentOutfits = [main]
        base.excluding = [main]
        let variant = try await runner.run(input: base, profile: Profile())
        #expect(variant.candidates.first?.signature == look.signature)
        base.excluding = [full]
        let skipped = try await runner.run(input: base, profile: Profile())
        #expect(skipped.candidates.isEmpty)
    }

    #if DEBUG
    @Test func emphasizedWeatherKeepsFitWarningAlongsideMuggyAndWalkingAdvice() async throws {
        var base = fixture(nil, length: nil)
        base.city = City(forDate: base.dateKey, sky: "晴", feelsLike: 26, humidity: 75, wind: 1, isUnknown: false)
        base.items[0].thickness = "厚"
        base.items[1].fitFeedback = "small"
        base.items[2].name = "高跟鞋"
        let trip = StylingPreviewResults.trip(base, mode: "步行", length: "1小时以上", outdoor: nil)
        let input = StylingPreviewResults.sceneInput(base, travel: trip)
        let runner = LegacyStylingShadowRunner(engine: StylingEngine(weights: .init(values: [.lifestyleFit: 1])))
        let result = try await runner.run(input: input, profile: Profile(), noGuidance: true)
        #expect(result.explanationDimension == .lifestyleFit)
        let fit = try #require(result.evaluations.first?.findings.first { $0.code == "check_tight_fit_comfort" })
        let preview = StylingPreviewResults.shadow(result, noGuidance: true, trip: (trip, input.items))
        let final = preview.withTripAdvice(trip, items: input.items)
        for display in [preview, final] {
            let reasons = try #require(display.looks.first?.reasons)
            let text = reasons.joined()
            #expect(text.contains(fit.message), "实际提示：\(text)")
            #expect(text.contains("闷热潮湿"))
            #expect(!text.contains("没有发现明显的天气适配问题"))
            #expect(reasons.count <= 2)
        }
        #expect(final.looks.first?.reasons.last?.contains("累脚") == true)
    }

    @Test func muggyTieUsesOnlyTravelComfortAndKeepsTheLockedFallback() async throws {
        var base = fixture(nil, length: "full")
        base.lockedItemId = "shoe"
        var other = base.items[0]
        other.id = "other"
        base.items.append(other)
        func card(_ source: FiveInput, humidity: Int?) async throws -> StylingPreviewResults.Look {
            var raw = source
            raw.city = City(forDate: raw.dateKey, sky: "晴", feelsLike: 26,
                            humidity: humidity, wind: 1, isUnknown: false)
            let dated = StylingPreviewResults.datedInput(raw)
            let trip = StylingPreviewResults.trip(dated, mode: nil, length: nil, outdoor: nil)
            let input = StylingPreviewResults.sceneInput(dated, travel: trip)
            let result = try await LegacyStylingShadowRunner.outfitPlanner.run(input: input, profile: Profile())
            return try #require(StylingPreviewResults.shadow(result, trip: (trip, input.items))
                .withTripAdvice(trip, items: input.items).markingVariants(of: input).looks.first)
        }
        let initial = try await card(base, humidity: nil)
        let heavy = initial.ids.contains("shirt") ? 0 : 3
        let light = heavy == 0 ? 3 : 0
        base.items[heavy].name = "厚款衬衫"
        base.items[heavy].thickness = "厚"
        base.items[light].name = "薄款衬衫"
        base.items[light].thickness = "薄"
        base.wornPenalty[base.items[light].id] = 15 // unrelated history, not heat
        let dry = try await card(base, humidity: 74)
        let unknown = try await card(base, humidity: nil)
        let humid = try await card(base, humidity: 75)
        #expect(dry.ids == initial.ids && unknown.ids == initial.ids)
        #expect(humid.ids.contains(base.items[light].id) && humid.ids.contains("shoe"))
        #expect(humid.score == dry.score && !humid.reasons.joined().contains("偏厚"))
        base.lockedItemId = base.items[heavy].id
        let pinned = try await card(base, humidity: 75)
        #expect(pinned.ids == initial.ids && pinned.reasons.joined().contains("厚款衬衫】偏厚"))
        base.lockedItemId = "shoe"
        base.items.remove(at: light)
        let only = try await card(base, humidity: 75)
        #expect(only.ids == initial.ids && only.reasons.joined().contains("厚款衬衫】偏厚"))
    }

    @Test func muggyCardNamesBothRecordedLayersOnlyWhenSelected() async throws {
        var base = fixture(nil, length: nil)
        base.lockedItemId = "shoe"
        base.items[0].name = "白衬衫"
        base.items[0].thickness = "厚"
        base.items[0].materialFeel = "drape"
        var coat = base.items[0]
        coat.slot = .outer
        coat.id = "coat"
        coat.name = "藏蓝长风衣"
        base.items[0].color = "#FFFFFF"
        base.items[0].colorName = "白"
        coat.materialFeel = "crisp"
        for (humidity, thickness) in [(75, "厚"), (75, nil), (nil, "厚")] {
            base.city = City(forDate: base.dateKey, sky: "晴", feelsLike: 26,
                             humidity: humidity, wind: 1, isUnknown: false)
            coat.thickness = thickness
            var source = base
            source.items.append(coat)
            let trip = StylingPreviewResults.trip(source, mode: nil, length: nil, outdoor: nil)
            let input = StylingPreviewResults.sceneInput(source, travel: trip)
            let result = try await LegacyStylingShadowRunner.outfitPlanner.run(input: input, profile: Profile())
            let cards = StylingPreviewResults.shadow(result, trip: (trip, input.items))
                .withTripAdvice(trip, items: input.items).markingVariants(of: input).looks
            #expect(cards.count == 2)
            for card in cards {
                let layered = card.ids.contains(coat.id)
                let text = card.reasons.joined()
                #expect(card.ids.contains("shoe") && card.reasons.count <= 2)
                #expect(text.contains("【白衬衫】") == (humidity != nil))
                #expect(text.contains("【藏蓝长风衣】") == (layered && humidity != nil && thickness != nil), "\(text)")
                #expect(text.contains("面料触感形成对比") == layered)
                if !layered { #expect(!text.contains(coat.name)) }
            }
        }
    }

    @Test func muggyWarningFollowsOnlyTheSelectedThickGarment() async throws {
        var base = fixture(nil, length: nil)
        base.items[0].name = "深蓝衬衫"
        base.items[0].thickness = "厚"
        base.items[2].name = "黑色高跟鞋"
        var other = base.items[0]
        other.id = "other"
        other.name = "白衬衫"
        other.thickness = nil
        base.items.append(other)
        for humidity: Int? in [75, 74, nil] {
            base.city = City(forDate: base.dateKey, sky: "晴", feelsLike: 26,
                             humidity: humidity, wind: 1, isUnknown: false)
            let dated = StylingPreviewResults.datedInput(base)
            let trip = StylingPreviewResults.trip(dated, mode: "步行", length: "1小时以上", outdoor: nil)
            let input = StylingPreviewResults.sceneInput(dated, travel: trip)
            let result = try await LegacyStylingShadowRunner().run(input: input, profile: Profile(), noGuidance: true)
            let preview = StylingPreviewResults.shadow(result, noGuidance: true, trip: (trip, input.items))
                .withTripAdvice(trip, items: input.items)
            #expect(preview.looks.count == 2)
            #expect(preview.looks.map(\.ids) == result.candidates.map(\.garmentIDs))
            for look in preview.looks {
                let outfit = input.items.filter { look.ids.contains($0.id) }
                let warned = TravelAdvisor.line(trip, outfit: outfit)?.contains("深蓝衬衫】偏厚") == true
                #expect(warned == (humidity == 75 && look.ids.contains("shirt")))
                let text = look.reasons.joined()
                #expect(text.contains("深蓝衬衫】偏厚") == warned, "实际提示：\(text)")
                #expect(text.contains("累脚"))
                #expect(look.reasons.count <= 2)
            }
        }
    }

    @Test func previewHumidityAgreesBeforeApplyingMuggyPenalty() {
        var base = fixture(nil)
        base.items[0].thickness = "厚"
        base.wornPenalty = ["shirt": 1]
        let cases: [(Int?, Int, Bool, Int?)] = [
            (75, 26, true, 75), (74, 26, false, 74), (80, 25, false, 80),
            (100, 26, true, 100), (101, 26, false, nil), (nil, 26, false, nil)
        ]
        for (humidity, temperature, muggy, expected) in cases {
            base.city = City(forDate: base.dateKey, sky: "晴", feelsLike: temperature,
                             humidity: humidity, wind: 1, isUnknown: false)
            let dated = StylingPreviewResults.datedInput(base)
            let travel = StylingPreviewResults.trip(dated, mode: nil, length: nil, outdoor: nil)
            let input = StylingPreviewResults.sceneInput(dated, travel: travel)
            let weather = LegacyStylingInputAdapter.request(from: input).lifestyle.weather
            #expect(weather.humidityPercent == expected.map { Double($0) })
            #expect(travel.humidity == expected)
            #expect(travel.muggy == muggy)
            #expect(input.wornPenalty["shirt"] == (muggy ? 3 : 1))
        }
    }

    @Test func previewRequiresWeatherForThePlanDay() {
        var base = fixture("步行")
        base.dateKey = "2026-05-19"
        base.acc = AccContext(sunny: true, warmest: 28)
        for date in ["2026-05-18", nil, "2026-05-19"] {
            base.city.forDate = date
            let input = StylingPreviewResults.datedInput(base)
            let travel = StylingPreviewResults.trip(input, mode: "步行", length: nil, outdoor: nil)
            let weather = LegacyStylingInputAdapter.request(from: input).lifestyle.weather
            if date == base.dateKey {
                #expect(weather.isRaining == true)
                #expect(weather.feelsLikeCelsius == 21)
                #expect(input.ctx.coldest == 21)
                #expect(travel.rain && travel.humid)
            } else {
                #expect(input.city.isUnknown)
                #expect(input.ctx.coldest == nil)
                #expect(input.acc?.sunny == false)
                #expect(input.acc?.warmest == nil)
                #expect(weather.isRaining == nil)
                #expect(weather.feelsLikeCelsius == nil)
                #expect(weather.humidityPercent == nil)
                #expect(!travel.rain && !travel.humid)
            }
        }
        #expect(base.city.sky == "小雨")
    }
    #endif

    private func fixture(_ mode: String?, length: String? = "floor") -> FiveInput {
        func item(_ id: String, _ slot: Slot) -> Item {
            Item(id: id, name: id, slot: slot, color: "#223344", colorName: "藏蓝",
                 tone: .cool, isAccent: false, style: [], tags: [], formality: 3,
                 minTemp: 12, maxTemp: 27, owned: true, img: id)
        }
        var pants = item("pants", .bottom)
        pants.legLength = length
        return FiveInput(items: [item("shirt", .top), pants, item("shoe", .shoes)],
                         occasion: .commute, intent: nil,
                         city: City(sky: "小雨", feelsLike: 21, humidity: 81, wind: 2, isUnknown: false),
                         ctx: SixContext(occasion: .commute, intent: nil, height: nil, bust: nil,
                                         waist: nil, hips: nil, coldest: 21),
                         anchors: [], dateKey: "2026-05-18", lockedItemId: "pants", commuteMode: mode)
    }

    @Test func mapsOnlyRecordedModesAndPreservesWeather() {
        let cases: [(String?, CommuteMode)] = [
            ("步行", .walking), ("地铁公交", .publicTransit), ("开车", .driving), ("骑行", .cycling),
            (nil, .unknown), ("", .unknown), ("其他", .unknown), ("可能骑行", .unknown)
        ]
        for (raw, expected) in cases {
            let request = LegacyStylingInputAdapter.request(from: fixture(raw))
            #expect(request.lifestyle.commuteMode == expected)
            #expect(request.lifestyle.weather.isRaining == true)
            #expect(request.lifestyle.weather.humidityPercent == 81)
            #expect(request.lifestyle.expectedOutdoorExposureMinutes == nil)
            #expect(request.preferredGarmentIDs == ["pants"])
        }
    }

    #if DEBUG
    @Test func lockedShoeSwapKeepsTheRideableFallbackUntilOnlyDraggingHemsRemain() async throws {
        var input = fixture("骑行", length: "full")
        input.lockedItemId = "shoe"
        input.city.sky = "晴"
        var dragging = input.items[1]
        dragging.id = "wide"
        dragging.name = "灰褐阔腿裤"
        dragging.legLength = "floor"
        var bag = input.items[2]
        bag.id = "bag"
        bag.name = "帆布包"
        bag.slot = .bag
        input.items += [dragging, bag]
        let planner = LegacyStylingShadowRunner.outfitPlanner
        func looks(_ source: FiveInput) async throws -> [StylingPreviewResults.Look] {
            let result = try await planner.run(input: source, profile: Profile())
            let cards = StylingPreviewResults.shadow(result).looks
            #expect(cards.allSatisfy { $0.ids.contains("shoe") && !source.excluding.contains($0.ids.sorted()) })
            return cards
        }
        let original = try #require(try await looks(input).first)
        #expect(original.ids.contains("pants"))
        input.excluding.insert(original.ids.sorted())
        let swap = try #require(try await looks(input).first)
        #expect(swap.ids.contains("pants"))
        #expect(swap.ids.contains("bag") != original.ids.contains("bag"))
        #expect(!swap.reasons.joined().contains("卷入车轮"))
        var driving = input
        driving.commuteMode = "开车"
        let different = try #require(try await looks(driving).first)
        #expect(different.ids.contains("wide"))
        #expect(!different.reasons.joined().contains("卷入车轮"))
        var more = input
        var cropped = dragging
        cropped.id = "cropped"
        cropped.name = "九分裤"
        cropped.legLength = "cropped"
        more.items.append(cropped)
        let practical = try await looks(more)
        #expect(practical.count == 1 && practical.first?.ids.contains("cropped") == true)

        input.excluding.insert(swap.ids.sorted())
        let last = try #require(try await looks(input).first)
        #expect(last.ids.contains("wide"))
        #expect(last.reasons.joined().contains("灰褐阔腿裤") && last.reasons.joined().contains("卷入车轮"))
    }
    #endif

    #if DEBUG
    @Test func cyclingDressUsesOnlyRecordedFloorHem() async throws {
        var base = fixture(nil, length: "full")
        base.city.sky = "晴"
        base.lockedItemId = nil
        var dress = base.items[0]
        dress.id = "dress"
        dress.name = "藏蓝长连衣裙"
        dress.tags = ["onepiece"]
        dress.length = "floor"
        #expect(LegacyItemAdapter.project(dress).role == .onePiece)
        base.items.append(dress)
        func check(_ mode: String, _ source: FiveInput, risk: Bool) async throws -> Double {
            let trip = StylingPreviewResults.trip(source, mode: mode, length: nil, outdoor: nil)
            let input = StylingPreviewResults.sceneInput(source, travel: trip)
            let result = try await LegacyStylingShadowRunner().run(input: input, profile: Profile(), noGuidance: true)
            let looks = StylingPreviewResults.shadow(result, noGuidance: true, trip: (trip, input.items))
                .withTripAdvice(trip, items: input.items).looks
            let look = try #require(looks.first { $0.ids.contains("dress") })
            let candidate = try #require(result.candidates.first { $0.garmentIDs.contains("dress") })
            let evaluation = try #require(result.evaluations.first { $0.candidateID == candidate.id })
            let practical = try #require(evaluation.dimensionScores.first { $0.dimension == .practicality })
            #expect(evaluation.isEligible)
            #expect(practical.score == (risk ? 66 : 88))
            #expect(look.reasons.filter { $0.contains("藏蓝长连衣裙") && $0.contains("卷入车轮") }.count == (risk ? 1 : 0))
            if risk && source.lockedItemId == nil && source.items.count == 4 {
                #expect(looks.first?.ids.contains("pants") == true)
                #expect(looks.first?.reasons.contains { $0.contains("卷入车轮") } == false)
            }
            return try #require(look.score)
        }
        let car = try await check("开车", base, risk: false)
        let bike = try await check("骑行", base, risk: true)
        print("Floor hem dress scores: driving=\(car), cycling=\(bike)")
        #expect(bike < car)
        base.lockedItemId = "dress"
        _ = try await check("骑行", base, risk: true)
        base.items = [dress, base.items[2]]
        base.lockedItemId = nil
        _ = try await check("骑行", base, risk: true)
        base.items[0].length = nil
        _ = try await check("骑行", base, risk: false)
        base.items[0].length = "long"
        _ = try await check("骑行", base, risk: false)
    }
    #endif

    @Test func editedBottomUsesItsCurrentLengthField() async throws {
        var input = fixture("骑行", length: "full")
        input.city.sky = "晴"
        input.items[1].name = "藏蓝百褶"
        input.items[1].kind = "skirt"
        func verify(_ hem: String?, _ stale: String, _ expected: Double) async throws {
            var edited = input
            edited.items[1].length = hem
            edited.items[1].legLength = stale
            #expect(LegacyItemAdapter.project(edited.items[1]).length == hem)
            let result = try await LegacyStylingShadowRunner.outfitPlanner.run(input: edited, profile: Profile())
            let evaluation = try #require(result.evaluations.first)
            #expect(evaluation.dimensionScores.first { $0.dimension == .practicality }?.score == expected)
            let look = try #require(StylingPreviewResults.shadow(result).looks.first)
            #expect(look.ids.contains("pants"))
            #expect(look.reasons.joined().contains("拖地") == (hem == "floor"))
        }
        try await verify("floor", "full", 66)
        try await verify("midi", "floor", 88)
        try await verify(nil, "floor", 88)
        input.items[1].name = "长裤"
        input.items[1].kind = "trousers"
        input.items[1].length = "floor"
        #expect(LegacyItemAdapter.project(input.items[1]).length == "full")
    }

    @Test func cyclingUsesRecordedSkirtHemWithoutGuessingFromFabricOrFit() async throws {
        var base = fixture(nil, length: "full")
        base.lockedItemId = nil
        base.city.sky = "晴"
        base.items[0].name = "棉衬衫"
        base.items[0].materialFeel = "挺括"
        base.items[1].name = "直筒裤"
        base.items[2].name = "平底鞋"
        var skirt = base.items[1]
        skirt.id = "skirt"
        skirt.name = "藏蓝半身裙"
        skirt.kind = "longSkirt"
        skirt.legLength = nil
        skirt.length = "floor"
        skirt.fitFeedback = "fit"
        base.items.append(skirt)
        skirt.id = "unknown"
        skirt.name = "灰蓝半身裙"
        skirt.length = nil
        skirt.materialFeel = "垂坠"
        base.items.append(skirt)
        let projected = LegacyItemAdapter.project(base.items[3])
        #expect(projected.fitObservation == .comfortable)
        #expect(projected.materialFeel == nil && projected.fabric == nil)
        func scores(_ mode: String) async throws -> [String: Double] {
            var input = base
            input.commuteMode = mode
            let result = try await LegacyStylingShadowRunner().run(input: input, profile: Profile())
            var scores: [String: Double] = [:]
            for look in result.candidates {
                let evaluation = try #require(result.evaluations.first { $0.candidateID == look.id })
                #expect(evaluation.isEligible)
                let bottom = try #require(look.garmentIDs.first { !["shirt", "shoe"].contains($0) })
                scores[bottom] = try #require(evaluation.dimensionScores.first { $0.dimension == .practicality }).score
            }
            return scores
        }
        let driving = try await scores("开车")
        let cycling = try await scores("骑行")
        #expect(driving == ["pants": 88, "skirt": 88, "unknown": 88])
        #expect(cycling == ["pants": 88, "skirt": 66, "unknown": 88])
    }

    @Test func cyclingIsAdvisoryAndOnlyRecordedFloorLengthChangesPracticality() async throws {
        let runner = LegacyStylingShadowRunner()
        func evaluate(_ mode: String?, length: String?) async throws -> Double {
            let result = try await runner.run(input: fixture(mode, length: length), profile: Profile())
            #expect(result.candidates.map(\.signature) == ["pants|shirt|shoe"])
            let score = try #require(result.evaluations.first)
            #expect(score.isEligible)
            let warnings = score.findings.filter { $0.code == "check_mobility_and_hem_safety" }
            #expect(warnings.count == (mode == "骑行" ? 1 : 0))
            #expect(warnings.allSatisfy { $0.severity == .advisory })
            #if DEBUG
            let reasons = StylingPreviewResults.shadow(result).looks.flatMap(\.reasons)
            #expect(reasons.filter { $0.contains("骑行") }.count == (mode == "骑行" ? 1 : 0))
            #endif
            return try #require(score.dimensionScores.first { $0.dimension == .practicality }).score
        }
        let neutral = try await evaluate(nil, length: "floor")
        let unknownLength = try await evaluate("骑行", length: nil)
        let cycling = try await evaluate("骑行", length: "floor")
        let driving = try await evaluate("开车", length: "floor")
        #expect(unknownLength == neutral)
        #expect(driving == neutral)
        #expect(cycling < neutral)
    }

    @Test func dailyRainRequiresEvidenceAndHumidityIsIndependent() {
        let cases: [(String, Bool?, Int?, Double?)] = [
            ("雷电", nil, 100, 100), ("未知", nil, nil, nil), ("可能有雨", nil, -1, nil),
            ("晴", false, 0, 0), ("小雪", false, 101, nil), ("雷阵雨", true, nil, nil),
            ("冻雨", true, 83, 83), ("毛毛雨", true, nil, nil)
        ]
        var input = fixture(nil)
        for (sky, rain, humidity, expected) in cases {
            input.city.sky = sky
            input.city.humidity = humidity
            let weather = LegacyStylingInputAdapter.request(from: input).lifestyle.weather
            #expect(weather.isRaining == rain, "sky=\(sky)")
            #expect(weather.humidityPercent == expected)
            #expect(weather.precipitationProbability == nil)
        }
        input.city = .unknown
        #expect(LegacyStylingInputAdapter.request(from: input).lifestyle.weather.isRaining == nil)
    }

    @Test func coldShirtTiePrefersOnlyAnEvidencedCoat() async throws {
        var input = fixture(nil, length: nil)
        input.city.sky = "晴"
        input.city.feelsLike = 6
        input.ctx.coldest = 6
        input.city.forDate = input.dateKey
        input.items[0].name = "薄衬衫"
        input.items[0].minTemp = 16
        input.items[1].minTemp = 3
        input.items[2].minTemp = 2
        var coat = input.items[0]
        coat.name = "大衣"
        coat.id = "coat"
        coat.slot = .outer
        coat.minTemp = 0
        coat.maxTemp = 12
        coat.warmth = 4
        let runner = LegacyStylingShadowRunner()
        func run(_ base: FiveInput) async throws -> StylingEngineResult {
            try await runner.run(input: StylingPreviewResults.datedInput(base), profile: Profile())
        }
        let plain = "pants|shirt|shoe"
        let layered = "coat|pants|shirt|shoe"
        let fallback = try await run(input)
        #expect(fallback.candidates.map(\.signature) == [plain])
        input.items.append(coat)
        let pair = try await run(input)
        #expect(pair.candidates.map(\.signature) == [layered, plain])
        #expect(Set(pair.evaluations.map(\.weightedScore)).count == 1)
        for evaluation in pair.evaluations {
            #expect(evaluation.dimensionScores.first { $0.dimension == .lifestyleFit }?.score == 79)
        }
        for look in StylingPreviewResults.shadow(pair, noGuidance: true).looks {
            #expect(look.reasons.contains { $0.contains("偏薄") })
        }
        var reversed = input
        reversed.items.reverse()
        let repeatRun = try await run(reversed)
        #expect(repeatRun == pair)

        var skipped = input
        skipped.excluding = [["coat", "pants", "shirt", "shoe"]]
        let afterSkip = try await run(skipped)
        #expect(afterSkip.candidates.map(\.signature) == [plain])
        var washing = input
        washing.items[3].laundry = true
        let unavailable = try await run(washing)
        #expect(unavailable.candidates.map(\.signature) == [plain])
        var unknown = input
        unknown.city = .unknown
        let noForecast = try await run(unknown)
        #expect(noForecast.candidates.map(\.signature) == [plain, layered])
        var comfortable = input
        comfortable.items[0].minTemp = 5
        let noWarning = try await run(comfortable)
        #expect(noWarning.candidates.map(\.signature) == [plain, layered])
        var unsuitable = input
        unsuitable.items[3].minTemp = 9
        let tooCold = try await run(unsuitable)
        #expect(tooCold.candidates.map(\.signature) == [plain, layered])
        for warmth in [nil, 3] {
            var weak = input
            weak.items[3].warmth = warmth
            let unchanged = try await run(weak)
            #expect(unchanged.candidates.map(\.signature) == [plain, layered])
        }
    }

    @Test func dailyRainOnlySoftensLightBottomScore() async throws {
        let runner = LegacyStylingShadowRunner()
        func score(_ sky: String) async throws -> Double {
            var input = fixture(nil, length: nil)
            input.items[1].colorName = "白色"
            input.items[1].color = "#FFFFFF"
            input.city.sky = sky
            let result = try await runner.run(input: input, profile: Profile())
            #expect(result.candidates.map(\.signature) == ["pants|shirt|shoe"])
            let evaluation = try #require(result.evaluations.first)
            #expect(evaluation.isEligible)
            for quiet in [false, true] {
                let preview = StylingPreviewResults.shadow(result, noGuidance: quiet)
                let look = try #require(preview.looks.first)
                #expect(look.reasons.contains { $0.contains("泥水") } == (sky == "雷阵雨"))
            }
            return try #require(evaluation.dimensionScores.first { $0.dimension == .lifestyleFit }).score
        }
        let clear = try await score("晴")
        let lightning = try await score("雷电")
        let unknown = try await score("未知")
        let rain = try await score("雷阵雨")
        #expect(lightning == clear)
        #expect(unknown == clear)
        #expect(rain == clear - 5)
    }

    @Test func rotationTracksPlanChangesAndIgnoresSetOrdering() {
        var base = fixture("步行")
        base.excluding = [["a", "b"], ["c", "d"]]
        base.avoid = ["e", "f"]
        func key(_ input: FiveInput) -> String {
            LegacyStylingInputAdapter.request(from: input).requestID
        }
        var reordered = base
        reordered.excluding = [["d", "c"], ["b", "a"]]
        reordered.avoid = ["f", "e"]
        #expect(key(reordered) == key(base))
        let changes: [(inout FiveInput) -> Void] = [
            { $0.dateKey = "2026-05-19" }, { $0.occasion = .casual },
            { $0.commuteMode = "骑行" }, { $0.lockedItemId = "shirt" },
            { $0.salt += 1 }, { $0.items.removeLast() },
            { $0.excluding = [["a", "c"], ["b", "d"]] }, { $0.avoid = [] }
        ]
        for change in changes {
            var changed = base
            change(&changed)
            #expect(key(changed) != key(base))
        }
    }

    @Test func repeatablePreview() async throws {
        var input = fixture("步行")
        let shoe = input.items.removeLast()
        for n in 1...3 {
            var top = input.items[0]
            top.id = "top-\(n)"
            input.items.append(top)
        }
        for n in 0..<45 {
            var copy = shoe
            copy.id = "shoe-\(n)"
            input.items.append(copy)
        }
        let runner = LegacyStylingShadowRunner()
        let first = try await runner.run(input: input, profile: Profile())
        input.items.reverse()
        let second = try await runner.run(input: input, profile: Profile())
        #expect(first.requestID == "8521844e95bd3a6e")
        #expect(first.candidates.map(\.signature) == [
            "pants|shoe-34|top-1", "pants|shoe-39|top-2", "pants|shoe-21|top-3"
        ])
        #expect(first.requestID == second.requestID)
        #expect(first.candidates.map(\.signature) == second.candidates.map(\.signature))
        #if DEBUG
        let looks = StylingPreviewResults.shadow(first).looks
        #expect(looks.count == 3)
        #expect(looks.map(\.reasons) == StylingPreviewResults.shadow(second).looks.map(\.reasons))
        #endif
        let rejected = try #require(first.candidates.first)
        input.excluding.insert(rejected.garmentIDs)
        let next = try await runner.run(input: input, profile: Profile())
        #expect(next.requestID != first.requestID)
        #expect(!next.candidates.isEmpty)
        #expect(!next.candidates.contains { $0.signature == rejected.signature })
    }

    @Test func explicitLockTemporarilyOverridesOnlyItemSkipAndMute() async throws {
        var input = fixture(nil)
        input.avoid = ["pants"]
        input.items[1].userDisliked = true
        let runner = LegacyStylingShadowRunner()

        let request = LegacyStylingInputAdapter.request(from: input)
        #expect(!request.excludedGarmentIDs.contains("pants"))
        let locked = try await runner.run(input: input, profile: Profile())
        #expect(locked.candidates.map(\.signature) == ["pants|shirt|shoe"])
        #expect(input.items[1].userDisliked == true)
        #expect(input.avoid == ["pants"])

        input.lockedItemId = nil
        #expect(LegacyStylingInputAdapter.request(from: input).excludedGarmentIDs.contains("pants"))
        let automatic = try await runner.run(input: input, profile: Profile())
        #expect(automatic.candidates.isEmpty)
    }

    @Test func explicitLockNeverMakesAnUnownedItemAvailable() async throws {
        var input = fixture(nil)
        input.items[1].owned = false
        input.items[1].userDisliked = true
        input.avoid = ["pants"]
        let result = try await LegacyStylingShadowRunner().run(input: input, profile: Profile())
        #expect(result.candidates.isEmpty)
        #expect(result.evaluations.isEmpty)
    }

    @Test func explicitLockDoesNotOverrideAvailabilityOrRejectedOutfit() async throws {
        var input = fixture(nil)
        input.items[1].userDisliked = true
        input.items[1].inHamper = true
        let runner = LegacyStylingShadowRunner()

        let unavailable = try await runner.run(input: input, profile: Profile())
        #expect(unavailable.candidates.isEmpty)

        input.items[1].inHamper = nil
        input.excluding = [["shoe", "pants", "shirt"]]
        let rejected = try await runner.run(input: input, profile: Profile())
        #expect(rejected.candidates.isEmpty)
    }

    @Test func personalizationOffIgnoresStoredPhotoEvidence() async throws {
        var input = fixture(nil)
        input.lockedItemId = nil
        input.intent = .bold
        let tags = StyleTagSet(styles: ["复古"], colors: ["红"], fits: ["宽松"])
        var profile = Profile(bodyPains: ["肩部"], preferredStyleTags: [StyleTagEvidence(tags: tags)])
        let runner = LegacyStylingShadowRunner()
        let on = try await runner.run(input: input, profile: profile, personalizationEnabled: true)
        #expect(on.candidates.first?.styleDirection == "复古")
        let off = try await runner.run(input: input, profile: profile, personalizationEnabled: false)
        #expect(off.candidates.first?.expression == .distinctive)
        #expect(profile.preferredStyleTags?.first?.tags.styles == ["复古"])
        let track = StyleTrack(styles: ["运动": 1], colors: ["白": 1], fits: ["修身": 1])
        let disabled = LegacyStylingInputAdapter.preferences(
            profile: profile, track: track, personalizationEnabled: false, explicitlyAvoidedGarmentIDs: ["avoid"])
        #expect(disabled == StylingPreferenceProfile(explicitlyAvoidedGarmentIDs: ["avoid"]))
        let override = try await runner.run(input: input, profile: profile, styleTrack: track, personalizationEnabled: false)
        #expect(override == off)
        input.styleTrack = track
        let cached = try await runner.run(input: input, profile: profile, personalizationEnabled: false)
        #expect(cached == off)
        input.styleTrack = nil
        profile.preferredStyleTags = nil
        let neutral = try await runner.run(input: input, profile: profile)
        #expect(!off.candidates.isEmpty)
        #expect(off.candidates.map(\.styleDirection) == neutral.candidates.map(\.styleDirection))
        #expect(off == neutral)
    }

    @Test func learningOffStillHonorsExplicitConstraints() async throws {
        var input = fixture("步行")
        let runner = LegacyStylingShadowRunner()
        var spare = input.items[1]
        spare.id = "spare"
        input.items.append(spare)
        func signatures(_ snapshot: FiveInput) async throws -> [String] {
            let result = try await runner.run(input: snapshot, profile: Profile(), personalizationEnabled: false)
            return result.candidates.map(\.signature)
        }
        let locked = try await signatures(input)
        #expect(locked == ["pants|shirt|shoe"])
        input.excluding = [["shirt", "pants", "shoe"]]
        let rejected = try await signatures(input)
        #expect(rejected.isEmpty)
        input.excluding = []
        input.avoid = ["shirt"]
        let skipped = try await signatures(input)
        #expect(skipped.isEmpty)
        input.avoid = []
        input.items[1].inHamper = true
        let dirty = try await signatures(input)
        #expect(dirty.isEmpty)
    }

    #if DEBUG
    @Test func emptyPreviewExplainsOnlyObservedBlocks() async throws {
        func message(_ input: FiveInput) async throws -> String {
            let result = try await LegacyStylingShadowRunner().run(input: input, profile: Profile())
            let preview = StylingPreviewResults.shadow(result)
            #expect(preview.looks.isEmpty)
            return preview.emptyMessage
        }
        var input = fixture(nil)
        input.excluding = [["shoe", "pants", "shirt"]]
        let skipped = try await message(input)
        #expect(skipped.contains("已跳过"))
        input.items[1].inHamper = true
        let dirty = try await message(input)
        #expect(dirty.contains("待洗"))
        input.items[1].inHamper = nil
        input.items[1].laundry = true
        let washing = try await message(input)
        #expect(washing.contains("洗护"))
        input.items[1].laundry = nil
        input.items[1].stowed = true
        let stored = try await message(input)
        #expect(stored.contains("收纳"))
        input.items.remove(at: 1)
        let missing = try await message(input)
        #expect(missing.contains("找不到"))
        input.lockedItemId = nil
        let incomplete = try await message(input)
        #expect(incomplete.contains("上装和下装"))
        #expect(!incomplete.contains("已跳过"))
    }

    @Test func previewAvoidsGuessingAndKeepsAvailableAlternatives() async throws {
        var input = fixture(nil)
        input.excluding = [["pants", "shirt", "shoe"]]
        let limited = LegacyStylingShadowRunner(engine: StylingEngine(generator: StylingCandidateGenerator(maximumCandidates: 0)))
        let empty = try await limited.run(input: input, profile: Profile())
        let fallback = StylingPreviewResults.shadow(empty).emptyMessage
        #expect(fallback.contains("暂时"))
        #expect(!fallback.contains("已跳过"))
        var other = input.items[0]
        other.id = "other"
        input.items.append(other)
        let result = try await LegacyStylingShadowRunner().run(input: input, profile: Profile())
        #expect(result.candidates.map(\.signature) == ["other|pants|shoe"])
        #expect(!result.diagnostics.contains { $0.contains("已跳过") })
        #expect(result.evaluations.first?.isEligible == true)
    }

    @Test func duplicateShoeCannotChangeTheDisplayedPairsTravelAdvice() async throws {
        var base = fixture(nil, length: nil)
        base.items[2].name = "黑色平底鞋"
        base.lockedItemId = "shoe"
        base.wornPenalty = ["shoe": 2]
        var stale = base.items[2]
        stale.name = "黑色高跟鞋"
        base.items.append(stale)
        let trip = StylingPreviewResults.trip(base, mode: "地铁公交", length: "1小时以上", outdoor: nil)
        let runner = LegacyStylingShadowRunner()
        for dirty in [false, true] {
            base.items[2].inHamper = dirty
            let input = StylingPreviewResults.sceneInput(base, travel: trip)
            #expect(input.items.map(\.name) == ["shirt", "pants", "黑色平底鞋"])
            #expect(input.wornPenalty["shoe"] == 2)
            #expect(base.items.count == 4)
            let result = try await runner.run(input: input, profile: Profile())
            if dirty {
                #expect(result.candidates.isEmpty)
            } else {
                #expect(result.candidates.map(\.signature) == ["pants|shirt|shoe"])
                let preview = StylingPreviewResults.shadow(result).withTripAdvice(trip, items: input.items)
                #expect(!preview.looks.flatMap(\.reasons).contains { $0.contains("累脚") })
            }
        }
    }

    @Test func tripRangesAffectOnlyConfirmedComfortContext() async throws {
        var base = fixture(nil, length: nil)
        base.items[2].name = "黑色高跟鞋"
        base.wornPenalty = ["shoe": 2]
        let short = StylingPreviewResults.sceneInput(base, mode: "地铁公交", length: "20分钟内")
        let long = StylingPreviewResults.sceneInput(base, mode: "地铁公交", length: "1小时以上")
        #expect(short.wornPenalty["shoe"] == 2)
        #expect(long.wornPenalty["shoe"] == 6)
        #expect(base.wornPenalty["shoe"] == 2)
        let runner = LegacyStylingShadowRunner()
        let control = try await runner.run(input: short, profile: Profile())
        let result = try await runner.run(input: long, profile: Profile())
        #expect(result == control)
        #expect(result.candidates.map(\.signature) == ["pants|shirt|shoe"])
        #expect(LegacyStylingInputAdapter.request(from: long).lifestyle.expectedOutdoorExposureMinutes == nil)
        let preview = StylingPreviewResults.shadow(result)
        func warns(_ mode: String?, _ length: String?, _ outdoor: String?) -> Bool {
            let trip = StylingPreviewResults.trip(base, mode: mode, length: length, outdoor: outdoor)
            return preview.withTripAdvice(trip, items: base.items).looks.flatMap(\.reasons).contains { $0.contains("累脚") }
        }
        #expect(warns("地铁公交", "1小时以上", nil))
        #expect(warns("步行", "1小时以上", "基本在室内"))
        #expect(warns(nil, nil, "3小时以上"))
        #expect(!warns("开车", "1小时以上", nil))
        #expect(!warns("步行", "20分钟内", nil))
        #expect(!warns("步行", "20–60分钟", "1–3小时"))
        #expect(!warns(nil, nil, nil))
        let unknown = StylingPreviewResults.trip(base, mode: "其他", length: "很久", outdoor: "不确定")
        #expect(unknown.mode == nil && unknown.length == nil && unknown.outdoor == nil)
        base.occasion = .casual
        #expect(!warns("步行", "1小时以上", "3小时以上"))
        base.occasion = .commute
        base.items[2].name = "黑色鞋"
        #expect(!warns("步行", "1小时以上", nil))
    }

    @Test func repeatedPreviewStartsFromUnmodifiedDailyInputs() async throws {
        var base = fixture(nil)
        base.items[1].userDisliked = true
        base.items[2].name = "高跟鞋"
        base.avoid = ["pants"]
        base.excluding = [["old", "shirt", "shoe"]]
        base.recentOutfits = [["pants", "shirt", "shoe"]]
        base.wornPenalty = ["shoe": 2]
        let profile = Profile(preferredStyleTags: [.init(tags: .init(styles: ["复古"], colors: [], fits: []))])
        let runner = LegacyStylingShadowRunner()
        for _ in 0..<2 {
            let trip = StylingPreviewResults.trip(base, mode: "步行", length: "1小时以上", outdoor: nil)
            let input = StylingPreviewResults.sceneInput(base, travel: trip)
            #expect(input.wornPenalty["shoe"] == 6)
            let result = try await runner.run(input: input, profile: profile, personalizationEnabled: false, noGuidance: true)
            let preview = StylingPreviewResults.shadow(result, noGuidance: true).withTripAdvice(trip, items: input.items)
            #expect(preview.looks.first?.ids.sorted() == ["pants", "shirt", "shoe"])
            #expect(preview.looks.flatMap(\.reasons).contains { $0.contains("累脚") })
            #expect(base.wornPenalty == ["shoe": 2])
            #expect(base.commuteMode == nil)
            #expect(base.avoid == ["pants"] && base.items[1].userDisliked == true)
            #expect(base.excluding == [["old", "shirt", "shoe"]])
            #expect(base.recentOutfits == [["pants", "shirt", "shoe"]])
            #expect(profile.preferredStyleTags?.first?.tags.styles == ["复古"])
        }
    }
    #endif
}
