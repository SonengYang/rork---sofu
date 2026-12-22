import Foundation

/// 10.0 今日小贴士：每天一条、一天内不变。检查点优先匹配今日单品，资讯优先当季趋势。
nonisolated struct DailyTip: Sendable, Hashable {
    var kind: String      // 检查点 / 时尚资讯
    var title: String
    var body: String

    // 穿搭检查点已迁到 Resources/style_tips.json（StyleTipLibrary），这里只留资讯。

    static let fashionNews: [(title: String, body: String)] = [
        ("今日流行色：巧克力棕", "深棕今年又回来了，配米白和燕麦最稳，配牛仔蓝也意外好看。"),
        ("今日流行色：奶油黄", "奶油黄单穿显气色，配白色下装最干净，怕黄皮踩雷就放在小面积。"),
        ("今日流行色：酒红", "酒红配黑和灰最有秋冬感，配驼色是贵气路线。"),
        ("同色系穿法又火了", "一身同色系深浅叠穿，简单不出错，是最省心的时髦。"),
        ("袜子外露成细节", "中筒袜配乐福、长裙配白袜，都是今年画面里的小亮点。"),
        ("大包回潮", "能装下电脑的大托特包又火了，通勤造型更完整。"),
        ("金属小饰品点睛", "全身素净时，一枚细金链或一对金属耳环就是重点。"),
        ("西装裤配运动鞋", "西装裤配干净的白运动鞋，通勤和周末的界线糊掉了。"),
        ("条纹衬衫高频出现", "条纹衬衫配西裤和卡其裤，是今年街拍里出现率最高的单品之一。"),
        ("针织短裙套装", "同色针织上衣+短裙套装，省事又显比例。"),
    ]

    static func pick(dateKey: String, outfit: [Item], trends: [String], male: Bool? = nil, occasion: Occasion? = nil,
                     body: StyleTipLibrary.Body? = nil) -> DailyTip {
        // 检查点优先匹配今日单品
        let matched = StyleTipLibrary.matching(outfit, male: male, occasion: occasion, body: body)
        let pool = matched.isEmpty ? StyleTipLibrary.all.filter { StyleTipLibrary.visible($0, male: male) && StyleTipLibrary.occasionOK($0, occasion: occasion) && StyleTipLibrary.bodyOK($0, body: body) } : matched
        // 每天一条：日期哈希选下标；资讯占每 3 天 1 次左右
        let dayNum = dateKey.split(separator: "-").compactMap { Int($0) }
        let seed = dayNum.count == 3 ? dayNum[0] * 372 + dayNum[1] * 31 + dayNum[2] : 0
        if seed % 3 == 2 || pool.isEmpty {
            if let t = trends.first(where: { !$0.isEmpty }) {
                return DailyTip(kind: "时尚资讯", title: "当季趋势", body: t)
            }
            let n = fashionNews[seed % fashionNews.count]
            return DailyTip(kind: "时尚资讯", title: n.title, body: n.body)
        }
        let cp = pool[seed % pool.count]
        return DailyTip(kind: "穿搭检查点", title: cp.actionLabel, body: cp.text(seed: String(seed)))
    }
}
