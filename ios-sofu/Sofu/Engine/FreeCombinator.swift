import Foundation

/// 任务六第二节：无锚点自由拼接。
/// 锚点凑不出、或最高锚点匹配度 < 60% 时，只用“在衣橱”的单品按场景正式度拼上装 + 下装 + 鞋（或连衣裙 + 鞋），
/// 锁定单品是硬约束（锁外套就配内搭和下装），再过六维评分。纯计算，同日同衣橱结果固定。
nonisolated enum FreeCombinator {
    static let note = "为你生成了一套基础自由搭配。"
    static let lowMatch = "今日衣橱中的单品匹配度较低，是否放宽风格限制，或者尝试换个场景？"
    static let matchBar = 0.6

    /// 可用单品：在衣橱、没被标记“多次不想穿”、今天没跳过、过硬过滤；疲劳时去掉高跟和紧身。
    /// 锁定单品只要求在衣橱（场景/正式不合适由 Store 先拦下）。
    static func pool(_ input: FiveInput) -> [Item] {
        let rule = OccasionBook.rule(input.occasion)
        return input.items.filter { i in
            if i.id == input.lockedItemId { return i.inRecPool }
            guard i.inRecPool, i.userDisliked != true, !input.avoid.contains(i.id) else { return false }
            if input.fatigue && (FivePipeline.isHeel(i) || FivePipeline.isTight(i)) { return false }
            return FivePipeline.reject(i, rule: rule, city: input.city) == nil
        }
    }

    /// 最多 2 套，按六维分（含舒适加分）从高到低；两套之间下装/外套/主色明显不同。
    static func combine(_ input: FiveInput) -> [FiveLook] {
        let pool = pool(input)
        let rule = OccasionBook.rule(input.occasion)
        let locked = input.lockedItemId.flatMap { id in pool.first { $0.id == id } }
        func ranked(_ f: (Item) -> Bool, take: Int) -> [Item] {
            pool.filter { $0.id != locked?.id && f($0) }
                .sorted { a, b in
                    let da = abs(a.formality - rule.formality), db = abs(b.formality - rule.formality)
                    if da != db { return da < db }
                    if let g = input.styleGroup {
                        let ea = StyleElements.has(a, g), eb = StyleElements.has(b, g)
                        if ea != eb { return ea }
                    }
                    return AnchorRanker.rotation(input.dateKey, a.id) < AnchorRanker.rotation(input.dateKey, b.id)
                }
                .prefix(take).map { $0 }
        }
        func opt(_ list: [Item]) -> [Item?] { list.isEmpty ? [nil] : list.map { Optional($0) } }

        var tops = ranked({ $0.slot == .top && !$0.isOnePiece }, take: 5)
        var bottoms = ranked({ $0.slot == .bottom && !$0.isOnePiece }, take: 5)
        var dresses = ranked({ $0.isOnePiece }, take: 3)
        var shoes = ranked({ $0.slot == .shoes }, take: 3)
        var extra: [Item] = []
        if let l = locked {
            if l.isOnePiece { dresses = [l]; tops = []; bottoms = [] }
            else if l.slot == .top { tops = [l]; dresses = [] }
            else if l.slot == .bottom { bottoms = [l]; dresses = [] }
            else if l.slot == .shoes { shoes = [l] }
            else { extra = [l] }  // 外套、包、配饰：固定带上，其余照配
        }

        var bases: [[Item]] = []
        if !bottoms.isEmpty {
            for t in tops { for b in bottoms { for s in opt(shoes) { bases.append([t, b] + (s.map { [$0] } ?? [])) } } }
        }
        for d in dresses { for s in opt(shoes) { bases.append([d] + (s.map { [$0] } ?? [])) } }

        var looks: [FiveLook] = []
        var seen = Set<[String]>()
        for base in bases {
            var outfit = base + extra
            if Layering.problem(outfit) != nil { continue }
            guard let worn = FivePipeline.wearable(outfit, pool: pool, city: input.city, anchorColour: nil, locked: input.lockedItemId) else { continue }
            outfit = worn
            let key = outfit.map(\.id).sorted()
            if input.excluding.contains(where: { Set(key).isSubset(of: $0) || (!$0.isEmpty && Set($0).isSubset(of: key)) }) || !seen.insert(key).inserted { continue }
            if input.fatigue, FivePipeline.tiring(outfit) { continue }
            let r = SixScore.score(outfit, input.ctx)
            if r.fail != nil { continue }
            var look = FiveLook(anchor: nil, items: outfit, result: r, mapping: ["自由拼接：" + outfit.map(\.name).joined(separator: " + ")])
            look.bonus = FivePipeline.comfortBonus(outfit, input: input)
            look.bonus -= outfit.reduce(0) { $0 + (input.wornPenalty[$1.id] ?? 0) }
            if input.recentOutfits.contains(key) { look.bonus -= 25 }
            look.free = true
            look.match = 0
            looks.append(look)
        }
        // 只推高分：过线的永远排在不过线的前面，降权/冷门加分只在同一档里调顺序。
        let sorted = looks.sorted {
            let a = $0.result.total > FivePipeline.bar, b = $1.result.total > FivePipeline.bar
            if a != b { return a }
            return $0.rank != $1.rank ? $0.rank > $1.rank : $0.ids.joined() < $1.ids.joined()
        }
        var out: [FiveLook] = []
        for l in sorted where out.count < 2 && !out.contains(where: { !FivePipeline.distinct($0, l) }) { out.append(l) }
        let decoPool = input.items.filter { $0.inRecPool && $0.userDisliked != true && !input.avoid.contains($0.id) }
        return out.map { FivePipeline.decorate($0, pool: decoPool, input: input) }
    }
}
