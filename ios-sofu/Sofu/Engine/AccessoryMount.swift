import Foundation

// MARK: - 首饰 / 帽子 / 眼镜分类（字段优先，其次名称关键词）

nonisolated enum Jewelry {
    static func text(_ i: Item) -> String { i.name + " " + i.tags.joined(separator: " ") + " " + (i.styleName ?? "") }

    static func isNecklaceSub(_ s: String?) -> Bool { s == "chain_fine" || s == "chain_thick" || s == "pendant" }
    static func isEarSub(_ s: String?) -> Bool { s == "ear_long" || s == "ear_stud" || s == "ear_hoop" }

    /// 首饰子类：jewelrySub 优先，否则按名字推。
    static func sub(_ i: Item) -> String? {
        guard i.slot == .acc else { return nil }
        if let s = i.jewelrySub { return s }
        guard i.accKind == .jewelry else { return nil }
        let t = text(i)
        if t.contains("胸针") { return "brooch" }
        if t.contains("手镯") { return "bangle" }
        if t.contains("手链") { return "bracelet" }
        if t.contains("戒指") || t.contains("指环") {
            return ["钻", "宝石", "夸张", "复杂", "大"].contains(where: t.contains) ? "ring_bold" : "ring_plain"
        }
        if t.contains("耳钉") { return "ear_stud" }
        if ["耳线", "流苏", "长耳", "耳坠", "长款耳"].contains(where: t.contains) { return "ear_long" }
        if t.contains("耳圈") || (t.contains("耳环") && t.contains("圈")) { return "ear_hoop" }
        if t.contains("耳环") || t.contains("耳饰") { return t.contains("长") ? "ear_long" : "ear_hoop" }
        if t.contains("吊坠") || t.contains("挂坠") || t.contains("长链") { return "pendant" }
        if t.contains("项链") || t.contains("锁骨链") || t.contains("链") {
            return t.contains("粗") ? "chain_thick" : "chain_fine"
        }
        return nil
    }

    /// 金属色/材质：metal 优先，否则名称，再看颜色。
    static func metal(_ i: Item) -> String? {
        guard i.slot == .acc else { return nil }
        if let m = i.metal { return m }
        guard i.accKind == .jewelry || i.accKind == .watch else { return nil }
        let t = text(i).replacingOccurrences(of: "金属", with: "")
        if t.contains("珍珠") || t.contains("贝母") { return "pearl" }
        if t.contains("玫瑰金") { return "rose" }
        if t.contains("铂") || t.contains("白金") || t.contains("钢") { return t.contains("钢") ? "silver" : "platinum" }
        if t.contains("黄铜") || t.contains("铜") { return "brass" }
        if ["宝石", "翡翠", "玉", "水晶"].contains(where: t.contains) { return "gem" }
        if t.contains("银") { return "silver" }
        if t.contains("金") { return "gold" }
        let lab = ColorScience.lab(hex: i.color)
        let chroma = (lab.a * lab.a + lab.b * lab.b).squareRoot()
        if lab.b > 18 && lab.l > 50 { return "gold" }
        if chroma < 10 && lab.l > 60 { return "silver" }
        return nil
    }

    static func hat(_ i: Item) -> String? {
        guard i.slot == .acc else { return nil }
        if let h = i.hatStyle { return h }
        guard i.accKind == .hat else { return nil }
        let t = text(i)
        if t.contains("棒球") || t.contains("鸭舌") { return "baseball" }
        if t.contains("渔夫") { return "bucket" }
        if t.contains("贝雷") { return "beret" }
        if ["冷帽", "毛线帽", "针织帽", "毛线"].contains(where: t.contains) { return "beanie" }
        if ["宽檐", "草帽", "遮阳帽"].contains(where: t.contains) { return "wide" }
        return nil
    }

    static func glasses(_ i: Item) -> String? {
        guard i.slot == .acc else { return nil }
        if let g = i.glassesStyle { return g }
        guard i.accKind == .glasses else { return nil }
        let t = text(i)
        if t.contains("墨镜") || t.contains("太阳镜") { return "sun" }
        if t.contains("圆框") { return "round" }
        if t.contains("方框") { return "square" }
        if t.contains("粗框") || t.contains("板材") { return "thick" }
        if t.contains("细框") || t.contains("金属框") { return "thin" }
        return nil
    }

    /// 礼帽算套装配件，随锚点绑定，不走决策流。
    static func isTopHat(_ i: Item) -> Bool { text(i).contains("礼帽") }
    static func isSportWatch(_ i: Item) -> Bool {
        i.accKind == .watch && ["运动", "智能", "电子", "手环", "户外"].contains(where: text(i).contains)
    }
    static func isBold(_ i: Item) -> Bool {
        let t = text(i)
        return ["夸张", "流苏", "巴洛克", "长款", "大号", "粗", "大"].contains(where: t.contains)
            || sub(i) == "ear_long" || sub(i) == "chain_thick" || sub(i) == "ring_bold"
    }
    static func isBaroque(_ i: Item) -> Bool { text(i).contains("巴洛克") }
    static func isGeometric(_ i: Item) -> Bool { ["几何", "方形", "线条", "极简"].contains(where: text(i).contains) }

    /// 决策流管的配饰：首饰、手表、帽子（礼帽除外）、眼镜。
    static func isDecided(_ i: Item) -> Bool {
        guard i.slot == .acc else { return false }
        switch i.accKind {
        case .jewelry, .watch, .glasses: return true
        case .hat: return !isTopHat(i)
        default: return false
        }
    }

    /// 锚点里写的这件是否交给决策流（只当提示）。
    static func isDecided(_ p: AnchorPiece) -> Bool {
        guard p.family == .acc else { return false }
        if p.raw.contains("袜") { return false }
        switch p.accKind {
        case .jewelry, .watch, .glasses: return true
        case .hat: return !p.raw.contains("礼帽")
        case .none: return ["项链", "耳环", "耳钉", "戒指", "手链", "珍珠", "吊坠"].contains(where: p.raw.contains)
        default: return false
        }
    }
}

// MARK: - 决策流

nonisolated struct AccContext: Sendable {
    var occasion: Occasion
    var intent: DayIntent?
    var styleGroup: String?
    /// 当天安排文字（今日输入/出行计划）
    var text: String = ""
    var male: Bool
    var skin: String = "neutral"
    var faceShape: String?
    var heightCm: Int?
    var sunny: Bool = false
    var declines: Int = 0
    var seed: String
    var hints: [String] = []
    var warmest: Int?
}

nonisolated enum AccTier: String, Sendable { case formal, shine, casual }

nonisolated enum AccessoryMount {
    static let formalLine = "职场不需要多余装饰，质感细节即可。"
    static let shineLine = "今晚是特别的，让这件首饰成为你的高光。"
    static let casualLine = "周末主打松弛，什么都别戴最舒服。"
    static let casualPickLine = "周末主打松弛，一件功能型配饰就够了。"

    static func isComplexTop(_ top: Item?) -> Bool {
        guard let top else { return false }
        let t = ItemAttrs.text(top)
        return ["印花","荷叶","刺绣","亮片","夸张","大面积图案","流苏"].contains(where: t.contains)
    }
    static func isRugged(_ i: Item) -> Bool {
        ["牛仔","工装","粗棒针","粗针织","皮衣","皮夹克","粗花呢"].contains(where: ItemAttrs.text(i).contains)
            || ItemAttrs.resolve(i).knit == "chunky"
    }
    static func isSilky(_ i: Item) -> Bool {
        ["真丝","丝绸","缎面","缎","丝质"].contains(where: ItemAttrs.text(i).contains)
    }
    static func isNecklace(_ i: Item) -> Bool { Jewelry.isNecklaceSub(Jewelry.sub(i)) }
    static func isEarrings(_ i: Item) -> Bool { Jewelry.isEarSub(Jewelry.sub(i)) }
    static func isPearl(_ i: Item) -> Bool { Jewelry.metal(i) == "pearl" }

    static func tier(_ ctx: AccContext) -> AccTier {
        if ["运动", "健身", "跑步"].contains(where: ctx.text.contains) { return .casual }
        switch ctx.occasion {
        case .commute, .interview, .client, .business: return .formal
        case .date, .party, .wedding: return .shine
        case .casual: return .casual
        }
    }

    static func hash(_ s: String) -> UInt64 {
        var h: UInt64 = 0xcbf29ce484222325
        for b in s.utf8 { h ^= UInt64(b); h = h &* 0x100000001b3 }
        return h
    }
    static func unit(_ s: String) -> Double { Double(hash(s) % 10_000) / 10_000 }

    /// 这个场景今天还推不推配饰。
    static func keepProbability(_ ctx: AccContext) -> Double {
        if ctx.declines >= 3 { return 0 }
        var p: Double
        switch tier(ctx) {
        case .formal, .shine: p = 1
        case .casual: p = 0.4
        }
        if ["看展", "逛街", "旅行", "户外"].contains(where: ctx.text.contains) { p += 0.3 }
        return max(0, min(1, p - 0.3 * Double(ctx.declines)))
    }

    static func isShort(_ ctx: AccContext) -> Bool {
        guard let h = ctx.heightCm, h > 0 else { return false }
        return ctx.male ? h <= 170 : h <= 160
    }

    /// 任务二·减法留白：命中大面积印花、运动场景、极简风格时，整套不配决策流配饰，并给出留白提示。
    /// 极简的认定：用户选了极简风格，或锚点贴士明说“主打极简/无需配饰”；锚点的 density=minimal 只是设计参数不触发（f01/m01 本身带配饰槽）。
    static func blankLine(items: [Item], ctx: AccContext, anchor: InspirationAnchor? = nil) -> String? {
        if ["运动", "健身", "跑步"].contains(where: ctx.text.contains) {
            return "今天主打运动，无需配饰点缀。"
        }
        let garments = items.filter { $0.slot == .top || $0.slot == .outer || $0.isOnePiece }
        if garments.contains(where: { ["大面积印花", "大面积图案", "满印", "全身印花"].contains(where: ItemAttrs.text($0).contains) }) {
            return "这件大面积印花已经很抢眼，无需配饰点缀。"
        }
        let tips = anchor?.tips ?? ""
        if ctx.styleGroup == "极简" || tips.contains("主打极简") || tips.contains("无需额外配饰") || tips.contains("不需要配饰") {
            return "今天主打极简，无需配饰点缀。"
        }
        return nil
    }

    /// 主件配好后单独决定配饰。只调排序与取舍，不动主件。
    /// 锚点 accessory 槽只作提示（hints）：衣橱里找不到合适的就直接省略，不强行显示、不留空位。
    static func decide(items: [Item], pool: [Item], ctx: AccContext, six: SixContext?, anchor: InspirationAnchor? = nil) -> (items: [Item], pack: AccPack) {
        var pack = AccPack()
        pack.scene = ctx.occasion.rawValue
        if let blank = blankLine(items: items, ctx: ctx, anchor: anchor) {
            pack.blankLine = blank
            return (items.filter { !Jewelry.isDecided($0) }, pack)
        }
        let t = tier(ctx)
        let bound = items.filter { $0.slot == .acc }.count
        let room = min(t == .formal ? 1 : 2, 3 - bound)
        guard room > 0 else { return (items, pack) }
        guard unit(ctx.seed + "|" + ctx.occasion.rawValue) < keepProbability(ctx) else { return (items, pack) }

        let have = Set(items.map(\.id))
        let top = items.first { $0.isOnePiece } ?? items.first { $0.slot == .top && !$0.isOnePiece }
        let neck = top.flatMap { ItemAttrs.resolve($0).neckline }
        let open = neck == "v" || neck == "square" || neck == "scoop"
        let turtleBasic: Bool = {
            guard neck == "turtle", let top else { return false }
            let lab = ColorScience.lab(hex: top.color)
            let c = (lab.a * lab.a + lab.b * lab.b).squareRoot()
            return c < 10 && (lab.l < 22 || lab.l > 88) && !isComplexTop(top)
        }()
        let complex = isComplexTop(top)
        let uppers = items.filter { $0.slot == .top || $0.slot == .outer }
        let rugged = uppers.contains(where: isRugged)
        let silky = uppers.contains(where: isSilky)
        let hatOK = t != .formal && (ctx.occasion == .casual || ctx.occasion == .date || ctx.occasion == .party || t == .casual) && ctx.occasion != .wedding
        let round = (ctx.faceShape ?? "").contains("圆")
        let short = isShort(ctx)
        // 任务九：配饰规则库只调排序（小额加分），不越过 allowed() 的场景硬约束。
        let rules = AccessoryRuleLibrary.matching(ruleContext(items: items, ctx: ctx))

        func allowed(_ i: Item) -> Bool {
            guard Jewelry.isDecided(i), !have.contains(i.id), i.inRecPool else { return false }
            let sub = Jewelry.sub(i)
            switch i.accKind {
            case .jewelry:
                if t == .casual { return false }
                if complex && (Jewelry.isNecklaceSub(sub) || Jewelry.isEarSub(sub)) { return false }
                if Jewelry.isNecklaceSub(sub) {
                    if t == .formal { return open && sub == "chain_fine" && !Jewelry.isBold(i) }
                    return open || (turtleBasic && sub == "pendant")
                }
                if t == .formal { return (sub == "ear_stud" || sub == "ring_plain") && !Jewelry.isBold(i) }
                if sub == "brooch" { return false }
                return true
            case .watch:
                if t == .casual { return Jewelry.isSportWatch(i) }
                return !Jewelry.isSportWatch(i)
            case .hat:
                guard hatOK else { return false }
                if round, let h = Jewelry.hat(i), h == "beret" || h == "beanie" { return false }
                return true
            case .glasses:
                guard hatOK else { return false }
                let g = Jewelry.glasses(i)
                if g == "sun" && !ctx.sunny { return false }
                if round && g == "round" { return false }
                return true
            default: return false
            }
        }

        func score(_ i: Item) -> Double {
            var s = 0.0
            let sub = Jewelry.sub(i)
            let metal = Jewelry.metal(i)
            let jt = Jewelry.text(i)
            switch t {
            case .formal:
                if ctx.male {
                    if i.accKind == .watch { s += 3 + (jt.contains("钢") ? 0.5 : 0) }
                    else if sub == "chain_fine" { s += 2.5 + (metal == "silver" ? 0.5 : 0) }
                    else if sub == "ring_plain" { s += 1 }
                } else {
                    if sub == "ear_stud" { s += 3 + (metal == "pearl" ? 0.5 : 0) }
                    else if i.accKind == .watch { s += 2.5 }
                    else if sub == "chain_fine" { s += 2 }
                    else if sub == "ring_plain" { s += 1 }
                }
            case .shine:
                if i.accKind == .jewelry {
                    if ctx.male {
                        if sub == "pendant" { s += 3 } else if Jewelry.isRingSub(sub) { s += 1.5 } else { s += 1 }
                    } else {
                        if sub == "ear_long" || jt.contains("流苏") { s += 3.5 }
                        else if Jewelry.isBaroque(i) { s += 3.2 }
                        else if sub == "ear_hoop" { s += 2.8 }
                        else if sub == "pendant" { s += 2.6 }
                        else if Jewelry.isNecklaceSub(sub) || Jewelry.isEarSub(sub) { s += 2 }
                        else { s += 1 }
                    }
                } else if i.accKind == .watch { s += ctx.male ? 2.2 : 1 }
                else { s += 0.5 }
            case .casual:
                if i.accKind == .hat { s += 2.5 } else if i.accKind == .watch { s += 2 } else { s += 1.5 }
            }
            // 第二层 意图（只调排序）
            let sharp = ctx.intent == .sharp || ctx.styleGroup == "干练"
            let gentle = ctx.intent == .gentle || ctx.styleGroup == "温柔"
            if sharp, metal == "silver" || metal == "platinum" || Jewelry.isGeometric(i) { s += 1.2 }
            if gentle, metal == "gold" || metal == "pearl" || jt.contains("贝母") { s += 1.2 }
            // 第四层 材质反差
            if rugged, metal == "pearl" || sub == "chain_fine" { s += 1 }
            if silky, (sub == "chain_fine" && metal == "silver") || Jewelry.isGeometric(i) { s += 1 }
            // 肤色
            if ctx.skin == "cool", metal == "silver" || metal == "platinum" || metal == "pearl" { s += 0.6 }
            if ctx.skin == "warm", metal == "gold" || metal == "rose" || metal == "brass" || metal == "gem" { s += 0.6 }
            // 锚点提示
            for h in ctx.hints {
                for w in ["珍珠", "银", "金", "吊坠"] where h.contains(w) && jt.contains(w) { s += 0.5 }
            }
            // 帽镜：脸型与身高
            if i.accKind == .hat, let h = Jewelry.hat(i) {
                if round && short { if h == "baseball" { s += 1.2 } }
                else if round { if h == "wide" || h == "bucket" { s += 1 } }
                else if short { if h == "baseball" || h == "beanie" { s += 1 } }
            }
            if i.accKind == .glasses, round, Jewelry.glasses(i) == "square" { s += 0.8 }
            if let r = rules.first(where: { fits($0.suggestedType, i) }) { s += 0.2 + Double(r.priorityLevel) / 250 }
            return s + unit(ctx.seed + i.id) * 0.01
        }

        let ranked = pool.filter(allowed).sorted { score($0) > score($1) }
        var picked: [Item] = []
        func cat(_ i: Item) -> String {
            if i.accKind == .jewelry {
                let s = Jewelry.sub(i)
                if Jewelry.isNecklaceSub(s) { return "neck" }
                if Jewelry.isEarSub(s) { return "ear" }
                if Jewelry.isRingSub(s) { return "ring" }
                return s ?? "jewelry"
            }
            if i.accKind == .glasses { return "glasses" }
            return i.accKind?.rawValue ?? "acc"
        }
        for i in ranked where picked.count < room {
            if picked.contains(where: { cat($0) == cat(i) }) { continue }
            let trial = items + picked + [i]
            if let six, SixScore.score(trial, six).fail != nil { continue }
            picked.append(i)
        }
        guard !picked.isEmpty else { return (items, pack) }
        pack.accIds = picked.map(\.id)
        var prompts: [String: String] = [:]
        for i in picked {
            if let m = rules.first(where: { fits($0.suggestedType, i) && !($0.imagePromptModifier ?? "").isEmpty })?.imagePromptModifier {
                prompts[i.id] = m
            }
        }
        pack.accPrompts = prompts.isEmpty ? nil : prompts
        switch t {
        case .formal: pack.line = formalLine
        case .shine: pack.line = picked.contains(where: { $0.accKind == .jewelry }) ? shineLine : "今晚出门，挑一件配饰点亮整套。"
        case .casual: pack.line = casualPickLine
        }
        pack.note = metalNote(picked, skin: ctx.skin)
        if pack.note == nil, picked.contains(where: { $0.accKind == .hat || $0.accKind == .glasses }) {
            if picked.contains(where: { Jewelry.glasses($0) == "sun" }) { pack.note = "今天阳光好，戴上墨镜出门更从容。" }
            else if round { pack.note = "宽檐、方框这类有棱角的款式更修饰脸型。" }
            else if short { pack.note = "高颅顶的帽型能在视觉上拉高身形。" }
        }
        return (items + picked, pack)
    }

    /// 规则库上下文：场景、风格（意图干练/温柔折算）、肤色、性别和上衣属性。
    static func ruleContext(items: [Item], ctx: AccContext) -> [String: String] {
        let style = ctx.styleGroup ?? (ctx.intent == .sharp ? "干练" : ctx.intent == .gentle ? "温柔" : nil)
        return AccessoryRuleLibrary.context(items: items, scene: ctx.occasion.rawValue, style: style,
                                            skinTone: ctx.skin, gender: ctx.male ? "male" : nil)
    }

    /// 规则的建议品类（中文关键词）是否适配这件衣橱里的配饰。
    static func fits(_ type: String, _ i: Item) -> Bool {
        if type.contains("手表") {
            return i.accKind == .watch && (!type.contains("钢带") || !Jewelry.isSportWatch(i))
        }
        if type.contains("帽") {
            return i.accKind == .hat && (!type.contains("棒球") || Jewelry.hat(i) == "baseball")
        }
        guard i.accKind == .jewelry else { return false }
        let s = Jewelry.sub(i)
        let m = Jewelry.metal(i)
        if type.contains("戒指") {
            guard Jewelry.isRingSub(s) else { return false }
            if type.contains("素圈") && s != "ring_plain" { return false }
        }
        if type.contains("耳") {
            guard Jewelry.isEarSub(s) else { return false }
            if type.contains("耳钉") && s != "ear_stud" { return false }
            if type.contains("长线条") && s != "ear_long" { return false }
        }
        if type.contains("项链") || type.hasSuffix("链") {
            guard Jewelry.isNecklaceSub(s) else { return false }
            if type.contains("细") && s != "chain_fine" { return false }
            if type.contains("吊坠") && s != "pendant" { return false }
        }
        if type.contains("珍珠") && m != "pearl" { return false }
        if type.contains("银") && m != "silver" && m != "platinum" { return false }
        if type.contains("金色") && m != "gold" && m != "rose" && m != "brass" { return false }
        if type.contains("几何") && !Jewelry.isGeometric(i) { return false }
        return true
    }

    static func metalNote(_ picked: [Item], skin: String) -> String? {
        let metals = picked.filter { $0.accKind == .jewelry }.compactMap(Jewelry.metal)
        if skin == "warm", metals.contains(where: { ["gold", "rose", "brass"].contains($0) }) {
            return "为你优先匹配了金色饰品，这能更好地提亮你的肤色。"
        }
        if skin == "cool", metals.contains(where: { ["silver", "platinum", "pearl"].contains($0) }) {
            return "为你优先匹配了银色饰品，这能更好地提亮你的肤色。"
        }
        return nil
    }

    /// 锚点贴士第一句。
    static func technique(_ anchor: InspirationAnchor?) -> String? {
        guard let tips = anchor?.tips, !tips.isEmpty else { return nil }
        let first = tips.split(whereSeparator: { "。；;！\n".contains($0) }).first.map(String.init)?
            .trimmingCharacters(in: .whitespaces)
        return (first?.isEmpty == false) ? first : nil
    }

    /// 本地兜底检查：禁止“必须戴/必须配”，以及衣橱里没有的单品名。
    static let mustWords = ["必须戴", "必须配", "一定要戴", "一定要配", "必须搭"]
    static func sanitize(_ text: String?, wardrobe: [Item] = [], anchorItems: String? = nil, fallback: String) -> String {
        guard let text, !text.isEmpty else { return fallback }
        if mustWords.contains(where: text.contains) { return fallback }
        if let raw = anchorItems {
            let names = wardrobe.map(\.name)
            let anchorWords = raw.split(whereSeparator: { "、，,+/ ".contains($0) }).map(String.init).filter { $0.count >= 3 }
            for w in anchorWords where text.contains(w) && !names.contains(where: { $0.contains(w) || w.contains($0) }) {
                return fallback
            }
        }
        return text
    }
}

extension Jewelry {
    nonisolated static func isRingSub(_ s: String?) -> Bool { s == "ring_plain" || s == "ring_bold" }
}

// MARK: - 袜类建议（不入库）

nonisolated enum SockAdvisor {
    static func lab(_ i: Item) -> LabColor { ColorScience.lab(hex: i.color) }
    static func chroma(_ i: Item) -> Double { let l = lab(i); return (l.a * l.a + l.b * l.b).squareRoot() }

    static func isShortBottom(_ i: Item) -> Bool {
        let t = ItemAttrs.text(i)
        if i.length == "short" { return true }
        if ItemAttrs.isShorts(i) { return true }
        return ["短裙", "迷你", "短裤"].contains(where: t.contains) || (i.tags.contains("short") && (Stylist.isSkirt(i) || i.isOnePiece))
    }
    static func isSneaker(_ i: Item) -> Bool {
        i.tags.contains("sneakers") || ["运动鞋", "帆布鞋", "跑鞋", "球鞋", "板鞋", "小白鞋"].contains(where: i.name.contains)
    }

    static func advise(items: [Item], occasion: Occasion, male: Bool, warmest: Int?, sporty: Bool = false) -> String? {
        guard let shoes = items.first(where: { $0.slot == .shoes }) else { return nil }
        let bottom = items.first { $0.isOnePiece } ?? items.first { $0.slot == .bottom }
        let formal = [.interview, .business, .client, .wedding].contains(occasion)
        let casualish = occasion == .casual || occasion == .date || sporty
        func alternate(_ item: Item?, _ suggestion: String) -> String {
            guard let item, ColorScience.isValidHex(item.color), ColorScience.isValidHex(shoes.color),
                  item.color.lowercased() != shoes.color.lowercased() else { return "。" }
            return "；备选" + suggestion + "。"
        }
        if let b = bottom, ItemAttrs.isPants(b), ItemAttrs.resolve(b).legLength == "cropped" {
            if let warmest, warmest > 12 {
                return "九分裤配鞋同色隐形船袜，露出脚踝；备选鞋同色低帮短袜。"
            }
            return "九分裤配鞋同色中筒袜，盖住脚踝；备选裤同色及膝袜。"
        }
        if let b = bottom, isShortBottom(b), let w = warmest {
            if !male {
                if w <= 12 { return "短款下装配鞋同色连裤厚打底袜，减少露肤" + alternate(b, "下装同色连裤厚打底袜") }
                if w <= 22 {
                    return formal ? "正式场合配裸色丝袜（连裤）；备选透肤黑丝（连裤）。"
                        : "短款下装配透肤黑丝（连裤）；备选裸色丝袜（连裤）。"
                }
            }
            if casualish && w > 12 { return "短款下装配鞋同色中筒袜" + alternate(b, "下装同色中筒袜") }
        }
        let garments = items.filter { [.top, .bottom, .outer].contains($0.slot) || $0.isOnePiece }
        let plain = !garments.isEmpty && garments.allSatisfy { ColorScience.isValidHex($0.color) && chroma($0) < 15 }
        if plain && (occasion == .casual || occasion == .date) {
            if let bag = items.first(where: { $0.slot == .bag && chroma($0) >= 15 }) {
                return "素色衣服配与包同色的中筒袜" + alternate(bag, "鞋同色中筒袜")
            }
            return "素色搭配用彩色袜点缀，首选酒红中筒袜；备选克莱因蓝中筒袜。"
        }
        if isSneaker(shoes), casualish,
           let ref = items.first(where: { $0.slot == .top }) ?? items.first(where: { $0.slot == .bag }) {
            let label = ref.slot == .top ? "上衣" : "包"
            return "运动鞋配与\(label)同色的中筒袜" + alternate(ref, "鞋同色中筒袜")
        }
        let shoeL = lab(shoes).l
        if let b = bottom, !isShortBottom(b), lab(b).l < 35, shoeL < 35 {
            return "深色下装配深色鞋，首选深灰中筒袜；备选黑色中筒袜。"
        }
        if shoeL > 75 { return "浅色鞋配白色中筒袜；备选米色中筒袜。" }
        return "建议穿鞋同色中筒袜" + alternate(bottom, "下装同色中筒袜")
    }
}

// MARK: - 风格元素（无专属锚点兜底）

nonisolated enum StyleElements {
    static func lab(_ i: Item) -> LabColor { ColorScience.lab(hex: i.color) }
    static func chroma(_ i: Item) -> Double { let l = lab(i); return (l.a * l.a + l.b * l.b).squareRoot() }
    static func words(_ i: Item) -> String { ItemAttrs.text(i) + i.colorName }

    static func isBrown(_ i: Item) -> Bool {
        if ["咖", "棕", "驼", "焦糖", "巧克力"].contains(where: i.colorName.contains) { return true }
        let l = lab(i)
        return l.l > 20 && l.l < 62 && l.a > 4 && l.b > 12 && l.b > l.a
    }
    static func isNeutral(_ i: Item) -> Bool { chroma(i) < 10 }
    static func isPlain(_ i: Item) -> Bool { !["印花", "图案", "条纹", "格", "波点", "刺绣", "logo", "字母"].contains(where: words(i).contains) }

    /// 各风格的标志元素：(显示名, 判断)
    static func table(_ group: String) -> [(String, (Item) -> Bool)] {
        switch group {
        case "复古": return [
            ("咖色", isBrown),
            ("酒红", { words($0).contains("酒红") || words($0).contains("勃艮第") }),
            ("波点", { words($0).contains("波点") }),
            ("格纹", { words($0).contains("格") }),
            ("灯芯绒", { words($0).contains("灯芯绒") }),
            ("百褶", { words($0).contains("百褶") }),
            ("乐福鞋", { $0.slot == .shoes && words($0).contains("乐福") }),
        ]
        case "温柔": return [
            ("米白", { ["米白", "奶茶", "米色", "杏", "奶白"].contains(where: $0.colorName.contains) }),
            ("针织", { $0.slot != .acc && (Warmth.isSweater($0) || words($0).contains("针织")) }),
            ("缎面", { words($0).contains("缎") }),
            ("珍珠", { words($0).contains("珍珠") }),
        ]
        case "干练": return [
            ("挺括衬衫", { Stylist.isShirt($0) && ItemAttrs.resolve($0).structure == "crisp" }),
            ("西装", { words($0).contains("西装") }),
            ("尖头鞋", { $0.slot == .shoes && words($0).contains("尖头") }),
            ("黑白灰", { $0.slot != .acc && $0.slot != .bag && isNeutral($0) }),
        ]
        case "慵懒": return [
            ("宽松", { $0.slot != .shoes && ItemAttrs.resolve($0).fit == "loose" }),
            ("针织开衫", { Warmth.isCardigan($0) }),
            ("水洗牛仔", { words($0).contains("水洗") || words($0).contains("牛仔") }),
            ("大地色", { isBrown($0) || ["卡其", "燕麦", "沙色", "大地"].contains(where: $0.colorName.contains) }),
        ]
        case "极简": return [
            ("纯色", { $0.slot != .acc && isPlain($0) && chroma($0) < 25 }),
            ("黑白灰米", { $0.slot != .acc && $0.slot != .bag && (isNeutral($0) || $0.colorName.contains("米")) }),
        ]
        default: return []
        }
    }

    /// 12-13 三改：风格下拉换成标签后，标签按大类词表找回大类（休闲→慵懒、学院→复古），地域标签没有元素表。
    static func families(forTag tag: String) -> [String] {
        if InspirationAnchor.styleFamilies.contains(tag) { return [tag] }
        return InspirationAnchor.styleFamilies.filter { (InspirationAnchor.familyWords[$0] ?? []).contains(tag) }
    }
    static func elements(_ group: String) -> [(String, (Item) -> Bool)] {
        families(forTag: group).flatMap { table($0) }
    }

    static func has(_ i: Item, _ group: String) -> Bool { elements(group).contains { $0.1(i) } }
    static func used(_ items: [Item], _ group: String) -> [String] {
        elements(group).filter { e in items.contains(where: e.1) }.map(\.0)
    }

    static func suggestion(_ group: String) -> String {
        switch families(forTag: group).first ?? group {
        case "复古": "咖色针织或格纹西装"
        case "温柔": "米白针织或缎面衬衫"
        case "干练": "挺括白衬衫或西装外套"
        case "慵懒": "针织开衫或水洗牛仔"
        default: "纯色基础款"
        }
    }

    static func keep(_ o: Occasion) -> String {
        switch o {
        case .interview, .business, .client: "正式感"
        case .commute: "通勤的得体"
        case .date, .party: "约会的氛围"
        case .wedding: "婚礼的得体"
        case .casual: "休闲的舒适"
        }
    }

    static func note(group: String, occasion: Occasion, occasionText: String? = nil, used: [String], wardrobeHas: Bool) -> String {
        let purpose = occasionText ?? occasion.rawValue
        // 12-13：场合名本身以“装”结尾（商务正装）时不再重复，免得写成“商务正装装”。
        let head = "今天没有找到完全匹配的\(group)\(purpose)" + (purpose.hasSuffix("装") ? "" : "装")
        if let first = used.first {
            return "\(head)，但我为你保留了\(keep(occasion))，并加入了\(group)的【\(first)】元素。"
        }
        // 地域标签（日系、意式…）没有元素表：不编造缺件建议。
        if elements(group).isEmpty { return "\(head)，我保留了\(keep(occasion))。" }
        if !wardrobeHas {
            return "\(head)，我保留了\(keep(occasion))。衣橱里还没有\(group)元素的单品，添置一件\(suggestion(group))就能穿出来。"
        }
        return "\(head)，我保留了\(keep(occasion))，\(group)元素这次没能搭进去。"
    }
}
