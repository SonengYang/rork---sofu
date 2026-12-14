import Foundation

/// Taste coordinates: tagging, learning from signals, matching and plain-language description.
/// Everything here runs on the phone; the result is never shown as a style label.
enum TasteEngine {
    static let scalarKeys = ["silhouette", "formality", "ornament", "energy"]
    static let catKeys = ["color", "texture", "culture", "era"]

    // MARK: Signals (weights)

    static let swapIn = 1.0
    static let notMyStyle = -0.8
    static let wore = 0.45
    static let journal = 0.4
    static let wish = 0.3
    static let pick = 1.0

    // MARK: Tagging

    /// AI tag when present, otherwise inferred from name, colour, fit and formality.
    nonisolated static func tag(_ item: Item) -> ItemTaste {
        if let t = item.taste { return t }
        let n = item.name
        func has(_ words: [String]) -> Bool { words.contains { n.contains($0) } }

        let color: String
        if item.isAccent { color = "bright" }
        else if has(["黑", "白", "灰", "藏青", "炭"]) { color = "achromatic" }
        else if has(["驼", "棕", "米", "燕麦", "卡其", "橄榄", "咖", "裸", "奶"]) || item.tone == .warm { color = "earth" }
        else { color = "soft" }

        let texture: String
        if has(["冲锋", "尼龙", "机能", "防风", "速干", "抓绒"]) { texture = "tech" }
        else if has(["做旧", "水洗", "破洞"]) { texture = "worn" }
        else if has(["针织", "棉", "麻", "牛仔", "开衫", "卫衣"]) { texture = "natural" }
        else if has(["真丝", "羊绒", "西装", "西裤", "大衣", "乐福", "皮"]) || item.formality >= 4 { texture = "refined" }
        else { texture = "natural" }

        let culture: String
        if has(["盘扣", "新中式", "中式", "马面", "旗袍"]) { culture = "chinese" }
        else if has(["卫衣", "工装", "板鞋", "oversize", "棒球", "运动"]) || item.tags.contains("hoodie") { culture = "street" }
        else if has(["针织", "开衫", "半裙", "直筒"]) { culture = "eastasian" }
        else { culture = "western" }

        let era: String
        if has(["复古", "vintage", "格纹"]) { era = "vintage" }
        else if has(["低腰", "辣妹", "亮片", "千禧"]) { era = "y2k" }
        else if has(["西装", "风衣", "乐福", "大衣", "衬衫", "西裤", "托特"]) { era = "classic" }
        else { era = "contemporary" }

        let silhouette: Double = switch item.fit {
        case "slim": -0.6
        case "loose": 0.6
        default: has(["宽", "oversize", "阔腿", "褶裤"]) ? 0.4 : (has(["修身", "紧身", "细针织"]) ? -0.4 : 0)
        }

        let ornament: Double = has(["印花", "刺绣", "蕾丝", "褶边", "亮片", "碎花", "蝴蝶结"]) ? 0.6 : (item.isAccent ? 0 : -0.4)
        let energy: Double
        if has(["裙", "真丝", "蕾丝", "开衫", "低跟", "碎花"]) || item.tags.contains("stiletto") { energy = -0.5 }
        else if has(["西装", "靴", "皮夹克", "工装", "冲锋", "黑色长"]) || item.tags.contains("boots") { energy = 0.5 }
        else { energy = 0 }

        return ItemTaste(silhouette: silhouette, formality: Double(item.formality - 3) / 2, ornament: ornament,
                         energy: energy, color: color, texture: texture, culture: culture, era: era)
    }

    static func scalar(_ t: ItemTaste, _ key: String) -> Double {
        switch key {
        case "silhouette": t.silhouette
        case "formality": t.formality
        case "ornament": t.ornament
        default: t.energy
        }
    }

    static func cat(_ t: ItemTaste, _ key: String) -> String {
        switch key {
        case "color": t.color
        case "texture": t.texture
        case "culture": t.culture
        default: t.era
        }
    }

    // MARK: Learning

    static func learn(_ profile: inout TasteProfile, from taste: ItemTaste, weight: Double) {
        let lr = 0.18 * abs(weight)
        for key in scalarKeys {
            let p = profile.scalars[key] ?? 0
            let t = scalar(taste, key)
            let next = weight >= 0 ? p + lr * (t - p) : p - lr * 0.5 * (t - p)
            profile.scalars[key] = min(1, max(-1, next))
        }
        for key in catKeys {
            var w = profile.cats[key] ?? [:]
            let c = cat(taste, key)
            w[c] = max(0, (w[c] ?? 0) + (weight >= 0 ? weight : weight * 0.6))
            profile.cats[key] = w
        }
        profile.signals += abs(weight)
    }

    static func learn(_ profile: inout TasteProfile, items: [Item], weight: Double) {
        for item in items where item.slot != .acc || item.taste != nil {
            learn(&profile, from: tag(item), weight: weight)
        }
    }

    // MARK: Matching

    static func confidence(_ profile: TasteProfile) -> Double { min(1, profile.signals / 10) }

    /// 0…1, how close one item is to the learned taste.
    static func match(_ profile: TasteProfile, _ taste: ItemTaste) -> Double {
        var total = 0.0
        for key in scalarKeys {
            let p = profile.scalars[key] ?? 0
            total += 1 - abs(p - scalar(taste, key)) / 2
        }
        for key in catKeys {
            let w = profile.cats[key] ?? [:]
            let top = w.values.max() ?? 0
            total += top > 0 ? (w[cat(taste, key)] ?? 0) / top : 0.5
        }
        return total / Double(scalarKeys.count + catKeys.count)
    }

    static func match(_ profile: TasteProfile, outfit: [Item]) -> Double {
        let parts = outfit.filter { $0.slot != .acc }
        guard !parts.isEmpty else { return 0.5 }
        return parts.reduce(0) { $0 + match(profile, tag($1)) } / Double(parts.count)
    }

    // MARK: Profile seeded from the wardrobe

    /// Learned taste blended over the wardrobe's own average, so a new user still gets a sensible read.
    static func effective(_ learned: TasteProfile, items: [Item]) -> TasteProfile {
        var base = TasteProfile()
        for item in items where item.owned && item.slot != .acc {
            learn(&base, from: tag(item), weight: 0.5)
        }
        guard learned.signals > 0 else { return base }
        var out = learned
        let c = confidence(learned)
        for key in scalarKeys {
            out.scalars[key] = (learned.scalars[key] ?? 0) * c + (base.scalars[key] ?? 0) * (1 - c)
        }
        for key in catKeys {
            var w = learned.cats[key] ?? [:]
            for (k, v) in base.cats[key] ?? [:] { w[k, default: 0] += v * (1 - c) * 0.3 }
            out.cats[key] = w
        }
        return out
    }

    static func topCat(_ profile: TasteProfile, _ key: String) -> String? {
        profile.cats[key]?.max { $0.value < $1.value || ($0.value == $1.value && $0.key > $1.key) }?.key
    }

    // MARK: Plain description (never a style name)

    static func describe(_ p: TasteProfile) -> [String] {
        var lines: [String] = []
        switch topCat(p, "color") {
        case "achromatic": lines.append("颜色多落在黑、白、灰和藏青之间")
        case "earth": lines.append("颜色偏驼、棕、米这类暖调大地色")
        case "soft": lines.append("喜欢低饱和、带一点灰的柔和颜色")
        case "bright": lines.append("愿意让一件亮色当主角")
        default: break
        }
        let s = p.scalars["silhouette"] ?? 0
        if s > 0.25 { lines.append("版型偏宽松，衣服和身体之间留着空气") }
        else if s < -0.25 { lines.append("版型偏合身，线条利落") }
        else { lines.append("版型不松不紧，合身为主") }
        switch topCat(p, "texture") {
        case "refined": lines.append("面料偏挺括细腻，羊毛、精纺比较多")
        case "natural": lines.append("偏爱棉、麻、针织这类摸起来软的面料")
        case "worn": lines.append("喜欢有水洗、做旧感的面料")
        case "tech": lines.append("偏好功能面料，好打理、扛天气")
        default: break
        }
        let o = p.scalars["ornament"] ?? 0
        if o < -0.25 { lines.append("几乎不要装饰，靠剪裁和颜色说话") }
        else if o > 0.25 { lines.append("喜欢印花、褶皱、刺绣这类细节") }
        let f = p.scalars["formality"] ?? 0
        if f > 0.3 { lines.append("日常也穿得偏正式") }
        else if f < -0.3 { lines.append("日常以舒服、好活动为先") }
        return Array(lines.prefix(4))
    }

    /// A compact text profile for the AI curator (coordinates, no labels shown to the user).
    static func promptSummary(_ p: TasteProfile) -> String {
        let scalars = scalarKeys.map { "\($0)=\(String(format: "%.2f", p.scalars[$0] ?? 0))" }.joined(separator: ", ")
        let cats = catKeys.compactMap { k in topCat(p, k).map { "\(k)=\($0)" } }.joined(separator: ", ")
        return "\(scalars); \(cats); 信心 \(String(format: "%.2f", confidence(p)))"
    }

    // MARK: Onboarding picks (images carry no style names)

    struct Pick: Identifiable {
        let id: String
        let img: String
        let caption: String
        let taste: ItemTaste
    }

    static let picks: [Pick] = [
        Pick(id: "mono", img: "pick_mono", caption: "黑白、利落的西装线条",
             taste: ItemTaste(silhouette: -0.4, formality: 0.6, ornament: -0.8, energy: 0.4, color: "achromatic", texture: "refined", culture: "western", era: "contemporary")),
        Pick(id: "earth", img: "pick_earth", caption: "大地色针织，松一点",
             taste: ItemTaste(silhouette: 0.3, formality: 0, ornament: -0.5, energy: -0.1, color: "earth", texture: "natural", culture: "eastasian", era: "contemporary")),
        Pick(id: "street", img: "pick_street", caption: "宽大卫衣配板鞋",
             taste: ItemTaste(silhouette: 0.9, formality: -0.9, ornament: 0, energy: 0.5, color: "achromatic", texture: "natural", culture: "street", era: "contemporary")),
        Pick(id: "soft", img: "pick_soft", caption: "碎花长裙，线条柔和",
             taste: ItemTaste(silhouette: 0.2, formality: -0.1, ornament: 0.7, energy: -0.8, color: "soft", texture: "natural", culture: "western", era: "vintage")),
        Pick(id: "tech", img: "pick_tech", caption: "功能外套，能走能扛",
             taste: ItemTaste(silhouette: 0.3, formality: -0.7, ornament: -0.3, energy: 0.6, color: "earth", texture: "tech", culture: "street", era: "contemporary")),
        Pick(id: "chinese", img: "pick_chinese", caption: "棉麻盘扣，宽松安静",
             taste: ItemTaste(silhouette: 0.5, formality: 0.1, ornament: 0.2, energy: -0.3, color: "soft", texture: "natural", culture: "chinese", era: "classic")),
        Pick(id: "y2k", img: "pick_y2k", caption: "短上衣、喇叭裤、亮色小包",
             taste: ItemTaste(silhouette: -0.2, formality: -0.8, ornament: 0.6, energy: 0, color: "bright", texture: "worn", culture: "street", era: "y2k")),
        Pick(id: "suit", img: "pick_suit", caption: "合身西装，皮带和鞋同色",
             taste: ItemTaste(silhouette: -0.3, formality: 1, ornament: -0.6, energy: 0.7, color: "achromatic", texture: "refined", culture: "western", era: "classic")),
    ]
}
