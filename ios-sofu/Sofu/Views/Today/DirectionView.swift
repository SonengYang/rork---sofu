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

                    if let set = store.v8.directionSet {
                        ForEach(set.directions) { d in directionCard(d) }
                        if !set.hairs.isEmpty {
                            SectionTitle(text: "发型可以这样换")
                                .padding(.top, 8)
                            ForEach(set.hairs) { h in hairCard(h) }
                        }
                    } else if store.tryOnFailed.contains("directions#") {
                        VStack(alignment: .leading, spacing: 12) {
                            Text("这次没挑出来")
                                .font(.system(size: 16, weight: .medium))
                                .foregroundStyle(Palette.ink)
                            Button("再试一次") { Task { await store.buildDirections() } }
                                .buttonStyle(OutlineButtonStyle())
                        }
                        .card(padding: 16)
                    } else {
                        HStack(spacing: 12) {
                            ProgressView().tint(Palette.green)
                            Text("正在用你的衣橱搭三个方向")
                                .font(.system(size: 15, weight: .medium))
                                .foregroundStyle(Palette.ink)
                        }
                        .frame(maxWidth: .infinity, minHeight: 160)
                        .card(padding: 16)
                    }
                }
                .padding(.horizontal, Layout.margin)
                .readableColumn()
                .padding(.bottom, 110)
            }
            .background(Palette.canvas)
            .safeAreaInset(edge: .bottom) {
                if let set = store.v8.directionSet, let d = set.directions.first(where: { $0.id == chosen }) {
                    Button("就往这个方向") {
                        store.chooseDirection(d, hair: set.hairs.first { $0.id == hair })
                        dismiss()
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
        .task { await store.buildDirections() }
    }

    private func directionCard(_ d: StyleDirection) -> some View {
        let on = chosen == d.id
        let key = store.directionKey(d)
        let items = d.itemIds.compactMap { store.itemsById[$0] }
        let failed = store.tryOnReady && store.tryOnFailed.contains(key)
            && store.state.tryOns[key] == nil && !store.generatingTryOns.contains(key)
        return VStack(alignment: .leading, spacing: 12) {
            Button {
                chosen = on ? nil : d.id
            } label: {
                VStack(alignment: .leading, spacing: 12) {
                    Group {
                        if let ref = store.state.tryOns[key] {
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

            if failed {
                Button("上身图没出来，再试一次") { store.retryDirectionImages() }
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
        return Button {
            hair = on ? nil : h.id
        } label: {
            HStack(alignment: .top, spacing: 14) {
                Group {
                    if let ref = store.state.closeups[key] {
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
                    if store.state.closeups[key] != nil { AIBadge() }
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
    }
}
