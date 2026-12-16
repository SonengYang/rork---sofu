#if DEBUG
import SwiftUI

extension StylingPreviewResults {
    static func legacy(_ run: FiveRun) -> Self {
        let looks = run.looks.prefix(3).map { look in
            Look(ids: look.items.map(\.id), reasons: [FivePipeline.ruleReason(look, belowBar: run.belowBar)])
        }
        let summary = run.log.first { $0.hasPrefix("②") }
        return Self(looks: looks, emptyMessage: summary.map { "锚点未生成搭配。\n" + $0 }
                    ?? "旧引擎未生成搭配。对照页不运行后续兜底。")
    }
}

/// Read the store once before suspension. Neither computation retains a store or a save callback.
@MainActor
struct StylingPreviewSnapshot {
    let input: FiveInput
    let travel: TravelAdvisor.Context
    let formStyle: StylingPreviewResults.FormStyle?
    let profile: Profile
    let personalizationEnabled: Bool
    let noGuidance: Bool
    let isDefault: Bool

    init(store: SofuStore) {
        let key = store.displayKey
        let saved = store.state.plans[key]
        isDefault = saved == nil
        let plan = saved ?? DayPlan(date: key, occasion: SofuStore.autoOccasion(for: key), baseItemIds: [])
        var snapshot = store.fiveInput(plan)
        snapshot.lockedItemId = plan.lockedItemId
        let travel = StylingPreviewResults.trip(snapshot, mode: store.state.commuteMode,
                                               length: store.state.commuteLength, outdoor: store.state.outdoorTime)
        self.travel = travel
        let input = StylingPreviewResults.sceneInput(snapshot, travel: travel)
        // The dropdown persists across dates. Describe the current form only,
        // never a previous plan or an intent inferred from occasion text.
        self.input = input
        if saved != nil, plan.date == key, !plan.worn, store.canDress, !store.needsColdStart,
           let selection = store.state.tomorrowStyle {
            let pool = DressChain.pool(input.anchors, isMale: input.isMale)
            formStyle = .init(selection, choices: pool.map { (id: $0.id, tags: $0.styleTags) })
        } else {
            formStyle = nil
        }
        profile = store.state.profile
        personalizationEnabled = store.state.personalization
        noGuidance = store.state.noGuidance
    }

    func legacy() async -> StylingPreviewResults {
        let input = self.input
        let run = await Task.detached(priority: .userInitiated) { FivePipeline.run(input) }.value
        return StylingPreviewResults.legacy(run).withTripAdvice(travel, items: input.items)
    }

    func shadow() async throws -> StylingPreviewResults {
        let result = try await LegacyStylingShadowRunner().run(
            input: input, profile: profile, personalizationEnabled: personalizationEnabled, noGuidance: noGuidance
        )
        return StylingPreviewResults.shadow(result, formStyle: formStyle, noGuidance: noGuidance)
            .withTripAdvice(travel, items: input.items)
    }
}

struct StylingPreviewView: View {
    @Environment(SofuStore.self) private var store
    @State private var context = ""
    @State private var shoeIDs: Set<String> = []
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
                        Text(look.title(number: index + 1, shoeIDs: shoeIDs)).font(.caption.bold()).foregroundStyle(Palette.green)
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
        let snapshot = StylingPreviewSnapshot(store: store)
        let input = snapshot.input
        let travel = snapshot.travel
        shoeIDs = Set(input.items.filter { $0.slot == .shoes }.map(\.id))
        names = Dictionary(input.items.map { ($0.id, $0.name.isEmpty ? "未命名单品" : $0.name) },
                           uniquingKeysWith: { first, _ in first })
        context = "\(input.dateKey) · \(input.occasion.rawValue) · 衣橱 \(input.items.count) 件"
        if snapshot.isDefault { context += "（默认场景）" }
        if let formStyle = snapshot.formStyle { context += "\n当前表单风格 · " + formStyle.label }
        if let mode = input.commuteMode { context += "\n出行 · " + mode }
        if let length = travel.length { context += "\n已保存路程 · " + length }
        if let outdoor = travel.outdoor { context += "\n已保存户外时间 · " + outdoor }
        if let id = input.lockedItemId { context += "\n锁定 · " + (names[id] ?? "单品已不在衣橱") }
        guard !input.items.isEmpty else {
            let empty = StylingPreviewResults(looks: [], emptyMessage: "衣橱为空，请先添加单品。")
            legacy = empty
            shadow = empty
            return
        }
        let old = await snapshot.legacy()
        guard !Task.isCancelled else { return }
        legacy = old
        do {
            let new = try await snapshot.shadow()
            guard !Task.isCancelled else { return }
            shadow = new
        } catch {
            guard !Task.isCancelled else { return }
            shadow = StylingPreviewResults(looks: [], emptyMessage: "新引擎计算失败，可返回后重新打开。")
        }
    }
}
#endif
