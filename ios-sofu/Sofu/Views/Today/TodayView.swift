import SwiftUI

struct TodayView: View {
    @Environment(SofuStore.self) private var store
    @Environment(\.scenePhase) private var scenePhase
    @State private var homeDay = ""
    @State private var finishing: FinishingKind?
    @State private var showSpin = false
    @State private var openTip: Tip?
    @State private var swapSlot: Slot = .top
    @State private var tripText = ""
    @State private var showSwap = false
    @State private var showWorn = false
    @State private var showFavorite = false
    @State private var share: PosterShare?
    @State private var showDirections = false
    @State private var tomorrowError: String?
    /// 任务六：自由拼接不到 75 分时，问“放宽风格”还是“换个场景”；值是这次点的是不是随便搭
    @State private var lowMatchAuto: Bool?
    @State private var goals: [DayIntent] = []
    @State private var goalDate = ""
    @State private var generatingTomorrow = false
    @State private var generatingAuto = false
    @State private var tryOnLoadingChoice: Int?
    @State private var swapChoiceIndex: Int?
    @State private var swapChoiceSlot: Slot = .top
    @FocusState private var inputFocused: Bool
    @State private var toast: String?
    @State private var detailId: String?

    var body: some View {
        NavigationStack {
            ScrollView {
                Group {
                    if let plan = store.plan {
                        content(plan)
                    } else if store.eveningMode {
                        VStack(alignment: .leading, spacing: 12) {
                            header
                            WeatherCard(outfit: [], cityOverride: store.displayCity)
                            tripLinks(store.displayKey)
                            if store.needsColdStart {
                                ColdStartCard()
                            } else if store.canDress {
                                dressInput(worn: false)
                            } else {
                                emptyState
                            }
                        }
                    }
                }
                .padding(.horizontal, Layout.margin)
                .readableColumn()
                .padding(.bottom, 28)
            }
            .scrollDismissesKeyboard(.interactively)
            .background(Palette.canvas)
            .toolbar(.hidden, for: .navigationBar)
            .navigationDestination(item: $detailId) { id in ItemDetailView(itemId: id) }
        }
        .overlay(alignment: .bottom) {
            if let t = toast {
                ToastBanner(text: t)
                    .padding(.bottom, 16)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
                    .task(id: t) {
                        try? await Task.sleep(for: .seconds(2.6))
                        withAnimation(.smooth) { if toast == t { toast = nil } }
                    }
            }
        }
        .sensoryFeedback(.success, trigger: toast) { _, new in new != nil }
        .onAppear { store.ensurePlan(); store.refreshWeeklyCard(); store.pruneChain() }
        // 午夜展示日不变，但“明天”已变成“今天”。只在前台等待下一个分界。
        .task(id: "\(scenePhase)|\(store.selectedHomeDay ?? "")") {
            guard scenePhase == .active else { return }
            while !Task.isCancelled {
                let now = Date.now
                let calendar = Calendar.current
                let day = store.todayKey
                let identity = day + "|" + store.displayKey
                if homeDay != identity {
                    showWorn = false
                    swapChoiceIndex = nil
                    showSwap = false
                    lowMatchAuto = nil
                    tomorrowError = nil
                    homeDay = identity
                    if store.state.plans[day] == nil { store.applyChosenFuturePlan() }
                    store.ensurePlan()
                }
                let hour = calendar.component(.hour, from: now) < 20 ? 20 : 0
                guard let next = calendar.nextDate(after: now, matching: DateComponents(hour: hour, minute: 0, second: 0),
                                                   matchingPolicy: .nextTime) else { return }
                do { try await Task.sleep(for: .seconds(next.timeIntervalSince(now))) }
                catch { return }
            }
        }
        .task(id: homeDay) {
            guard !homeDay.isEmpty else { return }
            await store.autoDailyIfNeeded()
        }
        .task(id: store.plan.map { "\(store.curationKey($0))|\(store.isPicked($0))" } ?? "") {
            // 任务三：首页不再自动出推荐、不自动画图；只在已选定后补发型妆容文字。
            await store.styleIfNeeded()
        }
        .alert("提示", isPresented: Binding(get: { tomorrowError != nil }, set: { if !$0 { tomorrowError = nil } })) {
            Button("好", role: .cancel) { tomorrowError = nil }
        } message: { Text(tomorrowError ?? "") }
        .confirmationDialog(FreeCombinator.lowMatch,
                            isPresented: Binding(get: { lowMatchAuto != nil }, set: { if !$0 { lowMatchAuto = nil } }),
                            titleVisibility: .visible) {
            Button("放宽风格限制") {
                let auto = lowMatchAuto ?? false
                lowMatchAuto = nil
                runDress(auto: auto, relax: true)
            }
            Button("换个场景", role: .cancel) { lowMatchAuto = nil }
        }
        .sheet(isPresented: $showDirections) {
            DirectionView()
                .presentationDetents([.large])
                .presentationBackground(Palette.canvas)
        }
        .sheet(item: $finishing) { kind in
            FinishingSheet(initial: kind)
                .presentationDetents([.large])
                .presentationBackground(Palette.canvas)
        }
        .sheet(item: $openTip) { tip in
            TipDetailView(tip: tip)
                .presentationDetents([.large])
                .presentationBackground(Palette.canvas)
        }
        .fullScreenCover(isPresented: $showSpin) {
            if let key = store.spinKey { SpinView(key: key) }
        }
        .sheet(item: $share) { s in
            ActivityShare(url: s.url)
                .presentationDetents([.medium])
                .presentationBackground(Palette.canvas)
        }
        .sheet(isPresented: $showWorn) { wornSheet }
        .sheet(isPresented: $showFavorite) { FavoriteSheet { id in
            withAnimation(.smooth) { store.setFavoriteItem(id) }
        } }
        .alert("要更新你的画像吗？", isPresented: Binding(
            get: { store.state.pendingPortrait != nil },
            set: { if !$0 && store.state.pendingPortrait != nil { store.declinePendingPortrait() } }
        )) {
            Button("不用", role: .cancel) { store.declinePendingPortrait() }
            Button("更新") { store.acceptPendingPortrait() }
        }
    }

    private func tripLinks(_ date: String) -> some View {
        ForEach(store.state.packingTrips.filter { $0.dates.contains(date) }) { trip in
            NavigationLink {
                PackingView(trip: trip, initialDay: date)
            } label: {
                Label("行李箱 · " + trip.destination, systemImage: "suitcase")
                    .frame(minHeight: 48)
            }
        }
    }

    @ViewBuilder
    private func content(_ plan: DayPlan) -> some View {
        let items = store.items()

        VStack(alignment: .leading, spacing: 0) {
            header

            WeatherCard(outfit: items, cityOverride: store.displayCity)
                .padding(.top, 12)
            tripLinks(plan.date)

            // 任务三：统一输入区（目的、风格、核心单品 + 两个按钮），点按钮才生成。
            if store.canDress && !store.needsColdStart {
                if showsChoices(plan) || plan.worn || store.isPicked(plan) {
                    DisclosureGroup("搭配需求") { dressInput(worn: plan.worn) }
                        .padding(.top, 12)
                } else {
                    dressInput(worn: plan.worn)
                        .padding(.top, 12)
                }
            }

            if store.needsColdStart {
                ColdStartCard()
                    .padding(.top, 18)
            } else if !store.canDress {
                emptyState
                    .padding(.top, 20)
            } else if showsChoices(plan) {
                choicePicker
                    .padding(.top, 18)
                    .transition(.opacity)
            } else if generatingTomorrow {
                composingCard
                    .padding(.top, 14)
                    .transition(.opacity)
            } else if items.isEmpty {
                // A routine placeholder can predate the first wardrobe additions.
                Text(plan.worn ? "这天的单品已不在衣橱。" : "请在上方开始搭配。")
                    .font(.subheadline).foregroundStyle(Palette.secondary)
                    .padding(.top, 16)
            } else if !plan.worn && !store.isPicked(plan) && plan.source != "daily" {
                // 还没生成过：只显示输入区，不自动出推荐。
                Text("选好上面的条件点「开始搭配」，或者直接「随便搭」，最多给你 2 套方案挑。")
                    .font(.system(size: 14))
                    .foregroundStyle(Palette.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.top, 16)
                if !store.eveningMode {
                    dailyTipCard.padding(.top, 16)
                    if let weekly = store.weeklyCard {
                        WeeklyInspirationCard(card: weekly)
                            .padding(.top, 12)
                    }
                }
            } else {
                if plan.source == "daily" && !plan.worn && !store.isPicked(plan) {
                    Text("\(store.eveningMode ? "明日" : "今日")常规推荐（工作日通勤 / 周末休闲），想换就用上面的按钮。")
                        .font(.system(size: 12))
                        .foregroundStyle(Palette.secondary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.top, 14)
                }
                hero(items: items, plan: plan)
                    .padding(.top, 14)

                if let wear = store.curation?.wear, !wear.isEmpty {
                    Text(wear).font(.subheadline).padding(.top, 8)
                }

                if !store.eveningMode { dailyTipCard.padding(.top, 16) }

                if !plan.worn && plan.lockedItemId == nil && plan.favoriteItemId == nil {
                    Button("重新推荐") { store.rejectToday() }.frame(minHeight: 48)
                }
                pieces(items, plan: plan)
                    .padding(.top, 12)

                if let pack = plan.pack ?? store.curation?.pack {
                    AccPackCard(pack: pack, locked: plan.worn)
                        .padding(.top, 12)
                }

                if store.choices.count >= 2 && !plan.worn {
                    HStack {
                        Spacer()
                        Button {
                            withAnimation(.smooth) { store.reopenChoices() }
                        } label: {
                            Label("换另一套", systemImage: "arrow.uturn.backward")
                                .font(.system(size: 13, weight: .medium))
                                .foregroundStyle(Palette.secondary)
                        }
                        .buttonStyle(PressableStyle())
                    }
                    .padding(.top, 8)
                }

                DisclosureGroup("妆发与单品调整") {
                    finishingBar
                    finishingShots.padding(.top, 8)
                    wardrobeStrip(plan: plan).padding(.top, 8)
                }
                .padding(.top, 16)

                if plan.date == store.todayKey {
                    Button {
                        withAnimation(.snappy) { store.toggleWear(plan.date) }
                    } label: {
                        Text(plan.worn ? "记下了 ✓" : "今天穿了")
                            .contentTransition(.opacity)
                    }
                    .buttonStyle(PrimaryButtonStyle())
                    .sensoryFeedback(.success, trigger: plan.worn) { _, new in new }
                    .padding(.top, 18)
                }

                DisclosureGroup("搭配依据") { reasonBlock(plan: plan) }
                    .padding(.top, 16)

                if !store.eveningMode, let weekly = store.weeklyCard {
                    WeeklyInspirationCard(card: weekly)
                        .padding(.top, 12)
                }
            }

            // 10.0：出行计划/今日阅读/当季趋势已移到「我的」页，首页只留穿搭与小贴士。
            if false && store.canDress && !items.isEmpty {

                if store.refreshEligible && !store.needsPick {
                    refreshCard
                        .padding(.top, 18)
                        .transition(.opacity)
                }

                tripInput
                    .padding(.top, 18)

                if let trip = plan.trip {
                    tripCard(trip)
                        .padding(.top, 12)
                        .transition(.opacity.combined(with: .move(edge: .top)))
                }

                readSection
                    .padding(.top, 28)

                if let trend = store.state.trends.first {
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Text("当季")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(Palette.green)
                        Text(trend)
                            .font(.system(size: 14))
                            .foregroundStyle(Palette.secondary)
                            .lineLimit(2)
                    }
                    .padding(.top, 16)
                }
            }
        }
        .animation(.smooth, value: plan.trip)
        .animation(.smooth, value: store.needsPick)
        .animation(.smooth, value: store.isCurating)
    }

    // MARK: 任务三：首页输入区 + 两个按钮

    /// “不限”存成 nil：去哪/风格/单品任选一项或两项都能生成。
    static let any = "不限"

    /// 按钮生成出的方案（未穿、未选定）才显示成可挑的卡片；常规占位记录不显示。
    private func showsChoices(_ plan: DayPlan) -> Bool {
        guard !plan.worn, !store.isPicked(plan), !store.choices.isEmpty else { return false }
        return plan.source == "auto" || plan.source == "tomorrow"
    }

    private func dressInput(worn: Bool) -> some View {
        let day = store.eveningMode ? "明天" : "今天"
        let locked = worn || generatingTomorrow || tryOnLoadingChoice != nil
        return VStack(alignment: .leading, spacing: 14) {
            let selected = store.state.tomorrowPurpose
            let activeGoals = goalDate == store.displayKey ? goals : []
            let columns = [GridItem(.adaptive(minimum: 110), spacing: 6)]
            if store.eveningMode {
                Menu {
                    ForEach(DressChain.homeScenes.indices, id: \.self) { index in
                        let scene = DressChain.homeScenes[index]
                        Button(scene.label) { setHomeScene(scene.key) }
                    }
                    Button("不限场景") { setHomeScene(nil) }
                } label: {
                    Label(DressChain.homeScenes.first(where: { $0.key == selected })?.label ?? selected ?? "选择明日场景", systemImage: "chevron.down")
                }
            } else {
                Text("\(day)的场景").font(.subheadline.weight(.semibold))
                LazyVGrid(columns: columns, alignment: .leading, spacing: 8) {
                    ForEach(DressChain.homeScenes.indices, id: \.self) { index in
                        let scene = DressChain.homeScenes[index]
                        dayChip(scene.label, on: selected == scene.key) {
                            setHomeScene(selected == scene.key ? nil : scene.key)
                        }
                    }
                }
            }
            if let selected, !DressChain.homeScenes.contains(where: { $0.key == selected }) {
                Text("已选：\(selected)").font(.subheadline)
            }
            Text("想要的感觉（可多选或跳过）").font(.subheadline.weight(.semibold))
            LazyVGrid(columns: columns, alignment: .leading, spacing: 8) {
                ForEach(DressChain.homeGoals.indices, id: \.self) { index in
                    let goal = DressChain.homeGoals[index]
                    dayChip(goal.label, on: activeGoals.contains(goal.intent)) {
                        goalDate = store.displayKey
                        goals = activeGoals.contains(goal.intent)
                            ? activeGoals.filter { $0 != goal.intent } : activeGoals + [goal.intent]
                    }
                }
            }
            if let first = activeGoals.first {
                Text("优先\(first.rawValue)" + (activeGoals.count > 1
                    ? "，同分时参考" + activeGoals.dropFirst().map(\.rawValue).joined(separator: "、") : ""))
                    .font(.footnote).foregroundStyle(Palette.secondary)
            }
            TomorrowCoreStrip(title: "\(day)有特别想穿的吗？")
            DisclosureGroup("更多需求") {
                VStack(spacing: 14) {
                    menuRow(title: "具体场合", options: [Self.any] + store.purposeChoices.filter { $0 != "旅行" || selected == "旅行" },
                            selected: Binding(get: { store.state.tomorrowPurpose ?? Self.any },
                                              set: { setHomeScene($0 == Self.any ? nil : $0) }))
                    if selected != "旅行" {
                        Button("单独选择旅行") { setHomeScene("旅行") }
                            .font(.subheadline).foregroundStyle(Palette.green)
                    }
                    menuRow(title: "想要什么风格？", options: [Self.any] + store.styleChoices,
                            selected: Binding(get: { store.state.tomorrowStyle ?? Self.any },
                                              set: { store.state.tomorrowStyle = $0 == Self.any ? nil : $0; store.pruneChain(); store.logWrite("pref_style \(store.displayKey) \($0)") }))
                    menuRow(title: "怎么出行？", options: [Self.any] + TravelAdvisor.modes,
                            selected: Binding(get: { store.state.commuteMode ?? Self.any },
                                              set: { store.state.commuteMode = $0 == Self.any ? nil : $0 }))
                    menuRow(title: "路上多久？", options: [Self.any] + TravelAdvisor.lengths,
                            selected: Binding(get: { store.state.commuteLength ?? Self.any },
                                              set: { store.state.commuteLength = $0 == Self.any ? nil : $0 }))
                    menuRow(title: "户外待多久？", options: [Self.any] + TravelAdvisor.outdoors,
                            selected: Binding(get: { store.state.outdoorTime ?? Self.any },
                                              set: { store.state.outdoorTime = $0 == Self.any ? nil : $0 }))
                }.padding(.top, 12)
            }
            Button { runDress(auto: false) } label: {
                HStack(spacing: 8) {
                    if generatingTomorrow && !generatingAuto { ProgressView().tint(.white) }
                    Text(generatingTomorrow && !generatingAuto ? "正在搭配…" : "开始搭配")
                }
            }
            .buttonStyle(PrimaryButtonStyle())
            Button { runDress(auto: true) } label: {
                HStack(spacing: 8) {
                    if generatingAuto { ProgressView().tint(Palette.green) }
                    Text(generatingAuto ? "正在搭配…" : "🪄 无特殊要求，随便搭")
                }
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(Palette.green)
                .frame(maxWidth: .infinity)
                .frame(height: 50)
                .overlay(Capsule().strokeBorder(Palette.green, lineWidth: 1.5))
                .contentShape(Capsule())
            }
            .buttonStyle(PressableStyle())
            if worn {
                Text("今天已经记为穿过了，搭配不再改动。")
                    .font(.system(size: 12))
                    .foregroundStyle(Palette.secondary)
            }
        }
        .disabled(locked)
        .opacity(worn ? 0.5 : 1)
        .frame(maxWidth: .infinity, alignment: .leading)
        .card(padding: 16)

    }

    private func setHomeScene(_ value: String?) {
        store.state.tomorrowPurpose = value
        store.pruneChain()
        store.logWrite("pref_purpose \(store.displayKey) \(value ?? Self.any)")
    }

    private func runDress(auto: Bool, relax: Bool = false) {
        guard !generatingTomorrow else { return }
        let key = store.displayKey
        let intents = !auto && goalDate == key ? goals : []
        generatingTomorrow = true
        generatingAuto = auto
        Task {
            let msg = await store.generateDress(auto: auto, key: key, relax: relax, intents: intents)
            withAnimation(.smooth) { generatingTomorrow = false; generatingAuto = false }
            guard key == store.displayKey else { return }
            if msg == FreeCombinator.lowMatch {
                lowMatchAuto = auto
            } else if let msg {
                tomorrowError = msg
            }
        }
    }

    private func menuRow(title: String, options: [String], selected: Binding<String>) -> some View {
        HStack {
            Text(title)
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(Palette.ink)
            Spacer()
            Picker(title, selection: selected) {
                ForEach(options, id: \.self) { Text($0).tag($0) }
            }
            .pickerStyle(.menu)
            .tint(Palette.green)
        }
    }

    private func selectorRow(title: String, options: [String], selected: Binding<String>) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title)
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(Palette.ink)
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(options, id: \.self) { o in
                        dayChip(o, on: selected.wrappedValue == o) { selected.wrappedValue = o }
                    }
                }
            }
        }
    }

    private func lockChip(_ title: String, on: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 13, weight: on ? .semibold : .regular))
                .foregroundStyle(on ? Color.white : Palette.ink)
                .padding(.horizontal, 12)
                .frame(height: 34)
                .background(on ? Palette.green : Palette.hairline.opacity(0.5), in: Capsule())
        }
        .buttonStyle(PressableStyle())
    }

    @ViewBuilder private var dailyTipCard: some View {
        if !store.eveningMode && store.showsRecapEntry {
            let year = Calendar(identifier: .gregorian).component(.year, from: Date.now)
            NavigationLink {
                YearRecapView(recap: store.recap(year: year))
            } label: {
                Label("你的 " + String(year) + " · 年度回顾", systemImage: "book")
                    .frame(maxWidth: .infinity, minHeight: 48).card(padding: 8)
            }
        }
        let tip = store.dailyTip()
        let piece = store.items().first { !$0.shownImg.hasPrefix("symbol:") }
        InspirationBanner(ref: piece?.shownImg ?? "symbol:lightbulb", tint: piece?.color ?? "#E6E2DA",
                                 title: "今日灵感 · " + tip.title, detail: tip.body)
    }

    // MARK: Two outfits to choose from

    @State private var pickedIndex = -1

    @State private var visibleLook: Int?
    @State private var movingLooks = false
    @State private var reviewingPieces = false

    private var choicePicker: some View {
        let plan = store.plan
        let choices = store.choices
        let valid = choices.indices.filter { store.liveChoiceItems(choices[$0], index: $0, expected: plan) != nil }
        let indices = Array(valid.prefix(2)).filter { index in
            guard let first = valid.first, index != first else { return true }
            return LegacyStylingShadowRunner.materiallyDifferent(
                choices[first].ids.compactMap { store.itemsById[$0] },
                choices[index].ids.compactMap { store.itemsById[$0] })
        }
        let current = visibleLook.flatMap { indices.contains($0) ? $0 : nil } ?? indices.first
        return VStack(alignment: .leading, spacing: 8) {
            if let current {
                HStack {
                    Text(store.eveningMode ? "明日造型" : "今日造型").font(.title.bold())
                    Spacer()
                    if indices.count > 1 {
                        Text(current == indices.first ? "01 / 02" : "02 / 02").monospacedDigit()
                    }
                }
                ScrollView(.horizontal) {
                    HStack(spacing: 16) {
                        ForEach(indices, id: \.self) { index in
                            let pieces = choices[index].ids.compactMap { store.itemsById[$0] }
                            LookCollage(items: pieces)
                                .accessibilityIdentifier(index == current ? "current-look" : "next-look")
                                .containerRelativeFrame(.horizontal) { width, _ in
                                    indices.count > 1 ? width * 0.86 : width
                                }
                                .rotationEffect(.degrees(index == current ? 0 : 4))
                                .id(index)
                        }
                    }.scrollTargetLayout()
                }
                .scrollIndicators(.hidden)
                .scrollTargetBehavior(.viewAligned)
                .scrollPosition(id: $visibleLook, anchor: .center)
                .onScrollPhaseChange { _, phase in movingLooks = phase != .idle }
                .onChange(of: choices.map(\.ids)) { _, ids in
                    if let visibleLook, !ids.indices.contains(visibleLook) { self.visibleLook = nil }
                    swapChoiceIndex = nil
                }
                .onChange(of: current) { reviewingPieces = false; swapChoiceIndex = nil }
                .onChange(of: store.displayKey) { visibleLook = nil; reviewingPieces = false; movingLooks = false }
                let choice = choices[current]
                if let travel = choice.pack?.travel, !travel.isEmpty { Text(travel).font(.subheadline) }
                if choice.styleRelaxed == true { Text("风格已放宽").font(.subheadline) }
                HStack(spacing: 16) {
                    Button("选择这套") {
                        guard store.liveChoiceItems(choice, index: current, expected: plan) != nil else { return }
                        pickedIndex = current
                        store.pickChoice(current)
                    }
                    .accessibilityLabel("只选定，不画图")
                    .buttonStyle(PrimaryButtonStyle())
                    Button("换一批") { runDress(auto: plan?.source == "auto") }
                        .frame(minHeight: 48)
                }
                .disabled(movingLooks || generatingTomorrow || tryOnLoadingChoice != nil)
                DisclosureGroup("查看单品与换件", isExpanded: $reviewingPieces) {
                    eveningChoiceCard(choice, index: current)
                }
                .frame(minHeight: 48)
                .disabled(movingLooks || generatingTomorrow)
                if let gap = store.gapSuggestion {
                    NavigationLink {
                        ScrollView { GapDetail(s: gap).padding(16) }.navigationTitle("缺件建议")
                    } label: {
                        InspirationBanner(ref: gap.item.img, tint: gap.item.color, title: gap.item.name, detail: gap.why)
                    }.buttonStyle(.plain)
                }
            } else {
                Text("这套有单品已不可用，请在上方重新搭配。")
                    .font(.subheadline).foregroundStyle(Palette.secondary)
            }
        }
        .onDisappear { movingLooks = false; reviewingPieces = false; visibleLook = nil }
        .sensoryFeedback(.selection, trigger: pickedIndex)
    }

    private func eveningChoiceCard(_ choice: Curation, index: Int) -> some View {
        let plan = store.plan
        let lockedId = plan?.lockedItemId
        let outfit = choice.ids.compactMap { store.itemsById[$0] }
        let decidedAcc = Set(choice.pack?.accIds ?? [])
        let main = outfit.filter { !decidedAcc.contains($0.id) }
        let sortedIds = choice.ids.sorted().joined(separator: ",")
        let hasImage = store.choiceTryOnImage(choice) != nil
        let hasStale = !hasImage && store.state.tryOns.keys.contains { $0.hasPrefix(store.displayKey) && !$0.contains(sortedIds) }
        let isLoading = tryOnLoadingChoice == index
        return VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 6) {
                if let s = choice.anchorStyle, !s.isEmpty {
                    Text(s).font(.system(size: 12, weight: .semibold)).foregroundStyle(Palette.green).padding(.horizontal, 8).padding(.vertical, 3).background(Palette.greenTint, in: Capsule())
                }
                if choice.styleRelaxed == true {
                    Text("风格已放宽").font(.system(size: 12, weight: .medium)).foregroundStyle(Palette.secondary).padding(.horizontal, 8).padding(.vertical, 3).background(Palette.hairline.opacity(0.5), in: Capsule())
                }
                Spacer()
            }
            if let img = store.choiceTryOnImage(choice) {
                Image(uiImage: img).resizable().aspectRatio(contentMode: .fit).clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
            } else if hasStale {
                Text("当前方案需要重新生成效果图")
                    .font(.system(size: 13))
                    .foregroundStyle(Palette.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(12)
                    .background(Palette.hairline.opacity(0.35), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            }
            Text("单品")
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(Palette.ink)
            ForEach(main) { item in
                HStack(spacing: 10) {
                    RefImage(ref: item.shownImg, tint: item.color).frame(width: 44, height: 54).clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                    VStack(alignment: .leading, spacing: 2) {
                        Text(item.name).font(.system(size: 14, weight: .medium)).foregroundStyle(Palette.ink).lineLimit(1)
                        HStack(spacing: 6) {
                            Text(item.slot.label).font(.system(size: 12)).foregroundStyle(Palette.secondary)
                            AirBadge(item: item)
                        }
                    }
                    Spacer()
                    if item.id != lockedId {
                        ItemQuickMenu(item: item, choiceIndex: index, onResult: { msg in withAnimation(.smooth) { toast = msg } }, onDetail: { detailId = item.id })
                    }
                    if item.id == lockedId {
                        Label("锁定", systemImage: "lock.fill").font(.system(size: 12)).foregroundStyle(Palette.secondary)
                    } else if Slot.swappable.contains(item.slot) || item.slot == .acc {
                        Button("换一件") {
                            withAnimation(.snappy) {
                                if swapChoiceIndex == index && swapChoiceSlot == item.slot { swapChoiceIndex = nil } else { swapChoiceIndex = index; swapChoiceSlot = item.slot }
                            }
                        }
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(Palette.green)
                    }
                }
                if swapChoiceIndex == index && swapChoiceSlot == item.slot && item.slot != .acc {
                    let cands = store.choiceSwapCandidates(choiceIndex: index, slot: item.slot)
                    if cands.isEmpty {
                        Text("没有更合适的同品类备选")
                            .font(.system(size: 13))
                            .foregroundStyle(Palette.secondary)
                    } else {
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 10) {
                                ForEach(cands) { cand in
                                    Button {
                                        withAnimation(.smooth) { store.applyChoiceSwap(choiceIndex: index, slot: item.slot, newId: cand.id); swapChoiceIndex = nil }
                                    } label: {
                                        VStack(alignment: .leading, spacing: 4) {
                                            RefImage(ref: cand.shownImg, tint: cand.color).frame(width: 70, height: 88).clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                                            Text(cand.name).font(.system(size: 12)).foregroundStyle(Palette.ink).lineLimit(1)
                                        }
                                    }
                                    .buttonStyle(PressableStyle())
                                }
                            }
                        }
                    }
                }
            }
            if let wear = choice.wear, !wear.isEmpty { Text(wear) }
            DisclosureGroup("搭配依据") { Text(choice.reason) }
            if let pack = choice.pack {
                AccPackCard(pack: pack, choiceIndex: index)
            }
            // 任务三：只有点这个按钮才画上身图；画完再选定这套。
            Button {
                guard tryOnLoadingChoice == nil,
                      store.liveChoiceItems(choice, index: index, expected: plan) == outfit else { return }
                if store.tryOnReady && !hasImage {
                    tryOnLoadingChoice = index
                    Task {
                        let valid = await store.generateChoiceTryOn(choice, index: index, expected: plan)
                        tryOnLoadingChoice = nil
                        guard valid, store.liveChoiceItems(choice, index: index, expected: plan) == outfit else {
                            toast = "搭配或资料已变化，请重新选择"
                            return
                        }
                        withAnimation(.smooth) { pickedIndex = index; store.pickChoice(index) }
                        if store.choiceTryOnImage(choice) == nil { toast = "上身图没生成出来，已先帮你选定这套，可在下方重试" }
                    }
                } else {
                    withAnimation(.smooth) { pickedIndex = index; store.pickChoice(index) }
                    if !store.tryOnReady { toast = "已选定。补一张本人照片后就能生成上身图" }
                }
            } label: {
                Text(hasImage ? "选用已生成的上身图" : "选定并生成上身图")
            }
            .buttonStyle(PrimaryButtonStyle())
            .disabled(tryOnLoadingChoice != nil || (!store.tryOnReady && !hasImage))
            if !store.tryOnReady {
                Text("补充本人照片并授权后可试穿。").font(.subheadline)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .card(padding: 14)
        .overlay {
            if isLoading {
                ZStack {
                    Color.black.opacity(0.35).clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                    VStack(spacing: 12) {
                        ProgressView().tint(.white).scaleEffect(1.4)
                        Text("AI 正在为您试穿...")
                            .font(.system(size: 17, weight: .semibold)).foregroundStyle(.white)
                        Text("读取身材特征 → 搭配上身 → 渲染效果图")
                            .font(.system(size: 13)).foregroundStyle(.white.opacity(0.85))
                    }
                    .padding(20)
                }
            }
        }
    }

    private func choiceCard(_ choice: Curation, index: Int) -> some View {
        let map = store.itemsById
        let outfit = choice.ids.compactMap { map[$0] }
        let order: [Slot] = [.outer, .top, .bottom, .shoes, .bag, .acc]
        let main = outfit.filter { $0.slot != .acc }
            .sorted { (order.firstIndex(of: $0.slot) ?? 0) < (order.firstIndex(of: $1.slot) ?? 0) }
        let extras = outfit.filter { $0.slot == .acc }
        return Button {
            pickedIndex = index
            withAnimation(.smooth) { store.pickChoice(index) }
        } label: {
            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 8) {
                    ForEach(main.prefix(5)) { item in
                        RefImage(ref: item.shownImg, tint: item.color)
                            .aspectRatio(4 / 5, contentMode: .fit)
                            .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                            .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(Palette.hairline))
                    }
                }
                Text(main.map(\.name).joined(separator: " · ") + (extras.isEmpty ? "" : " · " + extras.map(\.name).joined(separator: "、")))
                    .font(.system(size: 13))
                    .foregroundStyle(Palette.secondary)
                    .lineLimit(2)
                    .multilineTextAlignment(.leading)
                if let style = choice.anchorStyle, !style.isEmpty {
                    HStack(spacing: 6) {
                        Text(style)
                            .font(.system(size: 11, weight: .medium))
                            .foregroundStyle(Palette.green)
                            .padding(.horizontal, 7)
                            .padding(.vertical, 2)
                            .background(Palette.greenTint, in: Capsule())
                    }
                }
                if let ref = choice.reference, !ref.isEmpty {
                    Text("参考 · " + ref)
                        .font(.system(size: 12))
                        .foregroundStyle(Palette.secondary)
                        .lineLimit(1)
                }
                if let fusion = choice.fusion, !fusion.isEmpty {
                    Text(fusion)
                        .font(.system(size: 12))
                        .foregroundStyle(Palette.secondary)
                        .lineLimit(1)
                }
                Text(choice.highlight ?? choice.reason)
                    .font(.system(size: 15))
                    .foregroundStyle(Palette.ink)
                    .lineLimit(4)
                    .multilineTextAlignment(.leading)
                    .fixedSize(horizontal: false, vertical: true)
                HStack {
                    Spacer()
                    Text("穿这套")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(Palette.green)
                        .padding(.horizontal, 16)
                        .frame(height: 34)
                        .overlay(Capsule().strokeBorder(Palette.green))
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .card(padding: 14)
        }
        .buttonStyle(PressableStyle())
        .accessibilityLabel("穿这套：" + main.map(\.name).joined(separator: "、"))
    }

    private var composingCard: some View {
        HStack(spacing: 12) {
            ProgressView().tint(Palette.green)
            Text(store.eveningMode ? "正在按五步搭明天的几套" : "正在按五步搭今天的几套")
                .font(.system(size: 15, weight: .medium))
                .foregroundStyle(Palette.ink)
            Spacer()
        }
        .frame(maxWidth: .infinity, minHeight: 120)
        .card(padding: 20)
    }

    // MARK: Scene and intent (9.0 step 1)

    private func dayChips(_ plan: DayPlan) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 6) {
                    ForEach(Occasion.allCases) { o in
                        dayChip(o.rawValue, on: plan.occasion == o) {
                            withAnimation(.smooth) { store.setOccasion(o) }
                        }
                    }
                }
            }
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 6) {
                    Text("今天想")
                        .font(.system(size: 12))
                        .foregroundStyle(Palette.secondary)
                    ForEach(DayIntent.allCases) { i in
                        dayChip(i.rawValue, on: plan.intent == i, faint: plan.intent == nil && plan.effectiveIntent == i) {
                            withAnimation(.smooth) { store.setIntent(i) }
                        }
                    }
                }
            }
        }
        .sensoryFeedback(.selection, trigger: "\(plan.occasion.rawValue)\(plan.intent?.rawValue ?? "")")
    }

    private func dayChip(_ title: String, on: Bool, faint: Bool = false, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 13, weight: on ? .semibold : .regular))
                .foregroundStyle(on ? Color.white : (faint ? Palette.green : Palette.ink))
                .padding(.horizontal, 12)
                .frame(height: 30)
                .background(on ? Palette.green : (faint ? Palette.greenTint : Palette.hairline.opacity(0.5)), in: Capsule())
        }
        .buttonStyle(PressableStyle())
        .accessibilityAddTraits(on ? .isSelected : [])
    }

    // MARK: Header

    private var header: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline) {
                Picker("穿搭日期", selection: Binding(get: { store.displayKey }, set: { store.selectedHomeDay = $0 })) {
                    Text("今日").tag(store.todayKey)
                    Text("明日").tag(DateKey.string(DateKey.tomorrow))
                }
                .pickerStyle(.segmented)
                .disabled(generatingTomorrow || tryOnLoadingChoice != nil)
            }
            if store.eveningMode {
                HStack(alignment: .firstTextBaseline) {
                    Text(DateKey.headline(store.displayDate))
                        .font(.system(size: 14))
                        .foregroundStyle(Palette.secondary)
                    Spacer()
                    if let today = store.state.plans[store.todayKey] {
                        Button(today.worn ? "今天穿的：已记录" : "今天穿的：记一下") { showWorn = true }
                            .font(.system(size: 13))
                            .foregroundStyle(Palette.green)
                    }
                }
            }
        }
        .padding(.top, 12)
    }

    /// Evening: yesterday's — today's — outfit can still be recorded for the journal.
    private var wornSheet: some View {
        let plan = store.state.plans[store.todayKey]
        let outfit = plan.map { store.items($0) } ?? []
        return VStack(alignment: .leading, spacing: 18) {
            Text("今天穿的")
                .font(.serif(20))
                .foregroundStyle(Palette.ink)
            if outfit.isEmpty {
                Text("今天没有配好的穿搭")
                    .font(.system(size: 15))
                    .foregroundStyle(Palette.secondary)
            } else {
                HStack(spacing: 8) {
                    ForEach(outfit.filter { $0.slot != .acc }.prefix(4)) { item in
                        RefImage(ref: item.shownImg, tint: item.color)
                            .aspectRatio(1, contentMode: .fit)
                            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                            .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(Palette.hairline))
                    }
                }
            }
            Button {
                if let plan { store.toggleWear(plan.date) }
                showWorn = false
            } label: {
                Text(plan?.worn == true ? "撤销今天的穿着记录" : "记下了")
            }
            .buttonStyle(PrimaryButtonStyle())
            .disabled(outfit.isEmpty && plan?.worn != true)
        }
        .padding(20)
        .presentationDetents([.medium])
        .presentationBackground(Palette.canvas)
    }

    private var emptyState: some View {
        let o = store.owned.filter { !$0.isUnderlayerOnly }
        let missing: String = {
            if !o.contains(where: { $0.slot == .top }) && !o.contains(where: { $0.slot == .bottom }) { return "上装和下装" }
            if !o.contains(where: { $0.slot == .top }) { return "上装" }
            return "下装"
        }()
        return VStack(alignment: .leading, spacing: 10) {
            Image(systemName: "hanger")
                .font(.system(size: 28, weight: .light))
                .foregroundStyle(Palette.green)
            Text("还缺\(missing)")
                .font(.serif(22))
                .foregroundStyle(Palette.ink)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .card(padding: 20)
    }

    // MARK: Hero

    @ViewBuilder
    private func hero(items: [Item], plan: DayPlan) -> some View {
        let key = store.tryOnKey(items.map(\.id))
        if store.tryOnReady {
            TryOnFrame(key: key, items: items, occasion: plan.occasion, auto: false) {
                FlatLay(items: items)
            }
            .overlay(alignment: .bottomLeading) {
                if store.state.tryOns[key] != nil {
                    Button {
                        share = store.sharePoster().map(PosterShare.init)
                    } label: {
                        Image(systemName: "square.and.arrow.up")
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundStyle(Palette.ink)
                            .frame(width: 50, height: 50)
                            .background(Palette.canvas, in: Circle())
                            .overlay(Circle().strokeBorder(Palette.hairline))
                    }
                    .buttonStyle(PressableStyle())
                    .padding(12)
                    .accessibilityLabel("分享这张穿搭")
                }
            }
            .overlay(alignment: .bottomTrailing) {
                if store.state.tryOns[key] != nil {
                    Button { showSpin = true } label: {
                        Text("360°")
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(Palette.ink)
                            .frame(width: 50, height: 50)
                            .background(Palette.canvas, in: Circle())
                            .overlay(Circle().strokeBorder(Palette.hairline))
                    }
                    .buttonStyle(PressableStyle())
                    .padding(12)
                    .accessibilityLabel("360° 看一圈")
                }
            }
        } else {
            FlatLay(items: items)
        }
    }

    private func pieces(_ items: [Item], plan: DayPlan) -> some View {
        HStack(alignment: .top, spacing: 8) {
            ForEach(items.filter { $0.slot != .acc }.prefix(5)) { item in
                VStack(alignment: .leading, spacing: 4) {
                    Button { detailId = item.id } label: {
                        RefImage(ref: item.shownImg, tint: item.color)
                            .aspectRatio(1, contentMode: .fit)
                            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                            .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(Palette.hairline))
                    }
                    .buttonStyle(PressableStyle())
                    .accessibilityLabel(item.name)
                    .overlay(alignment: .topTrailing) {
                        if !plan.worn {
                            ItemQuickMenu(item: item, onResult: { msg in withAnimation(.smooth) { toast = msg } }, onDetail: { detailId = item.id })
                                .background(.ultraThinMaterial, in: Circle())
                                .scaleEffect(0.8)
                        }
                    }
                    Text(item.name)
                        .font(.system(size: 11))
                        .foregroundStyle(Palette.secondary)
                        .lineLimit(1)
                    if DirtEngine.needsAir(item) {
                        Text("💨 通风").font(.system(size: 10)).foregroundStyle(Palette.secondary)
                    }
                }
                .frame(maxWidth: .infinity)
            }
        }
    }

    // MARK: Reason

    private func reasonBlock(plan: DayPlan) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Group {
                if store.isCurating {
                    ProgressView().controlSize(.small).padding(.vertical, 4)
                } else if let curation = store.curation {
                    VStack(alignment: .leading, spacing: 8) {
                        Text(curation.reason)
                    }
                } else {
                    Text(Copywriter.reason(outfit: store.items(), occasion: plan.occasion, city: store.displayCity, lucky: store.lucky).why)
                }
            }
            .font(.system(size: 16))
            .foregroundStyle(Palette.ink)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .animation(.smooth, value: store.isCurating)
    }

    // MARK: Trip

    private var tripInput: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 15))
                    .foregroundStyle(Palette.secondary)
                TextField(store.eveningMode ? "明天想去哪？" : "今天要去哪儿？", text: $tripText)
                    .font(.system(size: 15))
                    .focused($inputFocused)
                    .submitLabel(.go)
                    .onSubmit(applyTrip)
                if store.tripBusy {
                    ProgressView().controlSize(.small)
                } else if !tripText.isEmpty {
                    Button(action: applyTrip) {
                        Image(systemName: "arrow.up.circle.fill")
                            .font(.system(size: 24))
                            .foregroundStyle(Palette.green)
                    }
                    .accessibilityLabel("按这个另配一套")
                }
            }
            .padding(.horizontal, 16)
            .frame(height: 48)
            .background(Palette.surface, in: Capsule())
            .overlay(Capsule().strokeBorder(Palette.hairline))

            favoriteRow
        }
    }

    private var favoriteRow: some View {
        let fav = store.plan?.favoriteItemId.flatMap { store.itemsById[$0] }
        return HStack(spacing: 8) {
            Image(systemName: fav == nil ? "heart" : "heart.fill")
                .font(.system(size: 14))
                .foregroundStyle(fav == nil ? Palette.secondary : Palette.green)
            Text(store.eveningMode ? "明天有特别想穿的吗？" : "今天有特别想穿的吗？")
                .font(.system(size: 14))
                .foregroundStyle(Palette.secondary)
            if let fav {
                Text(fav.name)
                    .font(.system(size: 14, weight: .medium))
                    .foregroundStyle(Palette.ink)
                    .lineLimit(1)
            }
            Spacer(minLength: 8)
            Button {
                if fav != nil { store.setFavoriteItem(nil) } else { showFavorite = true }
            } label: {
                Text(fav == nil ? "选一件" : "不穿了")
                    .font(.system(size: 14, weight: .medium))
                    .foregroundStyle(Palette.ink)
                    .padding(.horizontal, 14)
                    .frame(height: 32)
                    .background(Palette.surface, in: Capsule())
                    .overlay(Capsule().strokeBorder(Palette.hairline))
            }
            .buttonStyle(PressableStyle())
        }
    }

    private func applyTrip() {
        let text = tripText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, !store.tripBusy else { return }
        inputFocused = false
        Task {
            await store.applyTrip(text)
            // Only clear if the user didn't type something new while it was running.
            if tripText.trimmingCharacters(in: .whitespacesAndNewlines) == text { tripText = "" }
        }
    }

    private func tripCard(_ trip: TripPlan) -> some View {
        let map = store.itemsById
        let outfit = trip.itemIds.compactMap { map[$0] }
        let key = store.tryOnKey(trip.itemIds, date: store.state.plans[store.displayKey]?.date, trip: true)
        return VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .firstTextBaseline) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(trip.text)
                        .font(.serif(18))
                        .foregroundStyle(Palette.ink)
                    Text(trip.weatherLine)
                        .font(.system(size: 13))
                        .foregroundStyle(Palette.secondary)
                }
                Spacer()
                Button {
                    withAnimation(.smooth) { store.clearTrip() }
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(Palette.secondary)
                        .frame(width: 30, height: 30)
                }
                .accessibilityLabel("去掉这一套")
            }

            if outfit.isEmpty {
                Text("衣橱里还配不出这一套")
                    .font(.system(size: 15))
                    .foregroundStyle(Palette.ink)
            } else {
                if store.tryOnReady {
                    TryOnFrame(key: key, items: outfit, occasion: trip.occasion, auto: false) {
                        FlatLay(items: outfit)
                    }
                } else {
                    FlatLay(items: outfit)
                }
                if !trip.note.isEmpty {
                    Text(trip.note)
                        .font(.system(size: 15))
                        .foregroundStyle(Palette.ink)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
        .card(padding: 16)
    }

    // MARK: Makeup / hair / accessories

    private var finishingBar: some View {
        HStack(spacing: 0) {
            ForEach(FinishingKind.allCases) { kind in
                Button { finishing = kind } label: {
                    Text(kind.label)
                        .font(.system(size: 15, weight: .medium))
                        .foregroundStyle(Palette.ink)
                        .frame(maxWidth: .infinity)
                        .frame(height: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(PressableStyle())
                if kind != FinishingKind.allCases.last {
                    Rectangle().fill(Palette.hairline).frame(width: 1, height: 18)
                }
            }
        }
        .background(Palette.surface, in: Capsule())
        .overlay(Capsule().strokeBorder(Palette.hairline))
        .overlay(alignment: .topTrailing) {
            if store.isStyling { ProgressView().controlSize(.mini).offset(x: -6, y: -6) }
        }
    }

    /// 8.0: the day's hair and makeup close-ups, drawn with the try-on; tap for the full sheet.
    @ViewBuilder
    private var finishingShots: some View {
        let kinds: [FinishingKind] = store.state.profile.finishing.contains("makeup") ? [.hair, .makeup] : [.hair]
        if store.tryOnReady && store.dailyStyle.byAI {
            HStack(spacing: 10) {
                ForEach(kinds) { kind in
                    let raw = kind == .hair ? "hair" : "makeup"
                    let key = store.closeupKey(raw)
                    Button { finishing = kind } label: {
                        HStack(spacing: 10) {
                            Group {
                                if let ref = store.state.closeups[key] {
                                    RefImage(ref: ref)
                                } else if store.generatingTryOns.contains(key) {
                                    Palette.canvas.overlay { ProgressView().controlSize(.small).tint(Palette.green) }
                                } else {
                                    Palette.canvas.overlay {
                                        Image(systemName: kind == .hair ? "comb" : "paintbrush.pointed")
                                            .foregroundStyle(Palette.secondary)
                                    }
                                }
                            }
                            .frame(width: 52, height: 64)
                            .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                            Text(kind == .hair ? store.dailyStyle.hair : store.dailyStyle.makeup)
                                .font(.system(size: 13))
                                .foregroundStyle(Palette.ink)
                                .lineLimit(3)
                                .multilineTextAlignment(.leading)
                            Spacer(minLength: 0)
                        }
                        .padding(8)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(Palette.surface, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(Palette.hairline))
                    }
                    .buttonStyle(PressableStyle())
                }
            }
            .animation(.smooth, value: store.state.closeups.count)
        }
    }

    // MARK: "换个感觉"

    private var refreshCard: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("想不想换个感觉？")
                .font(.serif(20))
                .foregroundStyle(Palette.ink)
            Text("只用你现有的衣服，试三个新方向。")
                .font(.system(size: 14))
                .foregroundStyle(Palette.secondary)
            HStack(spacing: 12) {
                Button("看看") { showDirections = true }
                    .buttonStyle(OutlineButtonStyle())
                Button {
                    withAnimation(.smooth) { store.declineRefresh() }
                } label: {
                    Text("先不用")
                        .font(.system(size: 15, weight: .medium))
                        .foregroundStyle(Palette.secondary)
                        .frame(maxWidth: .infinity, minHeight: 52)
                }
                .buttonStyle(PressableStyle())
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .card(padding: 16)
        .onAppear { store.markRefreshOffered() }
    }

    // MARK: Wardrobe strip

    private func wardrobeStrip(plan: DayPlan) -> some View {
        let current = store.items()
        let slots = Slot.swappable.filter { s in current.contains { $0.slot == s } || !store.swapCandidates(s).isEmpty }
        let slot = slots.contains(swapSlot) ? swapSlot : (slots.first ?? .top)
        let currentPiece = current.first { $0.slot == slot }
        let options = (currentPiece.map { [$0] } ?? []) + store.swapCandidates(slot)

        return VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 12) {
                Button {
                    withAnimation(.snappy) { showSwap.toggle() }
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: "arrow.left.arrow.right")
                            .font(.system(size: 12, weight: .medium))
                        Text("换一件")
                            .font(.system(size: 14, weight: .medium))
                        Image(systemName: "chevron.down")
                            .font(.system(size: 10, weight: .semibold))
                            .rotationEffect(.degrees(showSwap ? 180 : 0))
                    }
                    .foregroundStyle(Palette.ink)
                    .padding(.horizontal, 14)
                    .frame(height: 36)
                    .background(Palette.surface, in: Capsule())
                    .overlay(Capsule().strokeBorder(Palette.hairline))
                }
                .buttonStyle(PressableStyle())
                .sensoryFeedback(.selection, trigger: showSwap)
                .accessibilityLabel(showSwap ? "收起换一件" : "换一件")
                Spacer()
                if !plan.overrides.isEmpty {
                    Button("还原") { withAnimation(.smooth) { store.revertSwaps() } }
                        .font(.system(size: 14))
                        .foregroundStyle(Palette.secondary)
                }
            }

            if showSwap {
            swapPicker(slots: slots, slot: slot, currentPiece: currentPiece, options: options, plan: plan)
                .transition(.opacity.combined(with: .move(edge: .top)))
            }
        }
    }

    private func swapPicker(slots: [Slot], slot: Slot, currentPiece: Item?, options: [Item], plan: DayPlan) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(slots, id: \.self) { s in
                        ChoiceChip(label: s.label, on: s == slot) { withAnimation(.snappy) { swapSlot = s } }
                    }
                }
            }

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 10) {
                    ForEach(options) { item in
                        let on = item.id == currentPiece?.id
                        Button {
                            guard !on else { return }
                            withAnimation(.smooth) { store.swap(slot, to: item.id) }
                        } label: {
                            VStack(alignment: .leading, spacing: 6) {
                                RefImage(ref: item.shownImg, tint: item.color)
                                    .frame(width: 84, height: 104)
                                    .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                                    .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous)
                                        .strokeBorder(on ? Palette.green : Palette.hairline, lineWidth: on ? 2 : 1))
                                Text(item.name)
                                    .font(.system(size: 12, weight: on ? .semibold : .regular))
                                    .foregroundStyle(on ? Palette.ink : Palette.secondary)
                                    .lineLimit(1)
                                    .frame(width: 84, alignment: .leading)
                            }
                        }
                        .buttonStyle(PressableStyle())
                        .accessibilityAddTraits(on ? .isSelected : [])
                    }
                }
                .padding(.vertical, 2)
            }
            .sensoryFeedback(.selection, trigger: plan.overrides)
        }
    }

    // MARK: 今天读一点

    private var readSection: some View {
        let tip = store.todayTip
        let more = store.moreTips
        return VStack(alignment: .leading, spacing: 12) {
            SectionTitle(text: "今天读一点")
            Button { openTip = tip } label: {
                HStack(alignment: .center, spacing: 14) {
                    TipDots(colors: tip.colors, size: 30)
                    VStack(alignment: .leading, spacing: 4) {
                        Text(tip.title)
                            .font(.serif(17))
                            .foregroundStyle(Palette.ink)
                            .multilineTextAlignment(.leading)
                        Text(tip.summary)
                            .font(.system(size: 13))
                            .foregroundStyle(Palette.secondary)
                            .lineLimit(2)
                            .multilineTextAlignment(.leading)
                    }
                    Spacer(minLength: 0)
                    Image(systemName: "chevron.right")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(Palette.secondary)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .card(padding: 16)
            }
            .buttonStyle(PressableStyle())

            if !more.isEmpty {
                HStack(alignment: .top, spacing: 8) {
                    ForEach(more) { t in
                        Button { openTip = t } label: {
                            VStack(alignment: .leading, spacing: 8) {
                                TipDots(colors: t.colors, size: 18)
                                Text(t.title)
                                    .font(.system(size: 13, weight: .medium))
                                    .foregroundStyle(Palette.ink)
                                    .lineLimit(2)
                                    .multilineTextAlignment(.leading)
                                Spacer(minLength: 0)
                            }
                            .frame(maxWidth: .infinity, minHeight: 84, alignment: .topLeading)
                            .card(padding: 12)
                        }
                        .buttonStyle(PressableStyle())
                    }
                }
            }
        }
        .onAppear { store.markTipShown() }
    }
}

struct TipDots: View {
    let colors: [String]
    var size: CGFloat
    var body: some View {
        HStack(spacing: -size * 0.3) {
            ForEach(Array(colors.prefix(2).enumerated()), id: \.offset) { _, hex in
                Circle()
                    .fill(Color(hexString: hex))
                    .frame(width: size, height: size)
                    .overlay(Circle().strokeBorder(Palette.canvas, lineWidth: 1.5))
            }
        }
        .accessibilityHidden(true)
    }
}

/// Share poster handed to the system share sheet (WeChat and friends).
struct PosterShare: Identifiable {
    let id = UUID()
    let url: URL
}

struct ActivityShare: UIViewControllerRepresentable {
    let url: URL

    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: [url], applicationActivities: nil)
    }

    func updateUIViewController(_ uiViewController: UIActivityViewController, context: Context) {}
}

/// Pick one piece the day's outfit should be built around.
struct FavoriteSheet: View {
    @Environment(SofuStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    let onPick: (String) -> Void
    @State private var query = ""

    private var picks: [Item] {
        let q = query.trimmingCharacters(in: .whitespaces)
        return store.owned
            .filter { [.outer, .top, .bottom, .shoes].contains($0.slot) }
            .filter { q.isEmpty || $0.name.localizedCaseInsensitiveContains(q) || ($0.styleName ?? "").localizedCaseInsensitiveContains(q) }
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                LazyVGrid(columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)], spacing: 12) {
                    ForEach(picks) { item in
                        Button {
                            onPick(item.id)
                            dismiss()
                        } label: {
                            VStack(alignment: .leading, spacing: 6) {
                                RefImage(ref: item.shownImg, tint: item.color)
                                    .aspectRatio(4 / 5, contentMode: .fit)
                                    .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                                    .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(Palette.hairline))
                                Text(item.name)
                                    .font(.system(size: 13))
                                    .foregroundStyle(Palette.ink)
                                    .lineLimit(1)
                            }
                        }
                        .buttonStyle(PressableStyle())
                    }
                }
                .padding(.horizontal, Layout.margin)
                .padding(.bottom, 28)
            }
            .background(Palette.canvas)
            .navigationTitle("特别想穿的")
            .navigationBarTitleDisplayMode(.inline)
            .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .always), prompt: "找一件")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("不用") { dismiss() }
                }
            }
        }
        .presentationDetents([.large])
        .presentationBackground(Palette.canvas)
    }
}

/// The try-on image for one outfit: shows it when cached, a soft loading state while it renders,
/// and a “看上身” button when it has not been made yet.
struct TryOnFrame<Fallback: View>: View {
    @Environment(SofuStore.self) private var store
    let key: String
    let items: [Item]
    let occasion: Occasion
    /// The main outfit renders on its own; swaps and extra outfits wait for a tap.
    let auto: Bool
    @ViewBuilder let fallback: () -> Fallback

    var body: some View {
        Group {
            if let ref = store.state.tryOns[key] {
                RefImage(ref: ref)
                    .frame(maxWidth: .infinity)
                    .aspectRatio(3 / 4, contentMode: .fit)
                    .clipShape(RoundedRectangle(cornerRadius: Layout.radius, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: Layout.radius, style: .continuous).strokeBorder(Palette.hairline))
                    .overlay(alignment: .bottomLeading) { AIBadge().padding(10) }
                    .transition(.opacity)
            } else if store.generatingTryOns.contains(key) {
                Palette.surface
                    .aspectRatio(3 / 4, contentMode: .fit)
                    .overlay { fallback().opacity(0.35).padding(12).allowsHitTesting(false) }
                    .overlay {
                        VStack(spacing: 10) {
                            ProgressView().tint(Palette.green)
                            Text("正在生成上身图")
                                .font(.system(size: 14, weight: .medium))
                                .foregroundStyle(Palette.ink)
                        }
                        .padding(.horizontal, 16)
                        .padding(.vertical, 12)
                        .background(Palette.canvas.opacity(0.92), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                    }
                    .clipShape(RoundedRectangle(cornerRadius: Layout.radius, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: Layout.radius, style: .continuous).strokeBorder(Palette.hairline))
            } else {
                VStack(alignment: .leading, spacing: 10) {
                    fallback()
                    Button {
                        Task { await store.generateTryOn(items: items, key: key, occasion: occasion) }
                    } label: {
                        Label(store.tryOnFailed.contains(key) ? "没生成出来，再试一次" : "看上身", systemImage: "person.crop.rectangle")
                    }
                    .buttonStyle(OutlineButtonStyle())
                }
            }
        }
        .animation(.smooth, value: store.generatingTryOns.contains(key))
        .task(id: key) {
            guard auto else { return }
            await store.autoTryOnIfNeeded()
        }
    }
}

/// The real pieces laid out on the page.
struct FlatLay: View {
    let items: [Item]

    var body: some View {
        let main = items.filter { $0.slot != .acc }
        let extras = items.filter { $0.slot == .acc }
        VStack(alignment: .leading, spacing: 10) {
            LazyVGrid(columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)], spacing: 10) {
                ForEach(main) { item in
                    VStack(alignment: .leading, spacing: 6) {
                        RefImage(ref: item.shownImg, tint: item.color)
                            .aspectRatio(4 / 5, contentMode: .fit)
                            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                            .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(Palette.hairline, lineWidth: 1))
                        Text(item.name)
                            .font(.system(size: 13))
                            .foregroundStyle(Palette.ink)
                            .lineLimit(1)
                    }
                }
            }
            if !extras.isEmpty {
                Text("加上 " + extras.map(\.name).joined(separator: "、"))
                    .font(.system(size: 13))
                    .foregroundStyle(Palette.secondary)
            }
        }
        .id(main.map(\.id).joined())
        .transition(.opacity)
    }
}

private struct LookCollage: View {
    let items: [Item]

    var body: some View {
        let major = items.filter { $0.slot != .acc && $0.slot != .bag && $0.slot != .shoes }
        let details = items.filter { $0.slot == .acc || $0.slot == .bag || $0.slot == .shoes }
        Palette.surface.aspectRatio(1.05, contentMode: .fit)
            .overlay {
                GeometryReader { geo in
                    let w = geo.size.width
                    let h = geo.size.height
                    ForEach(Array(major.enumerated()), id: \.element.id) { i, item in
                        let x = CGFloat(i) / CGFloat(max(1, major.count - 1))
                        RefImage(ref: item.shownImg, tint: item.color)
                            .frame(width: w * 0.43, height: h * 0.58)
                            .clipShape(RoundedRectangle(cornerRadius: 8))
                            .rotationEffect(.degrees(Double(x * 10 - 5)))
                            .position(x: w * (major.count == 1 ? 0.5 : 0.25 + x * 0.50), y: h * (0.34 + x * 0.09))
                    }
                    HStack(spacing: 8) {
                        ForEach(details) { item in
                            RefImage(ref: item.shownImg, tint: item.color)
                                .aspectRatio(1, contentMode: .fit)
                                .clipShape(RoundedRectangle(cornerRadius: 8))
                        }
                    }
                    .frame(width: w * 0.9, height: h * 0.23)
                    .position(x: w * 0.5, y: h * 0.84)
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: 16))
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(items.map(\.name).joined(separator: "、"))
    }
}

private struct InspirationBanner: View {
    let ref: String
    let tint: String
    let title: String
    let detail: String

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title).font(.headline)
            Text(detail).font(.subheadline)
        }
        .foregroundStyle(Palette.ink)
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.regularMaterial)
        .padding(.top, 80)
        .background { RefImage(ref: ref, tint: tint) }
        .clipShape(RoundedRectangle(cornerRadius: 16))
    }
}
