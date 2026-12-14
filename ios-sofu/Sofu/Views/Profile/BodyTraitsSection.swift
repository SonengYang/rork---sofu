import SwiftUI

/// 脸型、肤色两张卡（任务七起不再收集主观体型痛点）：引导页和“我的—身形”共用。全部可跳过。
struct BodyTraitsSection: View {
    @Binding var profile: Profile

    static let faces: [(value: String, label: String, icon: String)] = [
        ("圆脸", "圆形脸", "circle"),
        ("方脸", "方形脸", "square"),
        ("长脸", "长形脸", "capsule.portrait"),
        ("瓜子脸", "瓜子脸", "shield"),
        ("菱形脸", "菱形脸", "diamond"),
    ]

    static let skins: [(value: String, label: String, hint: String)] = [
        ("cool", "冷皮", "青筋偏蓝紫"),
        ("warm", "暖皮", "青筋偏绿"),
        ("neutral", "中性皮", "蓝绿都有"),
    ]

    var body: some View {
        VStack(alignment: .leading, spacing: 22) {
            faceCard
            skinCard
        }
    }

    // MARK: 脸型

    private var faceCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            title("脸型", sub: profile.faceShapeManual == nil
                  ? (profile.portraitInfo?.faceShape).map { "画像判断为\($0)，手选会优先" } ?? "选填，用来挑帽子和眼镜"
                  : "已手选，重新分析照片也不会覆盖")
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 5), spacing: 8) {
                ForEach(Self.faces, id: \.value) { f in
                    let on = profile.faceShapeManual == f.value
                    Button {
                        withAnimation(.snappy) { profile.faceShapeManual = on ? nil : f.value }
                    } label: {
                        VStack(spacing: 6) {
                            Image(systemName: f.icon)
                                .font(.system(size: 22, weight: .light))
                                .frame(height: 28)
                            Text(f.label).font(.system(size: 12, weight: on ? .semibold : .regular))
                        }
                        .foregroundStyle(on ? Palette.canvas : Palette.ink)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 12)
                        .background(on ? Palette.green : Palette.surface, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(on ? .clear : Palette.hairline))
                    }
                    .buttonStyle(PressableStyle())
                    .sensoryFeedback(.selection, trigger: on)
                    .accessibilityAddTraits(on ? .isSelected : [])
                }
            }
        }
    }

    // MARK: 肤色

    private var skinCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            title("判断肤色", sub: "看手腕内侧的青筋：偏蓝紫是冷皮，偏绿是暖皮，两种都有是中性皮。用来挑金色还是银色首饰。")
            HStack(spacing: 8) {
                ForEach(Self.skins, id: \.value) { s in
                    let on = profile.skinTone == s.value
                    Button {
                        withAnimation(.snappy) { profile.skinTone = on ? nil : s.value }
                    } label: {
                        VStack(spacing: 3) {
                            Text(s.label).font(.system(size: 15, weight: on ? .semibold : .medium))
                            Text(s.hint).font(.system(size: 11)).opacity(0.75)
                        }
                        .foregroundStyle(on ? Palette.canvas : Palette.ink)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 11)
                        .background(on ? Palette.green : Palette.surface, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(on ? .clear : Palette.hairline))
                    }
                    .buttonStyle(PressableStyle())
                    .sensoryFeedback(.selection, trigger: on)
                }
            }
            if profile.skinTone == nil, let u = profile.portraitInfo?.undertone, u == "warm" || u == "cool" {
                Text("画像判断偏\(u == "warm" ? "暖" : "冷")，没手选时按这个来。")
                    .font(.system(size: 12)).foregroundStyle(Palette.secondary)
            }
        }
    }

    private func title(_ t: String, sub: String) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(t).font(.system(size: 15, weight: .semibold)).foregroundStyle(Palette.ink)
            Text(sub).font(.system(size: 13)).foregroundStyle(Palette.secondary).fixedSize(horizontal: false, vertical: true)
        }
    }
}
