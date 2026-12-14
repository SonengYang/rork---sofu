import Foundation

/// 风格知识库, kept in the back room only: the UI never names a family.
/// Sixteen ways people dress, each with what makes it itself, how editors and outfit bloggers polish it,
/// steps toward a look most people find good-looking that still stay inside it, and what breaks it.
/// The AI stylist only ever sees the one or two families closest to the user's own style, so the
/// knowledge sharpens how they already dress instead of turning everyone into one formula.
nonisolated struct StyleFamily: Sendable {
    let id: String
    /// Internal name for the prompt; never shown.
    let name: String
    /// Search words for the weekly inspiration (no user data).
    let search: String
    /// What makes this way of dressing itself.
    let cues: [String]
    /// How it is polished: the same look, done better.
    let polish: [String]
    /// Small steps toward a widely liked look that still stay inside it.
    let steps: [String]
    /// What breaks it.
    let breaks: [String]
}

nonisolated enum StyleFamilies {
    static let all: [StyleFamily] = [
        StyleFamily(
            id: "minimal", name: "干净利落的通勤", search: "极简 通勤 穿搭 质感",
            cues: ["黑白灰、藏青、燕麦这类中性色为主", "线条干净，少口袋少装饰", "衬衫、细针织、直筒或锥形西裤", "版型合身但不紧", "皮鞋、乐福或干净的白色板鞋", "配饰很少，一块表或一只小耳环"],
            polish: ["同色系深浅叠穿，靠明暗做层次而不是靠颜色", "面料要好：挺括的棉、哑光羊毛、有垂感的醋酸", "裤长到脚踝或盖住鞋面一半，裤线笔直", "衬衫领口、袖口露出外套 1 厘米", "包选结构感的皮包，颜色跟鞋走", "全身只留一个焦点：一块好表或一双好鞋"],
            steps: ["加一件质感好的中性色针织，换掉单薄的 T 恤", "全黑全灰里加一处暖色：驼色外套或棕色皮鞋", "把紧身裤换成直筒九分裤", "加一条细皮带让腰线出来"],
            breaks: ["大面积印花和 logo", "破洞、做旧、亮片", "一身超过三个颜色"]
        ),
        StyleFamily(
            id: "street", name: "街头", search: "街头 穿搭 oversize 卫衣 球鞋",
            cues: ["卫衣、连帽衫、宽 T、短夹克", "宽松或落肩的版型", "球鞋是重点，常是一身最贵的单品", "棒球帽、毛线帽、斜挎包", "图案、logo 或撞色", "工装裤、宽松牛仔裤、运动裤"],
            polish: ["宽松要有度：上宽下收或上收下宽，不要上下都垮", "裤脚堆在鞋面上，露出球鞋的鞋型", "图案只留一件，其他用纯色衬", "帽子、袜子、鞋里呼应一个颜色", "叠穿长短：长 T 露出卫衣下摆几厘米", "外套比内搭短一截，做出层次"],
            steps: ["宽 T 换成厚实的纯色重磅 T，立刻更有质感", "一件卫衣外面套大衣或廓形西装，街头和正式混搭", "球鞋换一双干净的德训鞋或复古跑鞋", "帽子换成纯色无字款"],
            breaks: ["全身都是大 logo", "太紧的裤子配大卫衣以外的紧身上衣", "正装皮鞋硬配运动裤"]
        ),
        StyleFamily(
            id: "utility", name: "工装与机能", search: "工装 机能 穿搭 口袋 外套",
            cues: ["多口袋的工装裤、工装外套、马甲", "军绿、卡其、黑、沙色等大地色", "耐磨面料：帆布、尼龙、斜纹布", "靴子或厚底运动鞋", "腰包、胸包、尼龙背包", "抽绳、扣带、魔术贴这类功能细节"],
            polish: ["功能细节只放一两处，不要全身都是口袋", "同色系不同材质：尼龙配帆布配针织", "裤脚收进靴口或卷一折", "外套选硬挺的，里面用软的针织或 T 恤平衡", "颜色控制在大地色两三种里", "金属扣、拉链统一一种颜色"],
            steps: ["工装裤配一件干净的牛津纺衬衫，粗中带细", "工装外套里换一件细针织高领", "厚底靴换成麂皮短靴", "加一件质感好的纯色羊毛帽或围巾"],
            breaks: ["全身都是战术挂件", "亮色大面积出现", "细高跟或漆皮鞋"]
        ),
        StyleFamily(
            id: "prep", name: "学院", search: "学院风 穿搭 针织背心 乐福",
            cues: ["牛津纺衬衫、V 领毛衣、针织背心、开衫", "藏青、酒红、墨绿、驼色、格纹", "卡其裤、百褶裙、直筒牛仔", "乐福鞋、德比鞋、帆布鞋", "条纹、格纹、绞花针织", "领口叠穿：衬衫领翻在毛衣外"],
            polish: ["衬衫领、毛衣、外套三层由浅到深", "格纹只用一件，其他从格纹里取色", "袜子跟裤子或鞋同色，让腿更长", "裤子九分露脚踝配乐福鞋", "开衫扣上中间两颗，腰线更好看", "皮带和鞋同为棕色或同为黑色"],
            steps: ["规整的学院感里加一件宽松一点的外套，没那么学生气", "百褶裙或卡其裤配一双简洁的平底皮鞋", "毛衣换成更细的美利奴羊毛", "领带或领结换成丝巾或细项链"],
            breaks: ["太多格纹叠格纹", "运动风的荧光色", "做旧破洞"]
        ),
        StyleFamily(
            id: "vintage", name: "复古", search: "复古 穿搭 古着 灯芯绒",
            cues: ["灯芯绒、粗花呢、麂皮、做旧牛仔", "砖红、芥末黄、焦糖、墨绿这些老派颜色", "高腰裤、喇叭裤、长裙", "印花衬衫、圆点、小碎花", "皮带扣、老式手表、玳瑁眼镜", "乐福鞋、玛丽珍、复古跑鞋"],
            polish: ["一身只取一个年代的感觉，不混搭三个年代", "复古单品配一件现代的简洁单品，不像穿戏服", "颜色同一个暖调，彼此接近", "高腰裤把上衣塞进去，腰线出来", "老式配饰一件就够", "面料选有肌理的，平滑化纤会显廉价"],
            steps: ["复古印花衬衫配一条现代的直筒黑裤", "喇叭裤配一件干净的白 T 和短外套", "加一件剪裁好的皮夹克或麂皮外套", "复古色里加一处白色提亮"],
            breaks: ["全身都是旧货感、像穿戏服", "颜色冷暖乱混", "荧光和亮面运动材质"]
        ),
        StyleFamily(
            id: "relaxed", name: "日系松弛", search: "日系 城市男孩 松弛感 穿搭 叠穿",
            cues: ["宽松但有型的版型", "叠穿：衬衫外套、马甲、开衫", "米白、卡其、灰蓝、橄榄这类柔和的颜色", "棉麻、灯芯绒、粗纺毛呢", "宽裤、阔腿牛仔、短一截的裤长", "帆布鞋、德训、勃肯、皮靴"],
            polish: ["宽而不垮：肩线合适，宽在衣身和裤腿", "三层叠穿颜色由浅到深或由内到外", "裤长刚到脚踝，露出袜子或鞋型", "袜子是可以玩的地方：灰、白或一抹颜色", "帽子、托特包、围巾选天然材质", "颜色控制在柔和的中低饱和"],
            steps: ["宽裤配一件短一点的外套，比例更利落", "柔和色里加一件深色单品压住", "帆布鞋换成麂皮或皮质的休闲鞋", "加一件短款背心叠穿做层次"],
            breaks: ["紧身", "高饱和亮色大面积", "很硬挺的正装"]
        ),
        StyleFamily(
            id: "korean", name: "韩系干净", search: "韩系 穿搭 干净 温柔",
            cues: ["干净的纯色和低饱和浅色", "合身偏宽的版型，肩线清楚", "衬衫、针织、西装外套、长大衣", "直筒西裤、宽松牛仔", "小白鞋、乐福、德比", "配饰精简：细项链、小耳钉、手表"],
            polish: ["浅色系上下深浅分开，避免一身灰蒙", "大衣过膝，里面短上衣，比例拉长", "衬衫半塞进裤腰，自然不刻意", "针织领口露出衬衫领或 T 恤领", "包和鞋同一颜色", "发型和衣服同样干净利落"],
            steps: ["浅色一身加一件黑色或深棕外套压住", "直筒裤换成垂感好的宽西裤", "加一条细腰带", "小白鞋换成乐福或德比"],
            breaks: ["大面积 logo 和图案", "破洞做旧太多", "颜色太跳"]
        ),
        StyleFamily(
            id: "french", name: "随性精致", search: "法式 随性 穿搭 条纹 风衣",
            cues: ["条纹衫、白衬衫、风衣、针织开衫", "藏青、白、米色、黑，偶尔一抹红", "直筒牛仔、高腰裤、中长裙", "芭蕾鞋、乐福、短靴", "红唇、丝巾、编织篮", "看起来不费力：袖子随手挽、扣子开一两颗"],
            polish: ["一身只做一个亮点：红唇、红包或丝巾", "衬衫松松塞一角，不全塞", "牛仔裤九分露脚踝", "外套披着或敞开", "首饰选金色细款", "鞋子低跟或平底，好走"],
            steps: ["条纹衫外加一件挺括的西装外套", "牛仔裤换成高腰直筒西裤", "加一条丝巾系在包上或颈间", "平底鞋换成低跟猫跟"],
            breaks: ["太刻意的全套搭配", "厚重的运动鞋配裙子以外的正式单品", "亮片和夸张 logo"]
        ),
        StyleFamily(
            id: "british", name: "英伦", search: "英伦 穿搭 粗花呢 切尔西靴",
            cues: ["粗花呢、格纹、羊毛大衣、巴伯尔式蜡布夹克", "深绿、酒红、棕、海军蓝", "切尔西靴、布洛克、德比", "高领毛衣、针织背心、衬衫", "灯芯绒裤、法兰绒西裤", "围巾、皮手套、帽子"],
            polish: ["格纹外套里配纯色，格纹只一件", "皮鞋、皮带、包都用棕色或都用黑色", "高领毛衣配西装外套，替代衬衫领带", "粗糙面料配光滑面料", "大衣长度过膝", "颜色深而沉，一处亮色就够"],
            steps: ["厚重的英伦感里换一双干净的白色板鞋，年轻一点", "格纹西装配一件白 T", "切尔西靴配直筒牛仔", "粗花呢外套里配一件细针织"],
            breaks: ["荧光色和运动材质", "太多格纹叠在一起", "破洞牛仔配正式外套"]
        ),
        StyleFamily(
            id: "americana", name: "美式休闲", search: "美式休闲 穿搭 牛仔 卡其 夹克",
            cues: ["牛仔、卡其、斜纹布、法兰绒格子衬衫", "白 T、灰卫衣、牛仔夹克、皮夹克", "直筒牛仔裤、卡其裤", "工装靴、帆布鞋、复古跑鞋", "藏青、靛蓝、橄榄、红棕", "棒球帽、皮带、腕表"],
            polish: ["牛仔上下不同深浅，避免一身同色牛仔", "T 恤选厚实不透的", "裤脚卷一到两折露出靴子", "格子衬衫敞开当外套", "皮带和靴子同色", "颜色控制在大地色加靛蓝"],
            steps: ["白 T 牛仔外加一件剪裁好的皮夹克", "帆布鞋换成麂皮短靴", "格子衬衫换成纯色牛津纺", "加一件质感好的海军蓝针织"],
            breaks: ["太紧的裤子", "亮面化纤", "一身同色牛仔没有过渡"]
        ),
        StyleFamily(
            id: "neochinese", name: "新中式", search: "新中式 穿搭 盘扣 立领",
            cues: ["立领、盘扣、斜襟", "真丝、香云纱、棉麻、提花", "墨黑、月白、黛青、赭石、朱红", "阔腿裤、马面裙、直筒长衫", "布鞋、乐福、简洁皮鞋", "玉、木、银饰、发簪"],
            polish: ["中式元素只用一件，其他用现代单品", "颜色取自传统色，一深一浅", "面料要有光泽或肌理，不要平滑化纤", "配饰小而精", "版型宽松平直，少收腰", "鞋子简洁，不要运动感太强"],
            steps: ["盘扣上衣配一条现代的直筒西裤", "中式外套里配一件白 T", "马面裙配一件简洁针织", "加一件纯色长大衣罩在外面"],
            breaks: ["全身中式像戏服", "荧光色和运动 logo", "大面积亮片"]
        ),
        StyleFamily(
            id: "soft", name: "柔和甜美", search: "温柔 穿搭 针织 半身裙 奶油色",
            cues: ["奶油、粉、浅蓝、鹅黄这类柔和色", "针织开衫、泡泡袖、蕾丝、蝴蝶结", "半身裙、连衣裙、阔腿裤", "玛丽珍、芭蕾鞋、乐福", "珍珠、发夹、小包", "柔软面料：马海毛、雪纺、针织"],
            polish: ["甜的元素只留一到两处，其他用简洁单品", "浅色里加一处深色收住，比如深色鞋或包", "裙长到小腿中段更有质感", "针织开衫扣起来当上衣穿", "颜色同一冷暖", "配饰小巧，不堆"],
            steps: ["甜美上衣配一条挺括的西装裤", "连衣裙外加一件短款西装或皮夹克", "玛丽珍换成简洁的乐福", "粉色里加一件灰色或燕麦色单品"],
            breaks: ["全身都是蝴蝶结和蕾丝", "太多颜色", "很硬的工装元素过量"]
        ),
        StyleFamily(
            id: "sporty", name: "运动", search: "运动风 日常 穿搭 运动裤 跑鞋",
            cues: ["运动裤、卫裤、运动外套、Polo", "跑鞋、训练鞋", "功能面料、针织罗纹", "黑白灰加一处品牌色", "棒球帽、腰包、运动表", "合身或微宽的版型"],
            polish: ["运动单品配一件非运动单品，日常不像去健身", "上下颜色统一或同色系", "运动裤选直筒或束脚干净款", "鞋子干净，颜色和衣服呼应", "外套拉链拉到一半", "袜子白色或同色"],
            steps: ["运动裤配一件针织开衫或牛津纺衬衫", "运动外套换成短款夹克", "跑鞋换成复古跑鞋或德训", "加一件长大衣罩运动套装"],
            breaks: ["一身都是功能面料亮面", "正装皮鞋配运动裤", "太多 logo"]
        ),
        StyleFamily(
            id: "outdoor", name: "户外", search: "户外风 城市 穿搭 冲锋衣 抓绒",
            cues: ["冲锋衣、抓绒、羽绒马甲", "徒步鞋、越野跑鞋", "大地色加一处亮色", "尼龙、抓绒、防水面料", "登山包、渔夫帽", "多层叠穿"],
            polish: ["户外外套配城市的裤子：直筒牛仔或卡其裤", "亮色只放在外套或鞋一处", "抓绒、尼龙、羊毛三种质感叠", "裤子不要太紧", "鞋子跟外套颜色呼应", "包选简洁款"],
            steps: ["冲锋衣里配一件衬衫，进城也合适", "徒步鞋换成麂皮休闲鞋", "加一件羊毛围巾", "抓绒外套换成羊毛开衫"],
            breaks: ["全套登山装备进城", "颜色太多太跳", "正式西装硬配冲锋衣"]
        ),
        StyleFamily(
            id: "avant", name: "设计感", search: "设计师 穿搭 不对称 廓形 黑色",
            cues: ["不对称、解构、特别的廓形", "大量黑色或单一颜色", "特殊面料：皱褶、涂层、褶裥", "厚底鞋、方头鞋、设计感皮鞋", "夸张或雕塑感的配饰", "层层叠叠的长度"],
            polish: ["设计感单品一件就够，其他用简洁款衬托", "颜色控制在一到两种", "比例要清楚：一处夸张，其他收", "面料对比代替颜色对比", "鞋要压得住整身的重量", "配饰只选一件"],
            steps: ["设计感上衣配一条干净的直筒黑裤", "全黑里加一处白或米色", "加一件经典大衣把造型收住", "厚底鞋换成简洁的方头皮鞋"],
            breaks: ["几件设计单品互相抢", "颜色太多", "普通的卡通印花"]
        ),
        StyleFamily(
            id: "quiet", name: "低调质感", search: "低调 质感 穿搭 羊绒 驼色 大衣",
            cues: ["驼色、燕麦、奶白、深灰、藏青", "羊绒、羊毛、真丝、细棉", "剪裁好的大衣、西装、细针织", "没有 logo", "乐福、简洁皮鞋、干净板鞋", "手表和皮带是主要配饰"],
            polish: ["同色系从浅到深叠，像一整块颜色", "面料好比款式重要", "版型合身，肩线、袖长、裤长都对", "一身最多一个金属色", "包小而简洁", "保持干净平整，没有起球褶皱"],
            steps: ["质感一身里换一双干净的白色板鞋，更轻松", "加一件颜色稍亮的针织搭在肩上", "西裤换成直筒深色牛仔", "大衣里配一件高领"],
            breaks: ["大 logo 和夸张配饰", "做旧破洞", "亮面化纤"]
        ),
    ]

    static let byId: [String: StyleFamily] = Dictionary(uniqueKeysWithValues: all.map { ($0.id, $0) })
    static var ids: [String] { all.map(\.id) }

    /// One line per family for the analyser to choose from.
    static var catalogue: String {
        all.map { "\($0.id)：\($0.name)（\($0.cues.prefix(3).joined(separator: "；"))）" }.joined(separator: "\n")
    }

    /// The families closest to the user's own style, strongest first.
    static func closest(_ dna: StyleDNA?, limit: Int = 2) -> [StyleFamily] {
        guard let dna else { return [] }
        return dna.families
            .filter { $0.weight >= 0.2 }
            .sorted { $0.weight > $1.weight }
            .prefix(limit)
            .compactMap { byId[$0.id] }
    }

    /// The knowledge the AI stylist gets: only the families this person already lives in.
    static func promptLines(_ families: [StyleFamily], allowStep: Bool) -> String {
        guard !families.isEmpty else { return "无" }
        return families.map { f in
            var lines = ["【\(f.name)】",
                         "标志：\(f.cues.joined(separator: "；"))",
                         "打磨手法：\(f.polish.joined(separator: "；"))",
                         "会破坏它的：\(f.breaks.joined(separator: "；"))"]
            if allowStep { lines.append("大众都会觉得好看的一小步：\(f.steps.joined(separator: "；"))") }
            return lines.joined(separator: "\n")
        }.joined(separator: "\n\n")
    }
}
