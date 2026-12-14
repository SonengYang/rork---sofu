import SwiftUI

/// One note from "今天读一点".
struct TipDetailView: View {
    @Environment(SofuStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    let tip: Tip
    @State private var showMine = false

    var body: some View {
        VStack(spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    HStack {
                        Text(tip.category)
                            .font(.system(size: 12, weight: .medium))
                            .foregroundStyle(Palette.green)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 4)
                            .background(Palette.greenTint, in: Capsule())
                        Spacer()
                        Button { dismiss() } label: {
                            Image(systemName: "xmark")
                                .font(.system(size: 14, weight: .semibold))
                                .foregroundStyle(Palette.secondary)
                                .frame(width: 36, height: 36)
                        }
                        .accessibilityLabel("关闭")
                    }
                    .padding(.top, 16)

                    TipDots(colors: tip.colors, size: 44)
                    Text(tip.title).font(.serif(26)).foregroundStyle(Palette.ink)
                    Text(tip.summary).font(.system(size: 16)).foregroundStyle(Palette.secondary)

                    VStack(alignment: .leading, spacing: 0) {
                        ForEach(Array(tip.lines.enumerated()), id: \.offset) { i, line in
                            if i > 0 { Hairline().padding(.vertical, 12) }
                            Text(line)
                                .font(.system(size: 15))
                                .foregroundStyle(Palette.ink)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                    .card(padding: 16)

                    SectionTitle(text: "可以这样配")
                    LazyVGrid(columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)], spacing: 10) {
                        ForEach(TipLibrary.examplePairs, id: \.0) { a, ah, b, bh in
                            HStack(spacing: 10) {
                                TipDots(colors: [ah, bh], size: 26)
                                Text("\(a) + \(b)").font(.system(size: 13)).foregroundStyle(Palette.ink).lineLimit(1)
                                Spacer(minLength: 0)
                            }
                            .card(padding: 12)
                        }
                    }

                    if showMine {
                        mine.transition(.opacity)
                    }
                }
                .padding(.horizontal, Layout.margin)
                .padding(.bottom, 20)
                .readableColumn()
            }

            if !showMine {
                Button("用你衣橱里的试试") { withAnimation(.smooth) { showMine = true } }
                    .buttonStyle(PrimaryButtonStyle())
                    .padding(.horizontal, Layout.margin)
                    .padding(.vertical, 12)
                    .readableColumn()
            }
        }
    }

    private var matches: [Item] {
        let owned = store.owned
        guard !tip.colors.isEmpty else { return Array(owned.prefix(4)) }
        let scored = owned.map { item in
            (item, tip.colors.map { Insights.colourDistance(item.color, $0) }.min() ?? 999)
        }
        return scored.sorted { $0.1 < $1.1 }.prefix(4).map(\.0)
    }

    private var mine: some View {
        VStack(alignment: .leading, spacing: 12) {
            SectionTitle(text: "你衣橱里的")
            if matches.isEmpty {
                Text("衣橱里还没有衣服").font(.system(size: 14)).foregroundStyle(Palette.secondary)
            } else {
                LazyVGrid(columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)], spacing: 10) {
                    ForEach(matches) { item in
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
        }
    }
}
