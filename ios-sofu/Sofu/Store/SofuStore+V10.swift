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
        case "运动", "休闲", "逛街", "旅行": return .casual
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
    func generateDress(auto: Bool, key: String? = nil, relax: Bool = false, daily: Bool = false) async -> String? {
        let followsDisplay = key == nil || daily
        let key = key ?? displayKey
        // The Home picker changes independently of the saved DayPlan.
        let formLock = state.tomorrowLockedId
        // 12-13：daily = 每日自动推荐，语义同随便搭，只存 1 套、不调 AI、不画图。
        let auto = auto || daily
        releaseWashed()
        ensurePlan(for: key)
        guard var plan = state.plans[key], !plan.worn else { return "这天已经记为穿过了，不能再改。" }
        let before = plan
        let wardrobe = state.items
        let form = (state.tomorrowPurpose, state.tomorrowStyle)
        let commute = (state.commuteMode, state.commuteLength, state.outdoorTime)
        let forecast = weather(on: key) ?? .unknown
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
        let lockedId = auto ? nil : formLock
        let source = daily ? "daily" : (auto ? "auto" : "tomorrow")
        // 锁定单品不适合目的：直接告诉用户，不默默换掉（温度不合适只提醒，照样用）
        if let lockedId, let locked = itemsById[lockedId] {
            let rule = OccasionBook.rule(occasion)
            let city = weather(on: key) ?? .unknown
            if let why = FivePipeline.reject(locked, rule: rule, city: city) {
                if why.contains("场景禁止") || why.contains("不够正式") || why == "洗护中" {
                    return "「\(locked.name)」不适合「\(purpose)」：\(why)。换一件再生成。"
                }
            }
        }
        // 同条件再生成 = 整套重来，计疲劳
        if plan.source == source, plan.occasion == occasion, plan.lockedItemId == lockedId,
           state.choiceSets[curationKey(plan)] != nil {
            noteRedo(key)
        }
        plan.occasion = occasion
        // 12-13 四改：运动/逛街/旅行写进安排文字，帽子和墨镜规则在这几个场景更积极。
        plan.occasionText = ["运动", "逛街", "旅行"].contains(purpose) ? purpose : nil
        plan.intent = nil
        plan.lockedItemId = lockedId
        plan.favoriteItemId = lockedId
        plan.source = source
        plan.picked = false
        plan.overrides = [:]
        // Keep the draft local until a usable result is ready.

        await AnchorLibrary.refreshIfNeeded()
        let ctx = sixContext(occasion: occasion, intent: nil)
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
        var input = FiveInput(items: state.items, occasion: occasion, intent: nil,
                              city: weather(on: key) ?? .unknown, ctx: ctx,
                              anchors: AnchorLibrary.current(), dateKey: key,
                              excluding: Set(exclSoft), isMale: isMale,
                              styleGroup: style, lockedItemId: lockedId)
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
        // 凑不够两套时，run 内部先走“保目的 + 加风格元素”的兜底。
        var run = await Task.detached(priority: .userInitiated) { FivePipeline.run(runInput) }.value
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
                let ai = try await AnchorReasoner.write(run.looks, intent: nil, occasion: purpose, actionId: UUID().uuidString)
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
        // An explicit choice may have arrived while the old generator awaited its result.
        guard !Task.isCancelled, state.plans[key] == before,
              state.tomorrowLockedId == formLock, !followsDisplay || key == displayKey else { return "计划已更新或生成已取消，未替换搭配。" }
        let current = weather(on: key) ?? .unknown
        guard form == (state.tomorrowPurpose, state.tomorrowStyle),
              commute == (state.commuteMode, state.commuteLength, state.outdoorTime),
              (forecast.low, forecast.high, forecast.coldest, forecast.warmest, forecast.sky, forecast.humidity)
                == (current.low, current.high, current.coldest, current.warmest, current.sky, current.humidity),
              wardrobe == state.items || Self.matchesDisplayedPieces(state.items, wardrobe) else {
            return "搭配条件已变化，请重新生成。"
        }
        state.choiceSets[key2] = Array(curations.prefix(daily ? 1 : 2))
        plan.baseItemIds = curations[0].ids
        plan.picked = false
        plan.solid = true
        plan.source = source
        plan.lockedItemId = lockedId
        plan.gapAdvice = nil
        plan.pack = curations[0].pack
        plan.styleRelaxed = curations[0].styleRelaxed
        var hist = (plan.genSets ?? []) + curations.map { mainIds($0.ids).sorted() }
        var seenSets = Set<[String]>()
        hist = hist.filter { seenSets.insert($0).inserted }
        plan.genSets = Array(hist.suffix(20))
        state.plans[key] = plan
        logWrite("\(source) \(key) \(curations.map { $0.ids.joined(separator: "+") }.joined(separator: " / "))")
        if !daily, curations.count < 2 { return "按锚点只搭出 1 套（不拿衣服随便凑第二套），多添几件上衣或下装就能有两套可选。" }
        return nil
    }

    /// 选过的整套仍参与去重。只有穿着日志影响单品近期罚分。
    func wearInputs(key: String) -> (Set<[String]>, [String: Double]) {
        let mainIds: ([String]) -> [String] = { ids in
            ids.filter { id in self.itemsById[id].map { !Jewelry.isDecided($0) } ?? true }
        }
        let history = Self.wearAdjust(key: key, plans: state.plans, logs: state.logs,
                                      selections: v8.outfits, mainIds: mainIds)
        // 日志缺失不能证明当天没穿。当前没有逐日未穿证据，不给闲置加分。
        return (history.recentOutfits, history.recentPenalties)
    }

    nonisolated static func wearAdjust(key: String, plans: [String: DayPlan], logs: [WearLog],
                                       selections: [String: String] = [:],
                                       mainIds: ([String]) -> [String]) -> WearHistory {
        var history = WearHistory()
        guard let date = DateKey.date(key), DateKey.string(date) == key else { return history }
        let cutoff = DateKey.string(DateKey.add(-30, to: date))
        // Count civil dates even when yesterday began at 01:00 and today at 00:00.
        let calendar = Calendar(identifier: .gregorian)
        guard let planDay = calendar.ordinality(of: .day, in: .era, for: date) else { return history }
        func age(_ day: String) -> Int? {
            guard day >= cutoff, day < key, let value = DateKey.date(day),
                  DateKey.string(value) == day else { return nil }
            guard let priorDay = calendar.ordinality(of: .day, in: .era, for: value) else { return nil }
            return planDay - priorDay
        }
        for (day, plan) in plans where plan.worn || plan.picked == true {
            guard plan.date == day, let days = age(day) else { continue }
            // 原方案与换装后的日志可能不同，分别保留整套，不能拼成一套。
            history.record(.selected, ids: mainIds(plan.baseItemIds), daysAgo: days)
        }
        // Use the requested plan date for archived choices too. A later pick is
        // not a past outfit, and a pick alone is never evidence of wear.
        for (day, signature) in selections {
            guard let days = age(day), days <= 14 else { continue }
            let ids = signature.split(separator: ",").map(String.init)
            history.record(.selected, ids: mainIds(ids), daysAgo: days)
        }
        for log in logs {
            guard let days = age(log.date) else { continue }
            history.record(.worn, ids: mainIds(log.itemIds), daysAgo: days)
        }
        return history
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
        tryOnKey(curation.ids, date: displayKey)
    }

    func choiceTryOnImage(_ curation: Curation) -> UIImage? {
        tryOnImage(choiceTryOnKey(curation))
    }

    /// 只有点按钮才调。同一套已画过直接返回已有图（generateTryOn 内有守卫）。
    func generateChoiceTryOn(_ curation: Curation) async {
        guard let plan else { return }
        let outfit = curation.ids.compactMap { itemsById[$0] }
        await generateTryOn(items: outfit, key: choiceTryOnKey(curation), occasion: plan.occasion, pack: curation.pack)
        logWrite("tryon \(plan.date) \(curation.ids.sorted().joined(separator: ","))")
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
