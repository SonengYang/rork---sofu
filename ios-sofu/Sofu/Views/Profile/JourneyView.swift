import SwiftUI
import UIKit

// MARK: - 旅程

struct JourneyView: View {
    @Environment(SofuStore.self) private var store

    var body: some View {
        let owned = Set(store.state.items.filter(\.owned).map(\.id))
        let worn = WearSummary.counts(store.state.logs, owned: owned, through: store.todayKey)
        let progress = WearSummary.progress(store.state, through: store.todayKey, vocabulary: StyleProfileEngine.styles)
        let list = store.milestoneList
        let notes = Dictionary(store.state.milestones.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("第 \(store.daysTogether) 天")
                        .font(.serif(40))
                        .foregroundStyle(Palette.ink)
                    Text("和索服一起")
                        .font(.system(size: 15))
                        .foregroundStyle(Palette.secondary)
                }
                HStack(spacing: 0) {
                    stat("\(store.recordedDays.count)", "记录的天数")
                    divider
                    stat("\(store.streak)", "连续天数")
                    divider
                    stat("\(store.newColors.count)", "新穿的颜色")
                }
                .card(padding: 16)

                if !worn.isEmpty {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("已穿 \(worn.count) / \(owned.count) 件 · \(progress.outfits) 种完整组合")
                        ProgressView(value: Double(worn.count), total: Double(owned.count))
                        if !progress.firstStyles.isEmpty {
                            Text("风格探索 · \(progress.firstStyles.count) / \(StyleProfileEngine.styles.count)")
                            Text(progress.firstStyles.keys.sorted().joined(separator: "、"))
                        }
                        if let key = progress.returns.keys.max() {
                            let names = (progress.returns[key] ?? []).sorted().compactMap { store.itemsById[$0]?.name }
                            Text(key + " · 相隔至少 30 天再次记录 " + names.joined(separator: "、"))
                                .font(.subheadline)
                        }
                    }.card(padding: 16)
                }
                if let next = store.nextMilestone {
                    VStack(alignment: .leading, spacing: 6) {
                        Text("下一站")
                            .font(.system(size: 13, weight: .medium))
                            .foregroundStyle(Palette.canvas.opacity(0.7))
                        Text(next.title)
                            .font(.serif(22))
                            .foregroundStyle(Palette.canvas)
                        Text(next.line)
                            .font(.system(size: 14))
                            .foregroundStyle(Palette.canvas.opacity(0.85))
                    }
                    .padding(20)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(Palette.green, in: RoundedRectangle(cornerRadius: Layout.radius, style: .continuous))
                }

                SectionTitle(text: "里程碑")
                VStack(alignment: .leading, spacing: 0) {
                    ForEach(Array(list.enumerated()), id: \.element.id) { idx, m in
                        HStack(alignment: .top, spacing: 14) {
                            VStack(spacing: 0) {
                                Circle()
                                    .fill(m.reached ? Palette.green : Palette.canvas)
                                    .overlay(Circle().strokeBorder(m.reached ? Palette.green : Palette.hairline, lineWidth: 1.5))
                                    .frame(width: 14, height: 14)
                                    .padding(.top, 3)
                                if idx < list.count - 1 {
                                    Rectangle().fill(Palette.hairline).frame(width: 1.5).frame(maxHeight: .infinity)
                                }
                            }
                            VStack(alignment: .leading, spacing: 4) {
                                HStack {
                                    Text(m.title)
                                        .font(.system(size: 16, weight: .medium))
                                        .foregroundStyle(m.reached ? Palette.ink : Palette.secondary)
                                    Spacer()
                                    if let d = notes[m.id]?.date {
                                        Text(d).font(.system(size: 12)).foregroundStyle(Palette.secondary)
                                    }
                                }
                                Text(m.line)
                                    .font(.system(size: 14))
                                    .foregroundStyle(Palette.secondary)
                                if let note = notes[m.id]?.note {
                                    Text("“\(note)”")
                                        .font(.serif(15))
                                        .foregroundStyle(Palette.green)
                                        .padding(.top, 2)
                                }
                            }
                            .padding(.bottom, 22)
                        }
                    }
                }
            }
            .padding(.horizontal, Layout.margin)
            .padding(.vertical, 16)
            .readableColumn()
        }
        .background(Palette.canvas)
        .navigationTitle("成就")
        .navigationBarTitleDisplayMode(.inline)
    }

    private var divider: some View {
        Rectangle().fill(Palette.hairline).frame(width: 1, height: 36)
    }

    private func stat(_ value: String, _ label: String) -> some View {
        VStack(spacing: 4) {
            Text(value).font(.serif(26)).foregroundStyle(Palette.ink)
            Text(label).font(.system(size: 12)).foregroundStyle(Palette.secondary)
        }
        .frame(maxWidth: .infinity)
    }
}

// MARK: - 里程碑半屏

struct MilestoneSheet: View {
    @Environment(SofuStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    let milestoneId: String
    @State private var note = ""

    var body: some View {
        let m = store.milestoneList.first { $0.id == milestoneId }
        VStack(alignment: .leading, spacing: 18) {
            Image(systemName: "flag.fill")
                .font(.system(size: 22))
                .foregroundStyle(Palette.green)
                .frame(width: 52, height: 52)
                .background(Palette.greenTint, in: Circle())
                .padding(.top, 28)
            VStack(alignment: .leading, spacing: 6) {
                Text(m?.title ?? "新的里程碑")
                    .font(.serif(28))
                    .foregroundStyle(Palette.ink)
                Text("和索服一起的第 \(store.daysTogether) 天")
                    .font(.system(size: 15))
                    .foregroundStyle(Palette.secondary)
            }
            TextField("写一句话留给以后的自己", text: $note, axis: .vertical)
                .lineLimit(2...4)
                .font(.system(size: 16))
                .padding(14)
                .card(padding: 0)
            Spacer(minLength: 0)
            Button("收进成就") {
                store.keepMilestone(milestoneId, note: note)
                dismiss()
            }
            .buttonStyle(PrimaryButtonStyle())
            .padding(.bottom, 12)
        }
        .padding(.horizontal, Layout.margin)
        .background(Palette.canvas)
        .interactiveDismissDisabled(false)
        .onDisappear {
            // Swiping away still records it, without a note.
            if store.state.pendingMilestone == milestoneId { store.keepMilestone(milestoneId, note: note) }
        }
    }
}

// MARK: - 年末总结

struct YearRecapView: View {
    @Environment(SofuStore.self) private var store
    let recap: YearRecap
    @State private var page = 0
    @State private var saved = false
    @State private var pdfURL: URL?
    private let pages = 6

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 4) {
                ForEach(0..<pages, id: \.self) { i in
                    Capsule()
                        .fill(i <= page ? Palette.canvas : Palette.canvas.opacity(0.3))
                        .frame(height: 3)
                }
            }
            .padding(.horizontal, Layout.margin)
            .padding(.top, 8)

            ZStack {
                content(page)
                    .id(page)
                    .transition(.opacity.combined(with: .scale(scale: 0.98)))
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .contentShape(Rectangle())
            .onTapGesture { location in
                withAnimation(.smooth(duration: 0.35)) {
                    if location.x < 100 { page = max(0, page - 1) } else { page = min(pages - 1, page + 1) }
                }
            }
        }
        .background(Palette.green.ignoresSafeArea())
        .toolbarColorScheme(.dark, for: .navigationBar)
        .navigationBarTitleDisplayMode(.inline)
        .onAppear { store.keepRecap(recap) }
        .sensoryFeedback(.selection, trigger: page)
    }

    @ViewBuilder
    private func content(_ i: Int) -> some View {
        switch i {
        case 0:
            big(top: "你的 \(String(recap.year))", number: "\(recap.days)", bottom: "这一年，你记录了这么多天穿了什么。")
        case 1:
            big(top: "衣橱", number: "\(recap.items)", bottom: "件衣服，陪你走过这一年。")
        case 2:
            VStack(spacing: 26) {
                Text("你穿过的颜色").font(.serif(26)).foregroundStyle(Palette.canvas)
                colorGrid
                if !recap.firstColors.isEmpty {
                    Text("第一次穿：" + recap.firstColors.prefix(4).joined(separator: "、"))
                        .font(.system(size: 16))
                        .foregroundStyle(Palette.canvas.opacity(0.85))
                }
            }
            .padding(Layout.margin)
        case 3:
            VStack(spacing: 20) {
                Text("穿得最多的一件").font(.serif(26)).foregroundStyle(Palette.canvas)
                if let img = recap.topItemImg {
                    RefImage(ref: img)
                        .frame(width: 200, height: 240)
                        .clipShape(RoundedRectangle(cornerRadius: Layout.radius, style: .continuous))
                }
                Text(recap.topItemName ?? "还没有记录")
                    .font(.serif(22))
                    .foregroundStyle(Palette.canvas)
                if recap.topItemCount > 0 {
                    Text("穿了 \(recap.topItemCount) 次").font(.system(size: 16)).foregroundStyle(Palette.canvas.opacity(0.85))
                }
            }
            .padding(Layout.margin)
        case 4:
            VStack(alignment: .leading, spacing: 18) {
                Text("这一年的里程碑").font(.serif(26)).foregroundStyle(Palette.canvas)
                if recap.milestones.isEmpty {
                    Text("明年见。").font(.system(size: 17)).foregroundStyle(Palette.canvas.opacity(0.85))
                }
                ForEach(recap.milestones, id: \.self) { m in
                    HStack(spacing: 12) {
                        Image(systemName: "flag.fill").foregroundStyle(Palette.canvas.opacity(0.7))
                        Text(m).font(.system(size: 18)).foregroundStyle(Palette.canvas)
                    }
                }
            }
            .padding(Layout.margin * 1.5)
            .frame(maxWidth: .infinity, alignment: .leading)
        default:
            finalPage
        }
    }

    private func big(top: String, number: String, bottom: String) -> some View {
        VStack(spacing: 14) {
            Text(top).font(.serif(24)).foregroundStyle(Palette.canvas.opacity(0.8))
            Text(number).font(.serif(96)).foregroundStyle(Palette.canvas)
            Text(bottom)
                .font(.system(size: 17))
                .foregroundStyle(Palette.canvas.opacity(0.85))
                .multilineTextAlignment(.center)
        }
        .padding(Layout.margin * 1.5)
    }

    private var colorGrid: some View {
        let cols = Array(repeating: GridItem(.fixed(44), spacing: 12), count: 4)
        return LazyVGrid(columns: cols, spacing: 12) {
            ForEach(Array(recap.colorHexes.enumerated()), id: \.offset) { _, hex in
                Circle()
                    .fill(Color(hexString: hex))
                    .frame(width: 44, height: 44)
                    .overlay(Circle().strokeBorder(Palette.canvas.opacity(0.4), lineWidth: 1))
            }
        }
    }

    private var finalPage: some View {
        VStack(spacing: 20) {
            RecapPoster(recap: recap)
                .frame(width: 270, height: 400)
                .clipShape(RoundedRectangle(cornerRadius: Layout.radius, style: .continuous))
                .shadow(color: .black.opacity(0.25), radius: 20, y: 10)
            HStack(spacing: 10) {
                Button { savePoster() } label: {
                    Label(saved ? "已保存" : "保存海报", systemImage: saved ? "checkmark" : "arrow.down.to.line")
                }
                .buttonStyle(RecapButton())
                if let url = pdfURL {
                    ShareLink(item: url) { Label("导出 PDF", systemImage: "doc") }
                        .buttonStyle(RecapButton())
                }
                if let img = posterImage() {
                    ShareLink(item: Image(uiImage: img), preview: SharePreview("你的 \(String(recap.year))", image: Image(uiImage: img))) {
                        Label("分享", systemImage: "square.and.arrow.up")
                    }
                    .buttonStyle(RecapButton())
                }
            }
            .padding(.horizontal, Layout.margin)
        }
        .onAppear { pdfURL = makePDF() }
    }

    @MainActor
    private func posterImage() -> UIImage? {
        let r = ImageRenderer(content: RecapPoster(recap: recap).frame(width: 540, height: 800))
        r.scale = 2
        return r.uiImage
    }

    private func savePoster() {
        guard let img = posterImage() else { return }
        UIImageWriteToSavedPhotosAlbum(img, nil, nil, nil)
        withAnimation { saved = true }
    }

    @MainActor
    private func makePDF() -> URL? {
        let url = URL.temporaryDirectory.appending(path: "索服-\(recap.year).pdf")
        let r = ImageRenderer(content: RecapPoster(recap: recap).frame(width: 540, height: 800))
        var ok = false
        r.render { size, draw in
            var box = CGRect(origin: .zero, size: size)
            guard let ctx = CGContext(url as CFURL, mediaBox: &box, nil) else { return }
            ctx.beginPDFPage(nil)
            draw(ctx)
            ctx.endPDFPage()
            ctx.closePDF()
            ok = true
        }
        return ok ? url : nil
    }
}

private struct RecapButton: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 14, weight: .semibold))
            .foregroundStyle(Palette.canvas)
            .padding(.horizontal, 14)
            .frame(height: 44)
            .background(Capsule().strokeBorder(Palette.canvas.opacity(0.5), lineWidth: 1))
            .scaleEffect(configuration.isPressed ? 0.96 : 1)
    }
}

/// The year's poster: saved, shared and exported as PDF.
struct RecapPoster: View {
    let recap: YearRecap

    var body: some View {
        GeometryReader { geo in
            let s = geo.size.width / 270
            VStack(alignment: .leading, spacing: 14 * s) {
                Text("索服 · \(String(recap.year))")
                    .font(.system(size: 11 * s, weight: .medium))
                    .tracking(2)
                    .foregroundStyle(Palette.secondary)
                Text("\(recap.days) 天")
                    .font(.serif(44 * s))
                    .foregroundStyle(Palette.ink)
                Text("记录了穿什么 · 衣橱 \(recap.items) 件")
                    .font(.system(size: 12 * s))
                    .foregroundStyle(Palette.secondary)
                HStack(spacing: 6 * s) {
                    ForEach(Array(recap.colorHexes.prefix(8).enumerated()), id: \.offset) { _, hex in
                        Circle().fill(Color(hexString: hex)).frame(width: 18 * s, height: 18 * s)
                            .overlay(Circle().strokeBorder(Palette.hairline, lineWidth: 1))
                    }
                }
                Spacer(minLength: 0)
                if let img = recap.topItemImg, let ui = ImageCache.image(img) ?? UIImage(named: img) {
                    HStack(spacing: 12 * s) {
                        Image(uiImage: ui).resizable().scaledToFill()
                            .frame(width: 70 * s, height: 84 * s)
                            .clipShape(RoundedRectangle(cornerRadius: 10 * s, style: .continuous))
                        VStack(alignment: .leading, spacing: 4 * s) {
                            Text("穿得最多").font(.system(size: 11 * s)).foregroundStyle(Palette.secondary)
                            Text(recap.topItemName ?? "").font(.serif(16 * s)).foregroundStyle(Palette.ink).lineLimit(2)
                            Text("\(recap.topItemCount) 次").font(.system(size: 12 * s)).foregroundStyle(Palette.green)
                        }
                    }
                }
                if !recap.milestones.isEmpty {
                    Text(recap.milestones.prefix(3).joined(separator: " · "))
                        .font(.system(size: 11 * s))
                        .foregroundStyle(Palette.green)
                }
            }
            .padding(22 * s)
            .frame(width: geo.size.width, height: geo.size.height, alignment: .topLeading)
            .background(Palette.canvas)
        }
    }
}
