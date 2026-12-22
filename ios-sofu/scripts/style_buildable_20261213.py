#!/usr/bin/env python3
"""12-13 三改：风格下拉只列衣橱能搭出来的标签，试过的风格排前；风格元素按标签找大类。幂等。"""
p = "Sofu/Engine/DressChain.swift"; s = open(p).read()
old_sig = "    static func styles(anchors: [InspirationAnchor], isMale: Bool, occasion: Occasion?) -> [String] {"
if "tried: [String: Int]" not in s:
    s = s.replace(old_sig, "    static func styles(anchors: [InspirationAnchor], isMale: Bool, occasion: Occasion?, tried: [String: Int] = [:]) -> [String] {")
    s = s.replace('''        // 标签按出现次数排，地域流派在前。''', '''        // 试过的风格（选定/穿过的锚点标签）排最前，按次数；其余地域流派在前，再按锚点数。''')
    s = s.replace('''        return uniq.enumerated().sorted { a, b in
            if isRegion(a.element)''', '''        return uniq.enumerated().sorted { a, b in
            let ta = tried[a.element] ?? 0, tb = tried[b.element] ?? 0
            if ta != tb { return ta > tb }
            if isRegion(a.element)''')
if "static func buildable" not in s:
    s = s.rstrip()[:-1] + '''
    /// 12-13 三改：这条锚点要按哪个场合来搭。选了去哪就用它；没选时默认场合对得上就用默认，否则取锚点第一个场景。
    static func occasion(for a: InspirationAnchor, chosen: Occasion?, preferred: Occasion) -> Occasion {
        if let chosen { return chosen }
        if fits(a, preferred) { return preferred }
        return purposeOrder.first { fits(a, $0) } ?? preferred
    }

    /// 12-13 三改：衣橱真能搭出来的锚点。每条锚点照生成时的硬过滤（在衣橱、没被嫌弃、场合和温度）
    /// 跑一次映射，能出一套不被判死的才算。base 只取 items、city、anchors、dateKey、isMale、avoid。
    static func buildable(base: FiveInput, chosen: Occasion?, preferred: Occasion,
                          ctx: [Occasion: SixContext]) -> [InspirationAnchor] {
        let candidates = pool(base.anchors, isMale: base.isMale).filter { a in chosen.map { fits(a, $0) } ?? true }
        var pools: [Occasion: [Item]] = [:]
        return candidates.filter { a in
            let occ = occasion(for: a, chosen: chosen, preferred: preferred)
            guard let c = ctx[occ] else { return false }
            if pools[occ] == nil {
                let rule = OccasionBook.rule(occ)
                pools[occ] = base.items.filter { i in
                    !base.avoid.contains(i.id) && i.userDisliked != true
                        && FivePipeline.reject(i, rule: rule, city: base.city) == nil
                }
            }
            var input = base
            input.occasion = occ
            input.ctx = c
            input.styleGroup = nil
            input.lockedItemId = nil
            input.excluding = []
            return FivePipeline.map(a, pool: pools[occ]!, input: input).0 != nil
        }
    }
}
'''
open(p, "w").write(s)

p = "Sofu/Store/SofuStore+Chain.swift"; s = open(p).read()
if "styleCache" not in s:
    s = s.replace('''    var styleChoices: [String] {
        DressChain.styles(anchors: AnchorLibrary.current(), isMale: isMale, occasion: chainOccasion)
    }''', '''    /// 12-13 三改：风格下拉 = 衣橱能搭出来的锚点的风格标签；用户选定过/穿过的风格排前。
    /// 结果按（日子、场合、衣橱状态、天气、试过的锚点）缓存，衣橱或天气一变就重算。
    static var styleCache: (sig: String, value: [String])?

    var styleChoices: [String] {
        let anchors = AnchorLibrary.current()
        let key = displayKey
        let city = weather(on: key) ?? displayCity
        let chosen = chainOccasion
        let preferred = Self.autoOccasion(for: key)
        let tried = triedAnchorIds
        let sig = [key, chosen?.rawValue ?? "-", preferred.rawValue, isMale ? "m" : "f", String(anchors.count),
                   anchors.map(\\.id).joined(separator: ","),
                   "\\(city.coldest)/\\(city.warmest)/\\(city.sky)",
                   state.items.map { "\\($0.id):\\($0.status.rawValue):\\($0.userDisliked == true)" }.joined(separator: ","),
                   tried.sorted().joined(separator: ",")].joined(separator: "|")
        if let c = Self.styleCache, c.sig == sig { return c.value }
        var ctx: [Occasion: SixContext] = [:]
        for o in Occasion.allCases { ctx[o] = sixContext(occasion: o, intent: nil) }
        let base = FiveInput(items: state.items, occasion: preferred, intent: nil, city: city, ctx: ctx[preferred]!,
                             anchors: anchors, dateKey: key, isMale: isMale)
        let ok = DressChain.buildable(base: base, chosen: chosen, preferred: preferred, ctx: ctx)
        var counts: [String: Int] = [:]
        for a in anchors where tried.contains(a.id) { for t in a.styleTags { counts[t, default: 0] += 1 } }
        let value = DressChain.styles(anchors: ok, isMale: isMale, occasion: chosen, tried: counts)
        Self.styleCache = (sig, value)
        #if DEBUG
        print("style_choices buildable=\\(ok.count) tags=\\(value.joined(separator: ","))")
        #endif
        return value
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
    }''')
    s = s.replace('''        let anchors = DressChain.anchors(AnchorLibrary.current(), isMale: isMale,
                                         occasion: chainOccasion, style: state.tomorrowStyle)''', '''        // 风格下拉只剩能搭出来的标签，单品仍从这个风格的全部锚点里找能放进去的。
        let anchors = DressChain.anchors(AnchorLibrary.current(), isMale: isMale,
                                         occasion: chainOccasion, style: state.tomorrowStyle)''')
open(p, "w").write(s)

# 风格元素：新标签按大类词表找对应大类的元素（例：休闲→慵懒，工装→街头没有元素表则空）
p = "Sofu/Engine/AccessoryMount.swift"; s = open(p).read()
if "static func families(forTag" not in s:
    s = s.replace('''    static func has(_ i: Item, _ group: String) -> Bool { table(group).contains { $0.1(i) } }''', '''    /// 12-13 三改：风格下拉换成标签后，标签按大类词表找回大类（休闲→慵懒、学院→复古），地域标签没有元素表。
    static func families(forTag tag: String) -> [String] {
        if InspirationAnchor.styleFamilies.contains(tag) { return [tag] }
        return InspirationAnchor.styleFamilies.filter { (InspirationAnchor.familyWords[$0] ?? []).contains(tag) }
    }
    static func elements(_ group: String) -> [(String, (Item) -> Bool)] {
        families(forTag: group).flatMap { table($0) }
    }

    static func has(_ i: Item, _ group: String) -> Bool { elements(group).contains { $0.1(i) } }''')
    s = s.replace('''        table(group).filter { e in items.contains(where: e.1) }.map(\\.0)''', '''        elements(group).filter { e in items.contains(where: e.1) }.map(\\.0)''')
    s = s.replace('''    static func suggestion(_ group: String) -> String {
        switch group {''', '''    static func suggestion(_ group: String) -> String {
        switch families(forTag: group).first ?? group {''')
open(p, "w").write(s)
print("ok")
