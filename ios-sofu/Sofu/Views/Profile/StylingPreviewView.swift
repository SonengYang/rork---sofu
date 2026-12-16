#if DEBUG
import SwiftUI

extension StylingPreviewResults {
    // Start from fiveInput's wear penalties, before V10 adds travel adjustments.
    // Both engines see the same mode and weather. Time ranges are not exact minutes.
    static func sceneInput(_ base: FiveInput, mode: String?) -> FiveInput {
        var input = base
        input.commuteMode = mode.flatMap { TravelAdvisor.modes.contains($0) ? $0 : nil }
        let travel = TravelAdvisor.Context(mode: input.commuteMode, length: nil, outdoor: nil,
                                           humidity: input.city.humidity, sky: input.city.sky,
                                           warmest: input.city.warmest)
        for (id, penalty) in TravelAdvisor.penalties(input.items.filter(\.inRecPool), travel) {
            input.wornPenalty[id, default: 0] += penalty
        }
        return input
    }

    static func legacy(_ run: FiveRun) -> Self {
        let looks = run.looks.prefix(3).map { look in
            Look(ids: look.items.map(\.id), reasons: [FivePipeline.ruleReason(look, belowBar: run.belowBar)])
        }
        let summary = run.log.first { $0.hasPrefix("②") }
        return Self(looks: looks, emptyMessage: summary.map { "锚点未生成搭配。\n" + $0 }
                    ?? "旧引擎未生成搭配。对照页不运行后续兜底。")
    }
}

struct StylingPreviewView: View {
    @Environment(SofuStore.self) private var store
    @State private var context = ""
    @State private var names: [String: String] = [:]
    @State private var legacy: StylingPreviewResults?
    @State private var shadow: StylingPreviewResults?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                Text(context).font(.headline)
                Text("同一份衣橱快照 · 仅在本机计算\n只比较规则引擎，不调用 AI，不保存或替换每日推荐。")
                    .font(.subheadline).foregroundStyle(Palette.secondary)
                section("旧推荐 · 五步流程", legacy)
                section("新推荐 · 影子引擎", shadow)
            }
            .padding()
            .readableColumn()
        }
        .background(Palette.canvas)
        .navigationTitle("推荐对照")
        .navigationBarTitleDisplayMode(.inline)
        .task { await compare() }
    }

    private func section(_ title: String, _ result: StylingPreviewResults?) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(title).font(.headline).foregroundStyle(Palette.green)
            if let result {
                if result.looks.isEmpty {
                    Text(result.emptyMessage).font(.subheadline)
                }
                ForEach(result.looks.indices, id: \.self) { index in
                    let look = result.looks[index]
                    VStack(alignment: .leading, spacing: 8) {
                        Text("第 \(index + 1) 套").font(.caption.bold()).foregroundStyle(Palette.green)
                        Text(look.ids.map { names[$0] ?? "未找到的单品" }.joined(separator: " · "))
                            .font(.body.weight(.medium))
                        ForEach(look.reasons.indices, id: \.self) { i in
                            Text(look.reasons[i]).font(.subheadline).foregroundStyle(Palette.secondary)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .card()
                }
            } else {
                ProgressView("本机计算中…")
            }
        }
    }

    private func compare() async {
        guard shadow == nil else { return }
        let key = store.displayKey
        let saved = store.plan
        let plan = saved ?? DayPlan(date: key, occasion: SofuStore.autoOccasion(for: key), baseItemIds: [])
        var snapshot = store.fiveInput(plan)
        snapshot.lockedItemId = plan.lockedItemId
        let input = StylingPreviewResults.sceneInput(snapshot, mode: store.state.commuteMode)
        let profile = store.state.profile
        let personalizationEnabled = store.state.personalization
        names = Dictionary(input.items.map { ($0.id, $0.name.isEmpty ? "未命名单品" : $0.name) },
                           uniquingKeysWith: { first, _ in first })
        context = "\(input.dateKey) · \(input.occasion.rawValue) · 衣橱 \(input.items.count) 件"
        if saved == nil { context += "（默认场景）" }
        if let mode = input.commuteMode { context += "\n出行 · " + mode }
        if let id = input.lockedItemId { context += "\n锁定 · " + (names[id] ?? "单品已不在衣橱") }
        guard !input.items.isEmpty else {
            let empty = StylingPreviewResults(looks: [], emptyMessage: "衣橱为空，请先添加单品。")
            legacy = empty
            shadow = empty
            return
        }
        let run = await Task.detached(priority: .userInitiated) { FivePipeline.run(input) }.value
        guard !Task.isCancelled else { return }
        legacy = .legacy(run)
        do {
            let result = try await LegacyStylingShadowRunner().run(
                input: input, profile: profile, personalizationEnabled: personalizationEnabled
            )
            guard !Task.isCancelled else { return }
            shadow = .shadow(result)
        } catch {
            guard !Task.isCancelled else { return }
            shadow = StylingPreviewResults(looks: [], emptyMessage: "新引擎计算失败，可返回后重新打开。")
        }
    }
}
#endif
