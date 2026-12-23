import Foundation

/// Body evidence source priority is explicit and stable across portrait re-analysis and cloud restore.
enum BodyEvidenceSource: String, Codable, Sendable, CaseIterable {
    case selfMeasured
    case manualConfirmed
    case aiRecognized
    case defaultEstimate

    var priority: Int {
        switch self {
        case .selfMeasured: 4
        case .manualConfirmed: 3
        case .aiRecognized: 2
        case .defaultEstimate: 1
        }
    }
}

struct BodyFieldEvidence: Codable, Hashable, Sendable {
    var source: BodyEvidenceSource
    var confidence: Double
    var userConfirmed: Bool
    var updatedAt: String

    init(source: BodyEvidenceSource, confidence: Double, userConfirmed: Bool, updatedAt: String) {
        self.source = source
        self.confidence = min(1, max(0, confidence))
        self.userConfirmed = userConfirmed
        self.updatedAt = updatedAt
    }
}

/// Unified read-only view of Profile measurements and PortraitInfo's AI text observation.
/// Measurements remain the source of truth for numeric proportions; AI text never fabricates measurements.
struct BodyMeasurementEvidence: Sendable, Hashable {
    var value: Int
    var evidence: BodyFieldEvidence
}

struct BodyProfileEvidence: Sendable, Hashable {
    var description: String?
    var descriptionEvidence: BodyFieldEvidence?
    var measurements: [String: BodyMeasurementEvidence]
    var proportions: BodyProportion

    static func resolve(_ profile: Profile) -> BodyProfileEvidence {
        let values: [String: Int?] = [
            "height": profile.height, "weight": profile.weight,
            "bust": profile.bust, "waist": profile.waist, "hips": profile.hips,
            "shoulder": profile.shoulder, "neck": profile.neck, "arm": profile.arm,
            "inseam": profile.inseam, "legLengthCm": profile.legLengthCm, "armLengthCm": profile.armLengthCm
        ]
        var resolved: [String: BodyMeasurementEvidence] = [:]
        for (field, optionalValue) in values {
            // Profile's historical 84/66/90 defaults are placeholders for size fallback,
            // not measurements or a body-shape signal for a new user.
            if ["bust", "waist", "hips"].contains(field),
               !profile.measured.contains(field),
               profile.bodyEvidence[field] == nil { continue }
            guard let value = optionalValue, value > 0 else { continue }
            let evidence = profile.bodyEvidence[field] ?? (
                profile.measured.contains(field)
                    ? BodyFieldEvidence(source: .selfMeasured, confidence: 1, userConfirmed: true, updatedAt: profile.measurementsUpdatedAt ?? "")
                    : BodyFieldEvidence(source: .defaultEstimate, confidence: 0.25, userConfirmed: false, updatedAt: "")
            )
            resolved[field] = BodyMeasurementEvidence(value: value, evidence: evidence)
        }
        let portrait = profile.portraitInfo
        let description = (profile.bodyDescription ?? portrait?.body)?.trimmingCharacters(in: .whitespacesAndNewlines)
        let bodyText = (description?.isEmpty == false) ? description : nil
        let bodySource = BodyEvidenceSource(rawValue: profile.bodyDescriptionSource ?? portrait?.bodySource ?? "ai") ?? .aiRecognized
        let descriptionEvidence = bodyText.map { _ in
            BodyFieldEvidence(
                source: bodySource,
                confidence: profile.bodyDescriptionConfidence ?? portrait?.bodyConfidence ?? 0.4,
                userConfirmed: profile.bodyDescriptionConfirmed ?? portrait?.bodyUserConfirmed ?? false,
                updatedAt: profile.bodyDescriptionUpdatedAt ?? portrait?.bodyUpdatedAt ?? ""
            )
        }
        return BodyProfileEvidence(
            description: bodyText,
            descriptionEvidence: descriptionEvidence,
            measurements: resolved,
            proportions: ProportionCalculator.from(profile)
        )
    }

    static func markManualConfirmation(_ field: String, in profile: inout Profile) {
        profile.bodyEvidence[field] = BodyFieldEvidence(
            source: .manualConfirmed, confidence: 1, userConfirmed: true, updatedAt: DateKey.string(.now)
        )
        profile.measurementsUpdatedAt = DateKey.string(.now)
        profile.measured.insert(field)
    }

    static func markUserMeasurement(_ field: String, in profile: inout Profile) {
        profile.bodyEvidence[field] = BodyFieldEvidence(
            source: .selfMeasured, confidence: 1, userConfirmed: true, updatedAt: DateKey.string(.now)
        )
        profile.measurementsUpdatedAt = DateKey.string(.now)
        profile.measured.insert(field)
    }

    /// Apply an AI description only if no user-confirmed description has higher priority.
    static func applyAIObservation(_ info: PortraitInfo, to profile: inout Profile) {
        let existingSource = BodyEvidenceSource(rawValue: profile.bodyDescriptionSource ?? profile.portraitInfo?.bodySource ?? "ai") ?? .aiRecognized
        let existing = BodyFieldEvidence(
            source: existingSource,
            confidence: profile.bodyDescriptionConfidence ?? profile.portraitInfo?.bodyConfidence ?? 0.4,
            userConfirmed: profile.bodyDescriptionConfirmed ?? profile.portraitInfo?.bodyUserConfirmed ?? false,
            updatedAt: profile.bodyDescriptionUpdatedAt ?? profile.portraitInfo?.bodyUpdatedAt ?? ""
        )
        let incoming = BodyFieldEvidence(
            source: .aiRecognized,
            confidence: info.bodyConfidence ?? 0.4,
            userConfirmed: false,
            updatedAt: info.bodyUpdatedAt ?? DateKey.string(.now)
        )
        if existing.userConfirmed || existing.source.priority > incoming.source.priority {
            var portrait = info
            portrait.body = profile.bodyDescription ?? profile.portraitInfo?.body ?? info.body
            portrait.bodySource = existing.source.rawValue
            portrait.bodyConfidence = existing.confidence
            portrait.bodyUserConfirmed = existing.userConfirmed
            portrait.bodyUpdatedAt = existing.updatedAt
            profile.portraitInfo = portrait
            return
        }
        profile.portraitInfo = info
        profile.bodyDescription = info.body
        profile.bodyDescriptionSource = incoming.source.rawValue
        profile.bodyDescriptionConfidence = incoming.confidence
        profile.bodyDescriptionConfirmed = false
        profile.bodyDescriptionUpdatedAt = incoming.updatedAt
    }

    static func confirmBodyDescription(_ text: String, in profile: inout Profile) {
        let value = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !value.isEmpty else { return }
        profile.bodyDescription = value
        profile.bodyDescriptionSource = BodyEvidenceSource.manualConfirmed.rawValue
        profile.bodyDescriptionConfidence = 1
        profile.bodyDescriptionConfirmed = true
        profile.bodyDescriptionUpdatedAt = DateKey.string(.now)
        if var info = profile.portraitInfo {
            info.body = value
            info.bodySource = BodyEvidenceSource.manualConfirmed.rawValue
            info.bodyConfidence = 1
            info.bodyUserConfirmed = true
            info.bodyUpdatedAt = profile.bodyDescriptionUpdatedAt
            profile.portraitInfo = info
        }
    }

    /// Higher-priority confirmed facts win; lower-priority AI observations can only fill missing fields.
    static func preferred(_ lhs: BodyFieldEvidence, over rhs: BodyFieldEvidence) -> Bool {
        if lhs.source.priority != rhs.source.priority { return lhs.source.priority > rhs.source.priority }
        if lhs.userConfirmed != rhs.userConfirmed { return lhs.userConfirmed }
        return lhs.confidence >= rhs.confidence
    }
}

/// 任务七：用户只填客观数字（cm），比例标签由这里在后台推算。
/// 这些标签（legStatus / armStatus / shape）只给推荐引擎和试穿提示词用，界面上一律不显示。
nonisolated struct BodyProportion: Sendable, Hashable {
    /// short / standard / long；没填腿长时是 standard（兜底）
    var legStatus: String = "standard"
    var armStatus: String = "standard"
    var legRatio: Double?
    var armRatio: Double?
    /// pear / apple / hourglass / straight；没有三围时为 nil
    var shape: String?
    /// 腿长、臂长是不是用户亲手量的（没量的按标准比例兜底）
    var legMeasured = false
    var armMeasured = false

    static let standard = BodyProportion()
}

nonisolated enum ProportionCalculator {
    /// 腿身比 = 肚脐到脚底 / 身高。肚脐高度一般在身高的 0.6 上下（黄金比例 0.618），
    /// 所以用 0.58 / 0.62 作分界；任务原文的 0.48 / 0.52 是按“胯下到脚底”的量法，
    /// 用肚脐量会让几乎所有人都落到 long，这里按肚脐量法换算。
    static let legShort = 0.58
    static let legLong = 0.62
    /// 臂身比 = 肩膀外侧到手腕骨 / 身高。上臂约 0.186、前臂约 0.146，合计约 0.33。
    static let armShort = 0.31
    static let armLong = 0.35

    static func status(_ ratio: Double, short: Double, long: Double) -> String {
        if ratio < short { return "short" }
        if ratio > long { return "long" }
        return "standard"
    }

    /// 输错的数字（比例离谱）当作没填，不让一个手滑把推荐带偏。
    static func legRatio(height: Int?, leg: Int?) -> Double? {
        guard let h = height, h > 0, let l = leg, l > 0 else { return nil }
        let r = Double(l) / Double(h)
        return (0.45...0.72).contains(r) ? r : nil
    }

    static func armRatio(height: Int?, arm: Int?) -> Double? {
        guard let h = height, h > 0, let a = arm, a > 0 else { return nil }
        let r = Double(a) / Double(h)
        return (0.24...0.42).contains(r) ? r : nil
    }

    /// 由三围推身形轮廓。先看腰（苹果型），再看胯（梨形），再看腰线（沙漏型），其余为直筒型。
    static func shape(bust: Int?, waist: Int?, hips: Int?, male: Bool = false) -> String? {
        guard let b = bust, let w = waist, let h = hips, b > 0, w > 0, h > 0 else { return nil }
        let whr = Double(w) / Double(h)
        if whr >= (male ? 0.95 : 0.85) || w >= b - 3 { return "apple" }
        if h - b >= 6 { return "pear" }
        if abs(h - b) < 6, Double(w) <= Double(min(b, h)) * (male ? 0.82 : 0.75) { return "hourglass" }
        return "straight"
    }

    static func calc(height: Int?, leg: Int?, arm: Int?, bust: Int?, waist: Int?, hips: Int?, male: Bool = false) -> BodyProportion {
        var p = BodyProportion()
        if let r = legRatio(height: height, leg: leg) {
            p.legRatio = r
            p.legStatus = status(r, short: legShort, long: legLong)
            p.legMeasured = true
        }
        if let r = armRatio(height: height, arm: arm) {
            p.armRatio = r
            p.armStatus = status(r, short: armShort, long: armLong)
            p.armMeasured = true
        }
        p.shape = shape(bust: bust, waist: waist, hips: hips, male: male)
        return p
    }

    /// 只用用户亲手填的三围（measured），按体重估出来的不拿来判断身形。
    static func from(_ p: Profile) -> BodyProportion {
        let measured = ["bust", "waist", "hips"].allSatisfy(p.measured.contains)
        return calc(height: p.height, leg: p.legLengthCm, arm: p.armLengthCm,
                    bust: measured ? p.bust : nil, waist: measured ? p.waist : nil, hips: measured ? p.hips : nil,
                    male: p.gender == "male")
    }

    /// 解析“84-64-88”这类三围写法，也接受空格、斜杠、逗号和全角符号。
    static func parseThree(_ s: String) -> (bust: Int, waist: Int, hips: Int)? {
        let parts = s.split(whereSeparator: { !$0.isNumber }).compactMap { Int($0) }
        guard parts.count == 3 else { return nil }
        let (b, w, h) = (parts[0], parts[1], parts[2])
        guard (60...150).contains(b), (45...140).contains(w), (60...160).contains(h) else { return nil }
        return (b, w, h)
    }

    /// 试穿图里描述身体比例的一段英文。没量腿长、臂长时按身高体重大致估，并要求标准写实人体。
    static func promptLine(_ p: BodyProportion, height: Int?, weight: Int?, outfit: [Item]) -> String {
        var parts: [String] = []
        if p.legMeasured {
            switch p.legStatus {
            case "short":
                let bottom = outfit.first { $0.slot == .bottom }
                let what: String
                if let b = bottom, ItemAttrs.isPants(b) { what = "high-waisted trousers" }
                else if bottom != nil { what = "a high-waisted skirt" }
                else { what = "a high waistline" }
                parts.append("shorter leg proportion relative to body, wearing \(what) to elongate legs")
            case "long": parts.append("longer leg proportion relative to body")
            default: parts.append("balanced leg-to-body proportion")
            }
        }
        if p.armMeasured {
            switch p.armStatus {
            case "short": parts.append("shorter arm proportion relative to body")
            case "long": parts.append("longer arm proportion relative to body")
            default: break
            }
        }
        if !p.legMeasured || !p.armMeasured {
            var est = "estimate the unmeasured proportions from"
            if let h = height { est += " a height of \(h) cm" }
            if let w = weight { est += (height == nil ? "" : " and") + " a weight of \(w) kg" }
            if height == nil && weight == nil { est += " the reference photos" }
            parts.append(est + ", standard realistic human body")
        }
        return "Body proportions: " + parts.joined(separator: "; ") + ". Confident posture, flawless glowing skin."
    }
}
