import Foundation
#if SWIFT_PACKAGE
@testable import StylingCore
#else
@testable import Sofu
#endif

// Shared synthetic inventory. No Store or image access.
enum BusinessWardrobe {
    static let fixtures: [(String, Int, Occasion, String?, Bool?)] = [
        ("小衣橱", 2, .casual, nil, nil),
        ("普通衣橱", 8, .commute, "骑行", true),
        ("较大衣橱", 40, .casual, nil, nil)
    ]

    static func items(_ count: Int) -> [Item] {
        let shirt = Item(id: "shirt", name: "宽松白衬衫", slot: .top, color: "#FFFFFF", colorName: "白", tone: .neutral, isAccent: false, style: ["日系"], tags: [], formality: 2, minTemp: 10, maxTemp: 28, owned: true, img: "shirt")
        let trousers = Item(id: "trousers", name: "深色直筒裤", slot: .bottom, color: "#333333", colorName: "深灰", tone: .neutral, isAccent: false, style: ["极简"], tags: [], formality: 2, minTemp: 5, maxTemp: 30, owned: true, img: "trousers")
        let shoes = Item(id: "shoes", name: "日常鞋", slot: .shoes, color: "#222222", colorName: "黑", tone: .neutral, isAccent: false, style: [], tags: [], formality: 2, minTemp: 0, maxTemp: 35, owned: true, img: "shoes")
        let topTemplate = shirt, bottomTemplate = trousers, shoe = shoes
        var items = [topTemplate, shoe]
        let names = ["炭灰直筒长裤", "米白九分裤", "深蓝及踝长裤", "灰褐阔腿裤"]
        let colors = ["#333333", "#EEE9D9", "#253451", "#735E50"]
        let hues = ["深灰", "米白", "深蓝", "灰褐"]
        for i in 0..<count {
            let j = i % colors.count
            var bottom = bottomTemplate
            bottom.id = "bottom-\(i)"
            bottom.name = names[j] + (i >= names.count ? "（样品 \(i + 1)）" : "")
            bottom.color = colors[j]
            bottom.colorName = hues[j]
            bottom.waistRise = i % 3 == 0 ? "high" : nil
            bottom.legLength = i % 4 == 3 ? "floor" : "full"
            items.append(bottom)
            if i > 0 {
                var top = topTemplate
                top.id = "top-\(i)"
                top.name = ["白色棉衬衫", "浅灰针织上衣", "墨蓝圆领衫", "暖棕长袖衫"][j]
                    + (i >= names.count ? "（样品 \(i + 1)）" : "")
                top.color = colors[(j + 1) % colors.count]
                top.colorName = hues[(j + 1) % hues.count]
                items.append(top)
            }
        }
        return items
    }

    // Only this fixture has numbered clones. Compare recorded top and bottom
    // names/colors, never a shared shoe. An incomplete foundation is unknown.
    static func foundation(_ ids: [String], in items: [Item]) -> [String]? {
        let clothes = items.filter { ids.contains($0.id) && ($0.slot == .top || $0.slot == .bottom) }
        guard clothes.contains(where: { $0.slot == .top }), clothes.contains(where: { $0.slot == .bottom }) else { return nil }
        return clothes.map {
            $0.slot.rawValue + ":" + ($0.name.components(separatedBy: "（样品 ").first ?? "") + ":" + $0.color
        }.sorted()
    }
}

extension BusinessWardrobe {
    static func repeats(_ ids: [String], against references: [[String]], in items: [Item]) -> [String: [[String]]] {
        let key = foundation(ids, in: items)
        var exact = [[String]](), similar = [[String]]()
        for other in references {
            if other.sorted() == ids.sorted() {
                exact.append(other.sorted())
            } else if let key, key == foundation(other, in: items) {
                similar.append(other.sorted())
            }
        }
        return ["exact": exact, "sameTopAndBottomTemplates": similar]
    }
}
