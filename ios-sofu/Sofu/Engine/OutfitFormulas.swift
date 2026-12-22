import Foundation

/// 穿搭公式库: combinations fashion editors, stylists and outfit bloggers return to again and again
/// (Vogue / Who What Wear / GQ editors' "outfit formulas", capsule-wardrobe guides, menswear basics),
/// rewritten as our own rules. Used two ways: the AI stylist builds looks from them, and the rule
/// ranking gives a clear bonus to outfits that land on one.
nonisolated enum ColorPlan: Sendable {
    case any
    /// Black, white, grey, navy, camel… with at most one colour.
    case neutralBase
    /// One colour family, light to dark.
    case tonal
    /// Lighter on top, darker below.
    case lightOverDark
}

nonisolated struct OutfitFormula: Sendable {
    let title: String
    var top: [String] = []
    var bottom: [String] = []
    var outer: [String] = []
    var shoes: [String] = []
    /// The top is a dress or jumpsuit.
    var onePiece = false
    var palette: ColorPlan = .any
    var formality: ClosedRange<Int> = 1...5
    /// Coldest feels-like temperature of the day it suits.
    var cold: ClosedRange<Int> = -30...40
    let why: String
}

enum OutfitFormulas {
    // Keyword families, matched against the item's name, cut, fabric and collar.
    static let tee = ["T恤", "短袖", "圆领衫", "Polo", "POLO", "polo"]
    static let shirt = ["衬衫"]
    static let knit = ["毛衣", "针织", "羊绒", "羊毛衫", "套头"]
    static let turtleneck = ["高领"]
    static let hoodie = ["卫衣"]
    static let jeans = ["牛仔裤"]
    static let trousers = ["西裤", "西装裤", "阔腿裤", "直筒裤", "烟管裤", "休闲裤", "长裤"]
    static let chinos = ["卡其裤", "休闲裤", "斜纹裤", "奇诺"]
    static let wideLeg = ["阔腿"]
    static let skirt = ["半身裙", "半裙", "中长裙", "百褶", "A字裙", "铅笔裙", "伞裙", "长裙"]
    static let cargo = ["工装裤", "运动裤", "卫裤", "束脚裤"]
    static let shorts = ["短裤"]
    static let coat = ["大衣"]
    static let trench = ["风衣"]
    static let blazer = ["西装", "西服"]
    static let leather = ["皮衣", "皮夹克", "机车"]
    static let jacket = ["夹克", "飞行", "棒球服", "工装外套", "猎装"]
    static let denimJacket = ["牛仔外套", "牛仔夹克"]
    static let down = ["羽绒", "棉服", "派克"]
    static let cardigan = ["开衫"]
    static let shirtJacket = ["衬衫外套", "衬衫式外套"]
    static let loafer = ["乐福"]
    static let leatherShoe = ["皮鞋", "德比", "牛津", "布洛克", "孟克", "乐福"]
    static let sneaker = ["运动鞋", "板鞋", "小白鞋", "德训", "跑鞋", "帆布鞋", "休闲鞋"]
    static let boots = ["靴"]
    static let flats = ["芭蕾", "玛丽珍", "平底", "乐福"]
    static let heels = ["高跟", "细跟", "猫跟", "穆勒"]
    static let sandals = ["凉鞋", "穆勒", "拖鞋"]

    static let all: [OutfitFormula] = [
        // Cold weather, everyday
        OutfitFormula(title: "白T + 直筒牛仔裤 + 长大衣 + 乐福鞋", top: tee, bottom: jeans, outer: coat, shoes: loafer,
                      palette: .neutralBase, formality: 2...4, cold: -5...14,
                      why: "最基础的单品靠一件好大衣立住，乐福鞋让牛仔裤变得体面"),
        OutfitFormula(title: "高领针织 + 直筒牛仔裤 + 乐福鞋", top: turtleneck, bottom: jeans, shoes: loafer,
                      formality: 2...4, cold: 0...16, why: "高领收住脖子显利落，牛仔的旧感和乐福的正经互相平衡"),
        OutfitFormula(title: "V领毛衣（领口露白T）+ 牛仔裤 + 乐福鞋", top: knit, bottom: jeans, shoes: loafer,
                      palette: .neutralBase, formality: 2...3, cold: 2...16, why: "藏青或灰毛衣配蓝牛仔，经典到不会出错"),
        OutfitFormula(title: "长大衣 + 高领 + 西裤 + 切尔西靴，同色系深浅", top: turtleneck, bottom: trousers, outer: coat, shoes: boots,
                      palette: .tonal, formality: 3...5, cold: -10...12, why: "一个颜色从浅到深，整个人拉长，最显高级"),
        OutfitFormula(title: "长大衣 + 卫衣 + 直筒裤 + 运动鞋", top: hoodie, bottom: trousers + jeans, outer: coat, shoes: sneaker,
                      palette: .neutralBase, formality: 1...3, cold: -5...12, why: "正经大衣压住卫衣的随意，周末也有样子"),
        OutfitFormula(title: "大衣 + 毛衣 + 半身裙 + 长靴", top: knit, bottom: skirt, outer: coat, shoes: boots,
                      formality: 2...4, cold: -5...12, why: "长靴接住裙摆，冬天穿裙不冷也不乱"),
        OutfitFormula(title: "针织 + 中长半裙 + 靴子，同色系", top: knit, bottom: skirt, shoes: boots,
                      palette: .tonal, formality: 2...4, cold: 4...16, why: "上下同色同质感，像一条针织连衣裙，柔和又完整"),
        OutfitFormula(title: "羽绒服 + 高领 + 直筒牛仔裤 + 靴子", top: turtleneck + knit, bottom: jeans, outer: down, shoes: boots,
                      palette: .neutralBase, formality: 1...3, cold: -30...6, why: "羽绒服蓬，下面用直筒和靴子收干净，比例就不会垮"),
        OutfitFormula(title: "羽绒服 + 毛衣 + 西裤 + 运动鞋", top: knit, bottom: trousers, outer: down, shoes: sneaker,
                      palette: .neutralBase, formality: 2...3, cold: -30...6, why: "西裤让羽绒服也能进办公室"),
        OutfitFormula(title: "工装夹克 + 针织 + 牛仔裤 + 靴子", top: knit, bottom: jeans, outer: jacket, shoes: boots,
                      formality: 1...3, cold: 4...16, why: "棉布、针织、牛仔、皮靴四种质感叠在一起，耐看"),
        OutfitFormula(title: "皮夹克 + 白T + 黑色牛仔裤 + 靴子", top: tee, bottom: jeans, outer: leather, shoes: boots,
                      palette: .neutralBase, formality: 1...3, cold: 6...18, why: "黑白加皮革，干净又有态度"),
        OutfitFormula(title: "皮夹克 + 针织 + 半身裙 + 靴子", top: knit, bottom: skirt, outer: leather, shoes: boots,
                      formality: 2...3, cold: 6...16, why: "硬的皮衣配软的针织和裙子，刚柔对比"),
        OutfitFormula(title: "皮夹克 + 高领 + 西裤 + 乐福鞋", top: turtleneck + knit, bottom: trousers, outer: leather, shoes: loafer,
                      palette: .neutralBase, formality: 2...4, cold: 4...16, why: "皮衣换掉西装外套，正经里带一点酷"),
        // Mild weather
        OutfitFormula(title: "风衣 + 衬衫 + 直筒牛仔裤 + 小白鞋", top: shirt, bottom: jeans, outer: trench, shoes: sneaker,
                      formality: 2...3, cold: 8...20, why: "春秋最稳的一身：卡其、白、蓝三个颜色就够"),
        OutfitFormula(title: "风衣 + 针织 + 西裤 + 乐福鞋", top: knit, bottom: trousers, outer: trench, shoes: loafer,
                      palette: .tonal, formality: 3...4, cold: 6...18, why: "风衣挺、针织软，同色系里有质感变化"),
        OutfitFormula(title: "风衣 + 连衣裙 + 乐福鞋", top: [], outer: trench, shoes: loafer, onePiece: true,
                      formality: 2...4, cold: 8...20, why: "风衣敞开当框，裙子露出来，乐福鞋平衡正式度"),
        OutfitFormula(title: "西装外套 + 白T + 直筒牛仔裤 + 乐福或小白鞋", top: tee, bottom: jeans, outer: blazer, shoes: loafer + sneaker,
                      palette: .neutralBase, formality: 2...4, cold: 10...22, why: "最经典的正装混休闲：一半正经一半松弛"),
        OutfitFormula(title: "西装外套 + 针织 + 西裤 + 皮鞋", top: knit + turtleneck, bottom: trousers, outer: blazer, shoes: leatherShoe,
                      palette: .tonal, formality: 4...5, cold: 4...18, why: "用针织代替衬衫，正式但不僵硬"),
        OutfitFormula(title: "西装外套 + 衬衫 + 西裤 + 皮鞋", top: shirt, bottom: trousers, outer: blazer, shoes: leatherShoe,
                      palette: .neutralBase, formality: 4...5, cold: 8...26, why: "最稳的正式着装，颜色控制在两三个"),
        OutfitFormula(title: "西装外套 + 连衣裙 + 乐福鞋", outer: blazer, shoes: loafer + flats, onePiece: true,
                      formality: 3...4, cold: 10...22, why: "西装的肩线给柔软的裙子一点力量"),
        OutfitFormula(title: "开衫当外套 + T恤 + 牛仔裤 + 芭蕾鞋或乐福鞋", top: tee, bottom: jeans, outer: cardigan, shoes: flats + loafer,
                      formality: 2...3, cold: 10...20, why: "开衫敞开叠在T恤外，轻松有层次"),
        OutfitFormula(title: "开衫 + 衬衫 + 西裤 + 乐福鞋", top: shirt, bottom: trousers, outer: cardigan, shoes: loafer,
                      palette: .neutralBase, formality: 3...4, cold: 8...20, why: "衬衫领从开衫里露出来，温和又规整"),
        OutfitFormula(title: "开衫 + 连衣裙 + 芭蕾鞋", outer: cardigan, shoes: flats, onePiece: true,
                      formality: 2...3, cold: 12...22, why: "柔软的针织罩住裙子，舒服又精致"),
        OutfitFormula(title: "牛仔外套 + T恤 + 卡其裤 + 帆布鞋", top: tee, bottom: chinos, outer: denimJacket, shoes: sneaker,
                      formality: 1...2, cold: 12...22, why: "蓝和卡其天然搭，清爽"),
        OutfitFormula(title: "牛仔外套 + 连衣裙 + 小白鞋", outer: denimJacket, shoes: sneaker, onePiece: true,
                      formality: 1...3, cold: 14...24, why: "牛仔压住裙子的甜，随性"),
        OutfitFormula(title: "衬衫外套 + T恤 + 牛仔裤 + 运动鞋", top: tee, bottom: jeans, outer: shirtJacket, shoes: sneaker,
                      formality: 1...2, cold: 12...22, why: "两层轻薄叠穿，比单穿T恤有内容"),
        OutfitFormula(title: "飞行夹克 + 卫衣 + 工装裤 + 运动鞋", top: hoodie + tee, bottom: cargo, outer: jacket, shoes: sneaker,
                      palette: .neutralBase, formality: 1...2, cold: 4...16, why: "全是休闲单品，用中性色统一就不乱"),
        OutfitFormula(title: "短夹克 + 高腰阔腿裤 + 靴子", bottom: wideLeg, outer: jacket + leather + denimJacket, shoes: boots,
                      formality: 1...3, cold: 6...18, why: "外套停在腰线，阔腿裤拉长腿"),
        // Everyday without a coat
        OutfitFormula(title: "衬衫 + 西裤 + 乐福鞋", top: shirt, bottom: trousers, shoes: loafer,
                      palette: .neutralBase, formality: 3...4, cold: 14...28, why: "通勤最省心：衬衫塞进去，腰线就出来了"),
        OutfitFormula(title: "衬衫 + 直筒牛仔裤 + 乐福鞋", top: shirt, bottom: jeans, shoes: loafer,
                      palette: .lightOverDark, formality: 2...3, cold: 14...26, why: "上浅下深，干净有精神"),
        OutfitFormula(title: "衬衫 + 卡其裤 + 德比鞋或乐福鞋", top: shirt, bottom: chinos, shoes: leatherShoe,
                      formality: 2...4, cold: 12...28, why: "男装最经典的周中搭配"),
        OutfitFormula(title: "牛津衬衫 + 卡其裤 + 小白鞋", top: shirt, bottom: chinos, shoes: sneaker,
                      formality: 2...3, cold: 14...28, why: "学院感的基础款，干净不费力"),
        OutfitFormula(title: "衬衫 + 半身裙 + 乐福鞋或芭蕾鞋", top: shirt, bottom: skirt, shoes: loafer + flats,
                      formality: 2...4, cold: 14...28, why: "利落的衬衫配有动感的裙摆，一刚一柔"),
        OutfitFormula(title: "毛衣 + 西裤 + 运动鞋", top: knit, bottom: trousers, shoes: sneaker,
                      palette: .neutralBase, formality: 2...3, cold: 8...18, why: "西裤配运动鞋，舒服又不邋遢"),
        OutfitFormula(title: "T恤 + 阔腿西裤 + 运动鞋", top: tee, bottom: wideLeg + trousers, shoes: sneaker,
                      palette: .neutralBase, formality: 2...3, cold: 18...32, why: "T恤塞进阔腿裤，简单但比例好"),
        OutfitFormula(title: "Polo衫 + 西裤 + 乐福鞋", top: ["Polo", "POLO", "polo"], bottom: trousers, shoes: loafer,
                      formality: 2...4, cold: 18...32, why: "比T恤正经，比衬衫轻松"),
        OutfitFormula(title: "白T + 直筒牛仔裤 + 小白鞋", top: tee, bottom: jeans, shoes: sneaker,
                      palette: .lightOverDark, formality: 1...2, cold: 18...32, why: "最简单的一身，靠合身和干净取胜"),
        OutfitFormula(title: "卫衣 + 运动裤 + 运动鞋，同色系", top: hoodie, bottom: cargo, shoes: sneaker,
                      palette: .tonal, formality: 1...2, cold: 8...20, why: "上下同色，运动装也像一套"),
        // Warm weather
        OutfitFormula(title: "亚麻衬衫 + 短裤 + 乐福鞋", top: shirt, bottom: shorts, shoes: loafer + sandals,
                      formality: 1...2, cold: 22...40, why: "短裤配乐福，度假感但不随便"),
        OutfitFormula(title: "T恤 + 半身裙 + 帆布鞋", top: tee, bottom: skirt, shoes: sneaker,
                      formality: 1...2, cold: 20...40, why: "裙子穿出休闲感，轻快"),
        OutfitFormula(title: "连衣裙 + 凉鞋", shoes: sandals, onePiece: true,
                      formality: 1...3, cold: 22...40, why: "一件裙子就是一身，脚上越简单越好"),
        OutfitFormula(title: "衬衫 + 阔腿裤 + 凉鞋或穆勒鞋", top: shirt, bottom: wideLeg + trousers, shoes: sandals,
                      formality: 2...3, cold: 22...40, why: "宽松透气，垂坠的裤腿走起来好看"),
        // Dressy
        OutfitFormula(title: "连衣裙 + 长大衣 + 靴子", outer: coat, shoes: boots, onePiece: true,
                      formality: 3...4, cold: -5...12, why: "大衣长过裙摆，靴子接上，冬天也能穿裙子"),
        OutfitFormula(title: "连衣裙 + 西装外套 + 高跟鞋", outer: blazer, shoes: heels, onePiece: true,
                      formality: 4...5, cold: 10...24, why: "适合婚礼、晚宴，正式又不隆重"),
        OutfitFormula(title: "连衣裙 + 高跟鞋或乐福鞋", shoes: heels + loafer, onePiece: true,
                      formality: 3...5, cold: 18...40, why: "一件好裙子配干净的鞋，场合感就够"),
        // Colour-led
        OutfitFormula(title: "一身同色系，从浅到深", palette: .tonal, formality: 1...5, why: "颜色不打架，整个人显得高、显得贵"),
        OutfitFormula(title: "黑白灰藏青打底 + 一处颜色", palette: .neutralBase, formality: 1...5, why: "只留一个颜色做焦点，最不容易出错"),
        OutfitFormula(title: "上浅下深", palette: .lightOverDark, formality: 1...4, why: "视觉重心往下沉，稳、显精神"),
    ]

    /// Formulas that suit the occasion's formality and the day's coldest feels-like temperature.
    static func active(formality: Int, cold: Int?) -> [OutfitFormula] {
        all.filter { f in
            f.formality.contains(formality) && (cold.map { f.cold.contains($0) } ?? true)
        }
    }

    static func text(_ i: Item) -> String {
        [i.name, i.styleName ?? "", i.fabric ?? "", i.collar ?? ""].joined(separator: " ")
    }

    private static func has(_ outfit: [Item], _ slot: Slot, _ words: [String]) -> Bool {
        if words.isEmpty { return true }
        return outfit.contains { $0.slot == slot && words.contains(where: text($0).contains) }
    }

    /// 0…1. Item formulas: 1 when every named piece and the palette land, 0.6 when the pieces land
    /// but the colours do not. Colour-only formulas count half.
    static func match(_ f: OutfitFormula, _ outfit: [Item]) -> Double {
        let clothes = outfit.filter { $0.slot != .acc && $0.slot != .bag }
        guard let top = clothes.first(where: { $0.slot == .top }) else { return 0 }
        let pieceRule = !(f.top.isEmpty && f.bottom.isEmpty && f.outer.isEmpty && f.shoes.isEmpty && !f.onePiece)
        if pieceRule {
            if f.onePiece != top.isOnePiece { return 0 }
            if !f.onePiece, !has(clothes, .top, f.top) { return 0 }
            if !has(clothes, .bottom, f.bottom) { return 0 }
            if !f.outer.isEmpty, !has(clothes, .outer, f.outer) { return 0 }
            if !has(clothes, .shoes, f.shoes) { return 0 }
        }
        let colours = paletteFits(f.palette, clothes)
        if !pieceRule { return colours ? 0.5 : 0 }
        return colours ? 1 : 0.6
    }

    /// Best matching formula among the active ones.
    static func best(_ outfit: [Item], among formulas: [OutfitFormula]) -> (formula: OutfitFormula, score: Double)? {
        var best: (OutfitFormula, Double)?
        for f in formulas {
            let s = match(f, outfit)
            if s > (best?.1 ?? 0) { best = (f, s) }
            if s >= 1 { break }
        }
        return best.map { (formula: $0.0, score: $0.1) }
    }

    static func paletteFits(_ p: ColorPlan, _ clothes: [Item]) -> Bool {
        switch p {
        case .any:
            return true
        case .neutralBase:
            return clothes.filter { $0.tone != .neutral || $0.isAccent }.count <= 1
        case .tonal:
            guard clothes.count >= 2, !clothes.contains(where: \.isAccent) else { return false }
            let tones = Set(clothes.map(\.tone))
            if tones.count == 1 { return true }
            // Neutrals plus one family still reads tonal when every pair is close.
            for a in clothes { for b in clothes where a.id < b.id && Insights.colourDistance(a.color, b.color) > 110 { return false } }
            return true
        case .lightOverDark:
            let top = clothes.first { $0.slot == .top && !$0.isOnePiece }
            let bottom = clothes.first { $0.slot == .bottom }
            guard let top, let bottom else { return false }
            return luminance(top.color) - luminance(bottom.color) > 0.2
        }
    }

    static func luminance(_ hex: String) -> Double {
        let s = hex.trimmingCharacters(in: CharacterSet(charactersIn: "#"))
        guard s.count >= 6, let v = UInt32(s.prefix(6), radix: 16) else { return 0.5 }
        let r = Double((v >> 16) & 0xFF) / 255, g = Double((v >> 8) & 0xFF) / 255, b = Double(v & 0xFF) / 255
        return 0.2126 * r + 0.7152 * g + 0.0722 * b
    }

    /// Lines for the AI stylist.
    static func promptLines(_ formulas: [OutfitFormula]) -> String {
        formulas.map { "- \($0.title)：\($0.why)" }.joined(separator: "\n")
    }
}
