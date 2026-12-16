#if DEBUG
import Testing
@testable import StylingCore

struct SmallClosetTests {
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
    }
}
#endif
