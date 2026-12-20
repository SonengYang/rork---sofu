import Foundation

/// 录入页 / 详情页共用的“温度、场景、厚度”三档下拉。
nonisolated enum ItemBands {
    static let temps: [(label: String, lo: Int, hi: Int)] = [
        ("极寒（0度以下）", -20, 0),
        ("寒冷（0-10度）", 0, 10),
        ("微凉（10-18度）", 10, 18),
        ("舒适（18-25度）", 18, 25),
        ("炎热（25度以上）", 25, 40),
    ]

    /// 没改过时，按区间中间值落在哪一档显示。
    static func tempIndex(_ i: Item) -> Int {
        let mid = Double(i.minTemp + i.maxTemp) / 2
        switch mid {
        case ..<0: return 0
        case ..<10: return 1
        case ..<18: return 2
        case ..<25: return 3
        default: return 4
        }
    }

    static func setTemp(_ index: Int, on i: inout Item) {
        guard temps.indices.contains(index) else { return }
        i.minTemp = temps[index].lo
        i.maxTemp = temps[index].hi
    }

    static let scenes = ["通勤", "约会", "休闲", "正式场合", "运动", "度假"]

    static func scene(_ i: Item) -> String? {
        let o = i.occasions ?? ""
        guard !o.isEmpty else { return nil }
        if o.contains("正式") { return "正式场合" }
        return scenes.first { o.contains($0) } ?? o
    }

    /// 选“正式场合”时正式度提到 4；其他选项不改正式度。
    static func setScene(_ s: String, on i: inout Item) {
        i.occasions = s
        if s == "正式场合" {
            i.formality = max(i.formality, 4)
            i.formalityMayBeDefault = nil
        }
    }

    /// 显示用三档，存法沿用评分读的“轻薄 / 适中 / 厚实”，并同步暖度；不改温度区间。
    static let thickness: [(label: String, stored: String, warmth: Int)] = [
        ("薄款", "轻薄", 2), ("适中", "适中", 3), ("厚款", "厚实", 4),
    ]

    static func thicknessLabel(_ i: Item) -> String? {
        guard let t = i.thickness else { return nil }
        return thickness.first { $0.stored == t }?.label ?? t
    }

    static func setThickness(_ label: String, on i: inout Item) {
        guard let t = thickness.first(where: { $0.label == label }) else { return }
        i.thickness = t.stored
        i.warmth = t.warmth
    }

    static func dirtText(_ i: Item) -> String {
        let d = i.dirt ?? 0
        switch d {
        case ..<30: return "干净"
        case ..<70: return "穿过几次"
        case ..<100: return "建议通风或清洗"
        default: return "该洗了"
        }
    }
}
