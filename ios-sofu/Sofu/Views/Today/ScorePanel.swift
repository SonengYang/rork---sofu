import SwiftUI

/// 9.0 六维评分：总分、雷达图、六维各自分数，展开后列出每一条加分和扣分。
struct ScorePanel: View {
    let score: SixResult
    var anchorStyle: String? = nil
    var startExpanded = false
    @State private var appeared = false
    @State private var expanded: Bool?

    private var isOpen: Bool { expanded ?? startExpanded }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            header
            if let fail = score.fail {
                Text("直接不及格：" + fail)
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(Color(hex: 0x9A3B2E))
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.horizontal, 16)
                    .padding(.bottom, 12)
            }
            SixRadar(dims: score.dims, progress: appeared ? 1 : 0)
                .frame(height: 210)
                .padding(.horizontal, 16)
                .padding(.bottom, 8)
                .accessibilityHidden(true)
            Hairline()
            Button {
                withAnimation(.snappy) { expanded = !isOpen }
            } label: {
                HStack(spacing: 6) {
                    Text(isOpen ? "收起" : "每一条加分和扣分")
                        .font(.system(size: 13, weight: .medium))
                    Image(systemName: "chevron.down")
                        .font(.system(size: 10, weight: .semibold))
                        .rotationEffect(.degrees(isOpen ? 180 : 0))
                }
                .foregroundStyle(Palette.secondary)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 16)
                .frame(height: 40)
                .contentShape(Rectangle())
            }
            .buttonStyle(PressableStyle())
            .accessibilityLabel(isOpen ? "收起评分明细" : "展开评分明细")
            if isOpen {
                VStack(alignment: .leading, spacing: 16) {
                    ForEach(score.dims, id: \.dim) { d in row(d) }
                }
                .padding(16)
                .transition(.opacity.combined(with: .move(edge: .top)))
            }
        }
        .card(padding: 0)
        .onAppear {
            withAnimation(.smooth(duration: 0.7).delay(0.1)) { appeared = true }
        }
    }

    private var header: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text("搭配评分")
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(Palette.ink)
            if let style = anchorStyle, !style.isEmpty {
                Text(style)
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(Palette.green)
                    .padding(.horizontal, 7)
                    .padding(.vertical, 2)
                    .background(Palette.greenTint, in: Capsule())
            }
            Spacer(minLength: 8)
            Text("\(score.points)")
                .font(.system(size: 26, weight: .bold).monospacedDigit())
                .foregroundStyle(score.passed ? (score.points > 75 ? Palette.green : Palette.ink) : Color(hex: 0x9A3B2E))
            Text("/ 100")
                .font(.system(size: 12))
                .foregroundStyle(Palette.secondary)
        }
        .padding(.horizontal, 16)
        .frame(minHeight: 56)
        .accessibilityElement(children: .combine)
        .accessibilityLabel("搭配评分 \(score.points) 分")
    }

    private func row(_ d: SixDimScore) -> some View {
        let value = min(max(d.score / 100, 0), 1)
        return VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 10) {
                Text(d.dim.label)
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(Palette.ink)
                Text("\(Int((d.dim.weight * 100).rounded()))%")
                    .font(.system(size: 11))
                    .foregroundStyle(Palette.secondary)
                Spacer(minLength: 8)
                GeometryReader { geo in
                    ZStack(alignment: .leading) {
                        Capsule().fill(Palette.hairline)
                        Capsule()
                            .fill(d.score >= 60 ? Palette.green : Color(hex: 0x9A3B2E))
                            .frame(width: appeared ? geo.size.width * value : 0)
                    }
                }
                .frame(width: 64, height: 5)
                Text("\(Int(d.score.rounded()))")
                    .font(.system(size: 14, weight: .semibold).monospacedDigit())
                    .foregroundStyle(Palette.ink)
                    .frame(width: 30, alignment: .trailing)
            }
            if d.lines.isEmpty {
                Text(d.note ?? "没有触发加分或扣分项，按 60 分计")
                    .font(.system(size: 12))
                    .foregroundStyle(Palette.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            } else {
                ForEach(Array(d.lines.enumerated()), id: \.offset) { _, line in
                    HStack(alignment: .firstTextBaseline, spacing: 6) {
                        Text(line.delta > 0 ? "+\(line.delta)" : "\(line.delta)")
                            .font(.system(size: 12, weight: .semibold).monospacedDigit())
                            .foregroundStyle(line.delta > 0 ? Palette.green : Color(hex: 0x9A3B2E))
                            .frame(width: 30, alignment: .leading)
                        Text(line.text)
                            .font(.system(size: 13))
                            .foregroundStyle(Palette.ink.opacity(0.85))
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                if let note = d.note {
                    Text(note)
                        .font(.system(size: 12))
                        .foregroundStyle(Palette.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel(score.line(d.dim))
    }
}

/// 六轴雷达，60 分处画一圈及格线。
private struct SixRadar: View {
    let dims: [SixDimScore]
    var progress: Double

    var body: some View {
        GeometryReader { geo in
            let size = geo.size
            let center = CGPoint(x: size.width / 2, y: size.height / 2)
            let radius = min(size.width, size.height) / 2 - 26
            let n = max(dims.count, 3)

            ZStack {
                Canvas { ctx, _ in
                    func point(_ i: Int, _ r: Double) -> CGPoint {
                        let angle = -Double.pi / 2 + Double(i) * 2 * Double.pi / Double(n)
                        return CGPoint(x: center.x + CGFloat(cos(angle) * r), y: center.y + CGFloat(sin(angle) * r))
                    }
                    for ring in [0.6, 1.0] {
                        var p = Path()
                        for i in 0..<n {
                            let pt = point(i, Double(radius) * ring)
                            i == 0 ? p.move(to: pt) : p.addLine(to: pt)
                        }
                        p.closeSubpath()
                        ctx.stroke(p, with: .color(Palette.hairline),
                                   style: StrokeStyle(lineWidth: 1, dash: ring < 1 ? [3, 3] : []))
                    }
                    for i in 0..<n {
                        var p = Path()
                        p.move(to: center)
                        p.addLine(to: point(i, Double(radius)))
                        ctx.stroke(p, with: .color(Palette.hairline), lineWidth: 1)
                    }
                    var shape = Path()
                    for (i, d) in dims.enumerated() {
                        let v = max(0.08, min(d.score / 100, 1))
                        let pt = point(i, Double(radius) * v * progress)
                        i == 0 ? shape.move(to: pt) : shape.addLine(to: pt)
                    }
                    shape.closeSubpath()
                    ctx.fill(shape, with: .color(Palette.green.opacity(0.14)))
                    ctx.stroke(shape, with: .color(Palette.green), style: StrokeStyle(lineWidth: 1.5, lineJoin: .round))
                }
                ForEach(Array(dims.enumerated()), id: \.offset) { i, d in
                    let angle = -Double.pi / 2 + Double(i) * 2 * Double.pi / Double(n)
                    let r = Double(radius) + 16
                    Text("\(d.dim.short) \(Int(d.score.rounded()))")
                        .font(.system(size: 11, weight: .medium).monospacedDigit())
                        .foregroundStyle(Palette.ink)
                        .fixedSize()
                        .position(x: center.x + CGFloat(cos(angle) * r), y: center.y + CGFloat(sin(angle) * r))
                }
            }
        }
    }
}
