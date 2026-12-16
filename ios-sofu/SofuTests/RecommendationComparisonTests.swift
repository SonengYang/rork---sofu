import Testing
@testable import Sofu

@MainActor
struct RecommendationComparisonTests {
    // 同一双鞋可搭多套。只按完整、忽略顺序的单品组合计重。
    private struct Report {
        let engine: String
        let combinations: [[String]]
        let violations: [String]
        let duplicateCount: Int

        init(engine: String, looks: [[String]], input: FiveInput) {
            self.engine = engine
            let sorted = looks.map { $0.sorted() }
            combinations = sorted
            duplicateCount = sorted.count - Set(sorted).count

            let available = Set(input.items.filter(\.inRecPool).map(\.id))
            var errors = [String]()
            if looks.isEmpty { errors.append("未返回候选") }
            for (index, ids) in sorted.enumerated() {
                let unique = Set(ids)
                if ids.isEmpty || ids.count != unique.count || !unique.isSubset(of: available) {
                    errors.append("第\(index + 1)套为空、重复使用单品或含不可用单品")
                }
                if let lock = input.lockedItemId, !unique.contains(lock) {
                    errors.append("第\(index + 1)套缺少锁定单品 \(lock)")
                }
            }
            violations = errors
        }
    }

    #if DEBUG
    @Test func previewUsesDailyWeatherEvidence() {
        let ctx = SixContext(occasion: .commute, intent: nil, height: nil, bust: nil, waist: nil, hips: nil, coldest: 19)
        var city = City(name: "上海", district: "徐汇", low: 19, high: 25, sky: "晴", wind: 2)
        city.humidity = 79
        let cases: [(String, Bool?)] = [
            (WeatherService.sky(95), true), (WeatherService.sky(61), true),
            (WeatherService.sky(0), false), ("雷电", nil), ("", nil)
        ]
        for (sky, rain) in cases {
            city.sky = sky
            city.nowSky = rain == true ? "晴" : "小雨"
            let base = FiveInput(items: [], occasion: .commute, intent: nil, city: city, ctx: ctx,
                                 anchors: [], dateKey: "2026-05-18")
            let input = StylingPreviewResults.sceneInput(base, mode: "步行")
            let weather = LegacyStylingInputAdapter.request(from: input).lifestyle.weather
            #expect(weather.isRaining == rain)
            #expect(weather.humidityPercent == 79)
        }
    }

    @Test func previewForwardsTravelToBothEnginesWithoutMutatingHistory() {
        let heels = Seed.item("heels", "黑色高跟鞋", .shoes, "#222222", "黑色", .neutral, f: 3, temp: 15...28)
        let city = City(name: "上海", district: "徐汇", low: 19, high: 25, sky: "晴", wind: 2)
        let ctx = SixContext(occasion: .commute, intent: nil, height: nil, bust: nil, waist: nil, hips: nil, coldest: 19)
        let base = FiveInput(items: [heels], occasion: .commute, intent: nil, city: city, ctx: ctx,
                             anchors: [], dateKey: "2026-05-18", wornPenalty: ["heels": 2])
        let cycling = StylingPreviewResults.sceneInput(base, mode: "骑行")
        #expect(cycling.wornPenalty["heels"] == 7)
        #expect(LegacyStylingInputAdapter.request(from: cycling).lifestyle.commuteMode == .cycling)
        #expect(base.wornPenalty["heels"] == 2)
        let unknown = StylingPreviewResults.sceneInput(base, mode: "未选择")
        #expect(unknown.wornPenalty == base.wornPenalty)
        #expect(LegacyStylingInputAdapter.request(from: unknown).lifestyle.commuteMode == .unknown)
    }
    #endif

    private func commuteFixture(lockShirt: Bool) -> (FiveInput, Profile) {
        let items = [
            Seed.item("white", "挺括白衬衫", .top, "#FFFFFF", "白色", .neutral, f: 3, temp: 15...28),
            Seed.item("blue", "浅蓝衬衫", .top, "#B0C4DE", "浅蓝", .cool, f: 3, temp: 15...28),
            Seed.item("khaki", "卡其高腰阔腿裤", .bottom, "#C3B091", "卡其", .warm, f: 3, temp: 15...28),
            Seed.item("black", "黑色直筒西裤", .bottom, "#202020", "黑色", .neutral, f: 3, temp: 15...28),
            Seed.item("heels", "黑色尖头低跟鞋", .shoes, "#222222", "黑色", .neutral, f: 3, temp: 15...28),
            Seed.item("bag", "棕色小挎包", .bag, "#805030", "棕色", .warm, f: 3, temp: 10...35)
        ]
        var profile = Profile()
        profile.height = 162
        let city = City(name: "上海", district: "徐汇", low: 21, high: 25, sky: "晴", wind: 2,
                        feelsLow: 21, feelsHigh: 25)
        let context = SixContext(occasion: .commute, intent: nil, height: profile.height,
                                 bust: profile.bust, waist: profile.waist, hips: profile.hips, coldest: city.feelsLow)
        let input = FiveInput(items: items, occasion: .commute, intent: nil, city: city, ctx: context,
                              anchors: AnchorFixtures.all(), dateKey: "2026-05-18",
                              lockedItemId: lockShirt ? "blue" : nil)
        return (input, profile)
    }

    #if DEBUG
    @Test func reopeningPreviewKeepsRequestLooksAndReasonsStable() async throws {
        for locked in [false, true] {
            let (input, profile) = commuteFixture(lockShirt: locked)
            let runner = LegacyStylingShadowRunner()
            let first = try await runner.run(input: StylingPreviewResults.sceneInput(input, mode: "步行"), profile: profile)
            let second = try await runner.run(input: StylingPreviewResults.sceneInput(input, mode: "步行"), profile: profile)
            let before = StylingPreviewResults.shadow(first).looks
            let after = StylingPreviewResults.shadow(second).looks
            try #require(!before.isEmpty)
            #expect(first.requestID == second.requestID)
            #expect(before.map(\.ids) == after.map(\.ids))
            #expect(before.map(\.reasons) == after.map(\.reasons))
            if locked { #expect(before.allSatisfy { $0.ids.contains("blue") }) }
        }
    }
    #endif

    @Test(arguments: [false, true])
    func commute(lockShirt: Bool) async throws {
        let (input, profile) = commuteFixture(lockShirt: lockShirt)
        try #require(!input.anchors.isEmpty)

        let old = FivePipeline.run(input)
        let shadow = try await LegacyStylingShadowRunner().run(input: input, profile: profile, requestedLookCount: 3)
        #if DEBUG
        let legacyPreview = StylingPreviewResults.legacy(old)
        let shadowPreview = StylingPreviewResults.shadow(shadow)
        #expect(legacyPreview.looks.map { $0.ids.sorted() } == old.looks.prefix(3).map(\.ids))
        #expect(shadowPreview.looks.map(\.ids) == shadow.candidates.prefix(3).map(\.garmentIDs))
        #expect((legacyPreview.looks + shadowPreview.looks).allSatisfy { !$0.reasons.isEmpty })
        #endif
        let reports = [
            Report(engine: "FivePipeline", looks: old.looks.map(\.ids), input: input),
            Report(engine: "Shadow", looks: shadow.candidates.map(\.garmentIDs), input: input)
        ]
        print("通勤 lock=\(input.lockedItemId ?? "无") belowBar=\(old.belowBar) shadowFallback=\(shadow.usedFallback) \(reports)")
        for report in reports {
            #expect(report.violations.isEmpty, "\(report)")
        }
    }
}
