import SwiftUI

struct WardrobeView: View {
    @Environment(SofuStore.self) private var store
    @State private var showWishes = false
    /// 衣橱第一层：6 个分类（首饰、帽子、眼镜、手表等都归在配饰）。
    static let tabsList = ["上装", "下装", "外套", "鞋履", "包袋", "配饰"]
    @State private var group = "上装"
    /// Second level: "" all, a GarmentKind / AccKind rawValue, or "other".
    @State private var sub = ""
    @State private var tryOn: Item?
    @State private var showAdd = false
    @State private var showPaste = false
    @State private var gapTick = 0
    @State private var batch = false
    @State private var selected: Set<String> = []
    @State private var toast: String?
    @State private var batchTick = 0
    @State private var showHamper = false

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @State private var opened = false
    @State private var opening: String?
    private let folderColumns = Array(repeating: GridItem(.flexible(), spacing: 16), count: 2)
    private let columns = Array(repeating: GridItem(.flexible(), spacing: 8), count: 3)

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    header
                    tabs
                    categories
                    if showWishes {
                        if opened { wishGrid }
                        else { GapPlanSection { item in tryOn = item } }
                    } else if store.owned.isEmpty {
                        emptyCloset
                    } else if opened {
                        ownedGrid
                        stowedSection
                    }
                }
                .padding(.horizontal, 16)
                .padding(.bottom, 96)
                .readableColumn()
            }
            .background(Palette.canvas)
            .toolbar(.hidden, for: .navigationBar)
            .overlay(alignment: .bottom) {
                VStack(spacing: 10) {
                    if let t = toast {
                        ToastBanner(text: t)
                            .transition(.move(edge: .bottom).combined(with: .opacity))
                            .task(id: t) {
                                try? await Task.sleep(for: .seconds(2.2))
                                withAnimation(.smooth) { if toast == t { toast = nil } }
                            }
                    }
                    if batch { batchBar.transition(.move(edge: .bottom).combined(with: .opacity)) }
                }
            }
            .sensoryFeedback(.success, trigger: batchTick)
            .overlay(alignment: .bottomTrailing) {
                if !batch {
                Button { showAdd = true } label: {
                    Image(systemName: "camera")
                        .font(.system(size: 22, weight: .medium))
                        .foregroundStyle(Palette.canvas)
                        .frame(width: 60, height: 60)
                        .background(Palette.green, in: Circle())
                }
                .buttonStyle(PressableStyle())
                .padding(Layout.margin)
                .accessibilityLabel("拍一件")
                }
            }
        }
        .sheet(item: $tryOn) { item in
            TryOnSheet(item: item)
                .presentationDetents([.large])
                .presentationBackground(Palette.canvas)
        }
        .sheet(isPresented: $showAdd) {
            AddItemSheet(wishMode: showWishes)
                .presentationBackground(Palette.canvas)
        }
        .sheet(isPresented: $showHamper) {
            HamperView()
                .presentationDetents([.large])
                .presentationBackground(Palette.canvas)
        }
        .sheet(isPresented: $showPaste) {
            PasteProductSheet()
                .presentationDetents([.large])
                .presentationBackground(Palette.canvas)
        }
    }

    private var header: some View {
        HStack(alignment: .center) {
            Text("衣橱")
                .font(.serif(28))
                .foregroundStyle(Palette.ink)
            Spacer()
            if !showWishes {
                let n = store.hamperItems.count
                Button { showHamper = true } label: {
                    Label(n > 0 ? "洗护 \(n)" : "洗护", systemImage: "washer")
                        .font(.system(size: 14, weight: .medium))
                        .foregroundStyle(n > 0 ? Palette.canvas : Palette.ink)
                        .padding(.horizontal, 12)
                        .frame(height: 44)
                        .background(Capsule().fill(n > 0 ? Palette.green : .clear))
                        .overlay(Capsule().strokeBorder(n > 0 ? .clear : Palette.hairline, lineWidth: 1))
                }
                .buttonStyle(PressableStyle())
                .accessibilityLabel("脏衣篓，\(n) 件")
                Button {
                    withAnimation(.smooth) { batch.toggle(); selected = [] }
                } label: {
                    Text(batch ? "完成" : "批量管理")
                        .font(.system(size: 14, weight: .medium))
                        .foregroundStyle(batch ? Palette.green : Palette.ink)
                        .padding(.horizontal, 14)
                        .frame(height: 44)
                        .overlay(Capsule().strokeBorder(Palette.hairline, lineWidth: 1))
                }
                .buttonStyle(PressableStyle())
            }
            Button { showPaste = true } label: {
                Image(systemName: "link")
                    .font(.system(size: 17, weight: .medium))
                    .foregroundStyle(Palette.ink)
                    .frame(width: 44, height: 44)
                    .overlay(Circle().strokeBorder(Palette.hairline, lineWidth: 1))
            }
            .accessibilityLabel("粘贴商品链接")
        }
        .padding(.top, 12)
    }

    private var tabs: some View {
        HStack(spacing: 4) {
            tab("我的衣服 \(store.owned.count)", on: !showWishes) { showWishes = false }
            tab("想买的 \(store.wishlist.count)", on: showWishes) { showWishes = true; batch = false; selected = [] }
        }
        .padding(4)
        .background(Palette.surface, in: Capsule())
        .overlay(Capsule().strokeBorder(Palette.hairline, lineWidth: 1))
        .sensoryFeedback(.selection, trigger: showWishes)
    }

    private func tab(_ text: String, on: Bool, action: @escaping () -> Void) -> some View {
        Button { withAnimation(.snappy) { action() } } label: {
            Text(text)
                .font(.system(size: 15, weight: on ? .semibold : .regular))
                .foregroundStyle(on ? Palette.canvas : Palette.ink)
                .frame(maxWidth: .infinity)
                .frame(minHeight: 44)
                .background(Capsule().fill(on ? Palette.green : .clear))
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
    }

    private func folder(_ title: String, items: [Item]) -> some View {
        let spread = opening == title
        let photos = Array(items.lazy.filter { !$0.shownImg.isEmpty && !$0.shownImg.hasPrefix("symbol:") }.prefix(3))
        return Button {
            guard opening == nil else { return }
            group = title
            sub = ""
            if reduceMotion { opened = true }
            else { withAnimation(.easeOut(duration: 0.18)) { opening = title } }
        } label: {
            Color.clear.aspectRatio(176.0 / 144, contentMode: .fit)
                .overlay {
                    GeometryReader { geo in
                        let w = geo.size.width
                        let h = geo.size.height
                        ZStack(alignment: .bottom) {
                            ZStack(alignment: .topLeading) {
                                RoundedRectangle(cornerRadius: 12).frame(width: w * 0.48, height: h * 0.32)
                                RoundedRectangle(cornerRadius: 16).padding(.top, h * 0.1)
                            }
                            .foregroundStyle(reduceTransparency ? Palette.greenTint : Palette.green.opacity(0.22))
                            ForEach(Array(photos.enumerated()), id: \.element.id) { index, item in
                                let position = CGFloat(index) - CGFloat(photos.count - 1) / 2
                                Thumb(ref: item.shownImg, tint: item.color, width: w * 0.34, height: h * 0.56, radius: 8)
                                    .rotationEffect(.degrees(Double(position) * (spread ? 15 : 6)))
                                    .offset(x: position * w * (spread ? 0.22 : 0.15), y: -h * (spread ? 0.39 : 0.29))
                            }
                            HStack(spacing: 8) {
                                Text(title).font(.headline)
                                Spacer(minLength: 0)
                                Text(items.count.formatted()).font(.subheadline.monospacedDigit())
                            }
                            .foregroundStyle(Palette.ink)
                            .padding(.horizontal, 16)
                            .frame(width: w, height: max(44, h * 0.48))
                            .background {
                                if reduceTransparency { Palette.surface }
                                else { Rectangle().fill(.regularMaterial) }
                            }
                            .clipShape(RoundedRectangle(cornerRadius: 16))
                            .overlay(RoundedRectangle(cornerRadius: 16).strokeBorder(Palette.hairline))
                        }
                        .frame(width: w, height: h)
                    }
                }
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(title) \(items.count)")
    }

    private var categories: some View {
        VStack(alignment: .leading, spacing: 8) {
            if opened {
                Button {
                    opened = false
                    sub = ""
                } label: {
                    Label("全部分类", systemImage: "chevron.left").frame(minHeight: 44)
                }
                .foregroundStyle(Palette.green)
                Text(group).font(.headline)
                let subs = subOptions
                if subs.count > 1 {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) {
                            subChip("全部", on: sub.isEmpty) { sub = "" }
                            ForEach(subs, id: \.key) { s in
                                subChip("\(s.label) \(s.count)", on: sub == s.key) { sub = s.key }
                            }
                        }
                    }
                    .id(group)
                    .transition(.opacity)
                }
            } else {
                let groups = Dictionary(grouping: showWishes ? store.wishlist : store.owned.filter { $0.stowed != true }, by: Self.tab(of:))
                LazyVGrid(columns: folderColumns, spacing: 32) {
                    ForEach(Self.tabsList, id: \.self) { title in
                        folder(title, items: groups[title] ?? [])
                    }
                }
            }
        }
        .task(id: opening) {
            guard let target = opening else { return }
            do { try await Task.sleep(for: .milliseconds(190)) } catch { return }
            guard opening == target else { return }
            opened = true
            opening = nil
        }
        .sensoryFeedback(.selection, trigger: group)
        .sensoryFeedback(.selection, trigger: sub)
        .onChange(of: showWishes) { opening = nil; opened = false; sub = "" }
        .onChange(of: subOptions.map(\.key)) { _, keys in
            if !sub.isEmpty, !keys.contains(sub) { sub = "" }
        }
    }

    /// Pieces of the chosen group in the current tab.
    private var groupItems: [Item] {
        (showWishes ? store.wishlist : store.owned.filter { $0.stowed != true }).filter { Self.tab(of: $0) == group }
    }

    static func tab(of i: Item) -> String {
        let c = ItemReviewForm.category(i)
        if c == "连衣裙" { return "下装" }
        return ["首饰", "帽子", "眼镜", "配饰"].contains(c) ? "配饰" : c
    }

    private func subKey(_ i: Item) -> String {
        if i.isOnePiece { return GarmentKind.dress.rawValue }
        if group == "配饰" { return i.accKind?.rawValue ?? "other" }
        return i.garmentKind?.rawValue ?? "other"
    }

    /// Second-level chips: only kinds the tab has, in the fixed order, "其他" last.
    private var subOptions: [(key: String, label: String, count: Int)] {
        let counts = Dictionary(grouping: groupItems, by: subKey).mapValues(\.count)
        var out: [(key: String, label: String, count: Int)] = []
        if group == "配饰" {
            for k in AccKind.allCases { if let n = counts[k.rawValue] { out.append((k.rawValue, k.label, n)) } }
        } else {
            for k in GarmentKind.allCases { if let n = counts[k.rawValue] { out.append((k.rawValue, k.label, n)) } }
        }
        if let n = counts["other"] { out.append(("other", "其他", n)) }
        return out
    }

    private var filtered: [Item] {
        sub.isEmpty ? groupItems : groupItems.filter { subKey($0) == sub }
    }

    private func subChip(_ text: String, on: Bool, action: @escaping () -> Void) -> some View {
        Button { withAnimation(.snappy) { action() } } label: {
            Text(text)
                .font(.system(size: 13, weight: on ? .semibold : .regular))
                .foregroundStyle(on ? Palette.green : Palette.secondary)
                .padding(.horizontal, 12)
                .frame(height: 44)
                .background(Capsule().fill(on ? Palette.greenTint : .clear))
                .overlay(Capsule().strokeBorder(on ? Palette.green.opacity(0.4) : Palette.hairline))
        }
        .buttonStyle(.plain)
    }

    private var emptyCloset: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("衣橱还是空的")
                .font(.system(size: 17, weight: .semibold))
                .foregroundStyle(Palette.ink)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .card(padding: 16)
    }

    private var ownedGrid: some View {
        let list = filtered
        return LazyVGrid(columns: columns, spacing: 8) {
            ForEach(list) { item in
                ownedCell(item)
            }
        }
    }

    @ViewBuilder
    private func ownedCell(_ item: Item) -> some View {
        if batch {
            let on = selected.contains(item.id)
            Button {
                withAnimation(.snappy) { if on { selected.remove(item.id) } else { selected.insert(item.id) } }
            } label: {
                tile(item, badge: nil)
                    .overlay(alignment: .topLeading) {
                        Image(systemName: on ? "checkmark.circle.fill" : "circle")
                            .font(.system(size: 22))
                            .foregroundStyle(on ? Palette.green : Color.white)
                            .shadow(color: .black.opacity(0.25), radius: 2)
                            .padding(6)
                    }
            }
            .buttonStyle(PressableStyle())
            .sensoryFeedback(.selection, trigger: on)
            .accessibilityLabel(item.name + (on ? "，已选" : ""))
        } else {
            NavigationLink {
                ItemDetailView(itemId: item.id)
            } label: {
                tile(item, badge: nil)
            }
            .buttonStyle(PressableStyle())
            .accessibilityLabel(item.name)
        }
    }

    /// 换季收纳的衣服：不进推荐，单独一组。
    @ViewBuilder
    private var stowedSection: some View {
        let list = store.owned.filter { $0.stowed == true && Self.tab(of: $0) == group }
        if !list.isEmpty {
            VStack(alignment: .leading, spacing: 10) {
                Text("已收纳 \(list.count)")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(Palette.secondary)
                    .padding(.top, 8)
                LazyVGrid(columns: columns, spacing: 8) {
                    ForEach(list) { item in
                        ownedCell(item).opacity(0.6)
                    }
                }
            }
        }
    }

    private var batchBar: some View {
        let ids = Array(selected)
        return VStack(spacing: 10) {
            Text(selected.isEmpty ? "勾选要管理的衣服" : "已选 \(selected.count) 件")
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(Palette.secondary)
            HStack(spacing: 8) {
                batchButton("丢进脏衣篓", "basket") {
                    let n = store.owned.filter { ids.contains($0.id) && $0.status == .clean }.count
                    store.toHamper(ids)
                    return n > 0 ? "已丢进脏衣篓 \(n) 件，去脏衣篓确认送洗" : "选中的衣服不在衣橱里，无需入篓"
                }
                batchButton("换季收纳", "archivebox") {
                    store.toggleStowed(ids) ? "已收纳 \(ids.count) 件，不再进推荐" : "已取消收纳 \(ids.count) 件"
                }
            }
            .disabled(selected.isEmpty)
            .opacity(selected.isEmpty ? 0.5 : 1)
        }
        .padding(14)
        .frame(maxWidth: .infinity)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
        .padding(.horizontal, Layout.margin)
        .padding(.bottom, 10)
    }

    private func batchButton(_ title: String, _ icon: String, run: @escaping () -> String) -> some View {
        Button {
            let msg = run()
            batchTick += 1
            withAnimation(.smooth) { toast = msg; selected = [] }
        } label: {
            Label(title, systemImage: icon)
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(Palette.ink)
                .frame(maxWidth: .infinity)
                .frame(minHeight: 44)
                .background(Palette.surface, in: Capsule())
                .overlay(Capsule().strokeBorder(Palette.hairline))
        }
        .buttonStyle(PressableStyle())
    }

    @ViewBuilder
    private var wishGrid: some View {
        let list = filtered
        GapPlanSection { item in tryOn = item }
            .padding(.bottom, 8)
        if list.isEmpty {
            Button { showAdd = true } label: {
                VStack(spacing: 10) {
                    Image(systemName: "camera")
                        .font(.system(size: 24, weight: .light))
                        .foregroundStyle(Palette.green)
                    Text("拍一件想买的，先配着看")
                        .font(.system(size: 14))
                        .foregroundStyle(Palette.ink)
                }
                .frame(maxWidth: .infinity)
                .frame(height: 160)
                .overlay(RoundedRectangle(cornerRadius: Layout.radius, style: .continuous)
                    .strokeBorder(Palette.hairline, style: StrokeStyle(lineWidth: 1, dash: [4, 4])))
            }
            .buttonStyle(PressableStyle())
        } else {
            LazyVGrid(columns: columns, spacing: 8) {
                Button { showAdd = true } label: {
                    VStack(alignment: .leading, spacing: 6) {
                        Palette.surface
                            .aspectRatio(3 / 4, contentMode: .fit)
                            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                            .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous)
                                .strokeBorder(Palette.hairline, style: StrokeStyle(lineWidth: 1, dash: [4, 4])))
                            .overlay { Image(systemName: "plus").font(.system(size: 20, weight: .light)).foregroundStyle(Palette.secondary) }
                        Text("拍一件想买的")
                            .font(.system(size: 12))
                            .foregroundStyle(Palette.secondary)
                            .lineLimit(1)
                    }
                }
                .buttonStyle(PressableStyle())
                .accessibilityLabel("拍一件想买的")
                ForEach(list) { item in
                    Button { tryOn = item } label: {
                        tile(item, badge: item.sizeAdvice.map { "建议 \($0.size)" })
                    }
                    .buttonStyle(PressableStyle())
                    .accessibilityLabel(item.name)
                }
            }
        }
    }

    private func tile(_ item: Item, badge: String?) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            RefImage(ref: item.shownImg, tint: item.color)
                .aspectRatio(3 / 4, contentMode: .fit)
                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(Palette.hairline, lineWidth: 1))
                .overlay(alignment: .topLeading) {
                    if let badge {
                        Text(badge)
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(Palette.ink)
                            .padding(.horizontal, 7).padding(.vertical, 3)
                            .background(Palette.canvas, in: Capsule())
                            .padding(6)
                    }
                }
                .overlay(alignment: .topTrailing) {
                    if item.status == .dirty || item.status == .washing {
                        Image(systemName: item.status == .dirty ? "basket" : "washer")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(Palette.ink)
                            .frame(width: 22, height: 22)
                            .background(Palette.canvas, in: Circle())
                            .padding(6)
                            .accessibilityLabel(item.status == .dirty ? "在脏衣篓" : "洗护中")
                    }
                }
                .opacity(item.status == .washing ? 0.55 : 1)
                .overlay {
                    if store.generatingTryOns.contains("flat#\(item.id)") {
                        ProgressView().controlSize(.small).tint(Palette.green)
                    }
                }
            Text(item.name)
                .font(.system(size: 12))
                .foregroundStyle(Palette.ink)
                .lineLimit(1)
        }
    }

    // MARK: Gap

    private func gapCard(_ s: GapAdvisor.Suggestion) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(s.bridge ? "想试点新的，可以从这件开始" : "衣橱里可以添一件")
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(Palette.green)
            HStack(alignment: .top, spacing: 12) {
                Thumb(ref: s.item.img, tint: s.item.color, width: 56, height: 70, radius: 10)
                VStack(alignment: .leading, spacing: 4) {
                    Text(s.item.name)
                        .font(.system(size: 17, weight: .semibold))
                        .foregroundStyle(Palette.ink)
                    Text(s.why)
                        .font(.system(size: 14))
                        .foregroundStyle(Palette.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            HStack(spacing: 10) {
                Button("不需要") {
                    gapTick += 1
                    withAnimation(.smooth) { store.declineGap(s) }
                }
                .font(.system(size: 15))
                .foregroundStyle(Palette.secondary)
                .frame(height: 40)
                .padding(.horizontal, 16)
                .overlay(Capsule().strokeBorder(Palette.hairline, lineWidth: 1))
                Button("加进想买的") {
                    gapTick += 1
                    withAnimation(.smooth) { store.acceptGap(s) }
                }
                .font(.system(size: 15, weight: .medium))
                .foregroundStyle(Palette.green)
                .frame(height: 40)
                .padding(.horizontal, 16)
                .overlay(Capsule().strokeBorder(Palette.green.opacity(0.4), lineWidth: 1))
            }
            .buttonStyle(PressableStyle())
            .sensoryFeedback(.selection, trigger: gapTick)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .card(padding: 16)
        .onAppear { store.markGuidance(kind: "gap", key: s.item.id, outcome: "shown") }
    }
}
