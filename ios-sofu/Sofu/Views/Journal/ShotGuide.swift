import SwiftUI

/// 取景时的小图例：上衣、裤装、鞋各一张线条示意图，标一句怎么拍。
/// 点一下可以收起，再点展开；只在拍单品时出现。
struct ShotGuide: View {
    @State private var expanded = true

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Button {
                withAnimation(.snappy) { expanded.toggle() }
            } label: {
                HStack(spacing: 6) {
                    Text("这样拍")
                        .font(.system(size: 12, weight: .semibold))
                    Image(systemName: "chevron.down")
                        .font(.system(size: 9, weight: .semibold))
                        .rotationEffect(.degrees(expanded ? 0 : -90))
                }
                .foregroundStyle(Palette.canvas.opacity(0.85))
                .padding(.horizontal, 12)
                .frame(height: 28)
                .background(Palette.canvas.opacity(0.12), in: Capsule())
            }
            .buttonStyle(PressableStyle())
            .accessibilityLabel(expanded ? "收起拍摄图例" : "展开拍摄图例")

            if expanded {
                HStack(alignment: .top, spacing: 14) {
                    example(ShotExample.shirt)
                    example(ShotExample.pants)
                    example(ShotExample.shoe)
                }
                .transition(.opacity.combined(with: .move(edge: .bottom)))
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func example(_ e: ShotExample) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Canvas { ctx, size in
                var p = Path()
                for seg in e.stroke {
                    let pts = stride(from: 0, to: seg.count - 1, by: 2).map {
                        CGPoint(x: seg[$0] * size.width, y: seg[$0 + 1] * size.height)
                    }
                    if pts.count == 2 {
                        p.move(to: pts[0]); p.addLine(to: pts[1])
                    } else {
                        p.addLines(pts)
                        p.closeSubpath()
                    }
                }
                ctx.stroke(p, with: .color(Palette.canvas.opacity(0.9)),
                           style: StrokeStyle(lineWidth: 1.6, lineCap: .round, lineJoin: .round))
            }
            .frame(width: e.width, height: e.height)
            Text(e.caption)
                .font(.system(size: 11))
                .foregroundStyle(Palette.canvas.opacity(0.6))
                .fixedSize(horizontal: false, vertical: true)
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(e.name)图例：\(e.caption)")
    }
}

private struct ShotExample {
    var name: String
    var caption: String
    /// 归一化坐标 (0–1)，两点是直线，多点是折线并闭合。
    var stroke: [[Double]]
    var width: Double
    var height: Double

    /// 上衣：正面平铺或挂拍，两袖对称。
    static let shirt = ShotExample(
        name: "上衣", caption: "平铺或挂拍，正面朝上",
        stroke: [
            [0.20, 0.10, 0.14, 0.16],            // 左肩
            [0.14, 0.16, 0.02, 0.34, 0.10, 0.40, 0.15, 0.36],  // 左袖
            [0.15, 0.36, 0.15, 0.92],
            [0.15, 0.92, 0.85, 0.92],            // 下摆
            [0.85, 0.92, 0.85, 0.36],            // 右身
            [0.85, 0.36, 0.90, 0.40, 0.98, 0.34, 0.86, 0.16],  // 右袖
            [0.86, 0.16, 0.80, 0.10],            // 右肩
            [0.20, 0.10, 0.36, 0.10, 0.50, 0.24, 0.64, 0.10, 0.80, 0.10],  // 领口
        ], width: 58, height: 56)

    /// 裤装：平铺拍全长，裤线对齐。
    static let pants = ShotExample(
        name: "裤装", caption: "平铺拍全长，对齐裤线",
        stroke: [
            [0.22, 0.06, 0.78, 0.06, 0.92, 0.94, 0.62, 0.94, 0.54, 0.40, 0.46, 0.40, 0.38, 0.94, 0.08, 0.94],
            [0.22, 0.06, 0.22, 0.16],
            [0.78, 0.06, 0.78, 0.16],
            [0.22, 0.16, 0.78, 0.16],            // 腰头
        ], width: 40, height: 56)

    /// 鞋：外侧 45°，略俯视 15–30°。
    static let shoe = ShotExample(
        name: "鞋", caption: "外侧 45°，俯视 15–30°",
        stroke: [
            [0.10, 0.78, 0.12, 0.34, 0.22, 0.28, 0.40, 0.38, 0.62, 0.44, 0.88, 0.58, 0.92, 0.72],
            [0.92, 0.72, 0.10, 0.78],
            [0.08, 0.84, 0.94, 0.84],            // 鞋底
            [0.40, 0.38, 0.44, 0.52],            // 鞋口
        ], width: 64, height: 44)
}
