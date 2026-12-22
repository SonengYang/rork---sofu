import SwiftUI
import PhotosUI

/// 7.9: how the user dresses, read from their own photos and the outfits they like.
/// Every recommendation starts from this; a line that is not them can be struck out.
struct StyleDNAView: View {
    @Environment(SofuStore.self) private var store
    @State private var askConsent = false
    @State private var showPicker = false
    @State private var picks: [PhotosPickerItem] = []
    @State private var adding = false
    @State private var boundaryDraft = ""

    private let cols = [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10),
                        GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)]

    var body: some View {
        SubPage(title: "你的风格") {
            if let dna = store.state.styleDNA {
                summaryCard(dna)
                section("常这样穿", dna.signatures)
                section("一直保留", dna.keep)
                section("不碰", dna.never)
                boundaryCard
                if store.state.personalization && !store.state.noGuidance {
                    section("可以试试", dna.growth)
                }
            } else if store.analyzingDNA {
                analyzing
            } else {
                VStack(alignment: .leading, spacing: 8) {
                    Text("还没读懂你的穿法")
                        .font(.serif(20))
                        .foregroundStyle(Palette.ink)
                    Text("加几张日常穿搭照，或者下面加几张喜欢的穿搭截图")
                        .font(.system(size: 14))
                        .foregroundStyle(Palette.secondary)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .card(padding: 18)
            }

            if let tracks = store.styleTracks {
                tracksCard(tracks)
            }

            likesGrid

            if store.state.styleDNA != nil && store.analyzingDNA {
                analyzing
            } else if canAnalyze {
                Button(store.state.styleDNA == nil ? "开始分析" : "重新分析") {
                    Task { await store.analyzeStyleDNA() }
                }
                .buttonStyle(OutlineButtonStyle())
                .disabled(store.analyzingDNA)
            }
        }
        .alert("让我们看看你喜欢的穿搭？", isPresented: $askConsent) {
            Button("不用", role: .cancel) {}
            Button("同意") {
                store.allowStylePhotos()
                showPicker = true
            }
        } message: {
            Text("截图会发给 \(AIConfig.providerName)，用来读懂你喜欢的穿法，存在这台手机上（登录后也会备份到你的账号）。")
        }
        .photosPicker(isPresented: $showPicker, selection: $picks,
                      maxSelectionCount: max(1, 8 - store.likePhotos.count), matching: .images)
        .onChange(of: picks) { _, list in
            guard !list.isEmpty else { return }
            adding = true
            Task {
                var images: [UIImage] = []
                for p in list {
                    if let data = try? await p.loadTransferable(type: Data.self), let ui = ImageCache.downsampled(data) { images.append(ui) }
                }
                picks = []
                await store.addLikePhotos(images)
                adding = false
            }
        }
    }

    /// 任务五：工作日/周末两套偏好，只读；推荐按当天是周几取其中一套。
    private func tracksCard(_ t: StyleTracks) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("两种日子的你")
                .font(.serif(20))
                .foregroundStyle(Palette.ink)
            trackRow("工作日", "briefcase", t.workday)
            Hairline()
            trackRow("周末", "sun.max", t.weekend)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .card(padding: 18)
    }

    private func trackRow(_ title: String, _ icon: String, _ track: StyleTrack) -> some View {
        let words = StyleTrack.top(track.styles, 2) + StyleTrack.top(track.colors, 2)
            + StyleTrack.top(track.materials, 1) + StyleTrack.top(track.fits, 1)
        return VStack(alignment: .leading, spacing: 8) {
            Label(title, systemImage: icon)
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(Palette.green)
            if words.isEmpty {
                Text("还在了解中").font(.system(size: 14)).foregroundStyle(Palette.secondary)
            } else {
                FlowChips(options: words, selected: nil) { _ in }
                    .allowsHitTesting(false)
            }
        }
        .accessibilityElement(children: .combine)
    }

    private var canAnalyze: Bool {
        store.state.personalization
            && ((store.state.portraitConsent == true && !store.state.profile.bodyPhotos.isEmpty)
                || (store.canReadLikes && !store.likePhotos.isEmpty))
    }

    private var analyzing: some View {
        HStack(spacing: 10) {
            ProgressView()
            Text("正在读你的穿法")
                .font(.system(size: 15))
                .foregroundStyle(Palette.secondary)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 12)
    }

    private func summaryCard(_ dna: StyleDNA) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            ForEach(dna.summary, id: \.self) { line in
                Text(line)
                    .font(.serif(18))
                    .foregroundStyle(Palette.canvas)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if !dna.palette.isEmpty {
                Text(dna.palette.joined(separator: " · "))
                    .font(.system(size: 13))
                    .foregroundStyle(Palette.canvas.opacity(0.75))
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(20)
        .background(Palette.green, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
    }

    @ViewBuilder
    private func section(_ title: String, _ lines: [String]) -> some View {
        if !lines.isEmpty {
            VStack(alignment: .leading, spacing: 10) {
                Text(title)
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(Palette.secondary)
                VStack(alignment: .leading, spacing: 0) {
                    ForEach(Array(lines.enumerated()), id: \.element) { index, line in
                        if index > 0 { Hairline() }
                        Text(line)
                            .font(.system(size: 15))
                            .foregroundStyle(Palette.ink)
                            .fixedSize(horizontal: false, vertical: true)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.horizontal, 16)
                            .padding(.vertical, 13)
                            .contentShape(Rectangle())
                            .contextMenu {
                                Button("这条不对，删掉", systemImage: "trash", role: .destructive) {
                                    withAnimation(.smooth) { store.removeDNALine(line) }
                                }
                            }
                    }
                }
                .background(Palette.surface, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(Palette.hairline))
            }
        }
    }

    /// Only an explicit user action creates a hard boundary; inferred photos never populate this list.
    private var boundaryCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("明确不接受的穿法")
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(Palette.secondary)
            HStack(spacing: 10) {
                TextField("例如：不穿裙子 / 不穿高跟鞋", text: $boundaryDraft)
                    .font(.system(size: 14))
                    .textInputAutocapitalization(.never)
                    .padding(.horizontal, 12)
                    .frame(height: 44)
                    .background(Palette.canvas, in: RoundedRectangle(cornerRadius: 10))
                Button("添加") {
                    let value = boundaryDraft.trimmingCharacters(in: .whitespacesAndNewlines)
                    guard !value.isEmpty else { return }
                    store.setStyleHardBoundary(value, enabled: true)
                    boundaryDraft = ""
                }
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(Palette.green)
                .disabled(boundaryDraft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
            Text("只有你亲自添加的内容才会作为推荐硬约束。喜欢的风格和日常习惯只影响排序。")
                .font(.system(size: 12))
                .foregroundStyle(Palette.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .card(padding: 14)
    }

    private var likesGrid: some View {
        let photos = store.likePhotos
        return VStack(alignment: .leading, spacing: 10) {
            Text("喜欢的穿搭")
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(Palette.secondary)
            LazyVGrid(columns: cols, spacing: 10) {
                ForEach(photos, id: \.self) { ref in
                    RefImage(ref: ref)
                        .aspectRatio(3 / 4, contentMode: .fit)
                        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                        .overlay(alignment: .topTrailing) {
                            Button {
                                withAnimation(.smooth) { store.removeLikePhoto(ref) }
                            } label: {
                                Image(systemName: "xmark")
                                    .font(.system(size: 10, weight: .bold))
                                    .foregroundStyle(Palette.ink)
                                    .frame(width: 22, height: 22)
                                    .background(Palette.canvas.opacity(0.9), in: Circle())
                            }
                            .padding(4)
                            .accessibilityLabel("删除这张")
                        }
                }
                if photos.count < 8 {
                    Button {
                        if store.canReadLikes { showPicker = true } else { askConsent = true }
                    } label: {
                        ZStack {
                            RoundedRectangle(cornerRadius: 10, style: .continuous)
                                .strokeBorder(Palette.hairline, style: StrokeStyle(lineWidth: 1, dash: [5]))
                            if adding {
                                ProgressView()
                            } else {
                                Image(systemName: "plus")
                                    .font(.system(size: 20, weight: .light))
                                    .foregroundStyle(Palette.green)
                            }
                        }
                        .aspectRatio(3 / 4, contentMode: .fit)
                    }
                    .buttonStyle(PressableStyle())
                    .disabled(adding)
                    .accessibilityLabel("添加喜欢的穿搭")
                }
            }
        }
    }
}
