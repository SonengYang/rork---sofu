#if DEBUG || SOFU_RORK_TRIAL || SOFU_OUTFIT_PLANNER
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

    mutating func restoreSkipped() { skipped.removeAll() }

    func apply(to plan: DayPlan) -> DayPlan {
        var copy = plan
        // Match adoption: only a different scene retires the calendar text and its inferred intent.
        if let occasion, occasion != plan.occasion {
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
        var snapshot = StylingPreviewResults.datedInput(store.fiveInput(plan, recordedMaterialsOnly: true))
        snapshot.lockedItemId = plan.lockedItemId
        snapshot.excluding.formUnion(session.skipped)
        let travel = StylingPreviewResults.trip(snapshot, mode: store.state.commuteMode,
                                               length: store.state.commuteLength, outdoor: store.state.outdoorTime)
        self.travel = travel
        let fallbackOccasion = plan.occasionText == nil ? store.v11.todayInput[key]?.occasion : nil
        var input = StylingPreviewResults.sceneInput(snapshot, travel: travel, fallbackOccasion: fallbackOccasion)
        // Changing the scene must not retain the saved next-day style restriction.
        if session.occasion != nil { input.styleGroup = nil }
        // The dated preference is separate from the legacy restriction above.
        // Returning to the saved scene restores its soft preference.
        self.input = input
        if saved?.occasion == plan.occasion, !plan.worn, store.canDress, !store.needsColdStart,
           let selection = store.inspirationFormStyle(on: key, occasion: plan.occasion) {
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
        let result = try await LegacyStylingShadowRunner.outfitPlanner.run(
            input: input, profile: profile, personalizationEnabled: personalizationEnabled, noGuidance: noGuidance,
            measuredHigherWaistCue: measuredHigherWaistCue, currentFormStyle: formStyle?.label
        )
        return StylingPreviewResults.shadow(result, formStyle: formStyle, noGuidance: noGuidance,
                                            trip: (travel, input.items))
            .withTripAdvice(travel, items: input.items)
            .markingVariants(of: input)
    }
}

struct StylingPreviewView: View {
    var compareLegacy = true
    var recoveryDate: String? = nil
    @State private var addingItem = false
    @Environment(\.scenePhase) private var scenePhase
    @State private var planDate = ""
    @State private var refreshID = UUID()
    // Match datedInput and the daily values used by both engines. Location
    // metadata and current-hour readings do not change the outfit forecast.
    private struct Forecast: Hashable {
        let low, high, coldest, warmest, feelsLike: Int
        let sky: String
        let humidity: Int?

        init?(_ city: City?) {
            guard let city, !city.isUnknown else { return nil }
            low = city.low
            high = city.high
            coldest = city.coldest
            warmest = city.warmest
            feelsLike = city.feelsLike
            sky = city.sky
            humidity = city.humidity.flatMap { (0...100).contains($0) ? $0 : nil }
        }
    }

    // SwiftUI task identity only needs equality. Array shares its storage
    // until mutation, so unchanged renders need no wardrobe digest.
    private struct Request: Equatable {
        let reasonContext: String?
        let effectiveLock: String?
        let effectiveIntent: DayIntent?
        let recentOutfits: Set<[String]>
        let rejected: Set<[String]>
        let skippedItems: Set<String>
        let personalization: Bool
        let noGuidance: Bool
        let profile: Profile
        let items: [Item]
        let forecast: Forecast?
        let date: String
        let session: StylingPreviewSession
        let refreshID: UUID
    }
    private var request: Request {
        // Match the snapshot's effective plan, including local overrides.
        // A same-day sync can change these without changing wardrobe or weather.
        let saved = store.state.plans[planDate].flatMap { $0.date == planDate ? $0 : nil }
        let plan = session.apply(to: saved ?? DayPlan(date: planDate,
            occasion: session.occasion ?? SofuStore.autoOccasion(for: planDate), baseItemIds: []))
        let occasion = plan.occasion
        // Equality only. Reminder settings and finished drawings are outputs
        // unrelated to planning. Keep original photos and measured inputs.
        var profileKey = store.state.profile
        profileKey.reminderOn = false
        profileKey.portraitFace = nil
        profileKey.portraitBody = nil
        profileKey.portraitDate = nil
        profileKey.faceStamp = nil
        profileKey.bodyStamp = nil
        return Request(reasonContext: planDate.isEmpty ? nil : store.inspirationContext(date: planDate, occasion: occasion),
                effectiveLock: plan.lockedItemId, effectiveIntent: plan.effectiveIntent,
                // A late wear entry can change tomorrow's repeat score without changing the wardrobe.
                recentOutfits: planDate.isEmpty ? [] : store.plannerWearInputs(on: planDate).0,
                rejected: Set((plan.rejected ?? []).map { $0.sorted() }).union(session.skipped),
                skippedItems: Set(store.v11.skipped[planDate] ?? []),
                personalization: store.state.personalization, noGuidance: store.state.noGuidance,
                profile: profileKey, items: store.state.items,
                forecast: Forecast(store.weather(on: planDate)), date: planDate,
                session: session, refreshID: refreshID)
    }

    private func isCurrent(_ candidate: Request) -> Bool {
        candidate == request && candidate.date == store.displayKey
            && (recoveryDate == nil || recoveryDate == candidate.date)
    }

    @Environment(SofuStore.self) private var store
    @State private var context = ""
    @State private var session = StylingPreviewSession()
    @State private var gate = StylingPreviewResults.RequestGate()
    @State private var completedRevision: UUID?
    @State private var displayedRequest: Request?
    @State private var displayedLock: String?
    @State private var displayedOccasion: Occasion?
    @State private var availableLocks: [String] = []

    private struct TryOnSelection: Equatable {
        let token: UUID
        let ids: [String]
        let occasion: Occasion
        let request: Request
        let portraitVersion: Int
        let sourceRefs: [String]
    }

    private struct Adoption {
        let request: Request
        let date: String
        let saved: DayPlan?
        let releasing: Set<String>
        var updatesLock: Bool { !request.session.useSavedLock && saved?.lockedItemId != lock }
        let occasion: Occasion
        let intent: DayIntent?
        let lock: String?
        let pieces: [Item]
        let reasons: [String]
        let labels: [String: String]

        var pieceNames: String {
            pieces.map { labels[$0.id] ?? $0.name }.joined(separator: "、")
        }

        var lockChange: String {
            guard updatesLock else { return "" }
            if let lock, let item = pieces.first(where: { $0.id == lock }) {
                return "，锁定「\(labels[lock] ?? item.name)」"
            }
            return releasing.isEmpty ? "，解除原锁定" : ""
        }
    }
    @State private var displayedPlan: DayPlan?
    @State private var displayedInput: FiveInput?
    @State private var proposal: Adoption?
    @State private var confirmAdoption = false
    @State private var adoptionMessage = ""

    @State private var proposedTryOn: TryOnSelection?
    @State private var requestedTryOn: TryOnSelection?
    @State private var confirmTryOn = false
    @State private var tryOnFailure: (ids: [String], message: String)?
    @State private var previewResult: (selection: TryOnSelection, image: UIImage)?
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
        let current = request
        let adoptionIssue = compareLegacy ? nil : store.inspirationAdoptionIssue(on: planDate)
        ScrollView {
            if let recoveryDate, !planDate.isEmpty, recoveryDate != planDate {
                Text("首页日期已变化，原计划已保留。请返回查看。").padding()
            } else {
                plannerContent(isDisplayed: displayedRequest == current, adoptionIssue: adoptionIssue)
            }
        }
        .background(Palette.canvas)
        #if SOFU_RORK_TRIAL
        .navigationTitle("新版穿搭试用")
        #else
        .navigationTitle(compareLegacy ? "推荐对照" : "搭配灵感")
        #endif
        .navigationBarTitleDisplayMode(.inline)
        .sheet(isPresented: $addingItem) {
            AddItemSheet().presentationBackground(Palette.canvas)
        }
        .background {
            // Observe the existing Store day boundary even if no other state changes.
            TimelineView(.everyMinute) { tick in
                Color.clear.onChange(of: tick.date) { _, _ in
                    if scenePhase == .active { syncPlanDate() }
                }
            }
        }
        .onChange(of: scenePhase, initial: true) { _, phase in
            if phase == .active { syncPlanDate() }
        }
        .task(id: current) { await compare(current) }
        .onDisappear { clearTryOn() }
        .onChange(of: current) {
            confirmAdoption = false
            proposal = nil
            clearTryOn()
        }
        .onChange(of: adoptionIssue) {
            confirmAdoption = false
            proposal = nil
        }
        .onChange(of: store.tryOnReady) { clearTryOn() }
        .task(id: requestedTryOn) { [requestedTryOn] in
            guard let requestedTryOn else { return }
            await renderTryOn(requestedTryOn)
        }
        .confirmationDialog("采用这套搭配？", isPresented: $confirmAdoption,
                            titleVisibility: .visible, presenting: proposal) { choice in
            Button("确认采用") { adopt(choice) }
            Button("取消", role: .cancel) { proposal = nil }
        } message: { choice in
            let action = !choice.releasing.isEmpty ? "替换这天的首页搭配并解除不可用单品的锁定" : choice.saved == nil ? "设为首页计划" : "替换这天的首页搭配（包括已换单品）"
            Text("\(choice.date) · \(choice.occasion.rawValue)\n\(choice.pieceNames)\n\(action)\(choice.lockChange)。不会记为已穿。")
        }
        .alert("首页计划", isPresented: Binding(get: { !adoptionMessage.isEmpty },
                                             set: { if !$0 { adoptionMessage = "" } })) {
            Button("知道了", role: .cancel) {}
        } message: { Text(adoptionMessage) }
        .confirmationDialog("用本人照片生成真人试穿？", isPresented: $confirmTryOn,
                            titleVisibility: .visible, presenting: proposedTryOn) { selection in
            Button("确认生成") {
                guard requestedTryOn == nil, matches(selection) else { return }
                requestedTryOn = selection
            }
            Button("取消", role: .cancel) {}
        } message: { _ in
            Text("会调用原真人试穿服务，使用已授权的照片，可能消耗图像服务额度。试穿图只在本页显示。")
        }
    }

    private func plannerContent(isDisplayed: Bool, adoptionIssue: String?) -> some View {
        VStack(alignment: .leading, spacing: 18) {
            Text(context).font(.headline)
            Text(compareLegacy ? "新旧推荐用同一份衣橱在本机计算，不保存或替换每日推荐。真人试穿仅在你确认后调用。" : (adoptionIssue ?? "确认采用后才保存搭配和锁定，不会记为穿过。"))
                .font(.subheadline).foregroundStyle(Palette.secondary)
            controls
            if !store.tryOnReady {
                NavigationLink(store.state.portraitConsent == true ? "添加日常穿搭照后试穿" : "设置真人试穿授权与日常穿搭照") { DailyPhotosView() }
                    .font(.subheadline)
            }
            let result = isDisplayed ? shadow : nil
            section(compareLegacy ? "新版推荐" : "为你搭配", result, editable: true, canAdopt: !compareLegacy && adoptionIssue == nil)
            if let result { recovery(result) }
            if compareLegacy {
                section("旧推荐 · 五步流程", isDisplayed ? legacy : nil)
            }
        }
        .padding()
        .readableColumn()
    }

    private func syncPlanDate() {
        let date = store.displayKey
        guard date != planDate else { return }
        planDate = date
        refreshID = UUID()
        session = StylingPreviewSession()
        confirmAdoption = false
        proposal = nil
        adoptionMessage = ""
        clearTryOn()
        displayedRequest = nil
        displayedInput = nil
        displayedPlan = nil
        displayedLock = nil
        displayedOccasion = nil
        availableLocks = []
        context = date
        legacy = nil
        shadow = nil
    }

    private func alreadyAdopted(_ ids: [String]) -> Bool {
        guard let input = displayedInput, input.dateKey == store.displayKey,
              let plan = store.plan, plan.date == input.dateKey,
              plan.source == "inspiration", plan.picked == true, plan.overrides.isEmpty,
              plan.occasion == input.occasion, plan.intent == input.intent,
              plan.lockedItemId == input.lockedItemId, plan.baseItemIds == ids else { return false }
        // Store returns a stamp only while it can verify the saved evidence.
        return store.curation?.inspirationStamp != nil
    }

    private func offerAdoption(_ look: StylingPreviewResults.Look) {
        guard !compareLegacy, !alreadyAdopted(look.ids), displayedRequest == request, let input = displayedInput, input.dateKey == store.displayKey else { return }
        guard store.inspirationAdoptionIssue(on: input.dateKey) == nil else { return }
        let selected = Set(look.ids)
        let pieces = input.items.filter { selected.contains($0.id) }
        guard pieces.count == selected.count, selected.count == look.ids.count, Set(pieces.map(\.id)) == selected else {
            adoptionMessage = "单品信息不完整，请刷新衣橱。"
            return
        }
        let byID = Dictionary(uniqueKeysWithValues: pieces.map { ($0.id, $0) })
        proposal = Adoption(request: request, date: input.dateKey, saved: displayedPlan,
                            releasing: store.unavailablePins(displayedPlan, excluding: selected),
                            occasion: input.occasion, intent: input.intent, lock: input.lockedItemId,
                            pieces: look.ids.compactMap { byID[$0] }, reasons: look.reasons, labels: names)
        confirmAdoption = true
    }

    private func adopt(_ choice: Adoption) {
        defer { proposal = nil }
        guard !compareLegacy, isCurrent(choice.request), displayedRequest == request,
              shadow?.looks.contains(where: { $0.ids == choice.pieces.map(\.id) }) == true else {
            adoptionMessage = "搭配已变化，请重新选择。"
            return
        }
        if let error = store.adoptInspiration(date: choice.date, expected: choice.saved,
                                            occasion: choice.occasion, intent: choice.intent,
                                            lock: choice.lock, pieces: choice.pieces, reasons: choice.reasons, releasing: choice.releasing,
                                            updateLock: choice.updatesLock) {
            adoptionMessage = error
            refreshID = UUID()
        } else {
            displayedPlan = store.state.plans[choice.date]
            if !isCurrent(choice.request) || !alreadyAdopted(choice.pieces.map(\.id)) {
                adoptionMessage = "已采用到 \(choice.date) 的首页计划。实际穿着后再点「今天穿了」。"
            }
        }
    }

    private func clearTryOn() {
        confirmTryOn = false
        proposedTryOn = nil
        requestedTryOn = nil
        previewResult = nil
        tryOnFailure = nil
    }

    private func matches(_ selection: TryOnSelection) -> Bool {
        store.tryOnReady && isCurrent(selection.request)
            && store.state.profile.portraitVersion == selection.portraitVersion
            && store.state.profile.bodyPhotos.prefix(3).elementsEqual(selection.sourceRefs)
    }

    // Mirror generateTryOn's three source slots. Check only on explicit action,
    // so a restored file can be retried without reloading the recommendation.
    private func checkLocalSources(_ ids: [String]) -> Bool {
        // A restored file can exist before it is readable. Probe a small thumbnail
        // through the same decoder as generateTryOn, without preparing AI inputs.
        guard store.state.profile.bodyPhotos.prefix(3).contains(where: { ref in
            SofuStore.hasTryOnFile(ref) && SofuStore.loadImage(ref, maxEdge: 32) != nil
        }) else {
            clearTryOn()
            tryOnFailure = (ids, "本机暂时无法读取试穿用的本人照片。请等待照片恢复，或检查日常穿搭照中的前三张，再点「试穿这套」。")
            return false
        }
        return true
    }

    private func offerTryOn(_ ids: [String]) {
        guard requestedTryOn == nil, store.tryOnReady, let displayedRequest, isCurrent(displayedRequest), let displayedOccasion else { return }
        guard checkLocalSources(ids) else { return }
        tryOnFailure = nil
        proposedTryOn = TryOnSelection(token: UUID(), ids: ids, occasion: displayedOccasion, request: displayedRequest,
                                      portraitVersion: store.state.profile.portraitVersion,
                                      sourceRefs: Array(store.state.profile.bodyPhotos.prefix(3)))
        confirmTryOn = true
    }

    private func renderTryOn(_ selection: TryOnSelection) async {
        guard requestedTryOn == selection else { return }
        tryOnFailure = nil
        previewResult = nil
        defer {
            if requestedTryOn == selection {
                requestedTryOn = nil
            }
        }
        guard matches(selection), !Task.isCancelled, checkLocalSources(selection.ids) else { return }
        let items = selection.ids.compactMap { store.itemsById[$0] }
        guard !selection.ids.isEmpty, Set(selection.ids).count == selection.ids.count,
              items.count == selection.ids.count, items.allSatisfy(\.inRecPool) else {
            tryOnFailure = (selection.ids, "这套的单品已变化，请重新取得推荐后再试穿。")
            return
        }
        await store.generateTryOn(items: items, key: "debug-preview-\(selection.token.uuidString)",
                                  occasion: selection.occasion, preview: { image in
            guard self.requestedTryOn == selection, self.matches(selection), !Task.isCancelled else { return }
            self.previewResult = (selection, image)
        })
        if requestedTryOn == selection, previewResult == nil, matches(selection), !Task.isCancelled {
            tryOnFailure = (selection.ids, "未收到试穿图。请检查本人照片和网络，再点「试穿这套」确认重试。")
        }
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

    @ViewBuilder
    private func recovery(_ result: StylingPreviewResults) -> some View {
        if result.looks.count < 2 || result.looks.contains(where: { shoeIDs.isDisjoint(with: $0.ids) }) {
            VStack(alignment: .leading, spacing: 12) {
                if result.looks.contains(where: { shoeIDs.isDisjoint(with: $0.ids) }) {
                    Text("还缺鞋的搭配暂时不能试穿。").font(.subheadline)
                }
                Button("向衣橱添加单品") {
                    clearTryOn()
                    addingItem = true
                }
                if displayedLock != nil {
                    Button("解除本次锁定") { changeLock(nil) }
                }
                if !session.skipped.isEmpty {
                    Button("重新查看本次跳过的搭配") { session.restoreSkipped() }
                }
                if result.looks.isEmpty && !names.isEmpty {
                    Button("重新计算") { refreshID = UUID() }
                }
            }
            .buttonStyle(.bordered)
        }
    }

    // Use one label across the picker, the look and its confirmation. Never change stored names.
    private static func displayNames(_ items: [Item]) -> [String: String] {
        var labels = Dictionary(items.map { item in
            let name = item.name.trimmingCharacters(in: .whitespacesAndNewlines)
            return (item.id, name.isEmpty ? "未命名单品" : name)
        }, uniquingKeysWith: { first, _ in first })
        let groups = Dictionary(grouping: labels.keys, by: { labels[$0]! })
        for item in items {
            guard let name = labels[item.id], (groups[name]?.count ?? 0) > 1 else { continue }
            let color = item.colorName.trimmingCharacters(in: .whitespacesAndNewlines)
            let detail = color.isEmpty || name.contains(color) ? item.slot.label : color
            labels[item.id] = "\(name)（\(detail)）"
        }
        for (name, ids) in Dictionary(grouping: labels.keys, by: { labels[$0]! }) where ids.count > 1 {
            for (index, id) in ids.sorted().enumerated() {
                labels[id] = "\(name) · \(index + 1)"
            }
        }
        return labels
    }

    private func changeLock(_ id: String?) {
        session.useSavedLock = false
        session.lockID = id
    }

    private func section(_ title: String, _ result: StylingPreviewResults?, editable: Bool = false, canAdopt: Bool = false) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(title).font(.headline).foregroundStyle(Palette.green)
            if let result {
                if result.looks.isEmpty {
                    Text(result.emptyMessage).font(.subheadline)
                }
                ForEach(result.looks.indices, id: \.self) { index in
                    let look = result.looks[index]
                    VStack(alignment: .leading, spacing: 8) {
                        HStack(alignment: .firstTextBaseline) {
                            Text(look.title(number: index + 1, shoeIDs: shoeIDs)).foregroundStyle(Palette.green)
                            Spacer(minLength: 4)
                            if let score = look.score {
                                Text("\(score, format: .number.precision(.fractionLength(1))) 分")
                                    .fixedSize()
                                    .accessibilityLabel("引擎评分 \(score, format: .number.precision(.fractionLength(1)))")
                            }
                        }
                        .font(.caption.bold())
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
                        ForEach(look.reasons.indices, id: \.self) { i in
                            Text(look.reasons[i]).font(.subheadline).foregroundStyle(Palette.secondary)
                        }
                        if editable {
                            ViewThatFits(in: .horizontal) {
                                HStack { outfitActions(look, canAdopt: canAdopt) }.fixedSize(horizontal: true, vertical: false)
                                VStack(alignment: .leading) { outfitActions(look, canAdopt: canAdopt) }
                            }
                            tryOnControls(for: look)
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

    @ViewBuilder
    private func outfitActions(_ look: StylingPreviewResults.Look, canAdopt: Bool) -> some View {
        if canAdopt && !shoeIDs.isDisjoint(with: look.ids) {
            if alreadyAdopted(look.ids) {
                Label("已采用", systemImage: "checkmark")
                    .foregroundStyle(Palette.green)
                    .accessibilityLabel("已采用到首页计划")
            } else {
                Button("采用这套") { offerAdoption(look) }
                    .buttonStyle(.borderedProminent)
                    .disabled(requestedTryOn != nil)
            }
        }
        Button("换掉这套") { session.skip(look.ids) }
            .buttonStyle(.bordered)
        if store.tryOnReady, !shoeIDs.isDisjoint(with: look.ids) {
            Button("试穿这套") { offerTryOn(look.ids) }
                .buttonStyle(.bordered)
                .disabled(requestedTryOn != nil)
        }
    }

    @ViewBuilder
    private func tryOnControls(for look: StylingPreviewResults.Look) -> some View {
        if requestedTryOn?.ids == look.ids {
            ProgressView("正在生成试穿图…")
        } else if let failure = tryOnFailure, failure.ids == look.ids {
            Text(failure.message).font(.caption)
            NavigationLink("检查日常穿搭照") { DailyPhotosView() }.font(.subheadline)
        }
        if let previewResult, previewResult.selection.ids == look.ids,
           matches(previewResult.selection) {
            Image(uiImage: previewResult.image)
                .resizable().scaledToFit()
                .accessibilityLabel("本人试穿效果")
        }
    }

    private func compare(_ current: Request) async {
        guard !Task.isCancelled, isCurrent(current) else { return }
        let ticket = gate.begin()
        // Tab return can restart .task with the same selection. Also require unchanged
        // Store data (including wear history outside Request) and no day or anchor library change.
        let revision = store.memo("plannerReturn|\(store.todayKey)|\(AnchorLibrary.lastFetch)") { UUID() }
        if !compareLegacy, displayedRequest == current, completedRevision == revision,
           shadow?.looks.isEmpty == false { return }
        let coalesce = displayedRequest?.refreshID == current.refreshID
            && displayedRequest != current
        guard await gate.ready(ticket, coalesce: coalesce), isCurrent(current) else { return }
        completedRevision = nil
        legacy = nil
        shadow = nil
        let snapshot = StylingPreviewSnapshot(store: store, session: current.session)
        let input = snapshot.input
        guard input.dateKey == current.date else { syncPlanDate(); return }
        displayedInput = compareLegacy ? nil : input
        displayedPlan = store.state.plans[input.dateKey]
        displayedRequest = current
        displayedLock = input.lockedItemId
        displayedOccasion = input.occasion
        availableLocks = input.items.filter(\.inRecPool).map(\.id)
        let travel = snapshot.travel
        shoeIDs = Set(input.items.filter { $0.slot == .shoes }.map(\.id))
        names = Self.displayNames(input.items)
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
        if !compareLegacy {
            let result: StylingPreviewResults
            do {
                result = try await snapshot.shadow()
            } catch {
                result = .init(looks: [], emptyMessage: "暂时没能算出搭配，请重新计算。")
            }
            guard gate.accepts(ticket), isCurrent(current) else { return }
            shadow = result
            completedRevision = revision
            return
        }
        await StylingPreviewResults.compare(
            legacy: { await snapshot.legacy() },
            shadow: { try await snapshot.shadow() },
            showLegacy: { if self.gate.accepts(ticket), self.isCurrent(current) { self.legacy = $0 } },
            showShadow: { if self.gate.accepts(ticket), self.isCurrent(current) { self.shadow = $0 } }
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
