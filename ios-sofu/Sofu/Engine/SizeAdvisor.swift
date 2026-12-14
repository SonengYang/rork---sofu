import Foundation

/// A size chart read from a product-page screenshot.
nonisolated struct ScreenChart: Codable, Sendable, Hashable {
    var kind: String        // body (人体尺寸) / garment (成衣尺寸)
    var rows: [SizeRow]
}

/// Size recommendation. All body numbers stay on the phone; the chart is never shown to the user.
enum SizeAdvisor {
    struct Body {
        var values: [String: Double]
        var estimated: Set<String>
    }

    // MARK: What kind of garment

    static func line(for item: Item, profile: Profile) -> String {
        switch item.line {
        case "women": return "women"
        case "men", "unisex": return "men"
        default: return profile.wearsMen && !profile.wearsWomen ? "men" : "women"
        }
    }

    /// nil for bags and accessories (no size).
    static func category(for item: Item, line: String) -> String? {
        switch item.slot {
        case .bag, .acc: return nil
        case .shoes: return "shoes"
        case .bottom: return "bottom"
        case .top, .outer:
            if item.isOnePiece { return line == "women" ? "dress" : "top" }
            if line == "men" {
                if item.name.contains("衬衫") { return "shirt" }
                if item.name.contains("西装") { return "suit" }
            }
            return "top"
        }
    }

    static func categoryLabel(_ c: String) -> String {
        switch c {
        case "shoes": "鞋"
        case "bottom": "裤装"
        case "dress": "连衣裙"
        case "shirt": "衬衫"
        case "suit": "西装"
        default: "上装"
        }
    }

    // MARK: Body numbers

    static func body(_ p: Profile, line: String) -> Body {
        var v: [String: Double] = [:]
        var est: Set<String> = []
        func put(_ key: String, _ value: Double, measuredKey: String) {
            v[key] = value
            if !p.measured.contains(measuredKey) { est.insert(key) }
        }
        put("chest", Double(p.bust), measuredKey: "bust")
        put("waist", Double(p.waist), measuredKey: "waist")
        put("hips", Double(p.hips), measuredKey: "hips")
        if let s = p.shoulder { put("shoulder", Double(s), measuredKey: "shoulder") }
        else { v["shoulder"] = Double(p.bust) * (line == "men" ? 0.465 : 0.45); est.insert("shoulder") }
        if let n = p.neck { put("neck", Double(n), measuredKey: "neck") }
        else { v["neck"] = Double(p.bust) * 0.4; est.insert("neck") }
        let shoe = Double(line == "men" ? p.menShoeSize : p.shoeSize) ?? (line == "men" ? 42 : 37)
        v["foot"] = shoe / 1.5 - 1.5
        return Body(values: v, estimated: est)
    }

    /// Rough body numbers from height and weight ("帮我估").
    static func estimate(weight: Int, men: Bool) -> (bust: Int, waist: Int, hips: Int, shoulder: Int, neck: Int?) {
        let w = Double(weight)
        if men {
            let chest = 92 + (w - 65) * 0.8
            return (Int(chest.rounded()), Int((78 + (w - 65) * 1.0).rounded()), Int((94 + (w - 65) * 0.7).rounded()),
                    Int((chest * 0.465).rounded()), Int((chest * 0.4).rounded()))
        }
        let chest = 84 + (w - 52) * 0.9
        return (Int(chest.rounded()), Int((66 + (w - 52) * 1.0).rounded()), Int((90 + (w - 52) * 0.9).rounded()),
                Int((chest * 0.45).rounded()), nil)
    }

    // MARK: Matching

    private static let keyNames = ["chest": "胸围", "waist": "腰围", "hips": "臀围", "shoulder": "肩宽", "neck": "领围", "foot": "脚长"]

    /// First row where every key fits under max + runs. Returns index and the key that decided it.
    private static func pick(rows: [SizeRow], keys: [String], body: Body, runs: Double) -> (index: Int, tight: String?, decider: String?) {
        let usable = keys.filter { k in body.values[k] != nil && rows.contains { $0.range(k) != nil } }
        guard !rows.isEmpty, !usable.isEmpty else { return (0, nil, nil) }
        for (i, row) in rows.enumerated() {
            var fits = true
            var tight: String?
            var decider: String?
            var minRoom = Double.infinity
            for k in usable {
                guard let r = row.range(k), let mx = r.last, let v = body.values[k] else { continue }
                let room = mx + runs - v
                if room < 0 { fits = false; break }
                if room < minRoom { minRoom = room; decider = k }
                if room < 1 { tight = k }
            }
            if fits { return (i, tight, decider) }
        }
        return (rows.count - 1, nil, usable.first)
    }

    /// Converts a garment-measurement chart to body ranges by taking off the ease.
    private static func bodyRanges(_ rows: [SizeRow], fit: String?) -> [SizeRow] {
        let chestEase: Double = switch fit {
        case "slim": 4
        case "loose": 16
        default: 8
        }
        func minus(_ r: [Double]?, _ e: Double) -> [Double]? { r.map { $0.map { $0 - e } } }
        return rows.map { row in
            var r = row
            r.chest = minus(row.chest, chestEase)
            r.waist = minus(row.waist, 2)
            r.hips = minus(row.hips, 4)
            return r
        }
    }

    private static func system(_ brandLine: BrandLine?, category: String) -> String? {
        if category == "shoes" { return "EU" }
        if category == "bottom" { return brandLine?.bottomSystem ?? brandLine?.system }
        return brandLine?.system
    }

    private static func label(_ row: SizeRow, _ system: String?) -> String {
        if let system, let l = row.labels?[system] { return l }
        if system == "EU", let l = row.labels?["FR"] { return l }
        return row.size
    }

    private static func index(of size: String, in rows: [SizeRow], system: String?) -> Int? {
        let t = size.trimmingCharacters(in: .whitespaces).uppercased()
        return rows.firstIndex { label($0, system).uppercased() == t } ?? rows.firstIndex { $0.matches(size) }
    }

    private static func lower(_ c: String) -> String {
        switch c {
        case "high": "medium"
        default: "reference"
        }
    }

    // MARK: Advice

    static func advise(item: Item, brand: BrandEntry?, profile: Profile, records: [SizeRecord],
                       library: SizeLibrary, screen: ScreenChart? = nil) -> SizeAdvice? {
        let line = line(for: item, profile: profile)
        guard let category = category(for: item, line: line),
              let chart = library.chart(line: line, category: category) else { return nil }
        let body = body(profile, line: line)
        let brandLine = brand?.line(line)
        let luxury = brand?.isLuxury == true
        let sys = system(brandLine, category: category)
        let runs = category == "shoes" ? (brand?.shoeRuns ?? 0) : (brandLine?.runs ?? 0)

        var notes: [String] = []
        if category == "shoes", let n = brand?.shoeNote { notes.append(n) }
        else if let n = brandLine?.note, !n.isEmpty { notes.append(n) }
        if luxury { notes.append("奢侈品不同系列版型差别大，最好到店试穿，或确认能退换再下单。") }
        let note = notes.isEmpty ? nil : notes.joined(separator: " ")
        func capped(_ c: String) -> String { luxury && c == "high" ? "medium" : c }

        // 1. The user's own record with this brand wins.
        if let brand, let rec = records.filter({ $0.brandId == brand.id && $0.category == category && $0.line == line })
            .sorted(by: { $0.date > $1.date }).first,
           let idx = index(of: rec.size, in: chart.rows, system: sys) {
            let step = rec.feeling == "small" ? 1 : rec.feeling == "large" ? -1 : 0
            let i = min(max(0, idx + step), chart.rows.count - 1)
            let size = label(chart.rows[i], sys)
            let reason: String = switch rec.feeling {
            case "small": "你上次买\(brand.name) \(rec.size) 码觉得偏小，这次往大一码。"
            case "large": "你上次买\(brand.name) \(rec.size) 码觉得偏大，这次往小一码。"
            default: "你上次买\(brand.name) \(rec.size) 码觉得合身，照着买。"
            }
            return SizeAdvice(size: size, confidence: capped(step == 0 ? "high" : "medium"), reason: reason, between: nil, note: note)
        }

        // 2. Screenshot chart, otherwise brand-adjusted base chart.
        var rows = chart.rows
        var keys = chart.keys
        var useRuns = runs
        var fromScreen = false
        if let screen, screen.rows.count >= 2 {
            rows = screen.kind == "garment" ? bodyRanges(screen.rows, fit: item.fit) : screen.rows
            let present = ["chest", "waist", "hips", "shoulder", "neck", "foot"].filter { k in rows.contains { $0.range(k) != nil } }
            if category == "shoes" { keys = present.filter { $0 == "foot" } }
            else if category == "bottom" { keys = present.filter { $0 == "waist" || $0 == "hips" } }
            else { keys = present.filter { $0 != "foot" && $0 != "neck" } }
            if keys.isEmpty { keys = present }
            useRuns = 0
            fromScreen = true
        }
        var result = pick(rows: rows, keys: keys, body: body, runs: useRuns)

        // 3. Records with other brands in the same category shift the pick.
        var learned = false
        if !fromScreen {
            var offsets: [Double] = []
            for rec in records where rec.category == category && rec.line == line && rec.brandId != brand?.id {
                guard let other = rec.brandId.flatMap({ id in library.brands.first { $0.id == id } }),
                      let actual = index(of: rec.size, in: chart.rows, system: system(other.line(line), category: category)) else { continue }
                let otherRuns = category == "shoes" ? (other.shoeRuns ?? 0) : (other.line(line)?.runs ?? 0)
                let predicted = pick(rows: chart.rows, keys: chart.keys, body: body, runs: otherRuns).index
                let ideal = actual + (rec.feeling == "small" ? 1 : rec.feeling == "large" ? -1 : 0)
                offsets.append(Double(ideal - predicted))
            }
            if !offsets.isEmpty {
                let avg = offsets.reduce(0, +) / Double(offsets.count)
                if abs(avg) >= 0.5 {
                    result.index = min(max(0, result.index + Int(avg.rounded())), rows.count - 1)
                    result.tight = nil
                    learned = true
                }
            }
        }

        let row = rows[result.index]
        let size = fromScreen ? row.size : label(row, sys)

        // Confidence
        var confidence = (brand != nil || fromScreen) ? "high" : "medium"
        if let d = result.decider, body.estimated.contains(d) { confidence = lower(confidence) }
        if category == "shoes" { confidence = brand?.shoeRuns != nil ? "high" : "medium" }
        if learned && confidence == "reference" { confidence = "medium" }
        confidence = capped(confidence)

        // Reason, one sentence
        var reason: String
        if category == "shoes" {
            let usual = line == "men" ? profile.menShoeSize : profile.shoeSize
            if runs < -0.2 { reason = "你平时穿 \(usual)，这个牌子偏小，往上放。" }
            else if runs > 0.2 { reason = "你平时穿 \(usual)，这个牌子偏大，往下收。" }
            else { reason = "按你平时穿的 \(usual) 码对过来。" }
        } else if let d = result.decider, let v = body.values[d], let name = keyNames[d] {
            let est = body.estimated.contains(d) ? "（估算）" : ""
            reason = "\(name) \(Int(v.rounded())) cm\(est)落在这一档"
            if fromScreen { reason += "，按页面尺码表对的。" }
            else if let brand, runs <= -1 { reason += "，\(brand.name)偏小已算进去。" }
            else if let brand, runs >= 1 { reason += "，\(brand.name)偏大已算进去。" }
            else { reason += "。" }
        } else {
            reason = "按你登记的尺寸对的。"
        }
        if learned { reason = "参考了你买其他牌子的合身记录，" + reason }

        // Between two sizes
        var between: String?
        if let tight = result.tight, result.index + 1 < rows.count {
            let next = fromScreen ? rows[result.index + 1].size : label(rows[result.index + 1], sys)
            let part = keyNames[tight] ?? "尺寸"
            let cut = fromScreen ? (item.fit ?? "regular") : (brandLine?.cut ?? "regular")
            if cut == "slim" {
                between = "\(part)贴着 \(size) 码上限，这个版型偏修身，选 \(next) 更稳。"
            } else {
                between = "夹在 \(size) 和 \(next) 之间：想合身选 \(size)，要叠穿或想松一点选 \(next)。"
            }
        }
        return SizeAdvice(size: size, confidence: confidence, reason: reason, between: between, note: note)
    }

    /// Size labels the user can choose from when recording a purchase.
    static func options(for item: Item, brand: BrandEntry?, profile: Profile, library: SizeLibrary) -> [String] {
        let line = line(for: item, profile: profile)
        guard let category = category(for: item, line: line),
              let chart = library.chart(line: line, category: category) else { return [] }
        let sys = system(brand?.line(line), category: category)
        var seen = Set<String>()
        return chart.rows.map { label($0, sys) }.filter { seen.insert($0).inserted }
    }
}
