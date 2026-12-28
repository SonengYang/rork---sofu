import SwiftUI

// MARK: 今日一句话输入

struct TodayInputBox: View {
    @Environment(SofuStore.self) private var store
    let worn: Bool
    @State private var text = ""
    @State private var busy = false
    @FocusState private var focused: Bool

    var body: some View {
        let shown = store.todayInputForDisplay
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .bottom, spacing: 10) {
                TextField("今天想去哪？想穿成什么样？（例如：去公司开会，想要干练一点；或者：周末去逛街，穿得舒服随性些）", text: $text, axis: .vertical)
                    .font(.system(size: 15))
                    .lineLimit(2...4)
                    .focused($focused)
                    .submitLabel(.send)
                    .onSubmit(submit)
                    .disabled(worn || busy)
                Button(action: submit) {
                    Group {
                        if busy { ProgressView().tint(.white) } else { Image(systemName: "arrow.up").font(.system(size: 15, weight: .bold)) }
                    }
                    .foregroundStyle(.white)
                    .frame(width: 36, height: 36)
                    .background(canSend ? Palette.green : Palette.hairline, in: Circle())
                }
                .buttonStyle(PressableStyle())
                .disabled(!canSend)
                .accessibilityLabel("按这句话生成")
            }
            .padding(14)
            .background(Palette.surface, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(focused ? Palette.green : Palette.hairline))
            .opacity(worn ? 0.5 : 1)

            if let t = shown {
                Text(store.readback(t) + (busy ? "正在生成搭配…" : ""))
                    .font(.system(size: 12))
                    .foregroundStyle(Palette.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            } else if busy {
                Text("正在理解你的安排…").font(.system(size: 12)).foregroundStyle(Palette.secondary)
            }
        }
        .onAppear { if text.isEmpty, let t = shown { text = t.text } }
        .sensoryFeedback(.success, trigger: busy) { old, new in old && !new }
    }

    private var canSend: Bool { !worn && !busy && !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }

    private func submit() {
        guard canSend else { return }
        focused = false
        busy = true
        Task {
            await store.submitTodayInput(text)
            busy = false
        }
    }
}

// MARK: 配饰卡 + 穿搭技巧 + 两行提示

struct AccPackCard: View {
    @Environment(SofuStore.self) private var store
    let pack: AccPack
    var choiceIndex: Int?
    var locked: Bool = false

    var body: some View {
        let accs = pack.showsAccCard ? pack.accIds.compactMap { store.itemsById[$0] } : []
        let hasTips = pack.technique?.isEmpty == false || pack.sock?.isEmpty == false || pack.note?.isEmpty == false || !pack.hints.isEmpty || pack.blankLine?.isEmpty == false || pack.travel?.isEmpty == false
        if !accs.isEmpty || hasTips {
            VStack(alignment: .leading, spacing: 10) {
                if !accs.isEmpty {
                    HStack(alignment: .center, spacing: 10) {
                        HStack(spacing: -8) {
                            ForEach(accs) { a in
                                RefImage(ref: a.shownImg, tint: a.color)
                                    .frame(width: 40, height: 40)
                                    .clipShape(Circle())
                                    .overlay(Circle().strokeBorder(Palette.surface, lineWidth: 2))
                            }
                        }
                        VStack(alignment: .leading, spacing: 2) {
                            Text(accs.map(\.name).joined(separator: "、"))
                                .font(.system(size: 14, weight: .semibold))
                                .foregroundStyle(Palette.ink)
                                .lineLimit(1)
                            if let line = pack.line, !line.isEmpty {
                                Text(line).font(.system(size: 12)).foregroundStyle(Palette.secondary).lineLimit(2)
                            }
                        }
                        Spacer(minLength: 4)
                        let removable = accs.filter { $0.id != store.plan?.lockedItemId && $0.id != store.plan?.favoriteItemId }
                        if !locked && !removable.isEmpty {
                            Menu("调整") {
                                if removable.count > 1 {
                                    ForEach(removable) { item in
                                        Button("去掉" + item.name) {
                                            store.hideAccessories(choiceIndex: choiceIndex, only: item.id, expected: pack)
                                        }
                                    }
                                }
                                Button(removable.count == accs.count ? "不需要" : "只保留锁定件") {
                                    store.hideAccessories(choiceIndex: choiceIndex, expected: pack)
                                }
                            }
                            .frame(minWidth: 48, minHeight: 48)
                        }
                    }
                }
                if let b = pack.blankLine, !b.isEmpty {
                    Text(b).font(.system(size: 13)).foregroundStyle(Palette.secondary).fixedSize(horizontal: false, vertical: true)
                }
                if let t = pack.technique, !t.isEmpty {
                    tipRow("穿搭技巧", t)
                }
                if let tr = pack.travel, !tr.isEmpty {
                    tipRow("🚇 出行考量", tr)
                }
                if pack.sockOptions.count == 2, !locked, choiceIndex == nil, store.plan?.pack == pack {
                    let day = store.displayKey
                    Menu {
                        ForEach(Array(pack.sockOptions.enumerated()), id: \.offset) { index, text in
                            Button(text) { store.chooseSock(alternate: index == 1, expected: pack, date: day) }
                        }
                    } label: {
                        Label(pack.selectedSock ?? "选袜子", systemImage: "chevron.up.chevron.down")
                            .frame(minHeight: 48)
                    }
                } else if let s = locked ? pack.selectedSock : pack.sock, !s.isEmpty {
                    tipRow("袜子", s)
                }
                if let n = pack.note, !n.isEmpty {
                    tipRow("💡 配饰建议", n)
                }
                ForEach(pack.hints, id: \.self) { h in
                    Text(h).font(.system(size: 13)).foregroundStyle(Palette.secondary).fixedSize(horizontal: false, vertical: true)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(12)
            .background(Palette.greenTint.opacity(0.6), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        }
    }

    private func tipRow(_ title: String, _ body: String) -> some View {
        (Text(title + "：").font(.system(size: 13, weight: .semibold)).foregroundColor(Palette.ink)
         + Text(body).font(.system(size: 13)).foregroundColor(Palette.secondary))
            .fixedSize(horizontal: false, vertical: true)
    }
}

// MARK: 单品“···”菜单

struct ItemQuickMenu: View {
    @Environment(SofuStore.self) private var store
    let item: Item
    var choiceIndex: Int?
    let onResult: (String) -> Void
    let onDetail: () -> Void

    var body: some View {
        Menu {
            Button { onResult(store.quickReplace(item.id, action: .hamper, choiceIndex: choiceIndex)) } label: {
                Label("🧺 丢进脏衣篓", systemImage: "basket")
            }
            Button { onResult(store.quickReplace(item.id, action: .skip, choiceIndex: choiceIndex)) } label: {
                Label("今天不想穿这件", systemImage: "hand.raised")
            }
            Button(action: onDetail) { Label("查看详情", systemImage: "info.circle") }
        } label: {
            Image(systemName: "ellipsis")
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(Palette.secondary)
                .frame(width: 32, height: 32)
                .contentShape(Rectangle())
        }
        .accessibilityLabel("\(item.name) 更多操作")
    }
}

struct AirBadge: View {
    let item: Item
    var body: some View {
        if DirtEngine.needsAir(item) {
            Text(DirtEngine.airBadge)
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(Palette.secondary)
                .padding(.horizontal, 6)
                .padding(.vertical, 2)
                .background(Palette.hairline.opacity(0.5), in: Capsule())
        }
    }
}

struct ToastBanner: View {
    let text: String
    var body: some View {
        Text(text)
            .font(.system(size: 14, weight: .medium))
            .foregroundStyle(.white)
            .multilineTextAlignment(.center)
            .padding(.horizontal, 16)
            .padding(.vertical, 10)
            .background(Palette.ink.opacity(0.92), in: Capsule())
            .padding(.horizontal, 24)
            .shadow(color: .black.opacity(0.15), radius: 10, y: 4)
    }
}

// MARK: 冷启动

struct ColdStartCard: View {
    @Environment(SofuStore.self) private var store
    @State private var picked: Set<String> = []

    var body: some View {
        let all = ColdStart.cells.flatMap(\.options)
        VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 4) {
                Text("快速开启穿搭雷达")
                    .font(.serif(22))
                    .foregroundStyle(Palette.ink)
                Text("衣橱里还不到 5 件衣服。勾上你有类似款的，马上给你搭出第一套，之后再拍照换成真衣服。")
                    .font(.system(size: 14))
                    .foregroundStyle(Palette.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            ForEach(ColdStart.cells) { cell in
                VStack(alignment: .leading, spacing: 8) {
                    Text(cell.title).font(.system(size: 13, weight: .semibold)).foregroundStyle(Palette.ink)
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) {
                            ForEach(cell.options) { o in
                                let on = picked.contains(o.id)
                                Button {
                                    withAnimation(.snappy) { if on { picked.remove(o.id) } else { picked.insert(o.id) } }
                                } label: {
                                    HStack(spacing: 6) {
                                        Circle().fill(Color(hexString: o.color)).frame(width: 14, height: 14)
                                            .overlay(Circle().strokeBorder(Palette.hairline))
                                        Text(o.name).font(.system(size: 13, weight: on ? .semibold : .regular))
                                        if on { Image(systemName: "checkmark").font(.system(size: 11, weight: .bold)) }
                                    }
                                    .foregroundStyle(on ? Color.white : Palette.ink)
                                    .padding(.horizontal, 12)
                                    .frame(height: 36)
                                    .background(on ? Palette.green : Palette.hairline.opacity(0.5), in: Capsule())
                                }
                                .buttonStyle(PressableStyle())
                            }
                        }
                    }
                }
            }
            Button {
                let chosen = all.filter { picked.contains($0.id) }
                withAnimation(.smooth) { store.addTemplates(chosen) }
                picked = []
            } label: {
                Text(picked.isEmpty ? "勾选“我有类似的”" : "我有这 \(picked.count) 件，帮我搭")
            }
            .buttonStyle(PrimaryButtonStyle())
            .disabled(picked.isEmpty)
            .sensoryFeedback(.selection, trigger: picked)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .card(padding: 16)
    }
}

// MARK: 每周灵感卡

struct WeeklyInspirationCard: View {
    @Environment(SofuStore.self) private var store
    let card: WeeklyCard

    var body: some View {
        let collapsed = card.collapsed ?? false
        VStack(alignment: .leading, spacing: 10) {
            Button {
                withAnimation(.smooth) { store.toggleWeeklyCollapsed() }
            } label: {
                HStack {
                    Text("🌟 本周穿搭灵感").font(.system(size: 14, weight: .semibold)).foregroundStyle(Palette.ink)
                    Spacer()
                    Image(systemName: "chevron.down")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(Palette.secondary)
                        .rotationEffect(.degrees(collapsed ? 0 : 180))
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            if !collapsed {
                Text(SofuStore.weeklyText(name: card.name, partners: card.partners))
                    .font(.system(size: 15))
                    .foregroundStyle(Palette.ink)
                    .fixedSize(horizontal: false, vertical: true)
                if let tip = card.tip, !tip.isEmpty {
                    Text(tip)
                        .font(.system(size: 13))
                        .foregroundStyle(Palette.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                if card.state == "wish" {
                    Label("已加入心愿单", systemImage: "heart.fill")
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(Palette.green)
                } else {
                    HStack(spacing: 10) {
                        Button {
                            withAnimation(.smooth) { store.wishWeekly() }
                        } label: {
                            Text("加入心愿单")
                                .font(.system(size: 14, weight: .semibold))
                                .foregroundStyle(.white)
                                .padding(.horizontal, 16)
                                .frame(height: 38)
                                .background(Palette.green, in: Capsule())
                        }
                        .buttonStyle(PressableStyle())
                        Button {
                            withAnimation(.smooth) { store.ackWeekly() }
                        } label: {
                            Text("知道了")
                                .font(.system(size: 14))
                                .foregroundStyle(Palette.secondary)
                                .padding(.horizontal, 14)
                                .frame(height: 38)
                                .overlay(Capsule().strokeBorder(Palette.hairline))
                        }
                        .buttonStyle(PressableStyle())
                    }
                    .sensoryFeedback(.success, trigger: card.state)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .card(padding: 16)
    }
}

// MARK: 明日核心单品

struct TomorrowCoreStrip: View {
    @Environment(SofuStore.self) private var store
    var title = "明天有特别想穿的吗？"

    var body: some View {
        let selected = store.state.tomorrowLockedId
        VStack(alignment: .leading, spacing: 10) {
            Label(title, systemImage: "lock")
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(Palette.ink)
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 10) {
                    tile(on: selected == nil, title: "不指定") {
                        ZStack {
                            Palette.hairline.opacity(0.4)
                            Image(systemName: "sparkles").font(.system(size: 22)).foregroundStyle(Palette.green)
                        }
                    } action: { store.state.tomorrowLockedId = nil }
                    ForEach(store.chainLockCandidates) { item in
                        tile(on: selected == item.id, title: item.name) {
                            RefImage(ref: item.shownImg, tint: item.color)
                        } action: { store.state.tomorrowLockedId = item.id }
                    }
                }
                .padding(.vertical, 2)
            }
        }
        .sensoryFeedback(.selection, trigger: selected)
    }

    private func tile<V: View>(on: Bool, title: String, @ViewBuilder image: () -> V, action: @escaping () -> Void) -> some View {
        Button(action: { withAnimation(.snappy) { action() } }) {
            VStack(alignment: .leading, spacing: 6) {
                image()
                    .frame(width: 84, height: 104)
                    .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(on ? Palette.green : Palette.hairline, lineWidth: on ? 2.5 : 1))
                Text(title)
                    .font(.system(size: 12, weight: on ? .semibold : .regular))
                    .foregroundStyle(on ? Palette.green : Palette.ink)
                    .lineLimit(2)
                    .frame(width: 84, alignment: .leading)
            }
        }
        .buttonStyle(PressableStyle())
    }
}
