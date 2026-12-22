import Foundation

/// 8.0: the "出彩手法" library, shared by the stylist and the taste critic. What makes a look
/// not ordinary. Never shown as a list in the interface.
nonisolated enum FlairTechniques {
    nonisolated struct Technique: Sendable {
        let group: String
        let name: String
        let how: String
    }

    static let all: [Technique] = [
        // 颜色
        .init(group: "颜色", name: "上下呼应", how: "配饰或鞋重复上衣里的一个颜色，让全身连成一体"),
        .init(group: "颜色", name: "首尾呼应", how: "围巾/帽子与鞋同色，视线从头走到脚"),
        .init(group: "颜色", name: "包鞋同色", how: "包和鞋同色系，其余随意也显得讲究"),
        .init(group: "颜色", name: "跳色一处", how: "整身中性色，只在一处放亮色（袜口、包、内搭领口）"),
        .init(group: "颜色", name: "同色深浅", how: "同一色系从深到浅叠，比全身一个颜色更有层次"),
        .init(group: "颜色", name: "全身同色", how: "上下同色同温度，用质感区分，显高显利落"),
        .init(group: "颜色", name: "邻近色", how: "色环上相邻的两色（驼与棕、蓝与灰蓝），柔和又不平淡"),
        .init(group: "颜色", name: "冷暖过渡", how: "冷暖两色之间用黑白灰或米色隔开"),
        .init(group: "颜色", name: "中性色打底", how: "大面积黑白灰米驼，焦点交给一件单品"),
        .init(group: "颜色", name: "低饱和撞色", how: "两种灰调彩色（雾蓝配燕麦、橄榄配奶咖），撞得高级"),
        .init(group: "颜色", name: "内搭露色", how: "外套里露一截内搭颜色，像画框里的一笔"),
        .init(group: "颜色", name: "白色提亮", how: "深色一身里加一处白（白T领口、白鞋），整体透气"),
        .init(group: "颜色", name: "黑色收边", how: "浅色一身用黑鞋或黑腰带收住，轮廓更清楚"),
        .init(group: "颜色", name: "图案取色", how: "从格纹/印花里取一个颜色给其他单品"),
        .init(group: "颜色", name: "金属统一", how: "表、耳饰、包扣、腰带扣金属色一致"),
        // 质感
        .init(group: "质感", name: "挺括配柔软", how: "硬挺外套配柔软针织，或衬衫配柔垂半裙"),
        .init(group: "质感", name: "光面配肌理", how: "缎面/皮革配粗针织/灯芯绒，一亮一哑"),
        .init(group: "质感", name: "粗细对比", how: "粗棒针毛衣配细腻西裤"),
        .init(group: "质感", name: "皮革点睛", how: "一件皮质单品（鞋、包、腰带）让休闲一身变利落"),
        .init(group: "质感", name: "牛仔混搭", how: "牛仔配一件精致单品（衬衫、乐福、西装）"),
        .init(group: "质感", name: "同色异质", how: "同一颜色用不同面料叠，避免一整块"),
        .init(group: "质感", name: "针织叠针织", how: "细针织内搭外叠粗针开衫，温柔有层次"),
        // 比例
        .init(group: "比例", name: "上松下紧", how: "宽松上衣配修身下装，轮廓清楚"),
        .init(group: "比例", name: "上紧下松", how: "合身上衣配阔腿裤或长裙，重心在下"),
        .init(group: "比例", name: "高腰线", how: "下装高腰、上衣塞进去，腿部比例更长"),
        .init(group: "比例", name: "短配长", how: "短外套配长裙/长裤，或长外套配短下装"),
        .init(group: "比例", name: "长外套过膝", how: "长外套敞开穿，形成两条竖线拉长身形"),
        .init(group: "比例", name: "露出脚踝", how: "裤脚卷边或九分，鞋与裤之间留一点空间"),
        .init(group: "比例", name: "腰带定位", how: "宽松外套或连衣裙系腰带，标出腰线"),
        .init(group: "比例", name: "落肩与窄下", how: "落肩宽松上衣配窄脚裤，松弛又利落"),
        .init(group: "比例", name: "裤长对鞋", how: "阔腿裤盖住半个鞋面，直筒裤刚到鞋口"),
        // 穿法
        .init(group: "穿法", name: "前半塞", how: "只把上衣前片塞进去，显出腰线又不刻意"),
        .init(group: "穿法", name: "卷袖", how: "衬衫/外套袖口卷两折，露出手腕更松弛"),
        .init(group: "穿法", name: "推袖", how: "针织袖子推到小臂，多一点随意"),
        .init(group: "穿法", name: "外套搭肩", how: "外套或针织衫披在肩上，层次和氛围立刻有了"),
        .init(group: "穿法", name: "毛衣系肩", how: "薄毛衣袖子在胸前打个结，点一处颜色"),
        .init(group: "穿法", name: "衬衫当外套", how: "敞开的衬衫叠在T恤外，轻层次"),
        .init(group: "穿法", name: "领口叠穿", how: "毛衣领口露出衬衫领，规整又有细节"),
        .init(group: "穿法", name: "下摆露一截", how: "毛衣下露出一截衬衫下摆"),
        .init(group: "穿法", name: "开衫当上衣", how: "开衫扣好单穿，比T恤更精致"),
        .init(group: "穿法", name: "裙装叠裤", how: "长款衬衫/连衣裙叠阔腿裤"),
        .init(group: "穿法", name: "卷裤脚", how: "直筒牛仔卷一到两折，配乐福或短靴"),
        .init(group: "穿法", name: "敞开外套", how: "外套不扣，露出内搭的颜色与腰线"),
        .init(group: "穿法", name: "领子翻立", how: "风衣或衬衫领子立一点，轮廓更利落"),
        // 风格碰撞
        .init(group: "碰撞", name: "一正一松", how: "牛仔配乐福、西裤配运动鞋，正式度一高一低"),
        .init(group: "碰撞", name: "西装配T恤", how: "西装外套里换白T或针织，正式变日常"),
        .init(group: "碰撞", name: "运动混搭", how: "一件运动单品（卫衣、运动鞋）配精致单品"),
        .init(group: "碰撞", name: "硬朗配柔美", how: "机车/工装单品配柔软半裙或针织"),
        .init(group: "碰撞", name: "复古一件", how: "一件有年代感的单品配现代简洁的其余部分"),
        // 配饰
        .init(group: "配饰", name: "围巾点睛", how: "素色一身加一条有颜色或纹理的围巾"),
        .init(group: "配饰", name: "腰带细节", how: "细腰带或有质感的皮带扣，让上下更有分界"),
        .init(group: "配饰", name: "袜子露色", how: "乐福或短靴配有颜色的袜子，露一截"),
        .init(group: "配饰", name: "帽子收尾", how: "棒球帽或毛线帽把休闲一身收完整"),
        .init(group: "配饰", name: "一件重点首饰", how: "只戴一件分量感首饰，其他全减"),
        .init(group: "配饰", name: "表与手链", how: "腕部叠一块表和一条细链，袖口卷起时露出"),
        .init(group: "配饰", name: "包的分量", how: "简洁一身配有结构感的包，立刻有完成度"),
        .init(group: "配饰", name: "眼镜框色", how: "镜框颜色与鞋或包呼应"),
        .init(group: "配饰", name: "鞋定基调", how: "同一身换鞋就换场合：乐福更正式，帆布更轻松"),
        .init(group: "配饰", name: "发饰呼应", how: "发夹/发圈颜色呼应全身一个颜色"),
        .init(group: "配饰", name: "丝巾多用", how: "丝巾系包带、绑马尾或当领巾，一处亮点"),
    ]

    /// Compact list for prompts.
    static var promptLines: String {
        Dictionary(grouping: all, by: \.group)
            .sorted { $0.key < $1.key }
            .map { group, items in "【\(group)】" + items.map { "\($0.name)：\($0.how)" }.joined(separator: "；") }
            .joined(separator: "\n")
    }
}
