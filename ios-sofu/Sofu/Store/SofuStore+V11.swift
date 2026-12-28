import Foundation

/// 11：配饰决策流接入、隐性状态、脏污值、即时替换、批量管理、冷启动、每周灵感卡、今日输入。
extension SofuStore {

    var v11: V11State {
        get { state.v11 ?? V11State() }
        set { state.v11 = newValue }
    }

    var isMale: Bool { state.profile.gender == "male" }

    /// 能进推荐的单品：已拥有、状态为干净（不在脏衣篓、洗护中、收纳）、当天没被跳过。
    func recPool(_ date: String) -> [Item] {
        let skip = Set(v11.skipped[date] ?? [])
        return state.items.filter {
            $0.inRecPool && $0.userDisliked != true && !skip.contains($0.id)
        }
    }

    static func usable(_ i: Item, skip: Set<String>) -> Bool {
        i.inRecPool && i.userDisliked != true && !skip.contains(i.id)
    }

    // MARK: 决策流输入

    func shifted(_ c: City, _ shift: Int) -> City {
        guard shift != 0, !c.isUnknown else { return c }
        var c = c
        c.low += shift; c.high += shift
        c.feelsLow = c.feelsLow.map { $0 + shift }
        c.feelsHigh = c.feelsHigh.map { $0 + shift }
        return c
    }

    func accContext(occasion: Occasion, intent: DayIntent?, styleGroup: String?, text: String,
                    dateKey: String, city: City) -> AccContext {
        let p = state.profile
        let night = ["晚上", "晚餐", "晚饭", "夜", "酒吧", "今晚"].contains(where: text.contains)
        let sunny = !city.isUnknown && !night && (city.sky.contains("晴") || city.sky.contains("多云"))
            && !["雨", "雪", "阴"].contains(where: city.sky.contains)
        return AccContext(occasion: occasion, intent: intent, styleGroup: styleGroup, text: text, male: isMale,
                          skin: p.skin, faceShape: p.faceShapeResolved, heightCm: p.height, sunny: sunny,
                          declines: v11.accDeclines[occasion.rawValue] ?? 0, seed: dateKey,
                          warmest: city.isUnknown ? nil : city.warmest)
    }

    /// 把 11 的隐性状态、今日输入和配饰决策上下文套进五步流程的输入。
    func applyV11(_ input: inout FiveInput, plan: DayPlan) {
        let s = v11
        let ti = s.todayInput[plan.date]
        let text = ti?.text ?? plan.occasionText ?? ""
        if let ti, ti.tempShift != 0 {
            input.city = shifted(input.city, ti.tempShift)
            input.ctx.coldest = input.city.isUnknown ? nil : input.city.coldest
        }
        if input.styleGroup == nil, let g = ti?.styleGroup { input.styleGroup = g }
        input.occasionText = plan.occasionText ?? (text.isEmpty ? nil : text)
        input.avoid = Set(s.skipped[plan.date] ?? [])
        input.fatigue = (s.fatigue[plan.date] ?? 0) >= 3
        input.sensitive = !isMale && PeriodStore.sensitive(on: plan.date)
        input.styleTrack = styleTracks?.track(for: plan.date)
        input.acc = accContext(occasion: plan.occasion, intent: input.intent, styleGroup: input.styleGroup,
                               text: text, dateKey: plan.date, city: input.city)
    }

    /// 主件定好后走一遍配饰决策流，返回带配饰的单品和这套的细节卡。
    func decorated(_ items: [Item], plan: DayPlan, anchor: InspirationAnchor? = nil,
                   styleRelaxed: Bool = false) -> (items: [Item], pack: AccPack) {
        let input = fiveInput(plan)
        let base = items.filter { !Jewelry.isDecided($0) }
        var look = FiveLook(anchor: anchor, items: base, result: SixScore.score(base, input.ctx), mapping: [])
        look.styleRelaxed = styleRelaxed
        let l = FivePipeline.decorate(look, pool: recPool(plan.date), input: input)
        return (l.items, l.pack ?? AccPack())
    }

    /// 推荐理由：先保留如实文案，再过“必须”和衣橱外单品名检查。
    func cleanReason(_ text: String, fallback: String, items: [Item], anchor: InspirationAnchor?, pack: AccPack?) -> String {
        var t = AccessoryMount.sanitize(text, wardrobe: items, anchorItems: anchor?.items, fallback: fallback)
        if let note = pack?.relaxNote, !t.contains(note) { t = note + t }
        return t
    }

    // MARK: 【ⓧ 不需要】

    func chooseSock(alternate: Bool, expected: AccPack, date: String) {
        guard date == displayKey, var plan = state.plans[date], !plan.worn,
              plan.pack == expected, expected.sockOptions.count == 2 else { return }
        let key = curationKey(plan)
        var pack = expected
        pack.alternateSock = alternate ? true : nil
        plan.pack = pack
        if state.curations[key]?.ids == plan.baseItemIds { state.curations[key]?.pack = pack }
        if let i = state.choiceSets[key]?.firstIndex(where: { $0.ids == plan.baseItemIds && $0.pack == expected }) {
            state.choiceSets[key]?[i].pack = pack
        }
        state.plans[date] = plan
        logWrite("sock \(date)")
    }

    /// 隐藏这套的配饰（存进存档），场景负反馈 +1。choiceIndex 为 nil 时作用在当天定下的那套上。
    func hideAccessories(choiceIndex: Int? = nil, only id: String? = nil, expected: AccPack? = nil) {
        guard var plan = state.plans[displayKey], !plan.worn else { return }
        let key = curationKey(plan)
        let protected = Set([plan.lockedItemId, plan.favoriteItemId].compactMap { $0 })
        func remove(from pack: inout AccPack) -> Set<String> {
            guard expected == nil || expected == pack else { return [] }
            let removed = Set(pack.accIds.filter { !protected.contains($0) && (id == nil || id == $0) })
            guard !removed.isEmpty else { return [] }
            pack.accIds.removeAll { removed.contains($0) }
            pack.accPrompts = pack.accPrompts?.filter { !removed.contains($0.key) }
            pack.hidden = pack.accIds.isEmpty
            pack.line = nil
            pack.note = nil
            return removed
        }
        var scene = plan.occasion.rawValue
        if let idx = choiceIndex {
            guard var sets = state.choiceSets[key], sets.indices.contains(idx), var pack = sets[idx].pack, pack.showsAccCard else { return }
            var c = sets[idx]
            let old = c.ids
            let removed = remove(from: &pack)
            guard !removed.isEmpty else { return }
            c.ids.removeAll { removed.contains($0) }
            c.pack = pack
            let r = SixScore.score(c.ids.compactMap { itemsById[$0] }, sixContext(occasion: plan.occasion, intent: plan.effectiveIntent))
            c.sixTotal = r.total
            sets[idx] = c
            state.choiceSets[key] = sets
            if Set(plan.baseItemIds) == Set(old) { plan.baseItemIds = c.ids; plan.pack = pack }
            if let cur = state.curations[key], Set(cur.ids) == Set(old) { state.curations[key] = c }
            scene = pack.scene ?? scene
        } else {
            guard var pack = plan.pack, pack.showsAccCard else { return }
            let old = plan.baseItemIds
            let removed = remove(from: &pack)
            guard !removed.isEmpty else { return }
            plan.baseItemIds.removeAll { removed.contains($0) }
            for (slot, id) in plan.overrides where removed.contains(id) { plan.overrides[slot] = nil }
            plan.pack = pack
            if var cur = state.curations[key], Set(cur.ids) == Set(old) {
                cur.ids = plan.baseItemIds; cur.pack = pack
                state.curations[key] = cur
            }
            if var sets = state.choiceSets[key], let i = sets.firstIndex(where: { Set($0.ids) == Set(old) }) {
                sets[i].ids = plan.baseItemIds; sets[i].pack = pack
                state.choiceSets[key] = sets
            }
            scene = pack.scene ?? scene
        }
        plan.solid = true
        state.plans[displayKey] = plan
        guard id == nil, protected.isDisjoint(with: expected?.accIds ?? []) else {
            logWrite("acc_edit \(plan.date)")
            return
        }
        var s = v11
        s.accDeclines[scene, default: 0] += 1
        v11 = s
        logWrite("acc_hidden \(plan.date) scene=\(scene) declines=\(s.accDeclines[scene] ?? 0)")
    }

    var accDeclineTotal: Int { v11.accDeclines.values.reduce(0, +) }

    func restoreAccDeclines() {
        var s = v11
        s.accDeclines = [:]
        v11 = s
    }

    // MARK: 疲劳

    /// 整套重来记一次；只保留最近几天。
    func noteRedo(_ date: String) {
        var s = v11
        s.fatigue[date, default: 0] += 1
        let cutoff = DateKey.string(Date.now.addingTimeInterval(-3 * 86_400))
        s.fatigue = s.fatigue.filter { $0.key >= cutoff }
        v11 = s
        #if DEBUG
        print("fatigue date=\(date) count=\(s.fatigue[date] ?? 0)")
        #endif
    }

    // MARK: 经期（只在本机）

    func setPeriod(start: Date, cycle: Int) {
        PeriodStore.start = DateKey.string(start)
        PeriodStore.cycle = cycle
    }

    func clearPeriod() { PeriodStore.clear() }

    // MARK: 脏污值

    /// 点“今天穿了”结算，撤销时按记下的加值减回。
    func settleDirt(_ key: String, plan: DayPlan, worn: Bool) {
        var s = v11
        if worn {
            let c = shifted(weather(on: key) ?? displayCity, 0)
            let text = s.todayInput[key]?.text ?? plan.occasionText ?? ""
            let add = DirtEngine.settle(items: items(plan), warmest: c.isUnknown ? nil : c.warmest,
                                        humidity: c.humidity, text: text)
            var applied: [String: Int] = [:]
            for (id, v) in add {
                guard let i = state.items.firstIndex(where: { $0.id == id }) else { continue }
                // A wear estimate must never take ownership of an existing manual care state.
                guard state.items[i].status == .clean else { continue }
                let old = state.items[i].dirt ?? 0
                let new = min(100, old + v)
                applied[id] = new - old
                state.items[i].dirt = new
                if new >= 100, state.items[i].status == .clean { state.items[i].status = .dirty }
            }
            s.dirtAdded[key] = applied
        } else if let add = s.dirtAdded[key] {
            for (id, v) in add {
                guard let i = state.items.firstIndex(where: { $0.id == id }) else { continue }
                let old = state.items[i].dirt ?? 0
                let new = max(0, old - v)
                state.items[i].dirt = new
                if old >= 100, new < 100, state.items[i].status == .dirty { state.items[i].status = .clean }
            }
            s.dirtAdded[key] = nil
        }
        let cutoff = DateKey.string(Date.now.addingTimeInterval(-14 * 86_400))
        s.dirtAdded = s.dirtAdded.filter { $0.key >= cutoff }
        v11 = s
    }

    /// 换季收纳：全部已收纳时再点一次取消。
    @discardableResult
    func toggleStowed(_ ids: [String]) -> Bool {
        let set = Set(ids)
        let all = state.items.filter { set.contains($0.id) }.allSatisfy { $0.stowed == true }
        for i in state.items.indices where set.contains(state.items[i].id) {
            state.items[i].stowed = all ? nil : true
        }
        return !all
    }

    // MARK: “···” 即时替换

    enum QuickAction { case hamper, skip }

    /// 同位置、同角色的替代品：复用“换一件”的候选和评分，不让整套不及格。
    func replacement(for item: Item, in outfit: [Item], plan: DayPlan) -> Item? {
        let rule = OccasionBook.rule(plan.occasion)
        let ctx = sixContext(occasion: plan.occasion, intent: plan.effectiveIntent)
        let skip = Set(v11.skipped[plan.date] ?? [])
        let base = outfit.filter { $0.id != item.id && !Jewelry.isDecided($0) }
        let inOutfit = Set(outfit.map(\.id))
        let cands = stylist.candidates(item.slot, rule: rule).filter { c in
            guard c.id != item.id, !inOutfit.contains(c.id), Self.usable(c, skip: skip) else { return false }
            switch item.slot {
            case .top: return c.isOnePiece == item.isOnePiece && Layering.level(c) == Layering.level(item)
            case .bottom: return Stylist.isSkirt(c) == Stylist.isSkirt(item)
            case .acc: return c.accKind == item.accKind
            default: return true
            }
        }
        let scored = cands
            .map { ($0, SixScore.score(base + [$0], ctx)) }
            .filter { $0.1.fail == nil }
        // 任务六：先在“颜色倾向相近（ΔE ≤ 30）且厚度相近”的里面挑；一件都没有，再用同位置能及格的。
        let close = scored.filter { Self.similar($0.0, to: item) }
        let tier = close.isEmpty ? scored : close
        return tier.max { a, b in
            let sa = a.1.total + Self.similarity(a.0, to: item) * 10
            let sb = b.1.total + Self.similarity(b.0, to: item) * 10
            return sa != sb ? sa < sb : a.0.id > b.0.id
        }?.0
    }

    static let similarColour = 30.0
    /// 厚度差：用暖度值（各位置量程不同，按位置给阈值）
    static func warmthGap(_ slot: Slot) -> Double {
        switch slot {
        case .outer: return 0.3
        case .top: return 0.2
        case .bottom: return 0.12
        default: return 0.1
        }
    }
    static func colourDelta(_ a: Item, _ b: Item) -> Double {
        ColorScience.ciede2000(ColorScience.lab(hex: a.color), ColorScience.lab(hex: b.color)).e00
    }
    /// 颜色倾向相近且厚度相近
    static func similar(_ c: Item, to item: Item) -> Bool {
        colourDelta(c, item) <= similarColour && abs(Warmth.value(c) - Warmth.value(item)) <= warmthGap(item.slot)
    }
    /// 0–1，越像越高：颜色占 0.6，厚度占 0.4
    static func similarity(_ c: Item, to item: Item) -> Double {
        let colour = max(0, 1 - colourDelta(c, item) / 60)
        let thick = max(0, 1 - abs(Warmth.value(c) - Warmth.value(item)) / (warmthGap(item.slot) * 3))
        return colour * 0.6 + thick * 0.4
    }

    /// 详情页【恢复推荐】：清掉“多次不想穿”，计数归零。
    func restoreRecommend(_ itemId: String) {
        if let idx = state.items.firstIndex(where: { $0.id == itemId }) { state.items[idx].userDisliked = nil }
        var s = v11
        s.skipCount[itemId] = nil
        v11 = s
    }

    static let noReplacement = "衣橱暂无合适替代品，请放宽条件或清洗后重试。"
    static let dislikeThreshold = 3

    /// 洗护/跳过后局部重配：其他单品不动，只换这一格；配饰重走决策流。返回轻提示。
    @discardableResult
    func quickReplace(_ itemId: String, action: QuickAction, choiceIndex: Int? = nil) -> String {
        let key = displayKey
        guard let item = itemsById[itemId] else { return "" }
        var newlyDisliked = false
        switch action {
        case .hamper:
            toHamper([itemId])
        case .skip:
            var s = v11
            var list = s.skipped[key] ?? []
            if !list.contains(itemId) {
                list.append(itemId)
                // temp_skip 累计：同一件同一天只计一次；≥3 次标记“多次不想穿”，以后不再推荐。
                let n = (s.skipCount[itemId] ?? 0) + 1
                s.skipCount[itemId] = n
                if n >= Self.dislikeThreshold, let idx = state.items.firstIndex(where: { $0.id == itemId }),
                   state.items[idx].userDisliked != true {
                    state.items[idx].userDisliked = true
                    newlyDisliked = true
                }
            }
            s.skipped[key] = list
            s.skipped = s.skipped.filter { $0.key >= todayKey }
            v11 = s
        }
        let tail = newlyDisliked ? "这件已经第 \(Self.dislikeThreshold) 次不想穿，以后不再推荐，可在单品详情里恢复。" : ""
        let done = action == .hamper ? "已丢进脏衣篓" : "好的，今天不穿它"
        guard var plan = state.plans[key] else { return done + (tail.isEmpty ? "" : "。" + tail) }
        guard !plan.worn else { return "\(done)。这套已经记为穿过，就不改了。" + tail }
        let ckey = curationKey(plan)

        // 作用在哪一套上
        let usingChoice: Int? = {
            guard let i = choiceIndex, let sets = state.choiceSets[ckey], sets.indices.contains(i) else { return nil }
            return i
        }()
        let outfit: [Item] = usingChoice.map { state.choiceSets[ckey]![$0].ids.compactMap { itemsById[$0] } } ?? items(plan)
        guard outfit.contains(where: { $0.id == itemId }) else { return done }
        let oldPack = usingChoice.flatMap { state.choiceSets[ckey]![$0].pack } ?? plan.pack
        let anchor = usingChoice.flatMap { state.choiceSets[ckey]![$0].anchorId }.flatMap { id in AnchorLibrary.current().first { $0.id == id } }

        var main = outfit.filter { !Jewelry.isDecided($0) }
        var message: String
        if Jewelry.isDecided(item) {
            message = "\(done)，这件配饰今天就先不搭了"
        } else if let rep = replacement(for: item, in: outfit, plan: plan) {
            main = main.map { $0.id == itemId ? rep : $0 }
            message = "已为你替换了一件【\(rep.name)】。"
        } else if item.slot == .top || item.slot == .bottom || item.isOnePiece {
            // 撑起整套的位置没有替代：整套重配，不计疲劳
            let rec = stylist.recommend(plan.occasion, excluding: plan.rejected ?? []).itemIds
            main = rec.compactMap { itemsById[$0] }.filter { Self.usable($0, skip: Set(v11.skipped[key] ?? [])) && !Jewelry.isDecided($0) }
            message = "衣橱暂无同类替代品，已为你重新搭了一套。"
            if main.isEmpty { return Self.noReplacement + tail }
        } else {
            main.removeAll { $0.id == itemId }
            message = Self.noReplacement
        }
        message += tail

        var (final, pack) = decorated(main, plan: plan, anchor: anchor, styleRelaxed: oldPack?.relaxNote != nil)
        if oldPack?.hidden == true {
            final.removeAll { pack.accIds.contains($0.id) }
            pack.hidden = true
        }
        let ids = final.map(\.id)
        let r = SixScore.score(final, sixContext(occasion: plan.occasion, intent: plan.effectiveIntent))

        if let i = usingChoice, var sets = state.choiceSets[ckey] {
            let old = sets[i].ids
            var c = sets[i]
            c.ids = ids; c.pack = pack; c.sixTotal = r.total; c.byAI = false
            let look = FiveLook(anchor: anchor, items: final, result: r, mapping: [])
            c.reason = cleanReason(FivePipeline.ruleReason(look, belowBar: r.total <= FivePipeline.bar),
                                   fallback: "", items: final, anchor: anchor, pack: pack)
            sets[i] = c
            state.choiceSets[ckey] = sets
            if Set(plan.baseItemIds) == Set(old) { plan.baseItemIds = ids; plan.pack = pack }
            if let cur = state.curations[ckey], Set(cur.ids) == Set(old) { state.curations[ckey] = c }
        } else {
            let old = plan.baseItemIds
            plan.baseItemIds = ids
            plan.overrides = [:]
            plan.pack = pack
            if var cur = state.curations[ckey], Set(cur.ids) == Set(old) || plan.picked == true {
                cur.ids = ids; cur.pack = pack; cur.sixTotal = r.total
                state.curations[ckey] = cur
            }
        }
        plan.solid = true
        state.plans[key] = plan
        logWrite("quick \(key) \(action == .hamper ? "hamper" : "skip")=\(itemId) -> \(ids.joined(separator: ","))")
        return message
    }

    // MARK: 冷启动

    var needsColdStart: Bool { state.onboarded && ColdStart.needed(owned) }

    /// 勾完模板：生成对应单品，立刻跑出第一套推荐（当天还没穿时才重来）。
    func addTemplates(_ options: [ColdStart.Option]) {
        guard !options.isEmpty else { return }
        state.items.append(contentsOf: options.map(ColdStart.item))
        let key = displayKey
        if let p = state.plans[key], !p.worn {
            let ck = curationKey(p)
            state.choiceSets[ck] = nil
            state.curations[ck] = nil
            state.plans[key] = nil
        }
        ensurePlan()
        logWrite("cold_start \(key) templates=\(options.map(\.id).joined(separator: ","))")
    }

    // MARK: 每周灵感卡

    /// 打开 App 时补跑：每周一次，用满 7 天且衣服 ≥6 件，开关关了不出。
    func refreshWeeklyCard() {
        guard state.onboarded, !state.noGuidance else { return }
        let week = GapPool.monday(today)
        var s = v11
        guard s.gapPoolWeek != week else { return }
        let clothes = owned.filter { $0.slot == .top || $0.slot == .bottom || $0.slot == .outer }
        guard GapAdvisor.daysSinceFirstUse(state) >= 7, clothes.count >= 6 else { return }
        let evals = GapPool.pool(wardrobe: owned, wishlist: wishlist, snoozed: s.snoozed, today: todayKey,
                                 male: isMale, skin: state.profile.skin)
        s.gapPool = evals.map(\.cand.key)
        s.gapPoolWeek = week
        s.weekly = evals.first.map { GapPool.card($0, week: week, skin: state.profile.skin, male: isMale) }
        v11 = s
        #if DEBUG
        print("weekly_card week=\(week) pool=\(s.gapPool) card=\(s.weekly?.name ?? "-")")
        #endif
    }

    var weeklyCard: WeeklyCard? {
        guard !state.noGuidance, let w = v11.weekly, w.week == GapPool.monday(today), w.state != "snoozed", w.state != "seen" else { return nil }
        if w.state != "wish", GapPool.has(w.category, wardrobe: owned) { return nil }
        return w
    }

    func wishWeekly() {
        var s = v11
        guard var w = s.weekly, w.state == nil else { return }
        if let c = GapPool.candidates(male: isMale, skin: state.profile.skin, wardrobe: owned).first(where: { $0.key == w.category }),
           !wishlist.contains(where: { $0.tags.contains("gap:\(c.key)") }) {
            state.items.append(GapPool.item(c))
        }
        w.state = "wish"
        s.weekly = w
        v11 = s
    }

    /// 任务四：【知道了】只关掉本周这张卡，不屏蔽品类。
    func ackWeekly() {
        var s = v11
        guard var w = s.weekly else { return }
        w.state = "seen"
        s.weekly = w
        v11 = s
    }

    /// 任务四每周卡文案：尝试加点【X】换换风格吧，它能搭配你衣橱里的【A】、【B】和【C】。不足 3 件时自适应。
    nonisolated static func weeklyText(name: String, partners: [String]) -> String {
        let p = partners.prefix(3).map { "【\($0)】" }
        let head = "尝试加点【\(name)】换换风格吧"
        switch p.count {
        case 0: return head + "。"
        case 1: return head + "，它能搭配你衣橱里的\(p[0])。"
        default: return head + "，它能搭配你衣橱里的" + p.dropLast().joined(separator: "、") + "和\(p.last!)。"
        }
    }

    func snoozeWeekly() {
        var s = v11
        guard var w = s.weekly else { return }
        let until = DateKey.string(Date.now.addingTimeInterval(30 * 86_400))
        s.snoozed[w.category] = until
        s.gapPool.removeAll { $0 == w.category }
        w.state = "snoozed"
        s.weekly = w
        v11 = s
    }

    func toggleWeeklyCollapsed() {
        var s = v11
        guard var w = s.weekly else { return }
        w.collapsed = !(w.collapsed ?? false)
        s.weekly = w
        v11 = s
    }

    /// 录入了某个品类：立刻从缺件池拿掉。
    func refreshGapPoolForNewItem(_ item: Item) {
        guard item.owned, state.v11 != nil else { return }
        let keys = GapPool.keysSatisfied(by: item)
        guard !keys.isEmpty else { return }
        var s = v11
        s.gapPool.removeAll { keys.contains($0) }
        v11 = s
    }

    // MARK: 今日输入

    var todayInputForDisplay: TodayInput? { v11.todayInput[displayKey] }

    /// 解析一句话（有授权走 AI，失败或没授权走本地），写进当天并重新生成当天推荐。
    @discardableResult
    func submitTodayInput(_ raw: String) async -> TodayInput? {
        let text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return nil }
        let key = displayKey
        guard let before = state.plans[key], !before.worn else { return nil }
        var parsed = TodayParser.local(text)
        let curatorAuthorizedAtStart = state.curatorConsent == true
        if curatorAuthorizedAtStart {
            do {
                let aiParsed = try await TodayParser.parseAI(text, actionId: UUID().uuidString)
                if state.curatorConsent == true { parsed = aiParsed }
            } catch {
                #if DEBUG
                print("today_input_ai_failed \(error.localizedDescription)")
                #endif
            }
        }
        var s = v11
        s.todayInput[key] = parsed
        s.todayInput = s.todayInput.filter { $0.key >= DateKey.string(Date.now.addingTimeInterval(-7 * 86_400)) }
        v11 = s
        guard var p = state.plans[key], !p.worn else { return parsed }
        // 同一句话再提交 = 重新推荐，计疲劳；换了一句话不计。
        if p.occasionText == text { noteRedo(key) }
        let oldKey = curationKey(p)
        p.occasion = parsed.occasion
        p.intent = parsed.intent
        p.occasionText = text
        p.overrides = [:]
        p.picked = false
        p.favoriteItemId = nil
        p.pack = nil
        p.source = "input"
        p.rejected = nil
        state.plans[key] = p
        let ck = curationKey(p)
        for k in Set([oldKey, ck]) { resetCuration(k) }
        logWrite("today_input \(key) occasion=\(parsed.occasion.rawValue) intent=\(parsed.intent?.rawValue ?? "-") style=\(parsed.styleGroup ?? "-") shift=\(parsed.tempShift) ai=\(parsed.byAI)")
        await curateIfNeeded()
        return parsed
    }

    /// 识别结果那一行小字。
    func readback(_ t: TodayInput) -> String {
        var style = t.intent?.rawValue ?? ""
        if let g = t.styleGroup { style = style.isEmpty ? g : style + "·" + g }
        var line = "已为你识别：场景【\(t.occasion.rawValue)】"
        if !style.isEmpty { line += "，风格【\(style)】" }
        if t.tempShift < 0 { line += "，按体感再冷 3° 选衣" }
        if t.tempShift > 0 { line += "，按体感再热 3° 选衣" }
        return line + "。"
    }
}
