import Foundation
import Testing
@testable import StylingCore

struct StylingIntegrationTests {
    @Test func confirmedMiddleLayerPlanner() async throws {
        for mode in ["complete", "thinLegs", "pending", "cold", "coat", "shirt", "knit", "mild", "tight", "unknown", "washing", "unverified", "noFit", "noWarmth", "noWeather"] {
            var b = fixture()
            b.excluding = []
            b.lockedItemId = ["coat", "shirt", "knit"].contains(mode) ? mode : "shoes"
            b.items[0].fitFeedback = nil
            b.items[0].kind = "shirt"
            b.items[0].name = "轻衬衫"
            b.items[0].warmth = 1
            b.items[1].silhouette = "straight"
            b.items[2].kind = "flats"
            var mid = b.items[0]
            mid.id = "knit"
            mid.kind = "knit"
            mid.name = "上衣 A"
            mid.tags = mode == "unknown" ? [] : ["中间层"]
            mid.laundry = mode == "washing"
            mid.warmth = 3
            mid.minTemp = 4
            var coat = mid
            coat.id = "coat"
            coat.slot = .outer
            coat.name = "外套"
            coat.kind = "coat"
            coat.tags = []
            coat.fit = mode == "tight" ? "slim" : "loose"
            coat.warmth = 4
            coat.laundry = false
            if mode == "unverified" { mid.unconfirmedAttributes = ["tags"] }
            if mode == "noFit" { coat.fit = nil; coat.fitFeedback = "large" }
            if mode == "noWarmth" { b.items[0].warmth = nil }
            if ["complete", "thinLegs", "pending"].contains(mode) {
                b.items[1].warmth = mode == "thinLegs" ? 1 : 5
                b.items[2].warmth = 2
                if mode == "pending" { b.items[1].unconfirmedAttributes = ["warmth"] }
            }
            b.items += [mid, coat]
            b.occasion = .commute
            b.ctx.occasion = .commute
            b.city = City(forDate: b.dateKey, sky: "晴", feelsLike: mode == "mild" ? 21 : 6, humidity: 50, wind: 1, isUnknown: mode == "noWeather")
            let trip = StylingPreviewResults.trip(b, mode: "步行", length: "20分钟内", outdoor: nil)
            let input = StylingPreviewResults.sceneInput(b,travel:trip)
            let r = try await LegacyStylingShadowRunner.outfitPlanner.run(input: input, profile: Profile())
            let cards = StylingPreviewResults.shadow(r, trip: (trip, input.items)).looks
            let ids = b.items.map(\.id).sorted()
            let layered = cards.first { $0.ids.sorted() == ids }
            #expect(!cards.isEmpty)
            #expect(cards.allSatisfy { $0.ids.contains(b.lockedItemId!) })
            if mode == "complete" {
                var contrast = input
                contrast.items[3].color = "#882233"
                contrast.items[3].colorName = "酒红"
                let before = try await LegacyStylingShadowRunner.outfitPlanner.run(input: contrast, profile: Profile())
                contrast.items[0].name = mid.name
                let after = try await LegacyStylingShadowRunner.outfitPlanner.run(input: contrast, profile: Profile())
                #expect(before.candidates.map(\.garmentIDs) == after.candidates.map(\.garmentIDs))
                #expect(before.evaluations.map(\.weightedScore) == after.evaluations.map(\.weightedScore))
                let visible = StylingPreviewResults.shadow(after, trip: (trip, contrast.items)).looks
                let text = try #require(visible.first { $0.ids.sorted() == ids }).reasons.joined()
                print("SAME", text)
                #expect(text.contains("「上衣 A（中间层）」是主要色彩重点"))
                #expect(text.contains("上衣 A（内搭）单穿可能偏薄"))
                #expect(text.contains("上衣 A（内搭） → 上衣 A（中间层） → 外套"))
            }
            if ["complete", "thinLegs", "pending", "cold"].contains(mode) {
                let candidate = try #require(r.candidates.first { $0.garmentIDs.sorted() == ids })
                let evaluation = try #require(r.evaluations.first { $0.candidateID == candidate.id })
                let weather = try #require(evaluation.dimensionScores.first { $0.dimension == .lifestyleFit })
                print("THERMAL", mode, weather.score, evaluation.weightedScore, layered?.reasons ?? [])
                #expect(weather.score == (mode == "complete" ? 88 : 79))
                #expect(layered?.reasons.joined().contains(weather.explanation) == true)
                #expect(weather.explanation.contains("整套") == (mode == "complete"))
                #expect(weather.explanation.contains("轻衬衫"))
            }
            if ["complete", "thinLegs", "pending", "cold", "coat", "shirt", "knit"].contains(mode) {
                #expect(layered?.reasons.joined().contains("轻衬衫 → 上衣 A → 外套") == true)
                #expect(layered?.score != nil)
                if mode == "cold" {
                    // Once simple outfits are skipped, compare both layers independently
                    // of which garment sorts first in the canonical ID list.
                    for shirtID in ["a-shirt", "z-shirt"] {
                        var changed = b
                        changed.items[0].id = shirtID
                        changed.items[3].fit = "regular"
                        var red = changed.items[3]
                        red.id = "knit2"
                        red.name = "酒红针织"
                        red.colorName = "酒红"
                        red.color = "#882233"
                        changed.items.append(red)
                        for top in [shirtID, "knit", red.id] {
                            for extras in [[], ["coat"]] {
                                changed.excluding.insert(([top, "shoes", "trousers"] + extras).sorted())
                            }
                        }
                        let scene = StylingPreviewResults.sceneInput(changed, travel: trip)
                        let result = try await LegacyStylingShadowRunner.outfitPlanner.run(input: scene, profile: Profile())
                        let looks = StylingPreviewResults.shadow(result, trip: (trip, scene.items)).looks
                        let expected = ["knit", red.id].map { [shirtID, $0, "coat", "shoes", "trousers"].sorted() }
                        #expect(Set(looks.map(\.ids)) == Set(expected))
                    }
                    let limited = try await StylingCandidateGenerator(maximumCandidates: 2).generateWithFeedback(
                        garments: LegacyStylingInputAdapter.garments(from: input),
                        preferences: LegacyStylingInputAdapter.preferences(profile: Profile()),
                        body: nil, request: LegacyStylingInputAdapter.request(from: input), principles: [])
                    #expect(limited.candidates.count == 2)
                    #expect(limited.candidates.contains { $0.garmentIDs == ids })
                    #expect(layered?.reasons.joined().contains("可能偏薄") == true)
                }
            } else {
                #expect(!r.candidates.contains { $0.garmentIDs.sorted() == ids })
            }
        }
    }

    @Test func equalScoreLayerChangeBeforeFabricOnlySwap() async throws {
        var input = fixture()
        input.excluding = []
        input.lockedItemId = "shoes"
        input.items[0].fitFeedback = nil
        input.items[0].materialFeel = "drape"
        for id in ["crisp", "soft", "cotton", "trench", "red"] {
            var layer = input.items[0]
            layer.slot = .outer
            layer.id = id
            layer.name = id == "trench" ? "橄榄绿长风衣" : "藏蓝短夹克"
            layer.color = id == "trench" ? "#556633" : "#223344"
            layer.colorName = id == "trench" ? "橄榄绿" : "藏蓝"
            layer.coatLength = id == "trench" ? "long" : "short"
            if id == "red" {
                layer.name = "酒红长外套"
                layer.color = "#882233"
                layer.colorName = "酒红"
                layer.coatLength = "long"
            }
            layer.fit = "regular"
            layer.materialFeel = nil
            layer.structure = id == "crisp" ? "crisp" : "soft"
            layer.fabric = id == "cotton" ? "棉" : "羊毛"
            input.items.append(layer)
        }
        let planner = LegacyStylingShadowRunner.outfitPlanner
        let result = try await planner.run(input: input, profile: Profile())
        let cards = StylingPreviewResults.shadow(result).looks
        for card in cards { print("LAYER ORDER", card.ids, card.score ?? 0, card.reasons) }
        #expect(cards.first?.ids.contains("crisp") == true)
        #expect(cards.contains { $0.ids.contains("trench") })
        #expect(cards.contains { $0.ids.contains("red") })
        #expect(Set(cards.dropFirst().compactMap(\.score)).count == 1)
        #expect(cards.count == 3 && cards.allSatisfy { $0.ids.contains("shoes") })
        input.items.reverse()
        let reversed = try await planner.run(input: input, profile: Profile())
        #expect(reversed.candidates.map(\.signature) == result.candidates.map(\.signature))
        input.excluding = [try #require(cards.first).ids.sorted()]
        let swap = try await planner.run(input: input, profile: Profile())
        #expect(!swap.candidates.isEmpty)
        #expect(swap.candidates.allSatisfy { $0.garmentIDs.contains("shoes") && !$0.garmentIDs.contains("crisp") })
        let replacements = StylingPreviewResults.shadow(swap).markingVariants(of: input).looks
        for card in replacements { print("SWAP", card.ids, card.score ?? 0) }
        #expect(Set(replacements.compactMap(\.score)) == Set(cards.dropFirst().compactMap(\.score)))
        #expect(replacements.prefix(2).filter { $0.ids.contains("trench") || $0.ids.contains("red") }.count == 2)
        input.items.reverse()
        let again = try await planner.run(input: input, profile: Profile())
        #expect(again.candidates.map(\.signature) == swap.candidates.map(\.signature))

        input.items.removeAll { ["red", "trench", "soft"].contains($0.id) }
        input.excluding.insert(["shirt", "shoes", "trousers"])
        let limited = try await planner.run(input: input, profile: Profile())
        let fallback = try #require(StylingPreviewResults.shadow(limited).markingVariants(of: input).looks.first)
        #expect(fallback.ids.contains("cotton") && fallback.ids.contains("shoes"))
        #expect(fallback.title(number: 1, shoeIDs: ["shoes"]).contains("面料"))
    }

    @Test func lockedShoesKeepDistinctRecordedLayerStructures() async throws {
        var base = fixture()
        base.excluding = []
        base.lockedItemId = "shoes"
        base.items[0].fitFeedback = nil
        base.items[0].materialFeel = "drape"
        for structure in ["crisp", "soft"] {
            var layer = base.items[0]
            layer.slot = .outer
            layer.id = structure
            layer.name = structure == "crisp" ? "挺括夹克" : "软身夹克"
            layer.color = "#223344"
            layer.colorName = "藏蓝"
            layer.materialFeel = nil
            layer.structure = structure
            layer.minTemp = 4
            layer.maxTemp = 24
            base.items.append(layer)
        }
        for (scene, temperature) in [(Occasion.commute, 6), (.casual, 21)] {
            base.occasion = scene
            base.ctx.occasion = scene
            base.city = City(forDate: base.dateKey, sky: "晴", feelsLike: temperature, humidity: 50, wind: 1, isUnknown: false)
            let trip = StylingPreviewResults.trip(base, mode: "步行", length: "20分钟内", outdoor: nil)
            let input = StylingPreviewResults.sceneInput(base, travel: trip)
            let result = try await LegacyStylingShadowRunner.outfitPlanner.run(input: input, profile: Profile())
            let cards = StylingPreviewResults.shadow(result, trip: (trip, input.items))
                .withTripAdvice(trip, items: input.items).markingVariants(of: input).looks
            for card in cards {
                let candidate = try #require(result.candidates.first { $0.garmentIDs == card.ids })
                let evaluation = try #require(result.evaluations.first { $0.candidateID == candidate.id })
                let material = try #require(evaluation.dimensionScores.first { $0.dimension == .materialHarmony })
                print("PAIRED", scene.rawValue, card.ids, evaluation.weightedScore, material.score, card.reasons)
                #expect(card.ids.contains("shoes"))
                #expect(card.score == evaluation.weightedScore)
                #expect(card.reasons.joined().contains("可能偏薄") == (temperature == 6))
                let text = card.reasons.joined()
                #expect(text.contains("「软身夹克」软塌") == card.ids.contains("soft"))
                #expect(text.contains("「挺括夹克」挺括") == card.ids.contains("crisp"))
                #expect(material.score == (card.ids.contains("crisp") ? 86 : card.ids.contains("soft") ? 82 : 75))
            }
            #expect(cards.count == 3)
        }
        base.items[4].structure = nil
        let unknown = try await LegacyStylingShadowRunner.outfitPlanner.run(input: base, profile: Profile())
        #expect(unknown.candidates.count == 2)
        base.items[4].structure = "soft"
        // The saved structure cannot create extra looks when explicit feel wins.
        base.items[3].materialFeel = "drape"
        base.items[4].materialFeel = "drape"
        let same = try await LegacyStylingShadowRunner.outfitPlanner.run(input: base, profile: Profile())
        #expect(same.candidates.count == 2)
    }

    @Test func unorderedIntakeTagsDoNotCrowdOutDistinctLayer() async throws {
        var input = fixture()
        input.excluding = []
        input.lockedItemId = "shoes"
        for n in 0..<14 {
            var jacket = input.items[0]
            jacket.slot = .outer
            jacket.id = "jacket-\(n)"
            jacket.name = "白色短外套"
            jacket.coatLength = "short"
            jacket.fitFeedback = nil
            jacket.seasons = "春 / 秋"
            jacket.occasions = "通勤、休闲"
            input.items.append(jacket)
        }
        let seed = LegacyStylingInputAdapter.request(from: input).requestID
        let order = input.items.indices.filter { input.items[$0].slot == .outer }.sorted {
            StylingCandidateGenerator.stableID("\(seed)|\(input.items[$0].id)") <
            StylingCandidateGenerator.stableID("\(seed)|\(input.items[$1].id)")
        }
        let last = try #require(order.last)
        input.items[last].name = "藏蓝长风衣"
        input.items[last].color = "#223344"
        input.items[last].colorName = "藏蓝"
        input.items[last].coatLength = "long"
        for (n, i) in order.prefix(6).enumerated() { input.items[i].minTemp = 10 + n / 2 }
        let planner = LegacyStylingShadowRunner.outfitPlanner
        let reference = try await planner.run(input: input, profile: Profile())
        for n in [1, 3] { input.items[order[n]].seasons = "秋、春" }
        input.items[order[5]].occasions = "休闲 / 通勤"
        let result = try await planner.run(input: input, profile: Profile())
        print("reference", reference.candidates.map(\.signature))
        for card in StylingPreviewResults.shadow(result).looks {
            print("ranked", card.ids, card.score as Any, card.reasons)
        }
        #expect(result.candidates.map(\.signature) == reference.candidates.map(\.signature))
        #expect(result.candidates.contains { $0.garmentIDs.contains(input.items[last].id) })
        #expect(result.candidates.allSatisfy { $0.garmentIDs.contains("shoes") })

        // Two independently saved pieces may share the same wardrobe title.
        input.items[0].name = "衬衫"
        input.items[last].name = "衬衫"
        input.items[last].coatLength = nil
        let same = try await planner.run(input: input, profile: Profile())
        let cards = StylingPreviewResults.shadow(same).looks
        #expect(cards.map(\.ids) == StylingPreviewResults.shadow(result).looks.map(\.ids))
        for card in cards {
            let first = try #require(card.reasons.first)
            print("same-title", card.ids, card.score as Any, first)
            if card.ids.contains(input.items[last].id) {
                #expect(first.contains("「衬衫（外套）」是主要色彩重点"))
                #expect(first.contains("衬衫（上装）"))
                #expect(!first.contains("长款"))
            } else {
                #expect(!first.contains("衬衫（外套）"))
            }
        }
        input.items[last].color = ""
        let unknown = try await planner.run(input: input, profile: Profile())
        let card = try #require(StylingPreviewResults.shadow(unknown).looks.first { $0.ids.contains(input.items[last].id) })
        #expect(!card.reasons.joined().contains("主要色彩重点"))
        #expect(!card.reasons.joined().contains("衬衫（外套）"))
    }

    @Test func datedFormStyleUsesSelectedGarmentsWithLearningOff() async throws {
        var input = fixture()
        input.excluding = []
        input.lockedItemId = "shoes"
        input.styleGroup = "复古" // May be inferred by the legacy scene parser.
        input.items[0].fitFeedback = nil
        input.items[0].style = ["极简"]
        input.items[1].style = []
        var second = input.items[0]
        second.id = "second"
        second.name = "藏蓝衬衫"
        second.color = "#223344"
        second.colorName = "藏蓝"
        second.style = ["复古"]
        input.items.append(second)
        for label: String? in ["极简", "复古", nil] {
            let form = StylingPreviewResults.FormStyle(label, choices: [(id: "a", tags: ["极简", "复古"])])
            let result = try await LegacyStylingShadowRunner.outfitPlanner.run(
                input: input, profile: Profile(), personalizationEnabled: false, currentFormStyle: form?.label)
            let looks = StylingPreviewResults.shadow(result, formStyle: form).looks
            #expect(looks.count == 2)
            let target = label.map { $0 == "极简" ? "shirt" : "second" }
            if let target { #expect(looks.first?.ids.contains(target) == true) }
            for (look, candidate) in zip(looks, result.candidates) {
                let evaluation = try #require(result.evaluations.first { $0.candidateID == candidate.id })
                let basis = try #require(evaluation.dimensionScores.first { $0.dimension == .personalStyle })
                let hit = target.map { look.ids.contains($0) } ?? false
                print("FORM", label ?? "-", look.ids, basis.score, evaluation.weightedScore, basis.explanation)
                #expect(hit ? basis.score > 75 : basis.score == 75)
                #expect(basis.matchedStyleGarmentID == (hit ? target : nil))
                #expect(look.reasons.joined().contains("本次选择") == hit)
            }
        }
    }

    @Test func plannerDoesNotTurnTentativeFabricTextIntoAConfirmedFeel() async throws {
        var base = fixture()
        base.excluding = []
        base.items[0].fitFeedback = nil
        base.items[0].materialFeel = "crisp"
        base.items[1].name = "柔软长裤"
        func check(_ text: String?, feel: String? = nil, expected: Double) async throws {
            var input = base
            input.items[1].fabric = text
            input.items[1].materialFeel = feel
            #expect(LegacyItemAdapter.project(input.items[1]).fabric == text)
            let result = try await LegacyStylingShadowRunner.outfitPlanner.run(input: input, profile: Profile())
            let evaluation = try #require(result.evaluations.first)
            let basis = try #require(evaluation.dimensionScores.first { $0.dimension == .materialHarmony })
            let look = try #require(StylingPreviewResults.shadow(result).looks.first)
            #expect(basis.score == expected, "\(text ?? "-") / \(feel ?? "-")")
            #expect(look.reasons.joined().contains("面料触感") == (expected != 75))
            #expect(look.score == evaluation.weightedScore)
        }
        for text in [nil, "棉，不挺括", "不确定是否柔软", "not structured", "possibly soft",
                     "柔软或挺括？", "不光滑", "not shiny", "unstructured", "softshell"] {
            try await check(text, expected: 75)
        }
        try await check("挺括棉", expected: 82)
        try await check("柔软针织", expected: 86)
        try await check("挺括棉", feel: "drapey", expected: 86)
        try await check("柔软针织", feel: "crisp", expected: 82)
    }

    @Test func plannerCardExplainsRecordedLayerContrastOnlyOnTheMatchingLook() async throws {
        var input = fixture()
        input.excluding = []
        input.items[0].fitFeedback = nil
        input.items[0].materialFeel = "drape"
        var coat = input.items[0]
        coat.slot = .outer
        coat.id = "jacket"
        coat.name = "白色短外套"
        coat.materialFeel = "crisp"
        input.items.append(coat)
        let planner = LegacyStylingShadowRunner.outfitPlanner
        let result = try await planner.run(input: input, profile: Profile(), noGuidance: true)
        let cards = StylingPreviewResults.shadow(result, noGuidance: true).looks
        #expect(cards.count == 2)
        for card in cards {
            let layered = card.ids.contains("jacket")
            let look = try #require(result.candidates.first { $0.garmentIDs == card.ids })
            let evaluation = try #require(result.evaluations.first { $0.candidateID == look.id })
            let material = try #require(evaluation.dimensionScores.first { $0.dimension == .materialHarmony })
            let text = card.reasons.joined()
            print("LAYER", card.ids, material.score, evaluation.weightedScore, text)
            #expect(material.score == (layered ? 86 : 75))
            #expect(card.score == evaluation.weightedScore)
            #expect(text.contains(material.explanation) == layered)
            #expect(text.contains("「白色短外套」挺括") == layered)
            #expect(text.contains("「宽松白衬衫」垂坠") == layered)
            #expect(!text.contains("叠穿") && !text.contains("提腰"))
        }
    }

    @Test func plannerExplainsOnlyTheSelectedLayersAccentDeduction() async throws {
        var input = fixture()
        input.excluding = []
        input.items[0].name = "朱红衬衫"
        input.items[0].fitFeedback = nil
        input.items[0].colorName = "朱红"
        input.items[0].color = "#ED3018"
        input.items[0].isAccent = true
        var coat = input.items[0]
        coat.id = "coat"
        coat.name = "橙红外套"
        coat.slot = .outer
        coat.colorName = "橙红"
        coat.color = "#FA4A10"
        input.items.append(coat)
        let result = try await LegacyStylingShadowRunner.outfitPlanner.run(input: input, profile: Profile())
        let cards = StylingPreviewResults.shadow(result).looks
        #expect(cards.count == 2)
        for card in cards {
            let layered = card.ids.contains("coat")
            let candidate = try #require(result.candidates.first { $0.garmentIDs == card.ids })
            let evaluation = try #require(result.evaluations.first { $0.candidateID == candidate.id })
            let color = try #require(evaluation.dimensionScores.first { $0.dimension == .visualHarmony })
            #expect(color.score == (layered ? 86 : 89))
            #expect(card.score == evaluation.weightedScore)
            let text = card.reasons.joined()
            #expect(text.contains("朱红衬衫"))
            #expect(text.contains("橙红外套") == layered)
            #expect(text.contains("多处亮色") == layered)
            #expect(text.contains("扣分") == layered)
            #expect(text.contains(color.explanation))
        }
    }

    @Test func editedAndLegacyCutsShareTheSameLayerBudget() async throws {
        var input = fixture()
        input.excluding = []
        input.lockedItemId = "shoes"
        for n in 0..<12 {
            var coat = input.items[0]
            coat.slot = .outer
            coat.id = "coat-\(n)"
            coat.name = "白色外套"
            coat.fitFeedback = nil
            coat.fitExtreme = "oversize"
            input.items.append(coat)
        }
        let seed = LegacyStylingInputAdapter.request(from: input).requestID
        let order = input.items.indices.filter { input.items[$0].slot == .outer }.sorted {
            StylingCandidateGenerator.stableID("\(seed)|\(input.items[$0].id)") <
            StylingCandidateGenerator.stableID("\(seed)|\(input.items[$1].id)")
        }
        // Three temperature ranges, each represented by a legacy and an edited coat.
        for (n, index) in order.prefix(6).enumerated() {
            input.items[index].minTemp = 10 + n / 2
        }
        let last = try #require(order.last)
        input.items[last].name = "藏蓝长风衣"
        input.items[last].color = "#223344"
        input.items[last].colorName = "藏蓝"
        input.items[last].coatLength = "long"
        let windbreaker = input.items[last].id
        let planner = LegacyStylingShadowRunner.outfitPlanner
        let baseline = try await planner.run(input: input, profile: Profile())
        #expect(baseline.candidates.contains { $0.garmentIDs.contains(windbreaker) })
        for n in [1, 3, 5] { input.items[order[n]].fit = "loose" }
        let edited = try await planner.run(input: input, profile: Profile())
        #expect(edited.candidates.contains { $0.garmentIDs.contains(windbreaker) })
        #expect(edited.candidates.allSatisfy { $0.garmentIDs.contains("shoes") })
        #expect(edited.candidates.count == baseline.candidates.count)
    }

    @Test func plannerReservesOuterwearBudgetForDistinctEvidence() async throws {
        var input = fixture()
        input.excluding = []
        input.lockedItemId = "shoes"
        for n in 0..<7 {
            var layer = input.items[0]
            layer.slot = .outer
            layer.id = "layer-\(n)"
            layer.name = "白色防晒衫"
            layer.fitFeedback = nil
            input.items.append(layer)
        }
        let seed = LegacyStylingInputAdapter.request(from: input).requestID
        let last = try #require(input.items.indices.filter { input.items[$0].slot == .outer }.max {
            StylingCandidateGenerator.stableID("\(seed)|\(input.items[$0].id)") <
            StylingCandidateGenerator.stableID("\(seed)|\(input.items[$1].id)")
        })
        input.items[last].name = "藏蓝风衣"
        input.items[last].color = "#223344"
        input.items[last].colorName = "藏蓝"
        input.items[last].coatLength = "long"
        let distinct = input.items[last].id
        let planner = LegacyStylingShadowRunner.outfitPlanner
        let result = try await planner.run(input: input, profile: Profile())
        #expect(result.candidates.count == 3)
        #expect(result.candidates.contains { $0.garmentIDs.contains(distinct) })
        #expect(result.candidates.allSatisfy { $0.garmentIDs.contains("shoes") })
        input.items.reverse()
        let reversed = try await planner.run(input: input, profile: Profile())
        #expect(result.candidates.map(\.signature) == reversed.candidates.map(\.signature))
        input.lockedItemId = distinct
        let pinned = try await planner.run(input: input, profile: Profile())
        let selected = try #require(pinned.candidates.first)
        #expect(selected.garmentIDs.contains(distinct))
        input.excluding = [selected.garmentIDs.sorted()]
        let rejected = try await planner.run(input: input, profile: Profile())
        #expect(rejected.candidates.isEmpty)
        input.excluding = []
        input.items[input.items.count - 1 - last].owned = false
        let unavailable = try await planner.run(input: input, profile: Profile())
        #expect(unavailable.candidates.isEmpty)
    }

    private func fixture() -> FiveInput {
        let shirt = Item(id: "shirt", name: "宽松白衬衫", slot: .top, color: "#FFFFFF", colorName: "白", tone: .neutral, isAccent: false, style: ["日系"], tags: [], formality: 2, minTemp: 10, maxTemp: 28, owned: true, img: "shirt", fitFeedback: "large")
        let trousers = Item(id: "trousers", name: "深色直筒裤", slot: .bottom, color: "#333333", colorName: "深灰", tone: .neutral, isAccent: false, style: ["极简"], tags: [], formality: 2, minTemp: 5, maxTemp: 30, owned: true, img: "trousers")
        let shoes = Item(id: "shoes", name: "日常鞋", slot: .shoes, color: "#222222", colorName: "黑", tone: .neutral, isAccent: false, style: [], tags: [], formality: 2, minTemp: 0, maxTemp: 35, owned: true, img: "shoes")
        let rejected: Set<[String]> = [["shirt", "trousers", "shoes"]]
        return FiveInput(
            items: [shirt, trousers, shoes], occasion: .casual, intent: .relaxed,
            city: .unknown,
            ctx: SixContext(occasion: .casual, intent: .relaxed, height: nil, bust: nil, waist: nil, hips: nil, coldest: nil),
            anchors: [], dateKey: "2026-12-15", excluding: rejected,
            lockedItemId: "shirt"
        )
    }


    /// Reproducible examples from the shipping shadow adapter; fixtures are entirely fictional.
    @Test func exportThreeBusinessLoopExamples() async throws {
        let runner = LegacyStylingShadowRunner.outfitPlanner
        for (label, count, scene, commute, measured) in BusinessWardrobe.fixtures {
            var input = fixture()
            input.excluding = []
            input.occasion = scene
            input.ctx.occasion = scene
            input.commuteMode = commute
            if commute != nil {
                input.city = City(forDate: input.dateKey, sky: "小雨", feelsLike: 20, humidity: 86,
                                  wind: 2, isUnknown: false)
            }
            let items = BusinessWardrobe.items(count)
            #expect(items.count == 2 * count + 1)
            let topTemplate = items[0]
            input.items = items
            let dictionary = Dictionary(uniqueKeysWithValues: items.map { ($0.id, $0.name) })
            let before = ContinuousClock.now
            let original = try await runner.run(input: input, profile: Profile(), measuredHigherWaistCue: measured)
            let computeTime = before.duration(to: .now)
            let first = try #require(original.candidates.first)
            input.excluding = [first.garmentIDs.sorted()]
            let changed = try await runner.run(input: input, profile: Profile(), measuredHigherWaistCue: measured)
            #expect(!changed.candidates.isEmpty)
            #expect(changed.candidates.allSatisfy { $0.signature != first.signature })
            let skippedBody = BusinessWardrobe.foundation(first.garmentIDs, in: items)
            #expect(changed.candidates.allSatisfy {
                BusinessWardrobe.foundation($0.garmentIDs, in: items) != skippedBody
            })
            for results in [original, changed] {
                #expect(results.candidates.allSatisfy { $0.garmentIDs.contains(topTemplate.id) })
                #expect(Set(results.candidates.map(\.signature)).count == results.candidates.count)
                let bodies = results.candidates.compactMap { BusinessWardrobe.foundation($0.garmentIDs, in: items) }
                #expect(Set(bodies).count == results.candidates.count)
            }
            func rows(_ result: StylingEngineResult) throws -> [[String: Any]] {
                try result.candidates.map { look in
                    let score = try #require(result.evaluations.first { $0.candidateID == look.id })
                    #expect(!score.hasHardViolation)
                    return [
                        "单品": look.garmentIDs.map { dictionary[$0] ?? $0 },
                        "风格": look.styleDirection,
                        "评分": score.weightedScore,
                        "理由": score.dimensionScores.filter { !$0.explanation.isEmpty }.map(\.explanation),
                        "提醒": score.findings.filter { $0.severity == .soft }.map(\.message)
                    ]
                }
            }
            let summary: [String: Any] = [
                "衣橱": label, "件数": items.count, "场景": scene.rawValue,
                "出行": commute ?? "未知", "天气": input.city.isUnknown ? "未知" : input.city.sky,
                "锁定": topTemplate.name, "首轮耗时": String(describing: computeTime),
                "重复套数": original.candidates.count - Set(original.candidates.map(\.signature)).count,
                "首轮": try rows(original), "换掉首套后": try rows(changed)
            ]
            let data = try JSONSerialization.data(withJSONObject: summary, options: [.sortedKeys])
            // SwiftPM may discard a pipe chunk split inside a UTF-8 character.
            // JSON escapes keep long records ASCII without losing the original text.
            let json = String(decoding: data, as: UTF8.self).utf16.map { unit in
                unit < 128 ? String(UnicodeScalar(unit)!) : String(format: "\\u%04X", Int(unit))
            }.joined()
            print("SOFU_CASE " + json)
        }
    }

    @Test func unlockedThenKeepFirstTopAndSkipAcrossThreeSizes() async throws {
        for (_, count, scene, commute, measured) in BusinessWardrobe.fixtures {
            var input = fixture()
            input.items = BusinessWardrobe.items(count)
            input.lockedItemId = nil
            input.excluding = []
            input.occasion = scene
            input.ctx.occasion = scene
            input.commuteMode = commute
            if commute != nil {
                input.city = City(forDate: input.dateKey, sky: "小雨", feelsLike: 20, humidity: 86,
                                  wind: 2, isUnknown: false)
            }
            let runner = LegacyStylingShadowRunner.outfitPlanner
            let start = try await runner.run(input: input, profile: Profile(), personalizationEnabled: false,
                                             measuredHigherWaistCue: measured)
            let first = try #require(start.candidates.first)
            let top = try #require(input.items.first { $0.slot == .top && first.garmentIDs.contains($0.id) })
            input.lockedItemId = top.id
            input.excluding = [first.garmentIDs.sorted()]
            let next = try await runner.run(input: input, profile: Profile(), personalizationEnabled: false,
                                            measuredHigherWaistCue: measured)
            #expect(first.garmentIDs.contains("shoes"))
            #expect(!next.candidates.isEmpty)
            for look in next.candidates {
                #expect(look.garmentIDs.contains(top.id))
                #expect(look.garmentIDs.contains("shoes"))
                #expect(look.garmentIDs.sorted() != first.garmentIDs.sorted())
            }
        }
    }

    @Test func plannerDistinguishesRecordedCutsAcrossLegacyAndEditedFits() async throws {
        var input = fixture()
        input.lockedItemId = nil
        input.excluding = []
        var shirt = input.items.removeFirst()
        shirt.fitFeedback = nil
        for (id, fit, extreme) in [("edited", "loose", "oversize"), ("legacy", nil, "oversize"),
                                   ("relaxed", "loose", nil), ("regular", "regular", nil)] {
            shirt.id = id
            shirt.fit = fit
            shirt.fitExtreme = extreme
            input.items.append(shirt)
        }
        let planner = LegacyStylingShadowRunner.outfitPlanner
        let result = try await planner.run(input: input, profile: Profile())
        let tops = input.items.filter { $0.slot == .top }
        let cuts = result.candidates.compactMap { look in
            tops.first { look.garmentIDs.contains($0.id) }.flatMap { LegacyItemAdapter.project($0).recordedFitTag }
        }
        #expect(cuts.sorted() == ["Oversize", "合身", "微宽松"].sorted())
        #expect(result.candidates.allSatisfy { $0.garmentIDs.contains("shoes") })
        input.lockedItemId = "edited"
        let locked = try await planner.run(input: input, profile: Profile())
        #expect(locked.candidates.first?.garmentIDs.contains("edited") == true)
        input.excluding = [try #require(locked.candidates.first).garmentIDs.sorted()]
        input.lockedItemId = nil
        let swapped = try await planner.run(input: input, profile: Profile())
        #expect(swapped.candidates.count == 2)
        #expect(swapped.candidates.allSatisfy { $0.garmentIDs.contains("relaxed") || $0.garmentIDs.contains("regular") })
    }

    @Test func plannerUsesRecordedDifferencesNotNamesOrStyleLabels() async throws {
        var input = fixture()
        input.excluding = []
        input.items[0].length = "long"
        input.items[0].fitFeedback = nil
        var copy = input.items[1]
        copy.id = "copy"
        copy.name = "另一条裤子"
        copy.style = ["复古"]
        copy.silhouette = "straight"
        input.items.append(copy)
        let planner = LegacyStylingShadowRunner.outfitPlanner
        let sparse = try await planner.run(input: input, profile: Profile())
        #expect(sparse.candidates.count == 1)
        let initial = try #require(sparse.candidates.first)
        input.excluding = [initial.garmentIDs.sorted()]
        let fallback = try await planner.run(input: input, profile: Profile())
        #expect(fallback.candidates.count == 1)
        #expect(fallback.candidates.first?.signature != initial.signature)
        input.excluding = []
        input.items[1].silhouette = "wide"
        let distinct = try await planner.run(input: input, profile: Profile())
        #expect(distinct.candidates.count == 2)
        input.items[1].silhouette = nil
        input.items[1].materialFeel = "glossy"
        input.items[3].materialFeel = "matte"
        let textures = try await planner.run(input: input, profile: Profile())
        #expect(textures.candidates.count == 2)
        input.items.reverse()
        let reversed = try await planner.run(input: input, profile: Profile())
        #expect(reversed == textures)
    }

    #if DEBUG || SOFU_OUTFIT_PLANNER
    @Test func measuredWaistCueUsesRecordedOnePieceWithoutLearning() async throws {
        var input = fixture()
        input.excluding = []
        input.items.remove(at: 1)
        input.items[0].name = "藏蓝连衣裙"
        input.items[0].tags = ["onepiece"]
        input.items[0].fitFeedback = nil
        input.items[0].waistRise = "high"
        func check(_ measured: Bool?, rewarded: Bool) async throws {
            let result = try await LegacyStylingShadowRunner.outfitPlanner.run(
                input: input, profile: Profile(), personalizationEnabled: false,
                noGuidance: true, measuredHigherWaistCue: measured)
            let card = try #require(StylingPreviewResults.shadow(result, noGuidance: true).looks.first)
            let ratio = try #require(result.evaluations.first?.dimensionScores.first { $0.dimension == .proportion })
            let text = card.reasons.joined()
            print("dress waist", ratio.score, card.score ?? -1, text)
            #expect(ratio.score == (rewarded ? 78 : 72))
            #expect(text.contains("根据你填写的比例") == rewarded)
            #expect(!text.contains("高腰的下装"))
        }
        try await check(nil, rewarded: false)
        try await check(true, rewarded: true)
        try await check(false, rewarded: false)
        input.items[0].fitFeedback = "small"
        try await check(true, rewarded: false)
        input.items[0].fitFeedback = nil
        input.items[0].waistRise = nil
        input.items[0].name = "高腰连衣裙"
        input.items[0].silhouette = "x"
        try await check(true, rewarded: false)
        input.items[0].waistRise = "low"
        try await check(true, rewarded: false)
    }

    @Test func recordedStructureReachesCardWithoutInventingPersonalTaste() async throws {
        var input = fixture()
        input.excluding = []
        input.items[0].fitFeedback = nil
        input.items[1].materialFeel = "drape"
        input.styleTrack = StyleTrack(styles: [:], colors: [:], materials: ["软糯": 1], fits: [:])
        for (structure, feel, score) in [("crisp", nil, 86.0), ("soft", nil, 82),
                                         ("unknown", nil, 75), ("crisp", "drape", 82)] {
            input.items[0].structure = structure
            input.items[0].materialFeel = feel
            let result = try await LegacyStylingShadowRunner.outfitPlanner.run(input: input, profile: Profile())
            let evaluation = try #require(result.evaluations.first)
            let harmony = try #require(evaluation.dimensionScores.first { $0.dimension == .materialHarmony })
            let card = try #require(StylingPreviewResults.shadow(result).looks.first)
            print("STRUCTURE", structure, feel ?? "-", harmony.score, card.reasons)
            #expect(harmony.score == score)
            #expect(card.reasons.joined().contains("「宽松白衬衫」挺括") == (score == 86))
            #expect(evaluation.dimensionScores.first { $0.dimension == .personalStyle }?.score == 75)
        }
    }

    @Test func plannerDrapeAliasesShareScoresAndReasons() async throws {
        var input = fixture()
        input.excluding = []
        input.items[0].fitFeedback = nil
        input.items[0].materialFeel = "crisp"
        input.items[1].name = "垂坠长裤"
        input.styleTrack = StyleTrack(styles: [:], colors: [:], materials: ["垂坠": 1], fits: [:])
        let planner = LegacyStylingShadowRunner.outfitPlanner
        func evaluate(_ code: String?) async throws -> (StylingEvaluation, [String]) {
            var sample = input
            sample.items[1].materialFeel = code
            let result = try await planner.run(input: sample, profile: Profile())
            let evaluation = try #require(result.evaluations.first)
            let look = try #require(StylingPreviewResults.shadow(result).looks.first)
            let harmony = try #require(evaluation.dimensionScores.first { $0.dimension == .materialHarmony })
            print("DRAPE", code ?? "nil", harmony.score, evaluation.weightedScore, harmony.explanation, look.reasons)
            #expect(look.score == evaluation.weightedScore)
            return (evaluation, look.reasons)
        }
        let current = try await evaluate("drape")
        #expect(current.0.dimensionScores.first { $0.dimension == .materialHarmony }?.score == 86)
        #expect(current.1.joined().contains("「垂坠长裤」记录的材质感「垂坠」"))
        for code in ["drapey", "垂坠", " DRAPE "] {
            let legacy = try await evaluate(code)
            #expect(legacy.0 == current.0)
            #expect(legacy.1 == current.1)
        }
        for code in [nil, "unknown", "undraped"] {
            let missing = try await evaluate(code)
            #expect(missing.0.dimensionScores.first { $0.dimension == .materialHarmony }?.score == 75)
            #expect(!missing.1.joined().contains("记录的材质感"))
        }
        for code in ["soft", "柔软", "软糯"] {
            let soft = try await evaluate(code)
            #expect(soft.0.dimensionScores.first { $0.dimension == .materialHarmony }?.score == 86)
            #expect(soft.0.dimensionScores.first { $0.dimension == .personalStyle }?.score == 75)
            #expect(!soft.1.joined().contains("记录的材质感"))
        }
        input.styleTrack = StyleTrack(styles: [:], colors: [:], materials: ["软糯": 1], fits: [:])
        let softMatch = try await evaluate("soft")
        let drapeMismatch = try await evaluate("drape")
        #expect(softMatch.1.joined().contains("记录的材质感「软糯」"))
        #expect(!drapeMismatch.1.joined().contains("记录的材质感"))
        input.items[0].fit = "regular"
        input.styleTrack = StyleTrack(styles: [:], colors: ["白": 1], materials: ["垂坠": 1], fits: ["合身": 1])
        let combined = try await evaluate("drapey")
        let style = try #require(combined.0.dimensionScores.first { $0.dimension == .personalStyle })
        #expect(style.score == 80)
        #expect(style.matchedMaterialGarmentID == "trousers")
    }

    @Test func plannerMaterialPreferenceFollowsTheActualPiece() async throws {
        var input = fixture()
        input.excluding = []
        input.items = BusinessWardrobe.items(2)
        input.items[2].materialFeel = "crisp"
        input.items[3].materialFeel = "drape"
        let planner = LegacyStylingShadowRunner.outfitPlanner
        func run(_ materials: [String: Double], learning: Bool = true) async throws -> StylingEngineResult {
            let track = StyleTrack(styles: [:], colors: [:], materials: materials, fits: [:])
            return try await planner.run(input: input, profile: Profile(), styleTrack: track,
                                         personalizationEnabled: learning, noGuidance: true)
        }
        let neutral = try await run([:])
        for (tag, id, name) in [("挺括", "bottom-0", "炭灰直筒长裤"), ("垂坠", "bottom-1", "米白九分裤")] {
            let result = try await run([tag: 1])
            let looks = StylingPreviewResults.shadow(result, noGuidance: true).looks
            let first = try #require(looks.first)
            print("MATERIAL", tag, first.ids, first.score as Any, first.reasons)
            #expect(first.ids.contains(id))
            #expect(first.reasons.joined().contains("「" + name + "」记录的材质感「" + tag + "」"))
            #expect(looks.count == 2)
            for evaluation in result.evaluations {
                let prior = try #require(neutral.evaluations.first { $0.candidateID == evaluation.candidateID })
                let look = try #require(result.candidates.first { $0.id == evaluation.candidateID })
                if look.garmentIDs.contains(id) {
                    #expect(evaluation.weightedScore > prior.weightedScore)
                    #expect(evaluation.dimensionScores.filter { $0.dimension != .personalStyle }
                        == prior.dimensionScores.filter { $0.dimension != .personalStyle })
                } else { #expect(evaluation == prior) }
            }
            let off = try await run([tag: 1], learning: false)
            #expect(off == neutral)
        }
        let weak = try await run(["挺括": 0.19])
        #expect(weak == neutral)
    }

    @Test func plannerMaterialRequiresRecordedEvidenceAndSharesTheCap() async throws {
        var input = fixture()
        input.excluding = []
        input.items[0].fitFeedback = nil
        input.items[0].name = "挺括白衬衫"
        input.items[0].warmth = 5
        input.items[1].materialFeel = "unknown"
        input.items[2].materialFeel = "crisp"
        input.recentOutfits = [["shirt", "shoes", "trousers"]]
        let planner = LegacyStylingShadowRunner.outfitPlanner
        let track = StyleTrack(kind: "workday", styles: [:], colors: [:],
                               materials: ["挺括": 1, "厚重": 1], fits: [:])
        let missing = try await planner.run(input: input, profile: Profile(), styleTrack: track)
        let neutral = try await planner.run(input: input, profile: Profile())
        #expect(missing == neutral)
        input.items[0].fit = "slim"
        input.items[0].materialFeel = "crisp"
        input.items[1].materialFeel = "crisp"
        var all = track
        all.colors = ["白": 1]
        all.fits = ["修身": 1]
        let combined = try await planner.run(input: input, profile: Profile(), styleTrack: all)
        let evaluation = try #require(combined.evaluations.first)
        let style = try #require(evaluation.dimensionScores.first { $0.dimension == .personalStyle })
        #expect(style.score == 80)
        #expect(style.matchedColorGarmentID == "shirt")
        #expect(style.matchedFitGarmentID == "shirt")
        #expect(style.matchedMaterialGarmentID != nil)
        #expect(style.explanation.components(separatedBy: "记录的材质感").count == 2)
        input.items[0].laundry = true
        let unavailable = try await planner.run(input: input, profile: Profile(), styleTrack: all)
        #expect(unavailable.candidates.isEmpty)
    }

    @Test func plannerUsesRecordedCutWithoutInferringWearerFit() async throws {
        var input = fixture()
        input.excluding = []
        input.items = BusinessWardrobe.items(2)
        input.items[2].fit = "slim"
        input.items[3].fit = "loose"
        let planner = LegacyStylingShadowRunner.outfitPlanner
        func run(_ fits: [String: Double], colors: [String: Double] = [:], learning: Bool = true,
                 measured: Bool? = nil) async throws -> StylingEngineResult {
            let track = StyleTrack(styles: [:], colors: colors, fits: fits)
            return try await planner.run(input: input, profile: Profile(), styleTrack: track,
                                         personalizationEnabled: learning, noGuidance: true,
                                         measuredHigherWaistCue: measured)
        }
        let neutral = try await run([:])
        let slim = try await run(["修身": 1])
        let relaxed = try await run(["微宽松": 1])
        for (result, id, tag) in [(slim, "bottom-0", "修身"), (relaxed, "bottom-1", "微宽松")] {
            let looks = StylingPreviewResults.shadow(result, noGuidance: true).looks
            let first = try #require(looks.first)
            let before = try #require(StylingPreviewResults.shadow(neutral).looks.first { $0.ids.contains(id) })
            print("FIT", tag, first.ids, before.score as Any, first.score as Any, first.reasons)
            #expect(first.ids.contains(id))
            let previous = try #require(before.score)
            let current = try #require(first.score)
            #expect(current > previous)
            #expect(first.reasons.joined().contains("版型「" + tag + "」"))
            #expect(looks.count == 2)
            #expect(looks.last?.reasons.joined().contains("版型「") == false)
        }
        let disabled = try await run(["微宽松": 1], learning: false, measured: true)
        let manual = try await run([:], learning: false, measured: true)
        #expect(disabled == manual)
        let high = try #require(StylingPreviewResults.shadow(disabled).looks.first { $0.ids.contains("bottom-0") })
        #expect(high.reasons.joined().contains(StylingRuleEvaluator.measuredHigherWaistReason))
        input.items[0].fit = "slim"
        let combined = try await run(["修身": 1], colors: ["灰": 1, "白": 1])
        #expect(combined.evaluations.allSatisfy { evaluation in
            evaluation.dimensionScores.first { $0.dimension == .personalStyle }?.score == 80
        })
    }

    @Test func fitTrackRequiresEvidenceBeyondWorkdayDefaults() {
        let photo = StyleTagEvidence(tags: StyleTagSet(styles: [], colors: [], fits: ["修身"]))
        let profile = Profile(preferredStyleTags: [photo])
        var track = StyleTrack(kind: "workday", styles: [:], colors: [:],
                               fits: ["合身": 0.3, "修身": 0.49, "微宽松": 0.19])
        let weak = LegacyStylingInputAdapter.preferences(profile: profile, track: track)
        #expect(weak.preferredSilhouettes.isEmpty)
        track.fits["修身"] = 0.5
        #expect(LegacyStylingInputAdapter.preferences(profile: profile, track: track).preferredSilhouettes == ["修身"])
        #expect(LegacyStylingInputAdapter.preferences(profile: profile).preferredSilhouettes == ["修身"])
        #expect(LegacyStylingInputAdapter.preferences(profile: profile, track: track,
                                                      personalizationEnabled: false).preferredSilhouettes.isEmpty)
    }

    @Test func recordedCutsStaySeparateFromFeedbackAndHistory() async throws {
        var input = fixture()
        input.excluding = []
        input.intent = .bold
        input.recentOutfits = [["shirt", "shoes", "trousers"]]
        input.items[2].fit = "loose"
        let planner = LegacyStylingShadowRunner.outfitPlanner
        func check(_ preference: String, expected: Bool) async throws {
            let track = StyleTrack(styles: [:], colors: [:], fits: [preference: 1])
            let result = try await planner.run(input: input, profile: Profile(), styleTrack: track)
            let evaluation = try #require(result.evaluations.first)
            let style = try #require(evaluation.dimensionScores.first { $0.dimension == .personalStyle })
            #expect(style.score == (expected ? 80 : 75))
            #expect(style.matchedFitGarmentID == (expected ? "shirt" : nil))
            let text = StylingPreviewResults.shadow(result).looks.first?.reasons.joined() ?? ""
            #expect(text.contains("记录的版型") == expected)
        }
        input.items[0].fitFeedback = "fit"
        try await check("合身", expected: false)
        try await check("微宽松", expected: false)
        input.items[0].fitFeedback = "small"
        try await check("紧身", expected: false)
        input.items[0].fit = "slim"
        try await check("修身", expected: false)
        input.items[0].fitFeedback = "large"
        try await check("Oversize", expected: false)
        input.items[0].fitFeedback = nil
        input.items[0].fit = "loose"
        input.items[0].fitExtreme = "oversize"
        try await check("微宽松", expected: false)
        try await check("Oversize", expected: true)
        input.items[0].fitFeedback = "large"
        try await check("Oversize", expected: false)
    }

    @Test func plannerColorEvidenceChangesOnlyMatchingLooks() async throws {
        var input = fixture()
        input.excluding = []
        input.items = BusinessWardrobe.items(3)
        let planner = LegacyStylingShadowRunner.outfitPlanner
        func run(_ colors: [String: Double], learning: Bool = true, measured: Bool? = nil) async throws -> StylingEngineResult {
            let track = StyleTrack(styles: ["极简": 1], colors: colors, fits: [:])
            return try await planner.run(input: input, profile: Profile(), styleTrack: track,
                                         personalizationEnabled: learning, noGuidance: true, measuredHigherWaistCue: measured)
        }
        let baseline = try await run([:])
        let navy = try await run(["藏青": 1])
        let cream = try await run(["米色": 1])
        for (result, id, name) in [(navy, "bottom-2", "深蓝及踝长裤"), (cream, "bottom-1", "米白九分裤")] {
            let looks = StylingPreviewResults.shadow(result, noGuidance: true).looks
            let first = try #require(looks.first)
            #expect(first.ids.contains(id))
            #expect(first.reasons.joined().contains(name + "」的颜色"))
            #expect(looks.count == 3)
            for look in looks {
                let prior = try #require(baseline.candidates.first { $0.garmentIDs == look.ids })
                let oldScore = try #require(baseline.evaluations.first { $0.candidateID == prior.id })
                let score = try #require(look.score)
                if look.ids.contains(id) { #expect(score > oldScore.weightedScore) }
                else {
                    #expect(score == oldScore.weightedScore)
                    #expect(!look.reasons.joined().contains("颜色偏好"))
                }
            }
            print("PALETTE", first.ids, first.score as Any, first.reasons)
        }
        let disabled = try await run(["藏青": 1], learning: false, measured: true)
        let manual = try await run([:], learning: false, measured: true)
        #expect(disabled == manual)
        let high = try #require(StylingPreviewResults.shadow(disabled).looks.first { $0.ids.contains("bottom-0") })
        #expect(high.reasons.joined().contains(StylingRuleEvaluator.measuredHigherWaistReason))
        let weak = try await run(["米色": 0.19])
        #expect(weak == baseline)
    }

    @Test func workdayDefaultsAndUnknownColorsNeverImplyPreference() async throws {
        var input = fixture()
        input.excluding = []
        input.items[0].fitFeedback = nil
        let track = StyleTrack(kind: "workday", styles: [:],
                               colors: ["黑": 0.2, "白": 0.2, "灰": 0.2, "藏青": 1], fits: [:])
        input.styleTrack = track
        let weakPhoto = StyleTagEvidence(tags: StyleTagSet(styles: [], colors: ["白"], fits: []))
        let profile = Profile(preferredStyleTags: [weakPhoto])
        let preferences = LegacyStylingInputAdapter.preferences(profile: profile, track: track)
        #expect(preferences.likedColors == ["藏青"])
        input.items[1].colorName = "未知"
        input.items[1].color = "#253451"
        input.items[2].colorName = "藏青"
        let planner = LegacyStylingShadowRunner.outfitPlanner
        let result = try await planner.run(input: input, profile: profile)
        let look = try #require(StylingPreviewResults.shadow(result).looks.first)
        #expect(!look.reasons.joined().contains("颜色偏好"))
        let off = try await planner.run(input: input, profile: profile, personalizationEnabled: false)
        #expect(look.score == off.evaluations.first?.weightedScore)
        input.items[1].colorName = "深蓝"
        input.items[0].colorName = "藏青"
        let twice = try await planner.run(input: input, profile: profile)
        let style = try #require(twice.evaluations.first?.dimensionScores.first { $0.dimension == .personalStyle })
        #expect(style.score == 80)
        #expect(style.matchedColorGarmentID != "shoes")
    }

    @Test func cyclingDoesNotPadTheSlateWithKnownFloorLength() async throws {
        var input = fixture()
        input.excluding = []
        input.items = BusinessWardrobe.items(4)
        input.commuteMode = "骑行"
        let planner = LegacyStylingShadowRunner.outfitPlanner
        let choices = try await planner.run(input: input, profile: Profile())
        #expect(!choices.candidates.isEmpty)
        #expect(choices.candidates.allSatisfy { !$0.garmentIDs.contains("bottom-3") })
        input.items.removeAll { $0.slot == .bottom && $0.id != "bottom-3" }
        let only = try await planner.run(input: input, profile: Profile())
        let fallback = try #require(StylingPreviewResults.shadow(only).looks.first)
        #expect(fallback.reasons.joined().contains("灰褐阔腿裤"))
        #expect(fallback.reasons.joined().contains("拖地"))
    }

    @Test func plannerReasonsUseOnlySelectedEvidence() async throws {
        var input = fixture()
        input.excluding = []
        input.items[0].length = "long"
        input.items[0].fitFeedback = nil
        input.styleTrack = StyleTrack(styles: ["极简": 1], colors: [:], fits: [:])
        let result = try await LegacyStylingShadowRunner.outfitPlanner.run(
            input: input, profile: Profile(), personalizationEnabled: false, noGuidance: true)
        let evaluation = try #require(result.evaluations.first)
        let preview = StylingPreviewResults.shadow(result, noGuidance: true)
        let look = try #require(preview.looks.first)
        #expect(look.score == evaluation.weightedScore)
        let text = look.reasons.joined()
        #expect(text.contains("宽松白衬衫") && text.contains("深色直筒裤"))
        for invented in ["短上衣", "提腰", "叠穿", "偏好", "适合当前生活情境", "根据你填写"] {
            #expect(!text.contains(invented))
        }
        let weather = try #require(evaluation.dimensionScores.first { $0.dimension == .lifestyleFit })
        #expect(weather.explanation.contains("未知"))
        #expect(evaluation.dimensionScores.first { $0.dimension == .personalStyle }?.score == 75)
    }
    #endif

    @Test func comparisonDistinguishesClonesFromSharedShoes() {
        let items = BusinessWardrobe.items(8)
        let first = ["shirt", "bottom-0", "shoes"]
        let clone = ["shirt", "bottom-4", "shoes"]
        let other = ["shirt", "bottom-1", "shoes"]
        let matches = BusinessWardrobe.repeats(first, against: [Array(first.reversed()), clone, other], in: items)
        #expect(matches["exact"] == [first.sorted()])
        #expect(matches["sameTopAndBottomTemplates"] == [clone.sorted()])
    }

    @Test func recordedWaistRiseRespondsOnlyToMeasuredEvidence() async throws {
        var input = fixture()
        input.excluding = []
        input.items[0].fitFeedback = nil
        input.items[1].waistRise = "high"
        var other = input.items[1]
        other.id = "unknown"
        other.name = "高腰款名称不能替代已记录属性"
        other.waistRise = nil
        input.items.append(other)

        func score(for id: String, measured: Bool?) async throws -> StylingDimensionScore {
            let result = try await LegacyStylingShadowRunner().run(
                input: input, profile: Profile(), personalizationEnabled: false, measuredHigherWaistCue: measured
            )
            let candidate = try #require(result.candidates.first { $0.garmentIDs.contains(id) })
            let evaluation = try #require(result.evaluations.first { $0.candidateID == candidate.id })
            return try #require(evaluation.dimensionScores.first { $0.dimension == .proportion })
        }
        let before = try await score(for: "trousers", measured: nil)
        let after = try await score(for: "trousers", measured: true)
        #expect(after.score == before.score + 6)
        #expect(after.explanation == StylingRuleEvaluator.measuredHigherWaistReason)
        let unknownBefore = try await score(for: "unknown", measured: nil)
        let unknownAfter = try await score(for: "unknown", measured: true)
        #expect(unknownBefore == unknownAfter)
    }

    @Test func profileWordsUsePlannerEvidenceAcrossBothTracks() {
        var work = StyleTrack(kind: "workday", styles: ["极简": 0.3, "干练": 0.3],
                              colors: ["灰": 0.2, "白": 0.2, "黑": 0.2], fits: ["修身": 0.3, "合身": 0.3])
        #expect(work.profileWords.isEmpty)
        work.materials = ["垂坠": 1]
        #expect(work.profileWords == ["垂坠"])
        work.stylesBeforePrior = ["极简": 1]
        work.colorsBeforePrior = ["灰": 0.1, "白": 0.8]
        work.fitsBeforePrior = ["修身": 0.9]
        work.styles["极简"] = 1
        work.colors = ["灰": 0.3, "白": 1, "黑": 0.2]
        work.fits["修身"] = 1
        let weekend = StyleTrack(kind: "weekend", styles: ["复古": 1], colors: ["灰": 0.2], fits: [:])
        #expect(weekend.profileWords == ["复古", "灰"])
        #expect(work.profileWords == ["极简", "白", "垂坠", "修身"])
        let planner = LegacyStylingInputAdapter.preferences(profile: Profile(), track: work)
        #expect(planner.preferredStyleFamilies == ["极简"])
        #expect(planner.likedColors == ["白"])
        #expect(planner.preferredSilhouettes == ["修身"])
        let off = LegacyStylingInputAdapter.preferences(profile: Profile(), track: work, personalizationEnabled: false)
        #expect(off.preferredStyleFamilies.isEmpty && off.likedColors.isEmpty && off.preferredSilhouettes.isEmpty)
    }

    @Test func constructionNamesAreNotPersonalStyleEvidence() async throws {
        var input = fixture()
        input.excluding = []
        input.items[0].style = []
        input.items[1].style = []
        input.items[1].silhouette = "wide"
        input.styleTrack = StyleTrack(styles: ["干练": 1], colors: [:], fits: [:])
        let runner = LegacyStylingShadowRunner.outfitPlanner
        let blank = try await runner.run(input: input, profile: Profile())
        for (index, cut) in [(0, "双排扣"), (1, "A字"), (1, "阔腿西裤")] {
            var recorded = input
            recorded.items[index].name = ["上衣", "下装"][index]
            recorded.items[index].styleName = cut
            let result = try await runner.run(input: recorded, profile: Profile())
            let score = try #require(result.evaluations.first?.dimensionScores.first { $0.dimension == .personalStyle })
            print("CUT", cut, score.score, score.explanation)
            #expect(score.score == 75)
            #expect(score == blank.evaluations.first?.dimensionScores.first { $0.dimension == .personalStyle })
            #expect(LegacyItemAdapter.project(recorded.items[1]).silhouette == "wide")
            recorded.items[index].style = ["干练"]
            let tagged = try await runner.run(input: recorded, profile: Profile())
            let match = try #require(tagged.evaluations.first?.dimensionScores.first { $0.dimension == .personalStyle })
            print("TAG", cut, match.score, match.explanation)
            #expect(match.score == 94 && match.matchedStyleGarmentID == recorded.items[index].id)
            #expect(match.explanation.contains(recorded.items[index].name))
            #expect(!match.explanation.contains(cut))
        }
    }

    @Test func directionAloneIsNotGarmentEvidence() async throws {
        var input = fixture()
        input.excluding = []
        input.items[0].style = []
        input.styleTrack = StyleTrack(styles: ["干练": 1], colors: [:], fits: [:])
        let runner = LegacyStylingShadowRunner.outfitPlanner
        for (cue, expected) in [("", 75.0), ("日系", 68.0), (" 干练 ", 94.0)] {
            input.items[1].style = cue.isEmpty ? [] : [cue]
            let result = try await runner.run(input: input, profile: Profile())
            let look = try #require(result.candidates.first)
            #expect(look.styleDirection == "干练")
            #expect(Set(look.garmentIDs) == ["shirt", "trousers", "shoes"])
            let evaluation = try #require(result.evaluations.first { $0.candidateID == look.id })
            let style = try #require(evaluation.dimensionScores.first { $0.dimension == .personalStyle })
            print("ECHO", cue, style.score, evaluation.weightedScore, style.explanation)
            #expect(style.score == expected)
            #expect(style.explanation.contains("深色直筒裤") == (expected == 94))
            #if DEBUG
            let shown = try #require(StylingPreviewResults.shadow(result).looks.first)
            #expect(shown.reasons.joined().contains("「深色直筒裤」记录的风格「干练」") == (expected == 94))
            #endif
        }
    }

    @Test func workdayStyleDefaultsAreNotPersonalEvidence() async throws {
        var input = fixture()
        input.items = BusinessWardrobe.items(2)
        input.excluding = []
        input.dateKey = "2026-12-18"
        input.occasion = .commute
        input.ctx.occasion = .commute
        input.intent = nil
        input.ctx.intent = nil
        let runner = LegacyStylingShadowRunner.outfitPlanner
        let empty = try await runner.run(input: input, profile: Profile())
        var track = StyleTrack(kind: "workday", styles: ["极简": 0.3, "干练": 0.3],
                               colors: ["黑": 0.2, "白": 0.2, "灰": 0.2], materials: ["垂坠": 1],
                               fits: ["合身": 0.3, "修身": 0.3])
        input.styleTrack = track
        let material = try await runner.run(input: input, profile: Profile())
        func report(_ label: String, _ result: StylingEngineResult) throws -> Double {
            let evaluation = try #require(result.evaluations.first)
            let style = try #require(evaluation.dimensionScores.first { $0.dimension == .personalStyle })
            print("PRIOR", label, result.candidates.first?.signature ?? "", style.score, evaluation.weightedScore, style.explanation)
            return style.score
        }
        let neutralScore = try report("empty", empty)
        let materialScore = try report("material", material)
        #expect(neutralScore == 75)
        #expect(materialScore == neutralScore)
        #expect(material == empty)
        #expect(LegacyStylingInputAdapter.preferences(profile: Profile(), track: track).preferredMaterials == ["垂坠"])
        for family in ["极简", "干练"] {
            var preferred = track
            preferred.styles[family] = 1
            input.styleTrack = preferred
            let result = try await runner.run(input: input, profile: Profile())
            let personal = try report(family, result)
            // The original trousers record 极简 only. Supply real evidence for 干练 too.
            if family == "干练" {
                #expect(personal == 68)
                var recorded = input
                recorded.items[0].style = [family]
                let confirmed = try await runner.run(input: recorded, profile: Profile())
                let confirmedScore = try report("recorded", confirmed)
                #expect(confirmedScore == 94)
            } else { #expect(personal == 94) }
            #expect(result.candidates.first?.styleDirection == family)
            let disabled = try await runner.run(input: input, profile: Profile(), personalizationEnabled: false)
            #expect(disabled == empty)
        }
        let photo = Profile(preferredStyleTags: [.init(tags: .init(styles: ["极简"], colors: [], fits: []))])
        track.styles["极简"] = 0.49
        #expect(LegacyStylingInputAdapter.preferences(profile: photo, track: track).preferredStyleFamilies.isEmpty)
        track.styles["极简"] = 0.5
        #expect(LegacyStylingInputAdapter.preferences(profile: photo, track: track).preferredStyleFamilies == ["极简"])
        #expect(LegacyStylingInputAdapter.preferences(profile: photo).preferredStyleFamilies == ["极简"])
        // Both scores hit the legacy cap, but the observed order must survive.
        track.styles = ["极简": 1, "干练": 1, "复古": 0.9]
        track.stylesBeforePrior = ["极简": 1, "干练": 0.8, "复古": 0.9]
        let observed = LegacyStylingInputAdapter.preferences(profile: photo, track: track)
        #expect(observed.preferredStyleFamilies == ["极简", "复古", "干练"])
        let explicit = StylingPreferenceProfile(preferredStyleFamilies: ["极简"])
        let direct = try await StylingEngine().recommend(garments: LegacyStylingInputAdapter.garments(from: input),
            preferences: explicit, request: LegacyStylingInputAdapter.request(from: input))
        let directScore = try report("explicit", direct)
        #expect(directScore == 94)
    }

    @Test func pinnedShirtRespectsAppStyleTrackThreshold() async throws {
        var input = fixture()
        input.excluding = []
        for (weight, expected) in [(0.19, 75.0), (0.20, 94.0)] {
            input.styleTrack = StyleTrack(styles: ["极简": weight], colors: [:], fits: [:])
            let result = try await LegacyStylingShadowRunner().run(input: input, profile: Profile())
            let look = try #require(result.candidates.first)
            #expect(look.garmentIDs.contains("shirt"))
            let evaluation = try #require(result.evaluations.first { $0.candidateID == look.id })
            #expect(evaluation.dimensionScores.first { $0.dimension == .personalStyle }?.score == expected)
        }
    }

    @Test func pinnedShirtDoesNotEstablishStylePreference() async throws {
        var input = fixture()
        input.excluding = []
        input.items[0].fitFeedback = nil
        input.intent = .bold
        input.ctx.intent = .bold
        var jeans = input.items[1]
        jeans.id = "jeans"
        jeans.name = "直筒牛仔裤"
        jeans.style = ["复古"]
        input.items.append(jeans)
        let runner = LegacyStylingShadowRunner()
        let pinned = try await runner.run(input: input, profile: Profile())
        #expect(pinned.candidates.count == 2)
        #expect(pinned.candidates.allSatisfy { $0.garmentIDs.contains("shirt") && $0.expression == .distinctive })
        #expect(Set(pinned.candidates.map(\.styleDirection)).count == 2)
        input.lockedItemId = nil
        let control = try await runner.run(input: input, profile: Profile())
        for (look, evaluation) in zip(pinned.candidates, pinned.evaluations) {
            let other = try #require(control.candidates.first { $0.signature == look.signature })
            let baseline = try #require(control.evaluations.first { $0.candidateID == other.id })
            let style = try #require(evaluation.dimensionScores.first { $0.dimension == .personalStyle })
            #expect(style == baseline.dimensionScores.first { $0.dimension == .personalStyle })
        }
    }

    @Test func sharedShoesAllowDifferentOutfits() async throws {
        var input = fixture()
        input.excluding = []
        var alternate = input.items[1]
        alternate.id = "khaki"
        alternate.name = "卡其阔腿裤"
        alternate.color = "#C3B091"
        alternate.colorName = "卡其"
        input.items.append(alternate)

        let runner = LegacyStylingShadowRunner()
        let normal = try await runner.run(input: input, profile: Profile())
        let combinations = Set(normal.candidates.map { $0.garmentIDs.sorted() })
        #expect(combinations == [["shirt", "shoes", "trousers"], ["khaki", "shirt", "shoes"]])

        input.excluding = fixture().excluding
        let filtered = try await runner.run(input: input, profile: Profile())
        #expect(filtered.candidates.map { $0.garmentIDs.sorted() } == [["khaki", "shirt", "shoes"]])
    }

    @Test func lockedItemAndRejectedOutfitFlowFromLegacyInput() async throws {
        let input = fixture()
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
}
