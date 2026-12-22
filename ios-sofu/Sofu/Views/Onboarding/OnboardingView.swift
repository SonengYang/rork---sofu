import SwiftUI
import PhotosUI

/// First launch in four steps that each fit one screen: location, 3-5 everyday outfit photos
/// (read once by AI into style tags for the workday/weekend profile), a few clothes, about you.
struct OnboardingView: View {
    @Environment(SofuStore.self) private var store

    @State private var step = 0
    @State private var showLogin = false
    @State private var profile = Profile()
    @State private var locating = false

    // 2 Everyday photos
    @State private var photos: [UIImage] = []
    @State private var askConsent = false
    @State private var showPicker = false
    @State private var picks: [PhotosPickerItem] = []

    // 3 Clothes
    @State private var shots: [Shot] = []
    @State private var showAddItem = false

    // 4 About you
    @State private var heightText = ""
    @State private var weightText = ""
    @State private var showHeightHelp = false
    @FocusState private var focus: Bool

    struct Shot: Identifiable {
        let id = UUID()
        var item: Item
        var cut: UIImage?
        var original: UIImage?
        var recognized: Bool
    }

    private let total = 4

    var body: some View {
        ZStack {
            Palette.canvas.ignoresSafeArea()
            VStack(spacing: 0) {
                topBar
                Group {
                    switch step {
                    case 0: locationStep
                    case 1: photosStep
                    case 2: clothesStep
                    default: aboutStep
                    }
                }
                .transition(.asymmetric(insertion: .move(edge: .trailing).combined(with: .opacity),
                                        removal: .move(edge: .leading).combined(with: .opacity)))
                .id(step)
            }
            .readableColumn()
        }
        .animation(.smooth(duration: 0.35), value: step)
        .sensoryFeedback(.selection, trigger: step)
        .alert("用你的照片生成上身图？", isPresented: $askConsent) {
            Button("不用", role: .cancel) {}
            Button("同意") {
                store.setPortraitConsent(true)
                showPicker = true
            }
        } message: {
            Text("照片会发给 \(AIConfig.providerName)，用来生成你本人的上身效果图和发型、妆容特写，存在这台手机上（登录后也会备份到你的账号）。同意后也会一并打开：衣服照片识别、从穿搭照读出你的风格偏好，以及 AI 挑最终一套（发送衣橱、场合和身材画像的文字描述），都可在“我的”里分别关闭。可随时撤回，撤回即删除。")
        }
        .photosPicker(isPresented: $showPicker, selection: $picks, maxSelectionCount: 5, matching: .images)
        .onChange(of: picks) { _, list in
            guard !list.isEmpty else { return }
            Task {
                var images: [UIImage] = []
                for p in list {
                    if let data = try? await p.loadTransferable(type: Data.self), let ui = ImageCache.downsampled(data) { images.append(ui) }
                }
                withAnimation(.smooth) { photos = Array((photos + images).prefix(5)) }
                picks = []
            }
        }
        .sheet(isPresented: $showLogin) {
            NavigationStack { LoginView() }
        }
        .sheet(isPresented: $showHeightHelp) {
            VStack(alignment: .leading, spacing: 14) {
                HStack {
                    Text("身高怎么量").font(.serif(22)).foregroundStyle(Palette.ink)
                    Spacer()
                    Button { showHeightHelp = false } label: {
                        Image(systemName: "xmark.circle.fill").font(.system(size: 24)).foregroundStyle(Palette.secondary)
                    }
                    .accessibilityLabel("关闭说明")
                }
                MeasureFigure(kind: .leg)
                    .frame(width: 90, height: 170)
                    .frame(maxWidth: .infinity)
                Text("脱鞋站直，从脚底到头顶最高处垂直量。")
                    .font(.system(size: 15)).foregroundStyle(Palette.ink)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, Layout.margin)
            .padding(.top, 20)
            .presentationDetents([.height(340)])
            .presentationBackground(Palette.canvas)
        }
        .sheet(isPresented: $showAddItem) {
            AddItemSheet { item, cut, original, recognized in
                withAnimation(.smooth) { shots.append(Shot(item: item, cut: cut, original: original, recognized: recognized)) }
            }
        }
    }

    // MARK: Chrome

    private var topBar: some View {
        HStack {
            Text("\(step + 1) / \(total)")
                .font(.system(size: 14))
                .foregroundStyle(Palette.secondary)
                .monospacedDigit()
            Spacer()
            if step == 0 {
                Button("已有账号？登录") { showLogin = true }
                    .font(.system(size: 14, weight: .medium))
                    .foregroundStyle(Palette.green)
                    .padding(.trailing, 4)
            } else {
                // 第一步是权限说明，不放退出按钮：退出会绕过系统弹窗，
                // 用户可以拒绝系统弹窗，或之后在设置里开。
                Button(action: finish) {
                    Image(systemName: "xmark")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(Palette.secondary)
                        .frame(width: 36, height: 36)
                }
                .accessibilityLabel("跳过，直接开始")
            }
        }
        .padding(.horizontal, Layout.margin)
        .padding(.top, 8)
        .frame(height: 44)
    }

    private func heading(_ title: String, _ sub: String) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title)
                .font(.serif(28))
                .foregroundStyle(Palette.ink)
                .fixedSize(horizontal: false, vertical: true)
            Text(sub)
                .font(.system(size: 15))
                .foregroundStyle(Palette.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.top, 12)
    }

    private func buttons(primary: String, enabled: Bool = true, secondary: String? = nil,
                         primaryAction: @escaping () -> Void, secondaryAction: @escaping () -> Void = {}) -> some View {
        VStack(spacing: 10) {
            Button(action: primaryAction) {
                HStack(spacing: 8) {
                    if locating && step == 0 { ProgressView().tint(Palette.canvas) }
                    Text(primary).lineLimit(1).minimumScaleFactor(0.8)
                }
            }
            .buttonStyle(PrimaryButtonStyle())
            .disabled(!enabled)
            .opacity(enabled ? 1 : 0.4)
            if let secondary {
                Button(secondary, action: secondaryAction)
                    .buttonStyle(OutlineButtonStyle())
            }
        }
        .padding(.bottom, 16)
    }

    private func next() {
        focus = false
        if step < total - 1 { step += 1 } else { finish() }
    }

    // MARK: 1 Location

    private var greeting: String {
        switch Calendar.current.component(.hour, from: .now) {
        case 5..<11: "早上好"
        case 11..<14: "中午好"
        case 14..<18: "下午好"
        default: "晚上好"
        }
    }

    private var locationStep: some View {
        GeometryReader { geo in
            VStack(alignment: .leading, spacing: 0) {
                Image("pick_earth")
                    .resizable()
                    .scaledToFill()
                    .frame(maxWidth: .infinity)
                    .frame(height: max(140, geo.size.height * 0.42))
                    .clipShape(RoundedRectangle(cornerRadius: Layout.radius, style: .continuous))
                    .padding(.top, 8)
                heading("\(greeting)，很高兴认识你", "每天按你那儿的天气，备好一身")
                    .padding(.top, 12)
                Spacer(minLength: 12)
                Text("下一步系统会问一次定位权限，只用来读当地天气；不同意也能继续用，之后可在系统设置里开")
                    .font(.system(size: 13))
                    .foregroundStyle(Palette.secondary)
                    .padding(.bottom, 10)
                buttons(primary: "继续") {
                    Task {
                        locating = true
                        _ = await WeatherService.shared.requestAccess()
                        locating = false
                        next()
                        await store.refreshWeather()
                    }
                }
                .disabled(locating)
            }
            .padding(.horizontal, Layout.margin)
            .frame(width: geo.size.width, height: geo.size.height)
        }
    }

    // MARK: 2 Everyday photos

    private var photosStep: some View {
        GeometryReader { geo in
            let side = (geo.size.width - Layout.margin * 2 - 20) / 3
            let rows: CGFloat = photos.count >= 3 ? 2 : 1
            let tile = min(side * 1.33, max(96, (geo.size.height - 380) / rows))
            let ready = photos.count >= 3
            VStack(alignment: .leading, spacing: 16) {
                heading("上传 3-5 张你的日常穿搭照", "上班和周末的各来几张，AI 会分别记住你两种场合的穿法")
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 10), count: 3), spacing: 10) {
                    ForEach(Array(photos.enumerated()), id: \.offset) { index, img in
                        Color.clear
                            .frame(height: tile)
                            .overlay { Image(uiImage: img).resizable().scaledToFill() }
                            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                            .overlay(alignment: .topTrailing) {
                                Button {
                                    withAnimation(.smooth) { _ = photos.remove(at: index) }
                                } label: {
                                    Image(systemName: "xmark.circle.fill")
                                        .font(.system(size: 20))
                                        .foregroundStyle(Palette.canvas, .black.opacity(0.35))
                                }
                                .padding(6)
                                .accessibilityLabel("删掉这张")
                            }
                            .transition(.scale(scale: 0.85).combined(with: .opacity))
                    }
                    if photos.count < 5 {
                        Button(action: addPhotos) {
                            VStack(spacing: 6) {
                                Image(systemName: "plus").font(.system(size: 22, weight: .light))
                                Text(photos.isEmpty ? "添加" : "\(photos.count)/5")
                                    .font(.system(size: 14))
                                    .monospacedDigit()
                            }
                            .foregroundStyle(Palette.green)
                            .frame(maxWidth: .infinity)
                            .frame(height: tile)
                            .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous)
                                .strokeBorder(Palette.hairline, style: StrokeStyle(lineWidth: 1, dash: [4, 4])))
                        }
                        .buttonStyle(PressableStyle())
                    }
                }
                if !photos.isEmpty && !ready {
                    Text("再加 \(3 - photos.count) 张就能继续")
                        .font(.system(size: 13))
                        .foregroundStyle(Palette.secondary)
                }
                Spacer(minLength: 0)
                buttons(primary: ready ? "继续（\(photos.count) 张）" : "继续", enabled: ready, secondary: "先跳过") { next() } secondaryAction: {
                    photos = []
                    next()
                }
            }
            .padding(.horizontal, Layout.margin)
            .sensoryFeedback(.success, trigger: ready) { _, now in now }
        }
    }

    private func addPhotos() {
        if store.state.portraitConsent == true { showPicker = true } else { askConsent = true }
    }

    // MARK: 3 Clothes

    private static let samples = ["item_knit_cream", "item_trench_camel", "item_jeans_straight", "item_loafers_black"]

    private var clothesStep: some View {
        GeometryReader { geo in
            let cardH = min(300, max(160, geo.size.height - 330))
            VStack(alignment: .leading, spacing: 16) {
                heading("拍几件你常穿的衣服", "随手拍就好，我们会把它展开铺平")
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 12) {
                        if shots.isEmpty {
                            ForEach(Self.samples, id: \.self) { name in
                                Image(name)
                                    .resizable().scaledToFit()
                                    .padding(16)
                                    .frame(width: cardH * 0.75, height: cardH)
                                    .background(Palette.surface, in: RoundedRectangle(cornerRadius: Layout.radius, style: .continuous))
                                    .overlay(RoundedRectangle(cornerRadius: Layout.radius, style: .continuous).strokeBorder(Palette.hairline))
                                    .overlay(alignment: .bottomLeading) { AIBadge().padding(8) }
                            }
                        } else {
                            ForEach(shots) { shot in
                                Palette.surface
                                    .frame(width: cardH * 0.75, height: cardH)
                                    .overlay {
                                        if let cut = shot.cut {
                                            Image(uiImage: cut).resizable().scaledToFit().padding(14)
                                        } else {
                                            Image(systemName: shot.item.slot.symbol).foregroundStyle(Palette.secondary)
                                        }
                                    }
                                    .clipShape(RoundedRectangle(cornerRadius: Layout.radius, style: .continuous))
                                    .overlay(RoundedRectangle(cornerRadius: Layout.radius, style: .continuous).strokeBorder(Palette.hairline))
                                    .overlay(alignment: .bottomLeading) {
                                        Text(shot.item.name).font(.system(size: 12)).foregroundStyle(Palette.ink)
                                            .padding(.horizontal, 8).padding(.vertical, 4)
                                            .background(Palette.canvas.opacity(0.9), in: Capsule()).padding(8)
                                    }
                                    .contextMenu {
                                        Button("去掉", role: .destructive) { shots.removeAll { $0.id == shot.id } }
                                    }
                            }
                        }
                    }
                }
                .scrollClipDisabled()
                Spacer(minLength: 0)
                if shots.isEmpty {
                    buttons(primary: "拍一件", secondary: "以后在衣橱里补") { showAddItem = true } secondaryAction: { next() }
                } else {
                    buttons(primary: "继续（\(shots.count) 件）", secondary: "再拍一件") { next() } secondaryAction: { showAddItem = true }
                }
            }
            .padding(.horizontal, Layout.margin)
        }
    }

    // MARK: 4 About you

    private var aboutStep: some View {
        VStack(alignment: .leading, spacing: 18) {
            heading("最后，简单了解一下你", "用来算尺码，不会评价身材")
            HStack(spacing: 4) {
                genderTab("女", "female")
                genderTab("男", "male")
            }
            .padding(4)
            .background(Palette.surface, in: Capsule())
            .overlay(Capsule().strokeBorder(Palette.hairline))

            ScrollView {
                VStack(alignment: .leading, spacing: 22) {
                    VStack(spacing: 0) {
                        numberRow("身高", $heightText, unit: "cm", help: { showHeightHelp = true })
                        Hairline()
                        numberRow("体重", $weightText, unit: "kg")
                    }
                    .card(padding: 0)
                    Text("身高必填，其余都可以跳过。")
                        .font(.system(size: 12)).foregroundStyle(Palette.secondary)
                    BodyMeasureSection(profile: $profile, height: validHeight, showFootnote: false)
                    BodyTraitsSection(profile: $profile)
                    Text("身体数据、脸型和肤色都可以跳过，以后在“我的—身形”里随时改。")
                        .font(.system(size: 12)).foregroundStyle(Palette.secondary)
                }
                .padding(.bottom, 12)
            }
            .scrollDismissesKeyboard(.interactively)
            .scrollIndicators(.hidden)
            // 任务八：隐私提示固定在按钮上方，保证完整可见、不被滚动区切半行。
            Text(BodyMeasureSection.footnote)
                .font(.system(size: 12))
                .foregroundStyle(Palette.secondary)
                .fixedSize(horizontal: false, vertical: true)
            Button("开始搭配", action: finish)
                .buttonStyle(PrimaryButtonStyle())
                .disabled(profile.gender == nil || validHeight == nil)
                .opacity(profile.gender == nil || validHeight == nil ? 0.4 : 1)
                .padding(.bottom, 16)
        }
        .padding(.horizontal, Layout.margin)
        .contentShape(Rectangle())
        .onTapGesture { focus = false }
    }

    /// 任务七：身高必填，120–230 cm 才算有效
    private var validHeight: Int? {
        guard let h = Int(heightText.filter(\.isNumber)), (120...230).contains(h) else { return nil }
        return h
    }

    private func genderTab(_ label: String, _ value: String) -> some View {
        let on = profile.gender == value
        return Button { withAnimation(.snappy) { profile.gender = value } } label: {
            Text(label)
                .font(.system(size: 16, weight: on ? .semibold : .regular))
                .foregroundStyle(on ? Palette.canvas : Palette.ink)
                .frame(maxWidth: .infinity)
                .frame(height: 40)
                .background(Capsule().fill(on ? Palette.green : .clear))
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .sensoryFeedback(.selection, trigger: on)
    }

    private func numberRow(_ label: String, _ text: Binding<String>, unit: String, help: (() -> Void)? = nil) -> some View {
        HStack {
            Text(label).foregroundStyle(Palette.secondary)
            if let help {
                Button(action: help) {
                    Image(systemName: "questionmark.circle")
                        .font(.system(size: 15, weight: .regular))
                        .foregroundStyle(Palette.green)
                }
                .accessibilityLabel("怎么量\(label)")
            }
            TextField("", text: text)
                .keyboardType(.numberPad)
                .multilineTextAlignment(.trailing)
                .focused($focus)
                .foregroundStyle(Palette.ink)
                .monospacedDigit()
            Text(unit).foregroundStyle(Palette.secondary)
        }
        .font(.system(size: 16))
        .padding(.horizontal, 14)
        .frame(height: 54)
    }

    // MARK: Finish

    private func finish() {
        focus = false
        var p = profile
        if let h = Int(heightText.filter(\.isNumber)), (120...230).contains(h) { p.height = h }
        if let w = Int(weightText.filter(\.isNumber)), (30...200).contains(w) { p.weight = w }
        p.wearsWomen = true
        p.wearsMen = true
        // 任务七：用户亲手填了三围就保留，只用体重估没填的部分
        let threeMeasured = ["bust", "waist", "hips"].allSatisfy(profile.measured.contains)
        if let w = p.weight {
            let e = SizeAdvisor.estimate(weight: w, men: p.gender == "male")
            if !threeMeasured {
                p.bust = e.bust
                p.waist = e.waist
                p.hips = e.hips
            }
            p.shoulder = e.shoulder
            p.neck = e.neck
        }
        p.measured = threeMeasured ? ["bust", "waist", "hips"] : []
        store.finishOnboarding(items: [], picks: [], profile: p)
        for shot in shots.reversed() {
            if let cut = shot.cut {
                let id = store.addItemReturningId(shot.item, image: cut, original: shot.original)
                if let photo = shot.original {
                    Task { await store.generateFlat(itemId: id, photo: photo) }
                }
            } else {
                store.addItem(shot.item, image: nil, recognized: false)
            }
        }
        // 3-5 张穿搭照：存为本人照片，再由 setBodyPhotos 依次读画像和风格（含逐张风格标签）。
        let images = photos
        if images.count >= 3 && store.state.portraitConsent == true {
            Task { await store.setBodyPhotos(images) }
        }
    }
}
