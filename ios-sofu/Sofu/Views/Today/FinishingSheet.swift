import SwiftUI

enum FinishingKind: String, CaseIterable, Identifiable {
    case makeup, hair, accessory
    var id: String { rawValue }
    var label: String {
        switch self {
        case .makeup: "妆容"
        case .hair: "发型"
        case .accessory: "配饰"
        }
    }
}

/// 妆容 / 发型 / 配饰 for today.
struct FinishingSheet: View {
    @Environment(SofuStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    let initial: FinishingKind
    @State private var kind: FinishingKind

    init(initial: FinishingKind) {
        self.initial = initial
        _kind = State(initialValue: initial)
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Picker("", selection: $kind) {
                    ForEach(FinishingKind.allCases) { Text($0.label).tag($0) }
                }
                .pickerStyle(.segmented)
                Button { dismiss() } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(Palette.secondary)
                        .frame(width: 36, height: 36)
                }
                .accessibilityLabel("关闭")
            }
            .padding(.horizontal, Layout.margin)
            .padding(.top, 16)

            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    switch kind {
                    case .makeup: makeup
                    case .hair: hair
                    case .accessory: accessory
                    }
                }
                .padding(.horizontal, Layout.margin)
                .padding(.vertical, 18)
                .readableColumn()
            }
        }
        .task(id: kind) {
            switch kind {
            case .makeup: await store.generateCloseup("makeup")
            case .hair: await store.generateCloseup("hair")
            case .accessory: break
            }
        }
        .animation(.smooth, value: kind)
    }

    // MARK: Makeup

    private var makeup: some View {
        let text = store.dailyStyle.makeup
        return VStack(alignment: .leading, spacing: 18) {
            closeupImage("makeup")
            Text("今天的妆容").font(.serif(22)).foregroundStyle(Palette.ink)
            HStack(spacing: 12) {
                ForEach(Self.swatches(for: text), id: \.0) { name, hex in
                    VStack(spacing: 6) {
                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                            .fill(Color(hexString: hex))
                            .frame(height: 44)
                            .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(Palette.hairline))
                        Text(name)
                            .font(.system(size: 12))
                            .foregroundStyle(Palette.secondary)
                    }
                    .frame(maxWidth: .infinity)
                }
            }
            steps(Self.split(text, max: 3))
        }
    }

    // MARK: Hair

    private var hair: some View {
        VStack(alignment: .leading, spacing: 18) {
            closeupImage("hair")
            Text("今天的发型").font(.serif(22)).foregroundStyle(Palette.ink)
            steps(Self.split(store.dailyStyle.hair, max: 2))
            styleSuggestions
        }
    }

    /// 7.2: hairstyle / grooming suggestions; a preview costs one image, keeping one updates the look.
    @ViewBuilder
    private var styleSuggestions: some View {
        let tips = (store.curation?.finishing ?? []).filter { $0.kind == "hair" || $0.kind == "beard" }
        if !tips.isEmpty {
            VStack(alignment: .leading, spacing: 14) {
                Text("试试别的造型")
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(Palette.secondary)
                ForEach(tips) { tip in
                    StyleSuggestionCard(tip: tip)
                }
            }
        }
    }

    // MARK: Accessories

    private var accessory: some View {
        let adopted = store.plan?.source == "inspiration"
        let outfit = store.items()
        let worn = Set(outfit.map(\.id))
        let picks = adopted ? outfit.filter { $0.slot == .acc || $0.slot == .bag }
            : Array(store.owned.filter { $0.slot == .acc || $0.slot == .bag }
                .sorted { worn.contains($0.id) && !worn.contains($1.id) }.prefix(4))
        return VStack(alignment: .leading, spacing: 16) {
            Text("今天的配饰").font(.serif(22)).foregroundStyle(Palette.ink)
            Text(adopted ? (picks.isEmpty ? "这套当前没有可用配饰" : SofuStore.selectedAccessories(outfit)) : store.dailyStyle.accessory)
                .font(.system(size: 16))
                .foregroundStyle(Palette.ink)
                .fixedSize(horizontal: false, vertical: true)
            if picks.isEmpty && !adopted {
                HStack(spacing: 8) {
                    Text("可选购")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(Palette.green)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 4)
                        .background(Palette.greenTint, in: Capsule())
                    Text("衣橱里还没有配饰")
                        .font(.system(size: 14))
                        .foregroundStyle(Palette.secondary)
                }
            } else if !picks.isEmpty {
                if !adopted {
                    Text("衣橱里的").font(.system(size: 13, weight: .medium)).foregroundStyle(Palette.secondary)
                }
                LazyVGrid(columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)], spacing: 10) {
                    ForEach(picks) { item in
                        VStack(alignment: .leading, spacing: 6) {
                            RefImage(ref: item.shownImg, tint: item.color)
                                .aspectRatio(1, contentMode: .fit)
                                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                                .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(Palette.hairline))
                            Text(item.name).font(.system(size: 13)).foregroundStyle(Palette.ink).lineLimit(1)
                        }
                    }
                }
            }
            HStack(spacing: 10) {
                Circle().fill(Color(hexString: store.dailyStyle.luckyHex)).frame(width: 16, height: 16)
                    .overlay(Circle().strokeBorder(Palette.hairline))
                Text("幸运色 · \(store.dailyStyle.luckyName)")
                    .font(.system(size: 14))
                    .foregroundStyle(Palette.secondary)
            }
        }
    }

    // MARK: Parts

    @ViewBuilder
    private func closeupImage(_ kind: String) -> some View {
        let key = store.closeupKey(kind)
        Group {
            if let ref = store.state.closeups[key] {
                RefImage(ref: ref)
                    .overlay(alignment: .bottomLeading) { AIBadge().padding(10) }
            } else if store.generatingTryOns.contains(key) {
                Palette.surface.overlay {
                    VStack(spacing: 10) {
                        ProgressView().tint(Palette.green)
                        Text("正在生成特写").font(.system(size: 14)).foregroundStyle(Palette.secondary)
                    }
                }
            } else if !store.tryOnReady {
                Palette.surface.overlay {
                    Image(systemName: kind == "hair" ? "comb" : "face.smiling")
                        .font(.system(size: 40, weight: .light))
                        .foregroundStyle(Palette.hairline)
                }
            } else {
                Palette.surface.overlay {
                    Button("再试一次") { Task { await store.generateCloseup(kind) } }
                        .buttonStyle(OutlineButtonStyle())
                        .frame(width: 160)
                }
            }
        }
        .frame(maxWidth: .infinity)
        .aspectRatio(4 / 5, contentMode: .fit)
        .clipShape(RoundedRectangle(cornerRadius: Layout.radius, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: Layout.radius, style: .continuous).strokeBorder(Palette.hairline))
    }

    private func steps(_ lines: [String]) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            ForEach(Array(lines.enumerated()), id: \.offset) { i, line in
                HStack(alignment: .firstTextBaseline, spacing: 12) {
                    Text("\(i + 1)")
                        .font(.serif(18))
                        .foregroundStyle(Palette.green)
                        .frame(width: 18)
                    Text(line)
                        .font(.system(size: 15))
                        .foregroundStyle(Palette.ink)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
    }

    static func split(_ text: String, max: Int) -> [String] {
        let parts = text.split(whereSeparator: { "。；;，,".contains($0) })
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
        guard parts.count > max else { return parts }
        let per = Int((Double(parts.count) / Double(max)).rounded(.up))
        return stride(from: 0, to: parts.count, by: per).map { parts[$0..<min($0 + per, parts.count)].joined(separator: "，") }
    }

    static func swatches(for text: String) -> [(String, String)] {
        let book: [(String, String)] = [
            ("裸粉", "#D9A79B"), ("豆沙", "#B9787A"), ("正红", "#B3262E"), ("玫瑰", "#B5566A"),
            ("珊瑚", "#E07B62"), ("橘", "#D9824E"), ("杏", "#E3B08E"), ("暖棕", "#8A5A3C"),
            ("大地", "#9C7A5B"), ("酒红", "#6B2230"), ("蜜桃", "#EDA38C"), ("奶茶", "#C9A48A"),
            ("灰棕", "#7D6A5E"), ("裸色", "#D8B6A0"),
        ]
        var picked = book.filter { text.contains($0.0) }
        for d in [("裸粉", "#D9A79B"), ("暖棕", "#8A5A3C"), ("蜜桃", "#EDA38C"), ("灰棕", "#7D6A5E")]
        where picked.count < 4 && !picked.contains(where: { $0.0 == d.0 }) {
            picked.append(d)
        }
        return Array(picked.prefix(4))
    }
}

/// One hairstyle / grooming suggestion with a try-it preview and an opt-in to keep it.
struct StyleSuggestionCard: View {
    @Environment(SofuStore.self) private var store
    let tip: FinishingTip

    var body: some View {
        let key = store.stylePreviewKey(tip.text)
        let chosen = store.state.profile.styleChoice == tip.text
        return VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .top, spacing: 8) {
                Text(tip.label)
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(Palette.green)
                    .padding(.horizontal, 7)
                    .padding(.vertical, 2)
                    .background(Palette.greenTint, in: Capsule())
                    .alignmentGuide(.firstTextBaseline) { $0[.bottom] - 3 }
                Text(tip.text)
                    .font(.system(size: 15))
                    .foregroundStyle(Palette.ink)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if let img = store.stylePreview(tip.text) {
                Image(uiImage: img).resizable().scaledToFill()
                    .frame(maxWidth: .infinity)
                    .aspectRatio(4 / 5, contentMode: .fit)
                    .clipShape(RoundedRectangle(cornerRadius: Layout.radius, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: Layout.radius, style: .continuous).strokeBorder(Palette.hairline))
                    .overlay(alignment: .bottomLeading) { AIBadge().padding(10) }
                    .transition(.opacity)
            } else if store.generatingTryOns.contains(key) {
                Palette.surface
                    .aspectRatio(4 / 5, contentMode: .fit)
                    .overlay { ProgressView().tint(Palette.green) }
                    .clipShape(RoundedRectangle(cornerRadius: Layout.radius, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: Layout.radius, style: .continuous).strokeBorder(Palette.hairline))
            }
            HStack(spacing: 10) {
                Button {
                    Task { await store.generateStylePreview(tip.text) }
                } label: {
                    Label(store.tryOnFailed.contains(key) ? "没生成出来，再试一次" : "看看这样的我",
                          systemImage: "person.crop.rectangle")
                        .lineLimit(1)
                }
                .buttonStyle(OutlineButtonStyle())
                Button {
                    store.acceptStyleChoice(tip.text)
                } label: {
                    Text(chosen ? "以后都这样 ✓" : "以后按这个造型")
                }
                .buttonStyle(PrimaryButtonStyle())
                .disabled(chosen)
            }
        }
        .card(padding: 16)
        .animation(.smooth, value: store.generatingTryOns.contains(key))
    }
}
