#!/usr/bin/env python3
"""12-13：把锚点分类名拆成风格标签（地域流派 + 风格），改 Anchors/DressChain/StyleProfileEngine。幂等。"""
import re
root = "Sofu/Engine/"
p = root + "Anchors.swift"; s = open(p).read()
if "static let regionTags" not in s:
    s = s.replace('''        "慵懒": ["慵懒", "松弛", "宽松", "休闲", "度假", "阳光", "健康", "户外", "cityboy", "日系"],''',
                  '''        "慵懒": ["慵懒", "松弛", "宽松", "休闲", "度假", "阳光", "健康", "户外", "cityboy"],''')
    s = s.replace('''    /// 明日模式想要风格 → 锚点风格大类（硬过滤）
    func inStyleGroup(_ group: String) -> Bool {
        guard Self.styleFamilies.contains(group) else { return true }
        return families.contains(group)
    }''', '''    /// 12-13 二改：风格标签。分类名按词表拆开，例如“日系休闲”→ 日系 + 休闲，“复古学院”→ 复古 + 学院。
    /// 地域流派（日系、意式…）和风格词分开排；“男士、周末、国际、游艇、高级、传承、秋冬、风”这类不是风格的字不成标签。
    /// 分类名一个词都不中（以后的新锚点）时整个分类名当一个标签。首页“风格”下拉用的就是这些标签。
    static let regionTags = ["日系", "韩系", "法式", "意式", "英伦", "德系", "南欧", "加州", "澳洲"]
    static let styleWords = ["极简", "通勤", "精英", "老钱", "静奢", "知识", "轻熟", "雅痞", "温柔", "甜美", "浪漫", "清新",
                             "慵懒", "松弛", "宽松", "休闲", "度假", "阳光", "健康", "户外", "复古", "学院", "文艺",
                             "工装", "街头", "高街", "暗黑"]
    static let tagVocabulary = regionTags + styleWords

    var styleTags: [String] {
        let cat = category
        let hits = Self.tagVocabulary.compactMap { w -> (String, String.Index)? in
            cat.range(of: w).map { (w, $0.lowerBound) }
        }.sorted { $0.1 < $1.1 }.map(\\.0)
        if !hits.isEmpty { return hits }
        let name = cat.trimmingCharacters(in: .whitespaces)
        return name.isEmpty ? [] : [name]
    }

    /// 首页“风格”选的是标签：按标签硬过滤；传进来的是旧大类名（只剩画像等内部用）才按大类。
    func inStyleGroup(_ group: String) -> Bool {
        if Self.tagVocabulary.contains(group) { return styleTags.contains(group) }
        if Self.styleFamilies.contains(group) { return families.contains(group) }
        return styleTags.contains(group)
    }

    /// 风格大类（画像偏好加分等内部用）。
    func inFamily(_ group: String) -> Bool {
        guard Self.styleFamilies.contains(group) else { return true }
        return families.contains(group)
    }''')
    open(p, "w").write(s)

p = root + "DressChain.swift"; s = open(p).read()
s = s.replace('''        return InspirationAnchor.styleFamilies.filter { g in p.contains { $0.families.contains(g) } }''',
'''        // 标签按出现次数排，地域流派在前。
        let tags = p.flatMap(\\.styleTags)
        var count: [String: Int] = [:]
        for t in tags { count[t, default: 0] += 1 }
        let isRegion = { (t: String) in InspirationAnchor.regionTags.contains(t) }
        var seen = Set<String>()
        let uniq = tags.filter { seen.insert($0).inserted }
        return uniq.enumerated().sorted { a, b in
            if isRegion(a.element) != isRegion(b.element) { return isRegion(a.element) }
            if count[a.element]! != count[b.element]! { return count[a.element]! > count[b.element]! }
            return a.offset < b.offset
        }.map(\\.element)''')
s = s.replace("(style.map { a.families.contains($0) } ?? true)", "(style.map { a.styleTags.contains($0) } ?? true)")
open(p, "w").write(s)

p = root + "StyleProfileEngine.swift"; s = open(p).read()
s = s.replace("w >= 0.2, a.inStyleGroup(g) else", "w >= 0.2, a.inFamily(g) else")
open(p, "w").write(s)
print("ok")
