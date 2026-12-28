import SwiftUI

/// 任务四：脏衣篓确认页。只能通过【确认送去清洗】或【退出】离开。
struct HamperView: View {
    @Environment(SofuStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State private var picked: Set<String> = []
    @State private var dry: Set<String> = []
    @AppStorage("hamperIntroSeen") private var introSeen = false
    @State private var askExit = false
    @State private var toast: String?
    @State private var tick = 0

    var body: some View {
        let dirty = store.hamperItems
        let washing = store.washingItems
        VStack(spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("洗护")
                            .font(.serif(26))
                            .foregroundStyle(Palette.ink)
                        if !introSeen {
                            Text("勾选送洗，洗好晾干后再确认。未完成洗护的衣物暂不推荐。")
                                .font(.footnote).foregroundStyle(Palette.secondary)
                                .onDisappear { introSeen = true }
                        }
                    }
                    .padding(.top, 16)

                    HStack {
                        Text("待清洗 \(dirty.count)").font(.subheadline.weight(.semibold))
                        Spacer()
                        if !dirty.isEmpty {
                            let ids = Set(dirty.map(\.id))
                            Button(picked == ids ? "取消全选" : "全选待洗") {
                                picked = picked == ids ? [] : ids
                            }.frame(minHeight: 48)
                        }
                    }
                    .onChange(of: dirty.map(\.id)) { _, ids in picked.formIntersection(ids) }
                    if dirty.isEmpty {
                        Text("暂无待洗衣物")
                            .font(.system(size: 14))
                            .foregroundStyle(Palette.secondary)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .card(padding: 16)
                    } else {
                        VStack(spacing: 0) {
                            ForEach(Array(dirty.enumerated()), id: \.element.id) { idx, item in
                                if idx > 0 { Hairline() }
                                dirtyRow(item)
                            }
                        }
                        .card(padding: 0)
                    }

                    if washing.isEmpty {
                        Text("洗护中 0").font(.subheadline.weight(.semibold))
                    } else {
                        VStack(alignment: .leading, spacing: 8) {
                            HStack {
                                Text("洗护中 \(washing.count)")
                                Spacer()
                                Button {
                                    dry = dry.isEmpty ? Set(washing.map(\.id)) : []
                                } label: {
                                    Text(dry.isEmpty ? "全选" : "取消选择")
                                        .frame(minWidth: 44, minHeight: 44).contentShape(Rectangle())
                                }
                            }
                                .font(.system(size: 13, weight: .semibold))
                                .foregroundStyle(Palette.secondary)
                            VStack(spacing: 0) {
                                ForEach(Array(washing.enumerated()), id: \.element.id) { idx, item in
                                    if idx > 0 { Hairline() }
                                    Button {
                                        if dry.contains(item.id) { dry.remove(item.id) } else { dry.insert(item.id) }
                                    } label: { washingRow(item) }
                                    .accessibilityLabel("\(item.name)，洗护中")
                                    .accessibilityValue(dry.contains(item.id) ? "已勾选" : "未勾选")
                                    .buttonStyle(.plain)
                                }
                            }
                            .card(padding: 0)
                            if !dry.isEmpty {
                                Button("已洗好并晾干，可穿（\(dry.count)）") {
                                    store.confirmDry(dry)
                                    dry = []
                                }.buttonStyle(PrimaryButtonStyle())
                            }
                        }
                    }
                }
                .padding(.horizontal, 16)
                .padding(.bottom, 24)
                .readableColumn()
            }
            footer(dirty: dirty)
        }
        .background(Palette.canvas)
        .interactiveDismissDisabled()
        .overlay(alignment: .top) {
            if let t = toast {
                ToastBanner(text: t)
                    .padding(.top, 8)
                    .transition(.move(edge: .top).combined(with: .opacity))
                    .task(id: t) {
                        try? await Task.sleep(for: .seconds(2))
                        withAnimation(.smooth) { if toast == t { toast = nil } }
                    }
            }
        }
        .sensoryFeedback(.success, trigger: tick)
        .onAppear {
            let back = store.releaseWashed()
            if !back.isEmpty {
                toast = "\(back.map { "【\($0.name)】" }.joined(separator: "")) 请检查是否已洗好晾干"
            }
        }
        .confirmationDialog("如何处理待洗衣物？", isPresented: $askExit, titleVisibility: .visible) {
            Button("保留待洗并退出") { dismiss() }
            Button("全部放回衣橱并退出") { exit() }
            Button("继续勾选", role: .cancel) {}
        } message: {
            Text("你已勾选 \(picked.count) 件，退出不会送洗。")
        }
    }

    private func dirtyRow(_ item: Item) -> some View {
        let on = picked.contains(item.id)
        return HStack(spacing: 8) {
            Button {
                withAnimation(.snappy) { if on { picked.remove(item.id) } else { picked.insert(item.id) } }
            } label: {
                HStack(spacing: 8) {
                    Image(systemName: on ? "checkmark.circle.fill" : "circle")
                        .font(.system(size: 22))
                        .foregroundStyle(on ? Palette.green : Palette.secondary)
                    Thumb(ref: item.shownImg, tint: item.color, width: 44, height: 56, radius: 8)
                    Text(item.name)
                        .font(.system(size: 15))
                        .foregroundStyle(Palette.ink)
                        .lineLimit(2)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .sensoryFeedback(.selection, trigger: on)
            .accessibilityLabel(item.name + (on ? "，已勾选送洗" : ""))
            Button {
                picked.remove(item.id)
                store.wearAgain([item.id])
                tick += 1
                withAnimation(.smooth) { toast = "【\(item.name)】已放回衣橱，会继续参与推荐" }
            } label: {
                Text("还能再穿")
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(Palette.green)
                    .padding(.horizontal, 8)
                    .frame(minHeight: 44)
                    .overlay(Capsule().strokeBorder(Palette.green.opacity(0.4)))
            }
            .buttonStyle(PressableStyle())
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
    }

    private func washingRow(_ item: Item) -> some View {
        HStack(spacing: 8) {
            Image(systemName: dry.contains(item.id) ? "checkmark.circle.fill" : "circle")
                .font(.system(size: 16))
                .foregroundStyle(Palette.secondary)
                .frame(width: 22)
            Thumb(ref: item.shownImg, tint: item.color, width: 44, height: 56, radius: 8)
                .opacity(0.6)
            Text(item.name)
                .font(.system(size: 15))
                .foregroundStyle(Palette.ink)
                .lineLimit(2)
                .frame(maxWidth: .infinity, alignment: .leading)
            Text(ItemStatusRow.remainText(item))
                .font(.system(size: 12))
                .foregroundStyle(Palette.secondary)
                .monospacedDigit()
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
    }

    private func footer(dirty: [Item]) -> some View {
        VStack(spacing: 8) {

            HStack(spacing: 8) {
                Button {
                    if dirty.isEmpty { exit() } else { askExit = true }
                } label: {
                    Text("退出")
                        .font(.system(size: 16, weight: .medium))
                        .foregroundStyle(Palette.ink)
                        .frame(maxWidth: .infinity)
                        .frame(minHeight: 48)
                        .overlay(Capsule().strokeBorder(Palette.hairline))
                }
                .buttonStyle(PressableStyle())
                Button {
                    let n = picked.count
                    store.sendToWash(Array(picked))
                    tick += 1
                    picked = []
                    toast = "已送去清洗 \(n) 件，晾干后请确认"
                    Task {
                        try? await Task.sleep(for: .seconds(1.1))
                        dismiss()
                    }
                } label: {
                    Text(picked.isEmpty ? "确认送去清洗" : "确认送去清洗（\(picked.count)）")
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(Palette.canvas)
                        .frame(maxWidth: .infinity)
                        .frame(minHeight: 48)
                        .background(Palette.green, in: Capsule())
                }
                .buttonStyle(PressableStyle())
                .disabled(picked.isEmpty)
                .opacity(picked.isEmpty ? 0.45 : 1)
            }
        }
        .padding(.horizontal, 16)
        .padding(.top, 16)
        .padding(.bottom, 16)
        .background(Palette.surface)
    }

    private func exit() {
        store.exitHamper()
        dismiss()
    }
}

/// 单品详情页的状态行：干净 → 丢进脏衣篓；脏衣篓 → 还能再穿；洗护中 → 剩余时间；已收纳。
struct ItemStatusRow: View {
    @Environment(SofuStore.self) private var store
    let item: Item

    static func remainText(_ item: Item, now: Date = .now) -> String {
        item.washRemaining(at: now) == 0 ? "请检查是否已干" : "洗护中，不参与推荐"
    }

    var body: some View {
        HStack(spacing: 8) {
            VStack(alignment: .leading, spacing: 8) {
                Text(title).foregroundStyle(Palette.ink)
                Text(subtitle).font(.system(size: 12)).foregroundStyle(Palette.secondary)
            }
            .font(.system(size: 15))
            Spacer()
            switch item.status {
            case .clean:
                action("🧺 丢进脏衣篓") { store.toHamper([item.id]) }
            case .dirty:
                action("还能再穿") { store.wearAgain([item.id]) }
            case .washing:
                action("已洗好并晾干") { store.confirmDry([item.id]) }
            case .stored:
                EmptyView()
            }
        }
    }

    private var title: String {
        switch item.status {
        case .clean: "在衣橱里"
        case .dirty: "在脏衣篓"
        case .washing: "洗护中"
        case .stored: "已收纳"
        }
    }

    private var subtitle: String {
        switch item.status {
        case .clean: "会参与推荐"
        case .dirty: "不会被推荐，去衣橱的脏衣篓确认送洗"
        case .washing: Self.remainText(item)
        case .stored: "换季收纳中，不会被推荐"
        }
    }

    private func action(_ text: String, run: @escaping () -> Void) -> some View {
        Button {
            run()
            UINotificationFeedbackGenerator().notificationOccurred(.success)
        } label: {
            Text(text)
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(Palette.green)
                .padding(.horizontal, 8)
                .frame(minHeight: 44)
                .overlay(Capsule().strokeBorder(Palette.green.opacity(0.4)))
        }
        .buttonStyle(PressableStyle())
    }
}
