import SwiftUI
import PhotosUI

/// Navigation targets inside 图鉴.
enum JournalRoute: Hashable {
    case day(String)
    case plan(String)
    case trip(String, String)
}

struct JournalView: View {
    @Environment(SofuStore.self) private var store
    @State private var capture = false
    @State private var captureFailed = false
    @State private var month: Date = .now
    @State private var path: [JournalRoute] = []
    @State private var tripDate: String?
    @State private var addingDate: Date?

    private var cal: Calendar {
        var c = Calendar(identifier: .gregorian)
        c.firstWeekday = 2
        return c
    }

    var body: some View {
        NavigationStack(path: $path) {
            ScrollView {
                VStack(alignment: .leading, spacing: 26) {
                    calendar
                    Button {
                        if store.journalEntry(store.todayKey) == nil { capture = true }
                        else { path.append(.day(store.todayKey)) }
                    } label: {
                        Label(store.journalEntry(store.todayKey) == nil ? "记录一下" : "查看今日记录", systemImage: "camera")
                            .frame(minHeight: 48)
                    }
                    monthlySummary
                    recent
                    Button("添加一天的安排") { addingDate = DateKey.add(1, to: DateKey.today) }
                        .buttonStyle(PrimaryButtonStyle())
                }
                .padding(.horizontal, Layout.margin)
                .padding(.top, 4)
                .padding(.bottom, 32)
                .readableColumn()
            }
            .background(Palette.canvas)
            .navigationTitle("图鉴")
            .confirmationDialog("查看这一天", isPresented: Binding(
                get: { tripDate != nil }, set: { if !$0 { tripDate = nil } }
            ), presenting: tripDate) { key in
                ForEach(store.state.packingTrips.filter { $0.dates.contains(key) }) { trip in
                    Button("行李箱 · " + trip.destination) { path.append(.trip(trip.id, key)) }
                }
                Button("查看日历安排") {
                    if let date = DateKey.date(key) { openDay(key: key, day: date) }
                }
            }
            .toolbar {
                ToolbarItemGroup(placement: .topBarTrailing) {
                    NavigationLink { JourneyView() } label: { Label("成就", systemImage: "trophy") }
                    NavigationLink { Suitcases() } label: { Label("行李箱", systemImage: "suitcase") }
                }
            }
            .toolbarTitleDisplayMode(.inlineLarge)
            .navigationDestination(for: JournalRoute.self) { route in
                switch route {
                case .trip(let id, let key):
                    if let trip = store.state.packingTrips.first(where: { $0.id == id }) {
                        PackingView(trip: trip, initialDay: key)
                    }
                case .day(let key): PastDayView(key: key)
                case .plan(let id): FuturePlanView(planId: id)
                }
            }
        }
        .fullScreenCover(isPresented: $capture) {
            CameraSheet { image in captureFailed = !store.recordToday(image) }
        }
        .alert("未能保存，请检查当天记录或重试", isPresented: $captureFailed) { Button("好") {} }
        .sheet(item: Binding(
            get: { addingDate.map { PlanDate(date: $0) } },
            set: { addingDate = $0?.date }
        )) { d in
            AddPlanSheet(initialDate: d.date) { planId in
                if let planId { path.append(.plan(planId)) }
            }
            .presentationDetents([.large])
        }
    }

    @ViewBuilder private var monthlySummary: some View {
        let owned = Set(store.state.items.filter(\.owned).map(\.id))
        let monthKey = String(DateKey.string(month).prefix(7))
        let leaders = WearSummary.counts(store.state.logs, owned: owned, through: store.todayKey, month: monthKey)
        if !leaders.isEmpty {
            VStack(alignment: .leading, spacing: 8) {
                let summary = WearSummary.progress(store.state, through: store.todayKey, vocabulary: StyleProfileEngine.styles)
                let days = summary.days.filter { $0.hasPrefix(monthKey + "-") }.count
                Text("本月记录 \(days) 天 · 穿过 \(leaders.count) 件").font(.headline)
                Text("常穿单品").font(.subheadline)
                ForEach(Array(leaders.prefix(3)), id: \.id) { row in
                    if let item = store.itemsById[row.id] {
                        HStack {
                            Thumb(ref: item.shownImg, tint: item.color, width: 48, height: 48)
                            Text(item.name)
                            Spacer()
                            Text("\(row.days) 天")
                        }
                    }
                }
            }
        }
    }

    // MARK: Calendar

    private var monthTitle: String {
        "\(cal.component(.year, from: month)) 年 \(cal.component(.month, from: month)) 月"
    }

    private var days: [Date?] {
        guard let interval = cal.dateInterval(of: .month, for: month),
              let range = cal.range(of: .day, in: .month, for: month) else { return [] }
        let weekday = cal.component(.weekday, from: interval.start)   // 1 = Sunday
        let lead = (weekday + 5) % 7                                  // Monday first
        var out: [Date?] = Array(repeating: nil, count: lead)
        for d in range { out.append(cal.date(byAdding: .day, value: d - 1, to: interval.start)) }
        while out.count % 7 != 0 { out.append(nil) }
        return out
    }

    private var calendar: some View {
        let entries = Dictionary(store.state.journal.map { ($0.date, $0) }, uniquingKeysWith: { _, b in b })
        let planned = Set(store.state.futurePlans.map(\.date)).union(store.state.packingTrips.flatMap(\.dates))
        let columns = Array(repeating: GridItem(.flexible(), spacing: 2), count: 7)
        return VStack(spacing: 10) {
            HStack {
                Text(monthTitle).font(.serif(20)).foregroundStyle(Palette.ink)
                Spacer()
                Button { shift(-1) } label: { Image(systemName: "chevron.left").frame(width: 36, height: 36) }
                    .accessibilityLabel("上个月")
                Button { shift(1) } label: { Image(systemName: "chevron.right").frame(width: 36, height: 36) }
                    .accessibilityLabel("下个月")
            }
            .foregroundStyle(Palette.ink)

            LazyVGrid(columns: columns, spacing: 6) {
                ForEach(["一", "二", "三", "四", "五", "六", "日"], id: \.self) { w in
                    Text(w).font(.system(size: 12)).foregroundStyle(Palette.secondary)
                }
                ForEach(Array(days.enumerated()), id: \.offset) { _, day in
                    if let day {
                        let key = DateKey.string(day)
                        dayCell(day, key: key, entry: entries[key], planned: planned.contains(key))
                    } else {
                        Color.clear.frame(height: 58)
                    }
                }
            }
        }
        .card(padding: 12)
        .gesture(DragGesture(minimumDistance: 30).onEnded { v in
            if v.translation.width < -40 { shift(1) }
            if v.translation.width > 40 { shift(-1) }
        })
    }

    private func dayCell(_ day: Date, key: String, entry: JournalEntry?, planned: Bool) -> some View {
        let todayKey = store.todayKey
        let isToday = key == todayKey
        let isFuture = key > todayKey
        let n = cal.component(.day, from: day)
        return Button { open(key: key, day: day) } label: {
            VStack(spacing: 3) {
                ZStack {
                    if isToday {
                        Circle().fill(Palette.green)
                        Text("\(n)").font(.system(size: 14, weight: .bold)).foregroundStyle(Palette.canvas)
                    } else if let entry, !isFuture {
                        RefImage(ref: entry.img).clipShape(Circle())
                            .overlay(Circle().strokeBorder(Palette.hairline, lineWidth: 1))
                    } else {
                        Text("\(n)")
                            .font(.system(size: 14))
                            .foregroundStyle(isFuture ? Palette.ink : Palette.secondary)
                    }
                }
                .frame(width: 34, height: 34)
                .overlay(Circle().strokeBorder(planned ? Palette.green : .clear, lineWidth: 1))

                if isFuture, let w = store.weather(on: key) {
                    HStack(spacing: 1) {
                        Image(systemName: WeatherService.symbol(w.sky)).font(.system(size: 8))
                        Text("\(w.high)°").font(.system(size: 9))
                    }
                    .foregroundStyle(Palette.secondary)
                    .frame(height: 12)
                } else if entry != nil && !isToday {
                    Text("\(n)").font(.system(size: 9)).foregroundStyle(Palette.secondary).frame(height: 12)
                } else {
                    Color.clear.frame(height: 12)
                }
                Circle()
                    .fill(planned ? Palette.green : .clear)
                    .frame(width: 4, height: 4)
            }
            .frame(maxWidth: .infinity)
            .frame(height: 58)
            .contentShape(Rectangle())
        }
        .buttonStyle(PressableStyle())
        .accessibilityLabel(DateKey.headline(day))
    }

    private func open(key: String, day: Date) {
        if store.state.packingTrips.contains(where: { $0.dates.contains(key) }) { tripDate = key }
        else { openDay(key: key, day: day) }
    }

    private func openDay(key: String, day: Date) {
        if key > store.todayKey {
            if let p = store.futurePlan(on: key) { path.append(.plan(p.id)) } else { addingDate = day }
        } else {
            path.append(.day(key))
        }
    }

    private func shift(_ n: Int) {
        if let next = cal.date(byAdding: .month, value: n, to: month) {
            withAnimation(.smooth) { month = next }
        }
    }

    // MARK: Recent

    private var recent: some View {
        let entries = store.state.journal.filter { $0.date <= store.todayKey }.sorted { $0.date > $1.date }.prefix(6)
        return VStack(alignment: .leading, spacing: 12) {
            if !entries.isEmpty {
                SectionTitle(text: "最近记录")
                LazyVGrid(columns: [GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12)], spacing: 14) {
                    ForEach(Array(entries)) { e in
                        Button { path.append(.day(e.date)) } label: {
                            VStack(alignment: .leading, spacing: 6) {
                                RefImage(ref: e.img)
                                    .aspectRatio(3 / 4, contentMode: .fit)
                                    .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                                    .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(Palette.hairline))
                                    .overlay(alignment: .bottomTrailing) {
                                        if e.id.hasPrefix("seed-") { AIBadge().padding(6) }
                                    }
                                Text(DateKey.date(e.date).map { DateKey.headline($0) } ?? e.date)
                                    .font(.system(size: 12))
                                    .foregroundStyle(Palette.secondary)
                            }
                        }
                        .buttonStyle(PressableStyle())
                    }
                }
            }
        }
    }
}

private struct PlanDate: Identifiable {
    let date: Date
    var id: Date { date }
}

// MARK: - A past day

struct PastDayView: View {
    @Environment(SofuStore.self) private var store
    let key: String
    @State private var place = ""
    @State private var showCamera = false
    @State private var showPicker = false
    @State private var showSource = false
    @State private var pick: PhotosPickerItem?
    @State private var pendingPhoto: UIImage?
    @State private var askJournal = false

    /// 保存日记照；第一次先问要不要让 AI 读这身，同意了才发。
    private func submit(_ image: UIImage) {
        if store.state.journalConsent == nil {
            pendingPhoto = image
            askJournal = true
        } else {
            store.addJournalPhoto(image, date: DateKey.date(key) ?? .now)
        }
    }

    var body: some View {
        let entry = store.journalEntry(key)
        let note = store.state.dayNotes[key]
        let log = store.state.logs.first { $0.date == key }
        let items = (log?.itemIds ?? []).compactMap { store.itemsById[$0] }
        let weather = store.weather(on: key) ?? (key == store.todayKey ? store.city : nil)
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                if let weather, !weather.isUnknown {
                    HStack(spacing: 6) {
                        Image(systemName: WeatherService.symbol(weather.sky))
                        Text("\(weather.name) · \(weather.low)–\(weather.high)° \(weather.sky)")
                    }
                    .font(.system(size: 14))
                    .foregroundStyle(Palette.secondary)
                }

                Group {
                    if let entry {
                        RefImage(ref: entry.img)
                            .overlay(alignment: .bottomTrailing) {
                                if entry.id.hasPrefix("seed-") { AIBadge().padding(10) }
                            }
                            .overlay(alignment: .topTrailing) {
                                let liked = entry.liked == true
                                Button {
                                    withAnimation(.snappy) { store.toggleJournalLike(key) }
                                } label: {
                                    Image(systemName: liked ? "heart.fill" : "heart")
                                        .font(.system(size: 18, weight: .semibold))
                                        .foregroundStyle(liked ? Color.red : Color.white)
                                        .contentTransition(.symbolEffect(.replace))
                                        .frame(width: 40, height: 40)
                                        .background(Circle().fill(.black.opacity(0.28)))
                                }
                                .buttonStyle(PressableStyle())
                                .sensoryFeedback(.impact(weight: .light), trigger: liked)
                                .accessibilityLabel(liked ? "取消收藏这身" : "收藏这身，计入我的风格")
                                .padding(10)
                            }
                    } else {
                        Button { showSource = true } label: {
                            ZStack {
                                Palette.surface
                                VStack(spacing: 10) {
                                    Image(systemName: "camera").font(.system(size: 28, weight: .light))
                                    Text("拍下这天这身").font(.system(size: 15))
                                }
                                .foregroundStyle(Palette.green)
                            }
                        }
                        .buttonStyle(PressableStyle())
                    }
                }
                .aspectRatio(3 / 4, contentMode: .fit)
                .clipShape(RoundedRectangle(cornerRadius: Layout.radius, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: Layout.radius, style: .continuous).strokeBorder(Palette.hairline, lineWidth: 1))

                if let entry, let read = store.v8.journalNotes[entry.id] {
                    VStack(alignment: .leading, spacing: 8) {
                        if !read.praise.isEmpty {
                            Text(read.praise)
                                .font(.serif(18))
                                .foregroundStyle(Palette.ink)
                        }
                        if let better = read.better, !better.isEmpty {
                            Text(better)
                                .font(.system(size: 14))
                                .foregroundStyle(Palette.secondary)
                        }
                    }
                    .fixedSize(horizontal: false, vertical: true)
                    .transition(.opacity)
                }

                if let ref = store.state.tryOns.first(where: { $0.key.hasPrefix(key + "|") && $0.key.contains("|v") && !(log?.itemIds.isEmpty ?? true) && $0.key.hasSuffix("|" + (log?.itemIds.sorted().joined(separator: ",") ?? "")) })?.value {
                    VStack(alignment: .leading, spacing: 10) {
                        SectionTitle(text: "那天的上身图")
                        RefImage(ref: ref)
                            .frame(maxWidth: .infinity)
                            .aspectRatio(3 / 4, contentMode: .fit)
                            .clipShape(RoundedRectangle(cornerRadius: Layout.radius, style: .continuous))
                            .overlay(alignment: .bottomLeading) { AIBadge().padding(10) }
                    }
                }

                let progress = WearSummary.progress(store.state, through: store.todayKey, vocabulary: StyleProfileEngine.styles)
                let discoveries = progress.firstStyles.filter { $0.value == key }.keys.sorted()
                if !discoveries.isEmpty {
                    Label("首次探索 · " + discoveries.joined(separator: "、"), systemImage: "sparkles")
                }
                if let ids = progress.returns[key] {
                    let names = ids.sorted().compactMap { store.itemsById[$0]?.name }
                    Label("相隔至少 30 天再次记录 · " + names.joined(separator: "、"), systemImage: "arrow.counterclockwise")
                }
                let prior = Set(store.state.logs.filter { $0.date < key }.flatMap(\.itemIds))
                let first = items.filter { $0.owned && !prior.contains($0.id) }
                if !first.isEmpty {
                    Label("首次记录穿着 · " + first.map(\.name).joined(separator: "、"), systemImage: "sparkles")
                }

                VStack(alignment: .leading, spacing: 10) {
                    SectionTitle(text: "穿着感觉")
                    HStack(spacing: 8) {
                        ForEach(["舒服", "一般", "不舒服"], id: \.self) { c in
                            ChoiceChip(label: c, on: note?.comfort == c) {
                                store.setComfort(key, note?.comfort == c ? nil : c)
                            }
                        }
                    }
                }

                VStack(alignment: .leading, spacing: 10) {
                    SectionTitle(text: "这天去了哪儿？")
                    TextField("比如：公司、和朋友吃饭", text: $place)
                        .font(.system(size: 16))
                        .padding(.horizontal, 14)
                        .frame(height: 48)
                        .card(padding: 0)
                        .onSubmit { store.setPlace(key, place) }
                }

                if entry != nil {
                    Button("换一张照片") { showSource = true }
                        .buttonStyle(OutlineButtonStyle())
                }
            }
            .padding(.horizontal, Layout.margin)
            .padding(.vertical, 12)
            .readableColumn()
        }
        .background(Palette.canvas)
        .navigationTitle(DateKey.date(key).map { DateKey.headline($0) } ?? key)
        .navigationBarTitleDisplayMode(.inline)
        .onAppear { place = note?.place ?? "" }
        .onDisappear { if place != (store.state.dayNotes[key]?.place ?? "") { store.setPlace(key, place) } }
        .confirmationDialog("添加照片", isPresented: $showSource) {
            Button("拍照") { showCamera = true }
            Button("从相册选") { showPicker = true }
            Button("取消", role: .cancel) {}
        }
        .fullScreenCover(isPresented: $showCamera) {
            CameraSheet { image in submit(image) }
        }
        .photosPicker(isPresented: $showPicker, selection: $pick, matching: .images)
        .onChange(of: pick) { _, p in
            guard let p else { return }
            Task {
                if let data = try? await p.loadTransferable(type: Data.self), let ui = ImageCache.downsampled(data) {
                    submit(ui)
                }
                pick = nil
            }
        }
        .alert("让 AI 读懂这身日记照？", isPresented: $askJournal) {
            Button("先不用", role: .cancel) {
                store.setJournalConsent(false)
                if let pendingPhoto { store.addJournalPhoto(pendingPhoto, date: DateKey.date(key) ?? .now) }
                pendingPhoto = nil
            }
            Button("同意") {
                store.setJournalConsent(true)
                if let pendingPhoto { store.addJournalPhoto(pendingPhoto, date: DateKey.date(key) ?? .now) }
                pendingPhoto = nil
            }
        } message: {
            Text("拍的照片会发给 \(AIConfig.providerName)，用来点评这套穿搭，不会上传人脸特写。不同意也照常存照片，之后可在“我的-隐私与照片”里更改。")
        }
    }
}

// MARK: - Add a day ahead

struct AddPlanSheet: View {
    @Environment(SofuStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    let initialDate: Date
    var onDone: (String?) -> Void
    @State private var date: Date = DateKey.tomorrow
    @State private var travel = false
    @State private var text = ""
    @State private var tag: String?
    @State private var goals: [DayIntent] = []
    @State private var lock: String?
    @State private var conflict = false
    @State private var working = false

    private func submit(generate: Bool) {
        let key = DateKey.string(date)
        guard key > store.todayKey, store.futurePlan(on: key) == nil else { conflict = true; return }
        let activity = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if generate && tag == nil && goals.isEmpty && lock == nil && !activity.isEmpty {
            working = true
            Task {
                await store.addFuturePlan(date: date, text: activity, tag: nil)
                dismiss()
                onDone(store.futurePlan(on: key)?.id)
            }
            return
        }
        let scene = tag.map { SofuStore.occasion(forPurpose: $0) } ?? OccasionBook.recognise(activity)?.occasion ?? .casual
        let saved = FuturePlan(id: UUID().uuidString, date: key, text: activity.isEmpty ? tag ?? "日常休闲" : activity,
                               occasion: scene, tag: tag, goals: goals, lockedItemId: lock)
        store.state.futurePlans.append(saved)
        store.state.futurePlans.sort { $0.date < $1.date }
        working = true
        Task {
            if generate { await store.arrangeFuture(saved) }
            dismiss()
            onDone(saved.id)
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            SheetHeader(title: "添加一天的安排")
                .padding(.horizontal, Layout.margin)
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    DatePicker("日期", selection: $date,
                               in: DateKey.add(1, to: DateKey.today)...,
                               displayedComponents: .date)
                        .font(.system(size: 16))
                        .tint(Palette.green)
                        .padding(.horizontal, 14)
                        .frame(height: 52)
                        .card(padding: 0)

                    Button { travel = true } label: { Label("旅行 · 安排行李箱", systemImage: "suitcase") }
                        .frame(minHeight: 44)
                        .sheet(isPresented: $travel) {
                            NavigationStack {
                                Suitcases(start: date)
                                    .toolbar { Button("完成") { travel = false } }
                            }
                        }

                    TextField("要去做什么？比如：和朋友去郊外徒步", text: $text, axis: .vertical)
                        .lineLimit(3...6)
                        .font(.system(size: 16))
                        .padding(14)
                        .card(padding: 0)

                    Picker("场合", selection: $tag) {
                        Text("按活动判断").tag(String?.none)
                        ForEach(DressChain.homeScenes, id: \.key) { scene in
                            Text(scene.label).tag(Optional(scene.key))
                        }
                    }.pickerStyle(.menu)
                    DisclosureGroup("感觉 · 可多选") {
                        ForEach(DressChain.homeGoals, id: \.intent) { goal in
                            Toggle(goal.label, isOn: Binding(get: { goals.contains(goal.intent) }, set: { on in
                                if on { goals.append(goal.intent) } else { goals.removeAll { $0 == goal.intent } }
                            }))
                        }
                    }
                    Picker("指定单品", selection: $lock) {
                        Text("不限").tag(String?.none)
                        ForEach(store.state.items.filter { $0.inRecPool }) { item in
                            Text(item.colorName + " " + item.name).tag(Optional(item.id))
                        }
                    }
                    if conflict { Text("该日已有安排或日期已过，请返回日历查看。") }
                }
                .padding(.horizontal, Layout.margin)
                .padding(.vertical, 16)
            }
            Button("只保存安排") { submit(generate: false) }.frame(minHeight: 48).disabled(working)
            Button {
                submit(generate: true)
            } label: {
                HStack(spacing: 8) {
                    if working { ProgressView().tint(Palette.canvas) }
                    Text(working ? "正在配…" : "提前帮我配")
                }
            }
            .buttonStyle(PrimaryButtonStyle())
            .disabled(working || (text.trimmingCharacters(in: .whitespaces).isEmpty && tag == nil))
            .opacity(text.trimmingCharacters(in: .whitespaces).isEmpty && tag == nil ? 0.4 : 1)
            .padding(.horizontal, Layout.margin)
            .padding(.bottom, 16)
        }
        .background(Palette.canvas)
        .onAppear {
            date = initialDate
        }
    }
}

// MARK: - A planned day

struct FuturePlanView: View {
    @Environment(SofuStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    let planId: String
    @State private var page = 0
    @State private var arranging = false
    @State private var attempted = false

    var body: some View {
        if let plan = store.state.futurePlans.first(where: { $0.id == planId }) {
            content(plan)
        } else {
            Color.clear.onAppear { dismiss() }
        }
    }

    private func content(_ plan: FuturePlan) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                VStack(alignment: .leading, spacing: 6) {
                    Text(plan.text)
                        .font(.serif(24))
                        .foregroundStyle(Palette.ink)
                    if let w = plan.weatherLine {
                        Text(w).font(.system(size: 14)).foregroundStyle(Palette.secondary)
                    }
                }

                if plan.outfits.isEmpty {
                    if attempted { Text("暂无符合条件的完整搭配，安排已保留。") }
                    Button(arranging ? "正在搭配…" : "开始搭配") {
                        arranging = true
                        Task {
                            await store.arrangeFuture(plan)
                            arranging = false
                            attempted = true
                        }
                    }.disabled(arranging || plan.date <= store.todayKey)
                } else {
                    TabView(selection: $page) {
                        ForEach(plan.outfits.indices, id: \.self) { i in
                            outfitCard(plan, i).tag(i).padding(.horizontal, 2)
                        }
                    }
                    .tabViewStyle(.page(indexDisplayMode: .never))
                    .frame(height: 520)

                    HStack(spacing: 6) {
                        ForEach(plan.outfits.indices, id: \.self) { i in
                            Capsule().fill(i == page ? Palette.green : Palette.hairline).frame(width: i == page ? 18 : 6, height: 6)
                        }
                    }
                    .frame(maxWidth: .infinity)
                    .animation(.smooth, value: page)

                    Button(plan.chosen == page ? "就穿这套 ✓" : "就穿这套") {
                        store.chooseFuture(plan.id, index: page)
                    }
                    .buttonStyle(PrimaryButtonStyle(filled: plan.chosen != page))
                    .sensoryFeedback(.success, trigger: plan.chosen)
                }
            }
            .padding(.horizontal, Layout.margin)
            .padding(.vertical, 12)
            .readableColumn()
        }
        .background(Palette.canvas)
        .navigationTitle(DateKey.date(plan.date).map { DateKey.headline($0) } ?? plan.date)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Menu {
                    Button("删除这天的安排", systemImage: "trash", role: .destructive) {
                        store.deleteFuturePlan(plan.id)
                    }
                } label: {
                    Label("更多", systemImage: "ellipsis")
                }
            }
        }
        .onAppear { page = plan.outfits.indices.contains(plan.chosen ?? 0) ? (plan.chosen ?? 0) : 0 }
    }

    private func outfitCard(_ plan: FuturePlan, _ i: Int) -> some View {
        let key = store.futureTryOnKey(plan, i)
        let items = plan.outfits[i].compactMap { store.itemsById[$0] }
        let image = store.state.tryOns[key]
        let generating = store.generatingTryOns.contains(key)
        return VStack(alignment: .leading, spacing: 12) {
            ZStack {
                if let image {
                    RefImage(ref: image)
                } else {
                    Palette.surface
                    LazyVGrid(columns: [GridItem(.flexible(), spacing: 8), GridItem(.flexible(), spacing: 8)], spacing: 8) {
                        ForEach(items.prefix(4)) { it in
                            RefImage(ref: it.shownImg, tint: it.color)
                                .aspectRatio(1, contentMode: .fit)
                                .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                        }
                    }
                    .padding(16)
                    .opacity(generating ? 0.4 : 1)
                    if generating { ProgressView() }
                }
            }
            .frame(maxWidth: .infinity)
            .frame(height: 420)
            .clipShape(RoundedRectangle(cornerRadius: Layout.radius, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: Layout.radius, style: .continuous).strokeBorder(Palette.hairline, lineWidth: 1))
            .overlay(alignment: .bottomLeading) {
                if image != nil { AIBadge().padding(10) }
            }
            .overlay(alignment: .bottomTrailing) {
                if image == nil && !generating && store.tryOnReady {
                    Button {
                        Task { await store.drawFutureTryOn(planId: plan.id, index: i) }
                    } label: {
                        Label(store.tryOnFailed.contains(key) ? "再试一次" : "看上身", systemImage: "sparkles")
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundStyle(Palette.green)
                            .padding(.horizontal, 14)
                            .frame(height: 36)
                            .background(Palette.canvas, in: Capsule())
                            .overlay(Capsule().strokeBorder(Palette.hairline))
                    }
                    .buttonStyle(PressableStyle())
                    .padding(12)
                }
            }
            Text("第 \(i + 1) 套 · " + items.map(\.name).joined(separator: "、"))
                .font(.system(size: 14))
                .foregroundStyle(Palette.ink)
                .lineLimit(2)
        }
    }
}
