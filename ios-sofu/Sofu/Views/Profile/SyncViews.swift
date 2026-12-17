import SwiftUI

/// 第一次在这台手机登录、账号里已有衣橱时：照片一张张找回来。
struct RestoringOverlay: View {
    let done: Int
    let total: Int

    var body: some View {
        ZStack {
            Palette.canvas.ignoresSafeArea()
            VStack(spacing: 18) {
                Image(systemName: "hanger")
                    .font(.system(size: 34, weight: .light))
                    .foregroundStyle(Palette.green)
                    .symbolEffect(.pulse, options: .repeating)
                Text("正在找回你的衣橱")
                    .font(.serif(26))
                    .foregroundStyle(Palette.ink)
                if total > 0 {
                    VStack(spacing: 8) {
                        ProgressView(value: Double(done), total: Double(max(total, 1)))
                            .tint(Palette.green)
                            .frame(width: 200)
                        Text("照片 \(done) / \(total)")
                            .font(.system(size: 14))
                            .foregroundStyle(Palette.secondary)
                            .monospacedDigit()
                            .contentTransition(.numericText())
                    }
                } else {
                    ProgressView().tint(Palette.green)
                }
                Text("请保持联网，马上就好。")
                    .font(.system(size: 14))
                    .foregroundStyle(Palette.secondary)
            }
            .padding(Layout.margin)
            .animation(.easeOut(duration: 0.2), value: done)
        }
    }
}

/// 账号里和这台手机上各有一份衣橱：选一份留下。
struct SyncChoiceSheet: View {
    @Environment(CloudSync.self) private var sync
    let local: CloudSync.Side
    let cloud: CloudSync.Side

    @State private var confirm: Bool?
    @State private var working = false

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            SheetHeader(title: "这个账号里已经有衣橱")
            Text(sync.choiceWarning ?? "账号里和这台手机上各有一份衣橱。选一份留下，另一份会被它替换。")
                .font(.system(size: 15))
                .foregroundStyle(Palette.secondary)
                .fixedSize(horizontal: false, vertical: true)

            option(title: "用账号里的", icon: "person.crop.circle", side: cloud,
                   note: cloud.updated.map { "\($0.formatted(.dateTime.month().day().hour().minute())) 备份" }) {
                confirm = true
            }
            if sync.choiceWarning != nil {
                Button("暂不同步，保留本机资料") { sync.deferChoice() }
            } else {
                option(title: "用这台手机的", icon: "iphone", side: local, note: "会上传到账号") {
                    confirm = false
                }
            }
            if working {
                HStack { Spacer(); ProgressView().tint(Palette.green); Spacer() }
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, Layout.margin)
        .background(Palette.canvas)
        .interactiveDismissDisabled()
        .disabled(working)
        .alert(confirm == true ? "用账号里的衣橱？" : "用这台手机的衣橱？",
               isPresented: Binding(get: { confirm != nil }, set: { if !$0 { confirm = nil } })) {
            Button("替换") {
                let useCloud = confirm == true
                Task {
                    working = true
                    await sync.choose(useCloud: useCloud)
                    working = false
                }
            }
            Button("取消", role: .cancel) {}
        } message: {
            Text(confirm == true
                 ? "这台手机上的衣橱、记录和偏好会换成账号里的那份。"
                 : "账号里的那份会换成这台手机上的衣橱、记录和偏好。")
        }
    }

    private func option(title: String, icon: String, side: CloudSync.Side, note: String?, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 14) {
                Image(systemName: icon)
                    .font(.system(size: 22, weight: .light))
                    .foregroundStyle(Palette.green)
                    .frame(width: 32)
                VStack(alignment: .leading, spacing: 4) {
                    Text(title)
                        .font(.system(size: 17, weight: .semibold))
                        .foregroundStyle(Palette.ink)
                    Text("\(side.items) 件衣服 · \(side.logs) 条记录")
                        .font(.system(size: 14))
                        .foregroundStyle(Palette.ink)
                        .monospacedDigit()
                    if let note {
                        Text(note)
                            .font(.system(size: 13))
                            .foregroundStyle(Palette.secondary)
                    }
                }
                Spacer()
                Image(systemName: "chevron.right")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(Palette.secondary)
            }
            .card(padding: 18)
            .contentShape(Rectangle())
        }
        .buttonStyle(PressableStyle())
    }
}

/// 账号页上的备份状态。
struct SyncStatusLine: View {
    @Environment(CloudSync.self) private var sync

    var body: some View {
        HStack(spacing: 8) {
            switch sync.phase {
            case .syncing, .restoring:
                ProgressView().controlSize(.small)
                Text("正在备份…")
            default:
                if let err = sync.lastError {
                    Image(systemName: "exclamationmark.circle").foregroundStyle(Color(hex: 0xA2412F))
                    Text(err)
                } else if let at = sync.lastSynced {
                    Image(systemName: "checkmark.icloud").foregroundStyle(Palette.green)
                    TimelineView(.periodic(from: .now, by: 30)) { ctx in
                        Text("已备份 · \(at.formatted(.relative(presentation: .named, unitsStyle: .abbreviated)))")
                            .id(ctx.date)
                    }
                } else {
                    Image(systemName: "icloud").foregroundStyle(Palette.secondary)
                    Text("等待备份")
                }
            }
        }
        .font(.system(size: 14))
        .foregroundStyle(Palette.secondary)
    }
}
