#if DEBUG
import SwiftUI
import UIKit

/// Transient controls for one Debug visit. Never saved as a daily plan or feedback.
struct StylingPreviewSession: Hashable {
    var occasion: Occasion?
    var intent: DayIntent?
    var lockID: String?
    var useSavedLock = true
    private(set) var skipped: Set<[String]> = []

    init(occasion: Occasion? = nil, intent: DayIntent? = nil, lockID: String? = nil,
         useSavedLock: Bool = true) {
        self.occasion = occasion
        self.intent = intent
        self.lockID = lockID
        self.useSavedLock = useSavedLock
    }

    mutating func skip(_ ids: [String]) {
        guard !ids.isEmpty else { return }
        skipped.insert(ids.sorted())
    }

    func apply(to plan: DayPlan) -> DayPlan {
        var copy = plan
        if let occasion {
            copy.occasion = occasion
            copy.occasionText = nil
        }
        if let intent { copy.intent = intent }
        if !useSavedLock { copy.lockedItemId = lockID }
        return copy
    }
}

extension StylingPreviewResults {
    static func legacy(_ run: FiveRun, session: StylingPreviewSession = .init(),
                       lockID: String? = nil) -> Self {
        let looks = run.looks.filter { look in
            !session.skipped.contains(look.ids) && (lockID.map { look.ids.contains($0) } ?? true)
        }.prefix(3).map { look in
            Look(ids: look.items.map(\.id),
                 reasons: [FivePipeline.ruleReason(look, belowBar: run.belowBar)],
                 score: look.result.total)
        }
        if looks.isEmpty, !session.skipped.isEmpty {
            return Self(looks: [], emptyMessage: "旧引擎没有找到另一套符合当前条件的搭配。")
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
    let session: StylingPreviewSession

    init(store: SofuStore, session: StylingPreviewSession = .init()) {
        self.session = session
        let key = store.displayKey
        let saved = StylingPreviewResults.matchingPlan(in: store.state.plans, for: key, date: \.date)
        isDefault = saved == nil && session.occasion == nil
        let base = saved ?? DayPlan(date: key, occasion: SofuStore.autoOccasion(for: key), baseItemIds: [])
        let plan = session.apply(to: base)
        var snapshot = StylingPreviewResults.datedInput(store.fiveInput(plan))
        snapshot.lockedItemId = plan.lockedItemId
        snapshot.excluding.formUnion(session.skipped)
        let travel = StylingPreviewResults.trip(snapshot, mode: store.state.commuteMode,
                                               length: store.state.commuteLength, outdoor: store.state.outdoorTime)
        self.travel = travel
        var input = StylingPreviewResults.sceneInput(snapshot, travel: travel)
        // Changing the scene must not retain the saved next-day style restriction.
        if session.occasion != nil { input.styleGroup = nil }
        // The dropdown persists across dates. Describe the current form only,
        // never a previous plan or an intent inferred from occasion text.
        self.input = input
        if session.occasion == nil, saved != nil, !plan.worn, store.canDress, !store.needsColdStart,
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
        let worker = Task.detached(priority: .userInitiated) {
            FivePipeline.run(input, cancelWithPreview: true)
        }
        let run = await StylingPreviewResults.awaitLegacy(worker)
        guard !Task.isCancelled else { return .init(looks: [], emptyMessage: "") }
        return StylingPreviewResults.legacy(run, session: session, lockID: input.lockedItemId)
            .withTripAdvice(travel, items: input.items)
    }

    func shadow() async throws -> StylingPreviewResults {
        let measured = ProportionCalculator.from(profile)
        let measuredHigherWaistCue: Bool? = measured.legMeasured ? measured.legStatus == "short" : nil
        let result = try await LegacyStylingShadowRunner().run(
            input: input, profile: profile, personalizationEnabled: personalizationEnabled, noGuidance: noGuidance,
            measuredHigherWaistCue: measuredHigherWaistCue
        )
        return StylingPreviewResults.shadow(result, formStyle: formStyle, noGuidance: noGuidance,
                                            trip: (travel, input.items))
            .withTripAdvice(travel, items: input.items)
    }
}

struct StylingPreviewView: View {
    @Environment(SofuStore.self) private var store
    @State private var context = ""
    @State private var session = StylingPreviewSession()
    @State private var displayedSession: StylingPreviewSession?
    @State private var displayedLock: String?
    @State private var availableLocks: [String] = []
    @State private var shoeIDs: Set<String> = []
    private struct ThumbnailInfo {
        let references: [String]
        let tint: String
    }

    @State private var names: [String: String] = [:]
    @State private var thumbnails: [String: ThumbnailInfo] = [:]
    @State private var legacy: StylingPreviewResults?
    @State private var shadow: StylingPreviewResults?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                Text(context).font(.headline)
                Text("同一份衣橱快照 · 仅在本机计算\n只比较规则引擎，不调用 AI，不保存或替换每日推荐。")
                    .font(.subheadline).foregroundStyle(Palette.secondary)
                controls
                section("新版推荐", displayedSession == session ? shadow : nil, editable: true)
                section("旧推荐 · 五步流程", displayedSession == session ? legacy : nil)
            }
            .padding()
            .readableColumn()
        }
        .background(Palette.canvas)
        .navigationTitle("推荐对照")
        .navigationBarTitleDisplayMode(.inline)
        .task(id: session) { await compare() }
    }

    private var controls: some View {
        VStack(alignment: .leading, spacing: 8) {
            Picker("穿搭场景", selection: $session.occasion) {
                Text("沿用当前场景").tag(nil as Occasion?)
                ForEach(Occasion.allCases) { value in
                    Text(value.rawValue).tag(Optional(value))
                }
            }
            Picker("想穿出的感觉", selection: $session.intent) {
                Text("沿用当前需求").tag(nil as DayIntent?)
                ForEach(DayIntent.allCases) { value in
                    Text(value.rawValue).tag(Optional(value))
                }
            }
            Menu {
                Button("不锁单品") { changeLock(nil) }
                Button("沿用原方案锁定") {
                    session.useSavedLock = true
                    session.lockID = nil
                }
                ForEach(availableLocks, id: \.self) { id in
                    Button(names[id] ?? "未命名单品") { changeLock(id) }
                }
            } label: {
                Label(displayedLock.flatMap { names[$0] }.map { "锁定：\($0)" } ?? "锁定单品",
                      systemImage: "lock")
            }
        }
    }

    private func changeLock(_ id: String?) {
        session.useSavedLock = false
        session.lockID = id
    }

    private func section(_ title: String, _ result: StylingPreviewResults?, editable: Bool = false) -> some View {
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
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(alignment: .top, spacing: 8) {
                                ForEach(look.ids.indices, id: \.self) { position in
                                    let id = look.ids[position]
                                    let name = names[id] ?? "未找到的单品"
                                    let photo = thumbnails[id]
                                    VStack(spacing: 4) {
                                        StylingPreviewThumbnail(references: photo?.references ?? [], tint: photo?.tint)
                                            .accessibilityHidden(true)
                                        Text(name).font(.caption).lineLimit(2)
                                    }
                                    .frame(width: 74)
                                    .accessibilityElement(children: .combine)
                                }
                            }
                        }
                        if let score = look.score {
                            Text(score, format: .number.precision(.fractionLength(1)))
                                .font(.caption.bold())
                                .accessibilityLabel("引擎评分 \(score, format: .number.precision(.fractionLength(1)))")
                        }
                        ForEach(look.reasons.indices, id: \.self) { i in
                            Text(look.reasons[i]).font(.subheadline).foregroundStyle(Palette.secondary)
                        }
                        if editable {
                            Button("换掉这套") { session.skip(look.ids) }
                                .buttonStyle(.bordered)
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
        guard !Task.isCancelled else { return }
        legacy = nil
        shadow = nil
        let current = session
        let snapshot = StylingPreviewSnapshot(store: store, session: current)
        let input = snapshot.input
        displayedSession = current
        displayedLock = input.lockedItemId
        availableLocks = input.items.filter(\.inRecPool).map(\.id)
        let travel = snapshot.travel
        shoeIDs = Set(input.items.filter { $0.slot == .shoes }.map(\.id))
        names = Dictionary(input.items.map { ($0.id, $0.name.isEmpty ? "未命名单品" : $0.name) },
                           uniquingKeysWith: { first, _ in first })
        thumbnails = Dictionary(input.items.map { item in
            (item.id, ThumbnailInfo(
                references: StylingPreviewResults.localThumbnailReferences([item.shownImg, item.img]),
                tint: item.color
            ))
        }, uniquingKeysWith: { first, _ in first })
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
        await StylingPreviewResults.compare(
            legacy: { await snapshot.legacy() },
            shadow: { try await snapshot.shadow() },
            showLegacy: { if self.session == current { self.legacy = $0 } },
            showShadow: { if self.session == current { self.shadow = $0 } }
        )
    }
}

/// Already-saved photos only. Missing or corrupt files fall back to the same
/// tinted hanger used for photo-less items; no refresh or network request.
private struct StylingPreviewThumbnail: View {
    let references: [String]
    let tint: String?
    @State private var image: UIImage?
    @State private var loadedReferences: [String] = []

    var body: some View {
        Group {
            if loadedReferences == references, let image {
                Image(uiImage: image).resizable().scaledToFill()
            } else {
                RefImage(ref: "symbol:hanger", tint: tint)
            }
        }
        .frame(width: 58, height: 70)
        .clipShape(RoundedRectangle(cornerRadius: 8))
        .task(id: references) {
            for ref in references {
                guard !Task.isCancelled else { return }
                if ref.hasPrefix("file:") {
                    let root = URL.documentsDirectory.resolvingSymlinksInPath()
                    let candidate = root.appending(path: String(ref.dropFirst(5))).resolvingSymlinksInPath()
                    guard candidate.deletingLastPathComponent().path == root.path,
                          (try? candidate.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile) == true
                    else { continue }
                }
                if let loaded = await ImageCache.load(ref) {
                    guard !Task.isCancelled else { return }
                    image = loaded
                    loadedReferences = references
                    return
                }
            }
            guard !Task.isCancelled else { return }
            image = nil
            loadedReferences = references
        }
    }
}
#endif
