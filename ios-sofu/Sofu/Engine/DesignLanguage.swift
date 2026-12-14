import Foundation

/// 8.2: the art-style design language. Four parameters describe how a look reads: its lines,
/// how much is going on, the colour strategy and the material tendency. It never adds a radar
/// axis and never acts as a hard rule: it only feeds 15% of the style dimension and the
/// "本套灵感" line under the radar. Material is read only from the fabric field (recognised or
/// typed by the user), never guessed from a photo.
nonisolated enum DesignLanguage {
    // MARK: Parameters

    enum Group: String, CaseIterable, Sendable {
        case form, density, color, material
        var keys: [String] {
            switch self {
            case .form: ["linear", "curved", "geometric", "organic"]
            case .density: ["minimal", "moderate", "maximal"]
            case .color: ["monochrome", "analogous", "contrast", "high_saturation", "low_saturation"]
            case .material: ["structured", "drapey", "glossy", "matte", "natural", "synthetic"]
            }
        }
        /// Share of the design-language match.
        var weight: Double {
            switch self {
            case .form: 0.3
            case .density: 0.25
            case .color: 0.25
            case .material: 0.2
            }
        }
    }

    /// One distribution per group, e.g. form → [linear: 0.7, curved: 0.3].
    typealias Profile = [Group: [String: Double]]

    static let formWord = ["linear": "利落直线", "curved": "柔和曲线", "geometric": "几何块面", "organic": "自然随性"]
    static let densityWord = ["minimal": "极简", "moderate": "适度", "maximal": "丰富"]
    static let colorWord = ["monochrome": "同色深浅", "analogous": "邻近色", "contrast": "明暗对比",
                            "high_saturation": "高饱和", "low_saturation": "低饱和"]
    static let materialWord = ["structured": "挺括", "drapey": "垂坠", "glossy": "光泽", "matte": "哑光",
                               "natural": "天然质感", "synthetic": "功能面料"]

    // MARK: Styles

    struct Style: Identifiable, Sendable {
        let id: String
        let name: String
        let form: [String]
        let density: [String]
        let color: [String]
        let material: [String]
        /// Shown only under "更多风格".
        var more = false
        /// 超现实: an easter egg, never in the daily flow unless chosen.
        var easterEgg = false
        let line: String

        var profile: Profile {
            DesignLanguage.profile(form: form, density: density, color: color, material: material)
        }
    }

    /// Layer one: art movements (pick up to 3).
    static let styles: [Style] = [
        Style(id: "minimal", name: "极简", form: ["linear"], density: ["minimal"], color: ["monochrome", "low_saturation"],
              material: ["structured", "matte"], line: "干净的线条，少即是多"),
        Style(id: "romantic", name: "浪漫", form: ["curved"], density: ["moderate"], color: ["analogous", "low_saturation"],
              material: ["drapey", "glossy"], line: "柔和曲线，低饱和的暖"),
        Style(id: "gothic", name: "哥特", form: ["linear", "geometric"], density: ["moderate"], color: ["contrast"],
              material: ["structured", "glossy"], line: "暗色对比，利落有力"),
        Style(id: "baroque", name: "巴洛克", form: ["curved", "geometric"], density: ["maximal"], color: ["high_saturation", "contrast"],
              material: ["glossy", "drapey"], line: "浓郁华丽，黑金与暖色"),
        Style(id: "pop", name: "波普", form: ["geometric"], density: ["maximal"], color: ["high_saturation", "contrast"],
              material: ["matte"], line: "大胆撞色，图形感强"),
        Style(id: "op", name: "欧普", form: ["geometric"], density: ["moderate"], color: ["contrast"],
              material: ["matte"], line: "黑白几何，视觉节奏"),
        Style(id: "rococo", name: "洛可可", form: ["curved"], density: ["maximal"], color: ["low_saturation", "analogous"],
              material: ["drapey", "glossy"], more: true, line: "粉彩柔和，细节丰富"),
        Style(id: "surreal", name: "超现实", form: ["organic"], density: ["maximal"], color: ["contrast"],
              material: ["glossy", "synthetic"], more: true, easterEgg: true, line: "出人意料的组合，只在你选了它时出现"),
    ]

    /// Layer two: today's trends, added on top of today's intent.
    static let trends: [Style] = [
        Style(id: "poetcore", name: "Poetcore", form: ["curved", "linear"], density: ["moderate"], color: ["low_saturation", "analogous"],
              material: ["natural", "drapey"], line: "低饱和暖棕，书卷气"),
        Style(id: "dreamcore", name: "Dreamcore", form: ["curved", "organic"], density: ["moderate"], color: ["low_saturation"],
              material: ["drapey"], line: "粉彩朦胧，柔软"),
        Style(id: "khaki", name: "Khaki Coded", form: ["linear"], density: ["moderate"], color: ["monochrome"],
              material: ["natural", "structured"], line: "大地色同色系"),
        Style(id: "brooched", name: "Brooched", form: [], density: [], color: [], material: [], line: "胸针、别针点睛"),
    ]

    /// Layer three: today's intent.
    struct Intent: Identifiable, Sendable {
        let id: String
        let name: String
        let profile: Profile
    }

    static let intents: [Intent] = [
        Intent(id: "crisp", name: "利落", profile: profile(form: ["linear"], density: ["minimal"], color: [], material: ["structured"])),
        Intent(id: "soft", name: "柔软", profile: profile(form: ["curved"], density: ["moderate"], color: [], material: ["drapey"])),
        Intent(id: "presence", name: "有存在感", profile: profile(form: [], density: ["maximal"], color: ["contrast", "high_saturation"], material: [])),
        Intent(id: "playful", name: "一点趣味", profile: profile(form: ["organic", "geometric"], density: ["moderate", "maximal"], color: [], material: [])),
        Intent(id: "calm", name: "沉静", profile: profile(form: [], density: ["minimal"], color: ["low_saturation", "monochrome"], material: [])),
        Intent(id: "soothed", name: "被安抚", profile: profile(form: ["curved", "organic"], density: [], color: [], material: ["drapey", "natural"])),
    ]

    /// What the stylist learns from the art movements, next to the magazines and bloggers.
    /// 8.2: rewritten from museum and scholarly sources (read Dec 2026), not our own invention:
    /// - Minimalism: The Museum at FIT, "Minimalism/Maximalism" exhibitions.fitnyc.edu/minimalism-maximalism/
    /// - Romanticism: Tate art terms /romanticism; FIT Fashion History Timeline 1820–1829
    /// - Gothic: The Museum at FIT "Gothic: Dark Glamour" (2008–09, Valerie Steele; Yale University Press)
    /// - Baroque: Tate /baroque; FIT RetroSpective (Versace c.1992); The Guardian 2012-02-26 (Dolce & Gabbana AW12)
    /// - Pop: Tate /pop-art; The Met 79778 ("Souper Dress" 1966–67); FIT "Paris Refashioned" (YSL Mondrian, AW65)
    /// - Op: Tate /op-art; MoMA 79998 (Riley "Current" 1964) and exhibition 2914 ("The Responsive Eye" 1965)
    /// - Rococo: The Met Heilbrunn Timeline "euwf" and essay on Watteau
    /// - Surrealism: Tate /surrealism; FIT Fashion History Timeline "1937 Schiaparelli lobster dress"
    /// - Colour: Itten "The Art of Color" (seven contrasts); Albers "Interaction of Color" (Yale UP); Getty Bauhaus pages
    static let knowledge = """
    【艺术风格灵感库】（取自博物馆与学术文献；和杂志、博主一样是灵感来源。取它的原理、配色和线条，不复刻戏服。日常穿法：一处一眼能看出的借用，其余保持他自己的穿法）
    - 极简主义（The Museum at FIT《Minimalism/Maximalism》）：“少即是多”，纯粹克制、重功能，干净线条与廓形突出身体与衣服的关系；1990 年代 Calvin Klein、Jil Sander、Helmut Lang 用低调的面料和颜色。原理：删减使剪裁本身成为装饰。手法：全身只留一处结构性亮点（肩线、腰线、一道利落的门襟），其余哑光、无图案、同色或黑白灰。
    - 浪漫主义（Tate 艺术术语；FIT 时装史 1820–1829）：约 1780–1830 年，重个人情感与自然，和古典的克制相对；时装上是自然腰线、膨起的羊腿袖、钟形裙摆，蕾丝、荷叶边、轻薄丝棉，纱网罩在缎面上。手法：只在一个部位放“情感化的体积”（泡袖、大荷叶领、一层透纱），其余简洁，配一件日常单品（牛仔、靴）压住甜度。
    - 哥特（The Museum at FIT《Gothic: Dark Glamour》2008–09，Valerie Steele 策展，耶鲁大学出版社同名书）：源自 18 世纪 Horace Walpole 的哥特文学，意象是死亡、衰败与令人生畏的美；展中有 McQueen、Galliano for Dior、Comme des Garçons、Rick Owens。手法：黑或深色打底，只放一处维多利亚式细节（高领、蕾丝、系带、银饰），用材质层次拉开深色，是“暗色底 + 单一惊艳细节”，不是整套扮装。
    - 巴洛克（Tate；FIT 藏 Versace 约 1992；《卫报》Dolce & Gabbana 2012 秋冬“西西里巴洛克”）：17 世纪，动态、戏剧性、直接的情感冲击；时装里是金绣、蕾丝、厚丝绒、挂毯式印花。原理：戏剧性来自装饰密度。手法：只华一处——一件有绣花、织锦、丝绒或金扣的单品当焦点，其余素色现代基础款。
    - 波普艺术（Tate；大都会博物馆藏《Souper Dress》1966–67；FIT 藏 YSL 1965 秋冬“蒙德里安”裙）：取材广告、包装、漫画等大众商业文化，Hamilton 概括为“大众、年轻、机智、有魅力”；蒙德里安裙是几何色块拼接。原理：图像即信息，直给。手法：一件大色块或图形印花单品做唯一亮点，其余纯色；一身最多两个鲜色。
    - 欧普艺术（Tate；MoMA 藏 Bridget Riley《Current》1964，1965 年 MoMA《The Responsive Eye》确立其名）：用纯几何形式制造光学效果，依托色彩理论与知觉心理学；黑白高对比与重复节奏产生振动感。手法：黑白条纹、波纹、棋盘只穿一处（一件针织或半裙），其余全素；全身满印会晃眼。
    - 洛可可（大都会博物馆 Heilbrunn 艺术史时间线；华托专文）：从巴洛克的宏大戏剧转为“高度装饰却亲密、极致精细优雅”，名字来自岩石与贝壳纹饰；华托把鲁本斯和威尼斯画派的色彩柔化成精美的粉彩，气质是“精致的脆弱感”。手法：一件粉彩（浅粉、雾蓝、奶油）配奶白和灰，小尺度的细褶、小荷叶、珍珠点在领口袖口，不大面积堆砂。
    - 超现实主义（Tate；FIT 时装史《1937 Schiaparelli 龙虾裙》）：Breton 1924 年宣言定义为“纯粹心理自动主义”，崇尚梦境与无意识；Schiaparelli 与 Dalí 把手绘龙虾印在米白欧根纱上，形制仍是优雅的斜裁长裙。原理：理性形制与不合逻辑的图像形成反差。手法：整套正常优雅，只放一处让人多看一秒的图案或配饰。只在他的衣橱里已经有这样一件时用。
    - 色彩理论基础：Itten《色彩艺术》的七种对比（色相、明暗、冷暖、补色、同时、纯度、面积）——配色先定一对主对比（如冷暖或明暗），其余颜色做缓冲；Albers《色彩的互动》的“色彩相对论”——同一个颜色会随邻色、面积、位置改变明度和冷暖，所以判断一件的颜色要放在整套和靠近脸的位置里看。
    - 借用风格时先看衣橱有什么：衣橱接近哪个风格就用哪个，勉强的放下；两个风格也能取中间（极简的骨架 + 浪漫的一件单品）。当季趋势见下面的“当季趋势报告”，每周自动更新。
    """

    static func style(_ id: String) -> Style? { (styles + trends).first { $0.id == id } }
    static func intent(_ id: String?) -> Intent? { intents.first { $0.id == id } }

    /// Even split over the listed values; a group with nothing listed is left out.
    static func profile(form: [String], density: [String], color: [String], material: [String]) -> Profile {
        var p: Profile = [:]
        for (g, list) in [(Group.form, form), (.density, density), (.color, color), (.material, material)] where !list.isEmpty {
            p[g] = Dictionary(uniqueKeysWithValues: list.map { ($0, 1.0 / Double(list.count)) })
        }
        return p
    }

    // MARK: Preferences

    /// The preferred-parameter vector: from chosen styles, then nudged by "风格不对" feedback.
    static func initial(styles ids: [String]) -> [String: Double] {
        let chosen = ids.compactMap(style).filter { !$0.form.isEmpty }
        var flat: [String: Double] = [:]
        for g in Group.allCases {
            var dist = Dictionary(uniqueKeysWithValues: g.keys.map { ($0, 0.0) })
            let lists = chosen.compactMap { $0.profile[g] }
            for k in g.keys {
                let mean = lists.isEmpty ? 1.0 / Double(g.keys.count) : lists.map { $0[k] ?? 0 }.reduce(0, +) / Double(lists.count)
                // A little of everything, so nothing is ever ruled out.
                dist[k] = 0.85 * mean + 0.15 / Double(g.keys.count)
            }
            for (k, v) in dist { flat["\(g.rawValue).\(k)"] = v }
        }
        return flat
    }

    static func unflatten(_ flat: [String: Double]) -> Profile {
        var p: Profile = [:]
        for g in Group.allCases {
            var dist: [String: Double] = [:]
            for k in g.keys { if let v = flat["\(g.rawValue).\(k)"] { dist[k] = v } }
            let sum = dist.values.reduce(0, +)
            if sum > 0 { p[g] = dist.mapValues { $0 / sum } }
        }
        return p
    }

    /// "风格不对" follow-up answers.
    enum Feedback: String, CaseIterable, Identifiable, Sendable {
        case tooBusy = "太繁复"
        case tooPlain = "太素"
        case tooFormal = "太正式"
        case tooCasual = "太随意"
        var id: String { rawValue }
    }

    /// Each answer moves the vector 8% (inside the 5–10% the spec allows); it adds up over time,
    /// so one answer never flips a preference.
    static func adjust(_ flat: [String: Double], _ fb: Feedback) -> [String: Double] {
        var out = flat
        let step = 0.08
        func move(_ g: Group, to: [String], from: [String]) {
            var dist = Dictionary(uniqueKeysWithValues: g.keys.map { ($0, out["\(g.rawValue).\($0)"] ?? 1.0 / Double(g.keys.count)) })
            let take = from.reduce(0.0) { acc, k in
                let t = min(dist[k] ?? 0, step / Double(from.count))
                dist[k] = (dist[k] ?? 0) - t
                return acc + t
            }
            for k in to { dist[k] = (dist[k] ?? 0) + take / Double(to.count) }
            for (k, v) in dist { out["\(g.rawValue).\(k)"] = max(0.01, v) }
        }
        switch fb {
        case .tooBusy:
            move(.density, to: ["minimal"], from: ["maximal"])
            move(.color, to: ["monochrome", "low_saturation"], from: ["high_saturation", "contrast"])
        case .tooPlain:
            move(.density, to: ["moderate", "maximal"], from: ["minimal"])
            move(.color, to: ["contrast", "analogous"], from: ["monochrome"])
        case .tooFormal:
            move(.form, to: ["curved", "organic"], from: ["linear", "geometric"])
            move(.material, to: ["natural", "drapey"], from: ["structured", "glossy"])
        case .tooCasual:
            move(.form, to: ["linear"], from: ["organic", "curved"])
            move(.material, to: ["structured"], from: ["synthetic", "natural"])
        }
        return out
    }

    /// Today's intent and trend tags layered over the saved vector (for today only).
    static func effective(_ flat: [String: Double]?, intent: String?, trends: [String]) -> Profile? {
        let overlays = ([Self.intent(intent)?.profile] + trends.compactMap { style($0) }.filter { !$0.form.isEmpty }.map { Optional($0.profile) }).compactMap { $0 }
        guard flat != nil || !overlays.isEmpty else { return nil }
        let base = unflatten(flat ?? initial(styles: []))
        guard !overlays.isEmpty else { return base }
        var out: Profile = [:]
        for g in Group.allCases {
            let b = base[g] ?? Dictionary(uniqueKeysWithValues: g.keys.map { ($0, 1.0 / Double(g.keys.count)) })
            let lays = overlays.compactMap { $0[g] }
            guard !lays.isEmpty else { out[g] = b; continue }
            var dist: [String: Double] = [:]
            for k in g.keys {
                let lay = lays.map { $0[k] ?? 0 }.reduce(0, +) / Double(lays.count)
                dist[k] = 0.6 * (b[k] ?? 0) + 0.4 * lay
            }
            out[g] = dist
        }
        return out
    }

    // MARK: Reading an outfit

    private static func has(_ item: Item, _ words: [String]) -> Bool {
        let text = item.name + " " + (item.styleName ?? "")
        return words.contains { text.contains($0) }
    }

    /// The outfit as four distributions. A group with nothing to go on is left out
    /// (material when no piece has a fabric).
    static func read(_ outfit: [Item]) -> Profile {
        let clothes = outfit.filter { [.top, .bottom, .outer].contains($0.slot) }
        var p: Profile = [:]

        // Lines
        var form = ["linear": 0.0, "curved": 0.0, "geometric": 0.0, "organic": 0.0]
        for i in clothes + outfit.filter({ $0.slot == .shoes }) {
            let w = i.slot == .shoes ? 0.4 : 1.0
            if has(i, ["印花", "扎染", "不规则", "流苏", "毛绒", "碎花", "褶皱", "抽褶"]) { form["organic", default: 0] += w }
            else if has(i, ["格纹", "格子", "条纹", "几何", "拼色", "拼接", "方领", "千鸟", "棋盘"]) { form["geometric", default: 0] += w }
            else if has(i, ["荷叶", "泡泡", "A字", "A 字", "伞", "灯笼", "茧", "蝴蝶结", "雪纺", "褶", "大摆", "圆领开衫"])
                        || i.fit == "loose" || ["芭蕾", "玛丽珍", "猫跟"].contains(where: i.name.contains) { form["curved", default: 0] += w }
            else if i.fit == "slim" || has(i, ["西装", "衬衫", "西裤", "直筒", "风衣", "大衣", "铅笔", "牛津", "德比", "乐福", "切尔西"]) { form["linear", default: 0] += w }
            else { form["linear", default: 0] += w * 0.5; form["curved", default: 0] += w * 0.5 }
        }
        if let n = normalized(form) { p[.form] = n }

        // How much is going on
        let accs = outfit.filter { $0.slot == .acc }.count
        let patterns = clothes.filter { ($0.color2 ?? "").isEmpty == false }.count
        let accents = outfit.filter(\.isAccent).count
        let layers = max(0, clothes.count - 2)
        let busy = Double(layers) + Double(accs) * 0.7 + Double(patterns) + Double(accents) * 0.8
        let density: [String: Double] = busy < 1.2 ? ["minimal": 0.8, "moderate": 0.2]
            : busy < 3.2 ? ["minimal": 0.15, "moderate": 0.7, "maximal": 0.15]
            : ["moderate": 0.25, "maximal": 0.75]
        p[.density] = density

        // Colour strategy
        let labs = clothes.map { ColorScience.lab(hex: $0.color) } + outfit.filter { $0.slot == .shoes }.map { ColorScience.lab(hex: $0.color) }
        if labs.count >= 2 {
            let chroma = labs.map(\.chroma).reduce(0, +) / Double(labs.count)
            let lRange = (labs.map(\.l).max() ?? 0) - (labs.map(\.l).min() ?? 0)
            let chromatic = labs.filter { $0.chroma > 12 }
            var hueSpread = 0.0
            for a in chromatic { for b in chromatic { hueSpread = max(hueSpread, Aesthetics.hueGap(a.hue, b.hue)) } }
            var color: [String: Double] = [:]
            if chroma > 38 { color["high_saturation", default: 0] += 1 }
            if chroma < 18 { color["low_saturation", default: 0] += 0.8 }
            if lRange > 50 || hueSpread > 120 { color["contrast", default: 0] += 1 }
            if chromatic.count >= 2 && hueSpread <= 60 { color["analogous", default: 0] += 0.8 }
            if (chromatic.count <= 1 || hueSpread <= 25) && lRange <= 50 { color["monochrome", default: 0] += 1 }
            if let n = normalized(color) { p[.color] = n }
        }

        // Material, from the fabric field only
        var material: [String: Double] = [:]
        for i in outfit where i.slot != .acc {
            guard let f = i.fabric, !f.isEmpty else { continue }
            for (k, words) in materialWords where words.contains(where: f.contains) { material[k, default: 0] += 1 }
        }
        if let n = normalized(material) { p[.material] = n }
        return p
    }

    static let materialWords: [(String, [String])] = [
        ("structured", ["毛呢", "呢", "西装面料", "牛仔", "皮革", "卡其", "斜纹", "帆布", "灯芯绒", "漆皮"]),
        ("drapey", ["真丝", "丝", "雪纺", "缎", "莫代尔", "天丝", "醋酸", "针织"]),
        ("glossy", ["缎", "漆皮", "丝绒", "亮片", "光面"]),
        ("matte", ["棉", "麻", "羊绒", "麂皮", "磨毛", "灯芯绒", "羊毛", "针织"]),
        ("natural", ["棉", "麻", "羊毛", "羊绒", "真丝", "毛呢"]),
        ("synthetic", ["涤纶", "尼龙", "锦纶", "氨纶", "聚酯", "化纤", "网面", "橡胶", "羽绒"]),
    ]

    private static func normalized(_ d: [String: Double]) -> [String: Double]? {
        let sum = d.values.reduce(0, +)
        guard sum > 0 else { return nil }
        return d.mapValues { $0 / sum }
    }

    // MARK: Matching

    /// 0…100. No preference: 70 (neutral). Agreement 90–100, partial 60–85, conflict 30–55.
    static func match(_ outfit: Profile, _ pref: Profile?) -> Double {
        guard let pref else { return 70 }
        var sum = 0.0, wsum = 0.0
        for g in Group.allCases {
            guard let o = outfit[g], let p = pref[g], let hi = p.values.max() else { continue }
            let lo = g.keys.map { p[$0] ?? 0 }.min() ?? 0
            let spread = hi - lo
            let fit = g.keys.reduce(0.0) { $0 + (o[$1] ?? 0) * (p[$1] ?? 0) }
            let s = spread > 0.001 ? (fit - lo) / spread : 0.5
            // A barely-formed preference stays close to neutral.
            let conf = min(1, spread / 0.5)
            sum += g.weight * (conf * s + (1 - conf) * 0.5)
            wsum += g.weight
        }
        guard wsum > 0 else { return 70 }
        let s = sum / wsum
        if s >= 0.66 { return 90 + min(1, (s - 0.66) / 0.34) * 10 }
        if s >= 0.36 { return 60 + (s - 0.36) / 0.30 * 25 }
        return 30 + max(0, s) / 0.36 * 25
    }

    /// Brooched: a brooch or pin +5, other small metal jewellery +3 (0…0.05 on the style dimension).
    static func broochBonus(_ outfit: [Item]) -> Double {
        let accs = outfit.filter { $0.slot == .acc }
        if accs.contains(where: { ["胸针", "别针", "领针", "徽章"].contains(where: $0.name.contains) }) { return 0.05 }
        if accs.contains(where: { $0.tags.contains("jewelry") }) { return 0.03 }
        return 0
    }

    // MARK: Explanation

    struct Explanation: Hashable, Sendable {
        /// "本套灵感：极简 · 利落直线 · 同色深浅"
        var label: String
        /// One plain sentence; nil without a preference.
        var note: String?
    }

    private static func top(_ d: [String: Double]?) -> String? { d?.max { $0.value < $1.value }?.key }

    static func explain(_ outfit: [Item], pref: Profile?, chosen: [String]) -> Explanation? {
        let o = read(outfit)
        guard let formKey = top(o[.form]) else { return nil }
        let formText = formWord[formKey] ?? ""
        let colorText = top(o[.color]).flatMap { colorWord[$0] } ?? densityWord[top(o[.density]) ?? ""] ?? ""
        // A style name only when the look is at least 70% that style; 超现实 only if the user chose it.
        let candidates = styles.filter { !$0.easterEgg || chosen.contains($0.id) }
        let best = candidates.map { ($0, match(o, $0.profile)) }.max { $0.1 < $1.1 }
        var parts: [String] = []
        if let best, best.1 >= 70 { parts.append(best.0.name) }
        parts.append(formText)
        if !colorText.isEmpty { parts.append(colorText) }
        if parts.count < 3, let d = top(o[.density]).flatMap({ densityWord[$0] }) { parts.append(d) }
        let label = "本套灵感：" + parts.joined(separator: " · ")

        guard let pref else { return Explanation(label: label, note: nil) }
        let score = match(o, pref)
        let wantForm = top(pref[.form]).flatMap { formWord[$0] } ?? formText
        let wantColor = top(pref[.color]).flatMap { colorWord[$0] } ?? colorText
        let note: String
        if score >= 86 {
            note = "和你偏爱的方向一致：\(formText)的线条，\(colorText)的配色。"
        } else if score >= 56 {
            if formText == wantForm {
                note = "线条是你喜欢的\(formText)，配色换成了\(colorText)，多一点新意。"
            } else {
                note = "保留了你喜欢的\(wantColor)，线条换成\(formText)，多一个方向。"
            }
        } else {
            note = "今天换个方向：平时你偏\(wantForm)，这套是\(formText)，当作一套新灵感试试。"
        }
        return Explanation(label: label, note: note)
    }

    /// For the stylist prompt: the soft direction, in plain words.
    static func promptLine(_ pref: Profile?, intent: String?, trends: [String], chosen: [String]) -> String {
        guard let pref else { return "无（只按前面的规则搭）" }
        var parts: [String] = []
        if !chosen.isEmpty { parts.append("他喜欢的艺术风格：" + chosen.compactMap { style($0) }.map { "\($0.name)（\($0.line)）" }.joined(separator: "、")) }
        let words = [top(pref[.form]).flatMap { formWord[$0] }, top(pref[.density]).flatMap { densityWord[$0] },
                     top(pref[.color]).flatMap { colorWord[$0] }, top(pref[.material]).flatMap { materialWord[$0] }].compactMap { $0 }
        if !words.isEmpty { parts.append("偏好的设计语言：" + words.joined(separator: "、")) }
        if let i = Self.intent(intent) { parts.append("今天想要的感觉：\(i.name)") }
        let t = trends.compactMap { style($0) }
        if !t.isEmpty { parts.append("今天的趋势标签：" + t.map { "\($0.name)（\($0.line)）" }.joined(separator: "、")) }
        return parts.joined(separator: "；")
    }
}
