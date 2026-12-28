import Foundation

/// 12-13：首页三级联动 + 每日自动推荐。
extension SofuStore {
    /// 本次启动里已经尝试过每日自动推荐的日子（失败也不反复重跑）。
    static var dailyTried: Set<String> = []

    var chainOccasion: Occasion? { state.tomorrowPurpose.map { Self.occasion(forPurpose: $0) } }

    var purposeChoices: [String] { DressChain.places + ["日常休闲"] }

    /// 12-13 三改：风格下拉 = 衣橱能搭出来的锚点的风格标签；用户选定过/穿过的风格排前。
    /// 结果按（日子、场合、衣橱状态、天气、试过的锚点）缓存，衣橱或天气一变就重算。
    static var styleCache: (sig: String, ok: [InspirationAnchor], value: [String])?

    /// 12-13 四改：风格下拉固定为这个性别全部整套锚点的风格标签，不随衣橱、场合、选过的风格变。
    /// 选到搭不出来的组合时，生成走“保目的 + 风格元素”兜底，如实说明。
    var styleChoices: [String] {
        DressChain.styles(anchors: AnchorLibrary.current(), isMale: isMale, occasion: nil)
    }

    /// 衣橱能搭出来的锚点（按这天、所选去哪）和对应的风格标签。生成时定场合也用这份，保证下拉里的风格点了能出套。
    /// group：只算这个风格大类的锚点（12-13 提速：生成时只需要所选风格，不再把全部锚点试穿一遍）。
    func buildableStyles(for key: String, group: String? = nil) -> (ok: [InspirationAnchor], value: [String]) {
        let anchors = AnchorLibrary.current()
        let city = weather(on: key) ?? displayCity
        let chosen = chainOccasion
        let preferred = Self.autoOccasion(for: key)
        let tried = triedAnchorIds
        let anchorSignature = anchors.map(\.id).joined(separator: ",")
        let weatherSignature = "\(city.coldest)/\(city.warmest)/\(city.sky)"
        let wardrobeSignature = state.items.map { item in
            "\(item.id):\(item.status.rawValue):\(item.userDisliked == true):\(item.isUnderlayerOnly)"
        }.joined(separator: ",")
        let triedSignature = tried.sorted().joined(separator: ",")
        let signatureParts: [String] = [
            key, group ?? "*", chosen?.rawValue ?? "-", preferred.rawValue,
            isMale ? "m" : "f", String(anchors.count), anchorSignature,
            weatherSignature, wardrobeSignature, triedSignature
        ]
        let sig = signatureParts.joined(separator: "|")
        if let c = Self.styleCache, c.sig == sig { return (c.ok, c.value) }
        var ctx: [Occasion: SixContext] = [:]
        for o in Occasion.allCases { ctx[o] = sixContext(occasion: o, intent: nil) }
        let base = FiveInput(items: state.items, occasion: preferred, intent: nil, city: city, ctx: ctx[preferred]!,
                             anchors: anchors, dateKey: key, isMale: isMale)
        let ok = DressChain.buildable(base: base, chosen: chosen, preferred: preferred, ctx: ctx,
                                      keep: group.map { g in { $0.inStyleGroup(g) } })
        var counts: [String: Int] = [:]
        for a in anchors where tried.contains(a.id) { for t in a.styleTags { counts[t, default: 0] += 1 } }
        let value = DressChain.styles(anchors: ok, isMale: isMale, occasion: chosen, tried: counts)
        Self.styleCache = (sig, ok, value)
        #if DEBUG
        print("style_choices buildable=\(ok.count) tags=\(value.joined(separator: ","))")
        #endif
        return (ok, value)
    }

    /// 用户选定过或穿过的那套用的锚点。
    var triedAnchorIds: Set<String> {
        var ids = Set<String>()
        for p in state.plans.values where p.picked == true || p.worn {
            let k = curationKey(p)
            if let a = state.curations[k]?.anchorId { ids.insert(a); continue }
            let base = Set(p.baseItemIds)
            if let c = state.choiceSets[k]?.first(where: { Set($0.ids) == base }), let a = c.anchorId { ids.insert(a) }
        }
        return ids
    }

    var chainLockCandidates: [Item] {
        #if DEBUG
        if Self.homePreflightEnabled {
            return tomorrowLockCandidates + owned.filter { $0.slot == .shoes && $0.inRecPool }
        }
        #endif
        // 风格下拉只剩能搭出来的标签，单品仍从这个风格的全部锚点里找能放进去的。
        var anchors = DressChain.anchors(AnchorLibrary.current(), isMale: isMale,
                                         occasion: chainOccasion, style: state.tomorrowStyle)
        // 12-13 四改：去哪和风格没有共同锚点时，单品从这个性别的全部整套锚点里找。
        if anchors.isEmpty { anchors = DressChain.pool(AnchorLibrary.current(), isMale: isMale) }
        let items = tomorrowLockCandidates
        let city = weather(on: displayKey) ?? displayCity
        // 12-13 提速：视图每次重画都会读，按（锚点、场合、天气、候选单品）缓存，任一项变了就重算。
        let sig = [anchors.map(\.id).joined(separator: ","), chainOccasion?.rawValue ?? "-",
                   "\(city.coldest)/\(city.warmest)",
                   items.map { "\($0.id):\($0.name):\($0.status.rawValue):\($0.formality)" }.joined(separator: ",")].joined(separator: "|")
        if let c = Self.lockCache, c.sig == sig { return items.filter { c.ids.contains($0.id) } }
        let value = DressChain.locks(items: items, anchors: anchors, occasion: chainOccasion, city: city)
        Self.lockCache = (sig, Set(value.map(\.id)))
        return value
    }
    static var lockCache: (sig: String, ids: Set<String>)?

    /// 上一级变了，下一级不再合法就清掉（置为“不限”）。
    func pruneChain() {
        if let p = state.tomorrowPurpose, !purposeChoices.contains(p) { state.tomorrowPurpose = DressChain.migratePlace(p) }
        if let s = state.tomorrowStyle, !styleChoices.contains(s) { state.tomorrowStyle = nil }
        if let l = state.tomorrowLockedId, !chainLockCandidates.contains(where: { $0.id == l }) { state.tomorrowLockedId = nil }
    }

    /// 当天没有记录（只有常规占位）时，自动按工作日通勤/周末休闲出 1 套清单推荐，存下固化，不画图、不调 AI。
    func autoDailyIfNeeded() async {
        let key = displayKey
        guard key == todayKey, state.onboarded, canDress, !needsColdStart, !Self.dailyTried.contains(key) else { return }
        ensurePlan(for: key)
        guard let p = state.plans[key], !p.worn, !isPicked(p),
              p.source == nil || p.source == "routine",
              state.choiceSets[curationKey(p)] == nil else { return }
        Self.dailyTried.insert(key)
        await generateDress(auto: true, key: key, daily: true)
    }
}
