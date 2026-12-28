import Foundation
import UIKit

/// 10.0：明日两步方案、按需试穿、今日小贴士、固化写入。
extension SofuStore {

    static func occasion(forPurpose purpose: String) -> Occasion {
        switch purpose {
        case "约会": return .date
        case "面试": return .interview
        case "见客户": return .client
        case "商务", "商务正装": return .business
        case "聚会", "出街聚会": return .party
        case "婚礼": return .wedding
        case "日常休闲", "运动", "休闲", "逛街", "旅行": return .casual
        default: return .commute
        }
    }

    /// 明日模式可选的特别想穿单品：上衣/下装/连衣裙/外套，排除洗护中。
    var tomorrowLockCandidates: [Item] {
        owned.filter { $0.inRecPool && ($0.slot == .top || $0.slot == .bottom || $0.slot == .outer || $0.isOnePiece) }
    }

    /// 旧入口保留：明日方案 = 按条件生成明天的 2 套。
    @discardableResult
    func generateTomorrow() async -> String? {
        await generateDress(auto: false, key: DateKey.string(DateKey.tomorrow))
    }

    /// 「随便搭」的默认场合：工作日通勤，周末休闲。
    static func autoOccasion(for key: String) -> Occasion {
        let wd = Calendar.current.component(.weekday, from: DateKey.date(key) ?? .now)
        return wd == 1 || wd == 7 ? .casual : .commute
    }

    /// 任务三：首页两个按钮。auto=false「帮我搭配」按目的/风格/核心单品硬约束；auto=true「随便搭」只看天气和画像。
    /// 都给 2 套来自不同锚点的无图方案，立刻存档，不调用生图。返回给用户看的提示（出错或只凑出 1 套时）。
    @discardableResult
    func generateDress(auto: Bool, key: String? = nil, relax: Bool = false, daily: Bool = false, intents: [DayIntent] = []) async -> String? {
        let key = key ?? displayKey
        // 12-13：daily = 每日自动推荐，语义同随便搭，只存 1 套、不调 AI、不画图。
        let auto = auto || daily
        releaseWashed()
        ensurePlan(for: key)
        guard var plan = state.plans[key], !plan.worn else { return "这天已经记为穿过了，不能再改。" }
        let before = plan
        // 复查（12-12）：去哪/风格/单品是“或”关系，任一项可以不选。没选去哪时按工作日通勤、周末休闲。
        let purposeSel = auto ? nil : state.tomorrowPurpose
        let style = auto || relax ? nil : state.tomorrowStyle
        // 12-13：只选了风格、没选去哪时，场合取这个风格的锚点对得上的（优先工作日通勤/周末休闲）。
        let defaultOcc = Self.autoOccasion(for: key)
        // 12-13 三改：只在衣橱能搭出来的锚点里定场合，避免定到一个这个风格搭不出来的场合。
        let styleOcc: Occasion? = (purposeSel == nil && !auto) ? state.tomorrowStyle.map { s in
            let ok = self.buildableStyles(for: key, group: s).ok.filter { $0.inStyleGroup(s) }
            return DressChain.occasion(forStyle: s, preferred: defaultOcc,
                                       anchors: ok.isEmpty ? AnchorLibrary.current() : ok, isMale: self.isMale)
        } : nil
        let occasion = purposeSel.map { Self.occasion(forPurpose: $0) } ?? styleOcc ?? defaultOcc
        let purpose = purposeSel ?? occasion.rawValue
        let lockedId = auto ? nil : state.tomorrowLockedId
        let source = daily ? "daily" : (auto ? "auto" : "tomorrow")
        // 锁定单品不适合目的：直接告诉用户，不默默换掉（温度不合适只提醒，照样用）
        if let lockedId, let locked = itemsById[lockedId] {
            if locked.isUnderlayerOnly { return "「\(locked.name)」仅作贴身内衣，请重新选择锁定单品。" }
            let rule = OccasionBook.rule(occasion)
            let city = weather(on: key) ?? displayCity
            if let why = FivePipeline.reject(locked, rule: rule, city: city) {
                if why.contains("场景禁止") || why.contains("不够正式") || why == "洗护中" {
                    return "「\(locked.name)」不适合「\(purpose)」：\(why)。换一件再生成。"
                }
            }
        }
        // 同条件再生成 = 整套重来，计疲劳
        let redo = plan.source == source && plan.occasion == occasion && plan.lockedItemId == lockedId &&
            state.choiceSets[curationKey(plan)] != nil
        plan.occasion = occasion
        // 12-13 四改：运动/逛街/旅行写进安排文字，帽子和墨镜规则在这几个场景更积极。
        plan.occasionText = ["运动", "逛街", "旅行"].contains(purpose) ? purpose : nil
        plan.intent = auto ? nil : intents.first
        plan.lockedItemId = lockedId
        plan.favoriteItemId = lockedId
        plan.source = source
        plan.picked = false
        plan.overrides = [:]
        #if DEBUG
        if !auto && Self.homePreflightEnabled {
            guard intents.count <= 1, !relax else {
                return "新版验收暂支持一个目的，不能放宽风格。"
            }
            return await previewHome(plan, previous: before, redo: redo, style: style)
        }
        #endif
        if redo { noteRedo(key) }
        state.plans[key] = plan

        await AnchorLibrary.refreshIfNeeded()
        let ctx = sixContext(occasion: occasion, intent: plan.intent)
        // 复查修复（12-12）：再点生成必须换新。排除今天生成过的整套（只留主件 id）并推进轮换盐；
        // 最近 14 天的整套不重样，单件按最近穿的降权。
        let mainIds: ([String]) -> [String] = { ids in
            ids.filter { id in self.itemsById[id].map { !Jewelry.isDecided($0) } ?? true }
        }
        var exclSoft: [[String]] = []
        for s in (plan.genSets ?? []) + (state.choiceSets[curationKey(plan)] ?? []).map({ mainIds($0.ids) }) {
            let ss = s.sorted()
            if !ss.isEmpty, !exclSoft.contains(ss) { exclSoft.append(ss) }
        }
        let (recentSets, wornPen) = wearInputs(key: key)
        var input = FiveInput(items: state.items, occasion: occasion, intent: plan.intent,
                              city: weather(on: key) ?? displayCity, ctx: ctx,
                              anchors: AnchorLibrary.current(), dateKey: key,
                              excluding: Set(exclSoft), isMale: isMale,
                              styleGroup: style, lockedItemId: lockedId)
        input.secondaryIntents = auto ? [] : Array(intents.dropFirst())
        applyV11(&input, plan: plan)
        input.salt = exclSoft.count
        input.recentOutfits = recentSets
        // 12-13：出行因素只调排序（进单品罚分），不越过场合和 75 分门槛。
        let travelCtx = TravelAdvisor.Context(mode: state.commuteMode, length: state.commuteLength, outdoor: state.outdoorTime,
                                              humidity: input.city.humidity, sky: input.city.sky, warmest: input.city.warmest)
        var pen = wornPen
        for (id, p) in TravelAdvisor.penalties(state.items.filter { $0.inRecPool }, travelCtx) { pen[id, default: 0] += p }
        input.wornPenalty = pen
        if auto {
            // 随便搭：不带任何风格约束（包括以前今日输入框留下的）
            input.styleGroup = nil
            input.acc = accContext(occasion: occasion, intent: nil, styleGroup: nil,
                                   text: input.occasionText ?? "", dateKey: key, city: input.city)
        }
        let runInput = input

        // Shadow-only migration: the legacy pipeline remains the source of the visible result.
        // Run StylingCore against the exact same daily input and user profile in the background.
        let shadowProfile = state.profile
        let shadowDNA = personalDNA
        let shadowTaste = effectiveTaste
        let shadowTrack = styleTracks?.track(for: key)
        let shadowBoundaries = state.userStyleBoundaries
        let shadowCommuteMode = state.commuteMode
        let shadowCommuteLength = state.commuteLength
        let shadowOutdoorTime = state.outdoorTime
        let shadowTask = Task(priority: .utility) {
            try? await LegacyStylingShadowRunner().run(
                input: runInput,
                profile: shadowProfile,
                styleTrack: shadowTrack,
                dna: shadowDNA,
                taste: shadowTaste,
                explicitStyleBoundaries: shadowBoundaries,
                commuteMode: shadowCommuteMode,
                commuteLength: shadowCommuteLength,
                outdoorTime: shadowOutdoorTime,
                requestedLookCount: 3
            )
        }

        // 凑不够两套时，run 内部先走“保目的 + 加风格元素”的兜底。
        var run = await Task.detached(priority: .userInitiated) { FivePipeline.run(runInput) }.value
        let legacyShadowSignatures = Set(run.looks.map { $0.ids.joined(separator: "|") })
        Task(priority: .utility) {
            guard let shadow = await shadowTask.value else { return }
            let newSignatures = Set(shadow.candidates.map(\.signature))
            let overlap = legacyShadowSignatures.intersection(newSignatures).count
            let report = "styling_core_shadow legacy=\(legacyShadowSignatures.count) new=\(newSignatures.count) overlap=\(overlap) eligible=\(shadow.evaluations.filter(\.isEligible).count) directions=\(Set(shadow.candidates.map(\.styleDirection)).count) diagnostics=\(shadow.diagnostics.count)"
            #if DEBUG
            print(report)
            #endif
        }
        // 12-13：搭配一律走锚点。一套锚点搭配都没有时，才用无锚点自由拼接当最后手段（卡片如实写）。
        let bestMatch = run.looks.filter { $0.anchor != nil }.map(\.match).max() ?? 0
        let hasAnchorLook = run.looks.contains { $0.anchor != nil }
        var freeMode = false
        var freeBelow = false
        var free: [FiveLook] = []
        if !hasAnchorLook {
            free = await Task.detached(priority: .userInitiated) { FreeCombinator.combine(runInput) }.value
        }
        if let top = free.first {
            let below = top.result.total < FivePipeline.bar
            freeBelow = below
            // 12-13 五改：不到 75 分也直接给基础款并如实标注，不再弹窗挡着不给（永不 0 套）。
            // before 仍保留在手边：之后若这套被指出问题可回滚。
            _ = before
            freeMode = true
            run = FiveRun(looks: free, belowBar: below,
                          log: run.log + ["⑦ 锚点最高匹配度 \(Int(bestMatch * 100))%，走无锚点自由拼接：" + free.map { "\($0.result.points) 分" }.joined(separator: "，")])
        } else if run.looks.isEmpty {
            // 锚点和自由拼接都为空：旧排序器候选按六维兜底（无锚点，卡片上如实写）
            let map = itemsById
            var outfits = stylist.rank(occasion, limit: 30, excluding: exclSoft).map { $0.itemIds.compactMap { map[$0] } }
            if let lockedId, let locked = map[lockedId] {
                outfits = outfits.map { o in
                    if o.contains(where: { $0.id == lockedId }) { return o }
                    let drop: Set<Slot> = locked.isOnePiece ? [.top, .bottom] : [locked.slot]
                    var rest = o.filter { !drop.contains($0.slot) && !(locked.slot != .outer && $0.isOnePiece) }
                    rest.append(locked)
                    return rest
                }
            }
            let fb = FivePipeline.scoreFallback(outfits, ctx: runInput.ctx, input: runInput)
            run = run.looks.isEmpty ? FivePipeline.fillToTwo(FiveRun(looks: [], belowBar: fb.belowBar, log: run.log + fb.log), fallback: fb.looks, lockedId: lockedId)
                                    : FivePipeline.fillToTwo(run, fallback: fb.looks, lockedId: lockedId)
        } else {
            // 锚点只出 1 套就给 1 套，不拿衣服随便凑第二套。
            run = FivePipeline.fillToTwo(run, fallback: [], lockedId: lockedId)
        }
        if daily, run.looks.count > 1 { run.looks = [run.looks[0]] }
        guard !run.looks.isEmpty else { return "衣橱里凑不出成套的搭配，添几件单品再试试。" }
        lastFiveLog = run.log

        var reasons = run.looks.map { FivePipeline.ruleReason($0, belowBar: run.belowBar) }
        var byAI = false
        if state.curatorConsent == true, !daily {
            do {
                let ai = try await AnchorReasoner.write(run.looks, intent: plan.intent, occasion: purpose, actionId: UUID().uuidString)
                reasons = zip(ai, zip(reasons, run.looks)).map { a, rl in
                    a.isEmpty ? rl.0 : AccessoryMount.sanitize(a, wardrobe: rl.1.items, anchorItems: rl.1.anchor?.items, fallback: rl.0)
                }
                byAI = true
            } catch {
                #if DEBUG
                print("dress_reason_failed \(error.localizedDescription)")
                #endif
            }
        }
        let key2 = curationKey(plan)
        let curations = run.looks.enumerated().map { i, l -> Curation in
            var reason = reasons.indices.contains(i) ? reasons[i] : FivePipeline.ruleReason(l, belowBar: run.belowBar)
            if let note = l.pack?.relaxNote, !reason.contains(note) { reason = note + reason }
            if let note = l.pack?.degradeNote, !reason.contains(note) { reason = note + reason }
            if let subs = l.pack?.subs { for s in subs where !reason.contains(s) { reason = s + reason } }
            if freeMode, freeBelow, !reason.contains("基础款") {
                reason = "为你推荐了基础款（匹配度较低，也可以换个场景或放宽风格再试）。" + reason
            }
            if freeMode, !reason.contains(FreeCombinator.note) { reason = FreeCombinator.note + reason }
            if !freeMode, l.anchor == nil, run.looks.contains(where: { $0.anchor != nil }) {
                reason = "这套没有对得上的灵感锚点，是从你衣橱的高分组合里挑的、和另一套拉开差别的一套。" + reason
            }
            var c = Curation(ids: l.items.map(\.id), reason: reason,
                             finishing: FinishingAdvisor.rules(outfit: l.items, occasion: occasion, profile: state.profile, look: nil),
                             byAI: byAI)
            c.anchorId = l.anchor?.id; c.anchorStyle = l.anchor?.style
            c.sixTotal = l.result.total; c.gapAdvice = nil; c.styleRelaxed = !auto && (l.styleRelaxed || run.styleRelaxed)
            var pack = l.pack ?? AccPack()
            pack.travel = TravelAdvisor.line(travelCtx, outfit: l.items)
            c.pack = (l.pack == nil && pack.travel == nil) ? nil : pack
            return c
        }
        state.choiceSets[key2] = Array(curations.prefix(daily ? 1 : 2))
        if var p2 = state.plans[key] {
            p2.baseItemIds = curations[0].ids
            p2.picked = false
            p2.solid = true
            p2.source = source
            p2.lockedItemId = lockedId
            p2.gapAdvice = nil
            p2.pack = curations[0].pack
            p2.styleRelaxed = curations[0].styleRelaxed
            var hist = (p2.genSets ?? []) + curations.map { mainIds($0.ids).sorted() }
            var seenSets = Set<[String]>()
            hist = hist.filter { seenSets.insert($0).inserted }
            p2.genSets = Array(hist.suffix(20))
            state.plans[key] = p2
        }
        logWrite("\(source) \(key) \(curations.map { $0.ids.joined(separator: "+") }.joined(separator: " / "))")
        if !daily, curations.count < 2 { return "按锚点只搭出 1 套（不拿衣服随便凑第二套），多添几件上衣或下装就能有两套可选。" }
        return nil
    }

    #if DEBUG
    static var homePreflightEnabled: Bool { ProcessInfo.processInfo.arguments.contains("-SofuHomePreflight") }

    /// Explicit simulator acceptance only. Prepare locally; never publish a partial plan on failure.
    private func previewHome(_ draft: DayPlan, previous: DayPlan, redo: Bool, style: String? = nil) async -> String? {
        let day = draft.date
        let stale = "条件已变化，请重新开始搭配。"
        guard displayKey == day, state.plans[day] == previous, !previous.worn else { return stale }
        var next = draft
        var input = fiveInput(next)
        input.styleGroup = style ?? input.styleGroup
        // Same hard anchor pool as FivePipeline. Never relax a selected group in acceptance.
        if let group = input.styleGroup {
            let male = input.isMale
            input.anchors = input.anchors.filter { anchor in
                anchor.genderOK(male: male) && !anchor.isDetail && anchor.inStyleGroup(group) &&
                    anchor.scene.contains { AnchorRanker.occasions(for: $0).contains(next.occasion) }
            }
            guard !input.anchors.isEmpty else { return "当前场合没有匹配该风格的灵感，已保留原方案。" }
        }
        input.lockedItemId = next.lockedItemId
        if !state.personalization { input.styleTrack = nil }
        if weather(on: day) == nil && day != todayKey { input.city = .unknown }
        next.occasionText = input.occasionText
        input.intent = next.effectiveIntent
        let key = curationKey(next)
        let previousSets = (next.genSets ?? []) + (state.choiceSets[key] ?? []).map { $0.ids }
        input.excluding.formUnion(previousSets.map { $0.sorted() })
        // Store clears memoized values on every AppState write, including a competing acceptance.
        let snapshot = memo("homePreflightRevision") { UUID() }
        do {
            var rows = try await LegacyStylingShadowRunner().preflight(
                plan: next, input: input, profile: state.profile, dna: personalDNA, taste: effectiveTaste,
                explicitStyleBoundaries: state.userStyleBoundaries, commuteMode: state.commuteMode,
                commuteLength: state.commuteLength, outdoorTime: state.outdoorTime)
            guard displayKey == day, state.plans[day] == previous,
                  snapshot == memo("homePreflightRevision", { UUID() }) else { return stale }
            if input.styleGroup != nil {
                // The generator can also explore personal directions with no matching principle.
                let allowed = Set(input.anchors.map(\.id))
                rows.removeAll { allowed.isDisjoint(with: $0.candidate.principleIDs) }
            }
            var cards = LegacyStylingShadowRunner.homeChoices(from: rows)
            guard let first = cards.first else { return "当前条件下没有新的完整搭配，已保留原方案。" }
            for i in cards.indices {
                if input.styleGroup != nil { cards[i].anchorStyle = rows[i].candidate.styleDirection }
                cards[i].finishing = FinishingAdvisor.rules(outfit: rows[i].items, occasion: next.occasion,
                                                          profile: state.profile, look: nil)
            }
            next.baseItemIds = first.ids
            next.solid = true
            next.pack = nil
            next.gapAdvice = nil
            next.styleRelaxed = nil
            next.genSets = Array((previousSets + cards.map { $0.ids.sorted() }).suffix(20))
            if redo { noteRedo(day) }
            state.choiceSets[key] = cards
            state.plans[day] = next
            logWrite("tomorrow \(day) \(cards.map { $0.ids.joined(separator: "+") }.joined(separator: " / "))")
            return nil
        } catch {
            return "新版搭配生成失败，已保留原方案，请重试。"
        }
    }
    #endif

    /// 近 14 天穿过的整套（罚分用）和单品降权/冷门加分。只算真正穿过或选定过的日子（只生成没穿的不算），
    /// 同一天穿着记录和存档合并，不重复扣。生成、局部重配共用。
    func wearInputs(key: String) -> (Set<[String]>, [String: Double]) {
        let mainIds: ([String]) -> [String] = { ids in
            ids.filter { id in self.itemsById[id].map { !Jewelry.isDecided($0) } ?? true }
        }
        let keyDate = DateKey.date(key) ?? .now
        let cutoffDay = DateKey.string(keyDate.addingTimeInterval(-14 * 86_400))
        var wornDays: [String: Set<String>] = [:]
        for (d, p) in state.plans where d >= cutoffDay && d < key && (p.worn || p.picked == true) && !p.baseItemIds.isEmpty {
            wornDays[d, default: []].formUnion(mainIds(p.baseItemIds))
        }
        for log in state.logs where log.date >= cutoffDay && log.date < key {
            wornDays[log.date, default: []].formUnion(mainIds(log.itemIds))
        }
        let pen = Self.wearAdjust(wornDays: wornDays, keyDate: keyDate, items: state.items.filter { $0.inRecPool },
                                  timesWorn: { self.timesWorn($0) }, lastWorn: { self.lastWorn($0) })
        var sets: Set<[String]> = []
        for (_, ids) in wornDays where !ids.isEmpty { sets.insert(ids.sorted()) }
        for sig in recentOutfitSignatures {
            let ids = mainIds(sig)
            if !ids.isEmpty { sets.insert(ids.sorted()) }
        }
        return (sets, pen)
    }

    /// 衣橱利用率：近 14 天穿过的单品降权（≤3 天 5 分、≤7 天 3.5、其余 2，封顶 8）；
    /// 久未穿的加分（从没穿过且入库满 7 天 2.5、超过 30 天没穿 2、15–30 天 1），用负值表示加分。
    /// 只调排序，75 分门槛和场合硬约束由管线保证（加分不会让低于门槛的变体压过过线的）。
    nonisolated static func wearAdjust(wornDays: [String: Set<String>], keyDate: Date, items: [Item],
                                       timesWorn: (String) -> Int, lastWorn: (String) -> String?) -> [String: Double] {
        var out: [String: Double] = [:]
        let cal = Calendar.current
        func days(_ d: String) -> Int { cal.dateComponents([.day], from: DateKey.date(d) ?? keyDate, to: keyDate).day ?? 0 }
        for (d, ids) in wornDays {
            let n = days(d)
            let w: Double = n <= 3 ? 5 : (n <= 7 ? 3.5 : 2)
            for id in ids { out[id] = min(8, (out[id] ?? 0) + w) }
        }
        for i in items where i.slot != .acc && out[i.id] == nil {
            if timesWorn(i.id) == 0 {
                let age = i.addedDate.map(days) ?? 30
                if age >= 7 { out[i.id] = -2.5 }
            } else if let last = lastWorn(i.id) {
                let n = days(last)
                if n > 30 { out[i.id] = -2 } else if n >= 15 { out[i.id] = -1 }
            }
        }
        return out
    }

    // MARK: Step 2 换单品（针对某套方案）

    func choiceSwapCandidates(choiceIndex: Int, slot: Slot) -> [Item] {
        guard let plan, choices.indices.contains(choiceIndex) else { return [] }
        if let lid = plan.lockedItemId, let locked = itemsById[lid], locked.slot == slot || (locked.isOnePiece && slot == .top) { return [] }
        let ids = choices[choiceIndex].ids
        let currentItems = ids.compactMap { itemsById[$0] }
        let current = currentItems.first { $0.slot == slot }
        let rule = OccasionBook.rule(plan.occasion)
        let ctx = sixContext(occasion: plan.occasion, intent: plan.effectiveIntent)
        return stylist.candidates(slot, rule: rule).filter { cand in
            guard cand.id != current?.id, cand.id != plan.lockedItemId else { return false }
            if slot == .top, cand.isOnePiece != (current?.isOnePiece ?? false) { return false }
            if slot == .bottom, let cur = current, Stylist.isSkirt(cand) != Stylist.isSkirt(cur) { return false }
            guard Self.usable(cand, skip: Set(v11.skipped[plan.date] ?? [])) else { return false }
            var trial = currentItems.filter { $0.id != current?.id && !Jewelry.isDecided($0) }
            trial.append(cand)
            return SixScore.score(trial, ctx).fail == nil
        }.prefix(3).map { $0 }
    }

    /// 换后重算分数/雷达/描述（规则），立刻存档。不调 AI、不生图。
    func applyChoiceSwap(choiceIndex: Int, slot: Slot, newId: String) {
        guard var plan = state.plans[displayKey], var sets = state.choiceSets[curationKey(plan)], sets.indices.contains(choiceIndex) else { return }
        var ids = sets[choiceIndex].ids
        let currentItems = ids.compactMap { itemsById[$0] }
        let current = currentItems.first { $0.slot == slot }
        if let current { ids.removeAll { $0 == current.id } }
        if !ids.contains(newId) { ids.append(newId) }
        let outfit0 = ids.compactMap { itemsById[$0] }.filter { !Jewelry.isDecided($0) }
        let ctx = sixContext(occasion: plan.occasion, intent: plan.effectiveIntent)
        guard SixScore.score(outfit0, ctx).fail == nil else { return }
        let anchor = sets[choiceIndex].anchorId.flatMap { id in AnchorLibrary.current().first { $0.id == id } }
        let oldPack = sets[choiceIndex].pack
        var (mounted, pack) = decorated(outfit0, plan: plan, anchor: anchor, styleRelaxed: oldPack?.relaxNote != nil)
        if oldPack?.hidden == true {
            mounted.removeAll { pack.accIds.contains($0.id) }
            pack.hidden = true
        }
        let r = SixScore.score(mounted, ctx)
        let old = sets[choiceIndex].ids
        var c = sets[choiceIndex]
        c.ids = mounted.map(\.id)
        c.sixTotal = r.total
        c.gapAdvice = nil
        c.pack = pack
        let look = FiveLook(anchor: anchor, items: mounted, result: r, mapping: [])
        c.reason = cleanReason(FivePipeline.ruleReason(look, belowBar: r.total <= FivePipeline.bar), fallback: "",
                               items: mounted, anchor: anchor, pack: pack)
        c.byAI = false
        sets[choiceIndex] = c
        state.choiceSets[curationKey(plan)] = sets
        if Set(plan.baseItemIds) == Set(old) || (plan.picked != true && choiceIndex == 0) {
            plan.baseItemIds = c.ids
            plan.pack = pack
        }
        if let cur = state.curations[curationKey(plan)], Set(cur.ids) == Set(old) { state.curations[curationKey(plan)] = c }
        plan.solid = true
        plan.gapAdvice = nil
        state.plans[displayKey] = plan
        logWrite("swap \(plan.date) slot=\(slot.rawValue) to=\(newId)")
    }

    /// 普通换一件（今日模式，作用在已选定的那套上）：走 overrides 后立刻存，并刷新雷达描述由界面重算。
    func swapToday(slot: Slot, to id: String) {
        swap(slot, to: id)
        if var p = state.plans[displayKey] { p.solid = true; p.source = "swap"; state.plans[displayKey] = p }
        logWrite("swap_today \(displayKey) slot=\(slot.rawValue) to=\(id)")
    }

    // MARK: Step 3 手动试穿（针对某套方案）

    func choiceTryOnKey(_ curation: Curation) -> String {
        tryOnKey(curation.ids, date: displayKey, choice: curation)
    }

    func choiceTryOnImage(_ curation: Curation) -> UIImage? {
        tryOnImage(choiceTryOnKey(curation))
    }

    /// 缓存中的候选必须仍能按原 ID 完整还原，不能用残缺清单试穿或学习。
    func liveChoiceItems(_ choice: Curation, index: Int, expected: DayPlan?) -> [Item]? {
        guard let plan, plan == expected, plan.date == displayKey, !plan.worn, plan.picked != true,
              choices.indices.contains(index), choices[index] == choice, !choice.ids.isEmpty else { return nil }
        if let locked = plan.lockedItemId, !choice.ids.contains(locked) { return nil }
        let skip = Set(v11.skipped[plan.date] ?? [])
        let map = itemsById
        let outfit = choice.ids.compactMap { map[$0] }
        guard outfit.count == choice.ids.count,
              outfit.allSatisfy({ Self.usable($0, skip: skip) }) else { return nil }
        return outfit
    }

    /// 返回值只表示仍可选定。正常出图失败时保留原来的选定、重试流程。
    func generateChoiceTryOn(_ curation: Curation, index: Int, expected: DayPlan?) async -> Bool {
        guard let expected, let outfit = liveChoiceItems(curation, index: index, expected: expected),
              state.portraitConsent == true else { return false }
        let profile = state.profile
        func current() -> Bool {
            state.portraitConsent == true && state.profile == profile &&
                liveChoiceItems(curation, index: index, expected: expected) == outfit
        }
        await generateTryOn(items: outfit, key: choiceTryOnKey(curation), occasion: expected.occasion,
                            pack: curation.pack, stillCurrent: current)
        guard current() else { return false }
        logWrite("tryon \(expected.date) \(curation.ids.sorted().joined(separator: ","))")
        return true
    }

    /// 发型/妆容特写手动入口
    func generateHairCloseup() async { await generateCloseup("hair") }
    func generateMakeupCloseup() async { await generateCloseup("makeup") }

    // MARK: 今日小贴士

    func dailyTip() -> DailyTip {
        DailyTip.pick(dateKey: todayKey, outfit: items(), trends: state.trends, male: isMale, occasion: plan?.occasion,
                      body: .init(sixContext(occasion: plan?.occasion ?? .casual, intent: nil), male: isMale))
    }
}
