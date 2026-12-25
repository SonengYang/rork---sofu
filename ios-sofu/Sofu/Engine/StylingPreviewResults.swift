#if DEBUG || SOFU_RORK_TRIAL || SOFU_OUTFIT_PLANNER
/// Read-only display data. Keep candidate order and match reasons by ID, never by position.
struct StylingPreviewResults {
    /// One per screen. The first opening and explicit reloads need no delay.
    @MainActor final class RequestGate {
        private var generation: UInt64 = 0

        func begin() -> UInt64 {
            generation &+= 1
            return generation
        }

        func ready(_ ticket: UInt64, coalesce: Bool) async -> Bool {
            guard accepts(ticket) else { return false }
            if coalesce {
                do { try await Task.sleep(for: .milliseconds(100)) }
                catch { return false }
            }
            return accepts(ticket)
        }

        func accepts(_ ticket: UInt64) -> Bool {
            !Task.isCancelled && ticket == generation
        }
    }

    @MainActor static func awaitLegacy<Value: Sendable>(_ worker: Task<Value, Never>) async -> Value {
        await withTaskCancellationHandler {
            await worker.value
        } onCancel: {
            worker.cancel()
        }
    }

    static func matchingPlan<Plan>(in plans: [String: Plan], for key: String,
                                   date: KeyPath<Plan, String>) -> Plan? {
        guard let plan = plans[key], plan[keyPath: date] == key else { return nil }
        return plan
    }

    // Keep local references separate from links. A camera file is a leaf name
    // in Documents; a bare asset name is resolved only from the app bundle.
    static func localThumbnailReferences(_ references: [String]) -> [String] {
        var seen = Set<String>()
        return references.filter { ref in
            let isFile = ref.hasPrefix("file:")
            let name = isFile ? String(ref.dropFirst(5)) : ref
            guard !name.isEmpty, name.utf8.count <= 128, !name.hasPrefix("."),
                  name.utf8.allSatisfy({ byte in
                      (48...57).contains(byte) || (65...90).contains(byte)
                          || (97...122).contains(byte) || byte == 45 || byte == 46 || byte == 95
                  }) else { return false }
            return seen.insert(ref).inserted
        }
    }

    // fiveInput may fall back to the display city's weather. Keep a matching
    // day's already-adjusted temperatures, never apply the personal shift twice.
    static func datedInput(_ base: FiveInput) -> FiveInput {
        var input = base
        if base.dateKey.isEmpty || base.city.forDate != base.dateKey || base.city.isUnknown {
            input.city = .unknown
            input.acc?.sunny = false
            input.acc?.warmest = nil
        } else if let humidity = input.city.humidity, !(0...100).contains(humidity) {
            // Match the shadow adapter before TravelAdvisor computes legacy penalties.
            input.city.humidity = nil
        }
        input.ctx.coldest = input.city.isUnknown ? nil : input.city.coldest
        return input
    }

    @MainActor
    static func compare(
        legacy: @MainActor @Sendable () async -> Self,
        shadow: @MainActor @Sendable () async throws -> Self,
        showLegacy: @MainActor @Sendable (Self) -> Void,
        showShadow: @MainActor @Sendable (Self) -> Void
    ) async {
        guard !Task.isCancelled else { return }
        // Start the detached legacy work before yielding the main actor to shadow.
        // Each side publishes independently, within the lifetime of the view task.
        @MainActor func runShadow() async {
            guard !Task.isCancelled else { return }
            let result: Self
            do {
                result = try await shadow()
            } catch {
                result = Self(looks: [], emptyMessage: "新引擎计算失败，可返回后重新打开。")
            }
            guard !Task.isCancelled else { return }
            showShadow(result)
        }
        async let pending: Void = runShadow()
        let old = await legacy()
        guard !Task.isCancelled else { return }
        showLegacy(old)
        await pending
    }

    struct Look {
        let ids: [String]
        let reasons: [String]
        let score: Double?
        enum Variant { case sameFoundation, similar, materialOnly }
        var variant: Variant?

        init(ids: [String], reasons: [String], score: Double? = nil) {
            self.ids = ids
            self.reasons = reasons
            self.score = score
        }

        func title(number: Int, shoeIDs: Set<String>) -> String {
            let base = shoeIDs.isDisjoint(with: ids) ? "第 \(number) 组 · 部分搭配 · 未含鞋" : "第 \(number) 套"
            switch variant {
            case .sameFoundation: return base + " · 主体未变，仅调整鞋包或配饰"
            case .materialOnly: return base + " · 造型相近，主要差在面料"
            case .similar: return base + " · 主件已换，造型差异未确认"
            case nil: return base
            }
        }
    }
    let looks: [Look]
    let emptyMessage: String

    // Compare only fully identifiable looks. A missing old ID could be a
    // removed layer, so it cannot establish a shoes/accessories-only change.
    func markingVariants(of input: FiveInput) -> Self {
        guard !input.excluding.isEmpty, !looks.isEmpty else { return self }
        let relevant = Set(input.excluding.flatMap { $0 } + looks.flatMap(\.ids))
        let garments = Dictionary(grouping: input.items.filter { relevant.contains($0.id) }, by: \.id)
            .compactMapValues { items -> StylingGarment? in
                guard items.count == 1 else { return nil }
                return LegacyItemAdapter.project(items[0])
            }
        let identity = StylingClothingIdentity(rolesByID: garments.mapValues(\.role))
        let ranker = StylingCandidateRanker(garmentsByID: garments)
        let skipped = Set(input.excluding.compactMap { identity.clothing($0) })
        let prior = skipped.map { Array($0) }
        return Self(looks: looks.map { look in
            guard let body = identity.clothing(look.ids) else { return look }
            var card = look
            if skipped.contains(body) {
                card.variant = .sameFoundation
            } else {
                switch ranker.difference(from: prior, to: look.ids) {
                case .none: card.variant = .similar
                case .materialOnly: card.variant = .materialOnly
                case .other: break
                }
            }
            return card
        }, emptyMessage: emptyMessage)
    }

    // Saved ranges describe a usual trip, not measured outdoor exposure.
    static func trip(_ base: FiveInput, mode: String?, length: String?, outdoor: String?) -> TravelAdvisor.Context {
        TravelAdvisor.Context(
            mode: mode.flatMap { TravelAdvisor.modes.contains($0) ? $0 : nil },
            length: length.flatMap { base.occasion == .commute && TravelAdvisor.lengths.contains($0) ? $0 : nil },
            outdoor: outdoor.flatMap { base.occasion == .commute && TravelAdvisor.outdoors.contains($0) ? $0 : nil },
            humidity: base.city.humidity, sky: base.city.sky, warmest: base.city.warmest
        )
    }

    static func sceneInput(_ base: FiveInput, mode: String?, length: String? = nil, outdoor: String? = nil) -> FiveInput {
        sceneInput(base, travel: trip(base, mode: mode, length: length, outdoor: outdoor))
    }

    static func sceneInput(_ base: FiveInput, travel: TravelAdvisor.Context,
                           fallbackOccasion: Occasion? = nil) -> FiveInput {
        var input = base
        // applyV11 fills missing plan text from today's saved brief. Its label
        // must not override a different scene selected for this preview.
        if let fallbackOccasion, fallbackOccasion != base.occasion {
            input.occasionText = nil
        }
        // Match SofuStore.itemsById and the preview labels before filtering for
        // availability, so a duplicate cannot supply another item's travel penalty.
        var seen = Set<String>()
        input.items = base.items.filter { seen.insert($0.id).inserted }
        input.commuteMode = travel.mode
        for (id, penalty) in TravelAdvisor.penalties(input.items.filter(\.inRecPool), travel) {
            input.wornPenalty[id, default: 0] += penalty
        }
        return input
    }

    // V10 uses wornPenalty for ordering. Both previews can show this advice
    // without modifying the shadow engine's score or assuming time spent walking.
    func withTripAdvice(_ travel: TravelAdvisor.Context, items: [Item]) -> Self {
        guard travel.muchWalking, !travel.bike else { return self }
        let heels = Set(items.filter { $0.inRecPool && TravelAdvisor.isHeel($0) }.map(\.id))
        let note = "按已保存的行程，如果要走较多路，高跟鞋可能累脚，可以备双平底鞋。"
        return Self(looks: looks.map { look in
            guard !heels.isDisjoint(with: look.ids) else { return look }
            return Look(ids: look.ids, reasons: Array(look.reasons.prefix(1)) + [note], score: look.score)
        }, emptyMessage: emptyMessage)
    }

    // Only accept tags from the active form's selectable anchors. FiveInput.styleGroup
    // can also come from parsed text and cannot establish a deliberate selection.
    struct FormStyle {
        let label: String
        let principleIDs: Set<String>

        init?(_ selection: String?, choices: [(id: String, tags: [String])]) {
            guard let selection, !selection.isEmpty else { return nil }
            let ids = Set(choices.filter { $0.tags.contains(selection) }.map(\.id))
            guard !ids.isEmpty else { return nil }
            label = selection
            principleIDs = ids
        }
    }

    static func shadow(_ result: StylingEngineResult, formStyle: FormStyle? = nil, noGuidance: Bool = false,
                       trip: (context: TravelAdvisor.Context, items: [Item])? = nil) -> Self {
        let looks = result.candidates.prefix(3).map { candidate -> Look in
            let evaluation = result.evaluations.first { $0.candidateID == candidate.id }
            let layeredCold = candidate.generationSource == "wardrobe_layered" &&
                evaluation?.findings.contains { $0.code == "below_comfort_temperature" } == true
            let weatherLimit = evaluation?.dimensionScores.first {
                $0.dimension == .lifestyleFit && (layeredCold || $0.score < StylingRuleEvaluator.weatherBaseline)
            }
            // The weather explanation below already names each affected item.
            // Keep fit findings together on the line travel advice cannot replace.
            var fitWarnings: [String] = []
            var reasons: [String] = []
            for finding in evaluation?.findings ?? [] where finding.severity == .soft || finding.code == "reported_large_fit" {
                switch finding.code {
                case "check_tight_fit_comfort", "reported_large_fit":
                    fitWarnings.append(finding.message)
                case "below_comfort_temperature", "above_comfort_temperature":
                    if weatherLimit?.explanation.isEmpty != false { reasons.append(finding.message) }
                default:
                    reasons.append(finding.message)
                }
            }
            // A bottom and an outer layer can both carry the same mobility reminder.
            let limitation = evaluation?.dimensionScores.first {
                $0.dimension == .practicality && $0.score < StylingRuleEvaluator.practicalityBaseline
            }
            let mobility = limitation?.explanation ?? evaluation?.findings.first { $0.code == "check_mobility_and_hem_safety" }?.message
            if let mobility { reasons.append(mobility) }
            if !noGuidance, let technique = evaluation?.revisionSuggestions.first(where: { $0.hasPrefix("可选") }) {
                reasons.append(technique)
            }
            if let dimension = result.explanationDimension,
               let basis = evaluation?.dimensionScores.first(where: { $0.dimension == dimension }),
               !basis.explanation.isEmpty {
                reasons.removeAll { $0 == basis.explanation }
                reasons.insert(basis.explanation, at: 0)
            } else if let harmony = evaluation?.dimensionScores.first(where: { $0.dimension == .visualHarmony }),
               !harmony.explanation.isEmpty {
                reasons.append(harmony.explanation)
            }
            if !fitWarnings.isEmpty {
                reasons.insert(fitWarnings.joined(separator: " "), at: 0)
            }
            // The generator has not evaluated weather. Do not claim contextual
            // suitability alongside an actual weather limitation.
            let heavy = trip.flatMap { trip in
                trip.context.muggy ? trip.items.compactMap { item -> String? in
                    guard item.slot != .acc, candidate.garmentIDs.contains(item.id),
                          TravelAdvisor.isHeavy(item) else { return nil }
                    return "【\(item.name)】"
                } : nil
            } ?? []
            if !heavy.isEmpty {
                let note = "闷热潮湿，\(heavy.joined(separator: "、"))偏厚，穿着可能会热。"
                // Only discard the neutral weather basis. Keep the first soft
                // finding beside the warning before walking advice takes line two.
                if result.explanationDimension == .lifestyleFit, weatherLimit == nil,
                   let basis = evaluation?.dimensionScores.first(where: { $0.dimension == .lifestyleFit }),
                   !basis.explanation.isEmpty, let index = reasons.firstIndex(of: basis.explanation) {
                    reasons.remove(at: index)
                }
                if reasons.isEmpty {
                    reasons.append(note)
                } else {
                    reasons[0] += " " + note
                }
            } else if weatherLimit == nil, !noGuidance, !candidate.transformations.isEmpty,
                      !candidate.explanation.isEmpty {
                reasons.append(candidate.explanation)
            }
            // Travel advice can replace the second line. Preserve evaluated weather
            // limitations on the first, even when optional guidance is disabled.
            if let fit = weatherLimit, !fit.explanation.isEmpty,
               reasons.first != fit.explanation {
                reasons.removeAll { $0 == fit.explanation }
                if reasons.isEmpty { reasons.append(fit.explanation) } else { reasons[0] += " " + fit.explanation }
            }
            // Multiple comfort findings can push the cycling check past the two visible lines.
            if let mobility, !reasons.prefix(2).contains(where: { $0.contains(mobility) }) {
                reasons[0] += " " + mobility
            }
            if let scene = evaluation?.dimensionScores.first(where: { $0.dimension == .occasionFit }),
               let id = scene.occasionGarmentID, candidate.garmentIDs.contains(id),
               !reasons.contains(where: { $0.contains(scene.explanation) }) {
                if reasons.isEmpty { reasons.append(scene.explanation) } else { reasons[0] += " " + scene.explanation }
            }
            if let formStyle, !formStyle.principleIDs.isDisjoint(with: candidate.principleIDs) {
                let note = "这套参考的风格包含当前表单里的「\(formStyle.label)」。"
                // Preserve existing advice, including mobility and travel reminders.
                if reasons.isEmpty { reasons.append(note) } else { reasons[0] += " " + note }
            }
            if let evidence = evaluation?.dimensionScores.first(where: { $0.dimension == .proportion }),
               evidence.explanation == StylingRuleEvaluator.measuredHigherWaistReason,
               !reasons.prefix(2).contains(evidence.explanation) {
                // Keep the concrete personalized reason on screen even when travel advice takes line two.
                if reasons.isEmpty { reasons.append(evidence.explanation) } else { reasons[0] += " " + evidence.explanation }
            }
            if let style = evaluation?.dimensionScores.first(where: { $0.dimension == .personalStyle }),
               style.matchedStyleGarmentID != nil || style.matchedColorGarmentID != nil || style.matchedFitGarmentID != nil || style.matchedMaterialGarmentID != nil,
               [style.matchedStyleGarmentID, style.matchedColorGarmentID, style.matchedFitGarmentID, style.matchedMaterialGarmentID].compactMap({ $0 })
                   .allSatisfy({ candidate.garmentIDs.contains($0) }),
               !reasons.contains(where: { $0.contains(style.explanation) }) {
                // Do not displace practical warnings or the measured proportion cue.
                if reasons.isEmpty { reasons.append(style.explanation) } else { reasons[0] += " " + style.explanation }
            }
            // Show scored material evidence only in a free line, after practical warnings.
            if reasons.count < 2,
               let material = evaluation?.dimensionScores.first(where: { $0.dimension == .materialHarmony }),
               !material.explanation.isEmpty, material.explanation != StylingRuleEvaluator.unknownMaterialReason,
               !reasons.contains(where: { $0.contains(material.explanation) }) {
                reasons.append(material.explanation)
            }
            if candidate.generationSource == "wardrobe_layered", !reasons.contains(candidate.explanation) {
                if reasons.isEmpty { reasons.append(candidate.explanation) }
                else { reasons[0] += " " + candidate.explanation }
            }
            return Look(ids: candidate.garmentIDs, reasons: Array(reasons.prefix(2)), score: evaluation?.weightedScore)
        }
        return Self(looks: looks, emptyMessage: result.diagnostics.first(where: { !$0.isEmpty })
                    ?? "新引擎没有返回可展示的搭配。")
    }
}
#endif
