import SwiftUI

enum LegalLinks {
    static let terms = URL(string: Backend.baseURL + "/terms")!
    static let privacy = URL(string: Backend.baseURL + "/privacy")!
}

// MARK: - 登录 / 注册

struct LoginView: View {
    @Environment(AccountStore.self) private var account
    @Environment(\.dismiss) private var dismiss

    @State private var phone = ""
    @State private var code = ""
    @State private var agreed = false
    @State private var codeSent = false
    @State private var resendAt: Date?
    @State private var sending = false
    @State private var verifying = false
    @State private var message: String?
    @State private var agreeNudge = 0
    @State private var welcome = 0
    @FocusState private var focus: Field?

    private enum Field { case phone, code }

    private var digits: String { phone.filter(\.isNumber) }
    private var phoneValid: Bool { digits.count == 11 && digits.hasPrefix("1") }
    private var canLogin: Bool { phoneValid && code.count == 6 && !verifying }

    #if DEBUG && SOFU_PRIVATE_PREVIEW
    @State private var credential = ""
    #endif

    var body: some View {
        #if DEBUG && SOFU_PRIVATE_PREVIEW
        SubPage(title: "私有测试") {
            if let slot = Backend.previewSlot {
                Text("测试账号 " + slot.uppercased() + " · 仅使用测试资料")
                SecureField("独立测试凭证", text: $credential)
                    .textInputAutocapitalization(.never).autocorrectionDisabled()
                    .disabled(verifying)
                agreement.disabled(verifying)
                if let message { Text(message) }
                Button(verifying ? "正在验证…" : "登录") {
                    guard agreed, !verifying else { return }
                    let input = credential
                    credential = ""
                    verifying = true
                    Task {
                        defer { verifying = false }
                        do {
                            try await account.loginToPreview(input)
                            dismiss()
                        } catch { message = (error as? AccountError)?.message ?? AccountError.offline.message }
                    }
                }
                .frame(minHeight: 48)
                .disabled(!agreed || verifying || credential.count != 64)
            } else {
                Text("请使用独立的测试应用标识。")
            }
        }
        #else
        SubPage(title: "登录 / 注册") {
            VStack(alignment: .leading, spacing: 8) {
                Text("用手机号登录")
                    .font(.serif(28))
                    .foregroundStyle(Palette.ink)
                Text("第一次登录会自动注册。不登录也能用索服的全部功能。")
                    .font(.system(size: 15))
                    .foregroundStyle(Palette.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(.top, 8)

            VStack(spacing: 0) {
                HStack(spacing: 12) {
                    Text("+86")
                        .font(.system(size: 17, weight: .medium))
                        .foregroundStyle(Palette.ink)
                    Rectangle().fill(Palette.hairline).frame(width: 1, height: 22)
                    TextField("手机号", text: $phone)
                        .keyboardType(.numberPad)
                        .textContentType(.telephoneNumber)
                        .font(.system(size: 17))
                        .focused($focus, equals: .phone)
                        .onChange(of: phone) { _, new in
                            // 粘贴的号码可能带 +86、空格或横线。
                            var d = new.filter(\.isNumber)
                            if d.count > 11 && d.hasPrefix("86") { d.removeFirst(2) }
                            d = String(d.prefix(11))
                            if d != new { phone = d }
                            message = nil
                        }
                    codeButton
                }
                .padding(.horizontal, 16)
                .frame(height: 56)
                Hairline()
                HStack(spacing: 12) {
                    TextField("6 位验证码", text: $code)
                        .keyboardType(.numberPad)
                        .textContentType(.oneTimeCode)
                        .font(.system(size: 17))
                        .focused($focus, equals: .code)
                        .onChange(of: code) { _, new in
                            let d = String(new.filter(\.isNumber).prefix(6))
                            if d != new { code = d }
                            message = nil
                            if d.count == 6 && phoneValid && agreed { Task { await login() } }
                        }
                }
                .padding(.horizontal, 16)
                .frame(height: 56)
            }
            .card(padding: 0)

            if let message {
                Text(message)
                    .font(.system(size: 14))
                    .foregroundStyle(Color(hex: 0xA2412F))
                    .fixedSize(horizontal: false, vertical: true)
                    .transition(.opacity)
            } else if codeSent {
                Text("验证码已发到 \(masked)，5 分钟内有效。")
                    .font(.system(size: 14))
                    .foregroundStyle(Palette.secondary)
                    .transition(.opacity)
            }

            agreement

            Button {
                Task { await login() }
            } label: {
                if verifying { ProgressView().tint(Palette.canvas) } else { Text("登录") }
            }
            .buttonStyle(PrimaryButtonStyle())
            .disabled(!canLogin)
            .opacity(canLogin ? 1 : 0.45)
            .padding(.top, 4)

            Text("确认关联后，衣橱、记录、偏好和照片会自动备份到你的账号，换手机登录同一个号码就能找回。删除账号时一并删除。")
                .font(.system(size: 13))
                .foregroundStyle(Palette.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .animation(.easeOut(duration: 0.2), value: message)
        .animation(.easeOut(duration: 0.2), value: codeSent)
        .sensoryFeedback(.warning, trigger: agreeNudge)
        .sensoryFeedback(.success, trigger: welcome)
        .onAppear { focus = .phone }
        #endif
    }

    private var masked: String {
        digits.count == 11 ? "\(digits.prefix(3))****\(digits.suffix(4))" : digits
    }

    private var codeButton: some View {
        TimelineView(.periodic(from: .now, by: 1)) { ctx in
            let left = resendAt.map { max(0, Int(ceil($0.timeIntervalSince(ctx.date)))) } ?? 0
            Button {
                Task { await sendCode() }
            } label: {
                Group {
                    if sending {
                        ProgressView().controlSize(.small)
                    } else if left > 0 {
                        Text("\(left) 秒后重发").monospacedDigit()
                    } else {
                        Text(codeSent ? "重新获取" : "获取验证码")
                    }
                }
                .font(.system(size: 15, weight: .medium))
                .foregroundStyle(phoneValid && left == 0 ? Palette.green : Palette.secondary)
                .frame(minWidth: 88, alignment: .trailing)
            }
            .buttonStyle(.plain)
            .disabled(!phoneValid || left > 0 || sending)
        }
    }

    private var agreement: some View {
        HStack(alignment: .top, spacing: 10) {
            Button {
                agreed.toggle()
            } label: {
                Image(systemName: agreed ? "checkmark.circle.fill" : "circle")
                    .font(.system(size: 19))
                    .foregroundStyle(agreed ? Palette.green : Palette.secondary)
                    .contentTransition(.symbolEffect(.replace))
                    .frame(width: 24, height: 24)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(agreed ? "已同意用户协议和隐私政策" : "同意用户协议和隐私政策")
            .phaseAnimator([0, -6, 6, 0], trigger: agreeNudge) { v, x in v.offset(x: x) }

            Text(agreementText)
                .font(.system(size: 14))
                .foregroundStyle(Palette.secondary)
                .tint(Palette.green)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private var agreementText: AttributedString {
        var s = AttributedString("我已阅读并同意")
        var terms = AttributedString("《用户协议》")
        terms.link = LegalLinks.terms
        terms.foregroundColor = Palette.green
        var privacy = AttributedString("《隐私政策》")
        privacy.link = LegalLinks.privacy
        privacy.foregroundColor = Palette.green
        s += terms
        s += AttributedString("和")
        s += privacy
        return s
    }

    private func sendCode() async {
        guard phoneValid else { return }
        guard agreed else {
            message = "请先勾选同意《用户协议》和《隐私政策》。"
            agreeNudge += 1
            return
        }
        sending = true
        defer { sending = false }
        do {
            let wait = try await account.requestCode(phone: digits)
            codeSent = true
            resendAt = .now.addingTimeInterval(Double(wait))
            message = nil
            focus = .code
        } catch let e as AccountError {
            message = e.message
            if let r = e.retryAfter, e.code == "resend_wait" { resendAt = .now.addingTimeInterval(Double(r)) }
        } catch {
            message = AccountError.offline.message
        }
    }

    private func login() async {
        guard canLogin else { return }
        guard agreed else {
            message = "请先勾选同意《用户协议》和《隐私政策》。"
            agreeNudge += 1
            return
        }
        verifying = true
        defer { verifying = false }
        do {
            try await account.verify(phone: digits, code: code)
            welcome += 1
            dismiss()
        } catch let e as AccountError {
            message = e.message
            if e.code == "code_expired" || e.code == "code_locked" { code = "" }
        } catch {
            message = AccountError.offline.message
        }
    }
}

// MARK: - 账号

struct AccountView: View {
    @Environment(AccountStore.self) private var account
    @Environment(CloudSync.self) private var sync
    @Environment(\.dismiss) private var dismiss

    @State private var confirmSignOut = false
    @State private var confirmDelete = false
    @State private var working = false
    @State private var failure: String?

    var body: some View {
        SubPage(title: "账号") {
            VStack(alignment: .leading, spacing: 6) {
                Text(account.user?.phone ?? "")
                    .font(.serif(28))
                    .foregroundStyle(Palette.ink)
                    .monospacedDigit()
                if let created = account.user?.createdAt, created > 0 {
                    Text("注册于 \(Date(timeIntervalSince1970: created / 1000).formatted(.dateTime.year().month().day()))")
                        .font(.system(size: 14))
                        .foregroundStyle(Palette.secondary)
                }
                if let uid = sync.awaitingOwner, uid == account.user?.id {
                    Button("确认本机资料属于此账号并开启备份") {
                        Task { await sync.confirmOwner(uid) }
                    }
                    .disabled(working)
                }
                SyncStatusLine()
                    .padding(.top, 4)
            }
            .padding(.top, 8)

            VStack(alignment: .leading, spacing: 10) {
                Label("只向本机已关联的账号备份衣橱、记录、偏好和照片。", systemImage: "icloud")
                #if DEBUG && SOFU_PRIVATE_PREVIEW
                Label("换设备需使用同一测试版本和身份。会话一小时后失效。", systemImage: "clock")
                #else
                Label("换手机登录同一个号码，就能找回。", systemImage: "arrow.triangle.2.circlepath")
                #endif
                Label("退出登录后停止备份，手机上的内容不变。", systemImage: "iphone")
            }
            .font(.system(size: 15))
            .foregroundStyle(Palette.ink)
            .labelStyle(AccountLabelStyle())
            .card(padding: 18)

            Button("退出登录") { confirmSignOut = true }
                .buttonStyle(OutlineButtonStyle())
                .disabled(working)

            #if DEBUG && SOFU_PRIVATE_PREVIEW
            Text("预置账号由测试管理员撤销。退出登录不会删除云端测试资料。")
                .font(.footnote)
            #else
            Button {
                confirmDelete = true
            } label: {
                HStack(spacing: 8) {
                    if working { ProgressView().controlSize(.small) }
                    Text("删除账号")
                }
                .font(.system(size: 15, weight: .medium))
                .foregroundStyle(Color(hex: 0xA2412F))
                .frame(maxWidth: .infinity)
                .frame(height: 44)
            }
            .buttonStyle(.plain)
            .disabled(working)

            #endif
            HStack(spacing: 16) {
                Link("用户协议", destination: LegalLinks.terms)
                Link("隐私政策", destination: LegalLinks.privacy)
            }
            .font(.system(size: 13))
            .tint(Palette.secondary)
            .frame(maxWidth: .infinity)
        }
        .confirmationDialog("退出登录？", isPresented: $confirmSignOut, titleVisibility: .visible) {
            Button("退出登录") {
                Task {
                    working = true
                    await account.signOut()
                    working = false
                    dismiss()
                }
            }
            Button("取消", role: .cancel) {}
        } message: {
            Text("手机上的衣橱和记录不受影响。")
        }
        .alert("删除账号？", isPresented: $confirmDelete) {
            Button("删除", role: .destructive) { Task { await delete() } }
            Button("取消", role: .cancel) {}
        } message: {
            Text("账号和账号里备份的衣橱、记录、照片会立即从服务器删除，无法恢复。这台手机上的内容不受影响，可以在“隐私与照片”里另外清空。")
        }
        .alert("没有删除成功", isPresented: Binding(get: { failure != nil }, set: { if !$0 { failure = nil } })) {
            Button("好", role: .cancel) {}
        } message: {
            Text(failure ?? "")
        }
    }

    private func delete() async {
        working = true
        defer { working = false }
        do {
            try await account.deleteAccount()
            dismiss()
        } catch let e as AccountError {
            failure = e.status == 401 ? e.message : "\(e.message)账号还在，可以稍后再试。"
        } catch {
            failure = "网络好像不通。账号还在，可以稍后再试。"
        }
    }
}

private struct AccountLabelStyle: LabelStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            configuration.icon
                .foregroundStyle(Palette.green)
                .frame(width: 20)
            configuration.title
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}
