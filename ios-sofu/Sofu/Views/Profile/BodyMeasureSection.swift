import SwiftUI

/// 任务七：客观测量录入（三围、腿长、臂长，全部选填），每行配一个小人图例说明怎么量。
/// 只收数字，不让用户给自己贴标签；比例和身形由 ProportionCalculator 在后台推算，这里一律不显示。
struct BodyMeasureSection: View {
    @Binding var profile: Profile
    /// 用来判断腿长、臂长的数字是否明显量错；建档页的身高还没写进 profile，所以单独传。
    var height: Int?
    /// 建档页把底部提示固定在按钮上方显示，关掉这里的那行（避免被滚动区切掉半行）。
    var showFootnote = true
    var editingSavedProfile = false
    @State private var pendingLengths: Set<Field> = []

    static let footnote = "填写真实数据，能让生成的试穿图比例更接近你本人，且绝对不会公开展示。"

    @State private var threeText = ""
    @State private var legText = ""
    @State private var armText = ""
    @State private var loaded = false
    @State private var help: Field?
    @FocusState private var focus: Field?

    enum Field: String, Identifiable { case height, three, leg, arm
        var id: String { rawValue } }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            VStack(alignment: .leading, spacing: 3) {
                Text("身体数据（选填）").font(.system(size: 15, weight: .semibold)).foregroundStyle(Palette.ink)
                Text("用软尺量一下就行，填得越准，推荐的版型和长度越合身。不填也没关系，会按标准比例来搭。")
                    .font(.system(size: 13)).foregroundStyle(Palette.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            VStack(spacing: 0) {
                row(.three, title: "三围", how: "胸、腰、臀最粗或最细处水平绕一圈",
                    placeholder: "84-64-88", unit: "cm", text: $threeText, keyboard: .numbersAndPunctuation,
                    hint: threeHint)
                Hairline()
                row(.leg, title: "腿长", how: "从肚脐量到脚底",
                    placeholder: "—", unit: "cm", text: lengthText(.leg, $legText), keyboard: .numberPad,
                    hint: lengthHint(legText, valid: { ProportionCalculator.legRatio(height: height, leg: $0) != nil }))
                Hairline()
                row(.arm, title: "臂长", how: "从肩膀外侧量到手腕骨",
                    placeholder: "—", unit: "cm", text: lengthText(.arm, $armText), keyboard: .numberPad,
                    hint: lengthHint(armText, valid: { ProportionCalculator.armRatio(height: height, arm: $0) != nil }))
            }
            .card(padding: 0)
            // 任务八：底部隐私提示
            if showFootnote {
                Text(Self.footnote)
                    .font(.system(size: 12))
                    .foregroundStyle(Palette.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .sheet(item: $help) { field in
            MeasureHelpSheet(field: field)
                .presentationDetents([.height(340)])
                .presentationBackground(Palette.canvas)
        }
        .onAppear(perform: load)
        .onChange(of: threeText) { _, v in saveThree(v) }
        .onChange(of: focus) { previous, _ in
            if let previous { commitLength(previous) }
        }
        .onDisappear {
            commitLength(.leg)
            commitLength(.arm)
        }
    }

    // Onboarding reads its local draft directly on Finish. The profile page
    // binds to persisted state, so don't save intermediate keystrokes there.
    private func lengthText(_ field: Field, _ text: Binding<String>) -> Binding<String> {
        Binding(get: { text.wrappedValue }, set: { value in
            text.wrappedValue = value
            if editingSavedProfile {
                pendingLengths.insert(field)
            } else if field == .leg {
                profile.legLengthCm = Self.number(value)
            } else {
                profile.armLengthCm = Self.number(value)
            }
        })
    }

    private func commitLength(_ field: Field) {
        guard pendingLengths.remove(field) != nil else { return }
        Self.saveLength(field == .leg ? legText : armText, leg: field == .leg, profile: &profile)
    }

    static func saveLength(_ text: String, leg: Bool, profile: inout Profile) {
        let value = number(text)
        if !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            guard let value else { return }
            if let height = profile.height {
                let ratio = leg ? ProportionCalculator.legRatio(height: height, leg: value)
                                : ProportionCalculator.armRatio(height: height, arm: value)
                guard ratio != nil else { return }
            }
        }
        if leg { profile.legLengthCm = value } else { profile.armLengthCm = value }
    }

    // MARK: 任务八测量说明文案

    static func helpTitle(_ f: Field) -> String {
        switch f {
        case .height: "身高怎么量"
        case .three: "三围怎么量"
        case .leg: "腿长怎么量"
        case .arm: "臂长怎么量"
        }
    }

    static func helpBody(_ f: Field) -> String {
        switch f {
        case .height: "脱鞋站直，从脚底到头顶最高处垂直量。"
        case .three: "胸围：胸部最高点，水平绕一圈。\n腰围：腰部最细处，水平绕一圈。\n臀围：臀部最宽处，水平绕一圈。"
        case .leg: "从肚脐眼的位置开始，垂直量到脚底。（这是决定腰线比例的黄金位置）"
        case .arm: "手臂自然下垂，从肩膀最外侧突出的骨头量到手腕处的小骨头。"
        }
    }

    // MARK: Rows

    private func row(_ field: Field, title: String, how: String, placeholder: String, unit: String,
                     text: Binding<String>, keyboard: UIKeyboardType, hint: String?) -> some View {
        HStack(alignment: .center, spacing: 12) {
            MeasureFigure(kind: field == .three ? .three : field == .arm ? .arm : .leg)
                .frame(width: 34, height: 56)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 5) {
                    Text(title).font(.system(size: 16)).foregroundStyle(Palette.ink)
                    Button { help = field } label: {
                        Image(systemName: "questionmark.circle")
                            .font(.system(size: 15, weight: .regular))
                            .foregroundStyle(Palette.green)
                    }
                    .accessibilityLabel("怎么量\(title)")
                }
                Text(hint ?? how)
                    .font(.system(size: 12))
                    .foregroundStyle(hint == nil ? Palette.secondary : Color(hex: 0x9A5B3A))
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 8)
            TextField(placeholder, text: text)
                .keyboardType(keyboard)
                .multilineTextAlignment(.trailing)
                .font(.system(size: 16, weight: .medium))
                .monospacedDigit()
                .focused($focus, equals: field)
                .frame(width: field == .three ? 108 : 64)
            Text(unit).font(.system(size: 14)).foregroundStyle(Palette.secondary)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .contentShape(Rectangle())
        .onTapGesture { focus = field }
    }

    private var threeHint: String? {
        let t = threeText.trimmingCharacters(in: .whitespaces)
        guard !t.isEmpty, focus != .three else { return nil }
        return ProportionCalculator.parseThree(t) == nil ? "按“胸-腰-臀”填三个数，比如 84-64-88" : nil
    }

    private func lengthHint(_ text: String, valid: (Int) -> Bool) -> String? {
        guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return nil }
        guard let n = Self.number(text) else { return "请填写正整数（厘米），当前输入未计入推荐" }
        guard height != nil else { return nil }
        guard !valid(n) else { return nil }
        return editingSavedProfile ? "与身高不符，未保存，请核对" : "与身高不符，暂按标准比例搭配"
    }

    // MARK: Data

    static func number(_ s: String) -> Int? {
        // Pasted signs, ranges and decimal points must never join unrelated digits.
        let text = s.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard text.range(of: #"^[0-9]+(?:\.0+)?\s*(?:cm|厘米)?$"#, options: .regularExpression) != nil,
              let n = Int(text.prefix(while: { $0.isNumber })), n > 0 else { return nil }
        return n
    }

    private func load() {
        guard !loaded else { return }
        loaded = true
        if ["bust", "waist", "hips"].allSatisfy(profile.measured.contains) {
            threeText = "\(profile.bust)-\(profile.waist)-\(profile.hips)"
        }
        legText = profile.legLengthCm.map(String.init) ?? ""
        armText = profile.armLengthCm.map(String.init) ?? ""
    }

    private func saveThree(_ v: String) {
        let t = v.trimmingCharacters(in: .whitespaces)
        if let p = ProportionCalculator.parseThree(t) {
            profile.bust = p.bust
            profile.waist = p.waist
            profile.hips = p.hips
            profile.measured.formUnion(["bust", "waist", "hips"])
        } else if t.isEmpty {
            // 清空就不再当作亲手量的，推算时不用；数值留着给尺码估算兜底。
            profile.measured.subtract(["bust", "waist", "hips"])
        }
    }
}

/// 小人图例：灰色线条小人，量的位置用品牌绿标出。
struct MeasureFigure: View {
    enum Kind { case three, leg, arm }
    let kind: Kind

    var body: some View {
        Canvas { ctx, size in
            let w = size.width, h = size.height
            let cx = w / 2
            let ink = GraphicsContext.Shading.color(Palette.secondary.opacity(0.55))
            let mark = GraphicsContext.Shading.color(Palette.green)
            let line = StrokeStyle(lineWidth: 1.6, lineCap: .round, lineJoin: .round)

            // 头
            let head = CGRect(x: cx - h * 0.065, y: h * 0.02, width: h * 0.13, height: h * 0.13)
            ctx.stroke(Path(ellipseIn: head), with: ink, style: line)
            // 躯干
            let shoulderY = h * 0.2, hipY = h * 0.5
            let sw = w * 0.26
            var body = Path()
            body.move(to: CGPoint(x: cx - sw, y: shoulderY))
            body.addLine(to: CGPoint(x: cx + sw, y: shoulderY))
            body.addLine(to: CGPoint(x: cx + sw * 0.72, y: h * 0.36))
            body.addLine(to: CGPoint(x: cx + sw * 0.9, y: hipY))
            body.addLine(to: CGPoint(x: cx - sw * 0.9, y: hipY))
            body.addLine(to: CGPoint(x: cx - sw * 0.72, y: h * 0.36))
            body.closeSubpath()
            ctx.stroke(body, with: ink, style: line)
            // 腿
            var legs = Path()
            legs.move(to: CGPoint(x: cx - sw * 0.5, y: hipY)); legs.addLine(to: CGPoint(x: cx - sw * 0.55, y: h * 0.97))
            legs.move(to: CGPoint(x: cx + sw * 0.5, y: hipY)); legs.addLine(to: CGPoint(x: cx + sw * 0.55, y: h * 0.97))
            ctx.stroke(legs, with: ink, style: line)
            // 手臂
            let leftArmEnd = CGPoint(x: cx - sw - w * 0.12, y: h * 0.5)
            var arms = Path()
            arms.move(to: CGPoint(x: cx - sw, y: shoulderY)); arms.addLine(to: leftArmEnd)
            arms.move(to: CGPoint(x: cx + sw, y: shoulderY)); arms.addLine(to: CGPoint(x: cx + sw + w * 0.12, y: h * 0.5))
            ctx.stroke(arms, with: ink, style: line)

            let markStyle = StrokeStyle(lineWidth: 2.2, lineCap: .round)
            switch kind {
            case .three:
                for (y, half) in [(h * 0.26, sw * 1.05), (h * 0.36, sw * 0.85), (h * 0.46, sw * 1.05)] {
                    var p = Path()
                    p.move(to: CGPoint(x: cx - half, y: y)); p.addLine(to: CGPoint(x: cx + half, y: y))
                    ctx.stroke(p, with: mark, style: markStyle)
                }
            case .leg:
                let navel = CGPoint(x: cx + sw * 1.35, y: h * 0.4)
                var p = Path()
                p.move(to: navel); p.addLine(to: CGPoint(x: navel.x, y: h * 0.97))
                ctx.stroke(p, with: mark, style: markStyle)
                ctx.fill(Path(ellipseIn: CGRect(x: cx - 1.5, y: h * 0.4 - 1.5, width: 3, height: 3)), with: mark)
                for y in [navel.y, h * 0.97] {
                    var t = Path()
                    t.move(to: CGPoint(x: navel.x - 3, y: y)); t.addLine(to: CGPoint(x: navel.x + 3, y: y))
                    ctx.stroke(t, with: mark, style: markStyle)
                }
            case .arm:
                var p = Path()
                p.move(to: CGPoint(x: cx - sw, y: shoulderY)); p.addLine(to: leftArmEnd)
                ctx.stroke(p, with: mark, style: StrokeStyle(lineWidth: 2.6, lineCap: .round))
                for pt in [CGPoint(x: cx - sw, y: shoulderY), leftArmEnd] {
                    ctx.fill(Path(ellipseIn: CGRect(x: pt.x - 2, y: pt.y - 2, width: 4, height: 4)), with: mark)
                }
            }
        }
    }
}

/// 任务八：「？」点开后的图文测量说明：放大的小人图例 + 量法文字，只看不存。
struct MeasureHelpSheet: View {
    var field: BodyMeasureSection.Field
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text(BodyMeasureSection.helpTitle(field))
                    .font(.serif(22)).foregroundStyle(Palette.ink)
                Spacer()
                Button { dismiss() } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: 24))
                        .foregroundStyle(Palette.secondary)
                }
                .accessibilityLabel("关闭说明")
            }
            MeasureFigure(kind: field == .three ? .three : field == .arm ? .arm : .leg)
                .frame(width: 90, height: 170)
                .frame(maxWidth: .infinity)
            Text(BodyMeasureSection.helpBody(field))
                .font(.system(size: 15))
                .foregroundStyle(Palette.ink)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, Layout.margin)
        .padding(.top, 20)
    }
}
