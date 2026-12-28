import SwiftUI
import PhotosUI

// MARK: Size advice card

struct SizeAdviceCard: View {
    let advice: SizeAdvice
    var brandName: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                Text("建议买")
                    .font(.system(size: 14))
                    .foregroundStyle(Palette.secondary)
                Text(advice.size)
                    .font(.serif(30))
                    .foregroundStyle(Palette.ink)
                Spacer()
                Text(advice.confidenceLabel)
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(advice.confidence == "high" ? Palette.green : Palette.secondary)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 4)
                    .background(advice.confidence == "high" ? Palette.greenTint : Palette.hairline.opacity(0.5), in: Capsule())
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
            if let note = advice.note {
                Text(note)
                    .font(.system(size: 13))
                    .foregroundStyle(Palette.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .card(padding: 16)
    }
}

// MARK: Wishlist item

struct TryOnSheet: View {
    @Environment(SofuStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    let item: Item
    @State private var buying = false
    @State private var boughtSize: String?
    @State private var feeling: String?

    var body: some View {
        let result = Insights.tryOn(item, owned: store.owned, profile: store.state.profile)
        let brand = store.brand(for: item)
        let advice = item.sizeAdvice ?? store.sizeAdvice(for: item, brand: brand)
        let line = SizeAdvisor.line(for: item, profile: store.state.profile)
        let hasSize = SizeAdvisor.category(for: item, line: line) != nil
        VStack(spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    RefImage(ref: item.img, tint: item.color)
                        .aspectRatio(4 / 5, contentMode: .fit)
                        .frame(maxWidth: .infinity)
                        .clipShape(RoundedRectangle(cornerRadius: Layout.radius, style: .continuous))
                        .overlay(alignment: .topLeading) { Pill(text: "想买的").padding(12) }
                        .padding(.top, 20)

                    VStack(alignment: .leading, spacing: 4) {
                        HStack(alignment: .firstTextBaseline) {
                            Text(item.name).font(.serif(24)).foregroundStyle(Palette.ink)
                            Spacer()
                            if let price = item.price {
                                Text("¥\(price)").font(.system(size: 15)).foregroundStyle(Palette.secondary)
                            }
                        }
                        HStack(spacing: 8) {
                            Text([brand?.name ?? item.brand, item.source].compactMap { $0 }.joined(separator: " · "))
                                .font(.system(size: 13))
                                .foregroundStyle(Palette.secondary)
                            if let link = item.link, let url = URL(string: link) {
                                Link("打开商品页 ›", destination: url)
                                    .font(.system(size: 13, weight: .medium))
                                    .foregroundStyle(Palette.green)
                            }
                        }
                    }

                    if buying {
                        purchasePanel(brand: brand, advice: advice, hasSize: hasSize)
                            .transition(.opacity.combined(with: .move(edge: .top)))
                    } else {
                        if let advice {
                            SizeAdviceCard(advice: advice, brandName: brand?.name)
                        }

                        WishLookRows(item: item)
                        if let similar = result.similar {
                            HStack(spacing: 12) {
                                Thumb(ref: similar.img, tint: similar.color, width: 44, height: 58, radius: 8)
                                VStack(alignment: .leading, spacing: 3) {
                                    Text("你已有一件很像的")
                                        .font(.system(size: 16, weight: .semibold))
                                        .foregroundStyle(Palette.green)
                                    Text("\(similar.name)：同位置、颜色接近，近 30 天穿了 \(store.wearCounts[similar.id] ?? 0) 次。要买也不拦你")
                                        .font(.system(size: 13))
                                        .foregroundStyle(Palette.secondary)
                                }
                            }
                            .card(padding: 12)
                        }

                        if !result.checks.isEmpty {
                            VStack(alignment: .leading, spacing: 0) {
                                ForEach(Array(result.checks.enumerated()), id: \.offset) { idx, check in
                                    HStack(alignment: .top, spacing: 12) {
                                        Text("\(idx + 1)")
                                            .font(.serif(16))
                                            .foregroundStyle(Palette.green)
                                            .frame(width: 16)
                                        Text(check)
                                            .font(.system(size: 15))
                                            .foregroundStyle(Palette.ink)
                                            .fixedSize(horizontal: false, vertical: true)
                                    }
                                    .padding(.vertical, 12)
                                    if idx < result.checks.count - 1 { Hairline() }
                                }
                            }
                            .card(padding: 14)
                        }
                    }
                }
                .padding(.horizontal, Layout.margin)
                .readableColumn()
                .animation(.smooth, value: buying)
            }

            HStack(spacing: 12) {
                if buying {
                    Button("返回") { withAnimation(.smooth) { buying = false } }
                        .buttonStyle(OutlineButtonStyle())
                    Button("放进衣橱") {
                        store.purchased(item.id, size: hasSize ? boughtSize : nil, feeling: hasSize && boughtSize != nil ? feeling : nil)
                        dismiss()
                    }
                    .buttonStyle(PrimaryButtonStyle())
                } else {
                    Button("先不买") { store.deleteItem(item.id); dismiss() }
                        .buttonStyle(OutlineButtonStyle())
                    Button("已买到") { startBuying(advice) }
                        .buttonStyle(PrimaryButtonStyle())
                }
            }
            .padding(.horizontal, Layout.margin)
            .padding(.vertical, 12)
            .readableColumn()
        }
        .sensoryFeedback(.selection, trigger: boughtSize)
    }

    private func startBuying(_ advice: SizeAdvice?) {
        boughtSize = item.size ?? advice?.size
        withAnimation(.smooth) { buying = true }
    }

    @ViewBuilder
    private func purchasePanel(brand: BrandEntry?, advice: SizeAdvice?, hasSize: Bool) -> some View {
        if hasSize {
            let options = SizeAdvisor.options(for: item, brand: brand, profile: store.state.profile, library: store.library)
            VStack(alignment: .leading, spacing: 14) {
                Text("买了哪个码？")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(Palette.ink)
                FlowChips(options: options, selected: boughtSize) { boughtSize = $0 }
                Text("穿上感觉")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(Palette.ink)
                    .padding(.top, 4)
                HStack(spacing: 8) {
                    ForEach([("small", "偏小"), ("fit", "合身"), ("large", "偏大")], id: \.0) { key, label in
                        ChoiceChip(label: label, on: feeling == key) { feeling = feeling == key ? nil : key }
                    }
                }
            }
            .card(padding: 16)
        } else {
            Text("不用选尺码，直接放进衣橱。")
                .font(.system(size: 15))
                .foregroundStyle(Palette.ink)
                .frame(maxWidth: .infinity, alignment: .leading)
                .card(padding: 16)
        }
    }
}

// MARK: Chips

struct ChoiceChip: View {
    let label: String
    let on: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(label)
                .font(.system(size: 15, weight: on ? .semibold : .regular))
                .foregroundStyle(on ? Palette.green : Palette.ink)
                .padding(.horizontal, 14)
                .frame(minWidth: 48, minHeight: 38)
                .background(on ? Palette.greenTint : .clear, in: Capsule())
                .overlay(Capsule().strokeBorder(on ? Palette.green : Palette.hairline, lineWidth: 1))
        }
        .buttonStyle(PressableStyle())
    }
}

struct FlowChips: View {
    let options: [String]
    let selected: String?
    let pick: (String) -> Void

    var body: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 64), spacing: 8)], alignment: .leading, spacing: 8) {
            ForEach(options, id: \.self) { o in
                ChoiceChip(label: o, on: selected == o) { pick(o) }
            }
        }
    }
}

struct WishLookRows: View {
    @Environment(SofuStore.self) private var store
    let item: Item

    var body: some View {
        let looks = store.wishOutfits(item: item)
        if looks.isEmpty {
            Text("当前可穿单品还配不出完整造型。").foregroundStyle(Palette.secondary)
        }
        ForEach(Array(looks.enumerated()), id: \.offset) { _, look in
            VStack(alignment: .leading, spacing: 8) {
                Text(look.occasion.rawValue).font(.headline)
                FlatLay(items: look.items)
            }
        }
    }
}
