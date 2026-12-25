import SwiftUI
import PhotosUI

/// Add one item: take or pick a photo, cut it out on the phone, let the AI read it (with consent), check, save.
/// With wishMode the piece goes into 想买的 and gets two outfits from the wardrobe right away.
struct AddItemSheet: View {
    /// When set (first launch), the item is handed back instead of saved to the wardrobe.
    var onSave: ((Item, UIImage?, UIImage?, Bool) -> Void)? = nil
    /// 7.2: put the piece in 想买的 and show what it makes with the wardrobe.
    var wishMode = false

    @Environment(SofuStore.self) private var store
    @Environment(\.dismiss) private var dismiss

    private enum Phase: Equatable { case choose, recognizing, review, wished }

    @State private var phase: Phase = .choose
    @State private var image: UIImage?
    @State private var draft = AddItemSheet.blankDraft
    @State private var recognized = false
    @State private var recognitionID: UUID?
    @State private var uncertain: [GarmentGuess.Uncertain] = []
    @State private var errorText: String?
    @State private var showCamera = false
    /// 任务八：拍照前先选品类，相机里按品类显示辅助线。
    @State private var captureKind: CaptureGuideKind = .topOuter
    @State private var askConsent = false
    @State private var picks: [PhotosPickerItem] = []
    @State private var batchPhotos: [UIImage] = []
    @State private var loadingCount = 0
    @State private var showBatch = false
    @State private var task: Task<Void, Never>?
    @State private var saved = false
    @State private var original: UIImage?
    @State private var startedAt: Date?
    @State private var seconds: Int?
    @State private var wishOutfits: [(occasion: Occasion, items: [Item])] = []

    static let presetColors: [(String, String)] = [
        ("黑色", "#1E1D1C"), ("白色", "#F2F0EA"), ("奶白", "#EDE3CF"), ("中灰", "#8C8B88"), ("驼色", "#B8946A"),
        ("深棕", "#4E3A2E"), ("牛仔蓝", "#5A7090"), ("藏青", "#2C3550"), ("墨绿", "#2F4A3F"), ("酒红", "#6E2A2E"),
    ]
    static let priceTiers = ["平价", "中档", "轻奢", "奢侈"]

    static var blankDraft: Item {
        Item(id: "draft", name: "", slot: .top, color: "#1E1D1C", colorName: "黑色", tone: .neutral, isAccent: false,
             style: [], tags: [], formality: 3, minTemp: -2, maxTemp: 26, owned: true, img: "", source: "手动")
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    switch phase {
                    case .choose: chooseView
                    case .recognizing: recognizingView
                    case .review: reviewView
                    case .wished: wishedView
                    }
                }
                .padding(.horizontal, Layout.margin)
                .padding(.bottom, 28)
                .readableColumn()
                .animation(.smooth, value: phase)
            }
            .scrollDismissesKeyboard(.interactively)
            .background(Palette.canvas)
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { task?.cancel(); dismiss() }
                }
            }
            .safeAreaInset(edge: .bottom) {
                if phase == .review {
                    Button(wishMode ? "放进想买的" : "确认并入库") { save() }
                        .buttonStyle(PrimaryButtonStyle())
                        .disabled(saveBlocked)
                        .opacity(saveBlocked ? 0.5 : 1)
                        .padding(.horizontal, Layout.margin)
                        .padding(.vertical, 10)
                        .readableColumn()
                        .background(Palette.canvas)
                } else if phase == .wished {
                    Button("完成") { dismiss() }
                        .buttonStyle(PrimaryButtonStyle())
                        .padding(.horizontal, Layout.margin)
                        .padding(.vertical, 10)
                        .readableColumn()
                        .background(Palette.canvas)
                }
            }
        }
        .tint(Palette.green)
        .fullScreenCover(isPresented: $showCamera) {
            CameraSheet(title: "拍一件单品", confirmLabel: "用这张", preferFront: false, guide: true, guideKind: captureKind) { shot in
                got(shot)
            }
        }
        .fullScreenCover(isPresented: $showBatch) {
            BatchAddView(photos: batchPhotos)
        }
        .onChange(of: picks) { _, new in
            guard !new.isEmpty else { return }
            let items = new
            picks = []
            loadingCount = items.count
            Task {
                var images: [UIImage] = []
                for item in items {
                    if let data = try? await item.loadTransferable(type: Data.self), let ui = ImageCache.downsampled(data) {
                        images.append(ui)
                    }
                }
                loadingCount = 0
                guard !images.isEmpty else { return }
                if onSave != nil || images.count == 1 {
                    got(images[0])
                } else {
                    batchPhotos = images
                    showBatch = true
                }
            }
        }
        .alert("用 AI 识别这件？", isPresented: $askConsent) {
            Button("手动填写", role: .cancel) {
                store.setAIConsent(false)
                draft = Self.blankDraft
                phase = .review
            }
            Button("同意") {
                store.setAIConsent(true)
                runRecognition()
            }
        } message: {
            Text("抠好的单品图会发给 \(AIConfig.providerName)，只用来识别品类、颜色和款式。可在“我的”里关闭。")
        }
        .sensoryFeedback(.success, trigger: recognized) { _, new in new }
        .sensoryFeedback(.success, trigger: saved) { _, new in new }
    }

    /// 任务八：首饰/皮带/手表没确认材质前不能入库。
    private var saveBlocked: Bool {
        if draft.name.trimmingCharacters(in: .whitespaces).isEmpty { return true }
        return ItemReviewForm.missingMetalConfirmation(draft)
    }

    private var title: String {
        switch phase {
        case .choose: wishMode ? "拍一件想买的" : "添加单品"
        case .recognizing: "识别中"
        case .review: recognized ? "核对一下" : "填写单品"
        case .wished: "先配着看"
        }
    }

    // MARK: Choose

    private var chooseView: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("拍一张")
                .font(.serif(26))
                .foregroundStyle(Palette.ink)
                .padding(.top, 16)

            VStack(alignment: .leading, spacing: 8) {
                Text("这件大概是哪类？")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(Palette.secondary)
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(CaptureGuideKind.allCases) { k in
                            let on = captureKind == k
                            Button {
                                withAnimation(.snappy) { captureKind = k }
                            } label: {
                                Text(k.label)
                                    .font(.system(size: 14, weight: on ? .semibold : .regular))
                                    .foregroundStyle(on ? Palette.canvas : Palette.ink.opacity(0.8))
                                    .padding(.horizontal, 14)
                                    .frame(height: 36)
                                    .background(Capsule().fill(on ? Palette.green : Palette.surface))
                                    .overlay(Capsule().strokeBorder(on ? .clear : Palette.hairline, lineWidth: 1))
                            }
                            .buttonStyle(PressableStyle())
                            .accessibilityLabel("拍照品类 \(k.label)")
                        }
                    }
                }
                Text("选好后，拍照时屏幕上会有对应的辅助线和提示。")
                    .font(.system(size: 12))
                    .foregroundStyle(Palette.secondary)
            }
            .padding(.bottom, 4)

            Button { showCamera = true } label: {
                sourceRow(icon: "camera", title: "拍照")
            }
            .buttonStyle(PressableStyle())

            PhotosPicker(selection: $picks, maxSelectionCount: onSave == nil ? 20 : 1, matching: .images) {
                sourceRow(icon: "photo.on.rectangle", title: "从相册选")
            }
            .buttonStyle(PressableStyle())

            Button {
                image = nil
                recognized = false
                uncertain = []
                draft = Self.blankDraft
                phase = .review
            } label: {
                Text("手动填写")
                    .font(.system(size: 15))
                    .foregroundStyle(Palette.green)
                    .frame(maxWidth: .infinity)
                    .frame(height: 44)
            }

            if loadingCount > 0 {
                HStack(spacing: 10) {
                    ProgressView().tint(Palette.green)
                    Text("正在载入 \(loadingCount) 张照片…")
                        .font(.system(size: 15))
                        .foregroundStyle(Palette.secondary)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .card(padding: 14)
            }
        }
    }

    private func sourceRow(icon: String, title: String) -> some View {
        HStack(spacing: 14) {
            Image(systemName: icon)
                .font(.system(size: 20, weight: .regular))
                .foregroundStyle(Palette.green)
                .frame(width: 48, height: 48)
                .background(Palette.greenTint, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            Text(title).font(.system(size: 17, weight: .semibold)).foregroundStyle(Palette.ink)
            Spacer()
            Image(systemName: "chevron.right").font(.system(size: 13, weight: .semibold)).foregroundStyle(Palette.hairline)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .card(padding: 14)
        .contentShape(Rectangle())
    }

    // MARK: Recognizing

    private var recognizingView: some View {
        VStack(spacing: 18) {
            photo(height: 360)
                .overlay { ScanSweep() }
                .padding(.top, 16)
            ProgressView().tint(Palette.green)
        }
    }

    // MARK: Review

    private var reviewView: some View {
        VStack(alignment: .leading, spacing: 16) {
            if image != nil {
                photo(height: 320)
                    .overlay(alignment: .topTrailing) {
                        if recognized, let seconds {
                            Text("识别用时 \(seconds) 秒")
                                .font(.system(size: 12, weight: .medium))
                                .foregroundStyle(Palette.ink)
                                .padding(.horizontal, 10).padding(.vertical, 5)
                                .background(Palette.canvas.opacity(0.9), in: Capsule())
                                .padding(12)
                        }
                    }
                    .overlay(alignment: .bottomLeading) {
                        if let original {
                            Image(uiImage: original)
                                .resizable().scaledToFill()
                                .frame(width: 56, height: 56)
                                .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                                .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(Palette.canvas, lineWidth: 2))
                                .padding(12)
                        }
                    }
                    .padding(.top, 16)
            } else {
                Spacer().frame(height: 4)
            }

            if let errorText {
                HStack {
                    Text(errorText)
                        .font(.system(size: 14))
                        .foregroundStyle(Palette.ink)
                    Spacer()
                    if image != nil, store.state.aiConsent == true {
                        Button("再试一次") { runRecognition() }
                            .font(.system(size: 14, weight: .semibold))
                    }
                }
                .card(padding: 14)
            }

            ItemReviewForm(draft: $draft, uncertain: uncertain)
        }
    }

    private func detailLabel(_ k: String, _ v: String) -> some View {
        HStack {
            Text(k).foregroundStyle(Palette.secondary)
            Spacer()
            Text(v).foregroundStyle(Palette.ink).monospacedDigit()
        }
        .font(.system(size: 15))
        .padding(.trailing, 8)
    }

    private func photo(height: CGFloat) -> some View {
        Palette.surface
            .frame(height: height)
            .overlay {
                if let image { Image(uiImage: image).resizable().scaledToFit().padding(18) }
            }
            .clipShape(RoundedRectangle(cornerRadius: Layout.radius, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: Layout.radius, style: .continuous).strokeBorder(Palette.hairline, lineWidth: 1))
    }

    // MARK: Actions

    private func got(_ ui: UIImage) {
        errorText = nil
        recognized = false
        uncertain = []
        draft = Self.blankDraft
        let sourceConsent = store.recognitionConsentID
        recognitionID = nil
        image = ui
        original = ui
        startedAt = .now
        seconds = nil
        phase = .recognizing
        task?.cancel()
        task = Task {
            let cut = await Cutout.make(ui)
            guard !Task.isCancelled else { return }
            image = cut
            guard sourceConsent == store.recognitionConsentID else {
                errorText = "识别授权已变更，请手填或重新识别"
                phase = .review
                return
            }
            switch store.state.aiConsent {
            case .some(true): runRecognition()
            case .some(false): draft = Self.blankDraft; phase = .review
            case .none: askConsent = true
            }
        }
    }

    private func runRecognition() {
        guard let image, store.state.aiConsent == true else { return }
        errorText = nil
        phase = .recognizing
        let consentID = store.recognitionConsentID
        recognitionID = consentID
        let actionId = UUID().uuidString
        task?.cancel()
        task = Task {
            @MainActor func current() -> Bool {
                guard !Task.isCancelled else { return false }
                guard store.recognitionConsentID == consentID else {
                    errorText = "识别授权已变更，请手填或重新识别"
                    phase = .review
                    return false
                }
                return true
            }
            guard current() else { return }
            do {
                guard let jpeg = image.jpeg(maxEdge: 768, quality: 0.72) ?? image.jpegForUpload() else { throw RecognizeError.tooLarge }
                let guess = try await GarmentRecognizer.recognize(jpeg: jpeg, actionId: actionId)
                guard current() else { return }
                draft = Self.item(from: guess)
                uncertain = guess.uncertain
                if let startedAt { seconds = max(1, Int(Date.now.timeIntervalSince(startedAt).rounded())) }
                recognized = true
            } catch {
                guard current() else { return }
                errorText = (error as? LocalizedError)?.errorDescription ?? RecognizeError.unavailable.errorDescription
                recognized = false
            }
            phase = .review
        }
    }

    private func save() {
        let consentID = store.recognitionConsentID
        let recognized = self.recognized && recognitionID == consentID && store.state.aiConsent == true
        @MainActor func requestFlat(_ id: String) {
            guard recognitionID == consentID, let photo = original else { return }
            Task {
                guard store.recognitionConsentID == consentID else { return }
                await store.generateFlat(itemId: id, photo: photo)
            }
        }
        var item = draft
        item.name = item.name.trimmingCharacters(in: .whitespaces)
        if let onSave {
            onSave(item, image, original, recognized)
        } else if wishMode {
            if image == nil { item.img = "symbol:\(item.slot.symbol)" }
            let id = store.addWish(item, image: image, advice: nil)
            requestFlat(id)
            wishOutfits = store.wishOutfits(for: id)
            phase = .wished
            saved = true
            return
        } else if let image {
            let id = store.addItemReturningId(item, image: image, original: original, recognized: recognized)
            requestFlat(id)
        } else {
            store.addItem(item, image: nil, recognized: false)
        }
        saved = true
        dismiss()
    }

    /// The two outfits the wished-for piece makes right now, from the user's own wardrobe.
    private var wishedView: some View {
        VStack(alignment: .leading, spacing: 16) {
            if image != nil {
                photo(height: 260)
            }
            Text("放进想买的了。先配着看：")
                .font(.system(size: 15))
                .foregroundStyle(Palette.secondary)
            if wishOutfits.isEmpty {
                Text("等衣橱里再添几件就能配出整套")
                    .font(.system(size: 15))
                    .foregroundStyle(Palette.ink)
            }
            ForEach(Array(wishOutfits.enumerated()), id: \.offset) { _, pair in
                VStack(alignment: .leading, spacing: 10) {
                    Text(pair.occasion.rawValue)
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(Palette.green)
                        .padding(.horizontal, 8).padding(.vertical, 3)
                        .background(Palette.greenTint, in: Capsule())
                    FlatLay(items: pair.items)
                }
                .card(padding: 14)
            }
        }
    }

    static func item(from g: GarmentGuess) -> Item {
        let hex = g.colorHex.hasPrefix("#") && g.colorHex.count == 7 ? g.colorHex.uppercased() : "#8C8B88"
        let rated = (1...5).contains(g.formality)
        let lo = max(-20, min(g.minTemp, 38))
        let hi = max(lo + 2, min(g.maxTemp, 40))
        var item = Item(id: "draft", name: String(g.name.prefix(12)), slot: Slot(rawValue: g.slot) ?? .top,
                        color: hex, colorName: String(g.colorName.prefix(4)), tone: ColorTone(rawValue: g.tone) ?? .neutral,
                        isAccent: g.isAccent, style: [],
                        tags: g.tags.filter { GarmentRecognizer.tags.contains($0) },
                        formality: rated ? g.formality : blankDraft.formality, minTemp: lo, maxTemp: hi,
                        owned: true, img: "", source: "拍照识别", line: g.line, fit: g.fit, taste: g.taste)
        if !rated { item.formalityMayBeDefault = true }
        let style = g.styleName.trimmingCharacters(in: .whitespaces)
        item.styleName = style.isEmpty ? nil : String(style.prefix(10))
        item.priceTier = priceTiers.contains(g.priceTier) ? g.priceTier : nil
        let brand = g.brand.trimmingCharacters(in: .whitespaces)
        item.brand = brand.isEmpty ? nil : brand
        func clean(_ s: String) -> String? {
            let t = s.trimmingCharacters(in: .whitespaces)
            return t.isEmpty ? nil : String(t.prefix(12))
        }
        item.fabric = clean(g.fabric)
        item.collar = clean(g.collar)
        item.sleeve = clean(g.sleeve)
        item.thickness = clean(g.thickness)
        item.seasons = clean(g.seasons)
        item.occasions = clean(g.occasions)
        item.warmth = (1...5).contains(g.warmth) ? g.warmth : nil
        let c2 = g.colorHex2.uppercased()
        item.color2 = c2.hasPrefix("#") && c2.count == 7 && c2 != item.color.uppercased() ? c2 : nil
        item.recordLayerUncertainty(g.uncertain.map(\.field))
        SlotRules.classify(&item, aiKind: g.kind)
        GarmentRecognizer.applyAttrs(g, to: &item)
        return item
    }
}

extension Item {
    mutating func recordLayerUncertainty(_ fields: [String]) {
        let pending = fields.map { $0.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() }
            .filter { ["slot", "kind", "tags"].contains($0) }
        if !pending.isEmpty { unconfirmedAttributes = pending }
    }

    mutating func selectReviewedKind(_ chosen: GarmentKind) {
        if kind != chosen.rawValue { setMiddleLayer(false) }
        setKind(chosen)
        let pending = (unconfirmedAttributes ?? []).filter {
            !["slot", "kind"].contains($0.trimmingCharacters(in: .whitespacesAndNewlines).lowercased())
        }
        unconfirmedAttributes = pending.isEmpty ? nil : pending
    }

    mutating func setGarmentStyle(_ label: String, selected: Bool) {
        guard StyleProfileEngine.styles.contains(label) else { return }
        if selected {
            if !style.contains(label) { style.append(label) }
        } else {
            style.removeAll { $0 == label }
        }
    }
}

struct MiddleLayerToggle: View {
    @Binding var item: Item

    var body: some View {
        if item.slot == .top && !item.isOnePiece && !item.layerNeedsReview {
            Toggle("用作中间层", isOn: Binding(get: { item.confirmedMiddleLayer },
                                            set: { item.setMiddleLayer($0) }))
        }
    }
}

struct GarmentStyleMenu: View {
    @Binding var item: Item

    var body: some View {
        Menu {
            ForEach(StyleProfileEngine.styles, id: \.self) { label in
                Toggle(label, isOn: Binding(
                    get: { item.style.contains(label) },
                    set: { item.setGarmentStyle(label, selected: $0) }
                ))
            }
        } label: {
            HStack {
                Text("单品风格（选填）").foregroundStyle(Palette.secondary)
                Spacer()
                Text(item.style.isEmpty ? "未填" : item.style.joined(separator: "、"))
                    .foregroundStyle(item.style.isEmpty ? Palette.secondary : Palette.ink)
                    .lineLimit(1)
                Image(systemName: "chevron.up.chevron.down").font(.caption)
            }
            .font(.system(size: 15))
            .frame(minHeight: 44)
            .contentShape(Rectangle())
        }
    }
}

/// 识别结果的全字段终审表单：分组下拉，每行点开就能改，单件和批量录入共用。
struct ItemReviewForm: View {
    @Binding var draft: Item
    var uncertain: [GarmentGuess.Uncertain] = []

    @State private var editingAttr: ItemAttr?
    @State private var confirmed: Set<String> = []

    // MARK: 选项表

    static let categories = ["上装", "下装", "连衣裙", "外套", "鞋履", "包袋", "首饰", "帽子", "眼镜", "配饰"]
    static let otherAcc: [AccKind] = [.scarf, .belt, .watch, .tie]
    static let colorTiers: [(name: String, hex: String, tone: ColorTone)] = [
        ("黑色", "#1E1D1C", .neutral), ("白色", "#F2F0EA", .neutral), ("灰色", "#8C8B88", .neutral),
        ("藏青", "#2C3550", .cool), ("浅蓝", "#A9C2DD", .cool), ("卡其", "#C3A97E", .warm),
        ("棕色", "#6B4A35", .warm), ("酒红", "#6E2A2E", .warm), ("橄榄绿", "#6B6B3A", .warm),
    ]
    static let brights: [(name: String, hex: String, tone: ColorTone)] = [
        ("红色", "#C8372D", .warm), ("黄色", "#E3B23C", .warm), ("粉色", "#E8A3B5", .cool), ("橙色", "#E07A35", .warm),
    ]
    static let fits: [(label: String, fit: String, extreme: String?)] = [
        ("紧身", "slim", "tight"), ("修身", "slim", nil), ("合身", "regular", nil), ("微宽松", "loose", nil), ("Oversize（大廓形）", "loose", "oversize"),
    ]
    static let necks: [(label: String, key: String?)] = [
        ("无领", nil), ("高领", "turtle"), ("半高领", "turtle"), ("圆领", "crew"), ("V领", "v"),
        ("方领", "square"), ("衬衫领", "collar"), ("一字肩", nil), ("连帽", "crew"),
    ]
    static let sleeves = ["无袖", "短袖", "七分袖", "长袖"]

    // MARK: 品类读写

    static func category(_ i: Item) -> String {
        switch i.slot {
        case .top: return i.isOnePiece ? "连衣裙" : "上装"
        case .bottom: return "下装"
        case .outer: return "外套"
        case .shoes: return "鞋履"
        case .bag: return "包袋"
        case .acc:
            switch i.accKind {
            case .jewelry: return "首饰"
            case .hat: return "帽子"
            case .glasses: return "眼镜"
            default: return "配饰"
            }
        }
    }

    /// 改品类只换位置和子类，不清空其他已填字段。
    static func setCategory(_ c: String, on i: inout Item) {
        guard c != category(i) else { return }
        i.setMiddleLayer(false)
        func setAcc(_ k: AccKind) {
            i.setGroup(.acc)
            i.tags.removeAll { t in AccKind.allCases.contains { $0.rawValue == t } }
            i.tags.append(k.rawValue)
        }
        switch c {
        case "上装":
            i.setGroup(.tops)
            if i.slot != .top || i.isOnePiece {
                let k = GarmentKind.infer(i, keepSlot: false)
                i.setKind(k.map { $0.slot == .top && !$0.isOnePiece ? $0 : .tee } ?? .tee)
            }
        case "下装": i.setGroup(i.name.contains("裙") ? .skirts : .pants)
        case "连衣裙": i.setKind(.dress)
        case "外套":
            let k = GarmentKind.infer(i, keepSlot: false)
            i.setKind(k.map { $0.isOuter ? $0 : .jacket } ?? .jacket)
        case "鞋履": i.setGroup(.shoes)
        case "包袋": i.setGroup(.bags)
        case "首饰": setAcc(.jewelry)
        case "帽子": setAcc(.hat)
        case "眼镜": setAcc(.glasses)
        default: setAcc(i.accKind.flatMap { otherAcc.contains($0) ? $0 : nil } ?? .scarf)
        }
    }

    static func neckLabel(_ i: Item) -> String? {
        let c = (i.collar ?? "").replacingOccurrences(of: " ", with: "")
        if let hit = necks.first(where: { $0.label == c }) { return hit.label }
        if c.contains("连帽") { return "连帽" }
        switch i.neckline {
        case "v": return "V领"
        case "crew": return "圆领"
        case "turtle": return "高领"
        case "collar": return "衬衫领"
        case "square": return "方领"
        case "scoop": return "大 U 领"
        default: return c.isEmpty ? nil : c
        }
    }

    static func setNeck(_ label: String, on i: inout Item) {
        i.collar = label
        i.neckline = necks.first { $0.label == label }?.key
    }

    static func fitLabel(_ i: Item) -> String? {
        if i.fitExtreme == "tight" { return "紧身" }
        if i.fitExtreme == "oversize" { return "Oversize（大廓形）" }
        switch i.fit {
        case "slim": return "修身"
        case "regular": return "合身"
        case "loose": return "微宽松"
        default: return nil
        }
    }

    static func setFit(_ label: String, on i: inout Item) {
        guard let f = fits.first(where: { $0.label == label }) else { return }
        i.fit = f.fit
        i.fitExtreme = f.extreme
    }

    static func setColor(_ c: (name: String, hex: String, tone: ColorTone), bright: Bool, on i: inout Item) {
        i.colorName = c.name
        i.color = c.hex
        i.tone = c.tone
        i.isAccent = bright
    }

    // MARK: 视图

    private var cat: String { Self.category(draft) }
    private var isGarment: Bool { ["上装", "下装", "连衣裙", "外套"].contains(cat) }
    private var hasNeck: Bool { ["上装", "连衣裙", "外套"].contains(cat) }
    private var unsure: Set<String> {
        var fields = Set(uncertain.map(\.field)).subtracting(confirmed)
        if draft.slot != .acc {
            fields.subtract(["slot", "kind", "tags"])
            if draft.layerKindNeedsReview { fields.insert("slot") }
        }
        return fields
    }

    private var lengthKey: String? {
        switch draft.slot {
        case .outer: "coatLength"
        case .bottom: ItemAttrs.isPants(draft) ? "legLength" : "length"
        case .top: "length"
        default: nil
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            TextField("名字", text: $draft.name)
                .font(.serif(22))
                .foregroundStyle(Palette.ink)
                .padding(.vertical, 4)

            if !unsure.isEmpty {
                Label("标黄的几行 AI 拿不准，点开确认一下", systemImage: "exclamationmark.circle")
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(Self.amber)
            }

            if Self.needsMetalConfirm(draft) {
                metalConfirmBox
            }

            group("基础属性") {
                menuRow("品类", value: cat, options: Self.categories, flag: "slot") { Self.setCategory($0, on: &draft) }
                if cat == "配饰" {
                    menuRow("配饰类型", value: draft.accKind?.label, options: Self.otherAcc.map(\.label), flag: nil) { label in
                        if let k = Self.otherAcc.first(where: { $0.label == label }) {
                            draft.tags.removeAll { t in AccKind.allCases.contains { $0.rawValue == t } }
                            draft.tags.append(k.rawValue)
                        }
                    }
                }
                if draft.slot != .acc {
                    sheetRow("细分款式", attr: .slot, flag: "slot")
                }
                if let u = uncertain.first(where: { $0.field == "styleName" }), !u.options.isEmpty {
                    menuRow("款式名", value: draft.styleName, options: u.options, flag: "styleName") { draft.styleName = $0 }
                }
                MiddleLayerToggle(item: $draft).padding(.horizontal, 14)
                colorRow
                GarmentStyleMenu(item: $draft).padding(.horizontal, 14)
            }

            if isGarment {
                group("版型与轮廓") {
                    menuRow("版型宽松度", value: Self.fitLabel(draft), options: Self.fits.map(\.label), flag: "fit") { Self.setFit($0, on: &draft) }
                    keyRow("silhouette")
                    if let lengthKey { keyRow(lengthKey, flagKey: "length") }
                    if draft.slot == .bottom || draft.isOnePiece { keyRow("waistRise") }
                }
            }

            if draft.slot != .acc {
                group("面料与材质") {
                    sheetRow("面料", attr: .fabric, flag: nil)
                    keyRow("materialFeel")
                    if draft.slot != .bag && draft.slot != .shoes {
                        menuRow("厚度", value: ItemBands.thicknessLabel(draft), options: ItemBands.thickness.map(\.label), flag: nil) {
                            ItemBands.setThickness($0, on: &draft)
                        }
                    }
                }
            }

            if hasNeck {
                group("细节设计") {
                    menuRow("领口", value: Self.neckLabel(draft), options: Self.necks.map(\.label), flag: "neckline") { Self.setNeck($0, on: &draft) }
                    menuRow("袖长", value: draft.sleeve, options: Self.sleeves, flag: nil) { draft.sleeve = $0 }
                    keyRow("sleeveType")
                }
            }

            if ["首饰", "帽子", "眼镜"].contains(cat) || draft.accKind == .watch {
                group(cat == "首饰" ? "首饰细节" : "配饰细节") {
                    ForEach(ItemAttrs.keys(for: draft), id: \.self) { keyRow($0) }
                }
            }

            group("适用场景与温度") {
                menuRow("适宜温度", value: ItemBands.temps[ItemBands.tempIndex(draft)].label, options: ItemBands.temps.map(\.label), flag: nil) { label in
                    if let idx = ItemBands.temps.firstIndex(where: { $0.label == label }) { ItemBands.setTemp(idx, on: &draft) }
                }
                menuRow("适用场景", value: ItemBands.scene(draft), options: ItemBands.scenes, flag: nil) { ItemBands.setScene($0, on: &draft) }
            }

            group("其他") {
                menuRow("价位", value: draft.priceTier, options: AddItemSheet.priceTiers, flag: "priceTier") { draft.priceTier = $0 }
                sheetRow("品牌", attr: .brand, flag: nil)
            }
        }
        .sheet(item: $editingAttr) { attr in
            AttrPickerSheet(attr: attr, item: $draft)
                .presentationDetents([.height(attr == .brand ? 220 : attr == .slot ? 480 : 340)])
                .presentationBackground(Palette.canvas)
        }
    }

    static let amber = Color(hex: 0xB7791F)

    // MARK: 任务八 配饰材质一键确认

    /// 首饰强制确认材质：银/金/珍珠/亚克力（存进现有的 metal 格）。
    static let jewelryMetalOptions: [(label: String, value: String)] = [
        ("银", "silver"), ("金", "gold"), ("珍珠", "pearl"), ("亚克力", "acrylic"),
    ]
    /// 皮带/手表确认扣/表盘颜色：银/金/黑。
    static let buckleMetalOptions: [(label: String, value: String)] = [
        ("银", "silver"), ("金", "gold"), ("黑", "black"),
    ]

    static func needsMetalConfirm(_ i: Item) -> Bool {
        i.accKind == .jewelry || i.accKind == .belt || i.accKind == .watch
    }

    static func missingMetalConfirmation(_ item: Item) -> Bool {
        needsMetalConfirm(item) && item.metal == nil
    }

    static func metalConfirmOptions(_ i: Item) -> [(label: String, value: String)] {
        i.accKind == .jewelry ? jewelryMetalOptions : buckleMetalOptions
    }

    static func metalConfirmTitle(_ i: Item) -> String {
        switch i.accKind {
        case .jewelry: "确认材质"
        case .belt: "确认皮带扣颜色"
        default: "确认表盘颜色"
        }
    }

    /// 任务八：配饰识别后弹出的极简材质确认框——醒目的一行下拉，没选不能入库。
    private var metalConfirmBox: some View {
        let options = Self.metalConfirmOptions(draft)
        let current = options.first { $0.value == draft.metal }?.label
        return VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                Image(systemName: "hand.tap").font(.system(size: 13, weight: .semibold))
                Text("请确认一下").font(.system(size: 13, weight: .semibold))
            }
            .foregroundStyle(Palette.green)
            Menu {
                ForEach(options, id: \.value) { o in
                    Button {
                        draft.metal = o.value
                        confirmed.insert("metal")
                    } label: {
                        if draft.metal == o.value { Label(o.label, systemImage: "checkmark") } else { Text(o.label) }
                    }
                }
            } label: {
                rowLabel(Self.metalConfirmTitle(draft), value: current,
                         flagged: draft.metal == nil, chevron: "chevron.up.chevron.down")
            }
            .background(Palette.greenTint, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(draft.metal == nil ? Palette.green : Palette.hairline))
            if draft.metal == nil {
                Text("选好材质才能入库，方便以后按肤色自动配搭")
                    .font(.system(size: 12)).foregroundStyle(Palette.secondary)
            }
        }
    }

    private func group<Content: View>(_ title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title).font(.system(size: 13, weight: .semibold)).foregroundStyle(Palette.secondary)
            VStack(spacing: 0) { content() }
                .background(Palette.surface, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(Palette.hairline))
        }
    }

    private func rowLabel(_ title: String, value: String?, swatch: String? = nil, flagged: Bool, chevron: String) -> some View {
        HStack(spacing: 8) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.system(size: 15)).foregroundStyle(Palette.secondary)
                if flagged {
                    Text("请确认此选项").font(.system(size: 11, weight: .semibold)).foregroundStyle(Self.amber)
                }
            }
            Spacer(minLength: 8)
            if let swatch {
                Circle().fill(Color(hexString: swatch)).frame(width: 14, height: 14)
                    .overlay(Circle().strokeBorder(Palette.hairline))
            }
            Text(value ?? "未填")
                .font(.system(size: 15, weight: .medium))
                .foregroundStyle(value == nil ? Palette.secondary : Palette.ink)
                .lineLimit(1)
            Image(systemName: chevron).font(.system(size: 11, weight: .semibold)).foregroundStyle(Palette.secondary)
        }
        .padding(.horizontal, 14)
        .frame(minHeight: 50)
        .background(flagged ? Self.amber.opacity(0.10) : .clear)
        .overlay(alignment: .leading) {
            if flagged { Rectangle().fill(Self.amber).frame(width: 3) }
        }
        .overlay(alignment: .bottom) { Rectangle().fill(Palette.hairline.opacity(0.7)).frame(height: 0.5) }
        .contentShape(Rectangle())
    }

    private func menuRow(_ title: String, value: String?, options: [String], flag: String?, pick: @escaping (String) -> Void) -> some View {
        let flagged = flag.map { unsure.contains($0) } ?? false
        return Menu {
            ForEach(options, id: \.self) { o in
                Button {
                    pick(o)
                    if let flag { confirmed.insert(flag) }
                } label: {
                    if value == o { Label(o, systemImage: "checkmark") } else { Text(o) }
                }
            }
        } label: {
            rowLabel(title, value: value, flagged: flagged, chevron: "chevron.up.chevron.down")
        }
    }

    /// ItemAttrs 里的细节字段：存着的为准，没存时灰色显示推断值。
    private func keyRow(_ key: String, flagKey: String? = nil) -> some View {
        let option = ItemAttrs.options.first { $0.key == key }
        let stored = ItemAttrs.stored(draft, key)
        let shown = ItemAttrs.label(key, stored ?? ItemAttrs.resolved(draft, key))
        let flag = flagKey ?? key
        return Menu {
            ForEach(option?.values ?? [], id: \.0) { v in
                Button {
                    ItemAttrs.set(&draft, key, v.0)
                    confirmed.insert(flag)
                } label: {
                    if stored == v.0 { Label(v.1, systemImage: "checkmark") } else { Text(v.1) }
                }
            }
            Divider()
            Button("不确定") { ItemAttrs.set(&draft, key, nil); confirmed.insert(flag) }
        } label: {
            rowLabel(option?.label ?? key, value: shown, flagged: unsure.contains(flag), chevron: "chevron.up.chevron.down")
        }
    }

    private func sheetRow(_ title: String, attr: ItemAttr, flag: String?) -> some View {
        Button {
            editingAttr = attr
            if let flag, flag != "slot" { confirmed.insert(flag) }
        } label: {
            rowLabel(title, value: attr.value(draft), flagged: flag.map { unsure.contains($0) } ?? false, chevron: "chevron.right")
        }
        .buttonStyle(.plain)
    }

    /// 主颜色：没点开改过时保留 AI 的精确色值和名字。
    private var colorRow: some View {
        Menu {
            ForEach(Self.colorTiers, id: \.name) { c in
                Button {
                    Self.setColor(c, bright: false, on: &draft)
                    confirmed.insert("colorName")
                } label: {
                    if draft.colorName == c.name { Label(c.name, systemImage: "checkmark") } else { Text(c.name) }
                }
            }
            Menu("亮色（红、黄、粉等）") {
                ForEach(Self.brights, id: \.name) { c in
                    Button(c.name) {
                        Self.setColor(c, bright: true, on: &draft)
                        confirmed.insert("colorName")
                    }
                }
            }
            Button("其他（自己填）") {
                editingAttr = .color
                confirmed.insert("colorName")
            }
        } label: {
            rowLabel("主颜色", value: draft.colorName.isEmpty ? nil : draft.colorName, swatch: draft.color,
                     flagged: unsure.contains("colorName"), chevron: "chevron.up.chevron.down")
        }
    }
}

/// Editable attributes on the recognition result.
enum ItemAttr: String, Identifiable, CaseIterable {
    case slot, color, fabric, fit, collar, sleeve, thickness, seasons, occasions, price, brand
    var id: String { rawValue }
    static let grid: [ItemAttr] = [.slot, .color, .fabric, .fit, .collar, .sleeve, .thickness, .seasons, .occasions, .price]

    var label: String {
        switch self {
        case .slot: "品类"
        case .color: "颜色"
        case .fabric: "面料"
        case .fit: "版型"
        case .collar: "领型"
        case .sleeve: "袖长"
        case .thickness: "厚薄"
        case .seasons: "季节"
        case .occasions: "适合场合"
        case .price: "价位"
        case .brand: "品牌"
        }
    }

    var options: [String] {
        switch self {
        case .slot: []
        case .color: AddItemSheet.presetColors.map(\.0)
        case .fabric: ["棉", "羊毛", "羊绒", "真丝", "牛仔", "皮革", "亚麻", "针织", "涤纶"]
        case .fit: ["修身", "常规", "宽松"]
        case .collar: ["圆领", "V 领", "翻领", "高领", "立领", "连帽"]
        case .sleeve: ["无袖", "短袖", "五分袖", "长袖"]
        case .thickness: ["轻薄", "适中", "厚实"]
        case .seasons: ["春 / 秋", "夏", "冬", "四季"]
        case .occasions: ["通勤", "约会", "休闲", "运动", "正式"]
        case .price: AddItemSheet.priceTiers
        case .brand: []
        }
    }

    func value(_ i: Item) -> String? {
        switch self {
        case .slot: i.kindLabel
        case .color: i.colorName
        case .fabric: i.fabric
        case .fit: i.fit.map { ItemDetailView.fitLabel($0) }
        case .collar: i.collar
        case .sleeve: i.sleeve
        case .thickness: i.thickness
        case .seasons: i.seasons
        case .occasions: i.occasions
        case .price: i.priceTier
        case .brand: i.brand
        }
    }

    func set(_ v: String, on i: inout Item) {
        let t = v.trimmingCharacters(in: .whitespaces)
        let o: String? = t.isEmpty ? nil : t
        switch self {
        case .slot:
            if let k = GarmentKind.from(label: t.components(separatedBy: " · ").last ?? t) {
                i.selectReviewedKind(k)
            } else if let a = AccKind.allCases.first(where: { $0.label == t }) {
                i.setGroup(.acc)
                i.tags.removeAll { tag in AccKind.allCases.contains { $0.rawValue == tag } }
                i.tags.append(a.rawValue)
            } else if let g = WardrobeGroup.allCases.first(where: { $0.label == t }) {
                i.setGroup(g)
            } else if let s = Slot.allCases.first(where: { $0.label == t || $0.rawValue == t || t.contains($0.label) }) {
                i.slot = s
                i.kind = nil
                i.kind = GarmentKind.infer(i, keepSlot: true)?.rawValue
            }
        case .color:
            guard let o else { return }
            i.colorName = String(o.prefix(4))
            if let hex = AddItemSheet.presetColors.first(where: { $0.0 == o })?.1 { i.color = hex }
        case .fabric: i.fabric = o
        case .fit: i.fit = ["修身": "slim", "常规": "regular", "宽松": "loose"][t] ?? o
        case .collar: i.collar = o
        case .sleeve: i.sleeve = o
        case .thickness: i.thickness = o
        case .seasons: i.seasons = o
        case .occasions: i.occasions = o
        case .price: i.priceTier = o
        case .brand: i.brand = o
        }
    }
}

/// Tap a value or type your own.
struct AttrPickerSheet: View {
    let attr: ItemAttr
    @Binding var item: Item
    @Environment(\.dismiss) private var dismiss
    @State private var text = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text(attr.label).font(.serif(22)).foregroundStyle(Palette.ink).padding(.top, 24)
            if attr == .slot {
                KindPicker(item: $item) { dismiss() }
            }
            if !attr.options.isEmpty {
                FlowChips(options: attr.options, selected: attr.value(item)) { v in
                    attr.set(v, on: &item)
                    dismiss()
                }
            }
            if attr == .brand {
                BrandField(placeholder: "输入或挑一个品牌", onPick: { picked in
                    attr.set(picked, on: &item)
                    dismiss()
                }, text: $text)
            } else if attr != .slot && attr != .fit && attr != .price {
                HStack {
                    TextField("自己填", text: $text)
                        .padding(.horizontal, 14).frame(height: 46)
                        .card(padding: 0)
                        .submitLabel(.done)
                        .onSubmit(commit)
                    Button("好", action: commit)
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(Palette.green)
                }
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, Layout.margin)
        .onAppear { text = attr.options.isEmpty ? (attr.value(item) ?? "") : "" }
    }

    private func commit() {
        attr.set(text, on: &item)
        dismiss()
    }
}

/// Two levels: the group on top, its kinds below. Picking a kind closes the sheet.
struct KindPicker: View {
    @Binding var item: Item
    var onPicked: () -> Void
    @State private var group: WardrobeGroup = .tops

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            FlowChips(options: WardrobeGroup.allCases.map(\.label), selected: group.label) { v in
                if let g = WardrobeGroup.allCases.first(where: { $0.label == v }) {
                    withAnimation(.snappy) { group = g }
                }
            }
            Rectangle().fill(Palette.hairline).frame(height: 1)
            ScrollView {
                if group == .acc {
                    FlowChips(options: AccKind.allCases.map(\.label), selected: item.accKind?.label) { v in
                        ItemAttr.slot.set(v, on: &item)
                        onPicked()
                    }
                } else {
                    FlowChips(options: group.kinds.map(\.label),
                              selected: item.group == group ? item.garmentKind?.label : nil) { v in
                        ItemAttr.slot.set(v, on: &item)
                        onPicked()
                    }
                }
            }
            .scrollIndicators(.hidden)
        }
        .sensoryFeedback(.selection, trigger: group)
        .onAppear { group = item.group }
    }
}

/// A row of pill choices; the selected one is filled green.
private struct ChipRow: View {
    let options: [(String, String)]
    let selected: String
    let onSelect: (String) -> Void

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(options, id: \.1) { label, value in
                    let on = value == selected
                    Button { onSelect(value) } label: {
                        Text(label)
                            .font(.system(size: 15, weight: on ? .semibold : .regular))
                            .foregroundStyle(on ? Palette.canvas : Palette.ink.opacity(0.8))
                            .padding(.horizontal, 16)
                            .frame(height: 38)
                            .background(Capsule().fill(on ? Palette.green : Palette.surface))
                            .overlay(Capsule().strokeBorder(on ? .clear : Palette.hairline, lineWidth: 1))
                    }
                    .buttonStyle(PressableStyle())
                }
            }
        }
        .sensoryFeedback(.selection, trigger: selected)
    }
}

/// A soft light band sweeping down the photo while the AI reads it.
private struct ScanSweep: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var down = false

    var body: some View {
        GeometryReader { geo in
            LinearGradient(colors: [.clear, Palette.canvas.opacity(0.55), .clear], startPoint: .top, endPoint: .bottom)
                .frame(height: 90)
                .offset(y: down ? geo.size.height - 45 : -45)
                .opacity(reduceMotion ? 0 : 1)
        }
        .background(Palette.green.opacity(0.06))
        .clipShape(RoundedRectangle(cornerRadius: Layout.radius, style: .continuous))
        .allowsHitTesting(false)
        .onAppear {
            guard !reduceMotion else { return }
            withAnimation(.easeInOut(duration: 1.4).repeatForever(autoreverses: true)) { down = true }
        }
    }
}
