import Foundation

/// The first deterministic safety/availability gate for the new engine.
/// It intentionally avoids style, body-shape and taste judgments: those are soft evaluations.
enum StylingHardConstraintChecker {
    static func inspect(
        _ candidate: StylingCandidate,
        garments: [StylingGarment],
        preferences: StylingPreferenceProfile,
        request: StylingRequest
    ) -> [StylingConstraintFinding] {
        let groupedGarments = Dictionary(grouping: garments, by: \.id)
        let ambiguousIDs = Set(groupedGarments.compactMap { entry in
            entry.value.count > 1 ? entry.key : nil
        })
        let byID = Dictionary(uniqueKeysWithValues: groupedGarments.compactMap { entry -> (String, StylingGarment)? in
            guard entry.value.count == 1, let garment = entry.value.first else { return nil }
            return (entry.key, garment)
        })

        var findings = inspect(
            candidate,
            garments: garments,
            garmentByID: byID,
            preferences: preferences,
            request: request
        ).filter { finding in
            !(finding.code == "unknown_garment"
                && finding.affectedGarmentIDs.contains(where: { ambiguousIDs.contains($0) }))
        }

        for id in ambiguousIDs.sorted() {
            findings.append(finding(
                severity: .hard,
                code: "duplicate_garment_identity",
                message: "该单品存在身份冲突记录，未采用其中任何一个版本。",
                garmentIDs: [id],
                resolvable: false
            ))
        }
        return deduplicated(findings)
    }

    static func inspect(
        _ candidate: StylingCandidate,
        garments: [StylingGarment],
        garmentByID byID: [String: StylingGarment],
        preferences: StylingPreferenceProfile,
        request: StylingRequest
    ) -> [StylingConstraintFinding] {
        var findings: [StylingConstraintFinding] = []

        if !request.preferredGarmentIDs.isSubset(of: Set(candidate.garmentIDs)) {
            let missing = request.preferredGarmentIDs.subtracting(candidate.garmentIDs)
            findings.append(finding(
                severity: .hard,
                code: "required_garment_missing",
                message: "搭配没有包含用户指定要穿的单品。",
                garmentIDs: missing.sorted(),
                resolvable: false
            ))
        }

        if request.excludedOutfitSignatures.contains(candidate.signature) {
            findings.append(finding(
                severity: .hard,
                code: "same_day_outfit_rejected",
                message: "用户今天已经拒绝过这套组合。",
                garmentIDs: candidate.garmentIDs,
                resolvable: false
            ))
        }

        if candidate.garmentIDs.isEmpty {
            findings.append(finding(
                severity: .hard,
                code: "empty_candidate",
                message: "搭配没有包含任何衣物。",
                garmentIDs: [],
                resolvable: false
            ))
            return findings
        }

        for id in candidate.garmentIDs {
            guard let garment = byID[id] else {
                findings.append(finding(
                    severity: .hard,
                    code: "unknown_garment",
                    message: "候选引用了衣橱中不存在的单品。",
                    garmentIDs: [id],
                    resolvable: false
                ))
                continue
            }

            if !garment.isOwned || garment.availability == .unavailable {
                findings.append(finding(
                    severity: .hard,
                    code: "not_owned_or_unavailable",
                    message: "候选包含用户没有拥有或不可使用的单品。",
                    garmentIDs: [id],
                    resolvable: false
                ))
            } else if garment.availability != .available {
                findings.append(finding(
                    severity: .hard,
                    code: "garment_unavailable",
                    message: availabilityMessage(garment.availability),
                    garmentIDs: [id],
                    resolvable: false
                ))
            }

            if garment.isMutedByUser {
                findings.append(finding(
                    severity: .hard,
                    code: "muted_by_user",
                    message: "这件单品已被用户多次标记为暂时不想推荐。",
                    garmentIDs: [id],
                    resolvable: false
                ))
            }

            if matchesStyleDNANever(preferences.styleDNANever ?? [], garment: garment) {
                findings.append(finding(
                    severity: .hard,
                    code: "style_dna_never",
                    message: "这件单品触及用户个人风格档案中的明确禁忌。",
                    garmentIDs: [id],
                    resolvable: false
                ))
            }

            if request.excludedGarmentIDs.contains(id) || preferences.explicitlyAvoidedGarmentIDs.contains(id) {
                findings.append(finding(
                    severity: .hard,
                    code: "explicitly_excluded",
                    message: "候选包含用户明确表示暂时不想穿的单品。",
                    garmentIDs: [id],
                    resolvable: false
                ))
            }

            // A too-large item is not rejected: it may be intentionally styled as oversized.
            if garment.fitObservation == .tooLarge {
                findings.append(finding(
                    severity: .advisory,
                    code: "reinterpret_oversized_fit",
                    message: "这件衣物偏大，可以评估是否转化为有意的宽松廓形。",
                    garmentIDs: [id],
                    resolvable: true
                ))
            }

            if garment.fitObservation == .tooSmall {
                findings.append(finding(
                    severity: .soft,
                    code: "check_tight_fit_comfort",
                    message: "这件衣物曾被反馈偏小，需要确认活动舒适度。",
                    garmentIDs: [id],
                    resolvable: true
                ))
            }

            appendTemperatureFinding(for: garment, weather: request.lifestyle.weather, to: &findings)
            appendCommuteFinding(for: garment, lifestyle: request.lifestyle, to: &findings)
        }

        return deduplicated(findings)
    }

    private static func appendTemperatureFinding(
        for garment: StylingGarment,
        weather: StylingWeather,
        to findings: inout [StylingConstraintFinding]
    ) {
        guard let feelsLike = weather.feelsLikeCelsius, feelsLike.isFinite else { return }
        if let minimum = confirmedTemperature(garment.minimumComfortTemperature, key: "minTemp", garment: garment),
           feelsLike < Double(minimum) {
            findings.append(finding(
                severity: .soft,
                code: "below_comfort_temperature",
                message: "当前体感温度低于这件衣物记录的舒适范围。",
                garmentIDs: [garment.id],
                resolvable: true
            ))
        }
        if let maximum = confirmedTemperature(garment.maximumComfortTemperature, key: "maxTemp", garment: garment),
           feelsLike > Double(maximum) {
            findings.append(finding(
                severity: .soft,
                code: "above_comfort_temperature",
                message: "当前体感温度高于这件衣物记录的舒适范围。",
                garmentIDs: [garment.id],
                resolvable: true
            ))
        }
    }

    private static func confirmedTemperature(_ value: Int?, key: String, garment: StylingGarment) -> Int? {
        guard StylingAttributeConfirmation.isConfirmed(key, for: garment) else { return nil }
        return value
    }

    private static func appendCommuteFinding(
        for garment: StylingGarment,
        lifestyle: StylingLifestyleContext,
        to findings: inout [StylingConstraintFinding]
    ) {
        guard lifestyle.commuteMode == .cycling || lifestyle.commuteMode == .motorcycle else { return }
        guard garment.role == .bottom || garment.role == .outerwear else { return }
        // We do not infer exact hem length or entanglement risk from missing data.
        findings.append(finding(
            severity: .advisory,
            code: "check_mobility_and_hem_safety",
            message: "骑行出行时，请确认裤脚和衣摆不会影响活动或安全。",
            garmentIDs: [garment.id],
            resolvable: true
        ))
    }

    /// Only confirmed item facts may participate in an explicit StyleDNA prohibition.
    /// Unconfirmed recognition output is omitted; missing legacy provenance stays compatible.
    private static func matchesStyleDNANever(_ rules: [String], garment: StylingGarment) -> Bool {
        func confirmed(_ value: String?, _ attribute: String, aliases: [String] = []) -> String? {
            guard StylingAttributeConfirmation.isConfirmed(attribute, aliases: aliases, for: garment) else {
                return nil
            }
            return value
        }

        let text = [
            confirmed(garment.name, "name"),
            confirmed(garment.garmentKind, "kind"),
            confirmed(garment.styleName, "styleName"),
            confirmed(garment.fit, "fit"),
            confirmed(garment.fitExtreme, "fit"),
            confirmed(garment.collar, "collar"),
            confirmed(garment.sleeve, "sleeve"),
            confirmed(garment.neckline, "neckline"),
            confirmed(garment.colorHex, "color", aliases: ["colorName"]),
            confirmed(garment.colorFamily, "colorName", aliases: ["color"]),
            confirmed(garment.colorTone, "color", aliases: ["colorName"]),
            confirmed(garment.legacyTags?.joined(separator: " "), "tags")
        ]
        .compactMap { $0 }
        .joined(separator: " ")
        .lowercased()

        return rules.contains { raw in
            let rule = raw.lowercased()
            // Every entry in styleDNANever is already an explicit hard boundary.
            // Accept both natural-language prohibitions and concise category tokens;
            // do not require the upstream profile to duplicate "不穿" in every value.
            if ["裙", "skirt", "dress"].contains(where: { rule.contains($0) }) {
                return (garment.role == .bottom || garment.role == .onePiece) &&
                    (text.contains("裙") || text.contains("skirt") || text.contains("dress"))
            }
            if rule.contains("不穿高跟") {
                return garment.role == .shoes && ["高跟", "细跟", "stiletto", "heel"].contains(where: text.contains)
            }
            if rule.contains("不穿短裤") {
                return garment.role == .bottom && (text.contains("短裤") || text.contains("shorts"))
            }
            if rule.contains("不穿紧身") {
                return ["slim", "tight", "紧身", "修身"].contains(where: text.contains)
            }
            if rule.contains("不穿露肩") || rule.contains("不穿一字肩") {
                return ["露肩", "一字肩", "off-shoulder"].contains(where: text.contains)
            }
            if rule.contains("不穿无袖") {
                return garment.role == .top && ["无袖", "sleeveless"].contains(where: text.contains)
            }
            return false
        }
    }

    private static func availabilityMessage(_ availability: GarmentAvailability) -> String {
        switch availability {
        case .dirty: "这件衣物目前在脏衣篓。"
        case .washing: "这件衣物正在洗护。"
        case .stored: "这件衣物目前处于收纳状态。"
        case .available: "这件衣物可以使用。"
        case .unavailable: "这件衣物目前不可使用。"
        }
    }

    private static func finding(
        severity: StylingConstraintSeverity,
        code: String,
        message: String,
        garmentIDs: [String],
        resolvable: Bool
    ) -> StylingConstraintFinding {
        StylingConstraintFinding(
            id: "\(code):\(garmentIDs.sorted().joined(separator: ","))",
            severity: severity,
            code: code,
            message: message,
            affectedGarmentIDs: garmentIDs,
            canBeResolvedByTransformation: resolvable
        )
    }

    private static func deduplicated(_ findings: [StylingConstraintFinding]) -> [StylingConstraintFinding] {
        var seen = Set<String>()
        return findings.filter { seen.insert($0.id).inserted }
    }
}
