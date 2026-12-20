import SwiftUI
import PhotosUI

/// Navigation targets inside 图鉴.
enum JournalRoute: Hashable {
    case day(String)
    case plan(String)
}

struct JournalView: View {
    @Environment(SofuStore.self) private var store
    @State private var month: Date = .now
    @State private var path: [JournalRoute] = []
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
                    nextSevenDays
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
            .toolbarTitleDisplayMode(.inlineLarge)
            .navigationDestination(for: JournalRoute.self) { route in
                switch route {
                case .day(let key):
                    if key > store.todayKey {
                        ScrollView {
                            VStack(alignment: .leading, spacing: 18) {
                                if let plan = store.futurePlan(on: key) {
                                    NavigationLink("查看安排") { FuturePlanView(planId: plan.id) }
                                } else {
                                    JournalInspiration(key: key)
                                    Button("添加这天的安排") { addingDate = DateKey.date(key) }
                                        .buttonStyle(OutlineButtonStyle())
                                }
                            }
                            .padding()
                            .readableColumn()
                        }
                        .navigationTitle(DateKey.date(key).map { DateKey.headline($0) } ?? key)
                    } else {
                        PastDayView(key: key)
                    }
                case .plan(let id): FuturePlanView(planId: id)
                }
            }
        }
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
        let planned = Set(store.state.futurePlans.map(\.date))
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
        let adopted = store.journalInspiration(on: key) != nil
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

                // A saved plan may be for another city. Its forecast is shown in the plan.
                if isFuture, !planned, let w = store.weather(on: key) {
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
                    .fill(planned || adopted ? Palette.green : .clear)
                    .frame(width: 4, height: 4)
            }
            .frame(maxWidth: .infinity)
            .frame(height: 58)
            .contentShape(Rectangle())
        }
        .buttonStyle(PressableStyle())
        .accessibilityLabel(DateKey.headline(day) + (adopted ? "，已计划" : ""))
    }

    private func open(key: String, day: Date) {
        if key > store.todayKey {
            if let p = store.futurePlan(on: key) { path.append(.plan(p.id)) }
            else if store.journalInspiration(on: key) != nil { path.append(.day(key)) }
            else { addingDate = day }
        } else {
            path.append(.day(key))
        }
    }

    private func shift(_ n: Int) {
        if let next = cal.date(byAdding: .month, value: n, to: month) {
            withAnimation(.smooth) { month = next }
        }
    }

    // MARK: Next 7 days

    private var nextSevenDays: some View {
        VStack(alignment: .leading, spacing: 12) {
            SectionTitle(text: "接下来 7 天")
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 10) {
                    ForEach(1...7, id: \.self) { i in
                        let day = DateKey.add(i, to: DateKey.today)
                        let key = DateKey.string(day)
                        let plan = store.futurePlan(on: key)
                        Button { open(key: key, day: day) } label: {
                            VStack(alignment: .leading, spacing: 8) {
                                Text(i == 1 ? "明天" : Self.weekday(day))
                                    .font(.system(size: 13, weight: .medium))
                                    .foregroundStyle(Palette.secondary)
                                if let plan {
                                    if let line = plan.weatherLine {
                                        Text(line).font(.system(size: 13)).foregroundStyle(Palette.ink).lineLimit(2)
                                    }
                                } else if let w = store.weather(on: key) {
                                    HStack(spacing: 4) {
                                        Image(systemName: WeatherService.symbol(w.sky))
                                        Text("\(w.low)–\(w.high)°")
                                    }
                                    .font(.system(size: 13))
                                    .foregroundStyle(Palette.ink)
                                }
                                Spacer(minLength: 0)
                                if let plan {
                                    Text(plan.text)
                                        .font(.system(size: 14, weight: .medium))
                                        .foregroundStyle(Palette.green)
                                        .lineLimit(2)
                                        .multilineTextAlignment(.leading)
                                } else if store.journalInspiration(on: key) != nil {
                                    Label("已计划", systemImage: "calendar")
                                        .font(.system(size: 13))
                                        .foregroundStyle(Palette.green)
                                } else {
                                    Label("安排", systemImage: "plus")
                                        .font(.system(size: 13))
                                        .foregroundStyle(Palette.secondary)
                                }
                            }
                            .frame(width: 112, height: 116, alignment: .topLeading)
                            .padding(12)
                            .background(plan == nil ? Palette.surface : Palette.greenTint,
                                        in: RoundedRectangle(cornerRadius: Layout.radius, style: .continuous))
                            .overlay(RoundedRectangle(cornerRadius: Layout.radius, style: .continuous)
                                .strokeBorder(Palette.hairline, lineWidth: 1))
                        }
                        .buttonStyle(PressableStyle())
                    }
                }
                .padding(.horizontal, Layout.margin)
            }
            .padding(.horizontal, -Layout.margin)
        }
    }

    static func weekday(_ d: Date) -> String {
        let names = ["周日", "周一", "周二", "周三", "周四", "周五", "周六"]
        let w = Calendar.current.component(.weekday, from: d)
        return "\(names[w - 1]) \(Calendar.current.component(.day, from: d)) 日"
    }

    // MARK: Recent

    private var recent: some View {
        let entries = store.state.journal.filter { $0.date <= store.todayKey }.sorted { $0.date > $1.date }.prefix(6)
        return VStack(alignment: .leading, spacing: 12) {
            SectionTitle(text: "最近穿过")
            if entries.isEmpty {
                Button { path.append(.day(store.todayKey)) } label: {
                    HStack {
                        Image(systemName: "camera").foregroundStyle(Palette.green)
                        Text("拍下今天这身").font(.system(size: 15)).foregroundStyle(Palette.ink)
                        Spacer()
                    }
                    .card(padding: 16)
                }
                .buttonStyle(PressableStyle())
            } else {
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

private struct JournalInspiration: View {
    @Environment(SofuStore.self) private var store
    let key: String

    var body: some View {
        if let plan = store.journalInspiration(on: key) {
            let contents = store.journalInspirationContents(plan)
            VStack(alignment: .leading, spacing: 10) {
                SectionTitle(text: "已计划 · 未确认穿着")
                if let issue = contents.issue {
                    Text(issue).foregroundStyle(Palette.secondary)
                    #if SOFU_OUTFIT_PLANNER || (DEBUG && !SOFU_RORK_TRIAL)
                    if key == store.displayKey {
                        NavigationLink("重新选择搭配") { StylingPreviewView(compareLegacy: false, recoveryDate: key) }
                    }
                    #endif
                } else {
                    JournalPieces(items: contents.pieces)
                }
            }
        }
    }
}

private struct JournalPieces: View {
    let items: [Item]

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 10) {
                ForEach(items) { it in
                    VStack(alignment: .leading, spacing: 4) {
                        Thumb(ref: it.shownImg, tint: it.color, width: 84, height: 104, radius: 12)
                        Text(it.name).font(.system(size: 12)).foregroundStyle(Palette.ink).lineLimit(1)
                    }
                    .frame(width: 84)
                }
            }
        }
    }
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
        let schedule = store.futurePlan(on: key)
        let weather = schedule == nil ? store.weather(on: key) : nil
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                JournalInspiration(key: key)
                if let line = schedule?.weatherLine, !line.isEmpty {
                    Text("安排时预报 · \(line)")
                        .font(.system(size: 14))
                        .foregroundStyle(Palette.secondary)
                } else if let weather {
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

                if let log, let ref = store.journalTryOn(log) {
                    VStack(alignment: .leading, spacing: 10) {
                        SectionTitle(text: "那天的上身图")
                        RefImage(ref: ref)
                            .frame(maxWidth: .infinity)
                            .aspectRatio(3 / 4, contentMode: .fit)
                            .clipShape(RoundedRectangle(cornerRadius: Layout.radius, style: .continuous))
                            .overlay(alignment: .bottomLeading) { AIBadge().padding(10) }
                    }
                }

                if !items.isEmpty {
                    VStack(alignment: .leading, spacing: 10) {
                        SectionTitle(text: "这天穿了")
                        JournalPieces(items: items)
                    }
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
    @State private var date: Date = .now
    @State private var text = ""
    @State private var tag: String?
    @State private var working = false

    private static let tags = ["上班", "见客户", "约会", "聚会", "出游", "运动"]

    var body: some View {
        VStack(spacing: 0) {
            SheetHeader(title: "添加一天的安排")
                .padding(.horizontal, Layout.margin)
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    DatePicker("日期", selection: $date,
                               in: DateKey.add(1, to: DateKey.today)...DateKey.add(15, to: DateKey.today),
                               displayedComponents: .date)
                        .font(.system(size: 16))
                        .tint(Palette.green)
                        .padding(.horizontal, 14)
                        .frame(height: 52)
                        .card(padding: 0)

                    TextField("要去做什么？比如：和朋友去郊外徒步", text: $text, axis: .vertical)
                        .lineLimit(3...6)
                        .font(.system(size: 16))
                        .padding(14)
                        .card(padding: 0)

                    FlowChips(options: Self.tags, selected: tag) { t in tag = tag == t ? nil : t }
                }
                .padding(.horizontal, Layout.margin)
                .padding(.vertical, 16)
            }
            Button {
                working = true
                Task {
                    await store.addFuturePlan(date: date, text: text, tag: tag)
                    let id = store.futurePlan(on: DateKey.string(date))?.id
                    working = false
                    dismiss()
                    onDone(id)
                }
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
            // The calendar can open on any future day, but the picker only spans 15 days;
            // clamp so the date the picker shows is the date that gets saved.
            let lo = DateKey.add(1, to: DateKey.today), hi = DateKey.add(15, to: DateKey.today)
            date = min(max(initialDate, lo), hi)
        }
    }
}

// MARK: - A planned day

struct FuturePlanView: View {
    @Environment(SofuStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    let planId: String
    @State private var selectionError: String?
    @State private var page = 0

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
                    Text("衣橱里的衣服还不够配出一身，先去衣橱加几件。")
                        .font(.system(size: 15))
                        .foregroundStyle(Palette.secondary)
                        .card(padding: 18)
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

                    let saved = store.state.plans[plan.date]
                    let adopted = saved?.source == "inspiration" && saved?.picked == true
                    let displayedIndex = page
                    let issue = store.futureSelectionIssue(plan, index: displayedIndex)
                    let displayedPieces = store.futurePieces(plan, index: displayedIndex) ?? []
                    let ids = displayedPieces.map(\.id)
                    let selected = issue == nil && plan.chosen == displayedIndex
                        && (!adopted || (saved?.baseItemIds == ids && saved?.overrides.isEmpty == true))
                    if let previous = plan.chosen, previous != displayedIndex,
                       store.futurePieces(plan, index: previous) == nil {
                        Text("原先选的搭配已不可用，请重新选择。")
                            .font(.subheadline).foregroundStyle(Palette.secondary)
                    }
                    if let issue {
                        Text(issue).font(.subheadline).foregroundStyle(Palette.secondary)
                    } else if adopted && !selected {
                        Text("首页已有采用的搭配。点「就穿这套」才会替换，不会记为已穿。")
                            .font(.subheadline).foregroundStyle(Palette.secondary)
                    }
                    Button(selected ? "就穿这套 ✓" : "就穿这套") {
                        selectionError = store.chooseFuture(plan, index: displayedIndex, expected: saved, displayed: displayedPieces)
                    }
                    .buttonStyle(PrimaryButtonStyle(filled: !selected))
                    .disabled(issue != nil)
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
        .alert("未更换搭配", isPresented: Binding(get: { selectionError != nil },
                                              set: { if !$0 { selectionError = nil } })) {
            Button("知道了", role: .cancel) {}
        } message: { Text(selectionError ?? "") }
        .onAppear { page = plan.outfits.indices.contains(plan.chosen ?? 0) ? (plan.chosen ?? 0) : 0 }
    }

    private func outfitCard(_ plan: FuturePlan, _ i: Int) -> some View {
        let items = store.futurePieces(plan, index: i) ?? []
        let key = store.futureTryOnKey(plan, pieces: items)
        let image = items.isEmpty ? nil : store.availableTryOn(key)
        let generating = store.generatingTryOns.contains(key)
        return VStack(alignment: .leading, spacing: 12) {
            ZStack {
                if items.isEmpty {
                    Text("搭配已不可用，请重新选择").foregroundStyle(Palette.secondary)
                } else if let image {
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
                if image == nil && !generating && store.tryOnReady && store.futureSelectionIssue(plan, index: i) == nil {
                    Button {
                        Task { await store.drawFutureTryOn(plan, index: i, expectedKey: key) }
                    } label: {
                        Label(store.tryOnActionTitle(key), systemImage: "sparkles")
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
