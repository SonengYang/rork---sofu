#if DEBUG
import Testing
@testable import StylingCore

struct SmallClosetTests {
    @Test func separatesLockExplainsMissingCounterpartEvenWithAnAvailableDress() async throws {
        for slot in [Slot.top, .bottom] {
            var input = fixture()
            var separate = input.items[0]
            separate.tags = []
            separate.id = "pin"
            separate.slot = slot
            separate.name = slot == .top ? "短袖衬衫" : "直筒裤"
            input.items.append(separate)
            input.lockedItemId = separate.id
            input.excluding = [["flats", "knit"]]
            let planner = LegacyStylingShadowRunner.outfitPlanner
            func display(_ source: FiveInput) async throws -> StylingPreviewResults {
                let result = try await planner.run(input: source, profile: Profile())
                return StylingPreviewResults.shadow(result)
            }
            let blocked = try await display(input)
            #expect(blocked.looks.isEmpty)
            #expect(blocked.emptyMessage.contains(slot == .top ? "缺少可用下装" : "缺少可用上装"))
            #expect(blocked.emptyMessage.contains("解除本次锁定"))
            #expect(!blocked.emptyMessage.contains("已跳过"))
            var unlocked = input
            unlocked.lockedItemId = nil
            let alternative = try await display(unlocked)
            #expect(alternative.looks.map(\.ids) == [["flats", "linen"]])
            var other = separate
            other.slot = slot == .top ? .bottom : .top
            other.id = "other"
            other.name = slot == .top ? "直筒裤" : "短袖衬衫"
            input.items.append(other)
            let completed = try await display(input)
            #expect(completed.looks.map(\.ids) == [["flats", "other", "pin"]])
            input.excluding.insert(["flats", "other", "pin"])
            let exhausted = try await display(input)
            #expect(exhausted.looks.isEmpty && exhausted.emptyMessage.contains("已跳过"))
        }
    }

    @Test func lockedShoeRecoversAfterEmptySkip() async throws {
        var input = fixture()
        input.lockedItemId = "flats"
        input.items.remove(at: 1)
        input.items[0].fabric = "亚麻"
        func cards(_ snapshot: FiveInput) async throws -> [StylingPreviewResults.Look] {
            let result = try await LegacyStylingShadowRunner.outfitPlanner.run(input: snapshot, profile: Profile())
            return StylingPreviewResults.shadow(result).markingVariants(of: snapshot).looks
        }
        let first = try #require(try await cards(input).first)
        input.excluding = [first.ids.sorted()]
        let empty = try await cards(input)
        #expect(empty.isEmpty)

        var twin = input.items[0]
        twin.id = "twin"
        input.items.append(twin)
        let fallback = try #require(try await cards(input).first)
        #expect(Set(fallback.ids) == ["twin", "flats"])
        #expect(fallback.title(number: 1, shoeIDs: ["flats"]) == "第 1 套 · 主件已换，造型差异未确认")

        var knit = twin
        knit.id = "knit"
        knit.name = "针织连衣裙"
        knit.fabric = "针织"
        input.items.append(knit)
        let fresh = try await cards(input)
        #expect(fresh.map { Set($0.ids) } == [Set(["knit", "flats"])])
        #expect(fresh.first?.title(number: 1, shoeIDs: ["flats"]) == "第 1 套")
    }

    @Test func plannerLabelsBagOnlySwapUntilExplicitRestore() async throws {
        var input = fixture()
        input.lockedItemId = "linen"
        var bag = input.items[2]
        bag.id = "bag"
        bag.name = "手提包"
        bag.slot = .bag
        input.items.append(bag)
        func display(_ snapshot: FiveInput) async throws -> StylingPreviewResults {
            let result = try await LegacyStylingShadowRunner.outfitPlanner.run(input: snapshot, profile: Profile())
            let trip = StylingPreviewResults.trip(snapshot, mode: nil, length: nil, outdoor: nil)
            let cards = StylingPreviewResults.shadow(result, trip: (trip, snapshot.items))
                .withTripAdvice(trip, items: snapshot.items)
                .markingVariants(of: snapshot)
            #expect(cards.looks.map(\.ids) == result.candidates.map(\.garmentIDs))
            #expect(cards.looks.compactMap(\.score) == result.evaluations.map(\.weightedScore))
            return cards
        }
        let first = try #require(try await display(input).looks.first)
        let shoes: Set<String> = ["flats"]
        #expect(first.title(number: 1, shoeIDs: shoes) == "第 1 套")
        input.excluding = [first.ids.sorted()]
        let variant = try #require(try await display(input).looks.first)
        #expect(Set(variant.ids).symmetricDifference(first.ids) == ["bag"])
        #expect(variant.ids.contains("linen") && variant.ids.contains("flats"))
        #expect(!variant.reasons.isEmpty)
        #expect(variant.title(number: 1, shoeIDs: shoes).contains("主体未变"))
        #expect(variant.title(number: 1, shoeIDs: shoes).contains("鞋包或配饰"))
        input.excluding.insert(variant.ids.sorted())
        let exhausted = try await display(input)
        #expect(exhausted.looks.isEmpty && exhausted.emptyMessage.contains("已跳过"))
        input.excluding = []
        let restored = try #require(try await display(input).looks.first)
        #expect(restored.ids == first.ids && restored.title(number: 1, shoeIDs: shoes) == "第 1 套")
        input.excluding = [["linen", "deleted"]]
        let unknown = try #require(try await display(input).looks.first)
        #expect(!unknown.title(number: 1, shoeIDs: shoes).contains("主体未变"))
    }

    @Test func rejectedDressKeepsPinnedShoesUntilTheyBecomeUnavailable() async throws {
        var input = fixture()
        input.lockedItemId = "flats"
        input.excluding = [["flats", "linen"]]
        input.items.append(Item(id: "bag", name: "手提包", slot: .bag, color: "#223344",
                                colorName: "藏蓝", tone: .cool, isAccent: false, style: [], tags: [],
                                formality: 3, minTemp: 15, maxTemp: 28, owned: true, img: "bag"))

        // A bag-only change is a fallback, not a second new dress.
        let next = try await check(input)
        #expect(next.candidates.count == 2)
        #expect(next.candidates.first?.garmentIDs.contains("knit") == true)
        #expect(next.candidates.last?.signature == "bag|flats|linen")
        #expect(next.candidates.allSatisfy { $0.garmentIDs.contains("flats") })

        // Exhaust every exact combination with the pin. Never omit the shoes to evade a skip.
        input.excluding.formUnion([["bag", "flats", "linen"], ["flats", "knit"], ["bag", "flats", "knit"]])
        let exhausted = try await check(input)
        #expect(exhausted.candidates.isEmpty)
        #expect(StylingPreviewResults.shadow(exhausted).emptyMessage.contains("已跳过"))

        let shoe = try #require(input.items.firstIndex { $0.id == "flats" })
        input.items[shoe].laundry = true
        let unavailable = try await check(input)
        #expect(unavailable.candidates.isEmpty)
        #expect(StylingPreviewResults.shadow(unavailable).emptyMessage.contains("洗护"))

        // With the pin explicitly removed, the existing partial-look path is valid again.
        input.lockedItemId = nil
        let partial = try await check(input)
        let looks = StylingPreviewResults.shadow(partial).looks
        #expect(looks.count == 2)
        #expect(looks.allSatisfy { $0.title(number: 1, shoeIDs: ["flats", "stored"]).contains("未含鞋") })
    }

    @Test func changingShoesOrBagDoesNotCountAsChangingTheDress() async throws {
        var input = fixture()
        var second = try #require(input.items.first { $0.id == "flats" })
        second.id = "sandals"
        input.items.append(second)
        var bag = second
        bag.id = "bag"
        bag.slot = .bag
        input.items.append(bag)
        let baseline = try await check(input)
        let original = try #require(baseline.candidates.first)
        let dress = try #require(original.garmentIDs.first { ["linen", "knit"].contains($0) })
        let other = dress == "linen" ? "knit" : "linen"
        input.excluding = [[dress, "missing"]]
        let uncertain = try await check(input)
        #expect(uncertain.candidates == baseline.candidates)
        input.excluding = [original.garmentIDs.sorted()]
        let next = try await check(input)
        #expect(next.candidates.first?.garmentIDs.contains(other) == true)
        #expect(next.candidates.count == 2)
        #expect(!next.candidates.contains { $0.signature == original.signature })

        var unavailable = input
        let index = try #require(unavailable.items.firstIndex { $0.id == other })
        unavailable.items[index].laundry = true
        let fallback = try await check(unavailable)
        #expect(fallback.candidates.count == 1)
        #expect(fallback.candidates.first?.garmentIDs.contains(dress) == true)
        #expect(fallback.candidates.first?.signature != original.signature)

        input.lockedItemId = dress
        let limited = try await check(input)
        #expect(limited.candidates.count == 1)
        #expect(limited.candidates.first?.garmentIDs.contains(dress) == true)
        #expect(limited.candidates.first?.signature != original.signature)

        input.lockedItemId = nil
        input.excluding = []
        input.dateKey = "2026-05-19"
        let tomorrow = try await check(input)
        #expect(tomorrow.candidates.first?.signature == original.signature)
    }

    private func fixture() -> FiveInput {
        func item(_ id: String, _ name: String, _ slot: Slot, dress: Bool = false) -> Item {
            Item(id: id, name: name, slot: slot, color: "#223344", colorName: "藏蓝",
                 tone: .cool, isAccent: false, style: [], tags: dress ? ["onepiece"] : [],
                 formality: 3, minTemp: 15, maxTemp: 28, owned: true, img: id)
        }
        var dirty = item("dirty", "衬衫裙", .top, dress: true)
        dirty.inHamper = true
        var stored = item("stored", "短靴", .shoes)
        stored.stowed = true
        return FiveInput(items: [item("linen", "亚麻连衣裙", .top, dress: true),
                                 item("knit", "针织连衣裙", .top, dress: true),
                                 item("flats", "平底鞋", .shoes), dirty, stored],
                         occasion: .commute, intent: nil, city: .unknown,
                         ctx: SixContext(occasion: .commute, intent: nil, height: nil, bust: nil,
                                         waist: nil, hips: nil, coldest: nil),
                         anchors: [], dateKey: "2026-05-18")
    }

    private func check(_ input: FiveInput) async throws -> StylingEngineResult {
        let result = try await LegacyStylingShadowRunner().run(input: input, profile: Profile())
        let preview = StylingPreviewResults.shadow(result)
        #expect(result.candidates.map(\.id) == result.evaluations.map(\.candidateID))
        #expect(result.evaluations.allSatisfy { $0.isEligible && $0.weightedScore.isFinite })
        #expect(preview.looks.map(\.ids) == result.candidates.map(\.garmentIDs))
        #expect(preview.looks.allSatisfy { !$0.reasons.isEmpty })
        return result
    }

    @Test func optionalPiecesCannotRaiseSimplicityByCountAlone() async throws {
        var input = fixture()
        input.items.removeAll { !["linen", "flats"].contains($0.id) }
        let plain = try await check(input)
        let baseline = try #require(plain.evaluations.first)
        for slot in [Slot.bag, .acc, .outer] {
            var extra = input.items[1]
            extra.id = "extra"
            extra.name = slot == .bag ? "手提包" : (slot == .outer ? "外套" : "手表")
            extra.slot = slot
            var variant = input
            variant.items.append(extra)
            variant.lockedItemId = extra.id
            let result = try await check(variant)
            #expect(result.candidates.map(\.signature) == ["extra|flats|linen"])
            let evaluated = try #require(result.evaluations.first)
            for dimension in [StylingScoreDimension.simplicity, .wardrobeDiscovery, .proportion] {
                let before = try #require(baseline.dimensionScores.first { $0.dimension == dimension })
                let after = try #require(evaluated.dimensionScores.first { $0.dimension == dimension })
                #expect(after.score == before.score)
            }
        }
    }

    @Test func retroDressKeepsStyleAndWarmthWithLockedTote() async throws {
        var input = fixture()
        input.items.removeAll { !["linen", "flats"].contains($0.id) }
        input.items[0].kind = "dress"
        input.items[0].style = ["复古"]
        input.items[1].kind = "flats"
        input.items[1].minTemp = 5
        input.city = City(forDate: input.dateKey, sky: "晴", feelsLike: 6, humidity: nil, wind: 2, isUnknown: false)
        input.ctx.coldest = 6
        var bag = input.items[1]
        bag.id = "bag"
        bag.name = "托特包"
        bag.slot = .bag
        bag.kind = "tote"
        var coat = bag
        coat.id = "coat"
        coat.name = "羊毛大衣"
        coat.kind = "coat"
        coat.slot = .outer
        coat.fabric = "羊毛"
        coat.warmth = 4
        coat.minTemp = 0
        coat.maxTemp = 12
        let garments = LegacyItemAdapter.project(input.items + [bag, coat])
        #expect(garments.map(\.role) == [.onePiece, .shoes, .bag, .outerwear])
        #expect(garments.last?.fabric == "羊毛")
        #expect(garments.last?.warmthLevel == 4)
        let expected = [["flats|linen"], ["bag|flats|linen"],
                        ["bag|coat|flats|linen", "bag|flats|linen"]]
        for (step, signatures) in expected.enumerated() {
            if step == 1 {
                input.items.append(bag)
                input.lockedItemId = bag.id
            }
            if step == 2 { input.items.append(coat) }
            let result = try await check(input)
            #expect(result.candidates.map(\.signature) == signatures)
            for (look, score) in zip(result.candidates, result.evaluations) {
                #expect(score.dimensionScores.first { $0.dimension == .lifestyleFit }?.score == 79)
                #expect(look.styleDirection == "复古")
                #expect(score.dimensionScores.first { $0.dimension == .simplicity }?.score == 87)
                #expect(score.findings.contains { $0.code == "below_comfort_temperature" && $0.affectedGarmentIDs == ["linen"] })
            }
        }
    }

    @Test func dressesShareShoesAndSkipOnlyTheExactLook() async throws {
        var input = fixture()
        let first = try await check(input)
        #expect(first.candidates.count == 2)
        #expect(Set(first.candidates.map(\.signature)) == ["flats|knit", "flats|linen"])
        let repeated = try await check(input)
        #expect(repeated == first)
        input.excluding = [["linen", "flats"]]
        let next = try await check(input)
        #expect(next.candidates.map(\.signature) == ["flats|knit"])
        input.excluding.insert(["knit", "flats"])
        let empty = try await check(input)
        #expect(empty.candidates.isEmpty)
        #expect(StylingPreviewResults.shadow(empty).emptyMessage.contains("已跳过"))
    }

    @Test func legacyDressAndFiledJumpsuitRemainStandaloneFoundations() async throws {
        var input = fixture()
        // The older dress has only the top slot and onepiece tag. The jumpsuit
        // uses the persisted fields written by Item.setKind(.jumpsuit).
        input.items[0].kind = nil
        input.items[1].id = "jumpsuit"
        input.items[1].name = "连体裤"
        input.items[1].kind = "jumpsuit"
        for id in ["linen", "jumpsuit"] {
            input.lockedItemId = id
            let result = try await check(input)
            #expect(result.candidates.map(\.signature) == ["flats|" + id])
        }
    }

    @Test func staleDressTagCannotTurnExtrasIntoAnOutfit() async throws {
        var input = fixture()
        var bag = input.items[0]
        bag.slot = .bag
        bag.id = "bag"
        bag.name = "手提包"
        var flats = input.items[2]
        flats.tags = ["onepiece"]
        input.items = [bag, flats]
        input.lockedItemId = "flats"
        let extras = try await check(input)
        #expect(extras.candidates.isEmpty)
        #expect(StylingPreviewResults.shadow(extras).emptyMessage.contains("上装和下装"))

        input.items[1].laundry = true
        let unavailable = try await check(input)
        #expect(unavailable.candidates.isEmpty)
        #expect(StylingPreviewResults.shadow(unavailable).emptyMessage.contains("洗护"))

        input.lockedItemId = "bag"
        var top = fixture().items[1]
        top.tags = []
        top.name = "针织上衣"
        input.items.append(top)
        let missingBottom = try await check(input)
        #expect(missingBottom.candidates.isEmpty)
        var bottom = top
        bottom.id = "pants"
        bottom.slot = .bottom
        bottom.name = "长裤"
        input.items.append(bottom)
        let partial = try await check(input)
        #expect(partial.candidates.map(\.signature) == ["bag|knit|pants"])
        let look = try #require(StylingPreviewResults.shadow(partial).looks.first)
        #expect(look.title(number: 1, shoeIDs: ["flats"]).contains("未含鞋"))
    }

    @Test func previewLabelsOnlyLooksWithoutFootwearAsPartial() async throws {
        var input = fixture()
        let shoes = Set(input.items.filter { $0.slot == .shoes }.map(\.id))
        let full = try await check(input)
        let first = try #require(StylingPreviewResults.shadow(full).looks.first)
        #expect(first.title(number: 1, shoeIDs: shoes) == "第 1 套")
        input.items[2].laundry = true
        let partial = try await check(input)
        #expect(Set(partial.candidates.map(\.signature)) == ["linen", "knit"])
        for look in StylingPreviewResults.shadow(partial).looks {
            #expect(look.title(number: 1, shoeIDs: shoes).contains("未含鞋"))
        }
    }

    @Test func addingOrRestoringTheOnlyShoeCompletesPlannerLooks() async throws {
        var input = fixture()
        let flats = input.items.remove(at: 2)
        input.lockedItemId = "linen"
        func displayed() async throws -> [[String]] {
            let result = try await LegacyStylingShadowRunner.outfitPlanner.run(input: input, profile: Profile())
            return StylingPreviewResults.shadow(result).looks.map(\.ids)
        }
        let partial = try await displayed()
        #expect(partial == [["linen"]])
        input.items.append(flats)
        let complete = try await displayed()
        #expect(complete.count == 1 && Set(complete[0]) == ["linen", "flats"])
        input.items[input.items.count - 1].laundry = true
        #expect(try await displayed() == partial)
        input.items[input.items.count - 1] = flats
        #expect(try await displayed() == complete)
    }

    @Test func rainOnlySoftensLightSeparatesInMixedCloset() async throws {
        var input = fixture()
        input.items[1].tags = []
        input.items[1].name = "针织上衣"
        var pants = input.items[1]
        pants.id = "pants"
        pants.slot = .bottom
        pants.name = "白裤"
        pants.colorName = "白色"
        pants.color = "#FFFFFF"
        input.items.append(pants)
        func scores(_ result: StylingEngineResult) throws -> [String: Double] {
            var values = [String: Double]()
            for (candidate, evaluation) in zip(result.candidates, result.evaluations) {
                let fit = try #require(evaluation.dimensionScores.first { $0.dimension == .lifestyleFit })
                values[candidate.signature] = fit.score
            }
            return values
        }
        let unknown = try await check(input)
        input.city = City(sky: "小雨", feelsLike: 22, humidity: nil, wind: 1, isUnknown: false)
        let rain = try await check(input)
        let before = try scores(unknown)
        let after = try scores(rain)
        #expect(before == ["flats|linen": 88, "flats|knit|pants": 88])
        #expect(after == ["flats|linen": 88, "flats|knit|pants": 83])

        // A recent dress can leave the rain-disfavored separates in first place.
        var recent = input
        recent.recentOutfits = [["flats", "linen"]]
        let ranked = try await check(recent)
        #expect(ranked.candidates.map(\.signature) == ["flats|knit|pants", "flats|linen"])
        let preview = StylingPreviewResults.shadow(ranked)
        let lead = try #require(preview.looks.first)
        let alternative = try #require(preview.looks.last)
        #expect(lead.reasons.contains { $0.contains("泥水") })
        #expect(!lead.reasons.contains { $0.contains("适合当前生活情境") })
        #expect(!alternative.reasons.contains { $0.contains("泥水") })
        #expect(alternative.reasons == StylingPreviewResults.shadow(rain).looks.first?.reasons)

        input.excluding = [["flats", "linen"]]
        let skipped = try await check(input)
        #expect(skipped.candidates.map(\.signature) == ["flats|knit|pants"])
        let names = Dictionary(uniqueKeysWithValues: input.items.map { ($0.id, $0.name) })
        for (scene, result) in [("天气未知", unknown), ("小雨", rain), ("小雨，跳过亚麻裙整套", skipped)] {
            let fit = try scores(result)
            let preview = StylingPreviewResults.shadow(result)
            for (index, look) in preview.looks.enumerated() {
                let items = try look.ids.map { try #require(names[$0]) }.joined(separator: "＋")
                let score = try #require(fit[result.candidates[index].signature])
                print("| \(scene) | \(index + 1) | \(items) | \(score) | \(look.reasons.joined(separator: " ")) |")
            }
        }
    }
}
#endif
