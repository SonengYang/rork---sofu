//
//  SofuTests.swift
//  SofuTests
//
//  9.0 六维评分：按规格每条规则一个例子；再用 980 件模拟衣橱跑五步流程并测速。
//

import Foundation
import Testing
@testable import Sofu

// MARK: - Builders

@MainActor
private func mk(_ id: String, _ name: String, _ slot: Slot, _ hex: String = "#808080", f: Int = 3,
                accent: Bool = false, tags: [String] = [], temp: ClosedRange<Int> = -5...35,
                fit: String? = nil, waist: String? = nil, leg: String? = nil, coat: String? = nil,
                structure: String? = nil, sheen: String? = nil, knit: String? = nil, neck: String? = nil,
                ripped: Bool? = nil) -> Item {
    var i = Seed.item(id, name, slot, hex, "色", .neutral, accent: accent, tags: tags, f: f, temp: temp)
    i.fit = fit; i.waistRise = waist; i.legLength = leg; i.coatLength = coat
    i.structure = structure; i.sheen = sheen; i.knit = knit; i.neckline = neck; i.ripped = ripped
    return i
}

private func has(_ d: SixDimScore, _ text: String, _ delta: Int) -> Bool {
    d.lines.contains { $0.text.contains(text) && $0.delta == delta }
}

private func ctx(_ o: Occasion = .casual, intent: DayIntent? = nil, height: Int? = nil,
                 bust: Int? = nil, waist: Int? = nil, hips: Int? = nil) -> SixContext {
    SixContext(occasion: o, intent: intent, height: height, bust: bust, waist: waist, hips: hips, coldest: 15)
}

// MARK: - 比例与合身

@MainActor
struct ProportionTests {
    @Test func highWaistWithShirtTucked() {
        let o = [mk("t", "白衬衫", .top, "#F5F5F0", temp: 10...30), mk("b", "黑西裤", .bottom, "#202020", waist: "high", leg: "cropped")]
        var fail: String?
        let d = SixScore.proportion(o, ctx(), fail: &fail)
        #expect(has(d, "高腰下装配塞衣角", 10))
        #expect(has(d, "九分露踝", 10))
        #expect(fail == nil)
        #expect(d.score == 100)
    }

    @Test func lowRiseFails() {
        let o = [mk("t", "白T恤", .top), mk("b", "牛仔裤", .bottom, waist: "low")]
        var fail: String?
        let d = SixScore.proportion(o, ctx(), fail: &fail)
        #expect(has(d, "低腰下装", -15))
        #expect(fail != nil)
    }

    @Test func stackedAndFloorPants() {
        for leg in ["stacked", "floor"] {
            let o = [mk("t", "白T恤", .top), mk("b", "长裤", .bottom, waist: "mid", leg: leg)]
            var fail: String?
            let d = SixScore.proportion(o, ctx(), fail: &fail)
            #expect(d.lines.contains { $0.delta == -15 }, "\(leg)")
        }
    }

    @Test func coatLength() {
        let base = [mk("t", "白T恤", .top), mk("b", "长裤", .bottom, waist: "mid")]
        var fail: String?
        let short = SixScore.proportion(base + [mk("o", "外套", .outer, coat: "short")], ctx(), fail: &fail)
        #expect(has(short, "短外套不过胯", 5))
        let hip = SixScore.proportion(base + [mk("o", "外套", .outer, coat: "hip")], ctx(), fail: &fail)
        #expect(has(hip, "外套卡在胯部", -10))
        let knee = SixScore.proportion(base + [mk("o", "外套", .outer, coat: "knee")], ctx(), fail: &fail)
        #expect(has(knee, "外套卡在膝盖", -10))
    }

    @Test func dressWithoutWaistFails_beltRescues() {
        let dress = mk("d", "连衣裙", .top, tags: ["onepiece"], waist: "none")
        var fail: String?
        _ = SixScore.proportion([dress], ctx(), fail: &fail)
        #expect(fail != nil)
        var fail2: String?
        let belted = SixScore.proportion([dress, mk("a", "腰带", .acc, tags: ["belt"])], ctx(), fail: &fail2)
        #expect(fail2 == nil)
        #expect(has(belted, "腰带系出腰线", 10))
    }
}

// MARK: - 色彩策略

@MainActor
struct ColourTests {
    @Test func threeColoursOrFewer() {
        let o = [mk("t", "上衣", .top, "#F5F5F0"), mk("b", "裤", .bottom, "#1C2A44"), mk("s", "鞋", .shoes, "#6B3E26")]
        #expect(has(SixScore.colour(o), "全身 3 种颜色", 10))
    }

    @Test func moreThanThreeIsMessy() {
        let o = [mk("t", "上衣", .top, "#E02020"), mk("b", "裤", .bottom, "#2050E0"),
                 mk("s", "鞋", .shoes, "#20C040"), mk("g", "包", .bag, "#F0D020")]
        #expect(has(SixScore.colour(o), "种颜色，杂乱", -15))
    }

    @Test func sixThreeOne() {
        // 外套 + 下装同色（约 70%），上衣辅色，鞋点缀
        let o = [mk("o", "大衣", .outer, "#C4A484", coat: "long"), mk("t", "上衣", .top, "#F5F5F0"),
                 mk("b", "裤", .bottom, "#1C1C1C"), mk("s", "鞋", .shoes, "#8B0000")]
        let c = SixScore.colour(o)
        print("6:3:1 例子：", c.lines)
        // 面积：大衣 0.5、上衣 0.15、裤 0.3、鞋 0.06 → 四组，所以换一个三组例子
        let o3 = [mk("o", "大衣", .outer, "#C4A484", coat: "long"), mk("t", "上衣", .top, "#C8A888"),
                  mk("b", "裤", .bottom, "#1C1C1C"), mk("s", "鞋", .shoes, "#8B0000")]
        #expect(has(SixScore.colour(o3), "主辅点缀约 6:3:1", 10))
    }

    @Test func tonalWithLayering() {
        let o = [mk("t", "米白针织", .top, "#EDE6DA", knit: "fine"), mk("b", "驼色裤", .bottom, "#C9B79C")]
        #expect(has(SixScore.colour(o), "同色系靠", 10))
    }

    @Test func pureSameColourNoLayering() {
        let o = [mk("t", "上衣", .top, "#1E1E1E", structure: "soft", sheen: "matte"),
                 mk("b", "裤", .bottom, "#202020", structure: "soft", sheen: "matte")]
        #expect(has(SixScore.colour(o), "纯同色没有层次", -5))
    }

    @Test func shoeBagEcho() {
        let o = [mk("t", "上衣", .top, "#F5F5F0"), mk("b", "裤", .bottom, "#1C2A44"),
                 mk("s", "鞋", .shoes, "#6B3E26"), mk("g", "包", .bag, "#6E4028")]
        #expect(has(SixScore.colour(o), "颜色呼应", 5))
    }
}

// MARK: - 廓形与量感

@MainActor
struct SilhouetteTests {
    @Test func looseOverSlim() {
        let o = [mk("t", "上衣", .top, fit: "loose"), mk("b", "裤", .bottom, fit: "slim")]
        #expect(has(SixScore.silhouette(o, ctx()), "上松下紧", 10))
    }

    @Test func slimAndSlim() {
        let o = [mk("t", "上衣", .top, fit: "slim"), mk("b", "裤", .bottom, fit: "slim")]
        #expect(has(SixScore.silhouette(o, ctx()), "上下都紧", -10))
    }

    @Test func thickInsideSlimCoat() {
        let o = [mk("t", "粗针毛衣", .top, knit: "chunky"), mk("b", "裤", .bottom),
                 mk("o", "外套", .outer, fit: "slim")]
        #expect(has(SixScore.silhouette(o, ctx()), "内搭厚、外套紧身", -10))
    }

    @Test func thinInsideCrispCoat() {
        let o = [mk("t", "衬衫", .top, temp: 10...30), mk("b", "裤", .bottom),
                 mk("o", "外套", .outer, structure: "crisp")]
        #expect(has(SixScore.silhouette(o, ctx()), "内薄外挺", 10))
    }

    @Test func necklines() {
        #expect(has(SixScore.silhouette([mk("t", "上衣", .top, neck: "v")], ctx()), "V 领留白", 5))
        #expect(has(SixScore.silhouette([mk("t", "上衣", .top, neck: "turtle")], ctx()), "高领堵住脖子", -5))
    }
}

// MARK: - 场景适配

@MainActor
struct SceneTests {
    @Test func interviewBans() {
        let cases: [(Item, String)] = [
            (mk("b", "短裤", .bottom, tags: ["shorts"]), "短裤"),
            (mk("s", "拖鞋", .shoes), "拖鞋"),
            (mk("b", "牛仔裤", .bottom, ripped: true), "破洞"),
        ]
        for (item, why) in cases {
            var o = [mk("t", "白衬衫", .top, f: 4)]
            o.append(item)
            let r = SixScore.score(o, ctx(.interview))
            #expect(r.fail?.contains(why) == true, "\(why)")
            #expect(!r.passed)
        }
    }

    @Test func suitWithSneakers() {
        let o = [mk("t", "白衬衫", .top, f: 4), mk("o", "西装外套", .outer, f: 4), mk("b", "西裤", .bottom, f: 4),
                 mk("s", "老爹鞋", .shoes, f: 2, tags: ["sneakers"])]
        var fail: String?
        let d = SixScore.scene(o, ctx(.commute), fail: &fail)
        #expect(has(d, "西装配运动鞋", -10))
        var fail2: String?
        let bold = SixScore.scene(o, ctx(.commute, intent: .bold), fail: &fail2)
        #expect(has(bold, "选了出挑，放行", 0))
        #expect(!bold.lines.contains { $0.delta == -10 })
    }

    @Test func commuteWithShirt() {
        let o = [mk("t", "白衬衫", .top, f: 3), mk("b", "直筒裤", .bottom, f: 3)]
        var fail: String?
        #expect(has(SixScore.scene(o, ctx(.commute), fail: &fail), "衬衫", 10))
    }
}

// MARK: - 身材修饰

@MainActor
struct BodyTests {
    @Test func noDataIsSixty() {
        let d = SixScore.body([mk("t", "上衣", .top)], ctx())
        #expect(d.score == 60)
        #expect(d.note != nil)
    }

    @Test func pearLightOverDark() {
        let o = [mk("t", "白上衣", .top, "#F5F5F0"), mk("b", "黑裤", .bottom, "#1C1C1C")]
        let d = SixScore.body(o, ctx(height: 165, bust: 84, waist: 66, hips: 96))
        #expect(has(d, "上浅下深", 5))
    }

    @Test func petiteFloorPants() {
        let o = [mk("t", "上衣", .top), mk("b", "阔腿裤", .bottom, leg: "floor")]
        let d = SixScore.body(o, ctx(height: 155))
        #expect(has(d, "拖地裤长", -10))
    }

    @Test func appleTurtleneck() {
        let o = [mk("t", "上衣", .top, neck: "turtle"), mk("b", "裤", .bottom)]
        let d = SixScore.body(o, ctx(height: 165, bust: 90, waist: 82, hips: 92))
        #expect(d.lines.contains { $0.text.hasPrefix("高领") && $0.delta == -10 })
    }
}

// MARK: - 细节与配饰

@MainActor
struct DetailTests {
    @Test func basicsPlusScarf() {
        let o = [mk("t", "上衣", .top, "#F5F5F0"), mk("b", "裤", .bottom, "#1C2A44"), mk("a", "丝巾", .acc, tags: ["scarf"])]
        #expect(has(SixScore.detail(o), "点缀", 5))
    }

    @Test func threeAccentsIsTooMuch() {
        let o = [mk("t", "上衣", .top, "#E02020", accent: true), mk("b", "裤", .bottom, "#2050E0", accent: true),
                 mk("s", "鞋", .shoes, "#20C040", accent: true)]
        #expect(has(SixScore.detail(o), "亮色到处都是", -5))
    }
}

// MARK: - 980 件模拟衣橱

@MainActor
enum Mock {
    static let palette: [(String, String)] = [
        ("#F5F5F0", "白"), ("#1C1C1C", "黑"), ("#C4A484", "驼"), ("#1C2A44", "藏青"), ("#8A8A8A", "灰"),
        ("#EDE6DA", "米白"), ("#6B3E26", "棕"), ("#8B0000", "酒红"), ("#556B2F", "橄榄绿"), ("#D8B4C0", "粉"),
    ]
    struct T { let name: String; let slot: Slot; let f: Int; let temp: ClosedRange<Int>; let tags: [String]; let attrs: (inout Item) -> Void }
    static let templates: [T] = [
        T(name: "府绸衬衫", slot: .top, f: 4, temp: 10...30, tags: []) { $0.neckline = "collar"; $0.structure = "crisp" },
        T(name: "圆领T恤", slot: .top, f: 2, temp: 18...35, tags: []) { $0.neckline = "crew" },
        T(name: "细针织衫", slot: .top, f: 3, temp: 5...22, tags: []) { $0.knit = "fine"; $0.neckline = "v" },
        T(name: "粗针毛衣", slot: .top, f: 2, temp: -5...12, tags: []) { $0.knit = "chunky"; $0.fit = "loose" },
        T(name: "短款针织上衣", slot: .top, f: 3, temp: 12...28, tags: ["short"]) { $0.fit = "slim" },
        T(name: "高腰西裤", slot: .bottom, f: 4, temp: 0...30, tags: []) { $0.waistRise = "high"; $0.legLength = "full" },
        T(name: "直筒牛仔裤", slot: .bottom, f: 2, temp: -5...28, tags: []) { $0.waistRise = "mid"; $0.legLength = "cropped" },
        T(name: "阔腿裤", slot: .bottom, f: 3, temp: 5...30, tags: []) { $0.waistRise = "high"; $0.fit = "loose"; $0.legLength = "full" },
        T(name: "A字半裙", slot: .bottom, f: 3, temp: 10...32, tags: []) { $0.waistRise = "high" },
        T(name: "运动短裤", slot: .bottom, f: 1, temp: 24...38, tags: ["shorts"]) { _ in },
        T(name: "收腰连衣裙", slot: .top, f: 3, temp: 15...32, tags: ["onepiece"]) { $0.waistRise = "high"; $0.structure = "soft" },
        T(name: "西装外套", slot: .outer, f: 4, temp: 8...22, tags: []) { $0.structure = "crisp"; $0.coatLength = "hip" },
        T(name: "短款夹克", slot: .outer, f: 2, temp: 8...20, tags: []) { $0.coatLength = "short" },
        T(name: "长风衣", slot: .outer, f: 3, temp: 5...18, tags: []) { $0.coatLength = "long"; $0.structure = "crisp" },
        T(name: "羽绒服", slot: .outer, f: 2, temp: -20...5, tags: []) { $0.coatLength = "hip" },
        T(name: "乐福鞋", slot: .shoes, f: 4, temp: 0...32, tags: []) { _ in },
        T(name: "小白鞋", slot: .shoes, f: 2, temp: 0...32, tags: ["sneakers", "white"]) { _ in },
        T(name: "短靴", slot: .shoes, f: 3, temp: -10...18, tags: []) { _ in },
        T(name: "拖鞋", slot: .shoes, f: 1, temp: 22...38, tags: []) { _ in },
        T(name: "托特包", slot: .bag, f: 3, temp: -20...40, tags: []) { _ in },
        T(name: "丝巾", slot: .acc, f: 3, temp: -20...40, tags: ["scarf"]) { _ in },
        T(name: "皮腰带", slot: .acc, f: 3, temp: -20...40, tags: ["belt"]) { _ in },
    ]

    static func wardrobe(_ n: Int = 980) -> [Item] {
        (0..<n).map { k in
            let t = templates[k % templates.count]
            let c = palette[(k / templates.count) % palette.count]
            var i = Seed.item("m\(k)", "\(c.1)\(t.name)", t.slot, c.0, c.1, .neutral,
                              accent: c.1 == "酒红" || c.1 == "粉", tags: t.tags, f: t.f, temp: t.temp)
            t.attrs(&i)
            if k % 37 == 0 { i.status = .washing; i.washStartTime = 0 }
            else if k % 41 == 0 { i.status = .dirty }
            else if k % 43 == 0 { i.status = .stored }
            return i
        }
    }
}

@MainActor
struct PipelineTests {
    /// 任务一清空旧锚点；任务二：内置只放这 4 条黄金标准锚点。推荐流程测试仍用 AnchorFixtures（旧 26 条转写）。
    @Test func anchorsBundledGolden4() {
        let a = Array(AnchorLibrary.bundled().prefix(4))
        #expect(a.map(\.id) == ["anchor_f01", "anchor_m01", "anchor_f02", "anchor_u01"])
        #expect(a.allSatisfy { !$0.isDetail })
        // f02 的连衣裙写在 top 槽里，不能被判成细节锚点排除在推荐池外。
        #expect(a[2].slots.first?.type.contains("连衣") == true)
        // m01 配饰颜色串里的“同色”带鞋字，accessory 槽不能被拆成鞋子那一格。
        let mPieces = AnchorParser.pieces(a[1])
        #expect(mPieces.contains { $0.family == .acc })
        #expect(mPieces.filter { $0.family == .shoes }.count == 1)
        #expect(AnchorFixtures.all().count == 26)
    }

    @Test(arguments: [Occasion.commute, .date, .interview, .casual])
    func fiveSteps(_ occasion: Occasion) {
        let items = Mock.wardrobe()
        let anchors = AnchorFixtures.all()
        var city = City(name: "上海", district: "徐汇", low: 9, high: 16, sky: "多云", wind: 2)
        city.feelsLow = 7; city.feelsHigh = 15
        let input = FiveInput(items: items, occasion: occasion, intent: occasion == .commute ? .sharp : nil, city: city,
                              ctx: SixContext(occasion: occasion, intent: nil, height: 158, bust: 84, waist: 66, hips: 92, coldest: 7),
                              anchors: anchors, dateKey: "2026-12-11")
        let clock = ContinuousClock()
        var run: FiveRun!
        let t = clock.measure { run = FivePipeline.run(input) }
        print("===== \(occasion.rawValue) · 980 件 · 用时 \(t) =====")
        run.log.forEach { print($0) }
        for l in run.looks {
            print("→ \(l.anchor?.style ?? "兜底") \(l.result.points) 分：" + l.items.map(\.name).joined(separator: " + "))
        }
        #expect(!run.looks.isEmpty)
        #expect(run.looks.count <= 3)
        #expect(Set(run.looks.compactMap { $0.anchor?.id }).count == run.looks.count)
        #expect(run.looks.allSatisfy { $0.result.passed })
        #expect(run.looks.allSatisfy { $0.items.allSatisfy { $0.inRecPool } })
        if !run.belowBar { #expect(run.looks.allSatisfy { $0.result.total > FivePipeline.bar }) }
        if occasion == .interview {
            #expect(run.looks.allSatisfy { !$0.items.contains { $0.name.contains("拖鞋") || $0.name.contains("短裤") } })
        }
        #expect(t < .seconds(3))
    }

    /// 只用来把五步流程的日志带出来看（print 不进测试报告），故意记成一条 issue。单独用 --only 跑。
    @Test(.disabled("只用来看日志：去掉 disabled 再用 --only 跑")) func report() throws {
        let items = Mock.wardrobe()
        let anchors = AnchorFixtures.all()
        var city = City(name: "上海", district: "徐汇", low: 9, high: 16, sky: "多云", wind: 2)
        city.feelsLow = 7; city.feelsHigh = 15
        var out: [String] = []
        let clock = ContinuousClock()
        let extra = [mk("j1", "银色细项链", .acc, "#C0C4C8", tags: ["jewelry"]), mk("j2", "珍珠耳钉", .acc, "#F1ECE2", tags: ["jewelry"]),
                     mk("j3", "金色流苏耳环", .acc, "#C9A45C", tags: ["jewelry"]), mk("j4", "钢带手表", .acc, tags: ["watch"]),
                     mk("j5", "棒球帽", .acc, "#1C1C1C", tags: ["hat"])]
        let all = items + extra
        for (occasion, intent, style) in [(Occasion.commute, DayIntent.sharp, nil), (.date, .gentle, nil), (.interview, nil, "复古"), (.casual, nil, nil)] as [(Occasion, DayIntent?, String?)] {
            var input = FiveInput(items: all, occasion: occasion, intent: intent, city: city,
                                  ctx: SixContext(occasion: occasion, intent: intent, height: 158, bust: 84, waist: 66, hips: 92, coldest: 7),
                                  anchors: anchors, dateKey: "2026-12-11", styleGroup: style)
            input.acc = AccContext(occasion: occasion, intent: intent, styleGroup: style, male: false, skin: "warm", seed: "2026-12-11")
            var run: FiveRun!
            let t = clock.measure { run = FivePipeline.run(input) }
            out.append("===== \(occasion.rawValue) · 980 件 · 用时 \(t) =====")
            out += run.log
            for l in run.looks {
                out.append("→ \(l.anchor?.style ?? "兜底") \(l.result.points) 分：" + l.items.map(\.name).joined(separator: " + "))
                if let p = l.pack { out.append("   配饰：\(p.accIds) \(p.line ?? "") \(p.note ?? "") | 袜：\(p.sock ?? "-") | 技巧：\(p.technique ?? "-") | 兜底：\(p.relaxNote ?? "-")") }
            }
        }
        var bytes = 0
        let te = try clock.measure { bytes = try JSONEncoder().encode(items).count }
        out.append("===== 编码 980 件：\(te)，\(bytes / 1024) KB =====")
        Issue.record(Comment(rawValue: "REPORT\n" + out.joined(separator: "\n")))
    }

    @Test func encodeSpeed() throws {
        let items = Mock.wardrobe()
        let clock = ContinuousClock()
        var bytes = 0
        let t = try clock.measure { bytes = try JSONEncoder().encode(items).count }
        print("===== 编码 980 件：\(t)，\(bytes / 1024) KB =====")
        #expect(t < .seconds(1))
    }
}


// MARK: - 10.0 配饰挂载 / 明日硬过滤 / 小贴士 / 锚点导入

@MainActor
struct V10Tests {
    private func city() -> City {
        var c = City(name: "上海", district: "徐汇", low: 9, high: 16, sky: "多云", wind: 2)
        c.feelsLow = 7; c.feelsHigh = 15
        return c
    }
    private func input(items: [Item], occasion: Occasion = .date, male: Bool = false,
                       style: String? = nil, locked: String? = nil) -> FiveInput {
        FiveInput(items: items, occasion: occasion, intent: nil, city: city(),
                  ctx: SixContext(occasion: occasion, intent: nil, height: 172, bust: 90, waist: 74, hips: 96, coldest: 7),
                  anchors: AnchorFixtures.all(), dateKey: "2026-12-12",
                  isMale: male, styleGroup: style, lockedItemId: locked)
    }

    // 旧“V 领必配项链 / 男士高领必配项链”按 11 决策流改写：只调取舍，不强制。
    private func acc(_ o: Occasion, male: Bool = false, intent: DayIntent? = nil, declines: Int = 0,
                     seed: String = "2026-12-12", text: String = "") -> AccContext {
        AccContext(occasion: o, intent: intent, styleGroup: nil, text: text, male: male, declines: declines, seed: seed)
    }
    private func jw(_ id: String, _ name: String, _ hex: String = "#C0C4C8") -> Item { mk(id, name, .acc, hex, tags: ["jewelry"]) }
    private func ids(_ r: (items: [Item], pack: AccPack)) -> [String] { r.pack.accIds }

    @Test func commuteVNeckFineChainOnly() {
        let top = mk("t", "黑色针织衫", .top, "#1C1C1C", neck: "v")
        let fine = jw("n", "银色细项链"), pendant = jw("p", "长吊坠项链"), tassel = jw("e", "流苏耳环")
        let r = AccessoryMount.decide(items: [top], pool: [top, fine, pendant, tassel], ctx: acc(.commute), six: nil)
        #expect(ids(r) == ["n"])
        #expect(r.pack.line == AccessoryMount.formalLine)
        let r2 = AccessoryMount.decide(items: [top], pool: [top, pendant, tassel], ctx: acc(.commute), six: nil)
        #expect(ids(r2).isEmpty)
    }

    @Test func dateCrewAllowsTasselNotNecklace() {
        let top = mk("t", "白色圆领T恤", .top, "#F5F5F0", neck: "crew")
        let tassel = jw("e", "流苏耳环"), pearl = jw("n", "珍珠项链", "#F1ECE2")
        let r = AccessoryMount.decide(items: [top], pool: [top, tassel, pearl], ctx: acc(.date), six: nil)
        #expect(ids(r).contains("e"))
        #expect(!ids(r).contains("n"))
        #expect(r.pack.line == AccessoryMount.shineLine)
    }

    @Test func casualNeverPearlNecklace() {
        let top = mk("t", "白色V领T恤", .top, "#F5F5F0", neck: "v")
        let pearl = jw("n", "珍珠项链", "#F1ECE2")
        let cap = mk("h", "棒球帽", .acc, "#1C1C1C", tags: ["hat"])
        let sport = mk("w", "运动手表", .acc, "#1C1C1C", tags: ["watch"])
        var kept = 0
        for d in 1...20 {
            let r = AccessoryMount.decide(items: [top], pool: [top, pearl, cap, sport], ctx: acc(.casual, seed: "2026-12-\(d)"), six: nil)
            #expect(!ids(r).contains("n"))
            #expect(Set(ids(r)).isSubset(of: ["h", "w"]))
            if !ids(r).isEmpty { kept += 1 }
        }
        #expect(kept < 20) // 默认留白的概率最高
    }

    @Test func sharpSilverGentlePearl() {
        let top = mk("t", "白色圆领T恤", .top, "#F5F5F0", neck: "crew")
        let silver = jw("s", "银色几何耳环"), pearl = jw("g", "金色珍珠耳环", "#D8C08A")
        let pool = [top, silver, pearl]
        #expect(ids(AccessoryMount.decide(items: [top], pool: pool, ctx: acc(.date, intent: .sharp), six: nil)) == ["s"])
        #expect(ids(AccessoryMount.decide(items: [top], pool: pool, ctx: acc(.date, intent: .gentle), six: nil)) == ["g"])
    }

    @Test func complexTopNoNecklaceOrEarrings() {
        let top = mk("t", "印花荷叶边上衣", .top, "#8B0000", neck: "v")
        let nk = jw("n", "银色细项链"), ear = jw("e", "流苏耳环"), ring = jw("r", "素圈戒指")
        for o in [Occasion.commute, .date, .party, .casual] {
            let r = AccessoryMount.decide(items: [top], pool: [top, nk, ear, ring], ctx: acc(o), six: nil)
            #expect(!ids(r).contains("n") && !ids(r).contains("e"))
        }
        #expect(ids(AccessoryMount.decide(items: [top], pool: [top, nk, ear, ring], ctx: acc(.date), six: nil)) == ["r"])
    }

    /// 任务二·减法留白：大面积印花 / 运动场景 / 极简风格时整套不出配饰，并给留白提示。
    @Test func subtractionBlankTriggers() {
        let ring = jw("r", "素圈戒指")
        let printTop = mk("t", "大面积印花上衣", .top, "#8B0000", neck: "v")
        let r1 = AccessoryMount.decide(items: [printTop, ring], pool: [printTop, ring], ctx: acc(.date), six: nil)
        #expect(ids(r1).isEmpty)
        #expect(r1.items.map(\.id) == ["t"])   // 已在套里的决策流配饰也剔除，不渲染
        #expect(r1.pack.blankLine?.contains("无需配饰点缀") == true)

        let top = mk("t2", "白色T恤", .top, "#F5F5F0", neck: "crew")
        let sport = mk("w", "运动手表", .acc, "#1C1C1C", tags: ["watch"])
        let r2 = AccessoryMount.decide(items: [top], pool: [top, sport], ctx: acc(.casual, text: "下午去跑步"), six: nil)
        #expect(ids(r2).isEmpty && r2.pack.blankLine?.contains("运动") == true)

        var minimal = acc(.date); minimal.styleGroup = "极简"
        let ear = jw("e", "流苏耳环")
        let r3 = AccessoryMount.decide(items: [top], pool: [top, ear], ctx: minimal, six: nil)
        #expect(ids(r3).isEmpty && r3.pack.blankLine?.contains("极简") == true)
    }

    /// 任务三：「帮我搭配」和「随便搭」都给 2 套，锚点不同、差别明显；锚点不够时从兜底补，锁定单品必在。
    static func taskThreeRun(style: String?, locked: String? = nil) -> FiveRun {
        let items = Mock.wardrobe(300)
        var city = City(name: "上海", district: "徐汇", low: 9, high: 16, sky: "多云", wind: 2)
        city.feelsLow = 7; city.feelsHigh = 15
        let input = FiveInput(items: items, occasion: .commute, intent: nil, city: city,
                              ctx: SixContext(occasion: .commute, intent: nil, height: 162, bust: 84, waist: 66, hips: 92, coldest: 7),
                              anchors: AnchorLibrary.bundled(), dateKey: "2026-12-12",
                              styleGroup: style, lockedItemId: locked)
        let run = FivePipeline.run(input)
        let tops = items.filter { $0.slot == .top && !$0.isOnePiece }.prefix(6)
        let bottoms = items.filter { $0.slot == .bottom }.prefix(6)
        let shoes = items.filter { $0.slot == .shoes }.prefix(2)
        var outfits: [[Item]] = []
        for t in tops { for b in bottoms { for sh in shoes { outfits.append([t, b, sh]) } } }
        let fb = FivePipeline.scoreFallback(outfits, ctx: input.ctx, input: input)
        return FivePipeline.fillToTwo(run, fallback: fb.looks, lockedId: locked)
    }

    @Test(arguments: [String?.none, "干练", "复古"])
    func taskThreeTwoDistinctLooks(_ style: String?) {
        let run = Self.taskThreeRun(style: style)
        #expect(run.looks.count == 2)
        guard run.looks.count == 2 else { return }
        #expect(FivePipeline.distinct(run.looks[0], run.looks[1]))
        let anchors = run.looks.compactMap { $0.anchor?.id }
        #expect(Set(anchors).count == anchors.count)
        print("任务三 \(style ?? "随便搭")：" + run.looks.map { "\($0.anchor?.style ?? "兜底") " + $0.items.map(\.name).joined(separator: "+") }.joined(separator: " / "))
    }

    @Test func taskThreeFillKeepsLockAndDistinct() {
        let a = mk("t1", "白色T恤", .top, "#F5F5F0", neck: "crew")
        let b = mk("b1", "黑色西裤", .bottom, "#1C1C1C")
        let b2 = mk("b2", "卡其阔腿裤", .bottom, "#C3A57A")
        let b3 = mk("b3", "藏青直筒裤", .bottom, "#1F2A44")
        let t2 = mk("t2", "酒红针织衫", .top, "#7B1E2B", neck: "crew")
        let ctx = SixContext(occasion: .commute, intent: nil, height: 162, bust: 84, waist: 66, hips: 92, coldest: 7)
        let first = FiveLook(anchor: nil, items: [a, b], result: SixScore.score([a, b], ctx), mapping: [])
        let same = FiveLook(anchor: nil, items: [a, b], result: SixScore.score([a, b], ctx), mapping: [])
        let noLock = FiveLook(anchor: nil, items: [t2, b3], result: SixScore.score([t2, b3], ctx), mapping: [])
        let withLock = FiveLook(anchor: nil, items: [a, b2], result: SixScore.score([a, b2], ctx), mapping: [])
        // 两套一样：第二套被换掉
        let r = FivePipeline.fillToTwo(FiveRun(looks: [first, same], belowBar: false, log: []), fallback: [noLock], lockedId: nil)
        #expect(r.looks.count == 2 && r.looks[1].items.map(\.id) == ["t2", "b3"])
        // 锁定 T 恤：不含它的兜底不能补
        let r2 = FivePipeline.fillToTwo(FiveRun(looks: [first], belowBar: false, log: []), fallback: [noLock, withLock], lockedId: "t1")
        #expect(r2.looks.count == 2 && r2.looks[1].items.map(\.id) == ["t1", "b2"])
        // 实在补不出：如实只给 1 套
        let r3 = FivePipeline.fillToTwo(FiveRun(looks: [first], belowBar: false, log: []), fallback: [same], lockedId: nil)
        #expect(r3.looks.count == 1)
    }

    /// 任务二·配饰非强制：锚点 accessory 只是提示，衣橱里没有合适的就省略，不出配饰卡内容。
    @Test func accessoryNotFoundOmitted() {
        let top = mk("t", "白色V领衬衫", .top, "#F5F5F0", neck: "v")
        let r = AccessoryMount.decide(items: [top], pool: [top], ctx: acc(.date), six: nil)
        #expect(ids(r).isEmpty)
        #expect(r.items.map(\.id) == ["t"])
        #expect(r.pack.line == nil && r.pack.blankLine == nil)
    }

    @Test func ruggedPearlSilkySilver() {
        let knit = mk("t", "粗棒针织毛衣", .top, "#EDE6DA", neck: "v")
        let pearl = jw("p", "珍珠项链", "#F1ECE2"), thick = jw("c", "金色粗链项链", "#C9A45C")
        #expect(ids(AccessoryMount.decide(items: [knit], pool: [knit, pearl, thick], ctx: acc(.date), six: nil)) == ["p"])
        let satin = mk("t2", "缎面衬衫", .top, "#EDE6DA", neck: "v")
        let silver = jw("s", "银色细项链"), gold = jw("g", "金色吊坠项链", "#C9A45C")
        #expect(ids(AccessoryMount.decide(items: [satin], pool: [satin, silver, gold], ctx: acc(.date), six: nil)) == ["s"])
    }

    @Test func threeDeclinesLeaveBlankPerScene() {
        let top = mk("t", "白色圆领T恤", .top, "#F5F5F0", neck: "crew")
        let ear = jw("e", "流苏耳环")
        #expect(ids(AccessoryMount.decide(items: [top], pool: [top, ear], ctx: acc(.date, declines: 3), six: nil)).isEmpty)
        #expect(!ids(AccessoryMount.decide(items: [top], pool: [top, ear], ctx: acc(.date, declines: 0), six: nil)).isEmpty)
    }

    @Test func maleShirtGetsWatchNoForcedNecklace() {
        let top = mk("t", "白色商务衬衫", .top, "#F5F5F0", neck: "collar")
        let watch = mk("w", "钢带手表", .acc, "#C0C4C8", tags: ["watch"])
        let nk = jw("n", "银色细项链")
        #expect(ids(AccessoryMount.decide(items: [top], pool: [top, watch, nk], ctx: acc(.commute, male: true), six: nil)) == ["w"])
        let turtle = mk("t2", "黑色高领毛衣", .top, "#1C1C1C", neck: "turtle")
        let r = AccessoryMount.decide(items: [turtle], pool: [turtle], ctx: acc(.commute, male: true), six: nil)
        #expect(ids(r).isEmpty && r.pack.note == nil)
    }

    @Test func noCollarAndOffShoulderDontTriggerNecklace() {
        for name in ["无领背心", "一字肩上衣"] {
            let top = mk("t", name, .top, "#F5F5F0")
            let nk = jw("n", "银色细项链")
            #expect(!ids(AccessoryMount.decide(items: [top], pool: [top, nk], ctx: acc(.date), six: nil)).contains("n"))
        }
    }

    @Test func formalNeverHatOrSunglasses() {
        let top = mk("t", "白色圆领T恤", .top, "#F5F5F0", neck: "crew")
        let cap = mk("h", "棒球帽", .acc, tags: ["hat"]), sun = mk("g", "墨镜", .acc, tags: ["glasses"])
        for o in [Occasion.commute, .interview, .client, .business, .wedding] {
            var c = acc(o); c.sunny = true
            #expect(ids(AccessoryMount.decide(items: [top], pool: [top, cap, sun], ctx: c, six: nil)).isEmpty)
        }
        var cloudy = acc(.date); cloudy.sunny = false
        #expect(!ids(AccessoryMount.decide(items: [top], pool: [top, sun], ctx: cloudy, six: nil)).contains("g"))
        var round = acc(.date); round.faceShape = "圆脸"
        let beret = mk("b", "贝雷帽", .acc, tags: ["hat"]), rg = mk("r", "圆框眼镜", .acc, tags: ["glasses"])
        #expect(ids(AccessoryMount.decide(items: [top], pool: [top, beret, rg], ctx: round, six: nil)).isEmpty)
    }

    @Test func skinTonePicksMetal() {
        let top = mk("t", "白色圆领T恤", .top, "#F5F5F0", neck: "crew")
        let silver = jw("s", "银色耳环"), gold = jw("g", "金色耳环", "#C9A45C")
        var warm = acc(.date); warm.skin = "warm"
        var cool = acc(.date); cool.skin = "cool"
        let rw = AccessoryMount.decide(items: [top], pool: [top, silver, gold], ctx: warm, six: nil)
        let rc = AccessoryMount.decide(items: [top], pool: [top, silver, gold], ctx: cool, six: nil)
        #expect(ids(rw) == ["g"] && rw.pack.note?.contains("金色") == true)
        #expect(ids(rc) == ["s"] && rc.pack.note?.contains("银色") == true)
        // 没有对应金属时照样推已有的
        #expect(ids(AccessoryMount.decide(items: [top], pool: [top, silver], ctx: warm, six: nil)) == ["s"])
    }

    @Test func mainPiecesUnchangedWithAccessories() {
        var items = Mock.wardrobe()
        items += [jw("j1", "银色细项链"), jw("j2", "珍珠耳钉", "#F1ECE2"), mk("j3", "钢带手表", .acc, tags: ["watch"])]
        for o in [Occasion.commute, .date] {
            let plain = FivePipeline.run(input(items: items, occasion: o))
            var with = input(items: items, occasion: o)
            with.acc = acc(o)
            let decided = FivePipeline.run(with)
            func main(_ r: FiveRun) -> [[String]] {
                r.looks.map { $0.items.filter { !Jewelry.isDecided($0) }.map(\.id) }
            }
            #expect(main(plain) == main(decided))
            #expect(decided.looks.allSatisfy { $0.items.filter { $0.slot == .acc }.count <= 3 })
            #expect(decided.looks.allSatisfy { $0.result.passed })
        }
    }

    /// 任务四：脏衣篓、洗护中、已收纳的绝不进推荐结果。
    @Test func dirtyAndWashingNeverRecommended() {
        var items = Mock.wardrobe(220)
        let states: [ClothingStatus] = [.dirty, .washing, .stored]
        for k in items.indices where k % 3 == 0 { items[k].status = states[(k / 3) % 3] }
        for occ in [Occasion.commute, .casual, .date] {
            let run = FivePipeline.run(input(items: items, occasion: occ))
            #expect(!run.looks.isEmpty)
            #expect(run.looks.allSatisfy { $0.items.allSatisfy { $0.inRecPool } })
        }
    }

    @Test func lockedItemInEveryLook() {
        let items = Mock.wardrobe()
        let locked = items.first { $0.slot == .top && $0.inRecPool }
        #expect(locked != nil)
        let run = FivePipeline.run(input(items: items, style: "干练", locked: locked!.id))
        #expect(!run.looks.isEmpty)
        #expect(run.looks.allSatisfy { $0.items.contains { $0.id == locked!.id } })
    }

    @Test func styleHardFilter() {
        let items = Mock.wardrobe()
        let run = FivePipeline.run(input(items: items, style: "温柔"))
        #expect(!run.looks.isEmpty)
        #expect(run.looks.allSatisfy { $0.anchor?.inStyleGroup("温柔") != false })
    }

    @Test func detailAnchorsNeverFormLooks() {
        let items = Mock.wardrobe()
        let run = FivePipeline.run(input(items: items))
        #expect(run.looks.allSatisfy { $0.anchor?.isDetail != true })
    }

    /// 任务一：只认新结构（slots）；旧格式（style + items 字符串）整条跳过。
    @Test func anchorNewStructureOnly() {
        let new = #"[{"id":"n1","anchorHash":"h1","gender":"female","category":"轻熟通勤","scene":["通勤"],"bodyType":["通用"],"designParams":{"formality":"linear"},"slots":[{"slot":"top","type":"衬衫","color":"白色","fit":"合身"},{"slot":"bottom","type":"阔腿裤","color":"卡其","fit":"宽松"},{"slot":"accessory","type":"皮带+包袋+表带","color":"棕色","fit":"同色"}],"tips":"衣角塞进去"}]"#
        let old = #"[{"id":"look_01","style":"轻熟通勤","scene":["通勤"],"designParams":{},"items":"白衬衫 + 西裤","tips":""}]"#
        let a = AnchorLibrary.decode(Data(new.utf8))
        #expect(a.count == 1)
        #expect(a[0].style == "轻熟通勤" && a[0].slots.count == 3 && a[0].anchorHash == "h1")
        #expect(!a[0].isDetail)
        #expect(a[0].items.contains("皮带、包袋、表带"))
        let pieces = AnchorParser.pieces(a[0])
        #expect(pieces.contains { $0.family == .pants && $0.colourName == "卡其" && $0.fit == "loose" })
        #expect(AnchorLibrary.decode(Data(old.utf8)).isEmpty)
        let f = AnchorFixtures.all()
        #expect(f.contains { $0.id == "anchor_d01" && $0.gender == "female" && $0.isDetail })
        #expect(f.contains { $0.id == "anchor_m08" && $0.gender == "male" })
    }

    @Test func dailyTipStableWithinDayAndTrendDay() {
        let outfit = [mk("t", "白衬衫", .top, "#F5F5F0", neck: "collar")]
        let a = DailyTip.pick(dateKey: "2026-12-11", outfit: outfit, trends: [])
        let b = DailyTip.pick(dateKey: "2026-12-11", outfit: outfit, trends: [])
        #expect(a == b)
        let c = DailyTip.pick(dateKey: "2026-12-14", outfit: outfit, trends: ["巧克力棕大火"])
        #expect(c.body == "巧克力棕大火")
    }

    @Test func pipelineTechniqueFromStyleTipLibrary() {
        let items = Mock.wardrobe()
        let r1 = FivePipeline.run(input(items: items))
        let r2 = FivePipeline.run(input(items: items))
        let looks = r1.looks
        #expect(!looks.isEmpty)
        for (a, b) in zip(looks, r2.looks) { #expect(a.pack?.technique == b.pack?.technique) }
        for l in looks {
            guard let p = l.pack else { continue }
            if let id = p.techniqueId {
                let tip = StyleTipLibrary.all.first { $0.id == id }
                #expect(tip.map { $0.tipTexts.contains(p.technique ?? "") } == true)
                #expect(tip?.imagePromptModifier == p.techniquePrompt)
                #expect(tip.map { StyleTipLibrary.matching(l.items, occasion: .date).contains($0) } == true)
            } else {
                #expect(StyleTipLibrary.matching(l.items, occasion: .date).isEmpty)
                #expect(p.technique == AccessoryMount.technique(l.anchor))
            }
        }
    }

    @Test func pipelineDeterministicSameDay() {
        let items = Mock.wardrobe()
        let r1 = FivePipeline.run(input(items: items))
        let r2 = FivePipeline.run(input(items: items))
        #expect(r1.looks.map { $0.items.map(\.id) } == r2.looks.map { $0.items.map(\.id) })
    }
}

// MARK: - 11 痛点 / 试穿细节 / 脏污 / 缺件池 / 今日输入 / 冷启动 / 袜子 / 文案检查

@MainActor
struct V11Tests {
    private func six(_ pains: [String]) -> SixContext {
        SixContext(occasion: .casual, intent: nil, height: nil, bust: nil, waist: nil, hips: nil, coldest: 15, pains: pains)
    }

    @Test func painsPearShouldersLegs() {
        let o = [mk("t", "白色上衣", .top, "#F5F5F0"), mk("b", "黑色A字半裙", .bottom, "#1C1C1C")]
        let pear = SixScore.body(o, six(["pear"]))
        #expect(pear.lines.contains { $0.text.hasPrefix("上浅下深") })
        let none = SixScore.body(o, six([]))
        #expect(none.lines.isEmpty && none.score == 60)
        let sh = SixScore.body([mk("t", "泡泡袖上衣", .top), mk("b", "西裤", .bottom)], six(["shoulders"]))
        #expect(has(sh, "泡泡袖", -10))
        let legs = SixScore.body([mk("t", "上衣", .top), mk("b", "阔腿裤", .bottom)], six(["legs"]))
        #expect(has(legs, "阔腿", 5))
        #expect(SixScore.body(o, six(["belly"])).lines.allSatisfy { !$0.text.hasPrefix("上浅下深") })
    }

    @Test func tryOnDetailWords() {
        let shirt = mk("s", "白衬衫", .top, "#F5F5F0", neck: "collar")
        let sweater = mk("k", "灰色毛衣", .top, "#8A8A8A", neck: "crew")
        let nk = mk("n", "银色细项链", .acc, tags: ["jewelry"])
        let pants = mk("b", "高腰西裤", .bottom, "#1C1C1C", waist: "high")
        let rich = TryOnDetail.text([shirt, sweater, pants, nk]) ?? ""
        #expect(rich.contains("necklace"))
        #expect(rich.contains("Layered"))
        let bare = TryOnDetail.text([mk("t", "白色T恤", .top), mk("b", "牛仔裤", .bottom, waist: "mid")]) ?? ""
        #expect(!bare.contains("Accessories") && !bare.contains("Layered"))
    }

    @Test func dirtSettle() {
        let tee = mk("t", "白色T恤", .top), pants = mk("b", "黑色西裤", .bottom), shoes = mk("s", "小白鞋", .shoes)
        let base = DirtEngine.settle(items: [tee, pants, shoes], warmest: 20, humidity: 50, text: "")
        #expect(base["t"] == 40 && base["b"] == 10 && base["s"] == nil)
        #expect(DirtEngine.settle(items: [tee], warmest: 30, humidity: 50, text: "")["t"] == 70)
        #expect(DirtEngine.settle(items: [tee], warmest: 20, humidity: 80, text: "")["t"] == 70)
        #expect(DirtEngine.settle(items: [tee, pants], warmest: 20, humidity: 50, text: "下班去健身")["t"] == 100)
        let half = DirtEngine.settle(items: [tee, pants], warmest: 20, humidity: 50, text: "开车去办公室")
        #expect(half["t"] == 20 && half["b"] == 5)
        let shirt = mk("m", "白衬衫", .top)
        #expect(DirtEngine.settle(items: [shirt], warmest: 20, humidity: 50, text: "")["m"] == 20)
        var coat = mk("c", "风衣", .outer); coat.dirt = 75
        #expect(DirtEngine.needsAir(coat))
        coat.dirt = 40
        #expect(!DirtEngine.needsAir(coat))
    }

    @Test func gapPoolThreshold() {
        #expect(!GapPool.qualifies(sets: 2, ratio: 1))
        #expect(!GapPool.qualifies(sets: 3, ratio: 0.4))
        #expect(GapPool.qualifies(sets: 3, ratio: 0.6))
        let tops = (0..<4).map { mk("t\($0)", "纯色V领上衣\($0)", .top, "#1C1C1C", neck: "v") }
        let bottoms = [mk("b", "黑色西裤", .bottom)]
        let pool = GapPool.pool(wardrobe: tops + bottoms, wishlist: [], snoozed: [:], today: "2026-12-14", male: false, skin: "warm")
        #expect(pool.contains { $0.cand.name == "金色极简细项链" })
        let cool = GapPool.pool(wardrobe: tops + bottoms, wishlist: [], snoozed: [:], today: "2026-12-14", male: false, skin: "cool")
        #expect(cool.contains { $0.cand.name == "银色细项链" })
        // 录入一条项链后，首饰品类马上拿掉
        let owned = GapPool.pool(wardrobe: tops + bottoms + [mk("n", "银色细项链", .acc, tags: ["jewelry"])], wishlist: [],
                                 snoozed: [:], today: "2026-12-14", male: false, skin: "warm")
        #expect(!owned.contains { $0.cand.key == "neck" })
        // 暂时不需要：30 天内不出
        let snoozed = GapPool.pool(wardrobe: tops + bottoms, wishlist: [], snoozed: ["neck": "2027-01-13"], today: "2026-12-14",
                                   male: false, skin: "warm")
        #expect(!snoozed.contains { $0.cand.key == "neck" })
        let card = GapPool.card(pool.first { $0.cand.key == "neck" }!, week: "2026-12-14")
        #expect(card.partners.count <= 3)
        #expect(!AccessoryMount.mustWords.contains(where: card.why.contains))
    }

    @Test func todayParserLocal() {
        let a = TodayParser.local("去公司开会，想要干练一点")
        #expect(a.occasion == .commute && a.intent == .sharp)
        let b = TodayParser.local("周末逛街随性些")
        #expect(b.occasion == .casual && b.intent == .relaxed)
        #expect(TodayParser.local("今天好冷").tempShift == -3)
        #expect(TodayParser.local("怕热").tempShift == 3)
        #expect(TodayParser.local("嗯").occasion == .casual)
    }

    @Test func coldStart() {
        let few = (0..<4).map { mk("t\($0)", "上衣\($0)", .top) } + [mk("s", "鞋", .shoes), mk("g", "包", .bag)]
        #expect(ColdStart.needed(few))
        #expect(!ColdStart.needed(few + [mk("b", "裤子", .bottom)]))
        let made = ColdStart.cells.map { ColdStart.item($0.options[0]) }
        #expect(made.count == 6 && made.allSatisfy { $0.templateAdded == true && $0.owned })
    }

    @Test func socks() {
        let dark = mk("s", "黑色皮鞋", .shoes, "#1C1C1C"), white = mk("w", "小白鞋", .shoes, "#F5F5F0", tags: ["sneakers"])
        let top = mk("t", "白衬衫", .top, "#F5F5F0")
        let cropped = mk("b", "九分西裤", .bottom, "#1C1C1C", leg: "cropped")
        #expect(SockAdvisor.advise(items: [top, cropped, dark], occasion: .commute, male: false, warmest: 18)?.contains("隐形船袜") == true)
        let skirt = mk("k", "黑色短裙", .bottom, "#1C1C1C")
        #expect(SockAdvisor.advise(items: [top, skirt, dark], occasion: .commute, male: false, warmest: 8)?.contains("厚打底袜") == true)
        #expect(SockAdvisor.advise(items: [top, skirt, dark], occasion: .interview, male: false, warmest: 18)?.contains("裸色丝袜") == true)
        #expect(SockAdvisor.advise(items: [top, skirt, dark], occasion: .interview, male: true, warmest: 18)?.contains("丝袜") != true)
        let trousers = mk("b2", "黑色西裤", .bottom, "#1C1C1C", leg: "full")
        #expect(SockAdvisor.advise(items: [top, trousers, dark], occasion: .commute, male: false, warmest: 18)?.contains("深色") == true)
        let grey = mk("b3", "灰色西裤", .bottom, "#8A8A8A", leg: "full")
        #expect(SockAdvisor.advise(items: [mk("t2", "蓝衬衫", .top, "#3D5A80"), grey, white], occasion: .commute, male: false, warmest: 18)?.contains("浅色鞋") == true)
        #expect(SockAdvisor.advise(items: [top, trousers, white], occasion: .casual, male: false, warmest: 18)?.contains("彩色袜") == true)
        #expect(SockAdvisor.advise(items: [top, trousers], occasion: .casual, male: false, warmest: 18) == nil)
    }

    @Test func sanitizeAndStyleNotes() {
        let fb = "本地文案"
        #expect(AccessoryMount.sanitize("因为你穿了 V 领，所以必须戴项链", fallback: fb) == fb)
        #expect(AccessoryMount.sanitize("这套通勤装很利落", fallback: fb) == "这套通勤装很利落")
        #expect(AccessoryMount.sanitize("配上锚点里的珍珠项链", wardrobe: [mk("x", "白衬衫", .top)], anchorItems: "白衬衫、珍珠项链", fallback: fb) == fb)
        let used = StyleElements.note(group: "复古", occasion: .interview, used: ["咖色"], wardrobeHas: true)
        #expect(used == "今天没有找到完全匹配的复古面试装，但我为你保留了正式感，并加入了复古的【咖色】元素。")
        let none = StyleElements.note(group: "复古", occasion: .interview, used: [], wardrobeHas: false)
        #expect(none.contains("衣橱里还没有复古元素的单品") && none.contains("咖色针织或格纹西装"))
    }

    @Test func itemBands() {
        var i = mk("t", "衬衫", .top, f: 2, temp: 12...20)
        #expect(ItemBands.tempIndex(i) == 2)
        ItemBands.setScene("通勤", on: &i)
        #expect(i.formality == 2)
        ItemBands.setScene("正式场合", on: &i)
        #expect(i.formality == 4)
        ItemBands.setTemp(0, on: &i)
        #expect(i.minTemp == -20 && i.maxTemp == 0)
        ItemBands.setThickness("厚款", on: &i)
        #expect(i.thickness == "厚实" && i.warmth == 4 && i.minTemp == -20)
    }

    @Test func fatigueDropsHeelsAndTight() {
        var items = Mock.wardrobe()
        items += (0..<6).map { mk("h\($0)", "黑色细跟高跟鞋\($0)", .shoes, "#1C1C1C", f: 4, temp: 0...30) }
        items += (0..<6).map { mk("l\($0)", "黑色紧身打底裤\($0)", .bottom, "#1C1C1C", f: 2, temp: 0...25) }
        var city = City(name: "上海", district: "徐汇", low: 9, high: 16, sky: "多云", wind: 2)
        city.feelsLow = 7; city.feelsHigh = 15
        var input = FiveInput(items: items, occasion: .date, intent: nil, city: city,
                              ctx: SixContext(occasion: .date, intent: nil, height: 165, bust: 86, waist: 68, hips: 92, coldest: 7),
                              anchors: AnchorFixtures.all(), dateKey: "2026-12-12")
        input.fatigue = true
        let run = FivePipeline.run(input)
        #expect(!run.looks.isEmpty)
        #expect(run.looks.allSatisfy { !$0.items.contains { FivePipeline.isHeel($0) || FivePipeline.isTight($0) } })
        #expect(run.looks.allSatisfy { !FivePipeline.tiring($0.items) })
        // 面试凑不齐时退回正常推荐，不会空
        input.occasion = .interview
        input.ctx = SixContext(occasion: .interview, intent: nil, height: 165, bust: 86, waist: 68, hips: 92, coldest: 7)
        #expect(!FivePipeline.run(input).looks.isEmpty)
    }

    @Test func interviewRetroFallback() {
        var city = City(name: "上海", district: "徐汇", low: 9, high: 16, sky: "多云", wind: 2)
        city.feelsLow = 7; city.feelsHigh = 15
        let input = FiveInput(items: Mock.wardrobe(), occasion: .interview, intent: nil, city: city,
                              ctx: SixContext(occasion: .interview, intent: nil, height: 165, bust: 86, waist: 68, hips: 92, coldest: 7),
                              anchors: AnchorFixtures.all(), dateKey: "2026-12-12", styleGroup: "复古")
        let run = FivePipeline.run(input)
        #expect(!run.looks.isEmpty)
        #expect(run.looks.allSatisfy { $0.result.passed })
        #expect(run.looks.allSatisfy { !$0.items.contains { $0.name.contains("拖鞋") || $0.name.contains("短裤") } })
        let relaxed = run.looks.filter(\.styleRelaxed)
        if !relaxed.isEmpty {
            #expect(relaxed.allSatisfy { $0.pack?.relaxNote?.contains("保留了正式感") == true })
            #expect(relaxed.contains { $0.pack?.relaxNote?.contains("【") == true })
        }
        #expect(run.looks.contains { $0.pack?.relaxNote?.contains("【咖色】") == true })

        // 衣橱里一件复古元素都没有：如实文案
        let plain = Mock.wardrobe().filter { !StyleElements.has($0, "复古") }
        var noRetro = input; noRetro.items = plain
        let run2 = FivePipeline.run(noRetro)
        #expect(run2.looks.allSatisfy { $0.result.passed })
        #expect(run2.looks.filter(\.styleRelaxed).allSatisfy { $0.pack?.relaxNote?.contains("衣橱里还没有复古元素的单品") == true })
        #expect(StyleElements.note(group: "复古", occasion: .interview, used: [], wardrobeHas: false)
                == "今天没有找到完全匹配的复古面试装，我保留了正式感。衣橱里还没有复古元素的单品，添置一件咖色针织或格纹西装就能穿出来。")

        // 风格锚点够用的组合不走兜底
        var commute = input; commute.occasion = .commute; commute.styleGroup = "干练"
        commute.ctx = SixContext(occasion: .commute, intent: nil, height: 165, bust: 86, waist: 68, hips: 92, coldest: 7)
        #expect(FivePipeline.run(commute).looks.allSatisfy { !$0.styleRelaxed && $0.pack?.relaxNote == nil })
    }
}

// MARK: - 任务四：脏衣篓确认与 48 小时冷却

@MainActor
struct HamperTests {
    private func store(_ items: [Item]) -> SofuStore {
        let s = SofuStore()
        s.state = AppState()
        s.state.items = items
        return s
    }
    private func st(_ s: SofuStore, _ id: String) -> ClothingStatus? { s.state.items.first { $0.id == id }?.status }

    @Test func hamperLeavesPoolImmediately() {
        let s = store([mk("a", "白衬衫", .top), mk("b", "黑西裤", .bottom)])
        #expect(SofuStore.usable(s.state.items[0], skip: []))
        s.toHamper(["a"])
        #expect(st(s, "a") == .dirty)
        #expect(!SofuStore.usable(s.state.items[0], skip: []))
        #expect(!s.recPool(s.todayKey).contains { $0.id == "a" })
    }

    @Test func confirmSplitsPickedAndRest() {
        let s = store([mk("a", "白衬衫", .top), mk("b", "黑西裤", .bottom), mk("c", "T恤", .top)])
        s.toHamper(["a", "b"])
        let now = Date(timeIntervalSince1970: 1_000_000)
        s.confirmHamper(washing: ["a"], now: now)
        #expect(st(s, "a") == .washing)
        #expect(s.state.items[0].washStartTime == now.timeIntervalSince1970)
        #expect(st(s, "b") == .clean)
        #expect(st(s, "c") == .clean)
        #expect(s.hamperItems.isEmpty)
    }

    @Test func exitAndWearAgain() {
        let s = store([mk("a", "白衬衫", .top), mk("b", "黑西裤", .bottom)])
        s.state.items[0].dirt = 60
        s.toHamper(["a", "b"])
        s.wearAgain(["a"])
        #expect(st(s, "a") == .clean && s.state.items[0].dirt == 60)
        s.exitHamper()
        #expect(st(s, "b") == .clean)
    }

    @Test func cooldown48Hours() {
        let s = store([mk("a", "白衬衫", .top)])
        s.state.items[0].dirt = 100
        s.toHamper(["a"])
        let t0 = Date(timeIntervalSince1970: 2_000_000)
        s.sendToWash(["a"], now: t0)
        #expect(s.state.items[0].dirt == 0)
        s.releaseWashed(now: t0.addingTimeInterval(47 * 3600))
        #expect(st(s, "a") == .washing)
        #expect(!SofuStore.usable(s.state.items[0], skip: []))
        let back = s.releaseWashed(now: t0.addingTimeInterval(48 * 3600))
        #expect(back.map(\.id) == ["a"])
        #expect(st(s, "a") == .clean && s.state.items[0].washStartTime == nil)
    }

    @Test func legacyWashingStartsTimerNow() {
        let s = store([mk("a", "白衬衫", .top)])
        s.state.items[0].status = .washing
        let now = Date(timeIntervalSince1970: 3_000_000)
        s.releaseWashed(now: now)
        #expect(st(s, "a") == .washing && s.state.items[0].washStartTime == now.timeIntervalSince1970)
    }

    @Test func weeklyTextAdapts() {
        #expect(SofuStore.weeklyText(name: "金色细项链", partners: ["白T", "灰毛衣", "黑西装"])
                == "尝试加点【金色细项链】换换风格吧，它能搭配你衣橱里的【白T】、【灰毛衣】和【黑西装】。")
        #expect(SofuStore.weeklyText(name: "X", partners: ["A", "B"]) == "尝试加点【X】换换风格吧，它能搭配你衣橱里的【A】和【B】。")
        #expect(SofuStore.weeklyText(name: "X", partners: ["A"]) == "尝试加点【X】换换风格吧，它能搭配你衣橱里的【A】。")
        #expect(SofuStore.weeklyText(name: "X", partners: []) == "尝试加点【X】换换风格吧。")
    }

    @Test func weeklyAckHidesThisWeek() {
        let s = store([])
        var v = s.v11
        v.weekly = WeeklyCard(week: GapPool.monday(s.today), category: "neck", name: "金色细项链", lead: "", why: "", partners: [])
        s.v11 = v
        #expect(s.weeklyCard != nil)
        s.ackWeekly()
        #expect(s.weeklyCard == nil)
        #expect(s.v11.snoozed["neck"] == nil)
    }
}


// MARK: - 任务五：双轨画像

@MainActor
struct StyleProfileTests {
    private func ev(_ date: String, _ scene: String, styles: [String] = [], colors: [String] = []) -> StyleTagEvidence {
        StyleTagEvidence(date: date, source: "photo", scene: scene, tags: StyleTagSet(styles: styles, colors: colors))
    }

    @Test func decayCurve() {
        #expect(StyleProfileEngine.decay(ageDays: 30) == 1)
        #expect(abs(StyleProfileEngine.decay(ageDays: 200) - 0.64) < 0.001)
        #expect(StyleProfileEngine.decay(ageDays: 400) == 0.05)
    }

    @Test func tracksByWeekday() {
        let t = StyleProfileEngine.build([ev("2026-12-01", "weekend", styles: ["复古"]),
                                          ev("2026-12-02", "work", styles: ["温柔"])], today: "2026-12-12")!
        #expect(t.track(for: "2026-12-12").kind == "weekend")   // 周六
        #expect(t.track(for: "2026-12-09").kind == "workday")   // 周三
        #expect(t.weekend.styles["极简"] == nil)                 // 周末没有工作日偏置
        #expect((t.workday.styles["极简"] ?? 0) >= 0.3)
        #expect(t.weekend.styles["复古"] == 1)
        #expect(StyleProfileEngine.build([], today: "2026-12-12") == nil)
    }

    @Test func oldEvidenceWeighsLess() {
        let t = StyleProfileEngine.build([ev("2025-06-01", "weekend", styles: ["甜美"]),
                                          ev("2026-12-05", "weekend", styles: ["街头"])], today: "2026-12-12")!
        #expect(t.weekend.styles["街头"] == 1)
        #expect((t.weekend.styles["甜美"] ?? 1) < 0.1)
    }

    @Test func anchorRankUnchangedWithoutStyle() {
        let a = AnchorFixtures.all()
        let r1 = AnchorRanker.rank(a, occasion: .casual, intent: nil, coldest: 9, warmest: 16, dateKey: "2026-12-12", limit: 26)
        let r2 = AnchorRanker.rank(a, occasion: .casual, intent: nil, coldest: 9, warmest: 16, dateKey: "2026-12-12", limit: 26, style: nil)
        #expect(r1.map(\.anchor.id) == r2.map(\.anchor.id))
        #expect(r1.map(\.score) == r2.map(\.score))
    }

    @Test func retroPreferenceLiftsRetroAnchors() {
        let a = AnchorFixtures.all()
        let retro = Set(a.filter { $0.inFamily("复古") }.map(\.id))
        #expect(!retro.isEmpty)
        let track = StyleTrack(kind: "weekend", styles: ["复古": 1])
        let base = AnchorRanker.rank(a, occasion: .casual, intent: nil, coldest: 9, warmest: 16, dateKey: "2026-12-12", limit: 26)
        let lifted = AnchorRanker.rank(a, occasion: .casual, intent: nil, coldest: 9, warmest: 16, dateKey: "2026-12-12", limit: 26, style: track)
        func best(_ r: [AnchorRanker.Ranked]) -> Int { r.firstIndex { retro.contains($0.anchor.id) } ?? 99 }
        #expect(best(lifted) <= best(base))
        let hit = lifted.first { retro.contains($0.anchor.id) }!
        #expect(hit.why.contains { $0.contains("合你的周末偏好") })
    }

    @Test func pipelineUnchangedWithoutTrack() {
        let items = Mock.wardrobe()
        var city = City(name: "上海", district: "徐汇", low: 9, high: 16, sky: "多云", wind: 2)
        city.feelsLow = 7; city.feelsHigh = 15
        let input = FiveInput(items: items, occasion: .casual, intent: nil, city: city,
                              ctx: SixContext(occasion: .casual, intent: nil, height: 158, bust: 84, waist: 66, hips: 92, coldest: 7),
                              anchors: AnchorFixtures.all(), dateKey: "2026-12-12")
        var with = input
        with.styleTrack = nil
        let a = FivePipeline.run(input).looks.map { $0.items.map(\.id) }
        let b = FivePipeline.run(with).looks.map { $0.items.map(\.id) }
        #expect(a == b)
        #expect(!a.isEmpty)
    }

    @Test func profileAndJournalCompat() throws {
        var p = Profile()
        p.preferredStyleTags = [ev("2026-12-01", "work", styles: ["干练"], colors: ["黑"])]
        let back = try JSONDecoder().decode(Profile.self, from: JSONEncoder().encode(p))
        #expect(back.preferredStyleTags == p.preferredStyleTags)
        let old = try JSONDecoder().decode(Profile.self, from: JSONEncoder().encode(Profile()))
        #expect(old.preferredStyleTags == nil)
        let j = try JSONDecoder().decode(JournalEntry.self, from: Data(#"{"id":"a","date":"2026-12-01","img":"x"}"#.utf8))
        #expect(j.liked == nil)
    }
}

@MainActor
struct TaskSixTests {
    @Test func styleTipsLoadFromBundle() {
        let all = StyleTipLibrary.all
        #expect(all.count == 64)
        #expect(Set(all.map(\.id)).count == all.count)
        #expect(all.allSatisfy { $0.tipTexts.count >= 2 && !$0.triggerConditions.isEmpty })
        #expect(all.allSatisfy { t in t.tipTexts.allSatisfy { x in !x.isEmpty && !AccessoryMount.mustWords.contains(where: x.contains) } })
    }

    @Test func styleTipAndOrMatching() {
        let tip = StyleTip(id: "x", triggerConditions: ["衬衫|T恤", "裤"], actionTag: "TUCK_IN", visualLevel: "top", tipText: "塞一角")
        let shirt = mk("a", "白衬衫", .top)
        let tee = mk("b", "黑色T恤", .top)
        let pants = mk("c", "西装裤", .bottom)
        let skirt = mk("d", "半身裙", .bottom)
        #expect(StyleTipLibrary.matching([shirt, pants], in: [tip]) == [tip])
        #expect(StyleTipLibrary.matching([tee, pants], in: [tip]) == [tip])
        #expect(StyleTipLibrary.matching([shirt, skirt], in: [tip]).isEmpty)
    }

    @Test func styleTipDerivedWords() {
        let tip = StyleTip(id: "y", triggerConditions: ["高领", "宽松"], actionTag: "TUCK_IN", visualLevel: "top", tipText: "t")
        let knit = mk("a", "毛衣", .top, fit: "loose", neck: "turtle")
        #expect(StyleTipLibrary.matching([knit], in: [tip]) == [tip])
        let slim = mk("b", "毛衣", .top, fit: "slim", neck: "turtle")
        #expect(StyleTipLibrary.matching([slim], in: [tip]).isEmpty)
    }

    @Test func styleTipPickPrefersSpecificAndIsStable() {
        let outfit = [mk("a", "宽松高领毛衣", .top, fit: "loose", neck: "turtle"), mk("b", "牛仔裤", .bottom)]
        let a = StyleTipLibrary.pick(for: outfit, seed: "2026-12-12")
        let b = StyleTipLibrary.pick(for: outfit, seed: "2026-12-12")
        #expect(a != nil && a == b)
        #expect(a?.triggerConditions.count == 2)
    }

    @Test func dailyTipUsesLibrary() {
        let outfit = [mk("t", "白衬衫", .top, "#F5F5F0", neck: "collar")]
        let tip = DailyTip.pick(dateKey: "2026-12-12", outfit: outfit, trends: [])
        if tip.kind == "穿搭检查点" {
            #expect(StyleTipLibrary.all.contains { $0.tipText == tip.body })
        }
    }

    @Test func oldAccPackDecodes() throws {
        let p = try JSONDecoder().decode(AccPack.self, from: Data(#"{"accIds":[],"technique":"外套敞开穿"}"#.utf8))
        #expect(p.technique == "外套敞开穿")
        #expect(p.techniqueId == nil && p.techniqueTag == nil)
    }

    @Test func accessoryRulesLoadFromBundle() {
        let all = AccessoryRuleLibrary.all
        #expect(all.count == 15)
        #expect(Set(all.map(\.id)).count == all.count)
        #expect(all.allSatisfy { r in r.absenceTips.count >= 2 && r.absenceTips.allSatisfy { !$0.contains("必须") } })
    }

    @Test func accessoryRuleMatching() {
        let v = mk("a", "针织衫", .top, neck: "v")
        let ctx = AccessoryRuleLibrary.context(items: [v], scene: "通勤", skinTone: "warm", gender: "female")
        #expect(ctx["neckline"] == "V领" && ctx["skin"] == "暖皮" && ctx["gender"] == "女")
        let ids = AccessoryRuleLibrary.matching(ctx).map(\.id)
        #expect(ids.first == "work_v_fine")
        #expect(ids.contains("work_stud_f") && ids.contains("warm_gold"))
        #expect(!ids.contains("party_v_pendant") && !ids.contains("work_watch_m"))
        let print = mk("b", "碎花衬衫", .top, neck: "v")
        let p = AccessoryRuleLibrary.matching(AccessoryRuleLibrary.context(items: [print], scene: "约会"))
        #expect(p.first?.id == "print_ring")
        let denim = mk("c", "牛仔衬衫", .top)
        #expect(AccessoryRuleLibrary.matching(AccessoryRuleLibrary.context(items: [denim], scene: "休闲")).contains { $0.id == "rough_pearl" })
    }
}

// MARK: - 任务七：客观数据推算

@MainActor
struct TaskSevenTests {
    private func six(leg: String = "standard", arm: String = "standard", shape: String? = nil) -> SixContext {
        SixContext(occasion: .casual, intent: nil, height: 160, bust: nil, waist: nil, hips: nil, coldest: 15,
                   pains: [], legStatus: leg, armStatus: arm, shape: shape)
    }

    @Test func legAndArmThresholds() {
        #expect(ProportionCalculator.calc(height: 160, leg: 90, arm: nil, bust: nil, waist: nil, hips: nil).legStatus == "short")
        #expect(ProportionCalculator.calc(height: 160, leg: 96, arm: nil, bust: nil, waist: nil, hips: nil).legStatus == "standard")
        #expect(ProportionCalculator.calc(height: 160, leg: 102, arm: nil, bust: nil, waist: nil, hips: nil).legStatus == "long")
        #expect(ProportionCalculator.calc(height: 160, leg: nil, arm: 46, bust: nil, waist: nil, hips: nil).armStatus == "short")
        #expect(ProportionCalculator.calc(height: 160, leg: nil, arm: 53, bust: nil, waist: nil, hips: nil).armStatus == "standard")
        #expect(ProportionCalculator.calc(height: 160, leg: nil, arm: 58, bust: nil, waist: nil, hips: nil).armStatus == "long")
    }

    @Test func absurdOrMissingFallsBackToStandard() {
        let p = ProportionCalculator.calc(height: 160, leg: 60, arm: 900, bust: nil, waist: nil, hips: nil)
        #expect(p == .standard)
        #expect(ProportionCalculator.calc(height: nil, leg: 90, arm: 46, bust: nil, waist: nil, hips: nil) == .standard)
        #expect(ProportionCalculator.from(Profile()) == .standard)
    }

    @Test func shapeFromMeasurements() {
        #expect(ProportionCalculator.shape(bust: 84, waist: 66, hips: 96) == "pear")
        #expect(ProportionCalculator.shape(bust: 90, waist: 82, hips: 92) == "apple")
        #expect(ProportionCalculator.shape(bust: 86, waist: 62, hips: 88) == "hourglass")
        #expect(ProportionCalculator.shape(bust: 86, waist: 72, hips: 90) == "straight")
        #expect(ProportionCalculator.shape(bust: nil, waist: 66, hips: 90) == nil)
    }

    @Test func onlyMeasuredThreeCount() {
        var p = Profile()
        p.bust = 84; p.waist = 66; p.hips = 96
        #expect(ProportionCalculator.from(p).shape == nil)
        p.measured = ["bust", "waist", "hips"]
        #expect(ProportionCalculator.from(p).shape == "pear")
    }

    @Test func parseThree() {
        #expect(ProportionCalculator.parseThree("84-64-88")! == (84, 64, 88))
        #expect(ProportionCalculator.parseThree("84 / 64 / 88")! == (84, 64, 88))
        #expect(ProportionCalculator.parseThree("84－64－88")! == (84, 64, 88))
        #expect(ProportionCalculator.parseThree("84-64") == nil)
        #expect(ProportionCalculator.parseThree("8-6-8") == nil)
        #expect(ProportionCalculator.parseThree("") == nil)
    }

    @Test func promptLine() {
        let pants = mk("b", "黑色西裤", .bottom)
        let skirt = mk("s", "黑色半裙", .bottom)
        let short = ProportionCalculator.calc(height: 160, leg: 90, arm: 50, bust: nil, waist: nil, hips: nil)
        let a = ProportionCalculator.promptLine(short, height: 160, weight: 50, outfit: [mk("t", "白衬衫", .top), pants])
        #expect(a.contains("shorter leg proportion relative to body"))
        #expect(a.contains("wearing high-waisted trousers to elongate legs"))
        #expect(!a.contains("standard realistic human body"))
        let b = ProportionCalculator.promptLine(short, height: 160, weight: 50, outfit: [skirt])
        #expect(b.contains("high-waisted skirt"))
        let none = ProportionCalculator.promptLine(.standard, height: 165, weight: 52, outfit: [pants])
        #expect(none.contains("standard realistic human body") && none.contains("165 cm") && none.contains("52 kg"))
        #expect(!none.contains("shorter"))
        for s in [a, b, none] {
            #expect(s.contains("Confident posture") && s.contains("flawless glowing skin"))
        }
    }

    @Test func shortLegsFavourHighWaistPositively() {
        let tucked = [mk("t", "白衬衫", .top, "#F5F5F0"), mk("b", "黑西裤", .bottom, "#202020", waist: "high")]
        var fail: String?
        let s = SixScore.proportion(tucked, six(leg: "short"), fail: &fail)
        #expect(has(s, "高腰版型完美优化了你的上下身比例，视觉拉长5公分", 10))
        let mid = [mk("t", "白衬衫", .top, "#F5F5F0"), mk("b", "黑西裤", .bottom, "#202020", waist: "mid")]
        var f2: String?
        #expect(SixScore.proportion(tucked, six(leg: "short"), fail: &fail).score
                > SixScore.proportion(mid, six(leg: "short"), fail: &f2).score)
        var f3: String?
        _ = SixScore.proportion([mk("t", "上衣", .top), mk("b", "低腰牛仔裤", .bottom, waist: "low")], six(leg: "short"), fail: &f3)
        #expect(f3 != nil)
        // 标准比例：没有这条加分，结果和改动前一样
        var f4: String?
        let std = SixScore.proportion(tucked, six(), fail: &f4)
        #expect(!std.lines.contains { $0.text.contains("视觉拉长") })
        #expect(std.score == SixScore.proportion(tucked, ctx(height: 160), fail: &f4).score)
    }

    @Test func shortArmsFavourMidSleevesAndCuff() {
        var mid = mk("t", "七分袖针织衫", .top); mid.sleeve = "七分袖"
        var fail: String?
        let s = SixScore.proportion([mid, mk("b", "西裤", .bottom)], six(arm: "short"), fail: &fail)
        #expect(s.lines.contains { $0.text.contains("七分袖") && $0.delta == 5 })
        let items = [mk("t", "白衬衫", .top), mk("b", "西裤", .bottom)]
        #expect(StyleTipLibrary.pick(for: items, seed: "2026-12-12", prefer: "CUFF")?.actionTag == "CUFF")
    }

    @Test func positiveCopyOnly() {
        let o = [mk("t", "白上衣", .top, "#F5F5F0"), mk("b", "黑色包臀裙", .bottom, "#1C1C1C", fit: "slim")]
        let banned = ["腿短", "短腿", "手短", "腿粗", "梨形", "苹果", "小个子", "胯宽"]
        for c in [six(leg: "short", arm: "short", shape: "pear"), six(shape: "apple")] {
            var fail: String?
            let lines = SixScore.score(o, c).dims.flatMap(\.lines) + SixScore.proportion(o, c, fail: &fail).lines
            #expect(lines.allSatisfy { l in !banned.contains(where: l.text.contains) })
        }
    }

    @Test func oldProfileDecodes() throws {
        let p = try JSONDecoder().decode(Profile.self, from: Data(#"{"height":165,"bodyPains":["pear"]}"#.utf8))
        #expect(p.legLengthCm == nil && p.armLengthCm == nil && p.height == 165)
        var q = p; q.legLengthCm = 96; q.armLengthCm = 52
        let r = try JSONDecoder().decode(Profile.self, from: JSONEncoder().encode(q))
        #expect(r.legLengthCm == 96 && r.armLengthCm == 52)
    }
}

// MARK: - 任务六第二、三节：自由拼接兜底、局部替换与负反馈

@MainActor
struct TaskSixFallbackTests {
    private func city() -> City {
        var c = City(name: "上海", district: "徐汇", low: 12, high: 20, sky: "多云", wind: 2)
        c.feelsLow = 12; c.feelsHigh = 20
        return c
    }
    private func input(_ items: [Item], occasion: Occasion = .casual, locked: String? = nil) -> FiveInput {
        FiveInput(items: items, occasion: occasion, intent: nil, city: city(),
                  ctx: SixContext(occasion: occasion, intent: nil, height: 165, bust: 86, waist: 68, hips: 92, coldest: 12),
                  anchors: AnchorFixtures.all(), dateKey: "2026-12-12", lockedItemId: locked)
    }
    private func wardrobe() -> [Item] {
        [mk("t1", "白衬衫", .top, "#F5F5F0", f: 3, temp: 5...28),
         mk("t2", "灰色针织衫", .top, "#9A9A9A", f: 3, temp: 5...25),
         mk("b1", "黑色直筒西裤", .bottom, "#202020", f: 3, temp: 0...30),
         mk("b2", "深蓝牛仔裤", .bottom, "#2C3E5C", f: 2, temp: 0...30),
         mk("s1", "黑色乐福鞋", .shoes, "#1C1C1C", f: 3, temp: -5...35),
         mk("o1", "驼色风衣", .outer, "#B08A60", f: 3, temp: 5...22)]
    }
    private func piece(_ raw: String, _ fam: PieceFamily, hex: String?, sub: [[String]], main: Bool = true) -> AnchorPiece {
        AnchorPiece(raw: raw, family: fam, subtype: sub, colourName: nil, colourHex: hex, materials: [],
                    fit: nil, waistHigh: false, accKind: nil, isMain: main)
    }

    @Test func matchDegreeFormula() throws {
        let a = try #require(AnchorFixtures.all().first)
        let occ = a.scene.compactMap { AnchorRanker.occasions(for: $0).first }.first ?? .casual
        let shirt = mk("t", "白衬衫", .top, "#F5F5F0")
        let good = FivePipeline.matchDegree([(piece("白衬衫", .top, hex: "#F5F5F0", sub: [["衬衫"]]), shirt)], anchor: a, occasion: occ)
        #expect(abs(good - 1) < 0.01)
        let bad = FivePipeline.matchDegree([(piece("红色卫衣", .top, hex: "#C0202A", sub: [["卫衣"]]), shirt)], anchor: a, occasion: occ)
        #expect(bad < FreeCombinator.matchBar)
        // 配件不算进匹配度
        let accOnly = FivePipeline.matchDegree([(piece("包", .bag, hex: nil, sub: [], main: false), mk("g", "包", .bag))], anchor: a, occasion: occ)
        #expect(accOnly == 0)
    }

    @Test func pipelineLooksCarryMatch() {
        let run = FivePipeline.run(input(Mock.wardrobe()))
        #expect(run.looks.allSatisfy { $0.anchor == nil || (0...1).contains($0.match) })
    }

    @Test func freeUsesOnlyCleanAndIsFixed() {
        var items = wardrobe()
        var dirty = mk("t3", "条纹T恤", .top, "#E0E0E0", f: 2); dirty.status = .dirty
        var disliked = mk("b3", "卡其休闲裤", .bottom, "#C3B091", f: 2); disliked.userDisliked = true
        items += [dirty, disliked]
        let looks = FreeCombinator.combine(input(items))
        #expect(!looks.isEmpty && looks.count <= 2)
        #expect(looks.allSatisfy { $0.free && $0.anchor == nil })
        #expect(looks.allSatisfy { l in l.items.allSatisfy { $0.inRecPool && $0.userDisliked != true } })
        #expect(looks.allSatisfy { $0.items.contains { $0.slot == .top } && $0.items.contains { $0.slot == .bottom } })
        if looks.count == 2 { #expect(FivePipeline.distinct(looks[0], looks[1])) }
        #expect(FreeCombinator.combine(input(items)).map(\.ids) == looks.map(\.ids))
    }

    @Test func lockedOuterGetsInnerAndBottom() {
        let looks = FreeCombinator.combine(input(wardrobe(), locked: "o1"))
        #expect(!looks.isEmpty)
        for l in looks {
            #expect(l.items.contains { $0.id == "o1" })
            #expect(l.items.contains { $0.slot == .top && !$0.isOnePiece })
            #expect(l.items.contains { $0.slot == .bottom })
        }
    }

    @Test func lockedBottomKept() {
        let looks = FreeCombinator.combine(input(wardrobe(), locked: "b2"))
        #expect(!looks.isEmpty && looks.allSatisfy { l in l.items.contains { $0.id == "b2" } && !l.items.contains { $0.id == "b1" } })
    }

    @Test func emptyWithoutBottoms() {
        let items = wardrobe().filter { $0.slot != .bottom }
        #expect(FreeCombinator.combine(input(items)).isEmpty)
    }

    @Test func dislikedFilteredExceptLocked() {
        var items = Mock.wardrobe()
        guard let idx = items.firstIndex(where: { $0.slot == .bottom && $0.inRecPool }) else { return }
        items[idx].userDisliked = true
        let id = items[idx].id
        let run = FivePipeline.run(input(items))
        #expect(run.looks.allSatisfy { !$0.ids.contains(id) })
        #expect(run.log.contains { $0.contains("多次不想穿") })
        let lockedRun = FivePipeline.run(input(items, locked: id))
        #expect(!lockedRun.log.contains { $0.contains("多次不想穿") })
    }

    // MARK: 第三节

    private func store(_ items: [Item]) -> SofuStore {
        let s = SofuStore()
        s.state = AppState()
        s.state.items = items
        return s
    }

    @Test func replacementPrefersSimilarColourAndThickness() {
        var thin = mk("t1", "白衬衫", .top, "#F5F5F0", temp: 5...28); thin.warmth = 2
        var near = mk("t2", "米白衬衫", .top, "#EFE8DA", temp: 5...28); near.warmth = 2
        var far = mk("t3", "红色衬衫", .top, "#C0202A", temp: 5...28); far.warmth = 2
        var thick = mk("t4", "奶白衬衫", .top, "#F2EEE4", temp: 5...28); thick.warmth = 5
        let b = mk("b1", "黑色直筒西裤", .bottom, "#202020", temp: 0...30)
        let s = store([thin, near, far, thick, b])
        #expect(SofuStore.similar(near, to: thin))
        #expect(!SofuStore.similar(far, to: thin))
        #expect(!SofuStore.similar(thick, to: thin))
        let plan = DayPlan(date: s.todayKey, occasion: .casual, baseItemIds: ["t1", "b1"])
        let rep = s.replacement(for: thin, in: [thin, b], plan: plan)
        #expect(rep?.id == "t2")
    }

    @Test func noReplacementMessage() {
        let t = mk("t1", "白衬衫", .top, "#F5F5F0")
        let b = mk("b1", "黑色直筒西裤", .bottom, "#202020")
        let shoes = mk("s1", "黑色乐福鞋", .shoes, "#1C1C1C")
        let s = store([t, b, shoes])
        var plan = DayPlan(date: s.displayKey, occasion: .casual, baseItemIds: ["t1", "b1", "s1"])
        plan.solid = true
        s.state.plans[s.displayKey] = plan
        let msg = s.quickReplace("s1", action: .skip)
        #expect(msg.hasPrefix(SofuStore.noReplacement))
        #expect(s.state.plans[s.displayKey]?.baseItemIds.contains("s1") == false)
        #expect(s.state.plans[s.displayKey]?.baseItemIds.contains("t1") == true)
    }

    @Test func replacedToastFormat() {
        let t = mk("t1", "白衬衫", .top, "#F5F5F0", temp: 5...28)
        let t2 = mk("t2", "浅蓝衬衫", .top, "#BCD4E6", temp: 5...28)
        let b = mk("b1", "黑色直筒西裤", .bottom, "#202020")
        let s = store([t, t2, b])
        var plan = DayPlan(date: s.displayKey, occasion: .casual, baseItemIds: ["t1", "b1"])
        plan.solid = true
        s.state.plans[s.displayKey] = plan
        let msg = s.quickReplace("t1", action: .hamper)
        #expect(msg == "已为你替换了一件【浅蓝衬衫】。")
        #expect(s.state.plans[s.displayKey]?.baseItemIds.contains("b1") == true)
    }

    @Test func threeSkipsMarkDisliked() {
        let s = store([mk("a", "白衬衫", .top), mk("b", "黑西裤", .bottom)])
        _ = s.quickReplace("a", action: .skip)
        _ = s.quickReplace("a", action: .skip)   // 同一天第二次不计
        #expect(s.v11.skipCount["a"] == 1)
        for _ in 0..<2 {
            var v = s.v11; v.skipped = [:]; s.v11 = v   // 模拟换了一天
            _ = s.quickReplace("a", action: .skip)
        }
        #expect(s.v11.skipCount["a"] == 3)
        #expect(s.state.items[0].userDisliked == true)
        var v = s.v11; v.skipped = [:]; s.v11 = v
        #expect(!SofuStore.usable(s.state.items[0], skip: []))
        #expect(!s.recPool(s.todayKey).contains { $0.id == "a" })
        s.restoreRecommend("a")
        #expect(s.state.items[0].userDisliked == nil && s.v11.skipCount["a"] == nil)
        #expect(SofuStore.usable(s.state.items[0], skip: []))
    }

    @Test func oldDataDecodes() throws {
        let item = try JSONDecoder().decode(Item.self, from: JSONEncoder().encode(mk("a", "白衬衫", .top)))
        #expect(item.userDisliked == nil)
        let v = try JSONDecoder().decode(V11State.self, from: Data(#"{"fatigue":{"2026-12-12":1}}"#.utf8))
        #expect(v.skipCount.isEmpty && v.fatigue["2026-12-12"] == 1)
    }
}

// MARK: - 任务八：测量说明文案、拍照品类引导、配饰材质确认

@MainActor
struct TaskEightTests {
    @Test func measureHelpCopy() {
        #expect(BodyMeasureSection.helpBody(.leg) == "从肚脐眼的位置开始，垂直量到脚底。（这是决定腰线比例的黄金位置）")
        #expect(BodyMeasureSection.helpBody(.arm) == "手臂自然下垂，从肩膀最外侧突出的骨头量到手腕处的小骨头。")
        let three = BodyMeasureSection.helpBody(.three)
        #expect(three.contains("最高点") && three.contains("最细处") && three.contains("最宽处"))
    }

    @Test func captureGuideMapping() {
        #expect(CaptureGuideKind.topOuter.hint.contains("虚线"))
        #expect(CaptureGuideKind.bottom.hint.contains("腰头对齐上方虚线"))
        #expect(CaptureGuideKind.shoes.hint.contains("鞋头"))
        #expect(CaptureGuideKind.jewelry.hint.contains("硬币"))
        #expect(CaptureGuideKind.bag.hint.contains("肩带"))
        #expect(CaptureGuideKind.glasses.hint.contains("框型"))
        #expect(CaptureGuideKind.watch.hint.contains("表带材质"))
        #expect(CaptureGuideKind.belt.hint.contains("皮带扣"))
        #expect(CaptureGuideKind.hat.hint.contains("帽檐"))
        #expect(CaptureGuideKind.allCases.allSatisfy { !$0.hint.isEmpty && !$0.label.isEmpty })
        #expect(CaptureGuideKind.genericHint.contains("纯色背景"))
        // 辅助线形状：上装/下装是两条虚线，戒指耳环是硬币圆框，皮带是大圆框，其余是取景框
        #expect(CaptureGuideKind.topOuter.overlayKind == .twoLines)
        #expect(CaptureGuideKind.bottom.overlayKind == .twoLines)
        #expect(CaptureGuideKind.jewelry.overlayKind == .coinCircle)
        #expect(CaptureGuideKind.belt.overlayKind == .largeCircle)
        #expect(CaptureGuideKind.glasses.overlayKind == .frame)
    }

    @Test func accessoryMetalConfirm() {
        var j = mk("j", "戒指", .acc); j.tags = ["jewelry"]
        #expect(ItemReviewForm.needsMetalConfirm(j))
        #expect(ItemReviewForm.metalConfirmOptions(j).map(\.label) == ["银", "金", "珍珠", "亚克力"])
        var b = mk("b", "皮带", .acc); b.tags = ["belt"]
        #expect(ItemReviewForm.needsMetalConfirm(b))
        #expect(ItemReviewForm.metalConfirmOptions(b).map(\.label) == ["银", "金", "黑"])
        var w = mk("w", "手表", .acc); w.tags = ["watch"]
        #expect(ItemReviewForm.needsMetalConfirm(w))
        #expect(ItemReviewForm.metalConfirmTitle(w) == "确认表盘颜色")
        #expect(ItemReviewForm.metalConfirmTitle(b) == "确认皮带扣颜色")
        let top = mk("t", "白衬衫", .top)
        #expect(!ItemReviewForm.needsMetalConfirm(top))
    }
}


// MARK: - 任务九：文案数组、生图修饰词、配饰规则接入

@MainActor
struct TaskNineTests {
    private func jw(_ id: String, _ name: String, _ hex: String = "#C0C4C8") -> Item { mk(id, name, .acc, hex, tags: ["jewelry"]) }

    @Test func legacyJSONStillDecodes() throws {
        let tipJSON = #"{"id":"x","triggerConditions":["衬衫"],"actionTag":"CUFF","visualLevel":"top","tipText":"卷起袖口"}"#
        let tip = try JSONDecoder().decode(StyleTip.self, from: Data(tipJSON.utf8))
        #expect(tip.tipTexts == ["卷起袖口"])
        #expect(tip.tipText == "卷起袖口")
        #expect(tip.imagePromptModifier == nil)
        let ruleJSON = #"{"id":"r","triggerCondition":{"neckline":"V领"},"suggestedType":"细链项链","priorityLevel":5,"absenceTip":"加条细链"}"#
        let rule = try JSONDecoder().decode(AccessoryRule.self, from: Data(ruleJSON.utf8))
        #expect(rule.absenceTips == ["加条细链"])
        let packJSON = #"{"accIds":["n"],"technique":"卷起袖口"}"#
        let pack = try JSONDecoder().decode(AccPack.self, from: Data(packJSON.utf8))
        #expect(pack.techniquePrompt == nil && pack.accPrompts == nil)
    }

    @Test func modifiersPresentInLibraries() {
        #expect(StyleTipLibrary.all.allSatisfy { !($0.imagePromptModifier ?? "").isEmpty })
        #expect(AccessoryRuleLibrary.all.allSatisfy { !($0.imagePromptModifier ?? "").isEmpty })
    }

    @Test func textSeedIsStableAndVaries() {
        guard let tip = StyleTipLibrary.all.first(where: { $0.tipTexts.count >= 3 }) else { Issue.record("no tip"); return }
        #expect(tip.text(seed: "2026-12-12look_01") == tip.text(seed: "2026-12-12look_01"))
        let seen = Set((1...30).map { tip.text(seed: "2026-12-\($0)") })
        #expect(seen.count > 1)
        #expect(seen.isSubset(of: Set(tip.tipTexts)))
        let rule = AccessoryRuleLibrary.all[0]
        #expect(rule.absenceText(seed: "w1") == rule.absenceText(seed: "w1"))
        #expect(rule.absenceTips.contains(rule.absenceText(seed: "w1")))
    }

    private func pack() -> AccPack {
        var p = AccPack()
        p.techniqueId = "t1"; p.techniquePrompt = "front tuck"; p.techniqueAvoid = "baggy untucked shirt"
        p.accIds = ["n"]; p.accPrompts = ["n": "delicate fine chain necklace"]
        return p
    }

    @Test func promptAddsModifiersOnlyForRealAccessories() {
        let top = mk("t", "白衬衫", .top, "#F5F5F0")
        let chain = jw("n", "银色细项链")
        let full = TryOnDetail.text([top, chain], pack: pack()) ?? ""
        #expect(full.contains("front tuck"))
        #expect(full.contains("delicate fine chain necklace"))
        // 这套里没有这件配饰：不拼
        #expect(!(TryOnDetail.text([top], pack: pack()) ?? "").contains("fine chain"))
        // 点了【不需要】：不拼配饰词，技巧词照拼
        var hidden = pack(); hidden.hidden = true
        let h = TryOnDetail.text([top, chain], pack: hidden) ?? ""
        #expect(!h.contains("fine chain") && h.contains("front tuck"))
        // 技巧来自锚点贴士：不拼技巧词和 Avoid
        var anchor = pack(); anchor.techniqueId = nil
        #expect(!(TryOnDetail.text([top], pack: anchor) ?? "").contains("front tuck"))
        #expect(TryOnDetail.avoid(anchor) == nil)
        #expect(TryOnDetail.avoid(pack()) == "baggy untucked shirt")
        // 没有存档：和原来一样
        #expect(TryOnDetail.text([top], pack: nil) == TryOnDetail.text([top]))
    }

    @Test func avoidGoesLast() {
        let withAvoid = TryOnGenerator.composePrompt(person: 1, identity: "", gender: "woman", body: nil, styleText: "",
                                                     lines: ["- a"], wearing: nil, details: nil, setting: "street",
                                                     avoid: "baggy untucked shirt")
        #expect(withAvoid.hasSuffix("Avoid: baggy untucked shirt"))
        let without = TryOnGenerator.composePrompt(person: 1, identity: "", gender: "woman", body: nil, styleText: "",
                                                   lines: ["- a"], wearing: nil, details: nil, setting: "street", avoid: nil)
        #expect(!without.contains("Avoid:"))
    }

    @Test func decideRecordsRulePromptForPickedAccessory() {
        let top = mk("t", "黑色针织衫", .top, "#1C1C1C", neck: "v")
        let fine = jw("n", "银色细项链"), tassel = jw("e", "流苏耳环")
        let ctx = AccContext(occasion: .commute, intent: nil, styleGroup: nil, text: "", male: false, seed: "2026-12-12")
        let r = AccessoryMount.decide(items: [top], pool: [top, fine, tassel], ctx: ctx, six: nil)
        #expect(r.pack.accIds == ["n"])
        let expected = AccessoryRuleLibrary.all.first { $0.id == "work_v_fine" }?.imagePromptModifier
        #expect(expected != nil && r.pack.accPrompts?["n"] == expected)
        // 没配上配饰：不记修饰词
        let r2 = AccessoryMount.decide(items: [top], pool: [top, tassel], ctx: ctx, six: nil)
        #expect(r2.pack.accIds.isEmpty && r2.pack.accPrompts == nil)
    }

    @Test func ruleFitsKeywords() {
        #expect(AccessoryMount.fits("细链项链", jw("n", "银色细项链")))
        #expect(!AccessoryMount.fits("长吊坠项链", jw("n", "银色细项链")))
        #expect(AccessoryMount.fits("珍珠耳钉", jw("e", "珍珠耳钉", "#F1ECE2")))
        #expect(!AccessoryMount.fits("珍珠耳钉", jw("e", "流苏耳环")))
        #expect(!AccessoryMount.fits("细链项链", mk("w", "钢带手表", .acc, tags: ["watch"])))
    }

    @Test func weeklyCardUsesAbsenceTips() {
        guard let neck = GapPool.candidates(male: false, skin: "warm", wardrobe: []).first(where: { $0.key == "neck" }) else {
            Issue.record("no neck"); return
        }
        let silk = mk("t", "白色丝缎衬衫", .top, "#F5F5F0")
        let e = GapPool.Eval(cand: neck, sets: 4, ratio: 0.8, partners: [silk])
        let card = GapPool.card(e, week: "2026-12-07", skin: "warm", male: false)
        let rule = AccessoryRuleLibrary.all.first { $0.id == "silk_silver" }
        #expect(card.tip != nil && rule?.absenceTips.contains(card.tip ?? "") == true)
        #expect(card.why.contains(card.tip ?? "#"))
        #expect(!(card.tip ?? "").contains("必须"))
        #expect(GapPool.card(e, week: "2026-12-07", skin: "warm", male: false).tip == card.tip)
        // 不传肤色（旧调用）：和原来一样
        #expect(GapPool.card(e, week: "2026-12-07").tip == nil)
        // 非首饰品类不用规则
        if let shoes = GapPool.candidates(male: false, skin: "warm", wardrobe: []).first(where: { $0.key == "shoes" }) {
            #expect(GapPool.card(GapPool.Eval(cand: shoes, sets: 4, ratio: 0.8, partners: []), week: "w", skin: "warm").tip == nil)
        }
    }
}


// MARK: - 12-12 追加 9 条男士锚点

@MainActor
struct AnchorBatch1212Tests {
    private var added: [InspirationAnchor] {
        let ids = Set((1...9).map { String(format: "anchor_20261212_%03d", $0) })
        return AnchorLibrary.bundled().filter { ids.contains($0.id) }
    }

    @Test func appendedAfterGolden4() {
        let all = AnchorLibrary.bundled()
        #expect(all.count == 180)
        #expect(all.prefix(4).map(\.id) == ["anchor_f01", "anchor_m01", "anchor_f02", "anchor_u01"])
        #expect(added.map(\.id) == (1...9).map { String(format: "anchor_20261212_%03d", $0) })
        #expect(Set(all.map(\.id)).count == 180)
    }

    @Test func maleOnlyAndWholeOutfits() {
        #expect(added.allSatisfy { $0.genderOK(male: true) && !$0.genderOK(male: false) })
        #expect(added.allSatisfy { !$0.isDetail })
        for a in added {
            let p = AnchorParser.pieces(a)
            #expect(p.contains { $0.family == .top && $0.isMain }, "\(a.id) 缺主上衣")
            #expect(p.contains { $0.family == .pants && $0.isMain }, "\(a.id) 缺主下装")
            #expect(p.filter { $0.family == .shoes }.count == 1, "\(a.id) 鞋")
            #expect(p.count >= 3)
        }
    }

    @Test func slotsParseIntoRightPlaces() {
        func pieces(_ n: Int) -> [AnchorPiece] {
            AnchorParser.pieces(added.first { $0.id == String(format: "anchor_20261212_%03d", n) }!)
        }
        // 004 运动连帽外套 + T恤：外套归外套位，T恤是主上衣，墨镜是眼镜
        let p4 = pieces(4)
        #expect(p4.contains { $0.family == .outer && $0.raw.contains("连帽外套") })
        #expect(p4.first { $0.isMain && $0.family == .top }?.raw.contains("T恤") == true)
        #expect(p4.contains { $0.accKind == .glasses })
        // 006 海军蓝西装外套是外套，不被识别成普通“蓝”；口袋巾拆不出就省略
        let p6 = pieces(6)
        #expect(p6.first { $0.family == .outer }?.colourName == "海军蓝")
        #expect(!p6.contains { $0.family == .acc })
        // 007 冲锋衣是外套；空配饰槽不产生单品
        let p7 = pieces(7)
        #expect(p7.contains { $0.family == .outer })
        #expect(!p7.contains { $0.family == .acc })
        // 009 两件外套 + 衬衫主上衣 + 领带
        let p9 = pieces(9)
        #expect(p9.filter { $0.family == .outer }.count == 2)
        #expect(p9.first { $0.isMain && $0.family == .top }?.raw.contains("衬衫") == true)
        #expect(p9.contains { $0.accKind == .tie })
        #expect(p9.first { $0.raw.contains("蜡棉") }?.colourName == "橄榄绿")
    }

    @Test func newSceneWordsMap() {
        #expect(AnchorRanker.occasions(for: "度假") == [.casual])
        #expect(AnchorRanker.occasions(for: "海边") == [.casual])
        #expect(AnchorRanker.occasions(for: "户外") == [.casual])
        #expect(AnchorRanker.occasions(for: "社交") == [.party])
    }

    @Test func styleGroupsAndFormality() {
        let byId = Dictionary(uniqueKeysWithValues: added.map { ($0.id, $0) })
        #expect(byId["anchor_20261212_001"]!.inFamily("慵懒"))
        #expect(byId["anchor_20261212_006"]!.inFamily("干练"))
        #expect(byId["anchor_20261212_008"]!.inFamily("极简"))
        #expect(FivePipeline.targetFormality(byId["anchor_20261212_006"]) == 4)
        #expect(FivePipeline.targetFormality(byId["anchor_20261212_002"]) == 3)
        // 商务正装下 formal 锚点拿到正式加分
        let r = AnchorRanker.rank(added, occasion: .business, intent: nil, coldest: 10, warmest: 18, dateKey: "2026-12-12", limit: 9)
        #expect(r.first { $0.anchor.id == "anchor_20261212_006" }?.why.contains { $0.contains("正式") } == true)
    }

    @Test func femaleNeverGetsThem() {
        let pool = AnchorLibrary.bundled().filter { $0.genderOK(male: false) }
        #expect(!pool.contains { added.map(\.id).contains($0.id) })
    }
}


// MARK: - 12-12 追加 10 条技巧

@MainActor
struct StyleTipsBatch1212Tests {
    private var jacketOutfit: [Item] { [mk("j", "短夹克", .outer), mk("p", "直筒裤", .bottom)] }

    @Test func appendedTenAfterOriginal31() {
        let all = StyleTipLibrary.all
        let newIds = ["tip_body_shape_triangle", "tip_body_shape_pear", "tip_body_shape_h",
                      "tip_layer_sandwich", "tip_visual_illusion_sherman", "tip_visual_illusion_muller_lyer",
                      "tip_color_rule_3", "tip_fabric_quality", "tip_visual_balance_shoulder", "tip_accessory_limit_3"]
        #expect(all.count == 64)
        #expect(Array(all[31..<41]).map(\.id) == newIds)
        let added = all.filter { newIds.contains($0.id) }
        #expect(added.allSatisfy { $0.tipTexts.count == 3 && !($0.imagePromptModifier ?? "").isEmpty && !($0.avoidPrompt ?? "").isEmpty })
        #expect(added.allSatisfy { !$0.actionLabel.isEmpty && $0.actionLabel != "穿搭检查点" })
    }

    @Test func maleOnlyTipsFilteredForFemale() {
        let male = StyleTipLibrary.matching(jacketOutfit, male: true)
        let female = StyleTipLibrary.matching(jacketOutfit, male: false)
        #expect(male.contains { $0.id == "tip_body_shape_triangle" })
        #expect(!female.contains { $0.id == "tip_body_shape_triangle" })
        #expect(!female.contains { $0.id == "tip_visual_illusion_sherman" })
        // 未限定性别的仍对女士生效
        #expect(female.contains { $0.id == "tip_body_shape_pear" })
        // 每日小贴士：女士当天不会抽到“男生”那句
        let tip = DailyTip.pick(dateKey: "2026-12-12", outfit: jacketOutfit, trends: [], male: false)
        #expect(!tip.body.contains("男生"))
    }

    @Test func newTriggersMatchGarments() {
        let sandwich = [mk("o", "大衣", .outer), mk("k", "针织毛衣", .top)]
        #expect(StyleTipLibrary.matching(sandwich).contains { $0.id == "tip_layer_sandwich" })
        let withAcc = jacketOutfit + [mk("n", "银项链", .acc)]
        #expect(StyleTipLibrary.matching(withAcc).contains { $0.id == "tip_accessory_limit_3" })
        let loose = [mk("o2", "宽松外套", .outer, fit: "loose"), mk("p2", "休闲裤", .bottom)]
        #expect(StyleTipLibrary.matching(loose).contains { $0.id == "tip_body_shape_h" })
        let vneck = [mk("v", "V领上衣", .top, neck: "v")]
        #expect(StyleTipLibrary.matching(vneck).contains { $0.id == "tip_visual_illusion_muller_lyer" })
    }
}


// MARK: - 12-12 追加 4 条色彩心理技巧

@MainActor
struct StyleTipsColor1212Tests {
    @Test func appendedFourAfterPrevious() {
        let all = StyleTipLibrary.all
        let newIds = ["tip_color_social_black", "tip_color_relax_green", "tip_color_career_charcoal", "tip_color_luck_burgundy"]
        #expect(all.count == 64)
        #expect(Array(all[41..<45]).map(\.id) == newIds)
        let added = all.filter { newIds.contains($0.id) }
        #expect(added.allSatisfy { $0.tipTexts.count == 3 && !($0.imagePromptModifier ?? "").isEmpty && !($0.avoidPrompt ?? "").isEmpty })
        #expect(added.allSatisfy { !$0.actionLabel.isEmpty && $0.actionLabel != "穿搭检查点" })
    }

    @Test func occasionGating() {
        let black = [mk("k", "黑色西装", .outer)]
        #expect(StyleTipLibrary.matching(black, occasion: .party).contains { $0.id == "tip_color_social_black" })
        #expect(StyleTipLibrary.matching(black, occasion: .business).contains { $0.id == "tip_color_social_black" })
        #expect(!StyleTipLibrary.matching(black, occasion: .casual).contains { $0.id == "tip_color_social_black" })
        #expect(!StyleTipLibrary.matching(black).contains { $0.id == "tip_color_social_black" })

        let charcoal = [mk("c", "炭灰色西服", .outer)]
        #expect(StyleTipLibrary.matching(charcoal, occasion: .commute).contains { $0.id == "tip_color_career_charcoal" })
        #expect(StyleTipLibrary.matching(charcoal, occasion: .interview).contains { $0.id == "tip_color_career_charcoal" })
        #expect(!StyleTipLibrary.matching(charcoal, occasion: .date).contains { $0.id == "tip_color_career_charcoal" })

        let green = [mk("g", "橄榄绿针织衫", .top)]
        #expect(StyleTipLibrary.matching(green, occasion: .casual).contains { $0.id == "tip_color_relax_green" })
        #expect(StyleTipLibrary.matching(green, occasion: .date).contains { $0.id == "tip_color_relax_green" })
        #expect(!StyleTipLibrary.matching(green, occasion: .business).contains { $0.id == "tip_color_relax_green" })

        // 酒红那条不设场合，只靠颜色，任何场合都能命中
        let burgundy = [mk("b", "酒红色毛衣", .top)]
        #expect(StyleTipLibrary.matching(burgundy, occasion: .casual).contains { $0.id == "tip_color_luck_burgundy" })
        #expect(StyleTipLibrary.matching(burgundy).contains { $0.id == "tip_color_luck_burgundy" })
    }
}

// MARK: - 12-12 追加 6 条马甲技巧

@MainActor
struct StyleTipsVest1212Tests {
    let newIds = ["tip_vest_slim_secret", "tip_vest_formal_coat", "tip_vest_business_suit",
                  "tip_vest_denim_retro", "tip_vest_relaxed_layers", "tip_vest_academic_style"]

    @Test func appendedSixAtEnd() {
        let all = StyleTipLibrary.all
        #expect(all.count == 64)
        #expect(Array(all[45..<51]).map(\.id) == newIds)
        let added = all.suffix(6)
        #expect(added.allSatisfy { $0.tipTexts.count == 3 && !($0.imagePromptModifier ?? "").isEmpty && !($0.avoidPrompt ?? "").isEmpty })
        #expect(added.allSatisfy { $0.actionLabel != "穿搭检查点" })
        #expect(added.allSatisfy { !$0.tipTexts.joined().contains("必须") })
    }

    @Test func suitOccasionGating() {
        let items = [mk("v", "黑色西装马甲", .top), mk("s", "藏青西装外套", .outer)]
        #expect(StyleTipLibrary.matching(items, occasion: .commute).contains { $0.id == "tip_vest_business_suit" })
        #expect(StyleTipLibrary.matching(items, occasion: .interview).contains { $0.id == "tip_vest_business_suit" })
        #expect(!StyleTipLibrary.matching(items, occasion: .casual).contains { $0.id == "tip_vest_business_suit" })
    }

    @Test func relaxedOccasionGating() {
        let items = [mk("v", "针织马甲", .top), mk("s", "白衬衫", .top)]
        #expect(StyleTipLibrary.matching(items, occasion: .casual).contains { $0.id == "tip_vest_relaxed_layers" })
        #expect(!StyleTipLibrary.matching(items, occasion: .commute).contains { $0.id == "tip_vest_relaxed_layers" })
    }

    @Test func academicFemaleOnly() {
        let items = [mk("v", "灰色针织马甲", .top), mk("k", "格纹百褶裙", .bottom)]
        #expect(StyleTipLibrary.matching(items, male: false).contains { $0.id == "tip_vest_academic_style" })
        #expect(!StyleTipLibrary.matching(items, male: true).contains { $0.id == "tip_vest_academic_style" })
    }

    @Test func triggers() {
        let slim = [mk("v", "针织马甲", .top), mk("p", "高腰直筒裤", .bottom)]
        #expect(StyleTipLibrary.matching(slim).contains { $0.id == "tip_vest_slim_secret" })
        let coat = [mk("v", "羽绒马甲", .top), mk("c", "驼色长大衣", .outer)]
        #expect(StyleTipLibrary.matching(coat).contains { $0.id == "tip_vest_formal_coat" })
        let retro = [mk("v", "黑色马甲", .top), mk("j", "复古牛仔裤", .bottom)]
        #expect(StyleTipLibrary.matching(retro).contains { $0.id == "tip_vest_denim_retro" })
        // 没有马甲就都不命中
        let none = [mk("j", "复古牛仔裤", .bottom), mk("c", "驼色长大衣", .outer)]
        #expect(!StyleTipLibrary.matching(none).contains { newIds.contains($0.id) })
    }
}

// MARK: - 12-12 追加 8 条卫衣技巧

@MainActor
struct StyleTipsSweatshirt1212Tests {
    let newIds = ["tip_sweatshirt_suit_pants", "tip_sweatshirt_jeans", "tip_sweatshirt_midi_skirt",
                  "tip_sweatshirt_long_coat", "tip_sweatshirt_leather_jacket", "tip_sweatshirt_shirt_layer",
                  "tip_sweatshirt_advance_rules", "tip_sweatshirt_shoe_style"]

    @Test func appendedEightAtEnd() {
        let all = StyleTipLibrary.all
        #expect(all.count == 64)
        #expect(Array(all[51..<59]).map(\.id) == newIds)
        let added = Array(all[51..<59])
        #expect(added.allSatisfy { $0.tipTexts.count == 3 && !($0.imagePromptModifier ?? "").isEmpty && !($0.avoidPrompt ?? "").isEmpty })
        #expect(added.allSatisfy { $0.actionLabel != "穿搭检查点" })
        #expect(added.allSatisfy { !$0.tipTexts.joined().contains("必须") })
    }

    @Test func triggers() {
        let tailored = [mk("h", "灰色卫衣", .top), mk("p", "黑色高腰西装裤", .bottom)]
        #expect(StyleTipLibrary.matching(tailored).contains { $0.id == "tip_sweatshirt_suit_pants" })
        let xiKu = [mk("h", "灰色卫衣", .top), mk("p", "黑色阔腿西裤", .bottom)]
        #expect(StyleTipLibrary.matching(xiKu).contains { $0.id == "tip_sweatshirt_suit_pants" })

        let denim = [mk("h", "米色卫衣", .top), mk("p", "深蓝色直筒牛仔裤", .bottom)]
        #expect(StyleTipLibrary.matching(denim).contains { $0.id == "tip_sweatshirt_jeans" })
        let skinny = [mk("h", "米色卫衣", .top), mk("p", "紧身牛仔裤", .bottom)]
        #expect(!StyleTipLibrary.matching(skinny).contains { $0.id == "tip_sweatshirt_jeans" })

        let coat = [mk("h", "连帽卫衣", .top), mk("c", "驼色长大衣", .outer)]
        #expect(StyleTipLibrary.matching(coat).contains { $0.id == "tip_sweatshirt_long_coat" })

        let leather = [mk("h", "黑色卫衣", .top), mk("j", "棕色皮夹克", .outer)]
        #expect(StyleTipLibrary.matching(leather).contains { $0.id == "tip_sweatshirt_leather_jacket" })

        let layered = [mk("h", "圆领卫衣", .top), mk("s", "白衬衫", .top)]
        #expect(StyleTipLibrary.matching(layered).contains { $0.id == "tip_sweatshirt_shirt_layer" })

        let shoes = [mk("h", "灰色卫衣", .top), mk("sh", "白色运动鞋", .shoes)]
        #expect(StyleTipLibrary.matching(shoes).contains { $0.id == "tip_sweatshirt_shoe_style" })
    }

    @Test func skirtFemaleOnlyAndAdvancedFallback() {
        let skirt = [mk("h", "粉色卫衣", .top), mk("k", "缎面半身裙", .bottom)]
        #expect(StyleTipLibrary.matching(skirt, male: false).contains { $0.id == "tip_sweatshirt_midi_skirt" })
        #expect(!StyleTipLibrary.matching(skirt, male: true).contains { $0.id == "tip_sweatshirt_midi_skirt" })

        // 只穿卫衣时只命中高级感那条（条件最少，是兜底），不命中具体搭配条
        let solo = [mk("h", "灰色卫衣", .top)]
        let hits = StyleTipLibrary.matching(solo).map(\.id)
        #expect(hits.contains("tip_sweatshirt_advance_rules"))
        #expect(!hits.contains("tip_sweatshirt_jeans") && !hits.contains("tip_sweatshirt_suit_pants"))
    }

    @Test func noSweatshirtNoHit() {
        let items = [mk("p", "黑色西装裤", .bottom), mk("c", "驼色大衣", .outer)]
        #expect(!StyleTipLibrary.matching(items).contains { newIds.contains($0.id) })
    }
}

// MARK: - 12-12 追加 3 条复古运动/极简/皮鞋技巧

@MainActor
struct StyleTipsRetro1212Tests {
    let newIds = ["tip_retro_sporty_zipup", "tip_minimal_cityboy_tucked", "tip_leather_shoes_daily"]

    @Test func appendedThreeAtEnd() {
        let all = StyleTipLibrary.all
        #expect(all.count == 64)
        #expect(Array(all[59..<62]).map(\.id) == newIds)
        let added = Array(all[59..<62])
        #expect(added.allSatisfy { $0.tipTexts.count == 3 && !($0.imagePromptModifier ?? "").isEmpty && !($0.avoidPrompt ?? "").isEmpty })
        #expect(added.allSatisfy { $0.actionLabel != "穿搭检查点" })
        #expect(added.allSatisfy { !$0.tipTexts.joined().contains("必须") })
    }

    @Test func retroSportyTriggers() {
        let a = [mk("j", "宝蓝色复古运动外套", .outer), mk("p", "深色宽松工装裤", .bottom)]
        #expect(StyleTipLibrary.matching(a).contains { $0.id == "tip_retro_sporty_zipup" })
        let b = [mk("j", "拼色运动拉链外套", .outer), mk("p", "深色工装裤", .bottom)]
        #expect(StyleTipLibrary.matching(b).contains { $0.id == "tip_retro_sporty_zipup" })
        let noCargo = [mk("j", "复古运动外套", .outer), mk("p", "黑色西装裤", .bottom)]
        #expect(!StyleTipLibrary.matching(noCargo).contains { $0.id == "tip_retro_sporty_zipup" })
    }

    @Test func cityboyNeedsBelt() {
        let full = [mk("t", "深色长袖T恤", .top), mk("p", "浅色阔腿裤", .bottom), mk("b", "黑色皮带", .acc)]
        #expect(StyleTipLibrary.matching(full).contains { $0.id == "tip_minimal_cityboy_tucked" })
        let knit = [mk("t", "黑色针织衫", .top), mk("p", "阔腿裤", .bottom), mk("b", "棕色皮带", .acc)]
        #expect(StyleTipLibrary.matching(knit).contains { $0.id == "tip_minimal_cityboy_tucked" })
        let noBelt = [mk("t", "深色长袖T恤", .top), mk("p", "浅色阔腿裤", .bottom)]
        #expect(!StyleTipLibrary.matching(noBelt).contains { $0.id == "tip_minimal_cityboy_tucked" })
    }

    @Test func leatherShoesMix() {
        let derby = [mk("p", "卡其色休闲阔腿裤", .bottom), mk("s", "黑色厚底皮鞋", .shoes)]
        #expect(StyleTipLibrary.matching(derby).contains { $0.id == "tip_leather_shoes_daily" })
        let loafer = [mk("p", "军绿色工装裤", .bottom), mk("s", "棕色乐福鞋", .shoes)]
        #expect(StyleTipLibrary.matching(loafer).contains { $0.id == "tip_leather_shoes_daily" })
        let sneakers = [mk("p", "休闲阔腿裤", .bottom), mk("s", "白色运动鞋", .shoes)]
        #expect(!StyleTipLibrary.matching(sneakers).contains { $0.id == "tip_leather_shoes_daily" })
    }
}

// MARK: - 12-12 追加 2 条 Cityboy 技巧（亮色点睛 / Cityboy 叠穿）

@MainActor
struct StyleTipsCityboy1212Tests {
    let newIds = ["tip_cityboy_high_contrast_accent", "tip_cityboy_multi_layer"]

    @Test func appendedTwoAtEnd() {
        let all = StyleTipLibrary.all
        #expect(all.count == 64)
        #expect(Array(all[62..<64]).map(\.id) == newIds)
        let added = Array(all[62..<64])
        #expect(added.allSatisfy { $0.tipTexts.count == 3 && !($0.imagePromptModifier ?? "").isEmpty && !($0.avoidPrompt ?? "").isEmpty })
        #expect(added.allSatisfy { $0.actionLabel != "穿搭检查点" })
        #expect(added.allSatisfy { !$0.tipTexts.joined().contains("必须") })
    }

    @Test func accentPopTriggers() {
        let cargo = [mk("j", "卡其工装夹克", .outer), mk("p", "深灰工装裤", .bottom)]
        #expect(StyleTipLibrary.matching(cargo).contains { $0.id == "tip_cityboy_high_contrast_accent" })
        let olive = [mk("j", "军绿工装夹克", .outer), mk("p", "橄榄绿工装裤", .bottom)]
        #expect(StyleTipLibrary.matching(olive).contains { $0.id == "tip_cityboy_high_contrast_accent" })
        // 没有工装不命中；有工装但全是亮色也不命中
        let noCargo = [mk("j", "黑色夹克", .outer), mk("p", "黑色西装裤", .bottom)]
        #expect(!StyleTipLibrary.matching(noCargo).contains { $0.id == "tip_cityboy_high_contrast_accent" })
        let brightCargo = [mk("p", "亮橙工装裤", .bottom)]
        #expect(!StyleTipLibrary.matching(brightCargo).contains { $0.id == "tip_cityboy_high_contrast_accent" })
    }

    @Test func multiLayerTriggers() {
        let jacketShirt = [mk("j", "工装夹克", .outer), mk("s", "蓝灰格纹衬衫", .top), mk("p", "深灰工装裤", .bottom)]
        #expect(StyleTipLibrary.matching(jacketShirt).contains { $0.id == "tip_cityboy_multi_layer" })
        let vestShirt = [mk("v", "墨绿工装马甲", .outer), mk("s", "牛仔衬衫", .top)]
        #expect(StyleTipLibrary.matching(vestShirt).contains { $0.id == "tip_cityboy_multi_layer" })
        // 只有衬衫、只有夹克都不命中
        #expect(!StyleTipLibrary.matching([mk("s", "格纹衬衫", .top)]).contains { $0.id == "tip_cityboy_multi_layer" })
        #expect(!StyleTipLibrary.matching([mk("j", "飞行员夹克", .outer)]).contains { $0.id == "tip_cityboy_multi_layer" })
        // 马甲+卫衣（锚点 023 的叠法）缺衬衫，不命中这条
        let vestHoodie = [mk("v", "工装马甲", .outer), mk("h", "连帽卫衣", .top)]
        #expect(!StyleTipLibrary.matching(vestHoodie).contains { $0.id == "tip_cityboy_multi_layer" })
    }
}

// MARK: - 12-12 追加 8 条女士锚点（014–021）

@MainActor
struct AnchorFemale1212Tests {
    private let ids = (14...21).map { String(format: "anchor_20261212_%03d", $0) }
    private var added: [InspirationAnchor] { AnchorLibrary.bundled().filter { ids.contains($0.id) } }
    private func pieces(_ n: Int) -> [AnchorPiece] {
        AnchorParser.pieces(added.first { $0.id == String(format: "anchor_20261212_%03d", n) }!)
    }

    @Test func appendedAtEnd() {
        let all = AnchorLibrary.bundled()
        #expect(all.count == 180)
        #expect(Array(all[13..<21]).map(\.id) == ids)
    }

    @Test func femaleOnlyWholeOutfits() {
        #expect(added.allSatisfy { $0.genderOK(male: false) && !$0.genderOK(male: true) })
        #expect(added.allSatisfy { !$0.isDetail })
        for a in added {
            let p = AnchorParser.pieces(a)
            #expect(p.contains { $0.family == .top && $0.isMain }, "\(a.id) 缺主上衣")
            #expect(p.contains { ($0.family == .pants || $0.family == .skirt) && $0.isMain }, "\(a.id) 缺主下装")
            #expect(p.filter { $0.family == .shoes }.count == 1, "\(a.id) 鞋")
            #expect(p.contains { $0.accKind == .hat }, "\(a.id) 帽子")
        }
    }

    @Test func coloursAndKinds() {
        #expect(pieces(14).first { $0.family == .shoes }?.colourName == "米黄")
        #expect(pieces(16).first { $0.isMain && $0.family == .top }?.colourName == "墨绿")
        #expect(pieces(16).filter { $0.family == .top }.count == 2)
        #expect(pieces(16).first { $0.family == .pants }?.subtype.contains(["西裤", "西装裤"]) == true)
        #expect(pieces(17).first { $0.family == .top }?.colourName == "薄荷绿")
        #expect(pieces(17).first { $0.family == .pants }?.subtype.contains(["微喇", "喇叭"]) == true)
        #expect(pieces(18).first { $0.family == .skirt }?.colourName == "藏青")
        #expect(pieces(18).first { $0.isMain && $0.family == .top }?.raw.contains("开衫") == true)
        #expect(pieces(19).first { $0.family == .pants }?.colourName == "深咖")
        #expect(pieces(20).first { $0.family == .top }?.colourName == "棕咖")
        #expect(pieces(21).first { $0.family == .skirt }?.raw.contains("长裙") == true)
    }

    @Test func scenesAndStyles() {
        #expect(AnchorRanker.occasions(for: "出行") == [.casual])
        #expect(AnchorRanker.occasions(for: "文艺") == [.casual])
        let byId = Dictionary(uniqueKeysWithValues: added.map { ($0.id, $0) })
        for n in [14, 16, 18, 19] { #expect(byId[String(format: "anchor_20261212_%03d", n)]!.inFamily("复古")) }
        #expect(byId["anchor_20261212_015"]!.inFamily("温柔"))
        #expect(byId["anchor_20261212_017"]!.inFamily("慵懒"))
        #expect(byId["anchor_20261212_020"]!.inFamily("慵懒"))
        // 12-13：风格大类按分类名归，“秋冬慵懒”只算慵懒
        #expect(byId["anchor_20261212_020"]!.families == ["慵懒"])
    }

    @Test func maleNeverGetsThem() {
        let pool = AnchorLibrary.bundled().filter { $0.genderOK(male: true) }
        #expect(!pool.contains { ids.contains($0.id) })
    }
}

// MARK: - 12-12 追加 6 条男士 Cityboy 锚点（022–027）

@MainActor
struct AnchorCityboy1212Tests {
    private let ids = (22...27).map { String(format: "anchor_20261212_%03d", $0) }
    private var added: [InspirationAnchor] { AnchorLibrary.bundled().filter { ids.contains($0.id) } }
    private func pieces(_ n: Int) -> [AnchorPiece] {
        AnchorParser.pieces(added.first { $0.id == String(format: "anchor_20261212_%03d", n) }!)
    }

    @Test func appendedAtEnd() {
        let all = AnchorLibrary.bundled()
        #expect(all.count == 180)
        #expect(Array(all[21..<27]).map(\.id) == ids)
    }

    @Test func maleOnlyWholeOutfits() {
        #expect(added.allSatisfy { $0.genderOK(male: true) && !$0.genderOK(male: false) })
        #expect(added.allSatisfy { !$0.isDetail })
        for a in added {
            let p = AnchorParser.pieces(a)
            #expect(p.contains { $0.family == .top && $0.isMain }, "\(a.id) 缺主上衣")
            #expect(p.contains { $0.family == .pants && $0.isMain }, "\(a.id) 缺主下装")
            #expect(p.filter { $0.family == .shoes }.count == 1, "\(a.id) 鞋")
            #expect(p.contains { $0.accKind == .hat }, "\(a.id) 冷帽")
        }
    }

    @Test func parsing() {
        // 022 工装夹克是外套，格纹衬衫是主上衣；面包鞋认款式
        #expect(pieces(22).contains { $0.family == .outer && $0.raw.contains("工装夹克") })
        #expect(pieces(22).first { $0.isMain && $0.family == .top }?.colourName == "蓝灰")
        #expect(pieces(22).first { $0.family == .shoes }?.subtype.contains(["面包鞋", "板鞋"]) == true)
        // 023 马甲不丢件，作外层；卫衣是主上衣
        #expect(pieces(23).contains { $0.family == .outer && $0.raw.contains("马甲") })
        #expect(pieces(23).first { $0.isMain && $0.family == .top }?.raw.contains("卫衣") == true)
        #expect(pieces(23).first { $0.family == .pants }?.subtype.contains(["束脚", "运动裤", "卫裤"]) == true)
        // 024 飞行员夹克外套、亮绿帆布鞋
        #expect(pieces(24).contains { $0.family == .outer && $0.raw.contains("飞行员夹克") })
        #expect(pieces(24).first { $0.family == .outer }?.colourName == "深灰")
        #expect(pieces(24).first { $0.family == .shoes }?.colourName == "亮绿")
        // 025 炭灰水洗夹克、红棕袋鼠鞋
        #expect(pieces(25).first { $0.family == .outer }?.colourName == "炭灰")
        #expect(pieces(25).first { $0.family == .outer }?.subtype.contains(["水洗"]) == true)
        #expect(pieces(25).first { $0.family == .shoes }?.colourName == "红棕")
        #expect(pieces(25).first { $0.family == .shoes }?.subtype.contains(["袋鼠鞋"]) == true)
        // 026 水洗蓝牛仔衬衫主上衣，橄榄绿外套
        #expect(pieces(26).first { $0.isMain && $0.family == .top }?.colourName == "水洗蓝")
        #expect(pieces(26).first { $0.family == .outer }?.colourName == "橄榄绿")
        // 027 亮蓝衬衫主上衣、深棕阔腿裤、德训鞋
        #expect(pieces(27).first { $0.isMain && $0.family == .top }?.colourName == "亮蓝")
        #expect(pieces(27).first { $0.family == .pants }?.colourName == "深棕")
        #expect(pieces(27).first { $0.family == .shoes }?.subtype.contains(["德训"]) == true)
    }

    @Test func scenesAndStyles() {
        #expect(AnchorRanker.occasions(for: "出街") == [.party])
        #expect(AnchorRanker.occasions(for: "咖啡店").contains(.casual))
        #expect(AnchorRanker.occasions(for: "日常") == [.casual])
        let byId = Dictionary(uniqueKeysWithValues: added.map { ($0.id, $0) })
        // 12-13 二改：日系不等于慵懒。日系休闲/日系宽松归慵懒，日系工装归街头。
        for n in [23, 27] { #expect(byId[String(format: "anchor_20261212_%03d", n)]!.inFamily("慵懒")) }
        for n in [22, 24, 26] { #expect(byId[String(format: "anchor_20261212_%03d", n)]!.families == ["街头"]) }
        #expect(byId["anchor_20261212_025"]!.inFamily("复古"))
    }

    @Test func femaleNeverGetsThem() {
        let pool = AnchorLibrary.bundled().filter { $0.genderOK(male: false) }
        #expect(!pool.contains { ids.contains($0.id) })
    }
}

// MARK: - 12-12 追加 6 条男士街头锚点（028–033）

@MainActor
struct AnchorStreet1212Tests {
    private let ids = (28...33).map { String(format: "anchor_20261212_%03d", $0) }
    private var added: [InspirationAnchor] { AnchorLibrary.bundled().filter { ids.contains($0.id) } }
    private func pieces(_ n: Int) -> [AnchorPiece] {
        AnchorParser.pieces(added.first { $0.id == String(format: "anchor_20261212_%03d", n) }!)
    }

    @Test func appendedAtEnd() {
        let all = AnchorLibrary.bundled()
        #expect(all.count == 180)
        #expect(Array(all[27..<33]).map(\.id) == ids)
    }

    @Test func maleOnlyWholeOutfits() {
        #expect(added.allSatisfy { $0.genderOK(male: true) && !$0.genderOK(male: false) })
        #expect(added.allSatisfy { !$0.isDetail })
        for a in added {
            let p = AnchorParser.pieces(a)
            #expect(p.contains { $0.family == .top && $0.isMain }, "\(a.id) 缺主上衣")
            #expect(p.contains { $0.family == .pants && $0.isMain }, "\(a.id) 缺主下装")
            #expect(p.filter { $0.family == .shoes }.count == 1, "\(a.id) 鞋")
        }
    }

    @Test func parsing() {
        // 028 工装夹克是外套、格纹衬衫是主上衣（+白T 只取衬衫那件）；鞋认红黑
        #expect(pieces(28).contains { $0.family == .outer && $0.raw.contains("工装夹克") })
        #expect(pieces(28).first { $0.isMain && $0.family == .top }?.raw.contains("格纹衬衫") == true)
        #expect(pieces(28).first { $0.family == .shoes }?.colourName == "红黑")
        #expect(pieces(28).contains { $0.accKind == .hat })
        // 029 只有一件夹克：夹克本身当主上衣，藏青；裤子黑色、皮鞋
        #expect(pieces(29).first { $0.isMain && $0.family == .top }?.raw.contains("运动夹克") == true)
        #expect(pieces(29).first { $0.isMain }?.colourName == "藏青")
        #expect(pieces(29).first { $0.family == .pants }?.colourName == "黑")
        #expect(pieces(29).first { $0.family == .shoes }?.raw.contains("皮鞋") == true)
        // 030 飞行员夹克外套、印花长袖主上衣（长袖不丢件）、深咖阔腿裤、雪地靴、围巾
        #expect(pieces(30).contains { $0.family == .outer && $0.raw.contains("飞行员夹克") })
        #expect(pieces(30).first { $0.isMain && $0.family == .top }?.raw.contains("长袖") == true)
        #expect(pieces(30).first { $0.family == .pants }?.colourName == "深咖")
        #expect(pieces(30).first { $0.family == .shoes }?.raw.contains("雪地靴") == true)
        #expect(pieces(30).contains { $0.accKind == .scarf })
        // 031 条纹长袖主上衣不丢件、白色阔腿裤
        #expect(pieces(31).first { $0.isMain && $0.family == .top }?.raw.contains("条纹长袖") == true)
        #expect(pieces(31).first { $0.isMain && $0.family == .top }?.subtype.contains(["条纹"]) == true)
        #expect(pieces(31).first { $0.family == .pants }?.colourName == "白")
        // 032 开衫是主上衣、衬衫叠里面、领带认作配饰、单肩包认作包
        #expect(pieces(32).first { $0.isMain && $0.family == .top }?.raw.contains("开衫") == true)
        #expect(pieces(32).first { $0.isMain }?.colourName == "酒红")
        #expect(pieces(32).contains { $0.family == .top && $0.raw.contains("衬衫") })
        #expect(pieces(32).contains { $0.accKind == .tie })
        #expect(pieces(32).contains { $0.family == .bag })
        #expect(pieces(32).first { $0.family == .pants }?.colourName == "黑灰")
        // 033 迷彩夹克当主上衣、灰黑阔腿裤、厚底大头鞋、棒球帽
        #expect(pieces(33).first { $0.isMain && $0.family == .top }?.raw.contains("迷彩夹克") == true)
        #expect(pieces(33).first { $0.family == .pants }?.colourName == "灰黑")
        #expect(pieces(33).first { $0.family == .shoes }?.raw.contains("大头鞋") == true)
        #expect(pieces(33).contains { $0.accKind == .hat })
    }

    @Test func jacketOnlyLayering() {
        // 只穿一件夹克（outer 位）+ 裤子 + 鞋：能穿上；什么上身都没有：还是“没有上装”
        let jacketOnly = [mk("j", "藏青运动夹克", .outer), mk("p", "黑色工装牛仔裤", .bottom), mk("s", "黑色厚底皮鞋", .shoes)]
        #expect(Layering.problem(jacketOnly) == nil)
        let nothing = [mk("p", "黑色工装牛仔裤", .bottom), mk("s", "黑色厚底皮鞋", .shoes)]
        #expect(Layering.problem(nothing) == "没有上装")
        // 主上衣是夹克那条锚点：衣橱里的夹克（outer 位）能对上主件
        let p29 = pieces(29).first { $0.isMain && $0.family == .top }!
        #expect(FivePipeline.belongs(mk("j", "藏青运动夹克", .outer), to: p29))
        #expect(!FivePipeline.belongs(mk("t", "白色T恤", .top), to: p29))
    }

    @Test func scenesAndStyles() {
        #expect(AnchorRanker.occasions(for: "潮流") == [.party])
        #expect(AnchorRanker.occasions(for: "约会") == [.date])
        let byId = Dictionary(uniqueKeysWithValues: added.map { ($0.id, $0) })
        #expect(byId["anchor_20261212_028"]!.inFamily("复古"))
        // 12-13：“日系高街”按分类名归慵懒（日系）+ 街头（高街）
        #expect(byId["anchor_20261212_029"]!.families == ["街头"])
        #expect(byId["anchor_20261212_030"]!.families == ["街头"])
        #expect(byId["anchor_20261212_031"]!.inFamily("慵懒"))
        #expect(byId["anchor_20261212_032"]!.inFamily("复古"))
    }

    @Test func femaleNeverGetsThem() {
        let pool = AnchorLibrary.bundled().filter { $0.genderOK(male: false) }
        #expect(!pool.contains { ids.contains($0.id) })
    }
}

// MARK: - 12-12 追加 6 条男士意式锚点（034–039）

@MainActor
struct AnchorItalian1212Tests {
    private let ids = (34...39).map { String(format: "anchor_20261212_%03d", $0) }
    private var added: [InspirationAnchor] { AnchorLibrary.bundled().filter { ids.contains($0.id) } }
    private func pieces(_ n: Int) -> [AnchorPiece] {
        AnchorParser.pieces(added.first { $0.id == String(format: "anchor_20261212_%03d", n) }!)
    }

    @Test func appendedAtEnd() {
        let all = AnchorLibrary.bundled()
        #expect(all.count == 180)
        #expect(all[33..<39].map(\.id) == ids)
    }

    @Test func maleOnlyWholeOutfits() {
        #expect(added.count == 6)
        #expect(added.allSatisfy { $0.genderOK(male: true) && !$0.genderOK(male: false) })
        #expect(added.allSatisfy { !$0.isDetail })
        for a in added {
            let p = AnchorParser.pieces(a)
            #expect(p.contains { $0.family == .top && $0.isMain }, "\(a.id) 缺主上衣")
            #expect(p.contains { $0.family == .pants && $0.isMain }, "\(a.id) 缺主下装")
            #expect(p.filter { $0.family == .shoes }.count == 1, "\(a.id) 鞋")
        }
    }

    @Test func parsing() {
        // 034 西装外套是外套、亨利领T恤是主上衣、托特包是包
        #expect(pieces(34).contains { $0.family == .outer && $0.raw.contains("西装外套") })
        #expect(pieces(34).first { $0.isMain && $0.family == .top }?.raw.contains("T恤") == true)
        #expect(pieces(34).contains { $0.family == .bag })
        // 036 落肩衬衫算宽松
        #expect(pieces(36).first { $0.isMain && $0.family == .top }?.fit == "loose")
        // 037 毛衣是主上衣，衬衫叠在里面
        #expect(pieces(37).first { $0.isMain && $0.family == .top }?.raw.contains("毛衣") == true)
        // 038 无领单排扣西装是外套，不丢件；西装裤仍是裤子；高领打底是主上衣
        #expect(pieces(38).contains { $0.family == .outer && $0.raw.contains("单排扣西装") })
        #expect(pieces(38).first { $0.family == .pants }?.raw.contains("西装裤") == true)
        #expect(pieces(38).first { $0.isMain && $0.family == .top }?.raw.contains("打底") == true)
        // 039 紧身白T是主上衣，麂皮夹克留在外套位
        #expect(pieces(39).first { $0.isMain && $0.family == .top }?.raw.contains("白T") == true)
        #expect(pieces(39).first { $0.isMain && $0.family == .top }?.fit == "slim")
        #expect(pieces(39).contains { $0.family == .outer && $0.raw.contains("夹克") })
    }

    @Test func oldWhiteTStillShirt() {
        // 旧 028 “格纹衬衫+白T” 仍先认作衬衫
        let a = AnchorLibrary.bundled().first { $0.id == "anchor_20261212_028" }!
        #expect(AnchorParser.pieces(a).first { $0.isMain && $0.family == .top }?.raw.contains("格纹衬衫") == true)
    }

    @Test func scenesAndStyles() {
        #expect(AnchorRanker.occasions(for: "校园") == [.casual])
        let byId = Dictionary(uniqueKeysWithValues: added.map { ($0.id, $0) })
        #expect(byId["anchor_20261212_034"]!.inFamily("干练"))
        #expect(byId["anchor_20261212_035"]!.inFamily("复古"))
        #expect(byId["anchor_20261212_037"]!.inFamily("复古"))
        #expect(byId["anchor_20261212_038"]!.inFamily("干练"))
        #expect(byId["anchor_20261212_038"]!.inFamily("极简"))
    }

    @Test func femaleNeverGetsThem() {
        let pool = AnchorLibrary.bundled().filter { $0.genderOK(male: false) }
        #expect(!pool.contains { ids.contains($0.id) })
    }
}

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

/// 流程审计（12-12）：袜子进上身图、衣橱利用率降权/冷门加分。
@MainActor
struct FlowAuditTests {
    @Test func sockLineNeedsShoes() {
        let top = mk("t", "白衬衫", .top), pants = mk("p", "九分西裤", .bottom), shoes = mk("s", "黑色乐福鞋", .shoes)
        let withShoes = TryOnDetail.sockPrompt("九分裤露脚踝，配隐形船袜", items: [top, pants, shoes])
        #expect(withShoes?.contains("no-show") == true)
        #expect(TryOnDetail.sockPrompt("九分裤露脚踝，配隐形船袜", items: [top, pants]) == nil)
        #expect(TryOnDetail.sockPrompt("天冷风大，搭配厚打底袜", items: [top, shoes])?.contains("tights") == true)
    }

    @Test func sockLineSurvivesHiddenAccessories() {
        let items = [mk("t", "白衬衫", .top), mk("p", "黑西裤", .bottom), mk("s", "黑色皮鞋", .shoes)]
        var pack = AccPack()
        pack.sock = "深色裤配深色鞋，袜子选黑色或深灰"
        pack.hidden = true
        #expect(TryOnDetail.packLines(items, pack: pack).contains { $0.lowercased().contains("socks") })
    }

    @Test func backfillUsesSwappedItemAndNeverRestoresMissingReplacement() throws {
        let day = "2026-12-10"
        var plan = DayPlan(date: day, occasion: .casual, baseItemIds: ["base", "pants"])
        let map = ["base": mk("base", "白衬衫", .top), "swap": mk("swap", "蓝衬衫", .top),
                   "pants": mk("pants", "西裤", .bottom)]
        #expect(SofuStore.backfilledWearLog(plan, on: day, map: map) == nil)
        plan.worn = true
        #expect(SofuStore.backfilledWearLog(plan, on: day, map: map)?.unchanged == true)
        plan.overrides[Slot.top.rawValue] = "swap"
        let log = try #require(SofuStore.backfilledWearLog(plan, on: day, map: map))
        #expect(log.itemIds.sorted() == ["pants", "swap"])
        #expect(!log.unchanged)
        let history = SofuStore.wearAdjust(key: "2026-12-11", plans: [day: plan], logs: [log], mainIds: { $0 })
        #expect(history.recentPenalties == ["swap": 5, "pants": 5])
        plan.overrides[Slot.top.rawValue] = "deleted"
        #expect(SofuStore.backfilledWearLog(plan, on: day, map: map) == nil)
    }

    @Test func wearAdjustKeepsSelectionSeparateFromConfirmedWear() {
        let day = "2026-12-10"
        var plan = DayPlan(date: day, occasion: .casual, baseItemIds: ["picked", "pants"])
        plan.picked = true
        let log = WearLog(date: day, itemIds: ["worn", "pants"])
        let history = SofuStore.wearAdjust(key: "2026-12-12", plans: [day: plan],
                                            logs: [log, log], mainIds: { $0 })
        #expect(history.recentOutfits == [["pants", "picked"], ["pants", "worn"]])
        #expect(history.recentPenalties == ["worn": 5, "pants": 5])
    }

}

// MARK: - 12-13 三级联动、每日推荐、出行考量

@MainActor
struct DressChainTests {
    let all = AnchorLibrary.bundled()

    @Test func familiesByCategory() {
        let byId = Dictionary(uniqueKeysWithValues: all.map { ($0.id, $0) })
        #expect(byId["anchor_f01"]?.families == ["干练", "极简"])
        #expect(byId["anchor_20261212_022"]?.families.contains("街头") == true)
        #expect(byId["anchor_20261212_018"]?.families.contains("街头") == true)
        #expect(byId["anchor_20261212_018"]?.families.contains("复古") == true)
        // 每个整套锚点至少归进一个大类
        #expect(all.filter { !$0.isDetail }.allSatisfy { !$0.families.isEmpty })
    }

    @Test func purposesAreFixed() {
        // 12-13 四改：去哪下拉固定，不混风格词
        let f = DressChain.purposes(anchors: all, isMale: false)
        let m = DressChain.purposes(anchors: all, isMale: true)
        #expect(f == ["通勤", "约会", "逛街", "旅行", "聚会", "见客户", "面试", "商务", "婚礼", "运动"])
        #expect(m == f)
        #expect(!f.contains("休闲"))
        #expect(DressChain.migratePlace("出街聚会") == "聚会")
        #expect(DressChain.migratePlace("商务正装") == "商务")
        #expect(DressChain.migratePlace("休闲") == nil)
        #expect(SofuStore.occasion(forPurpose: "逛街") == .casual)
        #expect(SofuStore.occasion(forPurpose: "旅行") == .casual)
        #expect(SofuStore.occasion(forPurpose: "商务") == .business)
    }

    @Test func stylesFollowPurpose() {
        // 12-13 二改：风格下拉是标签，地域流派在前
        let s = DressChain.styles(anchors: all, isMale: false, occasion: .commute)
        #expect(Set(s) == ["日系", "极简", "通勤", "复古", "松弛", "创意岗位", "互联网/创意岗", "通用不出错", "休闲", "冬日知性", "温柔", "夏日利落"])  // 松弛周末的“逛展”算通勤；12-13 办公批 3 条分类名不成标签、整名当标签
        #expect(s.first == "日系")
        let pool = DressChain.anchors(all, isMale: false, occasion: .commute, style: "日系")
        #expect(pool.map(\.id) == ["anchor_20261212_019"])
        #expect(pool.allSatisfy { $0.styleTags.contains("日系") && DressChain.fits($0, .commute) && $0.genderOK(male: false) })
    }

    @Test func occasionForStyleOnly() {
        // 女士“街头”通勤没有锚点 → 按锚点场景改；12-13 日常批 06 有周末/咖啡，purposeOrder 里休闲排在约会前
        #expect(DressChain.occasion(forStyle: "街头", preferred: .commute, anchors: all, isMale: false) == .casual)
        // 默认场合有这个风格就不动
        #expect(DressChain.occasion(forStyle: "干练", preferred: .commute, anchors: all, isMale: false) == .commute)
    }

    @Test func locksOnlyMainPieces() {
        let items = [mk("t", "白衬衫", .top, "#F5F5F0"), mk("b", "黑色西裤", .bottom, "#202020"),
                     mk("h", "棒球帽", .acc, tags: ["hat"])]
        let pool = DressChain.anchors(all, isMale: false, occasion: .commute, style: nil)
        let l = DressChain.locks(items: items, anchors: pool, occasion: .commute, city: City(name: "上海", district: "", low: 10, high: 18, sky: "多云", wind: 2))
        #expect(!l.contains { $0.slot == .acc })
        #expect(l.allSatisfy { items.map(\.id).contains($0.id) })
    }

    @Test func labels() {
        #expect(DressChain.label(.business) == "商务")
        #expect(DressChain.label(.party) == "出街聚会")
    }
}

@MainActor
struct TravelAdvisorTests {
    func c(_ mode: String? = nil, _ len: String? = nil, _ out: String? = nil, hum: Int? = nil, sky: String = "多云", warm: Int = 18) -> TravelAdvisor.Context {
        TravelAdvisor.Context(mode: mode, length: len, outdoor: out, humidity: hum, sky: sky, warmest: warm)
    }

    @Test func emptyContextNoEffect() {
        let o = [mk("s", "小白鞋", .shoes, "#F8F8F8")]
        #expect(TravelAdvisor.penalties(o, c()).isEmpty)
        #expect(TravelAdvisor.line(c(), outfit: o) == nil)
    }

    @Test func rainPenalizesWhiteAndSuede() {
        let white = mk("w", "小白鞋", .shoes, "#F8F8F8"), suede = mk("s", "麂皮短靴", .shoes, "#6B3E26"),
            black = mk("k", "黑色皮鞋", .shoes, "#1C1C1C")
        let p = TravelAdvisor.penalties([white, suede, black], c(sky: "小雨"))
        #expect(p["w"] == 4)
        #expect(p["s"] == 4)
        #expect(p["k"] == nil)
        let line = TravelAdvisor.line(c(sky: "小雨"), outfit: [mk("t", "黑T恤", .top, "#1C1C1C"), white]) ?? ""
        #expect(line.contains("有雨雪"))
        #expect(line.contains("【小白鞋】"))
    }

    @Test func bikeAvoidsSkirtAndHeels() {
        let skirt = mk("k", "百褶半身裙", .bottom), heel = mk("h", "细跟高跟鞋", .shoes, "#1C1C1C"), coat = mk("c", "长款大衣", .outer)
        let p = TravelAdvisor.penalties([skirt, heel, coat], c("骑行", "20分钟内"))
        #expect(p["k"] == 4); #expect(p["h"] == 5); #expect(p["c"] == 2)
        let ok = TravelAdvisor.line(c("骑行", "20分钟内"), outfit: [mk("p", "黑色直筒裤", .bottom, "#1C1C1C"), mk("s", "黑色运动鞋", .shoes, "#1C1C1C")]) ?? ""
        #expect(ok.contains("骑车方便"))
        #expect(!ok.contains("【"))
    }

    @Test func muggyPrefersLight() {
        let wool = mk("w", "羊毛开衫", .top), linen = mk("l", "棉麻衬衫", .top)
        let p = TravelAdvisor.penalties([wool, linen], c(hum: 85, warm: 30))
        #expect(p["w"] == 2); #expect(p["l"] == -1)
        #expect(TravelAdvisor.line(c(hum: 85, warm: 30), outfit: [wool])?.contains("湿度85%") == true)
    }

    @Test func drivingOnlySaysWhatIsTrue() {
        let line = TravelAdvisor.line(c("开车", "20分钟内"), outfit: [mk("s", "小白鞋", .shoes, "#F8F8F8")]) ?? ""
        #expect(line.contains("开车"))
        #expect(!line.contains("蹭脏"))
        #expect(TravelAdvisor.penalties([mk("s", "小白鞋", .shoes, "#F8F8F8")], c("开车", "20分钟内")).isEmpty)
    }

    @Test func accPackTravelDecodesOld() throws {
        let old = try JSONDecoder().decode(AccPack.self, from: Data(#"{"accIds":["a"]}"#.utf8))
        #expect(old.travel == nil)
        var p = AccPack(); p.travel = "地铁公交通勤：鞋子不怕沾水。"
        let back = try JSONDecoder().decode(AccPack.self, from: JSONEncoder().encode(p))
        #expect(back.travel == p.travel)
    }
}


// MARK: - 12-13 二改：锚点风格标签库

@MainActor
struct StyleTagTests {
    let all = AnchorLibrary.bundled()

    @Test func splitCategories() {
        let byId = Dictionary(uniqueKeysWithValues: all.map { ($0.id, $0) })
        let expect: [String: [String]] = [
            "anchor_f01": ["极简", "通勤"], "anchor_m01": ["精英", "通勤"], "anchor_f02": ["法式", "浪漫"], "anchor_u01": ["松弛"],
            "anchor_20261212_001": ["南欧", "度假"], "anchor_20261212_002": ["精英"], "anchor_20261212_003": ["度假"],
            "anchor_20261212_004": ["加州", "健康"], "anchor_20261212_005": ["澳洲", "阳光"], "anchor_20261212_006": ["老钱"],
            "anchor_20261212_007": ["户外"], "anchor_20261212_008": ["德系", "极简"], "anchor_20261212_009": ["英伦"],
            "anchor_20261212_014": ["复古", "休闲"], "anchor_20261212_015": ["甜美", "休闲"], "anchor_20261212_016": ["复古", "文艺"],
            "anchor_20261212_017": ["清新", "慵懒"], "anchor_20261212_018": ["复古", "街头"], "anchor_20261212_019": ["日系", "复古"],
            "anchor_20261212_020": ["慵懒"], "anchor_20261212_021": ["日系", "休闲"], "anchor_20261212_022": ["日系", "工装"],
            "anchor_20261212_023": ["日系", "休闲"], "anchor_20261212_027": ["日系", "宽松"], "anchor_20261212_029": ["日系", "高街"],
            "anchor_20261212_030": ["日系", "街头"], "anchor_20261212_032": ["复古", "学院"], "anchor_20261212_033": ["暗黑", "高街"],
            "anchor_20261212_034": ["意式", "雅痞"], "anchor_20261212_035": ["意式", "复古"], "anchor_20261212_038": ["极简", "雅痞"],
        ]
        for (id, tags) in expect { #expect(byId[id]?.styleTags == tags, "\(id)") }
        // 每个整套锚点都有标签
        #expect(all.filter { !$0.isDetail }.allSatisfy { !$0.styleTags.isEmpty })
    }

    @Test func japaneseIsItsOwnStyle() {
        let byId = Dictionary(uniqueKeysWithValues: all.map { ($0.id, $0) })
        let j = all.filter { $0.inStyleGroup("日系") }
        // 12-13 日常休闲批新增日系复古 6 + 日系Cityboy 6（共 24 条）；周末出游批再加 Cityboy 4 + 日系复古 4，共 32 条；社交聚会批再加日系复古 1，共 33 条；第四轮再加日系复古 1，共 34 条
        #expect(j.count == 34)
        #expect(!byId["anchor_20261212_022"]!.inStyleGroup("慵懒"))
        #expect(!byId["anchor_20261212_022"]!.inFamily("慵懒"))
        #expect(byId["anchor_20261212_021"]!.inStyleGroup("休闲"))
        #expect(!byId["anchor_20261212_017"]!.inStyleGroup("日系"))
    }

    @Test func unknownNameBecomesOneTag() throws {
        let first = try #require(all.first)
        var dict = try #require(try JSONSerialization.jsonObject(with: JSONEncoder().encode(first)) as? [String: Any])
        dict["category"] = "波西米亚"
        let a = try JSONDecoder().decode(InspirationAnchor.self, from: JSONSerialization.data(withJSONObject: dict))
        #expect(a.styleTags == ["波西米亚"])
        #expect(a.inStyleGroup("波西米亚"))
    }

    @Test func maleStylesIncludeRegions() {
        let s = DressChain.styles(anchors: all, isMale: true, occasion: nil)
        #expect(s.prefix(2).contains("日系"))
        #expect(s.contains("意式") && s.contains("街头") && s.contains("工装"))
        #expect(!s.contains("甜美"))
    }
}

/// 12-13 三改：风格下拉只列衣橱能搭出来的风格；试过的排前；端到端每个风格都能出套。
@MainActor
struct BuildableStyleTests {
    let all = AnchorLibrary.bundled()
    let preferred = Occasion.commute

    private func base(_ items: [Item], male: Bool) -> (FiveInput, [Occasion: SixContext]) {
        var city = City(name: "上海", district: "徐汇", low: 9, high: 16, sky: "多云", wind: 2)
        city.feelsLow = 7; city.feelsHigh = 15
        var ctx: [Occasion: SixContext] = [:]
        for o in Occasion.allCases {
            ctx[o] = SixContext(occasion: o, intent: nil, height: male ? 176 : 162, bust: 86, waist: 68, hips: 92, coldest: 7)
        }
        let input = FiveInput(items: items, occasion: preferred, intent: nil, city: city, ctx: ctx[preferred]!,
                              anchors: all, dateKey: "2026-12-14", isMale: male)
        return (input, ctx)
    }

    @Test func emptyWardrobeHasNoStyles() {
        let (b, ctx) = base([], male: false)
        #expect(DressChain.buildable(base: b, chosen: nil, preferred: preferred, ctx: ctx).isEmpty)
    }

    @Test func missingBottomsDropsEverything() {
        let items = Mock.wardrobe().filter { $0.slot != .bottom && !$0.tags.contains("onepiece") }
        let (b, ctx) = base(items, male: false)
        let ok = DressChain.buildable(base: b, chosen: nil, preferred: preferred, ctx: ctx)
        // 没有下装和连衣裙：带裤/裙主件的锚点都搭不出来
        for a in ok {
            let needsBottom = AnchorParser.pieces(a).contains { $0.family == .pants || $0.family == .skirt }
            #expect(!needsBottom, "\(a.id)")
        }
        let full = DressChain.buildable(base: base(Mock.wardrobe(), male: false).0, chosen: nil, preferred: preferred, ctx: ctx)
        #expect(ok.count < full.count)
    }

    @Test func dislikedOrDirtyItemsDoNotCount() {
        var items = Mock.wardrobe()
        for k in items.indices where items[k].slot == .bottom { items[k].status = .dirty }
        let (b, ctx) = base(items, male: false)
        let ok = DressChain.buildable(base: b, chosen: nil, preferred: preferred, ctx: ctx)
        #expect(ok.allSatisfy { a in !AnchorParser.pieces(a).contains { $0.family == .pants } })
    }

    @Test func triedStylesComeFirst() {
        let s0 = DressChain.styles(anchors: all, isMale: false, occasion: nil)
        let last = try! #require(s0.last)
        let s1 = DressChain.styles(anchors: all, isMale: false, occasion: nil, tried: [last: 2])
        #expect(s1.first == last)
        #expect(Set(s1) == Set(s0))
    }

    @Test func tagFamilies() {
        #expect(StyleElements.families(forTag: "慵懒") == ["慵懒"])
        #expect(StyleElements.families(forTag: "日系").isEmpty)
        #expect(StyleElements.elements("日系").isEmpty)
        let n = StyleElements.note(group: "日系", occasion: .interview, used: [], wardrobeHas: false)
        #expect(!n.contains("添置"))
        #expect(StyleElements.note(group: "复古", occasion: .interview, used: [], wardrobeHas: false).contains("添置"))
    }

    /// 端到端：下拉里每个风格，按生成时同样的方式定场合，跑整条管线都能出这个风格的套。
    @Test(arguments: [false, true])
    func everyListedStyleProducesALook(_ male: Bool) {
        let (b, ctx) = base(Mock.wardrobe(), male: male)
        let ok = DressChain.buildable(base: b, chosen: nil, preferred: preferred, ctx: ctx)
        let tags = DressChain.styles(anchors: ok, isMale: male, occasion: nil)
        print("buildable \(male ? "男" : "女")：\(ok.count) 条锚点，风格 \(tags)")
        #expect(!tags.isEmpty)
        for t in tags {
            let mine = ok.filter { $0.inStyleGroup(t) }
            let occ = DressChain.occasion(forStyle: t, preferred: preferred, anchors: mine, isMale: male)
            var input = b
            input.occasion = occ
            input.ctx = ctx[occ]!
            input.styleGroup = t
            let run = FivePipeline.run(input)
            let first = run.looks.first
            #expect(first != nil, "\(t)@\(occ.rawValue) 没出套")
            #expect(first?.anchor?.inStyleGroup(t) == true, "\(t)@\(occ.rawValue) 第一套锚点不带这个风格")
            #expect(first?.styleRelaxed == false, "\(t)@\(occ.rawValue) 第一套被放宽")
            print("  \(t)@\(occ.rawValue)：\(run.looks.count) 套，\(run.looks.map { $0.anchor?.id ?? "-" })")
        }
    }

    /// 选了去哪：每个风格都对得上这个场合并能出套。
    @Test(arguments: [Occasion.commute, .casual, .date, .interview])
    func chosenOccasion(_ occ: Occasion) {
        let (b, ctx) = base(Mock.wardrobe(), male: false)
        let ok = DressChain.buildable(base: b, chosen: occ, preferred: preferred, ctx: ctx)
        #expect(ok.allSatisfy { DressChain.fits($0, occ) })
        for t in DressChain.styles(anchors: ok, isMale: false, occasion: occ) {
            var input = b
            input.occasion = occ; input.ctx = ctx[occ]!; input.styleGroup = t
            let run = FivePipeline.run(input)
            #expect(run.looks.first?.anchor?.inStyleGroup(t) == true, "\(t)@\(occ.rawValue)")
            #expect(run.looks.first?.styleRelaxed == false, "\(t)@\(occ.rawValue)")
        }
    }
}


/// 12-13 四改：男士衣橱模拟，打印结果查质量；锁定单品围绕它重搭。
@MainActor
struct MaleSimTests {
    let all = AnchorLibrary.bundled()

    var wardrobe: [Item] {
        [
            mk("t1", "白色牛津纺衬衫", .top, "#F5F5F0", f: 4, neck: "collar"),
            mk("t2", "浅蓝色衬衫", .top, "#A9C4E0", f: 4, neck: "collar"),
            mk("t3", "黑色圆领T恤", .top, "#1C1C1C", f: 2, temp: 15...35, neck: "crew"),
            mk("t4", "白色圆领T恤", .top, "#F8F8F8", f: 2, temp: 15...35, neck: "crew"),
            mk("t5", "灰色连帽卫衣", .top, "#8A8A8A", f: 1, temp: 5...22, fit: "loose"),
            mk("t6", "藏青色针织衫", .top, "#1C2A44", f: 3, temp: 3...20, knit: "fine", neck: "crew"),
            mk("t7", "驼色高领毛衣", .top, "#C4A484", f: 3, temp: -5...15, knit: "chunky", neck: "turtle"),
            mk("b1", "卡其色工装裤", .bottom, "#B9A37E", f: 2, fit: "loose"),
            mk("b2", "深蓝直筒牛仔裤", .bottom, "#2B3A55", f: 2),
            mk("b3", "黑色西裤", .bottom, "#1C1C1C", f: 4, fit: "slim"),
            mk("b4", "灰色休闲裤", .bottom, "#7A7A7A", f: 3),
            mk("o1", "黑色短款夹克", .outer, "#1C1C1C", f: 2, temp: 5...20, coat: "short"),
            mk("o2", "藏青色西装外套", .outer, "#1C2A44", f: 4, temp: 8...22, structure: "crisp"),
            mk("o3", "卡其色风衣", .outer, "#C3B091", f: 3, temp: 5...18, coat: "long", structure: "crisp"),
            mk("o4", "军绿色工装外套", .outer, "#556B2F", f: 2, temp: 3...18),
            mk("o5", "黑色羽绒服", .outer, "#1C1C1C", f: 2, temp: -20...6),
            mk("s1", "小白鞋", .shoes, "#F8F8F8", f: 2, tags: ["sneakers", "white"]),
            mk("s2", "黑色德比皮鞋", .shoes, "#1C1C1C", f: 4),
            mk("s3", "棕色乐福鞋", .shoes, "#6B3E26", f: 4),
            mk("s4", "德训鞋", .shoes, "#EDE6DA", f: 2, tags: ["sneakers"]),
            mk("g1", "黑色双肩包", .bag, "#1C1C1C", f: 2),
            mk("a1", "钢带手表", .acc, "#C0C0C0", tags: ["watch"]),
        ]
    }

    func input(_ occ: Occasion, style: String? = nil, locked: String? = nil) -> FiveInput {
        var city = City(name: "上海", district: "徐汇", low: 9, high: 16, sky: "多云", wind: 2)
        city.feelsLow = 7; city.feelsHigh = 15
        let c = SixContext(occasion: occ, intent: nil, height: 176, bust: 96, waist: 80, hips: 96, coldest: 7)
        return FiveInput(items: wardrobe, occasion: occ, intent: nil, city: city, ctx: c, anchors: all,
                         dateKey: "2026-12-14", isMale: true, styleGroup: style, lockedItemId: locked)
    }

    @discardableResult
    func dump(_ title: String, _ run: FiveRun) -> String {
        var out = "== \(title)：\(run.looks.count) 套\n"
        for l in run.looks {
            out += "  [\(l.anchor?.id ?? "free") \(l.anchor?.styleTags.joined(separator: "/") ?? "")] \(Int(l.result.total)) 分 "
                  + l.items.map(\.name).joined(separator: " + ") + "\n"
        }
        print(out)
        return out
    }


    @Test(arguments: [Occasion.commute, .casual, .date, .party])
    func simulate(_ occ: Occasion) {
        let run = FivePipeline.run(input(occ))
        dump(occ.rawValue, run)
        #expect(run.looks.count >= 2, "\(occ.rawValue)")
        if run.looks.count == 2 { #expect(run.looks[0].anchor?.id != run.looks[1].anchor?.id) }
        for l in run.looks {
            #expect(l.items.contains { $0.slot == .bottom }, "\(occ.rawValue) 缺下装")
            #expect(l.items.contains { $0.slot == .shoes }, "\(occ.rawValue) 缺鞋")
        }
    }

    @Test(arguments: ["b1", "o4", "t7", "b3"])
    func lockedRebuildsAround(_ id: String) {
        let free = FivePipeline.run(input(.casual))
        let run = FivePipeline.run(input(.casual, locked: id))
        let name = wardrobe.first { $0.id == id }!.name
        dump("逛街 锁定「\(name)」", run)
        #expect(!run.looks.isEmpty)
        #expect(run.looks.allSatisfy { $0.items.contains { $0.id == id } })
        if run.looks.count == 2 { #expect(run.looks[0].anchor?.id != run.looks[1].anchor?.id) }
        // 不是在不锁定的结果上只换掉一件：其余主件至少有一套和不锁定时不同
        let mains: (FiveLook) -> Set<String> = { l in Set(l.items.filter { [.top, .bottom, .outer, .shoes].contains($0.slot) && $0.id != id }.map(\.id)) }
        let before = free.looks.map(mains)
        #expect(run.looks.contains { !before.contains(mains($0)) })
    }

    // 12-13 五改：冲突时降级保底，永不给 0 套，并如实标注。
    @Test func degradeNeverReturnsEmptyOnConflict() {
        // 商务 + 复古，且衣橱只有正式度不够的单品：正常硬过滤下无下装可用，必须靠降级出套。
        var inp = input(.business, style: "复古")
        inp.items = wardrobe.filter { ["t6", "b4", "s3", "o3"].contains($0.id) }
        let run = FivePipeline.run(inp)
        dump("商务+复古（降级）", run)
        #expect(!run.looks.isEmpty)
        #expect(run.looks.allSatisfy { $0.pack?.degradeNote != nil || $0.degradeNote != nil })
        #expect(run.looks.allSatisfy { $0.items.contains { $0.slot == .bottom } && $0.items.contains { $0.slot == .shoes } })
    }

    // 12-13 五改：裤子/裙子大类平替，子类没沾边算平替要标注；外套永不算。
    @Test func pantsSkirtLooseSubstituteAndOuterStrict() {
        let wide = AnchorPiece(raw: "黑色阔腿裤", family: .pants, subtype: [["阔腿"]], colourName: "黑",
                               colourHex: "#1C1C1C", materials: [], fit: nil, waistHigh: false, accKind: nil, isMain: true)
        let suitPants = mk("sp", "黑色西裤", .bottom, "#1C1C1C", f: 4, fit: "slim")
        let skirt = mk("sk", "黑色半身裙", .bottom, "#1C1C1C", f: 3)
        #expect(FivePipeline.belongsLoose(suitPants, to: wide))
        #expect(FivePipeline.belongsLoose(skirt, to: wide))
        #expect(FivePipeline.isSubstitute(suitPants, to: wide))
        #expect(FivePipeline.isSubstitute(skirt, to: wide))
        let wideItem = mk("wp", "黑色阔腿裤", .bottom, "#1C1C1C", f: 3, fit: "loose")
        #expect(!FivePipeline.isSubstitute(wideItem, to: wide))
        let outerPiece = AnchorPiece(raw: "黑色大衣", family: .outer, subtype: [["大衣"]], colourName: "黑",
                                     colourHex: "#1C1C1C", materials: [], fit: nil, waistHigh: false, accKind: nil, isMain: false)
        let coat = mk("oc", "黑色夹克", .outer, "#1C1C1C", f: 2)
        #expect(!FivePipeline.isSubstitute(coat, to: outerPiece))
        #expect(!FivePipeline.belongsLoose(coat, to: wide))
    }

    @Test func harmonyPrefersNeutralsAndContrastFit() {
        let khakiLoose = wardrobe.first { $0.id == "b1" }!
        let blackTee = wardrobe.first { $0.id == "t3" }!
        let hoodie = wardrobe.first { $0.id == "t5" }!
        #expect(FivePipeline.harmony(blackTee, with: khakiLoose) > FivePipeline.harmony(hoodie, with: khakiLoose))
    }
}

// MARK: - 12-13 追加 5 条办公锚点（f_office_01 等）

@MainActor
struct AnchorBatchOffice20261213Tests {
    private let newIds = ["anchor_f_office_01", "anchor_f_interview_01", "anchor_f_creative_01",
                        "anchor_f_general_01", "anchor_f_daily_01"]
    private var added: [InspirationAnchor] { AnchorLibrary.bundled().filter { newIds.contains($0.id) } }

    @Test func appendedFiveAtEndAfter39() {
        let all = AnchorLibrary.bundled()
        #expect(all.count == 180)
        #expect(Array(all[39..<44]).map(\.id) == newIds)
        #expect(added.map(\.id) == newIds)
    }

    @Test func wholeOutfitsAndGender() {
        #expect(added.allSatisfy { !$0.isDetail })
        #expect(added.prefix(4).allSatisfy { $0.genderOK(male: false) && !$0.genderOK(male: true) })
        #expect(added.last!.genderOK(male: false) && added.last!.genderOK(male: true))
        for a in added {
            let p = AnchorParser.pieces(a)
            #expect(p.contains { $0.family == .top && $0.isMain }, "\(a.id) 缺主上衣")
            #expect(p.contains { ($0.family == .pants || $0.family == .skirt) && $0.isMain }, "\(a.id) 缺主下装")
            #expect(p.filter { $0.family == .shoes }.count == 1, "\(a.id) 鞋")
        }
        let byId = Dictionary(uniqueKeysWithValues: added.map { ($0.id, $0) })
        // 开衫按现有读法归上衣层（f02 针织开衫同此），不断言外套位
        #expect(AnchorParser.pieces(byId["anchor_f_office_01"]!).contains { $0.raw.contains("开衫") })
        #expect(AnchorParser.pieces(byId["anchor_f_creative_01"]!).contains { $0.family == .acc && $0.raw.contains("项链") })
        #expect(AnchorParser.pieces(byId["anchor_f_general_01"]!).contains { $0.family == .skirt })
    }

    @Test func newSceneWordsMapToCommute() {
        #expect(AnchorRanker.occasions(for: "办公室") == [.commute])
        #expect(AnchorRanker.occasions(for: "正式通勤") == [.commute])
        #expect(AnchorRanker.occasions(for: "休闲办公") == [.commute])
        #expect(AnchorRanker.occasions(for: "行政") == [.commute])
        #expect(AnchorRanker.occasions(for: "互联网") == [.commute])
        let byId = Dictionary(uniqueKeysWithValues: added.map { ($0.id, $0) })
        #expect(Set(byId["anchor_f_interview_01"]!.scene.flatMap { AnchorRanker.occasions(for: $0) }).contains(.interview))
        #expect(Set(byId["anchor_f_office_01"]!.scene.flatMap { AnchorRanker.occasions(for: $0) }).contains(.commute))
    }
}

// MARK: - 12-13 男士面试二批 3 条（anchor_m_interview_04–06，清单里 01–03 未补发，本批只加 04–06）

@MainActor
struct AnchorBatchInterviewM2_20261213Tests {
    private let newIds = ["anchor_m_interview_04", "anchor_m_interview_05", "anchor_m_interview_06"]
    private var added: [InspirationAnchor] { AnchorLibrary.bundled().filter { newIds.contains($0.id) } }

    @Test func appendedThreeAtEnd() {
        let all = AnchorLibrary.bundled()
        #expect(all.count == 180)
        #expect(Array(all[44..<47]).map(\.id) == newIds)
        #expect(added.map(\.id) == newIds)
    }

    @Test func maleOnlyWholeOutfits() {
        #expect(added.count == 3)
        #expect(added.allSatisfy { !$0.isDetail && $0.genderOK(male: true) && !$0.genderOK(male: false) })
        for a in added {
            let p = AnchorParser.pieces(a)
            #expect(p.contains { $0.family == .top && $0.isMain }, "\(a.id) 缺主上衣")
            #expect(p.contains { $0.family == .pants && $0.isMain }, "\(a.id) 缺主下装")
            #expect(p.filter { $0.family == .shoes }.count == 1, "\(a.id) 鞋")
            #expect(Set(a.scene.flatMap { AnchorRanker.occasions(for: $0) }).contains(.interview), "\(a.id) 应含面试场合")
        }
    }
}

// MARK: - 12-13 男士休闲批 5 条（anchor_m_casual_01–05，用户原稿）

@MainActor
struct AnchorBatchCasualM20261213Tests {
    private let newIds = ["anchor_m_casual_01", "anchor_m_casual_02", "anchor_m_casual_03", "anchor_m_casual_04", "anchor_m_casual_05"]
    private var added: [InspirationAnchor] { AnchorLibrary.bundled().filter { newIds.contains($0.id) } }

    @Test func appendedFiveAtEnd() {
        let all = AnchorLibrary.bundled()
        #expect(all.count == 180)
        #expect(Array(all[47..<52]).map(\.id) == newIds)
        #expect(added.map(\.id) == newIds)
    }

    @Test func maleOnlyWholeOutfits() {
        #expect(added.count == 5)
        #expect(added.allSatisfy { !$0.isDetail && $0.genderOK(male: true) && !$0.genderOK(male: false) })
        for a in added {
            let p = AnchorParser.pieces(a)
            #expect(p.contains { $0.family == .top && $0.isMain }, "\(a.id) 缺主上衣")
            #expect(p.contains { $0.family == .pants && $0.isMain }, "\(a.id) 缺主下装")
            #expect(p.filter { $0.family == .shoes }.count == 1, "\(a.id) 鞋")
        }
    }

    private func pieces(_ id: String) -> [AnchorPiece] {
        AnchorParser.pieces(added.first { $0.id == id } ?? added[0])
    }

    @Test func parsingDetails() {
        // 03 极简叠穿：白色衬衫在 mid 槽，仍能拆出衬衫件。
        #expect(pieces("anchor_m_casual_03").contains { $0.raw.contains("衬衫") })
        // 04 知识分子风：绞花开衫按现有读法归上衣层，眼镜归配饰。
        let p04 = pieces("anchor_m_casual_04")
        #expect(p04.contains { $0.family == .top && $0.raw.contains("开衫") })
        #expect(p04.contains { $0.family == .acc && $0.raw.contains("眼镜") })
        // 05 周末出街：黑色绞花Polo 认作主上衣。
        #expect(pieces("anchor_m_casual_05").contains { $0.family == .top && $0.isMain && $0.raw.contains("Polo") })
    }

    @Test func scenesMapped() {
        func occ(_ id: String) -> [Occasion] {
            let a = added.first { $0.id == id } ?? added[0]
            return a.scene.flatMap { AnchorRanker.occasions(for: $0) }
        }
        #expect(occ("anchor_m_casual_01").contains(.casual))
        #expect(occ("anchor_m_casual_02").contains(.party))
        #expect(occ("anchor_m_casual_04").contains(.commute))
        #expect(occ("anchor_m_casual_04").contains(.date))
        #expect(occ("anchor_m_casual_05").contains(.casual))
    }
}

// MARK: - 12-13 女士秋冬批 6 条（anchor_f_autumn_01–06，用户原稿）

@MainActor
struct AnchorBatchFemaleAutumn20261213Tests {
    private let newIds = ["anchor_f_autumn_01", "anchor_f_autumn_02", "anchor_f_autumn_03", "anchor_f_autumn_04", "anchor_f_autumn_05", "anchor_f_autumn_06"]
    private var added: [InspirationAnchor] { AnchorLibrary.bundled().filter { newIds.contains($0.id) } }

    @Test func appendedSixAtEnd() {
        let all = AnchorLibrary.bundled()
        #expect(all.count == 180)
        #expect(Array(all[52..<58]).map(\.id) == newIds)
        #expect(added.map(\.id) == newIds)
    }

    @Test func femaleOnlyWholeOutfits() {
        #expect(added.count == 6)
        #expect(added.allSatisfy { !$0.isDetail && $0.genderOK(male: false) && !$0.genderOK(male: true) })
        for a in added {
            let p = AnchorParser.pieces(a)
            #expect(p.contains { $0.family == .top && $0.isMain }, "\(a.id) 缺主上衣")
            #expect(p.contains { ($0.family == .pants || $0.family == .skirt) && $0.isMain }, "\(a.id) 缺主下装")
            #expect(p.filter { $0.family == .shoes }.count == 1, "\(a.id) 鞋")
        }
    }

    private func pieces(_ id: String) -> [AnchorPiece] {
        AnchorParser.pieces(added.first { $0.id == id } ?? added[0])
    }

    @Test func parsingDetails() {
        // 04 羽绒服认外套（本批补的解析词），颜色焦糖认得。
        let p04 = pieces("anchor_f_autumn_04")
        #expect(p04.contains { $0.family == .outer && $0.raw.contains("羽绒") })
        #expect(p04.contains { $0.colourName == "焦糖" })
        // 03 百褶半身裙认裙位；05 西装阔腿裤仍认裤位（西装在裤之后），颜色灰褐认得。
        #expect(pieces("anchor_f_autumn_03").contains { $0.family == .skirt && $0.raw.contains("百褶") })
        let p05 = pieces("anchor_f_autumn_05")
        #expect(p05.contains { $0.family == .pants && $0.raw.contains("阔腿裤") })
        #expect(p05.contains { $0.colourName == "灰褐" })
        // 06 羽绒马甲认外套，衬衫+针织叠穿认上衣。
        let p06 = pieces("anchor_f_autumn_06")
        #expect(p06.contains { $0.family == .outer && $0.raw.contains("马甲") })
        #expect(p06.contains { $0.family == .top && $0.raw.contains("衬衫") })
    }

    @Test func scenesMapped() {
        func occ(_ id: String) -> [Occasion] {
            let a = added.first { $0.id == id } ?? added[0]
            return a.scene.flatMap { AnchorRanker.occasions(for: $0) }
        }
        #expect(occ("anchor_f_autumn_01").contains(.commute))
        #expect(occ("anchor_f_autumn_02").contains(.party))
        #expect(occ("anchor_f_autumn_02").contains(.casual))
        #expect(occ("anchor_f_autumn_03").contains(.commute))
        #expect(occ("anchor_f_autumn_04").contains(.commute))
        #expect(occ("anchor_f_autumn_06").contains(.casual))
        #expect(occ("anchor_f_autumn_06").contains(.date))
    }
}

// MARK: - 12-13 男士秋冬批 6 条（anchor_m_autumn_01–06，用户原稿）

@MainActor
struct AnchorBatchMaleAutumn20261213Tests {
    private let newIds = ["anchor_m_autumn_01", "anchor_m_autumn_02", "anchor_m_autumn_03", "anchor_m_autumn_04", "anchor_m_autumn_05", "anchor_m_autumn_06"]
    private var added: [InspirationAnchor] { AnchorLibrary.bundled().filter { newIds.contains($0.id) } }

    @Test func appendedSixAtEnd() {
        let all = AnchorLibrary.bundled()
        #expect(all.count == 180)
        #expect(Array(all[58..<64]).map(\.id) == newIds)
        #expect(added.map(\.id) == newIds)
    }

    @Test func maleOnlyWholeOutfits() {
        #expect(added.count == 6)
        #expect(added.allSatisfy { !$0.isDetail && $0.genderOK(male: true) && !$0.genderOK(male: false) })
        for a in added {
            let p = AnchorParser.pieces(a)
            #expect(p.contains { $0.family == .top && $0.isMain }, "\(a.id) 缺主上衣")
            #expect(p.contains { $0.family == .pants && $0.isMain }, "\(a.id) 缺主下装")
            #expect(p.filter { $0.family == .shoes }.count == 1, "\(a.id) 鞋")
        }
    }

    private func pieces(_ id: String) -> [AnchorPiece] {
        AnchorParser.pieces(added.first { $0.id == id } ?? added[0])
    }

    @Test func parsingDetails() {
        // 01 灰色V领开衫按现有读法归上衣层（不是外套位），衬衫也在上衣层。
        let p01 = pieces("anchor_m_autumn_01")
        #expect(p01.contains { $0.family == .top && $0.raw.contains("开衫") })
        #expect(p01.contains { $0.family == .top && $0.raw.contains("衬衫") })
        // 02 针织衫作主上衣，mid 槽衬衫+领带能拆出衬衫件。
        let p02 = pieces("anchor_m_autumn_02")
        #expect(p02.contains { $0.family == .top && $0.isMain && $0.raw.contains("针织") })
        #expect(p02.contains { $0.raw.contains("衬衫") })
        // 03 猎装夹克认外套，橄榄绿颜色认得。
        let p03 = pieces("anchor_m_autumn_03")
        #expect(p03.contains { $0.family == .outer && $0.raw.contains("夹克") })
        #expect(p03.contains { $0.colourName == "橄榄绿" })
        // 05 格纹外套认外套；06 灯芯绒夹克认外套，酒红颜色认得。
        #expect(pieces("anchor_m_autumn_05").contains { $0.family == .outer && $0.raw.contains("外套") })
        let p06 = pieces("anchor_m_autumn_06")
        #expect(p06.contains { $0.family == .outer && $0.raw.contains("夹克") })
        #expect(p06.contains { $0.colourName == "酒红" })
    }

    @Test func scenesMapped() {
        func occ(_ id: String) -> [Occasion] {
            let a = added.first { $0.id == id } ?? added[0]
            return a.scene.flatMap { AnchorRanker.occasions(for: $0) }
        }
        #expect(occ("anchor_m_autumn_01").contains(.commute))
        #expect(occ("anchor_m_autumn_01").contains(.date))
        #expect(occ("anchor_m_autumn_02").contains(.commute))
        #expect(occ("anchor_m_autumn_02").contains(.casual))
        #expect(occ("anchor_m_autumn_03").contains(.casual))
        #expect(occ("anchor_m_autumn_04").contains(.commute))
        #expect(occ("anchor_m_autumn_04").contains(.casual))
        #expect(occ("anchor_m_autumn_05").contains(.casual))
        #expect(occ("anchor_m_autumn_06").contains(.date))
    }
}

// MARK: - 12-13 女士日常批 8 条（anchor_f_daily_01_new、02–08，用户原稿；01 与办公批同名故加 _new）

@MainActor
struct AnchorBatchFemaleDaily20261213Tests {
    private let newIds = ["anchor_f_daily_01_new", "anchor_f_daily_02", "anchor_f_daily_03", "anchor_f_daily_04", "anchor_f_daily_05", "anchor_f_daily_06", "anchor_f_daily_07", "anchor_f_daily_08"]
    private var added: [InspirationAnchor] { AnchorLibrary.bundled().filter { newIds.contains($0.id) } }

    @Test func appendedEightAtEnd() {
        let all = AnchorLibrary.bundled()
        #expect(all.count == 180)
        // 12-13 日常休闲批追加后这批不再是末尾，按原位置 64..<72 取
        #expect(Array(all[64..<72]).map(\.id) == newIds)
        #expect(added.map(\.id) == newIds)
        // 办公批那条同名旧锚点仍在、未被覆盖
        #expect(all.filter { $0.id == "anchor_f_daily_01" }.count == 1)
    }

    @Test func femaleOnlyWholeOutfits() {
        #expect(added.count == 8)
        #expect(added.allSatisfy { !$0.isDetail && $0.genderOK(male: false) && !$0.genderOK(male: true) })
        for a in added {
            let p = AnchorParser.pieces(a)
            #expect(p.contains { $0.family == .top && $0.isMain }, "\(a.id) 缺主上衣")
            #expect(p.contains { ($0.family == .pants || $0.family == .skirt) && $0.isMain }, "\(a.id) 缺主下装")
            #expect(p.filter { $0.family == .shoes }.count == 1, "\(a.id) 鞋")
        }
    }

    private func pieces(_ id: String) -> [AnchorPiece] {
        AnchorParser.pieces(added.first { $0.id == id } ?? added[0])
    }

    @Test func parsingDetails() {
        // 01 直筒半裙认裙位；02 Polo 认主上衣。
        #expect(pieces("anchor_f_daily_01_new").contains { $0.family == .skirt && $0.raw.contains("半裙") })
        #expect(pieces("anchor_f_daily_02").contains { $0.family == .top && $0.isMain && $0.raw.contains("Polo") })
        // 03 西装短裤认裤位（裤在西装之前）；06 麂皮短夹克认外套。
        #expect(pieces("anchor_f_daily_03").contains { $0.family == .pants && $0.raw.contains("短裤") })
        #expect(pieces("anchor_f_daily_06").contains { $0.family == .outer && $0.raw.contains("夹克") })
        // 07 小香风开衫按现有读法归上衣层，打底作主上衣，灰绿颜色认得。
        let p07 = pieces("anchor_f_daily_07")
        #expect(p07.contains { $0.family == .top && $0.raw.contains("开衫") })
        #expect(p07.contains { $0.colourName == "灰绿" })
    }

    @Test func scenesMapped() {
        func occ(_ id: String) -> [Occasion] {
            let a = added.first { $0.id == id } ?? added[0]
            return a.scene.flatMap { AnchorRanker.occasions(for: $0) }
        }
        #expect(occ("anchor_f_daily_01_new").contains(.commute))
        #expect(occ("anchor_f_daily_02").contains(.party))
        #expect(occ("anchor_f_daily_03").contains(.date))
        #expect(occ("anchor_f_daily_05").contains(.date))
        #expect(occ("anchor_f_daily_06").contains(.date))
        #expect(occ("anchor_f_daily_06").contains(.party))
        #expect(occ("anchor_f_daily_07").contains(.commute))
        #expect(occ("anchor_f_daily_08").contains(.casual))
    }
}

struct StyleMixTests {
    let mix = StyleMix.loadBundled()

    @Test func bundledTableLoadsAllBands() {
        #expect(mix.bands.count == 3)
        #expect(mix.bands["formality_1_4"]?.avoidPairs.count == 3)
        #expect(mix.bands["formality_4_7"]?.avoidPairs.count == 6)
        #expect(mix.bands["formality_7_10"]?.safePairs.count == 6)
    }

    @Test func grades() {
        #expect(mix.grade("cleanfit", "cleanfit", formality: 3) == .pure)
        #expect(mix.grade("korean_minimal", "cleanfit", formality: 3) == .safe)
        #expect(mix.grade("cleanfit", "korean_minimal", formality: 3) == .safe) // 顺序无关
        #expect(mix.grade("street", "cleanfit", formality: 3) == .mixed)
        #expect(mix.grade("japanese_mori", "street", formality: 2) == .avoid)
        #expect(mix.grade("preppy", "cleanfit", formality: 2) == .mixed) // 表外按有主次 80
    }

    @Test func crossBandBetterGradeWinsButAvoidDominates() {
        // f=4：1-4 段表外（mixed）、4-7 段安全 → 取安全。
        #expect(mix.grade("french_chic", "quiet_luxury", formality: 4) == .safe)
        // f=7：两段都判不建议 → 过滤。
        #expect(mix.grade("baroque", "cleanfit", formality: 7) == .avoid)
        #expect(mix.grade("baroque", "cleanfit", formality: 5) == .avoid)
        #expect(StyleMix.Level.safe.score == 90)
        #expect(StyleMix.Level.mixed.score == 80)
        #expect(StyleMix.Level.avoid.score == 0)
    }
}

// MARK: - 12-13 日常休闲批 48 条（casual_daily，用户原稿；韩系极简/Cityboy/日系复古/森系/Cleanfit/无性别极简/运动优雅/复古，每风格男/女/通用各 2）

@MainActor
struct AnchorBatchCasualDaily20261213Tests {
    private let newIds = ["anchor_km_f_01", "anchor_km_f_02", "anchor_km_m_01", "anchor_km_m_02", "anchor_km_u_01", "anchor_km_u_02",
                          "anchor_cb_f_01", "anchor_cb_f_02", "anchor_cb_m_01", "anchor_cb_m_02", "anchor_cb_u_01", "anchor_cb_u_02",
                          "anchor_jr_f_01", "anchor_jr_f_02", "anchor_jr_m_01", "anchor_jr_m_02", "anchor_jr_u_01", "anchor_jr_u_02",
                          "anchor_mori_f_01", "anchor_mori_f_02", "anchor_mori_m_01", "anchor_mori_m_02", "anchor_mori_u_01", "anchor_mori_u_02",
                          "anchor_cf_f_01", "anchor_cf_f_02", "anchor_cf_m_01", "anchor_cf_m_02", "anchor_cf_u_01", "anchor_cf_u_02",
                          "anchor_um_f_01", "anchor_um_f_02", "anchor_um_m_01", "anchor_um_m_02", "anchor_um_u_01", "anchor_um_u_02",
                          "anchor_af_f_01", "anchor_af_f_02", "anchor_af_m_01", "anchor_af_m_02", "anchor_af_u_01", "anchor_af_u_02",
                          "anchor_vt_f_01", "anchor_vt_f_02", "anchor_vt_m_01", "anchor_vt_m_02", "anchor_vt_u_01", "anchor_vt_u_02"]
    private var added: [InspirationAnchor] { AnchorLibrary.bundled().filter { newIds.contains($0.id) } }
    private func anchor(_ id: String) -> InspirationAnchor { added.first { $0.id == id } ?? added[0] }

    @Test func appended48AtEndOld72Untouched() {
        let all = AnchorLibrary.bundled()
        #expect(all.count == 180)
        #expect(Array(all[72..<120]).map(\.id) == newIds)
        #expect(all[71].id == "anchor_f_daily_08")
        #expect(added.map(\.id) == newIds)
    }

    @Test func wholeOutfitsAndGenders() {
        #expect(added.count == 48)
        #expect(added.filter { $0.gender == "female" }.count == 16)
        #expect(added.filter { $0.gender == "male" }.count == 16)
        #expect(added.filter { $0.gender == "unisex" }.count == 16)
        #expect(added.allSatisfy { !$0.isDetail })
        for a in added {
            let p = AnchorParser.pieces(a)
            #expect(p.contains { ($0.family == .top || $0.family == .dress) && $0.isMain }, "\(a.id) 缺主上衣/裙")
            #expect(p.contains { $0.family == .dress && $0.isMain } || p.contains { ($0.family == .pants || $0.family == .skirt) && $0.isMain }, "\(a.id) 缺主下装/裙")
            #expect(p.contains { $0.family == .shoes && $0.isMain }, "\(a.id) 缺主鞋")
        }
    }

    @Test func jrM01OuterOnlyAndSocksAsTips() {
        // JR_M_01 原稿不改：灯芯绒短外套在 outer 槽、无内搭上衣槽，拆出来升为主上衣。
        let jr = anchor("anchor_jr_m_01")
        #expect(jr.slots.contains { $0.slot == "outer" && $0.type.contains("灯芯绒短外套") })
        #expect(!jr.slots.contains { $0.slot == "top" })
        #expect(AnchorParser.pieces(jr).contains { $0.family == .top && $0.isMain && $0.raw.contains("灯芯绒") })
        // 袜子不进槽位，转存 sockTip。
        for id in ["anchor_km_f_01", "anchor_km_f_02"] {
            let a = anchor(id)
            #expect(a.designParams["sockTip"]?.contains("袜") == true)
            #expect(!a.slots.contains { $0.type.contains("袜") })
        }
    }

    @Test func formalityLevelsAndStyleIds() {
        #expect(anchor("anchor_km_f_01").designParams["formalityLevel"] == "1")
        #expect(anchor("anchor_km_m_02").designParams["formalityLevel"] == "3")
        #expect(anchor("anchor_cf_m_01").designParams["formalityLevel"] == "2")
        #expect(anchor("anchor_af_f_01").designParams["formalityLevel"] == "1")
        #expect(anchor("anchor_cb_f_01").designParams["styleId"] == "japanese_cityboy")
        #expect(anchor("anchor_mori_f_01").designParams["styleId"] == "japanese_mori")
        #expect(anchor("anchor_km_f_01").designParams["mixCompatible"]?.contains("japanese_mori") == true)
        #expect(added.allSatisfy { a in a.scene.flatMap { AnchorRanker.occasions(for: $0) }.contains(.casual) })
    }
}

// MARK: - 12-13 周末出游批 44 条（weekend_outing，用户原稿；7 个风格，Cityboy 无女士款）

@MainActor
struct AnchorBatchWeekendOuting20261213Tests {
    private let newIds = ["anchor_wo_km_f_01", "anchor_wo_km_f_02", "anchor_wo_km_m_01", "anchor_wo_km_m_02", "anchor_wo_km_u_01", "anchor_wo_km_u_02",
                          "anchor_wo_cb_m_01", "anchor_wo_cb_m_02", "anchor_wo_cb_u_01", "anchor_wo_cb_u_02",
                          "anchor_wo_jr_m_01", "anchor_wo_jr_m_02", "anchor_wo_jr_u_01", "anchor_wo_jr_u_02",
                          "anchor_wo_mori_f_01", "anchor_wo_mori_f_02", "anchor_wo_mori_m_01", "anchor_wo_mori_m_02", "anchor_wo_mori_u_01", "anchor_wo_mori_u_02",
                          "anchor_wo_cf_f_01", "anchor_wo_cf_f_02", "anchor_wo_cf_m_01", "anchor_wo_cf_m_02", "anchor_wo_cf_u_01", "anchor_wo_cf_u_02",
                          "anchor_wo_um_f_01", "anchor_wo_um_f_02", "anchor_wo_um_m_01", "anchor_wo_um_m_02", "anchor_wo_um_u_01", "anchor_wo_um_u_02",
                          "anchor_wo_af_f_01", "anchor_wo_af_f_02", "anchor_wo_af_m_01", "anchor_wo_af_m_02", "anchor_wo_af_u_01", "anchor_wo_af_u_02",
                          "anchor_wo_vt_f_01", "anchor_wo_vt_f_02", "anchor_wo_vt_m_01", "anchor_wo_vt_m_02", "anchor_wo_vt_u_01", "anchor_wo_vt_u_02"]
    private var added: [InspirationAnchor] { AnchorLibrary.bundled().filter { newIds.contains($0.id) } }
    private func anchor(_ id: String) -> InspirationAnchor { added.first { $0.id == id } ?? added[0] }

    @Test func appended44AtEndOld120Untouched() {
        let all = AnchorLibrary.bundled()
        #expect(all.count == 180)
        #expect(Array(all[120..<164]).map(\.id) == newIds)
        #expect(added.map(\.id) == newIds)
    }

    @Test func wholeOutfitsAndGenders() {
        #expect(added.count == 44)
        #expect(added.filter { $0.gender == "female" }.count == 12)
        #expect(added.filter { $0.gender == "male" }.count == 16)
        #expect(added.filter { $0.gender == "unisex" }.count == 16)
        #expect(added.allSatisfy { !$0.isDetail })
        for a in added {
            let p = AnchorParser.pieces(a)
            #expect(p.contains { ($0.family == .top || $0.family == .dress) && $0.isMain }, "\(a.id) 缺主上衣/裙")
            #expect(p.contains { ($0.family == .pants || $0.family == .skirt) && $0.isMain }, "\(a.id) 缺主下装/裙")
            #expect(p.contains { $0.family == .shoes && $0.isMain }, "\(a.id) 缺主鞋")
        }
    }

    @Test func formalityAndStyleIds() {
        #expect(added.allSatisfy { ["2", "3", "4"].contains($0.designParams["formalityLevel"] ?? "") })
        #expect(anchor("anchor_wo_cf_m_02").designParams["formalityLevel"] == "4")
        #expect(anchor("anchor_wo_af_f_01").designParams["formalityLevel"] == "2")
        #expect(anchor("anchor_wo_cb_m_01").designParams["styleId"] == "japanese_cityboy")
        #expect(anchor("anchor_wo_mori_f_01").designParams["styleId"] == "japanese_mori")
        // CF_F_02 原稿互搭截断，只存已收到的 korean_minimal，不补猜。
        #expect(anchor("anchor_wo_cf_f_02").designParams["mixCompatible"] == "korean_minimal")
    }

    @Test func newWordsParse() {
        let zhaoshan = AnchorParser.pieces(anchor("anchor_wo_mori_f_02"))
        #expect(zhaoshan.contains { $0.family == .top && $0.isMain && $0.raw.contains("罩衫") })
        #expect(zhaoshan.contains { $0.colourName == "奶杏" })
        let tuoxie = AnchorParser.pieces(anchor("anchor_wo_mori_f_01"))
        #expect(tuoxie.contains { $0.family == .shoes && $0.isMain && $0.raw.contains("拖鞋") })
        #expect(AnchorParser.parse("奶杏色碎花罩衫")?.family == .top)
        #expect(AnchorParser.parse("棕色木底拖鞋")?.family == .shoes)
    }
}

// MARK: - 12-13 社交聚会批 12 条（social_gathering，用户原稿三轮；正式度 4-6）
struct AnchorBatchSocialGathering20261213Tests {
    private let newIds = ["anchor_sg_fc_f_01", "anchor_sg_kr_f_01", "anchor_sg_km_m_01", "anchor_sg_vt_f_01",
                          "anchor_sg_um_f_01", "anchor_sg_jr_m_01", "anchor_sg_fc_f_02", "anchor_sg_cf_f_01",
                          "anchor_sg_km_f_01", "anchor_sg_ql_f_01", "anchor_sg_vt_m_01", "anchor_sg_kr_m_01"]
    private var added: [InspirationAnchor] { AnchorLibrary.bundled().filter { newIds.contains($0.id) } }
    private func anchor(_ id: String) -> InspirationAnchor { added.first { $0.id == id } ?? added[0] }

    @Test func appended12AtEndOld164Untouched() {
        let all = AnchorLibrary.bundled()
        #expect(all.count == 180)
        #expect(Array(all[164..<176]).map(\.id) == newIds)
        #expect(added.map(\.id) == newIds)
    }

    @Test func wholeOutfitsAndGenders() {
        #expect(added.count == 12)
        #expect(added.filter { $0.gender == "female" }.count == 8)
        #expect(added.filter { $0.gender == "male" }.count == 4)
        #expect(added.allSatisfy { !$0.isDetail })
        for a in added {
            let p = AnchorParser.pieces(a)
            #expect(p.contains { ($0.family == .top || $0.family == .dress) && $0.isMain }, "\(a.id) 缺主上衣/裙")
            #expect(p.contains { ($0.family == .pants || $0.family == .skirt) && $0.isMain }, "\(a.id) 缺主下装/裙")
            #expect(p.contains { $0.family == .shoes && $0.isMain }, "\(a.id) 缺主鞋")
        }
    }

    @Test func formalityAndStyleIds() {
        #expect(added.allSatisfy { ["4", "5", "6"].contains($0.designParams["formalityLevel"] ?? "") })
        #expect(anchor("anchor_sg_ql_f_01").designParams["formalityLevel"] == "6")
        #expect(anchor("anchor_sg_fc_f_01").designParams["formalityLevel"] == "5")
        #expect(anchor("anchor_sg_kr_f_01").designParams["formalityLevel"] == "4")
        #expect(anchor("anchor_sg_ql_f_01").designParams["styleId"] == "quiet_luxury")
        #expect(anchor("anchor_sg_fc_f_01").designParams["styleId"] == "french_chic")
        #expect(anchor("anchor_sg_kr_m_01").designParams["styleId"] == "korean_romantic")
        // 原稿 mix 里的 mori 归一为 japanese_mori。
        #expect(anchor("anchor_sg_jr_m_01").designParams["mixCompatible"] == "vintage,japanese_mori")
        #expect(anchor("anchor_sg_vt_m_01").designParams["mixCompatible"] == "japanese_retro,japanese_mori")
        #expect(anchor("anchor_sg_fc_f_02").designParams["mixCompatible"] == "quiet_luxury,elegant")
    }

    @Test func newWordsParse() {
        // 中裙认作裙装（不补会丢掉整件下装）。
        let zhongqun = AnchorParser.pieces(anchor("anchor_sg_km_f_01"))
        #expect(zhongqun.contains { $0.family == .skirt && $0.isMain && $0.raw.contains("中裙") })
        #expect(zhongqun.contains { $0.family == .shoes && $0.raw.contains("芭蕾鞋") })
        // 深靛蓝认作靛蓝。
        let dianlan = AnchorParser.pieces(anchor("anchor_sg_vt_m_01"))
        #expect(dianlan.contains { $0.colourName == "靛蓝" })
        // 锁骨链认作配饰；奶白认作新颜色。
        let suogulian = AnchorParser.pieces(anchor("anchor_sg_fc_f_02"))
        #expect(suogulian.contains { $0.family == .acc && $0.raw.contains("锁骨链") })
        let naibai = AnchorParser.pieces(anchor("anchor_sg_kr_f_01"))
        #expect(naibai.contains { $0.colourName == "奶白" })
        #expect(AnchorParser.parse("深灰色直筒毛呢中裙")?.family == .skirt)
        #expect(AnchorParser.parse("金色锁骨链")?.family == .acc)
    }
}

// MARK: - 12-13 社交聚会批第四轮 4 条（social_gathering，用户原稿 21:22；正式度 4-6）
struct AnchorBatchSocialGatheringRound4_20261213Tests {
    private let newIds = ["anchor_sg_um_m_01", "anchor_sg_jr_f_01", "anchor_sg_ql_m_02", "anchor_sg_fc_m_01"]
    private var added: [InspirationAnchor] { AnchorLibrary.bundled().filter { newIds.contains($0.id) } }
    private func anchor(_ id: String) -> InspirationAnchor { added.first { $0.id == id } ?? added[0] }

    @Test func appended4AtEndOld176Untouched() {
        let all = AnchorLibrary.bundled()
        #expect(all.count == 180)
        #expect(Array(all[176..<180]).map(\.id) == newIds)
        #expect(added.map(\.id) == newIds)
    }

    @Test func wholeOutfitsAndGenders() {
        #expect(added.count == 4)
        #expect(added.filter { $0.gender == "female" }.count == 1)
        #expect(added.filter { $0.gender == "male" }.count == 3)
        #expect(added.allSatisfy { !$0.isDetail })
        for a in added {
            let p = AnchorParser.pieces(a)
            #expect(p.contains { ($0.family == .top || $0.family == .dress) && $0.isMain }, "\(a.id) 缺主上衣/裙")
            #expect(p.contains { ($0.family == .pants || $0.family == .skirt) && $0.isMain }, "\(a.id) 缺主下装/裙")
            #expect(p.contains { $0.family == .shoes && $0.isMain }, "\(a.id) 缺主鞋")
        }
    }

    @Test func formalityAndStyleIds() {
        #expect(added.allSatisfy { ["4", "5", "6"].contains($0.designParams["formalityLevel"] ?? "") })
        #expect(anchor("anchor_sg_ql_m_02").designParams["formalityLevel"] == "6")
        #expect(anchor("anchor_sg_fc_m_01").designParams["formalityLevel"] == "5")
        #expect(anchor("anchor_sg_um_m_01").designParams["formalityLevel"] == "4")
        #expect(anchor("anchor_sg_ql_m_02").designParams["styleId"] == "quiet_luxury")
        #expect(anchor("anchor_sg_fc_m_01").designParams["styleId"] == "french_chic")
        #expect(anchor("anchor_sg_um_m_01").designParams["styleId"] == "unisex_minimal")
        #expect(anchor("anchor_sg_um_m_01").designParams["mixCompatible"] == "cleanfit,korean_minimal")
        // 原稿 mix 里的 mori 归一为 japanese_mori。
        #expect(anchor("anchor_sg_jr_f_01").designParams["mixCompatible"] == "vintage,japanese_mori")
    }

    @Test func newWordsParse() {
        // 棉服认作外套、直筒裙认作裙装、袖扣认作配饰（不补会丢件）。
        let mianfu = AnchorParser.pieces(anchor("anchor_sg_um_m_01"))
        #expect(mianfu.contains { $0.family == .outer && $0.raw.contains("棉服") })
        let zhitongqun = AnchorParser.pieces(anchor("anchor_sg_jr_f_01"))
        #expect(zhitongqun.contains { $0.family == .skirt && $0.isMain && $0.raw.contains("直筒裙") })
        let xiukou = AnchorParser.pieces(anchor("anchor_sg_ql_m_02"))
        #expect(xiukou.contains { $0.family == .acc && $0.raw.contains("袖扣") })
        #expect(AnchorParser.parse("藏蓝色廓形棉服")?.family == .outer)
        #expect(AnchorParser.parse("深卡其色灯芯绒直筒裙")?.family == .skirt)
        #expect(AnchorParser.parse("银色袖扣")?.family == .acc)
    }
}

@MainActor
struct WeatherForecastDecodingTests {
    private func forecast(_ weatherField: String) throws -> [City] {
        let payload = """
        {"daily":{"time":["2026-12-16","2026-12-17","2026-12-18","2026-12-19","2026-12-20"],
        "temperature_2m_min":[9,10,11,12,13],"temperature_2m_max":[16,17,18,19,20],
        "wind_speed_10m_max":[3,3,3,3,3]\(weatherField)}}
        """
        return try WeatherService.decodeForecastDays(
            Data(payload.utf8), lat: 0, lon: 0, name: "示例", district: ""
        )
    }

    @Test func knownAndUnrecognizedCodesRemainDistinct() throws {
        let result = try forecast(",\"weather_code\":[0,2,61,255,null]")
        #expect(result.map(\.sky) == ["晴", "多云", "小雨", "天气未知", "天气未知"])
        #expect(result.map(\.high) == [16, 17, 18, 19, 20])
        #expect(result.allSatisfy { !$0.isUnknown })
        #expect(WeatherService.symbol("天气未知") == "questionmark.circle")
    }

    @Test func snowAndThunderstormsStayAlignedAcrossMissingCodes() throws {
        let days = try forecast(#","weather_code":[71,null,75,95,99]"#)
        #expect(days.map(\.sky) == ["小雪", "天气未知", "大雪", "雷阵雨", "雷阵雨"])
        #expect(days.map(\.low) == [9, 10, 11, 12, 13])
        #expect(days.map(\.high) == [16, 17, 18, 19, 20])
        #expect(days.last?.forDate == "2026-12-20")
    }

    @Test func missingOrShortCodesDoNotDropTemperatureForecasts() throws {
        let missing = try forecast("")
        let shortened = try forecast(",\"weather_code\":[3]")
        #expect(missing.map(\.sky) == Array(repeating: "天气未知", count: 5))
        #expect(shortened.map(\.sky) == ["阴", "天气未知", "天气未知", "天气未知", "天气未知"])
        for days in [missing, shortened] {
            #expect(days.map(\.low) == [9, 10, 11, 12, 13])
            #expect(days.map(\.high) == [16, 17, 18, 19, 20])
        }
    }
}
