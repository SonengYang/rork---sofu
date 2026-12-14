import Foundation

/// 7.8: where the try-on photo is taken, read from what the user wrote for that day
/// (“明天面试” → an office, “约会” → a cafe). Local keyword table, no extra AI call.
nonisolated enum SceneBook {
    struct Scene: Sendable {
        let id: String
        let keywords: [String]
        let setting: String
    }

    /// Checked in order: the more specific plans come first.
    static let scenes: [Scene] = [
        Scene(id: "interview", keywords: ["面试", "复试", "入职", "报到"],
              setting: "the reception area of a modern company office, glass walls and a light wooden front desk"),
        Scene(id: "office", keywords: ["见客户", "客户", "开会", "会议", "汇报", "述职", "路演", "谈判", "签约", "上班", "公司", "办公室", "出差", "商务", "提案", "演讲"],
              setting: "a bright modern office floor with desks and large windows"),
        Scene(id: "parents", keywords: ["见家长", "见父母", "回家", "家宴", "年夜饭", "拜年", "亲戚", "走亲戚"],
              setting: "a warm, tidy family living room with a sofa and a dining table"),
        Scene(id: "wedding", keywords: ["婚礼", "喜宴", "伴郎", "伴娘", "订婚"],
              setting: "a wedding venue garden with white chairs and greenery"),
        Scene(id: "date", keywords: ["约会", "咖啡", "下午茶", "看电影", "电影", "相亲", "纪念日", "表白"],
              setting: "a cosy cafe with wooden tables and plants by the window"),
        Scene(id: "dinner", keywords: ["晚餐", "吃饭", "聚餐", "饭局", "餐厅", "西餐", "火锅", "请客"],
              setting: "a stylish restaurant interior with soft daylight from the windows"),
        Scene(id: "party", keywords: ["聚会", "派对", "生日", "酒吧", "蹦迪", "live", "演唱会", "音乐节", "跨年"],
              setting: "a lively but tidy lounge bar entrance with plants and warm wood"),
        Scene(id: "beach", keywords: ["海边", "沙滩", "海岛", "三亚", "看海", "度假"],
              setting: "a seaside promenade with sand and calm sea in the background"),
        Scene(id: "hike", keywords: ["爬山", "徒步", "登山", "露营", "郊游", "野餐", "公园"],
              setting: "a green park trail with trees and grass"),
        Scene(id: "sport", keywords: ["健身", "运动", "跑步", "瑜伽", "打球", "羽毛球", "网球", "篮球", "骑行", "滑雪"],
              setting: "the entrance of a clean modern gym with light concrete and plants"),
        Scene(id: "travel", keywords: ["机场", "飞机", "高铁", "火车", "旅行", "旅游", "出游", "出发", "回国"],
              setting: "a bright airport terminal hall with large windows"),
        Scene(id: "museum", keywords: ["展览", "看展", "逛展", "美术馆", "博物馆", "画廊"],
              setting: "a minimal white art gallery hall"),
        Scene(id: "shopping", keywords: ["逛街", "购物", "商场", "买衣服"],
              setting: "a bright shopping street with clean storefronts"),
        Scene(id: "campus", keywords: ["上课", "学校", "考试", "图书馆", "开学", "答辩", "论文", "自习"],
              setting: "a university campus walkway with trees and brick buildings")
    ]

    static func match(_ text: String?) -> Scene? {
        let t = (text ?? "").lowercased()
        guard !t.isEmpty else { return nil }
        return scenes.first { s in s.keywords.contains { t.contains($0) } }
    }

    /// Short stable marker for the image cache, so a new plan for the day gets a new picture.
    static func marker(_ text: String?) -> String? {
        let t = (text ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty else { return nil }
        if let s = match(t) { return s.id }
        // Unmatched text: a stable (non-randomised) hash of the words.
        var h: UInt32 = 2_166_136_261
        for b in t.utf8 { h = (h ^ UInt32(b)) &* 16_777_619 }
        return "t" + String(h, radix: 36)
    }

    /// The setting line for the image prompt. Falls back to the occasion's own scene.
    static func setting(text: String?, place: String?, fallback: String) -> String {
        let t = (text ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let base: String
        if let s = match(t) {
            base = s.setting
        } else if !t.isEmpty {
            let safe = t.replacingOccurrences(of: "\"", with: "'").prefix(60)
            base = "a realistic, everyday location that fits this person's plan for the day (\"\(safe)\"); if unclear, \(fallback)"
        } else {
            return fallback
        }
        var line = base
        if let p = place?.trimmingCharacters(in: .whitespacesAndNewlines), !p.isEmpty {
            line += ", in \(p)"
        }
        return line + ". Keep the background softly out of focus and uncluttered so the outfit stays the focus"
    }
}
