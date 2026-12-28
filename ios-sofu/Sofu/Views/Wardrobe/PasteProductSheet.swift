import SwiftUI
import PhotosUI

/// Paste a share text or link → read the product page → cut out the main picture → wishlist → two outfits.
struct PasteProductSheet: View {
    @Environment(SofuStore.self) private var store
    @Environment(\.dismiss) private var dismiss

    @State private var text = ""
    @State private var reading = false
    @State private var error: String?
    @State private var manual: Item?
    @State private var product: SharedProduct?
    @State private var pageEvidence: ProductPage?
    @State private var draft: Item?
    @State private var brand: BrandEntry?
    @State private var advice: SizeAdvice?
    @State private var photo: UIImage?
    @State private var photoItem: PhotosPickerItem?
    @State private var chartItem: PhotosPickerItem?
    @State private var showChartPicker = false
    @State private var askChartConsent = false
    @State private var readingChart = false
    @State private var chartNote: String?
    @State private var usedChart = false
    @State private var wishId: String?
    @State private var outfits: [(occasion: Occasion, items: [Item])] = []
    @State private var taobao = TaobaoFetcher()
    @State private var batch: [BatchRow] = []
    @FocusState private var focused: Bool

    /// One link in a multi-link paste.
    struct BatchRow: Identifiable {
        let id = UUID()
        let url: URL
        let platform: String
        var title = ""
        var page: ProductPage?
        var item: Item?
        var photo: UIImage?
        var failed: String?
        var added = false

        var name: String? { item?.name }
        var done: Bool { item != nil }
    }

    var body: some View {
        VStack(spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    SheetHeader(title: wishId != nil ? "这样配" : !batch.isEmpty ? "认出了几件" : draft == nil ? "粘贴商品链接" : "看好了")
                    if wishId != nil {
                        outfitsView
                    } else if !batch.isEmpty {
                        batchView
                    } else if let draft {
                        result(draft)
                    } else {
                        input
                    }
                }
                .padding(.horizontal, Layout.margin)
                .padding(.bottom, 20)
                .readableColumn()
            }
            .scrollDismissesKeyboard(.interactively)

            bottomBar
                .padding(.horizontal, Layout.margin)
                .padding(.vertical, 12)
                .readableColumn()
        }
        // The hidden browser that reads Taobao / Tmall pages.
        .background(alignment: .topLeading) {
            WebHost(webView: taobao.webView)
                .frame(width: 1, height: 1)
                .opacity(0.01)
                .allowsHitTesting(false)
                .accessibilityHidden(true)
        }
        .sheet(isPresented: Binding(get: { taobao.needsUser }, set: { if !$0 { taobao.cancel() } })) {
            NavigationStack {
                WebHost(webView: taobao.webView)
                    .ignoresSafeArea(edges: .bottom)
                    .navigationTitle("滑一下就好")
                    .navigationBarTitleDisplayMode(.inline)
                    .toolbar {
                        ToolbarItem(placement: .cancellationAction) {
                            Button("取消") { taobao.cancel() }
                        }
                    }
            }
        }
        .sheet(item: $manual) { item in
            ManualWishReview(item: item, picture: batch.first(where: { $0.id.uuidString == item.id })?.photo ?? photo,
                             details: batch.isEmpty ? pageEvidence?.listedDetails : batch.first(where: { $0.id.uuidString == item.id })?.page?.listedDetails,
                             onConfirm: finishManual)
        }
        .alert("用照片识别尺码表？", isPresented: $askChartConsent) {
            Button("不用", role: .cancel) {}
            Button("同意") {
                store.setAIConsent(true)
                showChartPicker = true
            }
        } message: {
            Text("截图会发给 \(AIConfig.providerName) 读出表格。")
        }
        .photosPicker(isPresented: $showChartPicker, selection: $chartItem, matching: .images)
        .onChange(of: chartItem) { _, item in
            guard let item else { return }
            Task { await readChart(item) }
        }
        .onChange(of: photoItem) { _, item in
            guard let item else { return }
            Task {
                if let data = try? await item.loadTransferable(type: Data.self), let img = ImageCache.downsampled(data) {
                    let cut = await Cutout.make(img)
                    withAnimation(.smooth) { photo = cut }
                }
                photoItem = nil
            }
        }
        .onDisappear { taobao.cancel() }
    }

    // MARK: Input

    private var input: some View {
        VStack(alignment: .leading, spacing: 12) {
            TextField("粘贴分享文字或链接", text: $text, axis: .vertical)
                .font(.system(size: 15))
                .lineLimit(3...6)
                .disabled(reading)
                .onChange(of: text) { _, _ in
                    product = nil; pageEvidence = nil
                    photo = nil
                    error = nil
                }
                .focused($focused)
                .card(padding: 14)

            if text.isEmpty {
                Button {
                    if let s = UIPasteboard.general.string { text = s }
                } label: {
                    Label("从剪贴板粘贴", systemImage: "doc.on.clipboard")
                        .font(.system(size: 15, weight: .medium))
                        .foregroundStyle(Palette.green)
                }
            }

            if reading {
                HStack(spacing: 8) {
                    ProgressView().controlSize(.small)
                    Text(taobao.active ? "正在打开商品页…" : "正在认这件商品…")
                        .font(.system(size: 14))
                        .foregroundStyle(Palette.secondary)
                }
            }
            if let error {
                Text(error)
                    .font(.system(size: 14))
                    .foregroundStyle(Color(hex: 0x9A3B2E))
                    .fixedSize(horizontal: false, vertical: true)
                if let product {
                    Button("手动补充商品信息") { startManual(product) }
                }
            }
        }
    }

    // MARK: Result

    @ViewBuilder
    private func result(_ item: Item) -> some View {
        PhotosPicker(selection: $photoItem, matching: .images) {
            ZStack {
                Palette.surface
                if let photo {
                    Image(uiImage: photo).resizable().scaledToFit().padding(16)
                } else {
                    RefImage(ref: item.img, tint: item.color)
                }
            }
            .frame(maxWidth: .infinity)
            .frame(height: 260)
            .clipShape(RoundedRectangle(cornerRadius: Layout.radius, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: Layout.radius, style: .continuous).strokeBorder(Palette.hairline, lineWidth: 1))
            .overlay(alignment: .bottomTrailing) {
                if photo == nil {
                    Label("加商品图", systemImage: "photo")
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(Palette.ink)
                        .padding(.horizontal, 10).padding(.vertical, 6)
                        .background(Palette.canvas.opacity(0.92), in: Capsule())
                        .padding(10)
                }
            }
        }
        .buttonStyle(PressableStyle())
        .accessibilityLabel(photo == nil ? "从相册选一张商品图" : "换一张商品图")

        VStack(alignment: .leading, spacing: 6) {
            TextField("名称", text: Binding(get: { draft?.name ?? "" }, set: { draft?.name = $0 }))
                .font(.system(size: 20, weight: .semibold))
                .foregroundStyle(Palette.ink)
            HStack(spacing: 6) {
                Circle().fill(Color(hexString: item.color)).frame(width: 10, height: 10)
                Text([brand?.name ?? item.brand, item.colorName, item.slot.label].compactMap { $0 }.joined(separator: " · "))
                    .font(.system(size: 15))
                    .foregroundStyle(Palette.secondary)
            }
            if let details = pageEvidence?.listedDetails, !details.isEmpty {
                Text("网页标注 · " + details).font(.footnote).foregroundStyle(Palette.secondary)
            }
            if let url = product?.url {
                Button { openProduct(url) } label: {
                    Label("打开商品页", systemImage: "safari")
                        .font(.system(size: 15, weight: .medium))
                        .foregroundStyle(Palette.green)
                }
                .buttonStyle(PressableStyle())
            }
        }

        let line = SizeAdvisor.line(for: item, profile: store.state.profile)
        if SizeAdvisor.category(for: item, line: line) != nil {
            if let advice {
                adviceCard(advice)
                    .transition(.opacity)
            }
            chartRow
        }

        let preview = store.wishOutfits(item: item)
        if !preview.isEmpty {
            VStack(alignment: .leading, spacing: 10) {
                SectionTitle(text: "和你的衣橱配")
                HStack(spacing: 10) {
                    ForEach(Array(preview.prefix(2).enumerated()), id: \.offset) { _, o in
                        VStack(alignment: .leading, spacing: 8) {
                            LazyVGrid(columns: [GridItem(.flexible(), spacing: 6), GridItem(.flexible(), spacing: 6)], spacing: 6) {
                                ForEach(o.items.prefix(4)) { it in
                                    Group {
                                        if it.id == item.id, let photo {
                                            Image(uiImage: photo).resizable().scaledToFit().padding(4)
                                        } else {
                                            RefImage(ref: it.shownImg, tint: it.color)
                                        }
                                    }
                                    .aspectRatio(1, contentMode: .fit)
                                    .background(Palette.canvas)
                                    .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                                }
                            }
                            Text(o.occasion.rawValue)
                                .font(.system(size: 13))
                                .foregroundStyle(Palette.secondary)
                        }
                        .card(padding: 10)
                        .frame(maxWidth: .infinity)
                    }
                }
            }
        }
    }

    private func adviceCard(_ advice: SizeAdvice) -> some View {
        let name = brand?.name ?? draft?.brand
        let past = store.state.sizeRecords.filter { r in name.map { r.brandName == $0 } ?? false }
        return VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                Text("建议 \(advice.size)")
                    .font(.serif(28))
                    .foregroundStyle(Palette.green)
                Spacer()
                Text(advice.confidence == "high" ? "合适" : advice.confidenceLabel)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(Palette.green)
            }
            Text(advice.reason)
                .font(.system(size: 15))
                .foregroundStyle(Palette.ink)
                .fixedSize(horizontal: false, vertical: true)
            if let between = advice.between {
                Text(between)
                    .font(.system(size: 14))
                    .foregroundStyle(Palette.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if !past.isEmpty {
                Rectangle().fill(Palette.green.opacity(0.15)).frame(height: 1)
                ForEach(past.prefix(3)) { r in
                    Text("之前买过 \(SizeAdvisor.categoryLabel(r.category)) \(r.size) · \(r.feelingLabel)")
                        .font(.system(size: 14))
                        .foregroundStyle(Palette.secondary)
                }
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Palette.greenTint, in: RoundedRectangle(cornerRadius: Layout.radius, style: .continuous))
    }

    private var chartRow: some View {
        VStack(alignment: .leading, spacing: 6) {
            Button {
                if store.state.aiConsent == true { showChartPicker = true } else { askChartConsent = true }
            } label: {
                HStack(spacing: 6) {
                    if readingChart { ProgressView().controlSize(.small) } else { Image(systemName: "tablecells") }
                    Text(usedChart ? "换一张尺码表截图" : "加尺码表截图")
                }
                .font(.system(size: 15, weight: .medium))
                .foregroundStyle(Palette.green)
            }
            .disabled(readingChart)
            if let chartNote {
                Text(chartNote)
                    .font(.system(size: 14))
                    .foregroundStyle(Palette.secondary)
            }
        }
    }

    // MARK: Outfits

    @ViewBuilder
    private var outfitsView: some View {
        if outfits.isEmpty {
            Text("已放进想买的。衣橱再多几件，就能配出整套。")
                .font(.system(size: 15))
                .foregroundStyle(Palette.secondary)
                .fixedSize(horizontal: false, vertical: true)
        } else {
            ForEach(Array(outfits.enumerated()), id: \.offset) { _, outfit in
                VStack(alignment: .leading, spacing: 10) {
                    Text(outfit.occasion.rawValue)
                        .font(.serif(20))
                        .foregroundStyle(Palette.ink)
                    if store.tryOnReady {
                        TryOnFrame(key: store.tryOnKey(outfit.items.map(\.id)), items: outfit.items,
                                   occasion: outfit.occasion, auto: false) {
                            FlatLay(items: outfit.items)
                        }
                    } else {
                        FlatLay(items: outfit.items)
                    }
                }
                .card(padding: 14)
            }
        }
    }

    // MARK: Batch

    @ViewBuilder
    private var batchView: some View {
        SectionTitle(text: "认出 \(batch.filter(\.done).count)/\(batch.count) 件")
        ForEach(batch) { row in
            HStack(spacing: 12) {
                ZStack {
                    Palette.surface
                    if let photo = row.photo {
                        Image(uiImage: photo).resizable().scaledToFit().padding(4)
                    } else if row.done {
                        Image(systemName: "bag")
                            .font(.system(size: 18))
                            .foregroundStyle(Palette.secondary)
                    } else if row.failed == nil {
                        ProgressView().controlSize(.small)
                    }
                }
                .frame(width: 52, height: 52)
                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(Palette.hairline, lineWidth: 1))

                VStack(alignment: .leading, spacing: 3) {
                    if let name = row.name {
                        Text(name)
                            .font(.system(size: 15, weight: .medium))
                            .foregroundStyle(Palette.ink)
                            .lineLimit(2)
                    } else if let failed = row.failed {
                        Button(row.title.isEmpty ? row.url.absoluteString : row.title) { openProduct(row.url) }
                            .lineLimit(2)
                        Text(failed)
                            .font(.system(size: 14))
                            .foregroundStyle(Color(hex: 0x9A3B2E))
                            .fixedSize(horizontal: false, vertical: true)
                    } else {
                        Text("正在认…")
                            .font(.system(size: 14))
                            .foregroundStyle(Palette.secondary)
                    }
                    if let details = row.page?.listedDetails, !details.isEmpty {
                        Text("网页标注 · " + details).font(.footnote).foregroundStyle(Palette.secondary)
                    }
                    if row.name == nil, row.failed == nil {
                        Text(SharedProduct(url: nil, title: "", platform: row.platform).platformLabel)
                            .font(.system(size: 13))
                            .foregroundStyle(Palette.secondary)
                    }
                }
                Spacer()
                if row.failed != nil {
                    Button("手填") {
                        startManual(SharedProduct(url: row.url, title: row.title, platform: row.platform), rowID: row.id)
                    }
                    .disabled(reading)
                } else if row.done {
                    if row.added {
                        Image(systemName: "checkmark")
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundStyle(Palette.green)
                    } else {
                        Button("放进想买的") { addBatchRow(row) }
                            .font(.system(size: 15, weight: .medium))
                            .foregroundStyle(Palette.green)
                    }
                }
            }
            .padding(12)
            .card(padding: 0)
        }
    }

    private func addBatchRow(_ row: BatchRow) {
        guard let current = batch.first(where: { $0.id == row.id }), !current.added,
              let item = current.item else { return }
        let b = store.brand(for: item)
        let advice = store.sizeAdvice(for: item, brand: b)
        _ = store.addWish(item, image: current.photo, advice: advice)
        if let i = batch.firstIndex(where: { $0.id == row.id }) {
            withAnimation(.smooth) { batch[i].added = true }
        }
    }

    private func applyPage(_ page: ProductPage?, to item: inout Item) {
        if let brand = page?.brand { item.brand = brand }
        if let fabric = page?.material { item.fabric = fabric }
        // Keep name, swatch and tone together. Manual drafts still require confirmation.
        if let color = page?.color {
            if let c = ItemReviewForm.colorTiers.first(where: { $0.name == color }) {
                ItemReviewForm.setColor(c, bright: false, on: &item)
            } else if let c = ItemReviewForm.brights.first(where: { $0.name == color }) {
                ItemReviewForm.setColor(c, bright: true, on: &item)
            }
        }
    }

    private func startManual(_ product: SharedProduct, rowID: UUID? = nil) {
        guard manual == nil, !reading else { return }
        var item = AddItemSheet.manualReviewDraft
        item.id = (rowID ?? UUID()).uuidString
        item.owned = false
        item.name = product.title
        item.link = product.url?.absoluteString
        let page = rowID.flatMap { id in batch.first { $0.id == id }?.page }
        applyPage(rowID == nil ? pageEvidence : page, to: &item)
        manual = item
    }

    private func finishManual(_ item: Item) {
        guard manual?.id == item.id, ItemReviewForm.canSubmit(item, manual: true) else { return }
        var value = item
        value.name = item.name.trimmingCharacters(in: .whitespacesAndNewlines)
        value.img = "symbol:\(item.slot.symbol)"
        if batch.isEmpty {
            guard product?.url?.absoluteString == value.link, wishId == nil else { return }
            let match = store.brand(for: value)
            brand = match
            advice = store.sizeAdvice(for: value, brand: match)
            draft = value
            error = nil
        } else {
            guard let i = batch.firstIndex(where: { $0.id.uuidString == value.id }),
                  batch[i].failed != nil, !batch[i].added, batch[i].url.absoluteString == value.link else { return }
            batch[i].item = value
            batch[i].failed = nil
        }
        manual = nil
    }

    // MARK: Bottom

    @ViewBuilder
    private var bottomBar: some View {
        if wishId != nil {
            Button("完成") { dismiss() }
                .buttonStyle(PrimaryButtonStyle())
        } else if let draft {
            HStack(spacing: 12) {
                Button("重来") {
                    withAnimation(.smooth) { reset() }
                }
                .buttonStyle(OutlineButtonStyle())
                Button("放进想买的") {
                    let id = store.addWish(draft, image: photo, advice: advice)
                    let found = store.wishOutfits(for: id)
                    withAnimation(.smooth) {
                        outfits = found
                        wishId = id
                    }
                }
                .buttonStyle(PrimaryButtonStyle())
                .disabled(draft.name.trimmingCharacters(in: .whitespaces).isEmpty)
            }
        } else if !batch.isEmpty {
            if batch.contains(where: { $0.done && !$0.added }) {
                Button("都放进想买的") {
                    for row in batch where row.done && !row.added { addBatchRow(row) }
                }
                .buttonStyle(PrimaryButtonStyle())
            } else {
                Button("完成") { dismiss() }
                    .buttonStyle(PrimaryButtonStyle())
            }
        } else {
            Button("识别") { Task { await recognize() } }
                .buttonStyle(PrimaryButtonStyle())
                .disabled(text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || reading)
                .opacity(text.isEmpty ? 0.5 : 1)
        }
    }

    private func reset() {
        draft = nil; product = nil; pageEvidence = nil; brand = nil; advice = nil
        photo = nil; photoItem = nil; chartItem = nil; chartNote = nil; usedChart = false
        error = nil; wishId = nil; outfits = []
    }

    // MARK: Actions

    private func fetchPage(_ p: SharedProduct) async -> ProductPage? {
        guard let url = p.url else { return nil }
        switch p.platform {
        case "jd": return await ProductFetcher.jd(url)
        case "taobao": return await taobao.fetch(url)
        default: return await ProductFetcher.generic(url)
        }
    }

    // MARK: Batch pipeline

    private func runBatch(_ links: [URL]) async {
        error = nil
        batch = links.map { BatchRow(url: $0, platform: ShareParser.platform($0)) }
        reading = true
        let indices = Array(batch.indices)
        // 淘宝走隐藏浏览器，一次只能读一页，单独一条顺序；其余链接两条并行。
        let taobaoLane = indices.filter { batch[$0].platform == "taobao" }
        let otherLane = indices.filter { batch[$0].platform != "taobao" }
        await withTaskGroup(of: Void.self) { group in
            for lane in [taobaoLane, otherLane] where !lane.isEmpty {
                group.addTask {
                @MainActor in
                    for i in lane {
                        let row = await process(self.batch[i])
                        self.batch[i] = row
                    }
                }
            }
        }
        reading = false
    }

    private func process(_ row: BatchRow) async -> BatchRow {
        var r = row
        var p = SharedProduct(url: row.url, title: "", platform: row.platform)
        let page = await fetchPage(p)
        r.page = page
        var title = page?.title ?? ""
        if row.platform != "web", title.count < 4, let fetched = await ShareParser.fetchTitle(row.url) { title = fetched }
        r.title = title
        if let first = page?.images.first, let img = await ProductFetcher.download(first) {
            r.photo = await Cutout.make(img)
        }
        guard title.count >= 2 else {
            r.failed = "没读到商品名"
            return r
        }
        p.title = title
        do {
            let guess = try await ProductRecognizer.fromTitle(title, actionId: UUID().uuidString)
            var item = SofuStore.draft(from: guess, product: p)
            applyPage(page, to: &item)
            if item.name.trimmingCharacters(in: .whitespaces).isEmpty { item.name = item.slot.label }
            r.item = item
        } catch {
            r.failed = "未识别，请手填"
        }
        return r
    }

    /// Open the product in its app (Taobao / JD scheme) and fall back to the browser.
    private func openProduct(_ url: URL) {
        let host = url.host()?.lowercased() ?? ""
        var appURL: URL?
        if host.contains("taobao") || host.contains("tmall") || host.contains("tb.cn") {
            var c = URLComponents(url: url, resolvingAgainstBaseURL: false)
            c?.scheme = "taobao"
            appURL = c?.url
        } else if host.contains("jd.com") || host.hasSuffix("3.cn") {
            var c = URLComponents(string: "openapp.jdmobile://virtual")
            c?.queryItems = [URLQueryItem(name: "params",
                                           value: "{\"category\":\"jump\",\"des\":\"url\",\"url\":\"\(url.absoluteString)\"}")]
            appURL = c?.url
        }
        guard let appURL else {
            UIApplication.shared.open(url)
            return
        }
        UIApplication.shared.open(appURL) { ok in
            if !ok { UIApplication.shared.open(url) }
        }
    }

    private func recognize() async {
        guard !reading, manual == nil, draft == nil, batch.isEmpty else { return }
        focused = false
        product = nil; pageEvidence = nil
        photo = nil
        let links = ShareParser.allLinks(text)
        if links.count >= 2 {
            await runBatch(links)
            return
        }
        error = nil
        reading = true
        defer { reading = false }
        var p = ShareParser.parse(text)
        let page = await fetchPage(p)
        pageEvidence = page
        if let page, page.title.count >= (p.platform == "web" ? 2 : 4), page.title.count > p.title.count || p.title.count < 6 {
            p.title = page.title
        }
        if p.platform != "web", p.title.count < 4, let url = p.url, let fetched = await ShareParser.fetchTitle(url) {
            p.title = fetched
        }
        async let picture: UIImage? = {
            guard let first = page?.images.first, let img = await ProductFetcher.download(first) else { return nil }
            return await Cutout.make(img)
        }()
        guard p.title.count >= 2 else {
            product = p
            photo = await picture
            error = "未读到商品名，请补充名称和属性。"
            return
        }
        do {
            let guess = try await ProductRecognizer.fromTitle(p.title, actionId: UUID().uuidString)
            var item = SofuStore.draft(from: guess, product: p)
            applyPage(page, to: &item)
            let b = store.brand(for: item)
            let cut = await picture
            withAnimation(.smooth) {
                product = p
                draft = item
                brand = b
                photo = cut
                advice = store.sizeAdvice(for: item, brand: b)
            }
        } catch RecognizeError.notClothing {
            _ = await picture
            error = "这件看起来不是衣服、鞋、包或配饰。"
        } catch {
            product = p
            photo = await picture
            self.error = (error as? LocalizedError)?.errorDescription ?? "暂时没认出来，稍后再试一次。"
        }
    }

    private func readChart(_ pick: PhotosPickerItem) async {
        guard let item = draft else { return }
        readingChart = true
        chartNote = nil
        defer { readingChart = false; chartItem = nil }
        guard let data = try? await pick.loadTransferable(type: Data.self),
              let jpeg = ImageCache.downsampled(data)?.jpegForUpload() else {
            chartNote = "这张图打不开，换一张试试。"
            return
        }
        do {
            let chart = try await ProductRecognizer.readSizeChart(jpeg: jpeg, actionId: UUID().uuidString)
            let next = store.sizeAdvice(for: item, brand: brand, screen: chart)
            withAnimation(.smooth) {
                if let next { advice = next }
                usedChart = true
                chartNote = next == nil ? "读到了表，还缺身高体重。" : "已按这张表重算。"
            }
        } catch RecognizeError.notChart {
            chartNote = "这张图里没找到尺码表。"
        } catch {
            chartNote = (error as? LocalizedError)?.errorDescription ?? "没读出来，稍后再试。"
        }
    }
}

private struct ManualWishReview: View {
    @State private var draft: Item
    let picture: UIImage?
    let details: String?
    let onConfirm: (Item) -> Void
    @Environment(\.dismiss) private var dismiss

    init(item: Item, picture: UIImage?, details: String?, onConfirm: @escaping (Item) -> Void) {
        _draft = State(initialValue: item)
        self.picture = picture
        self.details = details
        self.onConfirm = onConfirm
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                if let picture {
                    Image(uiImage: picture).resizable().scaledToFit().frame(height: 140)
                }
                if let details, !details.isEmpty {
                    Text("网页标注 · " + details).font(.footnote).foregroundStyle(Palette.secondary)
                }
                ItemReviewForm(draft: $draft).padding()
            }
            .navigationTitle("补充商品信息")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("取消") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("确认") { onConfirm(draft) }
                        .disabled(!ItemReviewForm.canSubmit(draft, manual: true))
                }
            }
        }
    }
}
