import SwiftUI
import PhotosUI

/// 单品详情.
struct ItemDetailView: View {
    @Environment(SofuStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    let itemId: String
    @State private var editing = false
    @State private var confirmDelete = false
    @State private var shootBack = false
    @State private var askBackSource = false
    @State private var showBackPicker = false
    @State private var backPick: PhotosPickerItem?
    @State private var potential: ItemPotential?
    @State private var outfits: [(name: String, items: [Item])] = []

    var body: some View {
        Group {
            if let item = store.itemsById[itemId] {
                content(item)
            } else {
                Color.clear.onAppear { dismiss() }
            }
        }
        .background(Palette.canvas)
        .task(id: potentialKey) {
            guard let item = store.itemsById[itemId] else { return }
            await Task.yield() // let the screen appear first
            let p = store.potential(of: item)
            let o = store.outfitsWith(item, limit: 3)
            withAnimation(.smooth) { potential = p; outfits = o }
        }
        .navigationTitle("单品详情")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.visible, for: .navigationBar)
    }

    private func content(_ item: Item) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                RefImage(ref: item.shownImg, tint: item.color)
                    .aspectRatio(1, contentMode: .fit)
                    .frame(maxWidth: .infinity)
                    .clipShape(RoundedRectangle(cornerRadius: Layout.radius, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: Layout.radius, style: .continuous).strokeBorder(Palette.hairline))
                    .overlay(alignment: .bottomLeading) {
                        if item.flatImg != nil { AIBadge().padding(10) }
                    }
                    .padding(.top, 8)

                Text(item.name).font(.serif(26)).foregroundStyle(Palette.ink)

                HStack(spacing: 0) {
                    stat("\(store.timesWorn(item.id))", "穿过次数")
                    Rectangle().fill(Palette.hairline).frame(width: 1, height: 36)
                    stat(store.lastWorn(item.id).map(Self.short) ?? "—", "上次")
                    Rectangle().fill(Palette.hairline).frame(width: 1, height: 36)
                    stat(potential.map { "\($0.valid)" } ?? "—", "能配几套")
                }
                .card(padding: 14)

                VStack(spacing: 0) {
                    row("品类", item.slot.label + (item.styleName.map { " · \($0)" } ?? ""))
                    Hairline()
                    row("颜色", item.colorName)
                    Hairline()
                    row("面料", item.fabric ?? "—")
                    Hairline()
                    row("版型", Self.fitLabel(item.fit))
                    Hairline()
                    row("季节", item.seasons ?? Self.seasons(item))
                    Hairline()
                    row("场合", item.occasions ?? "—")
                    if let brand = item.brand {
                        Hairline()
                        row("品牌", brand)
                    }
                    if let size = item.size {
                        Hairline()
                        row("尺码", size)
                    }
                    Hairline()
                    Button { askBackSource = true } label: {
                        HStack {
                            Text("背面").foregroundStyle(Palette.secondary)
                            Spacer()
                            if let back = item.backImg {
                                Thumb(ref: back, tint: item.color, width: 34, height: 34, radius: 6)
                                Text("换一张").foregroundStyle(Palette.green)
                            } else {
                                Text("补一张").foregroundStyle(Palette.green)
                            }
                        }
                        .font(.system(size: 15))
                        .padding(.horizontal, 14)
                        .frame(minHeight: 46)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
                .card(padding: 0)

                attrsCard(item)

                if !outfits.isEmpty {
                    SectionTitle(text: "和它最搭的").padding(.top, 4)
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 10) {
                            ForEach(Array(outfits.enumerated()), id: \.offset) { _, o in
                                VStack(alignment: .leading, spacing: 8) {
                                    LazyVGrid(columns: [GridItem(.fixed(64), spacing: 6), GridItem(.fixed(64), spacing: 6)], spacing: 6) {
                                        ForEach(o.items.filter { $0.slot != .acc }.prefix(4)) { piece in
                                            Thumb(ref: piece.shownImg, tint: piece.color, width: 64, height: 64, radius: 8)
                                        }
                                    }
                                    Text(o.name)
                                        .font(.system(size: 12))
                                        .foregroundStyle(Palette.secondary)
                                        .lineLimit(2)
                                        .frame(width: 134, alignment: .leading)
                                }
                                .card(padding: 10)
                            }
                        }
                    }
                    .scrollClipDisabled()
                }

                if let potential, potential.valid > 0 {
                    potentialCard(potential)
                }

                HStack {
                    Button("编辑") { editing = true }
                        .foregroundStyle(Palette.green)
                    Spacer()
                    Button("从衣橱移除") { confirmDelete = true }
                        .foregroundStyle(Color(hex: 0x9A3B2E))
                }
                .font(.system(size: 15, weight: .medium))
                .padding(.vertical, 8)
            }
            .padding(.horizontal, Layout.margin)
            .padding(.bottom, 24)
            .readableColumn()
        }
        .sheet(isPresented: $editing) {
            ItemEditSheet(item: item)
                .presentationDetents([.large])
                .presentationBackground(Palette.canvas)
        }
        .fullScreenCover(isPresented: $shootBack) {
            CameraSheet(title: "拍背面", confirmLabel: "用这张", preferFront: false) { shot in
                Task {
                    let cut = await Cutout.make(shot)
                    store.setBackPhoto(itemId: item.id, image: cut)
                }
            }
        }
        .confirmationDialog("补一张背面照", isPresented: $askBackSource, titleVisibility: .visible) {
            Button("拍照") { shootBack = true }
            Button("从相册选") { showBackPicker = true }
            Button("取消", role: .cancel) {}
        }
        .photosPicker(isPresented: $showBackPicker, selection: $backPick, matching: .images)
        .onChange(of: backPick) { _, new in
            guard let new else { return }
            backPick = nil
            Task {
                guard let data = try? await new.loadTransferable(type: Data.self),
                      let ui = ImageCache.downsampled(data) else { return }
                let cut = await Cutout.make(ui)
                store.setBackPhoto(itemId: item.id, image: cut)
            }
        }
        .confirmationDialog("从衣橱移除「\(item.name)」？", isPresented: $confirmDelete, titleVisibility: .visible) {
            Button("移除", role: .destructive) {
                dismiss()
                store.deleteItem(item.id)
            }
        }
    }

    /// Recomputes when the piece or the wardrobe changes.
    private var potentialKey: String {
        let item = store.itemsById[itemId]
        return "\(item.map { "\($0.color)\($0.fit ?? "")\($0.fabric ?? "")\($0.formality)\($0.slot.rawValue)" } ?? "")#\(store.owned.count)"
    }

    /// 搭配潜力：这件衣服在衣橱里能配出多少很协调的搭配、和哪些颜色最搭、适合什么场合。
    private func potentialCard(_ p: ItemPotential) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .firstTextBaseline) {
                Text("搭配潜力")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(Palette.ink)
                Spacer()
                Text("\(p.strong)")
                    .font(.serif(26))
                    .foregroundStyle(Palette.green)
                    .contentTransition(.numericText(value: Double(p.strong)))
                Text("套很协调")
                    .font(.system(size: 13))
                    .foregroundStyle(Palette.secondary)
            }
            .padding(.horizontal, 16)
            .frame(minHeight: 56)
            Hairline()
            VStack(spacing: 0) {
                if !p.colours.isEmpty {
                    HStack {
                        Text("最搭的颜色").foregroundStyle(Palette.secondary)
                        Spacer()
                        HStack(spacing: 10) {
                            ForEach(p.colours, id: \.self) { c in
                                HStack(spacing: 5) {
                                    Circle()
                                        .fill(Color(hexString: c.hex))
                                        .overlay(Circle().strokeBorder(Palette.hairline))
                                        .frame(width: 12, height: 12)
                                    Text(c.name).foregroundStyle(Palette.ink)
                                }
                            }
                        }
                    }
                    .font(.system(size: 15))
                    .padding(.horizontal, 14)
                    .frame(minHeight: 46)
                    Hairline()
                }
                row("最适合", p.occasions.isEmpty ? "日常" : p.occasions.joined(separator: " · "))
            }
        }
        .card(padding: 0)
        .accessibilityElement(children: .combine)
    }

    static func occasion(of name: String) -> Occasion {
        Occasion.allCases.first { name.hasPrefix($0.rawValue) } ?? .commute
    }

    // MARK: 9.0 评分用的细节 + 洗护中

    private func attrsCard(_ item: Item) -> some View {
        let resolved = ItemAttrs.resolve(item)
        let keys = ItemAttrs.keys(for: item)
        return VStack(alignment: .leading, spacing: 8) {
            if let pending = item.unconfirmedAttributes, !pending.isEmpty {
                Text("仍待核对：\(pending.joined(separator: "、"))。修改对应属性后会解除限制。")
                    .font(.system(size: 12))
                    .foregroundStyle(ItemReviewForm.amber)
            }
            SectionTitle(text: "评分用的细节").padding(.top, 4)
            VStack(spacing: 0) {
                ItemStatusRow(item: item)
                    .padding(.horizontal, 14)
                    .frame(minHeight: 54)
                if item.slot != .shoes && item.slot != .bag && item.slot != .acc {
                    Hairline()
                    dirtRow(item)
                }
                if item.userDisliked == true {
                    Hairline()
                    HStack {
                        Text("多次不想穿，已暂停推荐")
                            .foregroundStyle(Palette.secondary)
                        Spacer()
                        Button("恢复推荐") { store.restoreRecommend(item.id) }
                            .foregroundStyle(Palette.green)
                    }
                    .font(.system(size: 15))
                    .padding(.horizontal, 14)
                    .frame(minHeight: 46)
                }
                Hairline()
                bandMenu("适宜温度", current: ItemBands.temps[ItemBands.tempIndex(item)].label,
                         options: ItemBands.temps.map(\.label)) { label in
                    guard let idx = ItemBands.temps.firstIndex(where: { $0.label == label }) else { return }
                    var copy = item
                    ItemBands.setTemp(idx, on: &copy)
                    store.updateItem(copy)
                }
                Hairline()
                bandMenu("适用场景", current: ItemBands.scene(item), options: ItemBands.scenes) { s in
                    var copy = item
                    ItemBands.setScene(s, on: &copy)
                    store.updateItem(copy)
                }
                if item.slot != .acc && item.slot != .bag {
                    Hairline()
                    bandMenu("厚度", current: ItemBands.thicknessLabel(item), options: ItemBands.thickness.map(\.label)) { t in
                        var copy = item
                        ItemBands.setThickness(t, on: &copy)
                        store.updateItem(copy)
                    }
                }
                ForEach(keys, id: \.self) { key in
                    Hairline()
                    attrRow(item, key: key, resolved: resolved)
                }
                if item.slot == .bottom {
                    Hairline()
                    Toggle(isOn: Binding(get: { resolved.ripped },
                                         set: { store.setAttr(item.id, key: "ripped", value: $0 ? "yes" : "no") })) {
                        Text("破洞").foregroundStyle(Palette.ink)
                    }
                    .tint(Palette.green)
                    .font(.system(size: 15))
                    .padding(.horizontal, 14)
                    .frame(minHeight: 46)
                }
            }
            .card(padding: 0)
            Text("灰色的是按名称推断的，识别错了可以点开改。")
                .font(.system(size: 12))
                .foregroundStyle(Palette.secondary)
        }
    }

    private func dirtRow(_ item: Item) -> some View {
        let d = min(100, max(0, item.dirt ?? 0))
        return VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("脏污值").foregroundStyle(Palette.secondary)
                Spacer()
                Text("\(d) / 100 · \(ItemBands.dirtText(item))")
                    .foregroundStyle(Palette.ink)
                    .monospacedDigit()
            }
            .font(.system(size: 15))
            GeometryReader { g in
                ZStack(alignment: .leading) {
                    Capsule().fill(Palette.hairline.opacity(0.6))
                    Capsule().fill(d >= 100 ? Color(hex: 0xB4533C) : d >= 70 ? Color(hex: 0xC98B2E) : Palette.green)
                        .frame(width: g.size.width * CGFloat(d) / 100)
                }
            }
            .frame(height: 6)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
    }

    private func bandMenu(_ title: String, current: String?, options: [String], pick: @escaping (String) -> Void) -> some View {
        Menu {
            ForEach(options, id: \.self) { o in
                Button { pick(o) } label: {
                    if current == o { Label(o, systemImage: "checkmark") } else { Text(o) }
                }
            }
        } label: {
            HStack {
                Text(title).foregroundStyle(Palette.secondary)
                Spacer()
                Text(current ?? "未填").foregroundStyle(current == nil ? Palette.secondary : Palette.ink)
                Image(systemName: "chevron.up.chevron.down")
                    .font(.system(size: 11))
                    .foregroundStyle(Palette.secondary)
            }
            .font(.system(size: 15))
            .padding(.horizontal, 14)
            .frame(minHeight: 46)
            .contentShape(Rectangle())
        }
    }

    private func attrRow(_ item: Item, key: String, resolved: GarmentAttrs) -> some View {
        let option = ItemAttrs.options.first { $0.key == key }
        let stored = ItemAttrs.stored(item, key)
        let shown = stored ?? ItemAttrs.resolved(item, key)
        return Menu {
            ForEach(option?.values ?? [], id: \.0) { value in
                Button {
                    updateAttribute(item, key: key, value: value.0)
                } label: {
                    if stored == value.0 { Label(value.1, systemImage: "checkmark") } else { Text(value.1) }
                }
            }
            Divider()
            Button("不确定（自动推断）") { updateAttribute(item, key: key, value: nil) }
        } label: {
            HStack {
                Text(option?.label ?? key).foregroundStyle(Palette.secondary)
                Spacer()
                Text(ItemAttrs.label(key, shown) ?? "未知")
                    .foregroundStyle(stored == nil ? Palette.secondary : Palette.ink)
                Image(systemName: "chevron.up.chevron.down")
                    .font(.system(size: 11))
                    .foregroundStyle(Palette.secondary)
            }
            .font(.system(size: 15))
            .padding(.horizontal, 14)
            .frame(minHeight: 46)
            .contentShape(Rectangle())
        }
    }

    private func updateAttribute(_ source: Item, key: String, value: String?) {
        var copy = store.itemsById[source.id] ?? source
        ItemAttrs.set(&copy, key, value)
        let field: String?
        switch key {
        case "silhouette": field = "silhouette"
        case "length", "legLength", "coatLength": field = "length"
        case "materialFeel": field = "materialFeel"
        case "neckline": field = "neckline"
        case "sleeveType": field = "sleeveType"
        case "jewelrySub": field = "jewelrySub"
        case "metal": field = "metal"
        default: field = nil
        }
        if let field {
            var unresolved = Set(copy.unconfirmedAttributes ?? [])
            unresolved.remove(field)
            copy.unconfirmedAttributes = unresolved.isEmpty ? nil : unresolved.sorted()
        }
        store.updateItem(copy)
    }

    private func stat(_ value: String, _ label: String) -> some View {
        VStack(spacing: 4) {
            Text(value).font(.serif(20)).foregroundStyle(Palette.ink).lineLimit(1).minimumScaleFactor(0.7)
            Text(label).font(.system(size: 12)).foregroundStyle(Palette.secondary)
        }
        .frame(maxWidth: .infinity)
    }

    private func row(_ k: String, _ v: String) -> some View {
        HStack {
            Text(k).foregroundStyle(Palette.secondary)
            Spacer()
            Text(v).foregroundStyle(Palette.ink).multilineTextAlignment(.trailing)
        }
        .font(.system(size: 15))
        .padding(.horizontal, 14)
        .frame(minHeight: 46)
    }

    static func short(_ key: String) -> String {
        guard let d = DateKey.date(key) else { return key }
        let c = Calendar.current
        return "\(c.component(.month, from: d))/\(c.component(.day, from: d))"
    }

    static func fitLabel(_ fit: String?) -> String {
        switch fit {
        case "slim": "修身"
        case "loose": "宽松"
        case "regular": "常规"
        case let f?: f
        case nil: "—"
        }
    }

    static func seasons(_ item: Item) -> String {
        var s: [String] = []
        if item.maxTemp >= 26 { s.append("夏") }
        if item.minTemp <= 22 && item.maxTemp >= 12 { s.append("春秋") }
        if item.minTemp <= 8 { s.append("冬") }
        return s.isEmpty ? "四季" : s.joined(separator: " / ")
    }
}

/// Edit any recognised attribute by hand.
struct ItemEditSheet: View {
    @Environment(SofuStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State var item: Item

    var body: some View {
        NavigationStack {
            Form {
                if let pending = item.unconfirmedAttributes, !pending.isEmpty {
                    Section("AI 属性待确认") {
                        ForEach(pending, id: \.self) { field in
                            HStack {
                                Text(field)
                                Spacer()
                                Button("确认当前值") { confirm(field) }
                                    .font(.system(size: 13, weight: .medium))
                            }
                        }
                    }
                }
                Section {
                    TextField("名称", text: $item.name)
                    field("款式名", $item.styleName, confirms: "styleName")
                    Picker("品类", selection: Binding(get: { ItemReviewForm.category(item) },
                                                     set: { ItemReviewForm.setCategory($0, on: &item); confirm("slot") })) {
                        ForEach(ItemReviewForm.categories, id: \.self) { Text($0).tag($0) }
                    }
                    if (item.slot == .top && !item.isOnePiece) || item.slot == .bottom || item.isUnderlayerOnly {
                        Toggle("仅作贴身内衣，不推荐外穿", isOn: $item.isUnderlayerOnly)
                    }
                    if item.group != .acc {
                        Picker("细分", selection: Binding<GarmentKind?>(
                            get: { item.garmentKind },
                            set: { item.setKind($0); confirm("slot") })) {
                            if item.garmentKind == nil { Text("—").tag(GarmentKind?.none) }
                            ForEach(item.group.kinds) { Text($0.label).tag(GarmentKind?.some($0)) }
                        }
                    } else {
                        Picker("细分", selection: Binding<AccKind?>(
                            get: { item.accKind },
                            set: { kind in
                                item.tags.removeAll { t in AccKind.allCases.contains { $0.rawValue == t } }
                                if let kind { item.tags.append(kind.rawValue) }
                                confirm("slot")
                            })) {
                            Text("—").tag(AccKind?.none)
                            ForEach(AccKind.allCases) { Text($0.label).tag(AccKind?.some($0)) }
                        }
                    }
                    Picker("主颜色", selection: Binding(get: { item.colorName }, set: { name in
                        if let c = ItemReviewForm.colorTiers.first(where: { $0.name == name }) {
                            ItemReviewForm.setColor(c, bright: false, on: &item)
                            confirm("colorName")
                        } else if let c = ItemReviewForm.brights.first(where: { $0.name == name }) {
                            ItemReviewForm.setColor(c, bright: true, on: &item)
                            confirm("colorName")
                        }
                    })) {
                        ForEach(ItemReviewForm.colorTiers.map(\.name) + ItemReviewForm.brights.map(\.name), id: \.self) { Text($0).tag($0) }
                        if !(ItemReviewForm.colorTiers.map(\.name) + ItemReviewForm.brights.map(\.name)).contains(item.colorName) {
                            Text(item.colorName.isEmpty ? "—" : item.colorName).tag(item.colorName)
                        }
                    }
                }
                Section {
                    field("面料", $item.fabric, confirms: "fabric")
                    Picker("版型", selection: Binding(get: { ItemReviewForm.fitLabel(item) ?? "" },
                                                     set: { ItemReviewForm.setFit($0, on: &item); confirm("fit") })) {
                        Text("—").tag("")
                        ForEach(ItemReviewForm.fits.map(\.label), id: \.self) { Text($0).tag($0) }
                    }
                    if ["上装", "连衣裙", "外套"].contains(ItemReviewForm.category(item)) {
                        Picker("领口", selection: Binding(get: { ItemReviewForm.neckLabel(item) ?? "" },
                                                         set: { if !$0.isEmpty { ItemReviewForm.setNeck($0, on: &item); confirm("neckline") } })) {
                            Text("—").tag("")
                            ForEach(ItemReviewForm.necks.map(\.label), id: \.self) { Text($0).tag($0) }
                            if let n = ItemReviewForm.neckLabel(item), !ItemReviewForm.necks.contains(where: { $0.label == n }) { Text(n).tag(n) }
                        }
                        Picker("袖长", selection: Binding(get: { item.sleeve ?? "" }, set: { item.sleeve = $0.isEmpty ? nil : $0 })) {
                            Text("—").tag("")
                            ForEach(ItemReviewForm.sleeves, id: \.self) { Text($0).tag($0) }
                            if let v = item.sleeve, !v.isEmpty, !ItemReviewForm.sleeves.contains(v) { Text(v).tag(v) }
                        }
                    }
                    Picker("厚薄", selection: Binding(get: { item.thickness ?? "" }, set: { item.thickness = $0.isEmpty ? nil : $0 })) {
                        Text("—").tag("")
                        Text("轻薄").tag("轻薄")
                        Text("适中").tag("适中")
                        Text("厚实").tag("厚实")
                        if let t = item.thickness, !["轻薄", "适中", "厚实"].contains(t) { Text(t).tag(t) }
                    }
                    Picker("保暖", selection: Binding(get: { item.warmth ?? 0 }, set: { item.warmth = $0 == 0 ? nil : $0 })) {
                        Text("自动").tag(0)
                        Text("很薄").tag(1)
                        Text("偏薄").tag(2)
                        Text("适中").tag(3)
                        Text("暖").tag(4)
                        Text("很暖").tag(5)
                    }
                    field("季节", $item.seasons)
                    field("场合", $item.occasions)
                }
                Section {
                    HStack(alignment: .top) {
                        Text("品牌").foregroundStyle(Palette.secondary)
                        BrandField(placeholder: "品牌", text: Binding(
                            get: { item.brand ?? "" },
                            set: { item.brand = $0.isEmpty ? nil : $0 }
                        ))
                    }
                    field("尺码", $item.size)
                }
            }
            .scrollContentBackground(.hidden)
            .background(Palette.canvas)
            .navigationTitle("编辑")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("取消") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("完成") {
                        store.updateItem(item)
                        dismiss()
                    }
                    .disabled(item.name.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            }
        }
        .tint(Palette.green)
    }

    private func confirm(_ field: String) {
        var unresolved = Set(item.unconfirmedAttributes ?? [])
        unresolved.remove(field)
        if field == "slot" { unresolved.remove("kind") }
        item.unconfirmedAttributes = unresolved.isEmpty ? nil : unresolved.sorted()
    }

    private func field(_ label: String, _ value: Binding<String?>, confirms field: String? = nil) -> some View {
        HStack {
            Text(label).foregroundStyle(Palette.secondary)
            TextField(label, text: Binding(get: { value.wrappedValue ?? "" },
                                           set: {
                                               value.wrappedValue = $0.isEmpty ? nil : $0
                                               if let field { confirm(field) }
                                           }))
                .multilineTextAlignment(.trailing)
        }
    }
}
