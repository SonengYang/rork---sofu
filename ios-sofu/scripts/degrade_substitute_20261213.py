#!/usr/bin/env python3
"""12-13 五改：降级安全阀（永不 0 套）+ 裤子/裙子/鞋大类平替标注。幂等。"""
import pathlib
ROOT = pathlib.Path(__file__).resolve().parent.parent

def edit(rel, pairs):
    p = ROOT / rel
    s = p.read_text()
    for old, new in pairs:
        if new in s:
            continue
        assert old in s, f"{rel}: not found: {old[:80]!r}"
        s = s.replace(old, new, 1)
    p.write_text(s)
    print("edited", rel)

edit("Sofu/Models/Models+V11.swift", [
    ("""    /// 12-13：🚇 出行考量（通勤方式/时长/户外/湿度/雨天）
    var travel: String?""",
     """    /// 12-13：🚇 出行考量（通勤方式/时长/户外/湿度/雨天）
    var travel: String?
    /// 12-13 五改：降级保底说明（生成时写死，如“今天天气特殊，为你推荐了基础保暖款。”）
    var degradeNote: String?
    /// 12-13 五改：裤子/鞋平替标注，如“用你的【黑色西裤】平替了锚点里的【阔腿裤】。”
    var subs: [String]?"""),
    ("""        travel = try c.decodeIfPresent(String.self, forKey: .travel)""",
     """        travel = try c.decodeIfPresent(String.self, forKey: .travel)
        degradeNote = try c.decodeIfPresent(String.self, forKey: .degradeNote)
        subs = try c.decodeIfPresent([String].self, forKey: .subs)"""),
])

edit("Sofu/Engine/FivePipeline.swift", [
    # FiveInput 加降级层级
    ("""    /// 任务五：按星期取的风格画像；nil 时排序与没有画像时完全一样
    var styleTrack: StyleTrack? = nil
}""",
     """    /// 任务五：按星期取的风格画像；nil 时排序与没有画像时完全一样
    var styleTrack: StyleTrack? = nil
    /// 12-13 五改：降级层级。0 正常；1 只放宽风格保场景正式度；2 再放宽正式度/禁忌硬过滤保保暖温度（只在内部递进）。
    var degrade = 0
}"""),
    # FiveLook 加字段
    ("""    /// 任务六：无锚点自由拼接出来的套
    var free = false""",
     """    /// 任务六：无锚点自由拼接出来的套
    var free = false
    /// 12-13 五改：降级保底说明（通过硬过滤凑不出套时生成）
    var degradeNote: String? = nil
    /// 12-13 五改：裤子/裙子/鞋大类平替标注
    var subs: [String] = []"""),
    # degrade=2 时的宽松硬过滤：只剩状态与极端温度
    ("""    // MARK: 第 4 步：映射""",
     """    /// 12-13 五改：降级第 2 层用的宽松硬过滤。只拦不在衣橱/脏污状态和明显穿反季节的，
    /// 正式度下限和场景禁忌先放宽；保暖与否仍由 wearable 和六维把关。
    static func rejectBasic(_ i: Item, city: City) -> String? {
        if !i.owned { return "不在衣橱" }
        switch i.status {
        case .dirty: return "在脏衣篓"
        case .washing: return "洗护中"
        case .stored: return "已收纳"
        case .clean: break
        }
        if !city.isUnknown {
            if i.slot == .outer, city.coldest >= 18, Warmth.value(i) >= 1.1 { return "太热" }
            if i.slot == .outer, i.maxTemp < city.coldest, i.maxTemp + 4 < city.warmest { return "太热" }
            if i.slot == .shoes, city.coldest <= 8, i.name.contains("凉鞋") || i.name.contains("拖鞋") { return "太冷" }
            if i.slot == .bottom, city.coldest <= 5, ItemAttrs.isShorts(i) { return "太冷" }
        }
        return nil
    }

    /// 12-13 五改：降级保底说明。按天气和场合如实写，不编造。
    static func degradeNoteText(_ input: FiveInput) -> String {
        let rule = OccasionBook.rule(input.occasion)
        if !input.city.isUnknown, input.city.coldest <= 10 {
            return "今天天气特殊，为你推荐了基础保暖款：正式度要求先放宽一档，保暖优先。"
        }
        if rule.formality >= 4 {
            return "今天按所选要求暂时凑不出完整搭配，为你推荐了基础通勤款：先保正式感，细节放宽。"
        }
        return "今天按所选要求暂时凑不出完整搭配，为你推荐了基础款。"
    }

    /// 12-13 五改：给降级跑出来的每套打上说明（卡片理由里原样保留）。
    static func annotateDegraded(_ r: FiveRun, note: String) -> FiveRun {
        var r = r
        if r.looks.isEmpty { return r }
        r.looks = r.looks.map { l in
            var l = l
            if l.degradeNote == nil { l.degradeNote = note }
            if l.pack?.degradeNote == nil {
                var pack = l.pack ?? AccPack()
                pack.degradeNote = note
                l.pack = pack
            }
            return l
        }
        r.belowBar = true
        return r
    }

    // MARK: 第 4 步：映射"""),
    # belongsLoose + isSubstitute，放在 belongs 之后
    ("""    static func targetFormality(_ a: InspirationAnchor?) -> Double {""",
     """    /// 12-13 五改：大类平替。锚点要裤子时裙子也可（反过来同样），要鞋时任意鞋位都可。
    /// 只在严格匹配无货时用；外套和锁定单品永不走这一路。温度/正式度靠池子硬过滤和六维把关。
    static func belongsLoose(_ i: Item, to p: AnchorPiece) -> Bool {
        switch p.family {
        case .pants, .skirt: return i.slot == .bottom && !i.isOnePiece
        case .shoes: return i.slot == .shoes
        default: return belongs(i, to: p)
        }
    }

    /// 这件衣橱单品是否算“平替”：大类平替，或锚点写了子类（阔腿、乐福鞋…）而这件没沾边。
    /// 锚点没写细类时随便哪件同大类都不算平替，不标注。
    static func isSubstitute(_ i: Item, to p: AnchorPiece) -> Bool {
        switch p.family {
        case .pants:
            if !(ItemAttrs.isPants(i)) { return true } // 裤位用了裙子
        case .skirt:
            if !(i.slot == .bottom && Stylist.isSkirt(i) && !i.isOnePiece) { return true } // 裙位用了裤子
        case .shoes: break
        default: return false
        }
        if p.subtype.isEmpty { return false }
        let t = ItemAttrs.text(i)
        return !p.subtype.contains(where: { $0.contains(where: t.contains) })
    }

    static func targetFormality(_ a: InspirationAnchor?) -> Double {"""),
    # matches 支持 loose
    ("""    static func matches(_ p: AnchorPiece, in pool: [Item], anchor: InspirationAnchor, take: Int, boost: String? = nil,
                        around: Item? = nil) -> [(Item, Double)] {
        pool.filter { belongs($0, to: p) }""",
     """    static func matches(_ p: AnchorPiece, in pool: [Item], anchor: InspirationAnchor, take: Int, boost: String? = nil,
                        around: Item? = nil, loose: Bool = false) -> [(Item, Double)] {
        pool.filter { loose ? belongsLoose($0, to: p) : belongs($0, to: p) }"""),
    # map：主件严格无货时裤子/裙子/鞋走大类平替
    ("""            } else if p.isMain {
                let m = matches(p, in: restPool, anchor: anchor, take: take, boost: boost, around: lockedItem)
                if m.isEmpty { return (nil, "主件「\\(p.raw)」衣橱里换不上，放弃") }
                mains.append((p, m))""",
     """            } else if p.isMain {
                var m = matches(p, in: restPool, anchor: anchor, take: take, boost: boost, around: lockedItem)
                // 12-13 五改：裤子/裙子/鞋严格无货时走大类平替（外套、锁定件不放宽），卡片会标注。
                if m.isEmpty, p.family == .pants || p.family == .skirt || p.family == .shoes {
                    m = matches(p, in: restPool, anchor: anchor, take: take, boost: boost, around: lockedItem, loose: true)
                }
                if m.isEmpty { return (nil, "主件「\\(p.raw)」衣橱里换不上，放弃") }
                mains.append((p, m))"""),
    ("""        var lockIdx: Int?
        if let l = lockedItem {""",
     """        var lockIdx: Int?
        if let l = lockedItem {"""),
    # look 生成时记录平替标注（子类没沾边也算，方便用户知道换了什么）
    ("""            var look = FiveLook(anchor: anchor, items: worn2, result: r, mapping: lines)
            look.bonus = bonus""",
     """            var look = FiveLook(anchor: anchor, items: worn2, result: r, mapping: lines)
            // 12-13 五改：裤子/裙子/鞋的实际单品若没对上锚点子类（或裤位用了裙子），记一句平替说明。
            // 锁定单品永不算平替（它是用户点名要穿的）。
            let lockedIdNow = input.lockedItemId
            var subs: [String] = []
            for (p, item) in chosen where item.id != lockedIdNow {
                if isSubstitute(item, to: p) {
                    let s = "用你的【\\(item.name)】平替了锚点里的【\\(p.raw)】。"
                    if !subs.contains(s) { subs.append(s) }
                }
            }
            look.subs = subs
            look.bonus = bonus"""),
    # decorate 透传到 pack
    ("""        l.pack = pack
        return l
    }""",
     """        if let n = look.degradeNote, pack.degradeNote == nil { pack.degradeNote = n }
        if !look.subs.isEmpty, pack.subs == nil { pack.subs = look.subs }
        l.pack = pack
        return l
    }"""),
    # run：池子过滤按 degrade 走
    ("""            if let why = reject(i, rule: rule, city: input.city) { removed[why, default: 0] += 1 } else { pool.append(i) }""",
     """            let why = input.degrade >= 2 ? rejectBasic(i, city: input.city) : reject(i, rule: rule, city: input.city)
            if let why { removed[why, default: 0] += 1 } else { pool.append(i) }"""),
    # run 末尾安全阀：picked 为空时递进降级，永不 0 套（除非递进后仍为空，交给 Store 如实说明）
    ("""        return FiveRun(looks: picked, belowBar: below, log: log, styleRelaxed: styleRelaxed)
    }""",
     """        // 12-13 五改：降级安全阀。凑不出套时先只放宽风格保场景正式度，再放宽正式度/禁忌保保暖，
        // 每降一级都如实标注；递进到第 2 层仍为空才算真凑不出（衣橱本身缺成套单品），交给 Store 说明。
        if picked.isEmpty, input.degrade < 2 {
            if input.degrade == 0, input.styleGroup != nil {
                var n = input; n.styleGroup = nil; n.degrade = 1
                log.append("⑥ 降级第 1 层：放宽风格，只保场景正式度重跑")
                var r = run(n)
                r.log = log + r.log
                if !r.looks.isEmpty {
                    return annotateDegraded(r, note: "按场景为你保底搭配（所选风格暂时凑不出，已放宽）。")
                }
                picked = []
            }
            if input.degrade <= 1 {
                var n = input; n.styleGroup = nil; n.degrade = 2
                log.append("⑥ 降级第 2 层：放宽正式度与禁忌，只保保暖温度重跑")
                var r = run(n)
                r.log = log + r.log
                if !r.looks.isEmpty {
                    return annotateDegraded(r, note: degradeNoteText(input))
                }
            }
        }
        return FiveRun(looks: picked, belowBar: below, log: log, styleRelaxed: styleRelaxed)
    }"""),
])

edit("Sofu/Store/SofuStore+V10.swift", [
    # 自由拼接低分不再弹窗挡路：直接给基础款并标注（永不 0 套的新口径）
    ("""            // 每日自动推荐没人点，不弹窗：低分也照给，卡片写明分数。
            if below && !relax && !daily {
                // 不到 75 分：先问用户放宽风格还是换场景，存档不动。
                state.plans[key] = before
                return FreeCombinator.lowMatch
            }""",
     """            // 12-13 五改：不到 75 分也直接给基础款并如实标注，不再弹窗挡着不给（永不 0 套）。
            // before 仍保留在手边：之后若这套被指出问题可回滚。
            _ = before"""),
    ("""        var freeMode = false""",
     """        var freeMode = false
        var freeBelow = false"""),
    ("""        if let top = free.first {
            let below = top.result.total < FivePipeline.bar""",
     """        if let top = free.first {
            let below = top.result.total < FivePipeline.bar
            freeBelow = below"""),
    # 理由里加降级说明与平替标注
    ("""            if let note = l.pack?.relaxNote, !reason.contains(note) { reason = note + reason }""",
     """            if let note = l.pack?.relaxNote, !reason.contains(note) { reason = note + reason }
            if let note = l.pack?.degradeNote, !reason.contains(note) { reason = note + reason }
            if let subs = l.pack?.subs { for s in subs where !reason.contains(s) { reason = s + reason } }
            if freeMode, freeBelow, !reason.contains("基础款") {
                reason = "为你推荐了基础款（匹配度较低，也可以换个场景或放宽风格再试）。" + reason
            }""") ,
])

edit("Sofu/Store/SofuStore.swift", [
    ("""            if let note = l.pack?.relaxNote, !reason.contains(note) { reason = note + reason }""",
     """            if let note = l.pack?.relaxNote, !reason.contains(note) { reason = note + reason }
            if let note = l.pack?.degradeNote, !reason.contains(note) { reason = note + reason }
            if let subs = l.pack?.subs { for s in subs where !reason.contains(s) { reason = s + reason } }"""),
])

print("done")
