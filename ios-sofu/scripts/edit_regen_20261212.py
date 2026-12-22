#!/usr/bin/env python3
"""复查修复：再点生成换新、14天不重样、最近穿过降权、近优轮换。每处替换断言只命中一次。"""
import pathlib

ROOT = pathlib.Path(__file__).resolve().parent.parent

def rep(path, old, new):
    p = ROOT / path
    s = p.read_text()
    n = s.count(old)
    assert n == 1, f"{path}: expected 1 hit, got {n} for:\n{old[:120]}"
    p.write_text(s.replace(old, new))
    print(f"OK {path}: {old.splitlines()[0][:60]}")

# 1) FiveInput 新字段
rep("Sofu/Engine/FivePipeline.swift",
"""    /// Outfits the user turned down today (sorted ids): never offered again.
    var excluding: Set<[String]> = []""",
"""    /// Outfits the user turned down today (sorted ids): never offered again.
    var excluding: Set<[String]> = []
    /// 再点一次生成的轮换盐：0=当天首次（取最高分），>0=在近优解里轮换，结果同盐固定。
    var salt: Int = 0
    /// 最近 14 天穿过/选过的整套（排序后 id，只含主件）：命中整套重罚，只调排序不硬禁。
    var recentOutfits: Set<[String]> = []
    /// 单件最近穿过降权：itemId -> 罚分。
    var wornPenalty: [String: Double] = [:]""")

# 2) map(): 排除改为子集匹配（排除集可能带配饰 id）
rep("Sofu/Engine/FivePipeline.swift",
"""            if input.excluding.contains(worn.map(\\.id).sorted()) { continue }""",
"""            let wornSorted = worn.map(\\.id).sorted()
            if input.excluding.contains(wornSorted) || input.excluding.contains(where: { Set(wornSorted).isSubset(of: $0) }) { continue }""")

# 3) map(): 候选收集声明
rep("Sofu/Engine/FivePipeline.swift",
"""        var best: FiveLook?""",
"""        var best: FiveLook?
        var cands: [FiveLook] = []""")

# 4) map(): 罚分 + 收集所有过关变体
rep("Sofu/Engine/FivePipeline.swift",
"""            let bonus = comfortBonus(worn, input: input)
            if best == nil || r.total + bonus > best!.rank {
                var lines = chosen.map { "\\($0.0.raw) → \\($0.1.name)" }
                for extra in worn2 where !chosen.contains(where: { $0.1.id == extra.id }) {
                    lines.append("（天冷补\\(extra.slot == .outer ? "外套" : "一层")）→ \\(extra.name)")
                }
                var look = FiveLook(anchor: anchor, items: worn2, result: r, mapping: lines)
                look.bonus = bonus
                look.hints = hints
                look.match = matchDegree(chosen, anchor: anchor, occasion: input.occasion)
                best = look
            }""",
"""            var bonus = comfortBonus(worn, input: input)
            bonus -= worn.reduce(0) { $0 + (input.wornPenalty[$1.id] ?? 0) }
            if input.recentOutfits.contains(worn.map(\\.id).sorted()) { bonus -= 25 }
            var lines = chosen.map { "\\($0.0.raw) → \\($0.1.name)" }
            for extra in worn2 where !chosen.contains(where: { $0.1.id == extra.id }) {
                lines.append("（天冷补\\(extra.slot == .outer ? "外套" : "一层")）→ \\(extra.name)")
            }
            var look = FiveLook(anchor: anchor, items: worn2, result: r, mapping: lines)
            look.bonus = bonus
            look.hints = hints
            look.match = matchDegree(chosen, anchor: anchor, occasion: input.occasion)
            cands.append(look)
            if best == nil || look.rank > best!.rank { best = look }""")

# 5) map():盐>0 时在近优解里轮换
rep("Sofu/Engine/FivePipeline.swift",
"""        if let best { return (best, "试了 \\(tried) 个变体，最高 \\(best.result.points) 分") }""",
"""        if let best {
            // 再点一次生成（salt>0）：在离最高分不远的变体里轮换一个，同盐结果固定。
            if input.salt > 0, cands.count > 1 {
                let sortedC = cands.sorted { $0.rank > $1.rank }
                let near = Array(sortedC.filter { $0.result.total >= sortedC[0].result.total - 6 }.prefix(3))
                if near.count > 1 {
                    let idx = Int(AnchorRanker.rotation(input.dateKey + "#" + String(input.salt), anchor.id)) % near.count
                    return (near[idx], "试了 \\(tried) 个变体，轮换取第 \\(idx + 1) 名（\\(near[idx].result.points) 分）")
                }
            }
            return (best, "试了 \\(tried) 个变体，最高 \\(best.result.points) 分")
        }""")

# 6) run(): 排除后无新组合时退回重推（小衣橱不至于空手）
rep("Sofu/Engine/FivePipeline.swift",
"""        return FiveRun(looks: picked, belowBar: below, log: log, styleRelaxed: styleRelaxed)""",
"""        if picked.isEmpty, !input.excluding.isEmpty {
            var retry = input; retry.excluding = []
            log.append("   今天已生成过的整套都排除后没有新组合，退回重新推荐")
            var r = run(retry)
            r.log = log + r.log
            return r
        }
        return FiveRun(looks: picked, belowBar: below, log: log, styleRelaxed: styleRelaxed)""")

# 7) FreeCombinator: 罚分接上
rep("Sofu/Engine/FreeCombinator.swift",
"""            look.bonus = FivePipeline.comfortBonus(outfit, input: input)""",
"""            look.bonus = FivePipeline.comfortBonus(outfit, input: input)
            look.bonus -= outfit.reduce(0) { $0 + (input.wornPenalty[$1.id] ?? 0) }
            if input.recentOutfits.contains(key) { look.bonus -= 25 }""")

# 8) DayPlan: genSets 字段 + 解码
rep("Sofu/Models/Models.swift",
"""    var pack: AccPack?           // 配饰与细节卡（生成时写死）""",
"""    var pack: AccPack?           // 配饰与细节卡（生成时写死）
    var genSets: [[String]]?     // 今天已生成过的整套（主件 id），再点生成时排除保证换新""")
rep("Sofu/Models/Models.swift",
"""        styleRelaxed = try c.decodeIfPresent(Bool.self, forKey: .styleRelaxed)
        pack = try? c.decodeIfPresent(AccPack.self, forKey: .pack)""",
"""        styleRelaxed = try c.decodeIfPresent(Bool.self, forKey: .styleRelaxed)
        pack = try? c.decodeIfPresent(AccPack.self, forKey: .pack)
        genSets = try c.decodeIfPresent([[String]].self, forKey: .genSets)""")

# 9) V10: 计算排除/盐/最近14天/降权并传入管线
rep("Sofu/Store/SofuStore+V10.swift",
"""        var input = FiveInput(items: state.items, occasion: occasion, intent: nil,
                              city: weather(on: key) ?? displayCity, ctx: ctx,
                              anchors: AnchorLibrary.current(), dateKey: key,
                              excluding: [], isMale: isMale,
                              styleGroup: style, lockedItemId: lockedId)""",
"""        // 复查修复（12-12）：再点生成必须换新。排除今天生成过的整套（只留主件 id）并推进轮换盐；
        // 最近 14 天的整套不重样，单件按最近穿的降权。
        let mainIds: ([String]) -> [String] = { ids in
            ids.filter { id in itemsById[id].map { !Jewelry.isDecided($0) } ?? true }
        }
        var exclSoft: [[String]] = []
        for s in (plan.genSets ?? []) + (state.choiceSets[curationKey(plan)] ?? []).map({ mainIds($0.ids) }) {
            let ss = s.sorted()
            if !ss.isEmpty, !exclSoft.contains(ss) { exclSoft.append(ss) }
        }
        let keyDate = DateKey.date(key) ?? .now
        let cutoffDay = DateKey.string(keyDate.addingTimeInterval(-14 * 86_400))
        var recentSets: Set<[String]> = []
        var wornPen: [String: Double] = [:]
        for (d, p) in state.plans where d >= cutoffDay && d < key && !p.baseItemIds.isEmpty {
            let ids = mainIds(p.baseItemIds)
            if ids.isEmpty { continue }
            recentSets.insert(ids.sorted())
            let days = Calendar.current.dateComponents([.day], from: DateKey.date(d) ?? keyDate, to: keyDate).day ?? 14
            let w: Double = days <= 3 ? 5 : (days <= 7 ? 3.5 : 2)
            for id in ids { wornPen[id] = min(8, (wornPen[id] ?? 0) + w) }
        }
        for sig in recentOutfitSignatures {
            let ids = mainIds(sig)
            if !ids.isEmpty { recentSets.insert(ids.sorted()) }
        }
        var input = FiveInput(items: state.items, occasion: occasion, intent: nil,
                              city: weather(on: key) ?? displayCity, ctx: ctx,
                              anchors: AnchorLibrary.current(), dateKey: key,
                              excluding: Set(exclSoft), isMale: isMale,
                              styleGroup: style, lockedItemId: lockedId)""")

rep("Sofu/Store/SofuStore+V10.swift",
"""        applyV11(&input, plan: plan)
        if auto {""",
"""        applyV11(&input, plan: plan)
        input.salt = exclSoft.count
        input.recentOutfits = recentSets
        input.wornPenalty = wornPen
        if auto {""")

# 10) V10: 兜底排序器也排除已生成过的整套
rep("Sofu/Store/SofuStore+V10.swift",
"""            var outfits = stylist.rank(occasion, limit: 30, excluding: []).map { $0.itemIds.compactMap { map[$0] } }""",
"""            var outfits = stylist.rank(occasion, limit: 30, excluding: exclSoft).map { $0.itemIds.compactMap { map[$0] } }""")

# 11) V10: 生成成功后把新两套记进 genSets
rep("Sofu/Store/SofuStore+V10.swift",
"""            p2.pack = curations[0].pack
            p2.styleRelaxed = curations[0].styleRelaxed
            state.plans[key] = p2""",
"""            p2.pack = curations[0].pack
            p2.styleRelaxed = curations[0].styleRelaxed
            var hist = (p2.genSets ?? []) + curations.map { mainIds($0.ids).sorted() }
            var seenSets = Set<[String]>()
            hist = hist.filter { seenSets.insert($0).inserted }
            p2.genSets = Array(hist.suffix(20))
            state.plans[key] = p2""")

# 12) 测试追加到文件末尾
tests = '''
// MARK: - 复查修复：再点生成换新、14天不重样、最近穿过降权

@MainActor
struct RegenVarietyTests {
    private func input(items: [Item], salt: Int = 0, excluding: Set<[String]> = [],
                       recent: Set<[String]> = [], penalty: [String: Double] = [:]) -> FiveInput {
        var city = City(name: "上海", district: "徐汇", low: 9, high: 16, sky: "多云", wind: 2)
        city.feelsLow = 7; city.feelsHigh = 15
        var i = FiveInput(items: items, occasion: .commute, intent: .sharp, city: city,
                          ctx: SixContext(occasion: .commute, intent: .sharp, height: 172, bust: 90, waist: 74, hips: 96, coldest: 7),
                          anchors: AnchorFixtures.all(), dateKey: "2026-12-12", excluding: excluding)
        i.salt = salt; i.recentOutfits = recent; i.wornPenalty = penalty
        return i
    }

    @Test func regenExcludingAndSaltChangesResult() {
        let items = Mock.wardrobe(300)
        let r0 = FivePipeline.run(input(items: items))
        #expect(!r0.looks.isEmpty)
        let first = Set(r0.looks.map { $0.ids })
        var prev = first
        var results: [Set<[String]>] = []
        for s in 1...2 {
            let r = FivePipeline.run(input(items: items, salt: s, excluding: prev))
            #expect(!r.looks.isEmpty)
            let got = Set(r.looks.map { $0.ids })
            results.append(got)
            #expect(got.isDisjoint(with: prev))
            prev.formUnion(got)
        }
        #expect(results[0] != results[1])
        // 同 salt、同排除重复跑，结果固定
        let ra = FivePipeline.run(input(items: items, salt: 1, excluding: first))
        #expect(Set(ra.looks.map { $0.ids }) == results[0])
    }

    @Test func recentOutfitPenalized() {
        let items = Mock.wardrobe(300)
        let r0 = FivePipeline.run(input(items: items))
        let first = r0.looks.first!
        let penalty = Dictionary(uniqueKeysWithValues: first.items.map { ($0.id, 8.0) })
        let r1 = FivePipeline.run(input(items: items, recent: [first.ids], penalty: penalty))
        #expect(!r1.looks.isEmpty)
        #expect(!r1.looks.contains { $0.ids == first.ids })
    }
}
'''
p = ROOT / "SofuTests/SofuTests.swift"
s = p.read_text()
assert "struct RegenVarietyTests" not in s
p.write_text(s.rstrip("\n") + "\n" + tests)
print("OK tests appended")
print("ALL DONE")
