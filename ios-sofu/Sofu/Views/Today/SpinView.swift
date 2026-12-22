import SwiftUI

/// 360°: the front is today's try-on; other angles are drawn on tap and kept.
struct SpinView: View {
    @Environment(SofuStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    let key: String
    @State private var angle: Double = 0
    @State private var dragStart: Double?
    @State private var details: [(String, UIImage)] = []

    private var index: Int { Int(angle.rounded()) % Imagery.angles.count }
    private var deg: Int { Imagery.angles[index] }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Button { dismiss() } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(Palette.ink)
                    .frame(width: 40, height: 40)
            }
            .accessibilityLabel("关闭")
            .padding(.leading, Layout.margin - 10)

            Text("\(Imagery.angleName(deg)) 全身效果图")
                .font(.serif(22))
                .foregroundStyle(Palette.ink)
                .contentTransition(.opacity)
                .padding(.horizontal, Layout.margin)
                .padding(.top, 4)

            image
                .padding(.top, 14)
                .padding(.horizontal, Layout.margin)
                .layoutPriority(1)

            scale
                .padding(.top, 14)
                .padding(.horizontal, Layout.margin)

            if !details.isEmpty {
                HStack(spacing: 0) {
                    ForEach(details.indices, id: \.self) { i in
                        VStack(spacing: 6) {
                            Image(uiImage: details[i].1)
                                .resizable()
                                .scaledToFill()
                                .frame(width: 54, height: 54)
                                .clipShape(Circle())
                                .overlay(Circle().strokeBorder(Palette.hairline))
                            Text(details[i].0)
                                .font(.system(size: 12))
                                .foregroundStyle(Palette.secondary)
                        }
                        .frame(maxWidth: .infinity)
                    }
                }
                .padding(.top, 14)
                .padding(.horizontal, Layout.margin)
            }

            Text("左右拖动看一圈")
                .font(.system(size: 13))
                .foregroundStyle(Palette.secondary)
                .frame(maxWidth: .infinity)
                .padding(.top, 12)
            Text("效果示意 · AI 生成")
                .font(.system(size: 11))
                .foregroundStyle(Palette.secondary)
                .frame(maxWidth: .infinity)
                .padding(.top, 4)
                .padding(.bottom, 8)
        }
        .readableColumn()
        .background(Palette.canvas)
        .sensoryFeedback(.selection, trigger: index)
        .onAppear {
            if let front = store.spinImage(key, angleIndex: 0) { details = Imagery.details(front) }
        }
    }

    @ViewBuilder
    private var image: some View {
        let busy = store.generatingTryOns.contains("\(key)#\(index)")
        let failed = store.tryOnFailed.contains("\(key)#\(index)")
        ZStack {
            Palette.surface
            if let img = store.spinImage(key, angleIndex: index) {
                Image(uiImage: img).resizable().scaledToFill().transition(.opacity)
            } else {
                if let front = store.spinImage(key, angleIndex: 0) {
                    Image(uiImage: front).resizable().scaledToFill().blur(radius: 18).opacity(0.5)
                }
                if busy {
                    VStack(spacing: 10) {
                        ProgressView().tint(Palette.green)
                        Text("正在生成这个角度").font(.system(size: 14)).foregroundStyle(Palette.ink)
                    }
                    .padding(16)
                    .background(Palette.canvas.opacity(0.92), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                } else {
                    Button {
                        let i = index
                        Task { await store.generateSpin(key, angleIndex: i) }
                    } label: {
                        Text(failed ? "没生成出来，再试一次" : "生成\(Imagery.angleName(deg))")
                            .padding(.horizontal, 22)
                    }
                    .buttonStyle(OutlineButtonStyle())
                    .fixedSize()
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .clipShape(RoundedRectangle(cornerRadius: Layout.radius, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: Layout.radius, style: .continuous).strokeBorder(Palette.hairline))
        .contentShape(Rectangle())
        .gesture(
            DragGesture(minimumDistance: 8)
                .onChanged { v in
                    let start = dragStart ?? angle
                    if dragStart == nil { dragStart = angle }
                    var a = start - v.translation.width / 60
                    let n = Double(Imagery.angles.count)
                    a = (a.truncatingRemainder(dividingBy: n) + n).truncatingRemainder(dividingBy: n)
                    withAnimation(.smooth(duration: 0.2)) { angle = a.rounded() }
                }
                .onEnded { _ in dragStart = nil }
        )
        .animation(.smooth, value: index)
    }

    private var scale: some View {
        VStack(spacing: 6) {
            HStack {
                ForEach(Array(["正面", "侧面", "背面", "侧面"].enumerated()), id: \.offset) { _, s in
                    Text(s).font(.system(size: 12)).foregroundStyle(Palette.secondary).frame(maxWidth: .infinity)
                }
            }
            Slider(value: Binding(get: { angle }, set: { angle = $0.rounded() }),
                   in: 0...Double(Imagery.angles.count - 1), step: 1)
                .tint(Palette.green)
                .accessibilityValue(Imagery.angleName(deg))
            GeometryReader { geo in
                let x = 14 + (geo.size.width - 28) * CGFloat(index) / CGFloat(Imagery.angles.count - 1)
                Text("\(deg)°")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(Palette.canvas)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 4)
                    .background(Palette.green, in: Capsule())
                    .position(x: x, y: 11)
            }
            .frame(height: 22)
        }
    }
}
