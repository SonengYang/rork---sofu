import SwiftUI
import PhotosUI

// MARK: - 我的

struct ProfileView: View {
    @AppStorage("interfaceArt") private var art = InterfaceArt.botanical
    @Environment(SofuStore.self) private var store
    @Environment(AccountStore.self) private var account
    @State private var reminderDenied = false

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 22) {
                    header
                    accountRow
                    journeyCard
                    if store.showsRecapEntry {
                        NavigationLink {
                            YearRecapView(recap: store.recap(year: Calendar.current.component(.year, from: .now)))
                        } label: {
                            HStack {
                                Text("你的 \(String(Calendar.current.component(.year, from: .now)))")
                                    .font(.serif(20))
                                    .foregroundStyle(Palette.ink)
                                Spacer()
                                Image(systemName: "chevron.right").font(.system(size: 13)).foregroundStyle(Palette.secondary)
                            }
                            .card(padding: 18)
                        }
                        .buttonStyle(PressableStyle())
                    }
                    group {
                        row("身形", icon: "figure.stand") { BodyView() }
                        Hairline()
                        row("我的画像", icon: "person.crop.square", detail: store.state.profile.portraitFace == nil ? "未生成" : nil) { PortraitView() }
                        Hairline()
                        row("日常穿搭照", icon: "photo.on.rectangle", detail: "\(store.state.profile.bodyPhotos.count) 张") { DailyPhotosView() }
                        Hairline()
                        row("你的风格", icon: "wand.and.stars", detail: store.state.styleDNA == nil ? "未分析" : nil) { StyleDNAView() }
                    }
                    group {
                        row("买过的尺码", icon: "ruler", detail: store.state.sizeRecords.isEmpty ? nil : "\(store.state.sizeRecords.count) 条") { SizeRecordsView() }
                        Hairline()
                        Picker(selection: $art) {
                            ForEach(InterfaceArt.allCases, id: \.self) { option in
                                Label(option.rawValue, systemImage: option.mark).tag(option)
                            }
                        } label: {
                            Label("界面主题", systemImage: art.mark)
                        }
                        .pickerStyle(.menu)
                        .frame(minHeight: 48)
                        Hairline()
                        row("每日推荐", icon: "sparkles") { RecommendSettingsView() }
                        Hairline()
                        HStack(spacing: 14) {
                            icon("bell")
                            Toggle("早上提醒", isOn: Binding(
                                get: { store.state.profile.reminderOn },
                                set: { on in Task { if !(await store.setReminder(on)) { reminderDenied = true } } }
                            ))
                            .font(.system(size: 16))
                            .foregroundStyle(Palette.ink)
                            .tint(Palette.green)
                        }
                        .padding(.horizontal, 16)
                        .frame(height: 54)
                    }
                    group {
                        row("隐私与照片", icon: "lock") { PrivacyView() }
                        Hairline()
                        row("关于索服", icon: "info.circle") { AboutView() }
                    }
                    // 10.0：出行计划 / 今日阅读 / 当季趋势 / 重新推荐从首页移到这里
                    VStack(alignment: .leading, spacing: 12) {
                        Text("出行计划 · 今日阅读 · 当季")
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(Palette.green)
                        if store.state.futurePlans.isEmpty {
                            Text("还没有出行计划")
                                .font(.system(size: 14))
                                .foregroundStyle(Palette.secondary)
                        } else {
                            ForEach(store.state.futurePlans) { fp in
                                VStack(alignment: .leading, spacing: 3) {
                                    Text(fp.text.isEmpty ? fp.tag ?? "出行" : fp.text)
                                        .font(.system(size: 15, weight: .medium))
                                        .foregroundStyle(Palette.ink)
                                    if let w = fp.weatherLine {
                                        Text(w).font(.system(size: 13)).foregroundStyle(Palette.secondary)
                                    }
                                }
                            }
                        }
                        Text(store.todayTip.title)
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundStyle(Palette.ink)
                        Text(store.todayTip.summary)
                            .font(.system(size: 14))
                            .foregroundStyle(Palette.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                        if let trend = store.state.trends.first {
                            Text("当季 · " + trend)
                                .font(.system(size: 14))
                                .foregroundStyle(Palette.secondary)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        Button("重新推荐") { store.rejectToday() }
                            .font(.system(size: 14, weight: .medium))
                            .foregroundStyle(Palette.green)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .card(padding: 16)
                }
                .padding(.horizontal, Layout.margin)
                .padding(.bottom, 32)
                .readableColumn()
            }
            .background(Palette.canvas)
            .navigationTitle("我的")
            .toolbarTitleDisplayMode(.inlineLarge)
            .alert("通知没有打开", isPresented: $reminderDenied) {
                Button("去设置") {
                    if let url = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(url) }
                }
                Button("好", role: .cancel) {}
            } message: {
                Text("在系统设置里允许索服发通知，才能每天早上提醒你。")
            }
        }
    }

    private var header: some View {
        HStack(spacing: 16) {
            Group {
                if let face = store.state.profile.portraitFace {
                    RefImage(ref: face)
                } else {
                    ZStack {
                        Palette.greenTint
                        Image(systemName: "person.fill")
                            .font(.system(size: 28))
                            .foregroundStyle(Palette.green.opacity(0.6))
                    }
                }
            }
            .frame(width: 68, height: 68)
            .clipShape(Circle())
            .overlay(Circle().strokeBorder(Palette.hairline, lineWidth: 1))
            VStack(alignment: .leading, spacing: 4) {
                Text("和索服一起的第 \(store.daysTogether) 天")
                    .font(.serif(20))
                    .foregroundStyle(Palette.ink)
                Text("记录了 \(store.recordedDays.count) 天 · 衣橱 \(store.owned.count) 件")
                    .font(.system(size: 14))
                    .foregroundStyle(Palette.secondary)
            }
            Spacer(minLength: 0)
        }
        .padding(.top, 8)
    }

    /// 登录是可选的：未登录时是一个入口，已登录时显示打码号码。
    private var signInHint: String {
        #if DEBUG && SOFU_PRIVATE_PREVIEW
        return "独立测试账号 · 仅限测试资料"
        #else
        return "手机号登录，衣橱跟着账号走，换手机也能找回"
        #endif
    }

    private var accountRow: some View {
        NavigationLink {
            if account.isSignedIn { AccountView() } else { LoginView() }
        } label: {
            HStack(spacing: 14) {
                icon(account.isSignedIn ? "person.crop.circle.badge.checkmark" : "person.crop.circle")
                VStack(alignment: .leading, spacing: 2) {
                    Text(account.isSignedIn ? "账号" : "登录 / 注册")
                        .font(.system(size: 16))
                        .foregroundStyle(Palette.ink)
                    Text(account.isSignedIn ? (account.user?.phone ?? "") : signInHint)
                        .font(.system(size: 13))
                        .foregroundStyle(Palette.secondary)
                        .monospacedDigit()
                }
                Spacer()
                Image(systemName: "chevron.right").font(.system(size: 12)).foregroundStyle(Palette.secondary)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 14)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .card(padding: 0)
        .animation(.easeOut(duration: 0.2), value: account.isSignedIn)
    }

    private var journeyCard: some View {
        NavigationLink { JourneyView() } label: {
            HStack(spacing: 14) {
                VStack(alignment: .leading, spacing: 6) {
                    Text("旅程")
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(Palette.canvas.opacity(0.7))
                    Text(store.nextMilestone.map { "下一站：\($0.title)" } ?? "所有里程碑都到了")
                        .font(.serif(19))
                        .foregroundStyle(Palette.canvas)
                    if store.streak > 0 {
                        Text("已连续记录 \(store.streak) 天")
                            .font(.system(size: 14))
                            .foregroundStyle(Palette.canvas.opacity(0.85))
                    }
                }
                Spacer()
                Image(systemName: "chevron.right")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(Palette.canvas.opacity(0.8))
            }
            .padding(20)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Palette.green, in: RoundedRectangle(cornerRadius: Layout.radius, style: .continuous))
        }
        .buttonStyle(PressableStyle())
    }

    private func group<C: View>(@ViewBuilder _ content: () -> C) -> some View {
        VStack(spacing: 0) { content() }.card(padding: 0)
    }

    private func icon(_ name: String) -> some View {
        Image(systemName: name)
            .font(.system(size: 16))
            .foregroundStyle(Palette.green)
            .frame(width: 24)
    }

    private func row<D: View>(_ title: String, icon name: String, detail: String? = nil, @ViewBuilder destination: @escaping () -> D) -> some View {
        NavigationLink(destination: destination) {
            HStack(spacing: 14) {
                icon(name)
                Text(title).font(.system(size: 16)).foregroundStyle(Palette.ink)
                Spacer()
                if let detail {
                    Text(detail).font(.system(size: 14)).foregroundStyle(Palette.secondary)
                }
                Image(systemName: "chevron.right").font(.system(size: 12)).foregroundStyle(Palette.secondary)
            }
            .padding(.horizontal, 16)
            .frame(height: 54)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

// MARK: - Shared page chrome

struct SubPage<C: View>: View {
    let title: String
    @ViewBuilder var content: C
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) { content }
                .padding(.horizontal, Layout.margin)
                .padding(.vertical, 16)
                .readableColumn()
        }
        .background(Palette.canvas)
        .navigationTitle(title)
        .navigationBarTitleDisplayMode(.inline)
    }
}

private func fieldLabel(_ text: String) -> some View {
    Text(text)
        .font(.system(size: 13, weight: .medium))
        .foregroundStyle(Palette.secondary)
}

// MARK: - 身形

struct BodyView: View {
    @Environment(SofuStore.self) private var store
    @State private var periodOn = PeriodStore.start != nil
    @State private var periodStart = BodyView.parseDay(PeriodStore.start) ?? .now
    @State private var periodCycle = PeriodStore.cycle
    @State private var restored = false
    @State private var showHeightHelp = false

    static func parseDay(_ s: String?) -> Date? {
        guard let s else { return nil }
        let f = DateFormatter()
        f.calendar = Calendar(identifier: .gregorian)
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM-dd"
        return f.date(from: s)
    }

    var body: some View {
        @Bindable var store = store
        SubPage(title: "身形") {
            Picker("性别", selection: $store.state.profile.gender) {
                Text("女").tag(Optional("female"))
                Text("男").tag(Optional("male"))
            }
            .pickerStyle(.segmented)

            VStack(spacing: 0) {
                numberRow("身高", unit: "cm", value: $store.state.profile.height, help: { showHeightHelp = true })
                Hairline()
                numberRow("体重", unit: "kg", value: $store.state.profile.weight)
            }
            .card(padding: 0)

            BodyMeasureSection(profile: $store.state.profile, height: store.state.profile.height)
            VStack(alignment: .leading, spacing: 8) {
                Text("身体比例描述（选填）")
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(Palette.secondary)
                HStack(spacing: 10) {
                    TextField("可填写你希望造型师了解的身体特点", text: Binding(
                        get: { store.state.profile.bodyDescription ?? "" },
                        set: { store.state.profile.bodyDescription = $0 }
                    ))
                    .font(.system(size: 14))
                    Button("确认") {
                        store.confirmBodyDescription(store.state.profile.bodyDescription ?? "")
                    }
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(Palette.green)
                }
            }
            .padding(12)
            .background(Palette.surface, in: RoundedRectangle(cornerRadius: 12))
                .onChange(of: store.state.profile.height) { _, value in
                    if value != nil { store.confirmBodyMeasurement("height") }
                    else { store.state.profile.bodyEvidence.removeValue(forKey: "height"); store.state.profile.measured.remove("height") }
                }
                .onChange(of: store.state.profile.weight) { _, value in
                    if value != nil { store.confirmBodyMeasurement("weight") }
                    else { store.state.profile.bodyEvidence.removeValue(forKey: "weight"); store.state.profile.measured.remove("weight") }
                }

            BodyTraitsSection(profile: $store.state.profile)
                .padding(.top, 6)

            if store.state.profile.gender != "male" {
                periodCard
            }

            accCard
        }
        .sheet(isPresented: $showHeightHelp) {
            MeasureHelpSheet(field: .height)
                .presentationDetents([.height(340)])
                .presentationBackground(Palette.canvas)
        }
    }

    private var periodCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            VStack(alignment: .leading, spacing: 3) {
                Text("身体节奏（选填）").font(.system(size: 15, weight: .semibold)).foregroundStyle(Palette.ink)
                Text("填了之后，特殊的几天会优先推荐更舒适的搭配。只存在这台手机，不随账号备份，也不会发给 AI。")
                    .font(.system(size: 13)).foregroundStyle(Palette.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            VStack(spacing: 0) {
                Toggle("开启", isOn: $periodOn)
                    .tint(Palette.green)
                    .padding(.horizontal, 16).frame(height: 54)
                if periodOn {
                    Hairline()
                    DatePicker("上次开始日", selection: $periodStart, in: ...Date.now, displayedComponents: .date)
                        .padding(.horizontal, 16).frame(height: 54)
                    Hairline()
                    Stepper(value: $periodCycle, in: 20...45) {
                        HStack {
                            Text("周期").foregroundStyle(Palette.ink)
                            Spacer()
                            Text("\(periodCycle) 天").font(.system(size: 15, weight: .medium)).foregroundStyle(Palette.ink)
                        }
                    }
                    .padding(.horizontal, 16).frame(height: 54)
                }
            }
            .font(.system(size: 16))
            .card(padding: 0)
            if periodOn {
                Button("清除这两项", role: .destructive) {
                    store.clearPeriod()
                    withAnimation(.snappy) { periodOn = false }
                    periodStart = .now
                    periodCycle = 28
                }
                .font(.system(size: 14))
            }
        }
        .onChange(of: periodOn) { _, on in on ? save() : store.clearPeriod() }
        .onChange(of: periodStart) { _, _ in if periodOn { save() } }
        .onChange(of: periodCycle) { _, _ in if periodOn { save() } }
    }

    private func save() { store.setPeriod(start: periodStart, cycle: periodCycle) }

    private var accCard: some View {
        let n = store.accDeclineTotal
        return VStack(alignment: .leading, spacing: 8) {
            HStack {
                VStack(alignment: .leading, spacing: 3) {
                    Text("恢复配饰推荐").font(.system(size: 15, weight: .semibold)).foregroundStyle(Palette.ink)
                    Text(n > 0 ? "你点过 \(n) 次“不需要”，相关场景会少推或不推配饰。" : (restored ? "已恢复，配饰会照常推荐。" : "还没点过“不需要”。"))
                        .font(.system(size: 13)).foregroundStyle(Palette.secondary)
                }
                Spacer()
                Button("恢复") {
                    store.restoreAccDeclines()
                    withAnimation(.snappy) { restored = true }
                }
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(n > 0 ? Palette.green : Palette.secondary)
                .disabled(n == 0)
                .sensoryFeedback(.success, trigger: restored)
            }
        }
        .card(padding: 16)
    }

    private func numberRow(_ title: String, unit: String, value: Binding<Int?>, help: (() -> Void)? = nil) -> some View {
        HStack {
            Text(title).font(.system(size: 16)).foregroundStyle(Palette.ink)
            if let help {
                Button(action: help) {
                    Image(systemName: "questionmark.circle")
                        .font(.system(size: 15, weight: .regular))
                        .foregroundStyle(Palette.green)
                }
                .accessibilityLabel("怎么量\(title)")
            }
            Spacer()
            TextField("—", value: value, format: .number)
                .keyboardType(.numberPad)
                .multilineTextAlignment(.trailing)
                .font(.system(size: 16, weight: .medium))
                .frame(width: 80)
            Text(unit).font(.system(size: 14)).foregroundStyle(Palette.secondary)
        }
        .padding(.horizontal, 16)
        .frame(height: 54)
    }

    private func stepRow(_ title: String, value: Binding<Int>, range: ClosedRange<Int>) -> some View {
        Stepper(value: value, in: range) {
            HStack {
                Text(title).font(.system(size: 16)).foregroundStyle(Palette.ink)
                Spacer()
                Text("\(value.wrappedValue) cm").font(.system(size: 15, weight: .medium)).foregroundStyle(Palette.ink)
            }
        }
        .padding(.horizontal, 16)
        .frame(height: 54)
    }
}

// MARK: - 我的画像

struct PortraitView: View {
    @Environment(SofuStore.self) private var store
    @State private var confirmDelete = false

    var body: some View {
        let p = store.state.profile
        SubPage(title: "我的画像") {
            if p.portraitFace == nil && p.portraitBody == nil {
                VStack(spacing: 14) {
                    Image(systemName: "person.crop.square")
                        .font(.system(size: 40, weight: .light))
                        .foregroundStyle(Palette.green)
                    Text("还没有画像")
                        .font(.serif(22))
                        .foregroundStyle(Palette.ink)
                    Text(store.tryOnReady ? "可根据日常穿搭照生成脸部和全身画像。" : "请先添加日常穿搭照。")
                        .font(.system(size: 15))
                        .foregroundStyle(Palette.secondary)
                        .multilineTextAlignment(.center)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 40)
                NavigationLink(store.tryOnReady ? "管理日常穿搭照" : "去加日常穿搭照") { DailyPhotosView() }
                    .buttonStyle(OutlineButtonStyle())
                if store.tryOnReady {
                    PortraitActions()
                }
            } else {
                HStack(spacing: 12) {
                    portrait(p.portraitFace, title: "脸部")
                    portrait(p.portraitBody, title: "全身")
                }
                if let d = p.portraitDate {
                    Text("更新于 \(d)")
                        .font(.system(size: 13))
                        .foregroundStyle(Palette.secondary)
                }
                PortraitActions()
                Button("删除画像和照片", role: .destructive) { confirmDelete = true }
                    .font(.system(size: 16))
                    .frame(maxWidth: .infinity)
                    .padding(.top, 8)
            }
        }
        .confirmationDialog("删除画像和所有照片？", isPresented: $confirmDelete, titleVisibility: .visible) {
            Button("删除", role: .destructive) { store.deletePortraitAndPhotos() }
            Button("取消", role: .cancel) {}
        } message: {
            Text("画像、日常穿搭照和所有上身图都会从这台手机上删除。")
        }
    }

    private func portrait(_ ref: String?, title: String) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            ZStack(alignment: .bottomLeading) {
                if let ref { RefImage(ref: ref) } else { Palette.surface }
                if ref != nil { AIBadge().padding(8) }
            }
            .aspectRatio(3 / 4, contentMode: .fit)
            .clipShape(RoundedRectangle(cornerRadius: Layout.radius, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: Layout.radius, style: .continuous).strokeBorder(Palette.hairline, lineWidth: 1))
            Text(title).font(.system(size: 14)).foregroundStyle(Palette.secondary)
        }
        .frame(maxWidth: .infinity)
    }
}

private struct PortraitActions: View {
    @Environment(AccountStore.self) private var account
    @Environment(SofuStore.self) private var store

    var body: some View {
        VStack(spacing: 10) {
            if !store.tryOnReady {
                Text("请先授权并添加日常穿搭照。")
            } else if !account.isSignedIn {
                Text(AIClient.BridgeFailure.login.rawValue)
            } else {
                if store.analyzingPortrait {
                    ProgressView("正在识别身体特征…")
                } else if let error = store.portraitAnalysisError {
                    Text(error)
                    Button("重试特征识别") { Task { await store.analyzePortrait() } }
                }
                if store.drawingPortrait {
                    ProgressView("正在生成画像…")
                } else {
                    if let message = store.portraitMessage { Text(message) }
                    Button(store.portraitRetryBody.map { $0 ? "重试全身画像" : "重试脸部画像" } ?? "生成脸部和全身画像") {
                        Task { await store.regeneratePortrait() }
                    }
                    .buttonStyle(PrimaryButtonStyle())
                }
            }
        }
        .font(.system(size: 15))
    }
}

// MARK: - 日常穿搭照

struct DailyPhotosView: View {
    @Environment(SofuStore.self) private var store
    @State private var askConsent = false
    @State private var showPicker = false
    @State private var picks: [PhotosPickerItem] = []
    @State private var adding = false
    @State private var saveFailed = false

    private let cols = [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)]

    var body: some View {
        let photos = store.state.profile.bodyPhotos
        SubPage(title: "日常穿搭照") {
            LazyVGrid(columns: cols, spacing: 10) {
                ForEach(photos, id: \.self) { ref in
                    RefImage(ref: ref)
                        .aspectRatio(3 / 4, contentMode: .fit)
                        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                        .overlay(alignment: .topTrailing) {
                            Button {
                                withAnimation(.smooth) { store.removeBodyPhoto(ref) }
                            } label: {
                                Image(systemName: "xmark")
                                    .font(.system(size: 11, weight: .bold))
                                    .foregroundStyle(Palette.ink)
                                    .frame(width: 26, height: 26)
                                    .background(Palette.canvas.opacity(0.9), in: Circle())
                            }
                            .padding(6)
                            .accessibilityLabel("删除这张")
                        }
                }
                if photos.count < 6 {
                    Button(action: add) {
                        ZStack {
                            RoundedRectangle(cornerRadius: 12, style: .continuous)
                                .strokeBorder(Palette.hairline, style: StrokeStyle(lineWidth: 1, dash: [5]))
                            if adding {
                                ProgressView()
                            } else {
                                Image(systemName: "plus")
                                    .font(.system(size: 22, weight: .light))
                                    .foregroundStyle(Palette.green)
                            }
                        }
                        .aspectRatio(3 / 4, contentMode: .fit)
                    }
                    .buttonStyle(PressableStyle())
                    .disabled(adding)
                    .accessibilityLabel("添加照片")
                }
            }
            if saveFailed { Text("照片未保存，请重新添加。") }
            if !photos.isEmpty {
                NavigationLink("查看我的画像") { PortraitView() }
                if store.portraitMessage == nil && store.state.profile.portraitFace == nil { Text("照片已保留，新画像待生成。") }
                PortraitActions()
            }
        }
        .alert("用你的照片生成上身图？", isPresented: $askConsent) {
            Button("不用", role: .cancel) {}
            Button("同意") {
                store.setPortraitConsent(true)
                showPicker = true
            }
        } message: {
            Text("照片会发给 \(AIConfig.providerName)，用来生成你本人的上身效果图和发型、妆容特写，存在这台手机上（登录后也会备份到你的账号）。同意后也会一并打开：衣服照片识别、喜欢的穿搭截图分析，以及 AI 挑最终一套（发送衣橱、场合和身材画像的文字描述），都可在“我的”里分别关闭。可随时撤回，撤回即删除。")
        }
        .photosPicker(isPresented: $showPicker, selection: $picks, maxSelectionCount: max(1, 6 - store.state.profile.bodyPhotos.count), matching: .images)
        .onChange(of: picks) { _, list in
            guard !list.isEmpty else { return }
            adding = true
            Task {
                var images: [UIImage] = []
                for p in list {
                    if let data = try? await p.loadTransferable(type: Data.self), let ui = ImageCache.downsampled(data) { images.append(ui) }
                }
                picks = []
                saveFailed = !(await store.addBodyPhotos(images))
                adding = false
            }
        }
    }

    private func add() {
        if store.state.portraitConsent == true { showPicker = true } else { askConsent = true }
    }
}

// MARK: - 买过的尺码

struct SizeRecordsView: View {
    @Environment(SofuStore.self) private var store
    @State private var adding = false

    var body: some View {
        let records = store.state.sizeRecords.sorted { $0.date > $1.date }
        SubPage(title: "买过的尺码") {
            if records.isEmpty {
                Text("还没有记录。买到合身的衣服记一条，之后同品牌就按它来建议。")
                    .font(.system(size: 15))
                    .foregroundStyle(Palette.secondary)
                    .padding(.vertical, 24)
            } else {
                VStack(spacing: 0) {
                    ForEach(Array(records.enumerated()), id: \.element.id) { idx, r in
                        if idx > 0 { Hairline() }
                        HStack {
                            VStack(alignment: .leading, spacing: 3) {
                                Text(r.brandName).font(.system(size: 16, weight: .medium)).foregroundStyle(Palette.ink)
                                Text("\(SizeAdvisor.categoryLabel(r.category)) · \(r.feelingLabel)")
                                    .font(.system(size: 13))
                                    .foregroundStyle(Palette.secondary)
                            }
                            Spacer()
                            Text(r.size).font(.serif(20)).foregroundStyle(Palette.ink)
                            Button {
                                withAnimation(.smooth) { store.deleteSizeRecord(r.id) }
                            } label: {
                                Image(systemName: "minus.circle")
                                    .font(.system(size: 18))
                                    .foregroundStyle(Palette.secondary)
                            }
                            .buttonStyle(.plain)
                            .padding(.leading, 8)
                            .accessibilityLabel("删除这条")
                        }
                        .padding(.horizontal, 16)
                        .frame(height: 62)
                    }
                }
                .card(padding: 0)
            }
            Button("记一条尺码") { adding = true }
                .buttonStyle(OutlineButtonStyle())
        }
        .sheet(isPresented: $adding) {
            AddSizeRecordSheet().presentationDetents([.large])
        }
    }
}

// MARK: - 每日推荐

struct RecommendSettingsView: View {
    @Environment(SofuStore.self) private var store
    @State private var askCurator = false

    var body: some View {
        SubPage(title: "每日推荐") {
            VStack(spacing: 0) {
                toggle("给我新穿法和缺件建议", isOn: Binding(
                    get: { !store.state.noGuidance },
                    set: { store.setNoGuidance(!$0) }
                ))
                Hairline()
                toggle("AI 挑最终一套", isOn: Binding(
                    get: { store.state.curatorConsent == true },
                    set: { on in
                        // 开启前先说清楚发什么、发给谁。
                        if on { askCurator = true } else { store.setCuratorConsent(false) }
                    }
                ))
            }
            .card(padding: 0)
            .alert("让 AI 挑最终一套？", isPresented: $askCurator) {
                Button("先不开", role: .cancel) {}
                Button("同意") { store.setCuratorConsent(true) }
            } message: {
                Text("你的衣橱、场合和身材画像会发给 \(AIConfig.providerName)，用来从你的衣服里挑出最合适的一套并写搭配建议。可在“我的”里关闭。")
            }
        }
    }

    private func toggle(_ title: String, isOn: Binding<Bool>) -> some View {
        Toggle(title, isOn: isOn)
            .font(.system(size: 16))
            .foregroundStyle(Palette.ink)
            .tint(Palette.green)
            .padding(.horizontal, 16)
            .frame(height: 56)
    }
}

// MARK: - 隐私与照片

struct PrivacyView: View {
    @Environment(SofuStore.self) private var store
    @State private var askPortrait = false
    @State private var askAI = false
    @State private var askJournal = false
    @State private var confirmWithdraw = false
    @State private var confirmClear = false

    var body: some View {
        SubPage(title: "隐私与照片") {
            VStack(spacing: 0) {
                toggle("AI 识别衣物", isOn: Binding(
                    get: { store.state.aiConsent == true },
                    set: { on in
                        // 开启前先说清楚发什么、发给谁，和添加单品时是同一份说明。
                        if on { askAI = true } else { store.setAIConsent(false) }
                    }
                ))
                Hairline()
                toggle("用我的照片生成上身图", isOn: Binding(
                    get: { store.state.portraitConsent == true },
                    set: { on in if on { askPortrait = true } else { confirmWithdraw = true } }
                ))
                Hairline()
                toggle("按我的习惯学习", isOn: Binding(
                    get: { store.state.personalization },
                    set: { store.setPersonalization($0) }
                ))
                Hairline()
                toggle("AI 点评日记照", isOn: Binding(
                    get: { store.state.journalConsent == true },
                    set: { on in if on { askJournal = true } else { store.setJournalConsent(false) } }
                ))
            }
            .card(padding: 0)

            Label("照片和画像存在这台手机上；登录后会备份到你的账号，删除账号时一并删除", systemImage: "iphone")
                .font(.system(size: 14))
                .foregroundStyle(Palette.secondary)

            VStack(spacing: 0) {
                if let url = store.exportData() {
                    ShareLink(item: url) {
                        HStack {
                            Text("导出数据").font(.system(size: 16)).foregroundStyle(Palette.ink)
                            Spacer()
                            Image(systemName: "square.and.arrow.up").foregroundStyle(Palette.green)
                        }
                        .padding(.horizontal, 16)
                        .frame(height: 54)
                    }
                    Hairline()
                }
                Button { confirmClear = true } label: {
                    HStack {
                        Text("清空所有记录").font(.system(size: 16)).foregroundStyle(.red)
                        Spacer()
                    }
                    .padding(.horizontal, 16)
                    .frame(height: 54)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
            .card(padding: 0)
        }
        .alert("用你的照片生成上身图？", isPresented: $askPortrait) {
            Button("不用", role: .cancel) {}
            Button("同意") { store.setPortraitConsent(true) }
        } message: {
            Text("照片会发给 \(AIConfig.providerName)，用来生成你本人的上身效果图和发型、妆容特写，存在这台手机上（登录后也会备份到你的账号）。同意后也会一并打开：衣服照片识别、喜欢的穿搭截图分析，以及 AI 挑最终一套（发送衣橱、场合和身材画像的文字描述），都可在“我的”里分别关闭。可随时撤回，撤回即删除。")
        }
        .alert("开启 AI 识别衣物？", isPresented: $askAI) {
            Button("先不开", role: .cancel) {}
            Button("同意") { store.setAIConsent(true) }
        } message: {
            Text("拍的衣服照片会发给 \(AIConfig.providerName)，只用来识别品类、颜色和款式。可随时在这里关闭。")
        }
        .alert("让 AI 读懂这身日记照？", isPresented: $askJournal) {
            Button("先不开", role: .cancel) {}
            Button("同意") { store.setJournalConsent(true) }
        } message: {
            Text("之后保存的日记照会发给 \(AIConfig.providerName)，用来点评这套穿搭、更新你的风格档案。可随时在这里关闭。")
        }
        .alert("关掉后会删除照片", isPresented: $confirmWithdraw) {
            Button("取消", role: .cancel) {}
            Button("关掉并删除", role: .destructive) { store.setPortraitConsent(false) }
        } message: {
            Text("日常穿搭照和所有上身图都会从这台手机上删除。")
        }
        .alert("清空所有记录？", isPresented: $confirmClear) {
            Button("取消", role: .cancel) {}
            Button("清空", role: .destructive) { store.clearRecords() }
        } message: {
            Text("穿着记录、图鉴照片、安排和旅程都会删除，衣橱和画像保留。")
        }
    }

    private func toggle(_ title: String, isOn: Binding<Bool>) -> some View {
        Toggle(title, isOn: isOn)
            .font(.system(size: 16))
            .foregroundStyle(Palette.ink)
            .tint(Palette.green)
            .padding(.horizontal, 16)
            .frame(height: 56)
    }
}

// MARK: - 关于

struct AboutView: View {
    private var version: String {
        let v = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "1.0"
        let b = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? ""
        return b.isEmpty ? v : "\(v) (\(b))"
    }

    var body: some View {
        SubPage(title: "关于索服") {
            VStack(spacing: 10) {
                Text("索服")
                    .font(.serif(36))
                    .foregroundStyle(Palette.ink)
                Text("版本 \(version)")
                    .font(.system(size: 14))
                    .foregroundStyle(Palette.secondary)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 32)
            VStack(spacing: 0) {
                Group {
                    aboutLink("用户协议", LegalLinks.terms)
                    Hairline()
                    aboutLink("隐私政策", LegalLinks.privacy)
                    Hairline()
                    Link(destination: AIConfig.providerPrivacyURL) {
                        HStack {
                            Text("\(AIConfig.providerName) 隐私政策").font(.system(size: 16)).foregroundStyle(Palette.ink)
                            Spacer()
                            Image(systemName: "arrow.up.right").font(.system(size: 13)).foregroundStyle(Palette.secondary)
                        }
                        .padding(.horizontal, 16)
                        .frame(height: 54)
                    }
                }
            }
            .card(padding: 0)
        }
    }

    private func aboutLink(_ title: String, _ url: URL) -> some View {
        Link(destination: url) {
            HStack {
                Text(title).font(.system(size: 16)).foregroundStyle(Palette.ink)
                Spacer()
                Image(systemName: "arrow.up.right").font(.system(size: 13)).foregroundStyle(Palette.secondary)
            }
            .padding(.horizontal, 16)
            .frame(height: 54)
        }
    }
}

// MARK: - Add size record

struct AddSizeRecordSheet: View {
    @Environment(SofuStore.self) private var store
    @Environment(\.dismiss) private var dismiss

    @State private var query = ""
    @State private var brand: BrandEntry?
    @State private var line = "women"
    @State private var category = "top"
    @State private var size = ""
    @State private var feeling = "fit"

    private var matches: [BrandEntry] {
        let all = store.library.brands
        let q = query.trimmingCharacters(in: .whitespaces).lowercased()
        guard !q.isEmpty else { return Array(all.prefix(12)) }
        return all.filter { b in
            b.name.lowercased().contains(q) || b.aliases.contains { $0.lowercased().contains(q) }
        }
    }

    private var categories: [String] {
        line == "men" ? ["top", "shirt", "suit", "bottom", "shoes"] : ["top", "dress", "bottom", "shoes"]
    }

    var body: some View {
        VStack(spacing: 0) {
            SheetHeader(title: "记一条尺码")
                .padding(.horizontal, Layout.margin)
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    if let brand {
                        HStack {
                            Text(brand.name)
                                .font(.serif(22))
                                .foregroundStyle(Palette.ink)
                            Spacer()
                            Button("换一个") { self.brand = nil }
                                .font(.system(size: 14, weight: .semibold))
                                .foregroundStyle(Palette.green)
                        }
                        .card(padding: 14)

                        group("品类") {
                            HStack(spacing: 8) {
                                ForEach(categories, id: \.self) { c in
                                    ChoiceChip(label: SizeAdvisor.categoryLabel(c), on: category == c) { category = c }
                                }
                            }
                        }
                        group("买的码") {
                            TextField("比如 M、27、38、IT 40", text: $size)
                                .font(.system(size: 16))
                                .textInputAutocapitalization(.characters)
                                .autocorrectionDisabled()
                                .padding(.horizontal, 14)
                                .frame(height: 48)
                                .card(padding: 0)
                        }
                        group("穿着感觉") {
                            HStack(spacing: 8) {
                                ChoiceChip(label: "偏小", on: feeling == "small") { feeling = "small" }
                                ChoiceChip(label: "合身", on: feeling == "fit") { feeling = "fit" }
                                ChoiceChip(label: "偏大", on: feeling == "large") { feeling = "large" }
                            }
                        }
                    } else {
                        TextField("搜品牌，比如 优衣库、COS、Gucci", text: $query)
                            .font(.system(size: 16))
                            .autocorrectionDisabled()
                            .padding(.horizontal, 14)
                            .frame(height: 48)
                            .card(padding: 0)
                        VStack(spacing: 0) {
                            ForEach(Array(matches.enumerated()), id: \.element.id) { idx, b in
                                if idx > 0 { Hairline() }
                                Button {
                                    brand = b
                                    let prefersMen = store.state.profile.gender == "male"
                                    if b.women == nil { line = "men" } else if b.men == nil { line = "women" } else { line = prefersMen ? "men" : "women" }
                                    fixCategory()
                                } label: {
                                    HStack {
                                        Text(b.name).font(.system(size: 15)).foregroundStyle(Palette.ink)
                                        Spacer()
                                        if b.isLuxury {
                                            Text("奢侈品").font(.system(size: 11)).foregroundStyle(Palette.secondary)
                                        }
                                        Image(systemName: "chevron.right")
                                            .font(.system(size: 12))
                                            .foregroundStyle(Palette.secondary)
                                    }
                                    .padding(.horizontal, 14)
                                    .frame(height: 50)
                                    .contentShape(Rectangle())
                                }
                                .buttonStyle(.plain)
                            }
                            if matches.isEmpty {
                                Text("尺码库里还没有这个牌子。")
                                    .font(.system(size: 13))
                                    .foregroundStyle(Palette.secondary)
                                    .padding(16)
                            }
                        }
                        .card(padding: 0)
                    }
                }
                .padding(.horizontal, Layout.margin)
                .padding(.vertical, 16)
            }
            if let brand {
                Button("保存") {
                    store.addSizeRecord(brand: brand, category: category, line: line,
                                        size: size.trimmingCharacters(in: .whitespaces).uppercased(), feeling: feeling)
                    dismiss()
                }
                .buttonStyle(PrimaryButtonStyle())
                .disabled(size.trimmingCharacters(in: .whitespaces).isEmpty)
                .opacity(size.trimmingCharacters(in: .whitespaces).isEmpty ? 0.4 : 1)
                .padding(.horizontal, Layout.margin)
                .padding(.bottom, 16)
            }
        }
        .background(Palette.canvas)
    }

    private func fixCategory() {
        if !categories.contains(category) { category = "top" }
    }

    private func group<Content: View>(_ title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title)
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(Palette.secondary)
            content()
        }
    }
}

/// The dark green "how you dress" card, used in "我的" and at the end of onboarding.
/// Describes clothes and effects only; never a style label.
struct StyleCardView: View {
    let card: Insights.StyleCard
    var large = false

    var body: some View {
        VStack(alignment: .leading, spacing: large ? 22 : 14) {
            Text("你的穿法")
                .font(.system(size: 13, weight: .medium))
                .tracking(2)
                .foregroundStyle(Palette.canvas.opacity(0.7))
            VStack(alignment: .leading, spacing: large ? 12 : 8) {
                ForEach(Array(card.lines.enumerated()), id: \.offset) { _, line in
                    Text(line)
                        .font(.serif(large ? 22 : 18))
                        .foregroundStyle(Palette.canvas)
                        .lineSpacing(3)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            if !card.evidence.isEmpty {
                Rectangle().fill(Palette.canvas.opacity(0.25)).frame(height: 1)
                VStack(alignment: .leading, spacing: 8) {
                    ForEach(Array(card.evidence.enumerated()), id: \.offset) { idx, line in
                        HStack(alignment: .top, spacing: 10) {
                            Text("0\(idx + 1)")
                                .font(.serif(13))
                                .foregroundStyle(Palette.canvas.opacity(0.6))
                            Text(line)
                                .font(.system(size: large ? 15 : 14))
                                .foregroundStyle(Palette.canvas.opacity(0.9))
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                }
            }
        }
        .padding(large ? 28 : 20)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Palette.green, in: RoundedRectangle(cornerRadius: Layout.radius, style: .continuous))
    }
}
