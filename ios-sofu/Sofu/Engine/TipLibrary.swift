import Foundation

/// "今天读一点": short styling notes written in our own words.
/// Hand-written notes plus structured ones (colour pairs, fabric pairs, proportion moves), well over 365, never repeated.
struct Tip: Identifiable, Hashable {
    let id: String
    let category: String      // 叠穿 跳色 大面积配色 比例 面料 场合 季节
    let title: String
    let summary: String
    let lines: [String]       // one line per section in the detail page
    let colors: [String]      // two hexes for the card dots
    var keywords: [String] = []
}

enum TipLibrary {
    struct Tone { let name: String; let hex: String; let neutral: Bool }

    static let tones: [Tone] = [
        Tone(name: "燕麦", hex: "#D6C8B0", neutral: true), Tone(name: "墨绿", hex: "#2F4A3F", neutral: false),
        Tone(name: "炭灰", hex: "#3F3F41", neutral: true), Tone(name: "酒红", hex: "#6B2230", neutral: false),
        Tone(name: "藏青", hex: "#26304A", neutral: true), Tone(name: "芥末黄", hex: "#C9A23A", neutral: false),
        Tone(name: "米白", hex: "#EFE8DA", neutral: true), Tone(name: "橄榄", hex: "#6E6B3A", neutral: false),
        Tone(name: "驼色", hex: "#B8946A", neutral: true), Tone(name: "雾蓝", hex: "#8FA3B8", neutral: false),
        Tone(name: "黑色", hex: "#1E1D1C", neutral: true), Tone(name: "砖红", hex: "#A24A35", neutral: false),
        Tone(name: "白色", hex: "#F4F2EC", neutral: true), Tone(name: "松石绿", hex: "#4E9A92", neutral: false),
        Tone(name: "深棕", hex: "#4A2F22", neutral: true), Tone(name: "奶油黄", hex: "#EBD9A6", neutral: false),
        Tone(name: "浅灰", hex: "#B9B7B2", neutral: true), Tone(name: "鼠尾草绿", hex: "#9BAE98", neutral: false),
        Tone(name: "卡其", hex: "#BFA27A", neutral: true), Tone(name: "雾粉", hex: "#D8B4AE", neutral: false),
        Tone(name: "牛仔蓝", hex: "#5A7090", neutral: true), Tone(name: "焦糖", hex: "#9A5B2E", neutral: false),
        Tone(name: "奶咖", hex: "#C2A88C", neutral: true), Tone(name: "宝蓝", hex: "#2D4C9A", neutral: false),
        Tone(name: "灰褐", hex: "#8A7D70", neutral: true), Tone(name: "薰衣草紫", hex: "#A99BC4", neutral: false),
    ]

    static let fabrics: [(String, String)] = [
        ("粗针织", "有体积、有温度"), ("细针织", "贴身、安静"), ("羊绒", "柔软、有光泽"), ("灯芯绒", "有纹路、复古"),
        ("牛仔", "硬朗、耐看"), ("真丝", "垂顺、有光"), ("亚麻", "松弛、有褶皱"), ("皮革", "利落、有反光"),
        ("羊毛呢", "挺括、厚实"), ("棉府绸", "干净、挺"), ("麂皮", "哑光、柔和"), ("尼龙", "轻、带运动感"),
        ("马海毛", "毛绒、蓬松"), ("华达呢", "紧密、正式"),
    ]

    // MARK: Hand-written notes

    static let written: [Tip] = {
        func t(_ id: String, _ cat: String, _ title: String, _ summary: String, _ lines: [String], _ a: String, _ b: String,
               _ keys: [String] = []) -> Tip {
            Tip(id: id, category: cat, title: title, summary: summary, lines: lines, colors: [a, b], keywords: keys)
        }
        return [
            t("w1", "大面积配色", "大面积配色：三种颜色以内", "一身里占面积最大的两块颜色定下基调，第三种只点一处。",
              ["先看外套和下装，它们决定整体颜色", "内搭可以接近其中一块，让过渡更顺", "第三种颜色放在小面积：围巾、包、袜子", "鞋子跟下装或外套走，不要单独再起一个颜色"], "#D6C8B0", "#2F4A3F", ["外套"]),
            t("w2", "叠穿", "叠穿：领口露出一指宽", "毛衣里露一点衬衫领，层次一下就出来了。",
              ["衬衫领比毛衣领高出约一指", "颜色选比毛衣浅的那一层", "袖口也可以翻出同样的宽度", "领口太紧的毛衣不适合这样穿"], "#EFE8DA", "#3F3F41", ["衬衫", "针织"]),
            t("w3", "比例", "上短下长，腰线往上提", "上衣塞进去一角，腿看起来会长一截。",
              ["上衣前片塞进腰头，后片自然放下", "高腰裤和这个动作最配", "外套长度停在胯骨附近", "鞋子颜色接近裤子，腿会更长"], "#26304A", "#B8946A", ["裤"]),
            t("w4", "跳色", "只让一个颜色跳出来", "整体安静，一处亮色就是全身的重点。",
              ["其余部分用中性色铺底", "亮色放在离脸近的地方会提气色", "亮色面积不超过全身的五分之一", "同一身不要出现两种亮色"], "#1E1D1C", "#A24A35"),
            t("w5", "面料", "一身里至少两种质感", "同样是灰色，针织配羊毛呢就比全身棉质耐看。",
              ["哑光配一点有光泽的", "粗糙配一点光滑的", "厚的放外面，薄的放里面", "质感差别越大，颜色越该接近"], "#8A7D70", "#3F3F41", ["针织"]),
            t("w6", "季节", "降温第一周，先加一件背心", "针织背心比大衣灵活，早晚冷就套上，中午热就脱。",
              ["背心套在衬衫或长袖 T 恤外", "颜色选下装的颜色", "V 领背心更显脸小", "配直筒裤比紧身裤协调"], "#6E6B3A", "#EFE8DA"),
            t("w7", "场合", "见客户：颜色比款式更重要", "深色、低饱和、少花纹，比穿得多正式更让人放心。",
              ["藏青、炭灰、深棕都比纯黑柔和", "内搭选白色或浅蓝", "只留一个细节，比如一块表", "鞋要干净，这比什么都重要"], "#26304A", "#F4F2EC"),
            t("w8", "场合", "约会：离脸近的地方用暖色", "暖色内搭或围巾会让脸色好看，对面的人第一眼看到的就是这里。",
              ["奶油黄、雾粉、焦糖都很温和", "下装可以安静一点", "首饰选小而亮的", "香味比衣服更容易被记住"], "#EBD9A6", "#D8B4AE"),
            t("w9", "比例", "宽松配合身，不要全身宽松", "上宽下窄或上窄下宽，留一处线条给身体。",
              ["宽毛衣配直筒或窄口裤", "阔腿裤配短款或塞进去的上衣", "全身宽松时用腰带收一下", "袖子太长就挽两折"], "#B9B7B2", "#26304A"),
            t("w10", "叠穿", "外套敞开穿，长度要错开", "外套、内搭、下摆三层长度各不相同，看起来更有层次。",
              ["内搭最短，外套最长", "长外套敞开时会拉长身形", "短外套配高腰下装", "围巾垂下来也是一层"], "#B8946A", "#EFE8DA", ["外套"]),
            t("w11", "面料", "牛仔配什么都行，但别配牛仔", "上下都是牛仔时，颜色深浅一定要拉开。",
              ["浅上衣配深裤子更稳", "中间用一件白色或灰色隔开", "皮带可以帮忙分区", "鞋子选皮质，压住休闲感"], "#5A7090", "#26304A", ["牛仔"]),
            t("w12", "季节", "雨天：深色下装，防水的鞋", "雨天最怕裤脚溅水，深色和九分长度最省心。",
              ["裤长到脚踝上方", "鞋选皮质或防水面料", "外套带帽子比打伞方便", "浅色只留在上半身"], "#3F3F41", "#8FA3B8"),
            t("w13", "跳色", "袜子是最安全的跳色", "九分裤和乐福鞋中间那一截，换个颜色就有心思。",
              ["和上衣某个颜色呼应", "细罗纹比厚棉袜精致", "正式场合还是选深色", "白色板鞋配白袜最干净"], "#1E1D1C", "#6B2230"),
            t("w14", "大面积配色", "同色系深浅叠", "从浅到深穿同一个颜色，比黑白更高级。",
              ["上浅下深最稳", "至少差两个深浅", "加一点不同质感区分层次", "鞋子取最深的那一层"], "#D6C8B0", "#4A2F22"),
            t("w15", "场合", "婚礼：别穿白，也别太素", "白色留给新人，太暗又显得冷淡，柔和的中间色最合适。",
              ["鼠尾草绿、雾蓝、雾粉都合适", "面料选有光泽的", "鞋跟不要太高，要站很久", "带一件薄外套，宴会厅常常很冷"], "#9BAE98", "#8FA3B8"),
            t("w16", "比例", "鞋子决定裤子长度", "厚底鞋配长一点的裤子，乐福鞋配九分。",
              ["板鞋：裤脚刚好碰到鞋面", "乐福鞋：露出一点脚踝", "靴子：裤脚盖住靴筒或塞进去", "凉鞋：裤长到脚踝上方"], "#1E1D1C", "#F4F2EC", ["鞋"]),
            t("w17", "叠穿", "衬衫当外套穿", "敞开的衬衫套在 T 恤外，比外套轻，比 T 恤有样子。",
              ["衬衫大一码更好看", "袖子挽到小臂中间", "T 恤颜色比衬衫浅", "下装选直筒"], "#8FA3B8", "#F4F2EC", ["衬衫"]),
            t("w18", "季节", "早晚温差大：能脱的那一件最重要", "温差超过 8 度时，把保暖交给一件能随手脱下的外层。",
              ["里面穿中午也舒服的厚度", "外层选不容易皱的面料", "脱下后能挽在包上或手臂上", "围巾是最轻的保暖"], "#B8946A", "#3F3F41"),
            t("w19", "面料", "皮革只放一处", "皮外套、皮鞋、皮包，同时出现两处就够了。",
              ["皮外套配针织或棉", "皮鞋和皮带颜色一致", "黑皮比棕皮更利落", "哑光皮比亮皮更日常"], "#4A2F22", "#1E1D1C"),
            t("w20", "跳色", "包是第二个可以跳色的地方", "衣服都很安静时，一只有颜色的包就够了。",
              ["包的颜色在身上找一个呼应", "小包颜色可以更大胆", "托特包选中性色更百搭", "金属扣越少越耐看"], "#EFE8DA", "#2D4C9A", ["包"]),
            t("w21", "场合", "通勤：一件外套撑起一周", "选一件中性色外套，里面每天换，看起来都不同。",
              ["驼色、炭灰、藏青最百搭", "长度在大腿中部最好配", "内搭轮换三四件就够", "鞋两双交替就行"], "#B8946A", "#26304A", ["外套"]),
            t("w22", "比例", "腰带不是只有系紧一种用法", "系在外套外面、松松垂在胯上，或者只扣住前面。",
              ["长外套外系腰带，身形更清楚", "裙装用细腰带", "腰带颜色和鞋一致最稳", "宽松上衣配细腰带不要太紧"], "#4A2F22", "#D6C8B0"),
            t("w23", "季节", "冬天的深色别全身穿", "全身深色显得沉，加一处浅色在脸附近就轻了。",
              ["浅色围巾或内搭领口", "白色板鞋也能提亮", "深色选不同质感", "首饰选银色更亮"], "#1E1D1C", "#EFE8DA"),
            t("w24", "叠穿", "高领打底，外面什么都能穿", "细针织高领是叠穿里最省事的一层。",
              ["颜色选黑、白、灰或驼", "外面可以是衬衫、西装、大衣", "领子贴脖子，不要太松", "项链可以戴在高领外面"], "#3F3F41", "#B8946A", ["针织"]),
            t("w25", "面料", "夏天的亚麻要接受褶皱", "亚麻的褶皱是它好看的地方，配挺一点的下装就不乱。",
              ["亚麻衬衫配棉质直筒裤", "颜色选米白、浅蓝、橄榄", "不要配太正式的皮鞋", "袖子挽起来更自然"], "#EFE8DA", "#6E6B3A"),
            t("w26", "大面积配色", "黑白之外，试试藏青和白", "比黑白柔和，比蓝色稳重，几乎没有出错的场合。",
              ["藏青放下装或外套", "白色放内搭", "鞋选棕色会更暖", "金色首饰比银色更配"], "#26304A", "#F4F2EC"),
            t("w27", "场合", "聚会：一件有特点的单品就够", "其他都简单，只让一件有花纹或特别的剪裁。",
              ["有特点的单品放在上半身", "下装选纯色", "配饰减到最少", "鞋可以有一点光泽"], "#A24A35", "#1E1D1C"),
            t("w28", "比例", "短外套配高腰", "短外套最怕腰线不清楚，高腰下装把比例拉回来。",
              ["外套下摆停在腰线附近", "内搭塞进去", "阔腿裤或 A 字裙都行", "鞋可以有一点跟"], "#3F3F41", "#D6C8B0"),
            t("w29", "季节", "春天第一件：薄风衣", "风衣在 12–20 度之间最好用，敞开、系上都好看。",
              ["卡其、驼色最经典", "里面可以是针织或衬衫", "腰带随手系在背后", "配板鞋更轻松"], "#BFA27A", "#F4F2EC", ["外套"]),
            t("w30", "跳色", "红色唇和红色单品二选一", "脸上已经有亮色，衣服就安静；衣服有亮色，妆就淡。",
              ["正红唇配黑白灰", "红色单品配裸色唇", "两处都红会互相抢", "指甲可以呼应其中一处"], "#6B2230", "#EFE8DA"),
        ]
    }()

    // MARK: Structured notes

    private static func pairTips() -> [Tip] {
        var out: [Tip] = []
        for (i, a) in tones.enumerated() {
            for (j, b) in tones.enumerated() where i != j {
                // Base on a neutral, accent on a colour — or two neutrals in one direction only.
                if a.neutral && !b.neutral {
                    if (i + j) % 2 == 0 {
                        out.append(Tip(id: "p\(i)-\(j)", category: "大面积配色", title: "\(a.name)做底，\(b.name)压住",
                                       summary: "\(a.name)占大面积，\(b.name)放在下装或外套上，整体就稳了。",
                                       lines: ["\(a.name)放外套或上衣", "\(b.name)放下装", "内搭选白色或米白隔开", "鞋跟着\(a.name)走"],
                                       colors: [a.hex, b.hex], keywords: [a.name, b.name]))
                    } else {
                        out.append(Tip(id: "p\(i)-\(j)", category: "跳色", title: "\(a.name)里跳一点\(b.name)",
                                       summary: "全身以\(a.name)为主，\(b.name)只出现在一处小面积。",
                                       lines: ["\(a.name)占全身大部分", "\(b.name)放在围巾、袜子或包上", "离脸近的位置最显眼", "其他配饰都收住"],
                                       colors: [a.hex, b.hex], keywords: [a.name, b.name]))
                    }
                } else if a.neutral && b.neutral && i < j {
                    out.append(Tip(id: "n\(i)-\(j)", category: "大面积配色", title: "\(a.name)配\(b.name)，靠深浅分层",
                                   summary: "两个中性色放在一起，深的放下面，浅的靠近脸。",
                                   lines: ["\(a.name)和\(b.name)选一深一浅", "浅色放上衣或内搭", "加一种不同的质感", "需要的话只点一处小亮色"],
                                   colors: [a.hex, b.hex], keywords: [a.name, b.name]))
                }
            }
        }
        return out
    }

    private static func fabricTips() -> [Tip] {
        var out: [Tip] = []
        for (i, a) in fabrics.enumerated() {
            for (j, b) in fabrics.enumerated() where i < j {
                out.append(Tip(id: "f\(i)-\(j)", category: "面料", title: "\(a.0)配\(b.0)",
                               summary: "\(a.0)\(a.1)，\(b.0)\(b.1)，放在一起层次自然出来。",
                               lines: ["厚的一层放外面", "两者颜色接近时质感更明显", "颜色差别大时减少第三种材质", "鞋包选哑光皮或帆布"],
                               colors: [tones[(i * 3) % tones.count].hex, tones[(j * 5 + 1) % tones.count].hex],
                               keywords: [a.0, b.0]))
            }
        }
        return out
    }

    static let all: [Tip] = written + pairTips() + fabricTips()

    static func tip(_ id: String) -> Tip? { all.first { $0.id == id } }

    /// Today's note: linked to the outfit's colours and pieces, never one already shown.
    static func pick(for outfit: [Item], seen: Set<String>, date: Date) -> Tip {
        let names = Set(outfit.map(\.colorName))
        let words = outfit.map(\.name).joined()
        let fresh = all.filter { !seen.contains($0.id) }
        let pool = fresh.isEmpty ? all : fresh
        func score(_ t: Tip) -> Int {
            var s = 0
            for k in t.keywords {
                if names.contains(k) { s += 3 }
                if words.contains(k) { s += 2 }
            }
            if t.id.hasPrefix("w") { s += 1 }
            return s
        }
        let best = pool.map { ($0, score($0)) }.max { $0.1 < $1.1 }
        if let best, best.1 > 0 {
            let top = pool.filter { score($0) == best.1 }
            let day = Calendar.current.ordinality(of: .day, in: .year, for: date) ?? 0
            return top[day % top.count]
        }
        let day = Calendar.current.ordinality(of: .day, in: .era, for: date) ?? 0
        return pool[day % pool.count]
    }

    /// Four colour pairs shown in a note's detail page.
    static let examplePairs: [(String, String, String, String)] = [
        ("燕麦", "#D6C8B0", "墨绿", "#2F4A3F"), ("炭灰", "#3F3F41", "酒红", "#6B2230"),
        ("藏青", "#26304A", "芥末黄", "#C9A23A"), ("米白", "#EFE8DA", "橄榄", "#6E6B3A"),
    ]
}
