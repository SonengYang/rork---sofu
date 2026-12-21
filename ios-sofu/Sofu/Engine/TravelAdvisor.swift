import Foundation

/// 12-13：出行因素（通勤方式、时长、户外停留、湿度、雨雪）进穿搭考量。
/// 只给单品加罚分（进 wornPenalty，只调排序，不越过场合和 75 分门槛），并为每套写一行“出行考量”。
nonisolated enum TravelAdvisor {
    static let modes = ["步行", "地铁公交", "开车", "骑行"]
    static let lengths = ["20分钟内", "20–60分钟", "1小时以上"]
    static let outdoors = ["基本在室内", "1–3小时", "3小时以上"]

    struct Context: Sendable {
        var mode: String?
        var length: String?
        var outdoor: String?
        var humidity: Int?
        var sky: String
        var warmest: Int

        var rain: Bool { sky.contains("雨") || sky.contains("雪") }
        var humid: Bool { (humidity ?? 0) >= 80 }
        var commuteLong: Bool { length == "20–60分钟" || length == "1小时以上" }
        var veryLong: Bool { length == "1小时以上" }
        var outdoorSome: Bool { outdoor == "1–3小时" || outdoor == "3小时以上" }
        var outdoorLong: Bool { outdoor == "3小时以上" }
        var exposed: Bool { (mode == "步行" || mode == "骑行") && commuteLong }
        /// 浅色下装和鞋容易脏
        var dirtRisk: Bool { rain || humid || exposed || outdoorSome }
        /// 浅色上衣/外套也怕脏
        var topDirtRisk: Bool { rain || outdoorLong }
        var bike: Bool { mode == "骑行" }
        var muchWalking: Bool { ((mode == "步行" || mode == "地铁公交") && veryLong) || outdoorLong }
        var muggy: Bool { (humidity ?? 0) >= 75 && warmest >= 26 }
        var isEmpty: Bool { mode == nil && length == nil && outdoor == nil && !rain && !humid && !muggy }
    }

    static func luminance(_ hex: String) -> Double {
        var s = hex.trimmingCharacters(in: .whitespaces)
        if s.hasPrefix("#") { s.removeFirst() }
        guard s.count >= 6, let v = UInt32(s.prefix(6), radix: 16) else { return 0.5 }
        let r = Double((v >> 16) & 0xFF) / 255, g = Double((v >> 8) & 0xFF) / 255, b = Double(v & 0xFF) / 255
        return 0.2126 * r + 0.7152 * g + 0.0722 * b
    }

    static func isLight(_ i: Item) -> Bool {
        i.colorName.contains("白") || i.colorName.contains("米") || i.colorName.contains("奶")
            || i.tags.contains("white") || luminance(i.color) >= 0.82
    }
    static func text(_ i: Item) -> String { i.name + (i.fabric ?? "") + (i.styleName ?? "") + i.tags.joined() }
    static func isHeel(_ i: Item) -> Bool {
        i.slot == .shoes && (i.tags.contains("stiletto") || ["高跟", "细跟", "尖头高"].contains(where: text(i).contains))
    }
    static func cyclingHeelPenalty(_ item: Item) -> Double? {
        isHeel(item) ? 5 : nil
    }
    private static let delicateFabrics = ["麂皮", "翻毛", "帆布"]
    private static let wetShoePenalty = 4.0

    static func isDelicateShoe(_ i: Item) -> Bool {
        i.slot == .shoes && delicateFabrics.contains(where: text(i).contains)
    }

    // The planner needs positive material evidence, not a substring in a
    // name or description. Prefer the edited material over legacy fabric.
    static func recordedWetShoePenalty(_ item: Item) -> Double? {
        guard item.slot == .shoes,
              let fabric = item.materialText?.trimmingCharacters(in: .whitespacesAndNewlines),
              // Aesthetics already accepts "suede" as 麂皮. Match the whole
              // editable field so names and negated descriptions stay neutral.
              delicateFabrics.contains(fabric) || fabric.lowercased() == "suede" else { return nil }
        return wetShoePenalty
    }
    static func isSandal(_ i: Item) -> Bool {
        i.slot == .shoes && ["凉鞋", "拖鞋", "凉拖"].contains(where: text(i).contains)
    }
    static func isLongCoat(_ i: Item) -> Bool {
        i.slot == .outer && (i.coatLength == "long" || i.coatLength == "knee" || i.name.contains("长款") || i.name.contains("大衣"))
    }
    static func isHeavy(_ i: Item) -> Bool {
        (i.warmth ?? 0) >= 4 || i.thickness == "厚" || i.thickness == "厚款" || ["毛呢", "羊毛", "粗棒", "加绒"].contains(where: text(i).contains)
    }
    static func isBreathable(_ i: Item) -> Bool { ["棉麻", "亚麻", "麻"].contains(where: text(i).contains) }

    static func muggyAdjustment(_ item: Item) -> Double {
        guard item.slot != .acc else { return 0 }
        return (isHeavy(item) ? 2.0 : 0.0) - (isBreathable(item) ? 1.0 : 0.0)
    }

    static func penalties(_ items: [Item], _ c: Context) -> [String: Double] {
        var out: [String: Double] = [:]
        guard !c.isEmpty else { return out }
        for i in items where i.slot != .acc {
            var p = 0.0
            let light = isLight(i)
            if c.dirtRisk, light, i.slot == .bottom || i.slot == .shoes { p += 4 }
            if c.topDirtRisk, light, i.slot == .top || i.slot == .outer { p += 2 }
            if c.rain, isDelicateShoe(i) { p += wetShoePenalty }
            if c.rain, isSandal(i) { p += 3 }
            if c.bike {
                if Stylist.isSkirt(i) { p += 4 }
                p += cyclingHeelPenalty(i) ?? 0
                if isLongCoat(i) { p += 2 }
            }
            if c.muchWalking, isHeel(i) { p += 4 }
            if c.muggy { p += muggyAdjustment(i) }
            if p != 0 { out[i.id] = p }
        }
        return out
    }

    /// 一行出行考量：先写因素，再写这套的真实情况。没有任何因素时为 nil。
    static func line(_ c: Context, outfit: [Item]) -> String? {
        guard !c.isEmpty else { return nil }
        var why: [String] = []
        if let m = c.mode { why.append(m + (c.length.map { "通勤" + $0 } ?? "通勤")) }
        else if let l = c.length { why.append("路上" + l) }
        if c.outdoorSome, let o = c.outdoor { why.append("户外" + o) }
        if c.rain { why.append("有雨雪") }
        if let h = c.humidity, c.humid || c.muggy { why.append("湿度\(h)%") }
        var advice: [String] = []
        let main = outfit.filter { $0.slot != .acc }
        if c.dirtRisk {
            let bad = main.filter { isLight($0) && ($0.slot == .bottom || $0.slot == .shoes || (c.topDirtRisk && ($0.slot == .top || $0.slot == .outer))) }
            if let b = bad.first { advice.append("【\(b.name)】颜色浅、容易蹭脏，路上留意") }
            else { advice.append("已避开浅色下装和白鞋，不怕蹭脏") }
        }
        if c.rain {
            if let s = main.first(where: { isDelicateShoe($0) || isSandal($0) }) { advice.append("【\(s.name)】怕水，带把伞或备一双鞋") }
            else if main.contains(where: { $0.slot == .shoes }) { advice.append("鞋子不怕沾水") }
        }
        if c.bike {
            if let s = main.first(where: { Stylist.isSkirt($0) || isHeel($0) }) { advice.append("【\(s.name)】骑车不太方便") }
            else { advice.append("没有裙装和高跟，骑车方便") }
        }
        if c.muchWalking, !c.bike {
            if let h = main.first(where: isHeel) { advice.append("走路多，【\(h.name)】可能累脚") }
            else if main.contains(where: { $0.slot == .shoes }) { advice.append("走路多，选了好走的鞋") }
        }
        if c.muggy {
            if let h = main.first(where: isHeavy) { advice.append("闷热潮湿，【\(h.name)】偏厚，可以早点脱") }
            else { advice.append("闷热潮湿，选的都是不闷的") }
        }
        if c.mode == "开车", !c.outdoorSome, !c.rain, advice.isEmpty { advice.append("开车出门，路上不受风雨") }
        guard !advice.isEmpty || !why.isEmpty else { return nil }
        let head = why.isEmpty ? "" : why.joined(separator: "、") + "："
        return head + (advice.isEmpty ? "这套没有需要特别留意的。" : advice.joined(separator: "；") + "。")
    }
}
