import SwiftUI

/// "先补这几件" at the top of 想买的: 3–5 pieces that open up the most new outfits, within a budget.
struct GapPlanSection: View {
    @Environment(SofuStore.self) private var store
    @Environment(\.openURL) private var openURL
    let open: (Item) -> Void
    @State private var tier = "3000"
    @State private var expanded: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            SectionTitle(text: "先补这几件")
            if let plan = store.v8.gapPlan {
                tierChips(selected: plan.tier) { store.setGapTier($0) }
                if let left = store.budgetLeft, plan.picks.contains(where: \.done) {
                    Text("预算还剩 ¥\(max(0, left))")
                        .font(.system(size: 14, weight: .medium))
                        .foregroundStyle(Palette.green)
                }
                ForEach(plan.picks) { pick in pickCard(pick) }
                Button {
                    Task { await store.buildGapPlan(tier: plan.tier) }
                } label: {
                    HStack(spacing: 6) {
                        if store.planningGaps { ProgressView().controlSize(.small) }
                        Text(store.planningGaps ? "正在重新看" : "按现在的衣橱重新看")
                    }
                    .font(.system(size: 14, weight: .medium))
                    .foregroundStyle(Palette.secondary)
                    .frame(maxWidth: .infinity, minHeight: 40)
                }
                .buttonStyle(PressableStyle())
                .disabled(store.planningGaps)
            } else if let wait = store.gapWait {
                Text(wait)
                    .font(.system(size: 15))
                    .foregroundStyle(Palette.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .card(padding: 16)
            } else {
                VStack(alignment: .leading, spacing: 14) {
                    Text("总预算")
                        .font(.system(size: 14, weight: .medium))
                        .foregroundStyle(Palette.ink)
                    tierChips(selected: tier) { tier = $0 }
                    if store.planningGaps {
                        HStack(spacing: 10) {
                            ProgressView().tint(Palette.green)
                            Text("正在看你的衣橱缺什么")
                                .font(.system(size: 15, weight: .medium))
                                .foregroundStyle(Palette.ink)
                        }
                        .frame(maxWidth: .infinity, minHeight: 52)
                    } else {
                        Button(store.gapsFailed ? "没看出来，再试一次" : "看看缺什么") {
                            Task { await store.buildGapPlan(tier: tier) }
                        }
                        .buttonStyle(OutlineButtonStyle())
                    }
                }
                .card(padding: 16)
            }
        }
        .animation(.smooth, value: store.v8.gapPlan)
        .animation(.smooth, value: expanded)
        .sensoryFeedback(.selection, trigger: expanded)
    }

    private func tierChips(selected: String, pick: @escaping (String) -> Void) -> some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(SofuStore.budgetTiers, id: \.id) { t in
                    ChoiceChip(label: t.label, on: selected == t.id) { pick(t.id) }
                }
            }
        }
    }

    private func pickCard(_ pick: GapPick) -> some View {
        let matched = pick.matchedItemId.flatMap { store.itemsById[$0] }
        return VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline) {
                Text(pick.extraLooks > 0 ? "加一件还能多出 \(pick.extraLooks) 套" : "加一件，搭配更顺")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(Palette.green)
                Spacer()
                if pick.done {
                    Label("已买到", systemImage: "checkmark.circle.fill")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(Palette.green)
                }
            }
            Text("\(pick.color)\(pick.category)")
                .font(.serif(20))
                .foregroundStyle(Palette.ink)
                .strikethrough(pick.done, color: Palette.secondary)
            Text([pick.fabric, pick.fit].filter { !$0.isEmpty }.joined(separator: " · "))
                .font(.system(size: 14))
                .foregroundStyle(Palette.secondary)
            Text(pick.why)
                .font(.system(size: 15))
                .foregroundStyle(Palette.ink)
                .fixedSize(horizontal: false, vertical: true)

            HStack(spacing: 16) {
                if let size = pick.size, !size.isEmpty {
                    Text("建议尺码 \(size)")
                        .font(.system(size: 14))
                        .foregroundStyle(Palette.ink)
                }
                if let b = store.budget(for: pick), !pick.done {
                    Stepper(value: Binding(get: { b }, set: { store.setGapBudget(pick.id, yuan: max(0, $0)) }),
                            in: 0...50_000, step: 50) {
                        Text("预算 ¥\(b)")
                            .font(.system(size: 14, weight: .medium))
                            .foregroundStyle(Palette.ink)
                    }
                }
            }

            if let matched {
                Button { open(matched) } label: {
                    HStack(spacing: 10) {
                        Thumb(ref: matched.shownImg, tint: matched.color, width: 44, height: 55, radius: 8)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(matched.name)
                                .font(.system(size: 14, weight: .medium))
                                .foregroundStyle(Palette.ink)
                                .lineLimit(1)
                            Text(pick.done ? "已进衣橱" : "看尺码和怎么搭")
                                .font(.system(size: 13))
                                .foregroundStyle(Palette.secondary)
                        }
                        Spacer()
                        Image(systemName: "chevron.right")
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(Palette.secondary)
                    }
                    .padding(10)
                    .background(Palette.canvas, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                }
                .buttonStyle(PressableStyle())
            }

            if !pick.done {
                VStack(spacing: 0) {
                    ForEach(pick.styles) { style in
                        Divider().overlay(Palette.hairline)
                        styleRow(pick, style)
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .card(padding: 16)
        .opacity(pick.done ? 0.75 : 1)
    }

    private func styleRow(_ pick: GapPick, _ style: GapStyle) -> some View {
        let on = expanded == style.id
        let busy = store.generatingTryOns.contains(store.gapStyleKey(style))
        return VStack(alignment: .leading, spacing: 10) {
            Button {
                expanded = on ? nil : style.id
            } label: {
                HStack {
                    Text(style.name)
                        .font(.system(size: 15, weight: .medium))
                        .foregroundStyle(Palette.ink)
                    Spacer()
                    Text(style.price)
                        .font(.system(size: 13))
                        .foregroundStyle(Palette.secondary)
                    Image(systemName: "chevron.down")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(Palette.secondary)
                        .rotationEffect(.degrees(on ? 180 : 0))
                }
                .frame(minHeight: 44)
                .contentShape(Rectangle())
            }
            .buttonStyle(PressableStyle())

            if on {
                HStack(alignment: .top, spacing: 12) {
                    Group {
                        if let ref = style.image {
                            RefImage(ref: ref)
                        } else if busy {
                            Palette.canvas.overlay { ProgressView().controlSize(.small).tint(Palette.green) }
                        } else {
                            Palette.canvas.overlay {
                                if store.tryOnFailed.contains(store.gapStyleKey(style)) {
                                    Button("再试一次") { Task { await store.drawGapStyle(pick, style) } }
                                        .font(.system(size: 13, weight: .medium))
                                        .foregroundStyle(Palette.green)
                                } else {
                                    Image(systemName: "tshirt")
                                        .foregroundStyle(Palette.secondary)
                                }
                            }
                        }
                    }
                    .frame(width: 110, height: 138)
                    .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                    .overlay(alignment: .bottomLeading) {
                        if style.image != nil { AIBadge().scaleEffect(0.85, anchor: .bottomLeading).padding(4) }
                    }

                    VStack(alignment: .leading, spacing: 8) {
                        Text(style.points)
                            .font(.system(size: 14))
                            .foregroundStyle(Palette.ink)
                            .fixedSize(horizontal: false, vertical: true)
                        HStack(spacing: 8) {
                            shopButton("去淘宝搜", keyword: style.keyword, shop: "taobao")
                            shopButton("去京东搜", keyword: style.keyword, shop: "jd")
                        }
                    }
                }
                .padding(.bottom, 12)
                .transition(.opacity)
                .task(id: style.id) { await store.drawGapStyle(pick, style) }
            }
        }
    }

    private func shopButton(_ title: String, keyword: String, shop: String) -> some View {
        Button {
            if let url = SofuStore.searchURL(keyword, shop: shop) { openURL(url) }
        } label: {
            Text(title)
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(Palette.green)
                .padding(.horizontal, 12)
                .frame(height: 34)
                .overlay(Capsule().strokeBorder(Palette.green.opacity(0.4)))
        }
        .buttonStyle(PressableStyle())
    }
}
