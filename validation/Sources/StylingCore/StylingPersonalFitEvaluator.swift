import Foundation

/// Produces non-scoring, evidence-linked guidance for an individual look.
/// No body category is inferred and no garment fact is guessed.
enum StylingPersonalFitEvaluator {
    static func evaluate(
        garments: [StylingGarment],
        body: BodyProportionProfile?,
        preferences: StylingPreferenceProfile
    ) -> [StylingPersonalFitEvidence] {
        guard !garments.isEmpty else { return [] }
        var result: [StylingPersonalFitEvidence] = []
        let trustedBody = body.flatMap { $0.confidence >= 0.45 ? $0 : nil }

        func add(
            _ id: String, _ domain: String, _ confidence: Double,
            _ garments: [StylingGarment], _ bodyFacts: [String],
            _ garmentFacts: [String], _ preferenceFacts: [String], _ suggestion: String
        ) {
            guard !garments.isEmpty, !bodyFacts.isEmpty || !preferenceFacts.isEmpty,
                  !garmentFacts.isEmpty else { return }
            result.append(StylingPersonalFitEvidence(
                id: id, domain: domain, confidence: min(0.9, max(0, confidence)),
                garmentIDs: garments.map(\.id), bodyFacts: bodyFacts,
                garmentFacts: garmentFacts, preferenceFacts: preferenceFacts,
                suggestion: suggestion
            ))
        }

        // Explicit waist emphasis/avoidance is a user preference, not a body-shape rule.
        if let body = trustedBody,
           let top = garments.first(where: { $0.role == .top }),
           let bottom = garments.first(where: { $0.role == .bottom || $0.role == .onePiece }),
           known(top, "length"), let length = top.length,
           known(bottom, "waistRise"), let rise = bottom.waistRise {
            let wants = body.preferredEmphasis.contains { term($0, ["腰线", "腰部", "waist"]) }
            let avoids = body.avoidEmphasis.contains { term($0, ["腰线", "腰部", "waist"]) }
            if wants || avoids {
                let bodyFacts = body.torsoToLegs.flatMap { ratio -> [String]? in
                    guard ratio.isFinite, (0.55...1.8).contains(ratio) else { return nil }
                    return ["torsoToLegs=\(format(ratio))"]
                } ?? []
                let preferenceFacts = [wants ? "preferredEmphasis=waist" : "avoidEmphasis=waist"]
                let direction = wants ? "突出" : "弱化"
                add("personal-fit-waistline", "waistline", body.confidence,
                    [top, bottom], bodyFacts,
                    ["\(top.id):length=\(length)", "\(bottom.id):waistRise=\(rise)"],
                    preferenceFacts,
                    "按你明确表达的偏好，可通过当前上衣长度与下装腰位尝试\(direction)腰线；这是可选造型方向，不是必须遵循的穿法。")
            }
        }

        // Shoulder/hip relationship is described only when both the body measure and
        // relevant garment silhouette/fit facts are present. Never label a body type.
        if let body = trustedBody, let ratio = body.shoulderToHip,
           ratio.isFinite, (0.65...1.45).contains(ratio),
           let top = garments.first(where: { $0.role == .top }),
           let bottom = garments.first(where: { $0.role == .bottom }),
           known(top, "fit"), let topFit = top.fit,
           known(bottom, "fit"), let bottomFit = bottom.fit,
           body.preferredEmphasis.contains(where: { term($0, ["肩", "上身", "上半身"]) })
            || body.avoidEmphasis.contains(where: { term($0, ["肩", "上身", "上半身"]) })
            || body.preferredEmphasis.contains(where: { term($0, ["下身", "臀", "腿"]) })
            || body.avoidEmphasis.contains(where: { term($0, ["下身", "臀", "腿"]) }) {
            let bodyFacts = ["shoulderToHip=\(format(ratio))"]
                + (body.visualUpperBodyVolume.flatMap { $0.isFinite ? ["visualUpperBodyVolume=\(format($0))"] : nil } ?? [])
                + (body.visualLowerBodyVolume.flatMap { $0.isFinite ? ["visualLowerBodyVolume=\(format($0))"] : nil } ?? [])
            let preferenceFacts = body.preferredEmphasis + body.avoidEmphasis
            add("personal-fit-volume-balance", "volumeBalance", body.confidence,
                [top, bottom], bodyFacts,
                ["\(top.id):fit=\(topFit)", "\(bottom.id):fit=\(bottomFit)"],
                preferenceFacts,
                "结合已记录的肩胯比例、上下身量感和当前版型，可以尝试调整上下身量感的对比；不依据身材类别规定宽松或修身，也不将某一比例判为优劣。")
        }

        // Garment-specific fit/length recommendations are only generated when the user
        // has an explicit silhouette preference and the corresponding field is confirmed.
        let preferredSilhouettes = preferences.preferredSilhouettes
        if !preferredSilhouettes.isEmpty {
            for garment in garments {
                let fit = known(garment, "fit") ? garment.fit : nil
                let silhouette = known(garment, "silhouette") ? garment.silhouette : nil
                let length = known(garment, "length") ? garment.length : nil
                let observed = [fit.map { "fit=\($0)" }, silhouette.map { "silhouette=\($0)" },
                                length.map { "length=\($0)" }].compactMap { $0 }
                guard !observed.isEmpty else { continue }
                let matches = preferredSilhouettes.filter { wanted in
                    observed.contains { $0.localizedCaseInsensitiveContains(wanted) }
                        || [fit, silhouette, length].compactMap { $0 }.contains {
                            normalized($0).contains(normalized(wanted))
                        }
                }
                guard !matches.isEmpty else { continue }
                add("personal-fit-silhouette-preference-\(garment.id)", "silhouettePreference", 0.68,
                    [garment], [], observed,
                    matches,
                    "这件单品的已确认版型/廓形/长度与个人偏好“\(matches.joined(separator: "、"))”相符，可作为保留方向；偏好是软参考，不限制其他尝试。")
            }
        }

        // Historical fit learning is reported as a soft context only; it is not a body rule.
        if let weights = preferences.styleTrackFitWeights, !weights.isEmpty {
            for garment in garments where known(garment, "fit") {
                guard let fit = garment.fit,
                      let weight = weights.first(where: { normalized($0.key) == normalized(fit) }),
                      weight.value.isFinite, weight.value >= 0.2 else { continue }
                add("personal-fit-history-\(garment.id)", "historicalFit", 0.65,
                    [garment], [], ["\(garment.id):fit=\(fit)"],
                    ["historicalFit=\(weight.key)", "weight=\(format(weight.value))"],
                    "历史穿搭中“\(weight.key)”版型出现了稳定偏好，可作为本套的轻量参考；不代表必须重复，也不说明其他版型不适合。")
            }
        }

        // Growth directions remain exploratory; only attach when an existing, confirmed
        // garment descriptor actually matches the user's stated direction.
        let growth = preferences.styleDNAGrowth ?? []
        if !growth.isEmpty {
            for garment in garments {
                let confirmed = [
                    known(garment, "fit") ? garment.fit : nil,
                    known(garment, "silhouette") ? garment.silhouette : nil,
                    known(garment, "length") ? garment.length : nil,
                    known(garment, "styleName") ? garment.styleName : nil
                ].compactMap { $0 }
                let matched = growth.filter { direction in
                    let tokens = direction.split(whereSeparator: { $0.isWhitespace || "，,、；;".contains($0) })
                    return tokens.contains { token in
                        let key = normalized(String(token))
                        return key.count >= 2 && confirmed.contains { normalized($0).contains(key) }
                    }
                }
                guard !matched.isEmpty else { continue }
                add("personal-fit-growth-\(garment.id)", "growthExploration", 0.45,
                    [garment], [], confirmed.map { "\(garment.id):\($0)" }, matched,
                    "这件单品有已确认特征与个人成长方向产生联系，可以低压力尝试；成长方向不是硬要求，也不因此改变规则评分。")
            }
        }
        return result
    }

    private static func known(_ garment: StylingGarment, _ field: String) -> Bool {
        if let evidence = garment.fieldEvidence?[field] {
            return evidence.confidence > 0 && evidence.confirmationState != "ai_unconfirmed"
        }
        if let confidence = garment.fieldConfidence[field] { return confidence > 0 }
        return true
    }

    private static func term(_ value: String, _ terms: [String]) -> Bool {
        let key = normalized(value)
        return terms.contains { key.contains(normalized($0)) }
    }

    private static func normalized(_ value: String) -> String {
        value.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    }

    private static func format(_ value: Double) -> String { String(format: "%.2f", value) }
}
