import SwiftUI

/// "换个感觉": three directions made from the user's own clothes, plus hairstyles to try.
/// No style names on screen — each direction is one plain line.
struct DirectionView: View {
    @Environment(SofuStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State private var chosen: String?
    @State private var hair: String?

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    Text("挑一个想试的方向")
                        .font(.serif(26))
                        .foregroundStyle(Palette.ink)
                        .padding(.top, 8)

                    if store.state.personalization, let set = store.v8.directionSet, !set.directions.isEmpty {
                        ForEach(set.directions) { d in
                            if let pieces = store.directionPieces(d.itemIds) {
                                directionCard(d, items: pieces)
                            }
                        }
                        if set.directions.contains(where: { store.directionPieces($0.itemIds) == nil }) {
                            Text("部分单品已不可用，可以重新生成。")
                        }
                        if !set.hairs.isEmpty {
                            SectionTitle(text: "发型可以这样换")
                                .padding(.top, 8)
                            ForEach(set.hairs) { h in hairCard(h) }
                        }
                    }
                    if store.buildingDirections {
                        HStack(spacing: 12) {
                            ProgressView().tint(Palette.green)
                            Text("正在用你的衣橱搭三个方向")
                                .font(.system(size: 15, weight: .medium))
                                .foregroundStyle(Palette.ink)
                        }
                        .frame(maxWidth: .infinity, minHeight: 160)
                    } else if !store.state.personalization {
                        Text("已关闭按习惯学习，暂停生成搭配方向。")
                    } else if store.needsNewDirections {
                        VStack {
                            if store.state.curatorConsent == true {
                                if store.tryOnFailed.contains("directions#") { Text("这次没挑出来，请再试一次。") }
                                Button(store.tryOnReady ? "生成搭配方向、上身图和发型图" : "生成搭配方向") {
                                    Task { await store.buildDirections() }
                                }
                                .buttonStyle(OutlineButtonStyle())
                            } else {
                                Text("开启造型师授权后，可以生成搭配方向。")
                            }
                        }
                        .card(padding: 16)
                    }
                }
                .padding(.horizontal, Layout.margin)
                .readableColumn()
                .padding(.bottom, 110)
            }
            .background(Palette.canvas)
            .safeAreaInset(edge: .bottom) {
                if store.state.personalization, let set = store.v8.directionSet, let d = set.directions.first(where: { $0.id == chosen }), store.directionPieces(d.itemIds) != nil {
                    Button("就往这个方向") {
                        if store.chooseDirection(d, hair: set.hairs.first { $0.id == hair }) { dismiss() }
                    }
                    .buttonStyle(PrimaryButtonStyle())
                    .padding(.horizontal, Layout.margin)
                    .padding(.vertical, 12)
                    .background(Palette.canvas)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
                }
            }
            .animation(.smooth, value: chosen)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("关闭", systemImage: "xmark") { dismiss() }
                }
            }
            .sensoryFeedback(.selection, trigger: chosen)
            .sensoryFeedback(.selection, trigger: hair)
        }
    }

    private func directionCard(_ d: StyleDirection, items: [Item]) -> some View {
        let on = chosen == d.id
        let key = store.directionKey(d)
        let image = store.availableTryOn(key)
        let canDraw = store.tryOnReady && store.state.curatorConsent == true
            && image == nil && !store.generatingTryOns.contains(key)
        return VStack(alignment: .leading, spacing: 12) {
            Button {
                chosen = on ? nil : d.id
            } label: {
                VStack(alignment: .leading, spacing: 12) {
                    Group {
                        if let ref = image {
                            RefImage(ref: ref)
                                .frame(maxWidth: .infinity)
                                .aspectRatio(3 / 4, contentMode: .fit)
                                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                                .overlay(alignment: .bottomLeading) { AIBadge().padding(8) }
                        } else if store.generatingTryOns.contains(key) {
                            Palette.canvas
                                .aspectRatio(3 / 4, contentMode: .fit)
                                .overlay { ProgressView().tint(Palette.green) }
                                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                        } else {
                            FlatLay(items: items)
                        }
                    }
                    Text(d.line)
                        .font(.serif(19))
                        .foregroundStyle(Palette.ink)
                        .multilineTextAlignment(.leading)
                        .fixedSize(horizontal: false, vertical: true)
                    Text(d.technique)
                        .font(.system(size: 14))
                        .foregroundStyle(Palette.secondary)
                        .multilineTextAlignment(.leading)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .buttonStyle(PressableStyle())
            .accessibilityAddTraits(on ? .isSelected : [])

            if canDraw {
                Button(store.tryOnFailed.contains(key) || store.state.tryOns[key] != nil ? "重新生成这套上身图" : "生成这套上身图") {
                    Task { await store.generateDirectionTryOn(d) }
                }
                    .buttonStyle(OutlineButtonStyle())
            }
        }
        .padding(14)
        .background(Palette.surface, in: RoundedRectangle(cornerRadius: Layout.radius, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: Layout.radius, style: .continuous)
            .strokeBorder(on ? Palette.green : Palette.hairline, lineWidth: on ? 2 : 1))
        .overlay(alignment: .topTrailing) {
            if on {
                Image(systemName: "checkmark.circle.fill")
                    .font(.system(size: 24))
                    .foregroundStyle(Palette.green, Palette.canvas)
                    .padding(20)
                    .transition(.scale.combined(with: .opacity))
            }
        }
    }

    private func hairCard(_ h: HairIdea) -> some View {
        let on = hair == h.id
        let key = store.hairIdeaKey(h)
        let image = store.availableHairIdea(key)
        return VStack(alignment: .leading, spacing: 10) {
            Button {
                hair = on ? nil : h.id
            } label: {
                HStack(alignment: .top, spacing: 14) {
                    Group {
                        if let ref = image {
                            RefImage(ref: ref)
                        } else if store.generatingTryOns.contains(key) {
                            Palette.canvas.overlay { ProgressView().controlSize(.small).tint(Palette.green) }
                        } else {
                            Palette.canvas.overlay {
                                Image(systemName: "comb")
                                    .font(.system(size: 22))
                                    .foregroundStyle(Palette.secondary)
                            }
                        }
                    }
                    .frame(width: 92, height: 116)
                    .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))

                    VStack(alignment: .leading, spacing: 6) {
                        Text(h.name)
                            .font(.system(size: 16, weight: .semibold))
                            .foregroundStyle(Palette.ink)
                        Text(h.why)
                            .font(.system(size: 14))
                            .foregroundStyle(Palette.ink)
                            .fixedSize(horizontal: false, vertical: true)
                        Text("跟理发师说：\(h.barber)")
                            .font(.system(size: 13))
                            .foregroundStyle(Palette.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                        if image != nil { AIBadge() }
                    }
                    .multilineTextAlignment(.leading)
                    Spacer(minLength: 0)
                }
                .padding(12)
                .background(Palette.surface, in: RoundedRectangle(cornerRadius: Layout.radius, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: Layout.radius, style: .continuous)
                    .strokeBorder(on ? Palette.green : Palette.hairline, lineWidth: on ? 2 : 1))
            }
            .buttonStyle(PressableStyle())
            .accessibilityAddTraits(on ? .isSelected : [])
            if image == nil, store.tryOnReady, store.state.curatorConsent == true,
               !store.generatingTryOns.contains(key) {
                Button(store.tryOnFailed.contains(key) || store.state.closeups[key] != nil ? "重新生成这张发型图" : "生成这张发型图") {
                    Task { await store.generateHairIdea(h) }
                }
                .buttonStyle(OutlineButtonStyle())
            }
        }
    }
}
