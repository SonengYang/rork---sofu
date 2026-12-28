import Foundation
import UIKit
import CoreImage
import CoreImage.CIFilterBuiltins

/// Copy derived from the user's own data: monthly notes, style card, gaps and try-on checks.
enum Insights {
    // MARK: Monthly notes

    static func monthNotes(month: Date, journal: [JournalEntry], logs: [WearLog], items: [String: Item]) -> [String] {
        let cal = Calendar.current
        func inMonth(_ key: String) -> Bool {
            guard let d = DateKey.date(key) else { return false }
            return cal.isDate(d, equalTo: month, toGranularity: .month)
        }
        let entries = journal.filter { inMonth($0.date) }
        let monthLogs = logs.filter { inMonth($0.date) }
        guard !entries.isEmpty || !monthLogs.isEmpty else {
            return ["这个月还没有照片。", "拍下第一张，这里会写下它。"]
        }
        var lines = ["这个月，你站到镜子前 \(entries.count) 次。"]

        var counts: [String: Int] = [:]
        for log in monthLogs { for id in log.itemIds { counts[id, default: 0] += 1 } }
        if let (id, n) = counts.max(by: { $0.value < $1.value || ($0.value == $1.value && $0.key > $1.key) }),
           let item = items[id], n >= 2 {
            let measure: String = switch item.slot {
            case .bottom: "条"
            case .shoes: "双"
            case .bag: "只"
            default: "件"
            }
            lines.append("有 \(n) 次是同一\(measure)\(item.name)。")
        }

        if let day = monthLogs.filter(\.unchanged).sorted(by: { $0.date < $1.date }).first,
           let d = DateKey.date(day.date) {
            let m = cal.component(.month, from: d)
            let dd = cal.component(.day, from: d)
            lines.append("最像你的一天，是 \(m) 月 \(dd) 号 —— 那天你没换任何一件。")
        } else {
            lines.append("这个月每一天你都改过一件，说明你有自己的主意。")
        }
        lines.append("衣服会旧。这 \(entries.count) 天的你，留在下面了。")
        return lines
    }

    // MARK: Style card

    /// Plain-language description of how the user dresses. Never a style name.
    struct StyleCard {
        let lines: [String]
        let evidence: [String]
    }

    static func styleCard(items: [Item], counts: [String: Int], taste: TasteProfile) -> StyleCard {
        let owned = items.filter(\.owned)
        let lines = TasteEngine.describe(TasteEngine.effective(taste, items: items))

        let neutral = owned.filter { !$0.isAccent && ($0.tone == .neutral || $0.tone == .warm) }.count
        var evidence = ["\(owned.count) 件里有 \(neutral) 件是无彩色或大地色"]
        if let (id, n) = counts.max(by: { $0.value < $1.value }), let top = owned.first(where: { $0.id == id }) {
            evidence.append("近 30 天穿得最多：\(top.name)，\(n) 次")
        }
        let accents = owned.filter(\.isAccent)
        if accents.isEmpty {
            evidence.append("没有一件高饱和单品，整柜可以互换")
        } else if accents.allSatisfy({ $0.slot == .acc }) {
            evidence.append("亮色只有 \(accents.count) 件，全落在配饰上")
        } else {
            evidence.append("亮色 \(accents.count) 件，其中 \(accents.filter { $0.slot == .acc }.count) 件是配饰")
        }
        return StyleCard(lines: lines, evidence: evidence)
    }

    // MARK: Gaps

    static func compatibleOutfits(for item: Item, owned: [Item]) -> Int {
        let available = owned.filter { $0.inRecPool && $0.id != item.id }
        let tops = available.filter { $0.slot == .top && !$0.isOnePiece }
        let bottoms = available.filter { $0.slot == .bottom }
        // Seasons don't limit pairing: layering makes cross-season outfits work. Closed form, so a
        // wardrobe of 980 pieces costs one pass instead of tops × bottoms.
        let t = tops.count { abs($0.formality - item.formality) <= 1 }
        let b = bottoms.count { abs($0.formality - item.formality) <= 1 }
        // The proposed separate already fills its own slot.
        if item.slot == .top && !item.isOnePiece { return b }
        if item.slot == .bottom { return t }
        return t * b
    }

    static func gapLine(wishlist: [Item], owned: [Item]) -> (item: Item, count: Int)? {
        wishlist.map { ($0, compatibleOutfits(for: $0, owned: owned)) }
            .filter { $0.1 > 0 }
            .max { $0.1 < $1.1 }
            .map { (item: $0.0, count: $0.1) }
    }

    // MARK: Try-on checks

    struct TryOn {
        let checks: [String]
        let similar: Item?
    }

    static func colourDistance(_ a: String, _ b: String) -> Double {
        func rgb(_ s: String) -> (Double, Double, Double) {
            let v = UInt32(s.replacingOccurrences(of: "#", with: ""), radix: 16) ?? 0
            return (Double((v >> 16) & 0xFF), Double((v >> 8) & 0xFF), Double(v & 0xFF))
        }
        let x = rgb(a), y = rgb(b)
        return sqrt(pow(x.0 - y.0, 2) + pow(x.1 - y.1, 2) + pow(x.2 - y.2, 2))
    }

    static func tryOn(_ item: Item, owned: [Item], profile: Profile) -> TryOn {
        let available = owned.filter { $0.inRecPool && $0.id != item.id }
        let tops = available.filter { $0.slot == .top && (item.slot != .bottom || !$0.isOnePiece) }
        let catches = tops.filter { t in
            abs(t.formality - item.formality) <= 1 &&
            (item.tone == .neutral || t.tone == .neutral || t.tone == item.tone)
        }
        var checks: [String] = []
        if item.slot == .top {
            let bottoms = available.filter { $0.slot == .bottom && abs($0.formality - item.formality) <= 1 }
            checks.append(bottoms.isEmpty ? "当前没有可搭配的下装" : "能接住衣橱里 \(bottoms.count) 件下装：\(bottoms.prefix(3).map(\.name).joined(separator: "、"))")
        } else if item.slot != .acc {
            checks.append(catches.isEmpty ? "当前没有可搭配的上装" : "能接住衣橱里 \(catches.count) 件上装：\(catches.prefix(3).map(\.name).joined(separator: "、"))")
        }

        switch item.slot {
        case .shoes:
            checks.append(item.tags.contains("boots") ? "配直筒裤时裤脚盖住靴口，线条最顺" : "和包选同一个深浅，上下会被串起来")
        case .outer:
            if let short = available.first(where: { $0.slot == .outer && $0.tags.contains("short") }), item.tags.contains("long") {
                checks.append("和\(short.name)长短不同，不要叠穿，二选一")
            } else {
                checks.append(item.tags.contains("long") ? "配直筒裤或长裙，衣摆盖过臀部，竖线条更修长" : "下装选高腰的，外套下摆刚好落在腰线附近，比例最好")
            }
        case .top:
            checks.append("下摆塞进裤腰前三分之一，腰线会更清楚")
        default:
            break
        }

        // 很像：同部位 + 厚薄相同 + 款式相同（两边都有款式名才比）+ 颜色接近。
        let similar = owned.first { o in
            o.slot == item.slot
                && o.thickness != nil && o.thickness == item.thickness
                && (o.styleName == nil || item.styleName == nil || o.styleName == item.styleName)
                && colourDistance(o.color, item.color) < 50
        }
        return TryOn(checks: checks, similar: similar)
    }
}

/// Local "卡通风" rendering of a photo with Core Image.
enum Cartoonizer {
    static let context = CIContext()

    static func render(_ image: UIImage) -> UIImage? {
        guard let input = CIImage(image: image.normalizedUp()) else { return nil }
        let smooth = CIFilter.noiseReduction()
        smooth.inputImage = input
        smooth.noiseLevel = 0.06
        smooth.sharpness = 0.2
        let poster = CIFilter.colorPosterize()
        poster.inputImage = smooth.outputImage
        poster.levels = 7
        let lines = CIFilter.lineOverlay()
        lines.inputImage = input
        lines.edgeIntensity = 0.8
        lines.threshold = 0.12
        guard let base = poster.outputImage, let ink = lines.outputImage else { return nil }
        let out = ink.composited(over: base)
        guard let cg = context.createCGImage(out, from: input.extent) else { return nil }
        return UIImage(cgImage: cg)
    }
}

extension UIImage {
    func normalizedUp() -> UIImage {
        guard imageOrientation != .up else { return self }
        let renderer = UIGraphicsImageRenderer(size: size)
        return renderer.image { _ in draw(in: CGRect(origin: .zero, size: size)) }
    }
}
