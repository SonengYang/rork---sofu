import SwiftUI

/// Batch add: recognise up to 20 album photos (two at a time), confirm the results one by one.
struct BatchAddView: View {
    let photos: [UIImage]
    var wishMode = false

    @Environment(SofuStore.self) private var store
    @Environment(\.dismiss) private var dismiss

    private enum Status: Equatable {
        case queued, cutting, recognizing
        case ready(draft: Item, uncertain: [GarmentGuess.Uncertain], seconds: Int, manual: Bool)
        case failed(String)
        case flating
        case saved
    }

    private struct Entry: Identifiable {
        let id = UUID()
        let original: UIImage
        var cutout: UIImage?
        var status: Status = .queued
    }

    struct ReviewTarget: Identifiable {
        let id = UUID()
        let entryId: UUID
        let image: UIImage
        let seconds: Int?
        let draft: Item
        let uncertain: [GarmentGuess.Uncertain]
        let manual: Bool
    }

    @State private var entries: [Entry] = []
    @State private var drawFlat = false
    @State private var running = 0
    @State private var askConsent = false
    @State private var review: ReviewTarget?
    @State private var tasks: [Task<Void, Never>] = []
    @State private var cancelled = false

    static let maxPhotos = 20
    static let lanes = 2

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    if !entries.isEmpty {
                        VStack(alignment: .leading, spacing: 8) {
                            HStack {
                                Text("共 \(entries.count) 件")
                                    .font(.system(size: 14, weight: .semibold))
                                    .foregroundStyle(Palette.ink)
                                Spacer()
                                Text("已添加 \(savedCount)")
                                    .font(.system(size: 14).monospacedDigit())
                                    .foregroundStyle(Palette.secondary)
                            }
                            ProgressView(value: Double(savedCount), total: Double(entries.count))
                                .progressViewStyle(.linear)
                                .tint(Palette.green)
                        }
                        .card(padding: 14)
                    }
                    ForEach(entries) { entry in
                        row(entry)
                    }
                }
                .padding(.horizontal, Layout.margin)
                .padding(.bottom, 28)
                .readableColumn()
                .animation(.smooth, value: progressKey)
            }
            .scrollBounceBehavior(.basedOnSize)
            .background(Palette.canvas)
            .navigationTitle("批量添加")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { cancelAll() }
                }
            }
            .safeAreaInset(edge: .bottom) {
                VStack(spacing: 8) {
                    if !wishMode && readyCount > 0 {
                        Toggle("另用 AI 生成平铺图（每件消耗额度）", isOn: $drawFlat)
                    }
                    if readyCount > 0 {
                        Button(wishMode ? "加入想买的（\(readyCount)）" : "把识别好的 \(readyCount) 件放进衣橱") { saveAllReady() }
                            .buttonStyle(OutlineButtonStyle())
                    }
                    Button("完成") { cancelAll() }
                        .buttonStyle(PrimaryButtonStyle())
                }
                .padding(.horizontal, Layout.margin)
                .padding(.vertical, 10)
                .background(Palette.canvas)
            }
        }
        .tint(Palette.green)
        .alert("用 AI 识别这些单品？", isPresented: $askConsent) {
            Button("手动填写", role: .cancel) {
                store.setAIConsent(false)
                pump()
            }
            Button("同意") {
                store.setAIConsent(true)
                pump()
            }
        } message: {
            Text("抠好的 \(photos.count) 张单品图会发给 \(AIConfig.providerName)，只用来识别品类、颜色和款式，每张消耗一次识别。可在“我的”里关闭。")
        }
        .sheet(item: $review) { target in
            BatchReviewSheet(target: target, wishMode: wishMode, onSave: { draft in
                saveDraft(target.entryId, draft)
                review = nil
            }, onDrop: {
                entries.removeAll { $0.id == target.entryId }
                review = nil
            })
            .presentationDetents([.large])
            .presentationBackground(Palette.canvas)
        }
        .onAppear {
            if entries.isEmpty {
                entries = photos.prefix(Self.maxPhotos).map { Entry(original: $0) }
                switch store.state.aiConsent {
                case .some(true), .some(false): pump()
                case .none: askConsent = true
                }
            }
        }
        .sensoryFeedback(.success, trigger: savedCount) { _, new in new > 0 }
    }

    // MARK: Rows

    private var savedCount: Int {
        entries.filter { entry in
            if case .saved = entry.status { return true } else { return false }
        }.count
    }
    private var progressKey: Int { entries.map { "\($0.id)—\(progress(of: $0))" }.hashValue }

    private func progress(of entry: Entry) -> Int {
        switch entry.status {
        case .queued: 0
        case .cutting: 1
        case .recognizing: 2
        case .ready: 3
        case .failed: 3
        case .flating: 4
        case .saved: 5
        }
    }

    /// 每件的进度百分比，行内直接显示。
    private func progressPercent(of entry: Entry) -> Int {
        switch entry.status {
        case .queued: 5
        case .cutting: 30
        case .recognizing: 60
        case .ready, .failed: 80
        case .flating: 92
        case .saved: 100
        }
    }

    private var readyCount: Int {
        entries.filter {
            bulkDraft($0) != nil
        }.count
    }

    private func row(_ entry: Entry) -> some View {
        HStack(spacing: 12) {
            Group {
                if let cut = entry.cutout {
                    Image(uiImage: cut).resizable().scaledToFit()
                } else {
                    Image(uiImage: entry.original).resizable().scaledToFill()
                }
            }
            .frame(width: 56, height: 56)
            .background(Palette.surface, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(Palette.hairline))

            VStack(alignment: .leading, spacing: 3) {
                Text(headline(entry.status))
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(Palette.ink)
                    .lineLimit(1)
                if case .ready(let draft, _, _, false) = entry.status, let match = possibleMatch(draft) {
                    HStack {
                        Thumb(ref: match.shownImg, tint: match.color, width: 32, height: 32)
                        Text("衣橱有相似单品，请核对").font(.caption)
                    }
                }
                Text(subline(entry.status))
                    .font(.system(size: 13))
                    .foregroundStyle(Palette.secondary)
                    .lineLimit(2)
            }

            Spacer(minLength: 0)

            switch entry.status {
            case .queued, .cutting, .recognizing, .flating:
                VStack(alignment: .trailing, spacing: 4) {
                    ProgressView(value: Double(progressPercent(of: entry)), total: 100)
                        .progressViewStyle(.linear)
                        .tint(Palette.green)
                        .frame(width: 64)
                    Text("\(progressPercent(of: entry))%")
                        .font(.system(size: 11, weight: .medium).monospacedDigit())
                        .foregroundStyle(Palette.secondary)
                }
            case .ready:
                Button("核对") { openReview(entry) }
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(Palette.green)
                    .buttonStyle(PressableStyle())
            case .failed:
                Button("手填") { openReview(entry) }
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(Palette.green)
                    .buttonStyle(PressableStyle())
                Button("重试") { retry(entry.id) }
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(Palette.green)
                    .buttonStyle(PressableStyle())
            case .saved:
                Image(systemName: "checkmark.circle.fill")
                    .font(.system(size: 20))
                    .foregroundStyle(Palette.green)
            }
        }
        .card(padding: 12)
    }

    private func headline(_ status: Status) -> String {
        switch status {
        case .queued: return "排队中"
        case .cutting: return "抠图中"
        case .recognizing: return "识别中"
        case .ready(let draft, _, _, let manual):
            return manual && draft.name.isEmpty ? "待填写" : draft.name
        case .failed: return "没认出来"
        case .flating: return "平铺图生成中"
        case .saved: return wishMode ? "已加入想买的" : "已放进衣橱"
        }
    }

    private func subline(_ status: Status) -> String {
        switch status {
        case .queued: return "马上就到"
        case .cutting: return "先在本机抠图"
        case .recognizing: return "AI 正在读这件"
        case .ready(let draft, _, let seconds, let manual):
            if manual && draft.name.isEmpty { return "点核对，自己填" }
            var parts = [draft.slot.label, draft.colorName]
            if seconds > 0 { parts.append("识别 \(seconds) 秒") }
            return parts.joined(separator: " · ")
        case .failed(let message): return message
        case .flating: return "AI 在画这件的平铺图"
        case .saved: return wishMode ? "已加入想买的" : "已放进衣橱，平铺图也画好了"
        }
    }

    // MARK: Pipeline

    private func pump() {
        guard !cancelled else { return }
        while running < Self.lanes, entries.contains(where: { $0.status == .queued }) {
            guard let idx = entries.firstIndex(where: { $0.status == .queued }) else { return }
            entries[idx].status = .cutting
            running += 1
            let id = entries[idx].id
            tasks.append(Task {
                await process(id)
                running -= 1
                pump()
            })
        }
    }

    private func process(_ id: UUID) async {
        guard let i = index(id) else { return }
        let cut = await Cutout.make(entries[i].original)
        guard Task.isCancelled == false, let j = index(id) else { return }
        entries[j].cutout = cut
        guard store.state.aiConsent == true else {
            entries[j].status = .ready(draft: AddItemSheet.manualReviewDraft, uncertain: [], seconds: 0, manual: true)
            return
        }
        entries[j].status = .recognizing
        let started = Date.now
        do {
            guard let jpeg = cut.jpeg(maxEdge: 768, quality: 0.72) ?? cut.jpegForUpload() else { throw RecognizeError.tooLarge }
            let guess = try await GarmentRecognizer.recognize(jpeg: jpeg, actionId: UUID().uuidString)
            guard !Task.isCancelled, let k = index(id) else { return }
            let seconds = max(1, Int(Date.now.timeIntervalSince(started).rounded()))
            entries[k].status = .ready(draft: AddItemSheet.item(from: guess), uncertain: guess.uncertain, seconds: seconds, manual: false)
        } catch {
            guard !Task.isCancelled, let k = index(id) else { return }
            let message = (error as? LocalizedError)?.errorDescription ?? RecognizeError.unavailable.errorDescription
            entries[k].status = .failed(message ?? "识别没成功，再试一次")
        }
    }

    private func retry(_ id: UUID) {
        guard review == nil, let i = index(id), case .failed = entries[i].status else { return }
        entries[i].status = .queued
        pump()
    }

    private func openReview(_ entry: Entry) {
        guard review == nil, let i = index(entry.id) else { return }
        let entry = entries[i]
        if case .failed = entry.status {
            review = ReviewTarget(entryId: entry.id, image: entry.cutout ?? entry.original, seconds: nil,
                                  draft: AddItemSheet.manualReviewDraft, uncertain: [], manual: true)
            return
        }
        guard case .ready(let draft, let uncertain, let seconds, let manual) = entry.status else { return }
        review = ReviewTarget(entryId: entry.id, image: entry.cutout ?? entry.original, seconds: seconds,
                              draft: draft, uncertain: uncertain, manual: manual)
    }

    private func saveDraft(_ id: UUID, _ raw: Item) {
        guard let i = index(id) else { return }
        var item = raw
        item.name = item.name.trimmingCharacters(in: .whitespaces)
        if item.name.isEmpty { item.name = item.slot.label }
        let entry = entries[i]
        let manual: Bool
        switch entry.status {
        case .failed: manual = true
        case .ready(_, _, _, let m): manual = m
        default: return
        }
        guard ItemReviewForm.canSubmit(raw, manual: manual) else { return }
        if wishMode {
            _ = store.addWish(item, image: entry.cutout ?? entry.original, advice: nil)
            entries[i].status = .saved
            return
        }
        if manual {
            _ = store.addItemReturningId(item, image: entry.cutout ?? entry.original, original: entry.original, recognized: false)
            entries[i].status = .saved
            return
        }
        if !drawFlat {
            _ = store.addItemReturningId(item, image: entry.cutout ?? entry.original, original: entry.original, recognized: true)
            entries[i].status = .saved
            return
        }
        entries[i].status = .flating
        let cut = entry.cutout
        let original = entry.original
        Task {
            let itemId = store.addItemReturningId(item, image: cut, original: original, recognized: !manual)
            // 平铺图画完这一件才算完成，行内能看到进度。
            await store.generateFlat(itemId: itemId, photo: original)
            if let k = index(id) { entries[k].status = .saved }
        }
    }

    private func possibleMatch(_ draft: Item) -> Item? {
        guard !wishMode, !draft.name.isEmpty, !draft.colorName.isEmpty else { return nil }
        return store.owned.first {
            $0.slot == draft.slot && $0.name == draft.name && $0.colorName == draft.colorName
        }
    }

    private func bulkDraft(_ entry: Entry) -> Item? {
        guard review?.entryId != entry.id, case .ready(let item, _, _, false) = entry.status,
              possibleMatch(item) == nil, ItemReviewForm.canSubmit(item, manual: false) else { return nil }
        return item
    }

    /// 一键把识别好的都放进衣橱。
    private func saveAllReady() {
        let all: [(UUID, Item)] = entries.compactMap { e in
            bulkDraft(e).map { (e.id, $0) }
        }
        for (id, item) in all where possibleMatch(item) == nil { saveDraft(id, item) }
    }

    private func index(_ id: UUID) -> Array<Entry>.Index? {
        entries.firstIndex { $0.id == id }
    }

    private func cancelAll() {
        cancelled = true
        tasks.forEach { $0.cancel() }
        tasks = []
        dismiss()
    }
}

/// One item of the batch, checked and saved.
private struct BatchReviewSheet: View {
    let target: BatchAddView.ReviewTarget
    let wishMode: Bool
    let onSave: (Item) -> Void
    let onDrop: () -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var draft: Item
    @State private var uncertain: [GarmentGuess.Uncertain]

    init(target: BatchAddView.ReviewTarget, wishMode: Bool, onSave: @escaping (Item) -> Void, onDrop: @escaping () -> Void) {
        self.target = target
        self.wishMode = wishMode
        self.onSave = onSave
        self.onDrop = onDrop
        _draft = State(initialValue: target.draft)
        _uncertain = State(initialValue: target.uncertain)
    }

    private var canSave: Bool {
        ItemReviewForm.canSubmit(draft, manual: target.manual)
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    Palette.surface
                        .frame(height: 300)
                        .overlay {
                            Image(uiImage: target.image).resizable().scaledToFit().padding(18)
                        }
                        .clipShape(RoundedRectangle(cornerRadius: Layout.radius, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: Layout.radius, style: .continuous).strokeBorder(Palette.hairline, lineWidth: 1))
                        .padding(.top, 16)

                    ItemReviewForm(draft: $draft, uncertain: uncertain)
                }
                .padding(.horizontal, Layout.margin)
                .padding(.bottom, 28)
                .readableColumn()
            }
            .scrollDismissesKeyboard(.interactively)
            .background(Palette.canvas)
            .navigationTitle(target.manual ? "填一下" : "核对一下")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("这张不用") { onDrop() }
                        .foregroundStyle(Palette.secondary)
                }
            }
            .safeAreaInset(edge: .bottom) {
                Button(wishMode ? "放进想买的" : "确认并入库") {
                    onSave(draft)
                    dismiss()
                }
                .buttonStyle(PrimaryButtonStyle())
                .disabled(!canSave)
                .opacity(canSave ? 1 : 0.5)
                .padding(.horizontal, Layout.margin)
                .padding(.vertical, 10)
                .background(Palette.canvas)
            }
        }
        .tint(Palette.green)
    }
}
