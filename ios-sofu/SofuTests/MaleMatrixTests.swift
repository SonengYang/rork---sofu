//
//  MaleMatrixTests.swift
//  SofuTests
//
//  12-13：男士“去哪 × 风格”覆盖与雷同统计。只用来看报告：去掉 disabled 再用 --only 跑。
//

import Foundation
import Testing
@testable import Sofu

@MainActor
struct MaleMatrixTests {
    let anchors = AnchorLibrary.bundled()

    func city() -> City {
        var c = City(name: "上海", district: "徐汇", low: 9, high: 16, sky: "多云", wind: 2)
        c.feelsLow = 7; c.feelsHigh = 15
        return c
    }

    func input(_ occ: Occasion, style: String?, items: [Item]) -> FiveInput {
        let ctx = SixContext(occasion: occ, intent: nil, height: 176, bust: 96, waist: 80, hips: 96, coldest: 7)
        var i = FiveInput(items: items, occasion: occ, intent: nil, city: city(), ctx: ctx,
                          anchors: anchors, dateKey: "2026-12-14", isMale: true, styleGroup: style)
        i.acc = AccContext(occasion: occ, intent: nil, styleGroup: style, male: true, skin: "warm", seed: "2026-12-14")
        return i
    }

    @Test(.disabled("只用来看报告")) func report() {
        var r = ""
        let pool = DressChain.pool(anchors, isMale: true)
        let styles = DressChain.styles(anchors: anchors, isMale: true, occasion: nil)
        let places = DressChain.places
        r += "男士整套锚点 \(pool.count) 条；风格下拉 \(styles.count) 个：\(styles.joined(separator: "、"))\n"
        r += "去哪 \(places.count) 个：\(places.joined(separator: "、"))\n\n== 锚点矩阵（场合 × 风格 → 条数）==\n"
        let occs = Array(Set(places.map { SofuStore.occasion(forPurpose: $0) })).sorted { $0.rawValue < $1.rawValue }
        var zero = 0, total = 0
        for o in occs {
            var line = "\(o.rawValue)："
            for s in styles {
                let n = DressChain.anchors(anchors, isMale: true, occasion: o, style: s).count
                total += 1; if n == 0 { zero += 1 }
                if n > 0 { line += "\(s)\(n) " }
            }
            let all = DressChain.anchors(anchors, isMale: true, occasion: o, style: nil).count
            r += line + " ｜该场合共 \(all) 条\n"
        }
        r += "格子 \(total) 个，0 条锚点的 \(zero) 个\n"
        // 风格 × 场合的锚点数分布
        r += "\n== 每个风格的锚点数（不限场合）==\n"
        for s in styles { r += "\(s)=\(DressChain.anchors(anchors, isMale: true, occasion: nil, style: s).count) " }
        r += "\n"

        // 真实按钮
        let items = Mock.wardrobe(120)
        let men = items.filter { $0.inRecPool }
        r += "\n衣橱 \(items.count) 件（可推荐 \(men.count)）\n"
        var itemUse: [String: Int] = [:]
        var anchorUse: [String: Int] = [:]
        var looks: [(String, Set<String>)] = []
        var routes: [String: Int] = [:]
        for o in occs {
            for s in [nil] + styles {
                let inp = input(o, style: s, items: items)
                let out = RealFlowTests.press(inp)
                let tag = "\(o.rawValue)+\(s ?? "随便")"
                let note = out.run.looks.first?.pack?.relaxNote != nil ? "兜底" : (out.free ? "自由拼接" : "锚点")
                routes[note, default: 0] += 1
                r += "\(tag)[\(note)]："
                for l in out.run.looks {
                    let main = l.items.filter { $0.slot != .acc }
                    for i in main { itemUse[i.name, default: 0] += 1 }
                    anchorUse[l.anchor?.style ?? "无锚点", default: 0] += 1
                    looks.append((tag, Set(main.map(\.id))))
                    r += " {\(l.anchor?.style ?? "无")} " + main.map(\.name).joined(separator: "+")
                }
                r += "\n"
            }
        }
        r += "\n路线：\(routes)\n"
        let uniq = Set(looks.map { $0.1 })
        r += "总套数 \(looks.count)，不同整套 \(uniq.count)\n"
        r += "锚点使用 Top：" + anchorUse.sorted { $0.value > $1.value }.prefix(12).map { "\($0.key)×\($0.value)" }.joined(separator: " ") + "\n"
        r += "单品使用 Top：" + itemUse.sorted { $0.value > $1.value }.prefix(15).map { "\($0.key)×\($0.value)" }.joined(separator: " ") + "\n"
        r += "用到的不同单品 \(itemUse.count) 件\n"
        // 两两相似（主件重合 ≥ 60%）
        var sim = 0, pairs = 0
        for i in 0..<looks.count { for j in (i+1)..<looks.count where looks[i].0 != looks[j].0 {
            pairs += 1
            let a = looks[i].1, b = looks[j].1
            if Double(a.intersection(b).count) / Double(max(1, min(a.count, b.count))) >= 0.6 { sim += 1 }
        } }
        r += "跨组合两两比较 \(pairs) 对，主件重合≥60% 的 \(sim) 对\n"
        Issue.record(Comment(rawValue: r))
    }
}
