import Foundation
import Testing
@testable import StylingCore

struct StylingIntegrationTests {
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
        let runner = LegacyStylingShadowRunner()
        let fixtures: [(String, Int, Occasion, String?, Bool?)] = [
            ("小衣橱", 2, .casual, nil, nil),
            ("普通衣橱", 8, .commute, "骑行", true),
            ("较大衣橱", 40, .casual, nil, nil)
        ]
        for (label, count, scene, commute, measured) in fixtures {
            var input = fixture()
            input.excluding = []
            input.occasion = scene
            input.ctx.occasion = scene
            input.commuteMode = commute
            if commute != nil {
                input.city = City(forDate: input.dateKey, sky: "小雨", feelsLike: 20, humidity: 86,
                                  wind: 2, isUnknown: false)
            }
            input.items[0].fitFeedback = nil
            let topTemplate = input.items[0], bottomTemplate = input.items[1], shoe = input.items[2]
            var items = [topTemplate, shoe]
            let names = ["炭灰直筒长裤", "米白九分裤", "深蓝及踝长裤", "灰褐阔腿裤"]
            let colors = ["#333333", "#EEE9D9", "#253451", "#735E50"]
            let hues = ["深灰", "米白", "深蓝", "灰褐"]
            for i in 0..<count {
                let j = i % colors.count
                var bottom = bottomTemplate
                bottom.id = "bottom-\(i)"
                bottom.name = names[j] + (i >= names.count ? "（样品 \(i + 1)）" : "")
                bottom.color = colors[j]
                bottom.colorName = hues[j]
                bottom.waistRise = i % 3 == 0 ? "high" : nil
                bottom.legLength = i % 4 == 3 ? "floor" : "full"
                items.append(bottom)
                if i > 0 {
                    var top = topTemplate
                    top.id = "top-\(i)"
                    top.name = ["白色棉衬衫", "浅灰针织上衣", "墨蓝圆领衫", "暖棕长袖衫"][j]
                        + (i >= names.count ? "（样品 \(i + 1)）" : "")
                    top.color = colors[(j + 1) % colors.count]
                    top.colorName = hues[(j + 1) % hues.count]
                    items.append(top)
                }
            }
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
            for results in [original, changed] {
                #expect(results.candidates.allSatisfy { $0.garmentIDs.contains(topTemplate.id) })
                #expect(Set(results.candidates.map(\.signature)).count == results.candidates.count)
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
