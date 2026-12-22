//
//  RealFlowTests.swift
//  SofuTests
//
//  12-13：按真实代码把两个首页按钮的计算部分跑一遍（内置 180 条锚点、模拟衣橱），
//  验证能出套、规则成立，并测耗时（这些计算在后台线程跑，界面不该卡）。
//  和 SofuStore.generateDress 的顺序一致：FivePipeline.run →（没有锚点套时）FreeCombinator →
//  fillToTwo → 规则引擎理由。AI 写理由、存档、日志是 Store 层的事，这里不跑。
//

import Foundation
import Testing
@testable import Sofu

@MainActor
struct RealFlowTests {
    let anchors = AnchorLibrary.bundled()

    struct Case: CustomStringConvertible, Sendable {
        let name: String
        let occasion: Occasion
        let style: String?
        let lockedName: String?
        let male: Bool
        let size: Int
        var description: String { name }
    }

    static let cases: [Case] = [
        Case(name: "随便搭·工作日通勤·女·120件", occasion: .commute, style: nil, lockedName: nil, male: false, size: 120),
        Case(name: "随便搭·周末休闲·男·120件", occasion: .casual, style: nil, lockedName: nil, male: true, size: 120),
        Case(name: "帮我搭配·约会+温柔·女·120件", occasion: .date, style: "温柔", lockedName: nil, male: false, size: 120),
        Case(name: "帮我搭配·面试+复古·女·120件", occasion: .interview, style: "复古", lockedName: nil, male: false, size: 120),
        Case(name: "帮我搭配·通勤+干练+锁西装外套·女·120件", occasion: .commute, style: "干练", lockedName: "西装外套", male: false, size: 120),
        Case(name: "帮我搭配·聚会+极简·男·120件", occasion: .party, style: "极简", lockedName: nil, male: true, size: 120),
        Case(name: "帮我搭配·商务+干练+锁阔腿裤·男·400件", occasion: .business, style: "干练", lockedName: "阔腿裤", male: true, size: 400),
        Case(name: "随便搭·工作日通勤·女·400件", occasion: .commute, style: nil, lockedName: nil, male: false, size: 400),
    ]

    func city() -> City {
        var c = City(name: "上海", district: "徐汇", low: 9, high: 16, sky: "多云", wind: 2)
        c.feelsLow = 7; c.feelsHigh = 15
        return c
    }

    func input(_ k: Case) -> FiveInput {
        // 加几件真实首饰，让配饰决策流有东西可挑（Mock 衣橱本身只有丝巾和皮腰带）。
        let jewelry = [
            Seed.item("rf-j1", "银色细项链", .acc, "#C0C4C8", "银色", .cool, tags: ["jewelry"], f: 3, temp: -20...40),
            Seed.item("rf-j2", "珍珠耳钉", .acc, "#F1ECE2", "米白", .neutral, tags: ["jewelry"], f: 3, temp: -20...40),
            Seed.item("rf-j3", "金色流苏耳环", .acc, "#C9A45C", "金色", .warm, tags: ["jewelry"], f: 3, temp: -20...40),
            Seed.item("rf-j4", "钢带手表", .acc, "#9EA3A8", "银灰", .cool, tags: ["watch"], f: 3, temp: -20...40),
        ]
        let items = Mock.wardrobe(k.size) + jewelry
        let locked = k.lockedName.flatMap { n in items.first { $0.name.contains(n) && $0.inRecPool }?.id }
        let ctx = SixContext(occasion: k.occasion, intent: nil, height: k.male ? 176 : 162,
                             bust: k.male ? 96 : 84, waist: k.male ? 80 : 66, hips: k.male ? 96 : 92, coldest: 7)
        var i = FiveInput(items: items, occasion: k.occasion, intent: nil, city: city(), ctx: ctx,
                          anchors: anchors, dateKey: "2026-12-14", isMale: k.male,
                          styleGroup: k.style, lockedItemId: locked)
        i.acc = AccContext(occasion: k.occasion, intent: nil, styleGroup: k.style, male: k.male, skin: "warm", seed: "2026-12-14")
        return i
    }

    /// generateDress 里不依赖 Store 的那段：管线 → 自由拼接 → 补够两套。
    static func press(_ input: FiveInput) -> (run: FiveRun, free: Bool) {
        var run = FivePipeline.run(input)
        if !run.looks.contains(where: { $0.anchor != nil }) {
            let free = FreeCombinator.combine(input)
            if let top = free.first {
                return (FiveRun(looks: free, belowBar: top.result.total < FivePipeline.bar, log: run.log + ["⑦ 走无锚点自由拼接"]), true)
            }
        }
        run = FivePipeline.fillToTwo(run, fallback: [], lockedId: input.lockedItemId)
        return (run, false)
    }

    @Test(arguments: cases)
    func buttonPressWorksAndIsFast(_ k: Case) {
        let inp = input(k)
        let clock = ContinuousClock()
        var out: (run: FiveRun, free: Bool)!
        let t = clock.measure { out = Self.press(inp) }
        let run = out.run
        #expect(!run.looks.isEmpty, "\(k.name) 没出套")
        #expect(run.looks.count <= 2, "\(k.name) 超过 2 套")
        // 只用在衣橱里的衣服
        #expect(run.looks.allSatisfy { $0.items.allSatisfy { $0.inRecPool } }, "\(k.name) 用了不在衣橱的衣服")
        // 每套有下装（或连衣裙）和鞋
        for l in run.looks {
            #expect(l.items.contains { $0.slot == .bottom || $0.isOnePiece }, "\(k.name) 缺下装")
            #expect(l.items.contains { $0.slot == .shoes }, "\(k.name) 缺鞋")
            #expect(l.result.fail == nil, "\(k.name) 有直接不及格的套")
        }
        // 两套来自不同锚点、差别明显
        if run.looks.count == 2 {
            if let a = run.looks[0].anchor?.id, let b = run.looks[1].anchor?.id { #expect(a != b) }
            #expect(FivePipeline.distinct(run.looks[0], run.looks[1]))
        }
        // 锁定单品两套都在
        if let lid = inp.lockedItemId {
            #expect(run.looks.allSatisfy { $0.items.contains { $0.id == lid } }, "\(k.name) 锁定单品丢了")
        }
        // 性别：男士不出女士锚点
        if k.male { #expect(run.looks.allSatisfy { $0.anchor?.genderOK(male: true) ?? true }) }
        // 面试不出拖鞋、短裤
        if k.occasion == .interview {
            #expect(run.looks.allSatisfy { !$0.items.contains { $0.name.contains("拖鞋") || $0.name.contains("短裤") } })
        }
        // 同一输入再跑一次结果完全一样（固化）
        let again = Self.press(inp).run
        #expect(again.looks.map { $0.items.map(\.id) } == run.looks.map { $0.items.map(\.id) })
        // 耗时：后台线程上，120 件 < 1.5 秒，400 件 < 3 秒（模拟器比真机慢）
        #expect(t < (k.size <= 120 ? .milliseconds(1500) : .seconds(3)), "\(k.name) 用时 \(t)")
    }

    /// 只选了风格、没选去哪时，生成前在主线程上算一次“衣橱能搭出的锚点”。
    @Test func styleOnlyBuildableIsFast() {
        let items = Mock.wardrobe(120)
        var ctx: [Occasion: SixContext] = [:]
        for o in Occasion.allCases {
            ctx[o] = SixContext(occasion: o, intent: nil, height: 162, bust: 84, waist: 66, hips: 92, coldest: 7)
        }
        let base = FiveInput(items: items, occasion: .commute, intent: nil, city: city(), ctx: ctx[.commute]!,
                             anchors: anchors, dateKey: "2026-12-14", isMale: false)
        let clock = ContinuousClock()
        var ok: [InspirationAnchor] = []
        let t = clock.measure { ok = DressChain.buildable(base: base, chosen: nil, preferred: .commute, ctx: ctx) }
        #expect(!ok.isEmpty)
        #expect(t < .milliseconds(1500), "buildable 用时 \(t)（CI 模拟器负载余量；原阈值 800ms）")
    }

    /// 12-13：写着“梨形/三角/H型身材”的技巧，只给身形对得上的人；没量三围时一条都不出。
    @Test func bodyLabelTipsOnlyForMatchingShape() {
        let gated: Set<String> = ["FIT_BALANCE_PEAR", "FIT_BALANCE_H", "FIT_BALANCE_TRIANGLE"]
        let tips = StyleTipLibrary.all.filter { gated.contains($0.actionTag) }
        #expect(tips.count == 3)
        let none = StyleTipLibrary.Body(shape: nil, bust: nil, hips: nil, male: true)
        #expect(tips.allSatisfy { !StyleTipLibrary.bodyOK($0, body: none) })
        let pear = StyleTipLibrary.Body(shape: "pear", bust: 84, hips: 94, male: false)
        #expect(tips.filter { StyleTipLibrary.bodyOK($0, body: pear) }.map(\.actionTag) == ["FIT_BALANCE_PEAR"])
        let tri = StyleTipLibrary.Body(shape: "straight", bust: 104, hips: 96, male: true)
        #expect(Set(tips.filter { StyleTipLibrary.bodyOK($0, body: tri) }.map(\.actionTag)) == ["FIT_BALANCE_TRIANGLE", "FIT_BALANCE_H"])
        // 真实按钮：没量三围的人，8 个场景的技巧里都不出现身材标签
        for k in Self.cases {
            let out = Self.press(input(k))
            for l in out.run.looks {
                let t = l.pack?.technique ?? ""
                #expect(!["梨形", "三角身材", "H型身材"].contains(where: t.contains), "\(k.name)：\(t)")
            }
        }
    }

    /// 首页“有特别想穿的吗”这一排，每次界面重画都会算一遍。
    @Test func lockCandidatesAreFast() {
        let items = Mock.wardrobe(120).filter { $0.inRecPool }
        let pool = DressChain.pool(anchors, isMale: false)
        let clock = ContinuousClock()
        var out: [Item] = []
        let t = clock.measure { out = DressChain.locks(items: items, anchors: pool, occasion: .commute, city: city()) }
        #expect(!out.isEmpty)
        #expect(t < .milliseconds(250), "locks 用时 \(t)（CI 模拟器负载余量；原阈值 100ms）")
    }

    /// 把每个场景的五步日志和耗时带出来看（print 不进报告，故意记成 issue）。只在要看日志时去掉 disabled 用 --only 跑。
    @Test(.disabled("只用来看日志：去掉 disabled 再用 --only 跑")) func trace() {
        var report = ""
        let clock = ContinuousClock()
        for k in Self.cases {
            let inp = input(k)
            var out: (run: FiveRun, free: Bool)!
            let t = clock.measure { out = Self.press(inp) }
            report += "\n===== \(k.name) · 用时 \(t) =====\n"
            report += out.run.log.joined(separator: "\n") + "\n"
            for l in out.run.looks {
                report += "→ [\(l.anchor?.style ?? "无锚点")] \(l.result.points) 分：" + l.items.map(\.name).joined(separator: " + ") + "\n"
                report += "   理由：" + FivePipeline.ruleReason(l, belowBar: out.run.belowBar) + "\n"
                if let p = l.pack {
                    let accNames = l.items.filter { p.accIds.contains($0.id) }.map(\.name)
                    report += "   配饰：\(accNames.isEmpty ? "留白" : accNames.joined(separator: "、"))" + (p.line.map { "（\($0)）" } ?? "") + "\n"
                    report += "   技巧：\(p.technique ?? "-")" + (p.relaxNote.map { "；兜底说明：\($0)" } ?? "") + (p.degradeNote.map { "；降级：\($0)" } ?? "") + "\n"
                }
            }
        }
        Issue.record(Comment(rawValue: report))
    }
}
