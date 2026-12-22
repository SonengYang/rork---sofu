import UIKit
import Vision
import CoreVideo

/// After an image is generated, measures each garment's colour in it, compares it with the garment's own
/// photo (CIEDE2000) and, when it drifted, shifts only that garment's pixels back. On the phone, no credits.
///
/// 7.6: only pixels on the person count (person segmentation), every garment gets its own colour group
/// (a top never borrows the jacket's colour), pixels blend smoothly between groups (no bright patches),
/// and the correction range covers big drifts in hue and lightness.
nonisolated enum ColorCalibrator {
    /// Below this the eye cannot tell.
    static let minShift = 3.0
    /// Flat lays: above this the match is probably the backdrop.
    static let maxShift = 24.0
    /// Try-on and turn-around images: each garment is matched to its own colour group, so bigger drifts are safe.
    static let maxOutfitShift = 40.0
    /// Lightness moves at most this much, the same for the whole garment so it never reads as a patch.
    static let maxLightness = 12.0

    struct Piece: Sendable {
        var slot: Slot
        var onePiece: Bool
        /// The garment's own photo; nil when it has none.
        var reference: UIImage?
        /// The garment's recorded colour, used when there is no photo.
        var referenceColor: LabColor?
    }

    /// One part of the body, as rects inside the person mask.
    struct Zone: Sendable {
        var name: String
        var rects: [CGRect]

        func contains(_ p: CGPoint) -> Bool { rects.contains { $0.contains(p) } }

        /// Distance from the nearest rect edge, for feathering.
        func edge(_ p: CGPoint) -> CGFloat {
            rects.filter { $0.contains(p) }
                .map { min(p.x - $0.minX, $0.maxX - p.x, p.y - $0.minY, $0.maxY - p.y) }
                .max() ?? 0
        }

        var band: CGFloat {
            let side = rects.map { min($0.width, $0.height) }.max() ?? 0
            return max(4, side * 0.08)
        }
    }

    struct Fix: Sendable {
        var zone: Zone
        var measured: LabColor
        var reference: LabColor
        /// The zone's other colour groups: a pixel nearer one of them is left alone.
        var others: [LabColor]
    }

    // MARK: Entry points

    /// A flat lay against the cut-out it was made from.
    static func calibrateFlat(_ generated: UIImage, reference: UIImage) async -> UIImage {
        await Task.detached(priority: .utility) {
            guard var bmp = Bitmap(generated), let refBmp = Bitmap(reference, maxEdge: 384),
                  let ref = garmentColour(refBmp) else { return generated }
            let whole = CGRect(x: 0, y: 0, width: bmp.width, height: bmp.height)
            let bg = backdrop(bmp)
            let clusters = cluster(bmp, in: whole) { distance($0, bg) > 8 }
            guard let measured = nearest(clusters, to: ref) else { return generated }
            let shift = ColorScience.ciede2000(measured.centre, ref).e00
            log("flat", shift)
            guard shift >= minShift, shift <= maxShift else { return generated }
            bmp.correct([(whole, measured.centre, ref)], feather: false)
            return bmp.image ?? generated
        }.value
    }

    /// A full-body try-on or turn-around against each garment's photo (or recorded colour).
    static func calibrateOutfit(_ generated: UIImage, pieces: [Piece]) async -> UIImage {
        await Task.detached(priority: .utility) {
            guard !pieces.isEmpty, var bmp = Bitmap(generated) else { return generated }
            let mask = personMask(generated, width: bmp.width, height: bmp.height)
            let regions = bodyRegions(generated, width: bmp.width, height: bmp.height)

            // Each garment's true colour.
            let refs: [(piece: Piece, colour: LabColor)] = pieces.compactMap { p in
                guard [.top, .bottom, .outer, .shoes].contains(p.slot) else { return nil }
                if let img = p.reference, let rb = Bitmap(img, maxEdge: 384), let c = garmentColour(rb) { return (p, c) }
                if let c = p.referenceColor { return (p, c) }
                return nil
            }
            guard !refs.isEmpty else { return generated }
            let hasOuter = refs.contains { $0.piece.slot == .outer }
            let hasBottom = refs.contains { $0.piece.slot == .bottom }

            // Zones and the garments that can show in each. With a jacket, the top and the jacket share the
            // upper body (and the jacket's sleeves); they compete for colour groups, never share one.
            let upper = Zone(name: "upper", rects: hasOuter ? [regions.torso] + regions.arms : [regions.torso])
            let legs = Zone(name: "legs", rects: [regions.legs])
            let shoes = Zone(name: "shoes", rects: [regions.shoes])
            var zoneRefs: [(zone: Zone, refs: [(String, LabColor)])] = [(upper, []), (legs, []), (shoes, [])]
            func add(_ index: Int, _ label: String, _ colour: LabColor) { zoneRefs[index].refs.append((label, colour)) }
            for (p, c) in refs {
                switch p.slot {
                case .top:
                    add(0, "top", c)
                    if p.onePiece && !hasBottom { add(1, "dress", c) }
                case .outer: add(0, "outer", c)
                case .bottom: add(1, "bottom", c)
                case .shoes: add(2, "shoes", c)
                default: break
                }
            }

            var fixes: [Fix] = []
            for (zone, list) in zoneRefs where !list.isEmpty {
                guard zone.rects.contains(where: { $0.width > 8 && $0.height > 8 }) else { continue }
                let clusters = clusterZone(bmp, zone: zone, mask: mask).filter { $0.share >= 0.05 }
                guard !clusters.isEmpty else { continue }
                // Every garment gets a different group: the assignment with the smallest total colour difference.
                let pairing = assign(list.map(\.1), to: clusters.map(\.centre))
                for (refIndex, clusterIndex) in pairing {
                    let (label, ref) = list[refIndex]
                    let m = clusters[clusterIndex]
                    let needed = label == "top" && hasOuter ? 0.06 : 0.10
                    let shift = ColorScience.ciede2000(m.centre, ref).e00
                    log("\(label)@\(zone.name) share=\(String(format: "%.2f", m.share))", shift)
                    guard m.share >= needed, shift >= minShift, shift <= maxOutfitShift else { continue }
                    let others = clusters.enumerated().filter { $0.offset != clusterIndex }.map(\.element.centre)
                    fixes.append(Fix(zone: zone, measured: m.centre, reference: ref, others: others))
                }
            }
            guard !fixes.isEmpty else { return generated }
            bmp.correctOutfit(fixes, mask: mask)
            return bmp.image ?? generated
        }.value
    }

    /// Reference index -> cluster index, each cluster used at most once, smallest total CIEDE2000.
    static func assign(_ refs: [LabColor], to centres: [LabColor]) -> [(Int, Int)] {
        let cost = refs.map { r in centres.map { ColorScience.ciede2000($0, r).e00 } }
        var best: [(Int, Int)] = []
        var bestCost = Double.infinity
        var used = Set<Int>()
        var current: [(Int, Int)] = []
        func search(_ i: Int, _ total: Double) {
            if total >= bestCost { return }
            if i == refs.count {
                if current.count == min(refs.count, centres.count) { bestCost = total; best = current }
                return
            }
            for c in centres.indices where !used.contains(c) {
                used.insert(c); current.append((i, c))
                search(i + 1, total + cost[i][c])
                used.remove(c); current.removeLast()
            }
            // More garments than groups: one may go unmatched.
            if refs.count - i > centres.count - used.count { search(i + 1, total + 60) }
        }
        search(0, 0)
        return best
    }

    private static func log(_ what: String, _ shift: Double) {
        #if DEBUG
        print("calibrate \(what) dE00=\(String(format: "%.1f", shift))")
        #endif
    }

    // MARK: Person mask

    /// 0–255 per pixel, the person against the background; nil when Vision finds no one.
    static func personMask(_ image: UIImage, width: Int, height: Int) -> [UInt8]? {
        guard let cg = image.cgImage else { return nil }
        let request = VNGeneratePersonSegmentationRequest()
        request.qualityLevel = .accurate
        request.outputPixelFormat = kCVPixelFormatType_OneComponent8
        let handler = VNImageRequestHandler(cgImage: cg, orientation: .up)
        guard (try? handler.perform([request])) != nil, let buffer = request.results?.first?.pixelBuffer else { return nil }
        CVPixelBufferLockBaseAddress(buffer, .readOnly)
        defer { CVPixelBufferUnlockBaseAddress(buffer, .readOnly) }
        guard let base = CVPixelBufferGetBaseAddress(buffer) else { return nil }
        let mw = CVPixelBufferGetWidth(buffer), mh = CVPixelBufferGetHeight(buffer)
        let row = CVPixelBufferGetBytesPerRow(buffer)
        let src = base.assumingMemoryBound(to: UInt8.self)
        var out = [UInt8](repeating: 0, count: width * height)
        var covered = 0
        for y in 0..<height {
            let my = min(mh - 1, y * mh / max(1, height))
            for x in 0..<width {
                let mx = min(mw - 1, x * mw / max(1, width))
                let v = src[my * row + mx]
                out[y * width + x] = v
                if v > 128 { covered += 1 }
            }
        }
        // Almost nothing found: do not trust it.
        guard covered > width * height / 50 else { return nil }
        return out
    }

    // MARK: Body regions

    struct Regions {
        var torso: CGRect
        var arms: [CGRect]
        var legs: CGRect
        var shoes: CGRect
    }

    /// Torso, arms, legs and feet from the body pose; fixed proportions when no person is found.
    static func bodyRegions(_ image: UIImage, width: Int, height: Int) -> Regions {
        let w = CGFloat(width), h = CGFloat(height)
        let fallback = Regions(torso: CGRect(x: 0.3 * w, y: 0.2 * h, width: 0.4 * w, height: 0.28 * h),
                               arms: [CGRect(x: 0.2 * w, y: 0.2 * h, width: 0.1 * w, height: 0.3 * h),
                                      CGRect(x: 0.7 * w, y: 0.2 * h, width: 0.1 * w, height: 0.3 * h)],
                               legs: CGRect(x: 0.34 * w, y: 0.52 * h, width: 0.32 * w, height: 0.34 * h),
                               shoes: CGRect(x: 0.32 * w, y: 0.9 * h, width: 0.36 * w, height: 0.08 * h))
        guard let cg = image.cgImage else { return fallback }
        let request = VNDetectHumanBodyPoseRequest()
        let handler = VNImageRequestHandler(cgImage: cg, orientation: .up)
        guard (try? handler.perform([request])) != nil,
              let obs = request.results?.first,
              let pts = try? obs.recognizedPoints(.all) else { return fallback }
        func p(_ j: VNHumanBodyPoseObservation.JointName) -> CGPoint? {
            guard let q = pts[j], q.confidence > 0.3 else { return nil }
            return CGPoint(x: q.location.x * w, y: (1 - q.location.y) * h)
        }
        guard let ls = p(.leftShoulder), let rs = p(.rightShoulder), let lh = p(.leftHip), let rh = p(.rightHip) else {
            return fallback
        }
        let bounds = CGRect(x: 0, y: 0, width: w, height: h)
        let shoulderY = (ls.y + rs.y) / 2, hipY = (lh.y + rh.y) / 2
        let sx0 = min(ls.x, rs.x), sx1 = max(ls.x, rs.x)
        let shoulderW = sx1 - sx0
        let inset = shoulderW * 0.06
        let torso = CGRect(x: sx0 + inset, y: shoulderY + (hipY - shoulderY) * 0.1,
                           width: max(8, shoulderW - 2 * inset), height: max(8, (hipY - shoulderY) * 0.92))

        // Sleeves: shoulder to wrist (or elbow), padded to the arm's width.
        var arms: [CGRect] = []
        for (s, e, wr) in [(ls, p(.leftElbow), p(.leftWrist)), (rs, p(.rightElbow), p(.rightWrist))] {
            guard let e else { continue }
            let pts = [s, e] + (wr.map { [$0] } ?? [])
            let pad = shoulderW * 0.16
            let xs = pts.map(\.x), ys = pts.map(\.y)
            let r = CGRect(x: (xs.min() ?? s.x) - pad, y: (ys.min() ?? s.y) + pad * 0.5,
                           width: ((xs.max() ?? s.x) - (xs.min() ?? s.x)) + 2 * pad,
                           height: max(8, ((ys.max() ?? s.y) - (ys.min() ?? s.y)) - pad * 0.5))
            arms.append(r.intersection(bounds))
        }

        let ankles = [p(.leftAnkle), p(.rightAnkle)].compactMap { $0 }
        let knees = [p(.leftKnee), p(.rightKnee)].compactMap { $0 }
        let ankleY = ankles.isEmpty ? min(h * 0.92, hipY + (hipY - shoulderY) * 1.7) : ankles.map(\.y).reduce(0, +) / CGFloat(ankles.count)
        let legXs = [lh.x, rh.x] + knees.map(\.x) + ankles.map(\.x)
        let hipW = abs(lh.x - rh.x)
        let lx0 = (legXs.min() ?? lh.x) - hipW * 0.3, lx1 = (legXs.max() ?? rh.x) + hipW * 0.3
        let legs = CGRect(x: lx0, y: hipY + (ankleY - hipY) * 0.02, width: max(8, lx1 - lx0), height: max(8, (ankleY - hipY) * 0.94))
        let shoeH = max(10, h * 0.05)
        let ax0 = (ankles.map(\.x).min() ?? lx0) - hipW * 0.5, ax1 = (ankles.map(\.x).max() ?? lx1) + hipW * 0.5
        let shoes = CGRect(x: ax0, y: ankleY - shoeH * 0.2, width: max(8, ax1 - ax0), height: shoeH)
        return Regions(torso: torso.intersection(bounds), arms: arms.filter { !$0.isNull && $0.width > 4 && $0.height > 4 },
                       legs: legs.intersection(bounds), shoes: shoes.intersection(bounds))
    }

    /// k-means on the zone's pixels that are on the person.
    static func clusterZone(_ bmp: Bitmap, zone: Zone, mask: [UInt8]?) -> [Cluster] {
        var samples: [LabColor] = []
        let area = zone.rects.reduce(0.0) { $0 + Double($1.width * $1.height) }
        let step = max(1, Int((area / 7000).squareRoot()))
        var seen = Set<Int>()
        for rect in zone.rects {
            let x0 = max(0, Int(rect.minX)), x1 = min(bmp.width, Int(rect.maxX))
            let y0 = max(0, Int(rect.minY)), y1 = min(bmp.height, Int(rect.maxY))
            guard x1 > x0, y1 > y0 else { continue }
            for y in stride(from: y0, to: y1, by: step) {
                for x in stride(from: x0, to: x1, by: step) {
                    let idx = y * bmp.width + x
                    guard !seen.contains(idx), bmp.alpha(x, y) > 200 else { continue }
                    seen.insert(idx)
                    if let mask, mask[idx] < 160 { continue }
                    samples.append(bmp.lab(x, y))
                }
            }
        }
        return kmeans(samples)
    }

    // MARK: Colour measurement

    struct Cluster {
        var centre: LabColor
        var share: Double
    }

    private static func distance(_ a: LabColor, _ b: LabColor) -> Double {
        let dl = a.l - b.l, da = a.a - b.a, db = a.b - b.b
        return (dl * dl + da * da + db * db).squareRoot()
    }

    /// The backdrop colour from the four corners.
    static func backdrop(_ bmp: Bitmap) -> LabColor {
        let s = max(2, min(bmp.width, bmp.height) / 40)
        var labs: [LabColor] = []
        for (cx, cy) in [(0, 0), (bmp.width - s, 0), (0, bmp.height - s), (bmp.width - s, bmp.height - s)] {
            for y in stride(from: cy, to: cy + s, by: 2) {
                for x in stride(from: cx, to: cx + s, by: 2) { labs.append(bmp.lab(x, y)) }
            }
        }
        return median(labs)
    }

    /// The garment's true colour in its own photo: the biggest colour cluster away from the backdrop,
    /// with shadows and highlights trimmed.
    static func garmentColour(_ bmp: Bitmap) -> LabColor? {
        let bg = backdrop(bmp)
        let whole = CGRect(x: 0, y: 0, width: bmp.width, height: bmp.height)
        var members: [LabColor] = []
        let clusters = cluster(bmp, in: whole, members: &members) { distance($0, bg) > 8 }
        guard let main = clusters.max(by: { $0.share < $1.share }), main.share > 0.2 else { return nil }
        let near = members.filter { distance($0, main.centre) < 18 }.sorted { $0.l < $1.l }
        guard near.count >= 20 else { return main.centre }
        let trimmed = Array(near[Int(Double(near.count) * 0.15)..<Int(Double(near.count) * 0.9)])
        return median(trimmed)
    }

    static func nearest(_ clusters: [Cluster], to ref: LabColor) -> Cluster? {
        clusters.filter { $0.share >= 0.05 }
            .min { ColorScience.ciede2000($0.centre, ref).e00 < ColorScience.ciede2000($1.centre, ref).e00 }
    }

    static func cluster(_ bmp: Bitmap, in rect: CGRect, keep: (LabColor) -> Bool) -> [Cluster] {
        var members: [LabColor] = []
        return cluster(bmp, in: rect, members: &members, keep: keep)
    }

    /// k-means (k = 4) on a sample of the rect's pixels.
    static func cluster(_ bmp: Bitmap, in rect: CGRect, members: inout [LabColor], keep: (LabColor) -> Bool) -> [Cluster] {
        let x0 = max(0, Int(rect.minX)), x1 = min(bmp.width, Int(rect.maxX))
        let y0 = max(0, Int(rect.minY)), y1 = min(bmp.height, Int(rect.maxY))
        guard x1 > x0, y1 > y0 else { return [] }
        let step = max(1, Int((Double((x1 - x0) * (y1 - y0)) / 6000).squareRoot()))
        var samples: [LabColor] = []
        for y in stride(from: y0, to: y1, by: step) {
            for x in stride(from: x0, to: x1, by: step) {
                guard bmp.alpha(x, y) > 200 else { continue }
                let l = bmp.lab(x, y)
                if keep(l) { samples.append(l) }
            }
        }
        members = samples
        return kmeans(samples)
    }

    /// k-means (k = 4); fewer than 30 samples gives nothing.
    static func kmeans(_ samples: [LabColor]) -> [Cluster] {
        guard samples.count >= 30 else { return [] }
        let k = 4
        let seedIndices: [Int] = (0..<k).map { clusterIndex in
            (clusterIndex * samples.count) / k + samples.count / (2 * k)
        }
        var centres: [LabColor] = seedIndices.map { sampleIndex in samples[sampleIndex] }
        var assign = [Int](repeating: 0, count: samples.count)
        for _ in 0..<8 {
            for (i, s) in samples.enumerated() {
                var best = 0, bestD = Double.infinity
                for (c, centre) in centres.enumerated() {
                    let d = distance(s, centre)
                    if d < bestD { bestD = d; best = c }
                }
                assign[i] = best
            }
            for c in 0..<k {
                let group = samples.indices.filter { assign[$0] == c }.map { samples[$0] }
                guard !group.isEmpty else { continue }
                let n = Double(group.count)
                centres[c] = LabColor(l: group.reduce(0) { $0 + $1.l } / n,
                                      a: group.reduce(0) { $0 + $1.a } / n,
                                      b: group.reduce(0) { $0 + $1.b } / n)
            }
        }
        return (0..<k).compactMap { c in
            let group = samples.indices.filter { assign[$0] == c }.map { samples[$0] }
            guard !group.isEmpty else { return nil }
            return Cluster(centre: median(group), share: Double(group.count) / Double(samples.count))
        }
    }

    static func median(_ list: [LabColor]) -> LabColor {
        guard !list.isEmpty else { return LabColor(l: 50, a: 0, b: 0) }
        func mid(_ v: [Double]) -> Double { let s = v.sorted(); return s[s.count / 2] }
        return LabColor(l: mid(list.map(\.l)), a: mid(list.map(\.a)), b: mid(list.map(\.b)))
    }
}

// MARK: - Pixels

nonisolated struct Bitmap {
    let width: Int
    let height: Int
    var data: [UInt8]

    private static let linear: [Double] = (0..<256).map { i in
        let c = Double(i) / 255
        return c <= 0.04045 ? c / 12.92 : pow((c + 0.055) / 1.055, 2.4)
    }

    init?(_ image: UIImage, maxEdge: CGFloat? = nil) {
        guard let cg = image.cgImage else { return nil }
        var w = cg.width, h = cg.height
        if let maxEdge, CGFloat(max(w, h)) > maxEdge {
            let s = maxEdge / CGFloat(max(w, h))
            w = max(1, Int(CGFloat(w) * s)); h = max(1, Int(CGFloat(h) * s))
        }
        width = w; height = h
        data = [UInt8](repeating: 0, count: w * h * 4)
        let ok = data.withUnsafeMutableBytes { buf -> Bool in
            guard let ctx = CGContext(data: buf.baseAddress, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
                                      space: CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB(),
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return false }
            ctx.interpolationQuality = .medium
            ctx.draw(cg, in: CGRect(x: 0, y: 0, width: w, height: h))
            return true
        }
        guard ok else { return nil }
    }

    func alpha(_ x: Int, _ y: Int) -> UInt8 { data[(y * width + x) * 4 + 3] }

    func lab(_ x: Int, _ y: Int) -> LabColor {
        let i = (y * width + x) * 4
        return Self.toLab(data[i], data[i + 1], data[i + 2])
    }

    static func toLab(_ r: UInt8, _ g: UInt8, _ b: UInt8) -> LabColor {
        let R = linear[Int(r)], G = linear[Int(g)], B = linear[Int(b)]
        let x = (R * 0.4124564 + G * 0.3575761 + B * 0.1804375) / 0.95047
        let y = (R * 0.2126729 + G * 0.7151522 + B * 0.0721750)
        let z = (R * 0.0193339 + G * 0.1191920 + B * 0.9503041) / 1.08883
        func f(_ t: Double) -> Double { t > 216.0 / 24389 ? cbrt(t) : (24389.0 / 27 * t + 16) / 116 }
        let fx = f(x), fy = f(y), fz = f(z)
        return LabColor(l: 116 * fy - 16, a: 500 * (fx - fy), b: 200 * (fy - fz))
    }

    static func toRGB(_ c: LabColor) -> (UInt8, UInt8, UInt8) {
        let fy = (c.l + 16) / 116, fx = fy + c.a / 500, fz = fy - c.b / 200
        func inv(_ t: Double) -> Double { let t3 = t * t * t; return t3 > 216.0 / 24389 ? t3 : (116 * t - 16) / (24389.0 / 27) }
        let X = inv(fx) * 0.95047, Y = inv(fy), Z = inv(fz) * 1.08883
        let r = 3.2404542 * X - 1.5371385 * Y - 0.4985314 * Z
        let g = -0.9692660 * X + 1.8760108 * Y + 0.0415560 * Z
        let b = 0.0556434 * X - 0.2040259 * Y + 1.0572252 * Z
        func gam(_ v: Double) -> UInt8 {
            let s = v <= 0.0031308 ? 12.92 * v : 1.055 * pow(max(0, v), 1 / 2.4) - 0.055
            return UInt8(max(0, min(255, (s * 255).rounded())))
        }
        return (gam(r), gam(g), gam(b))
    }

    /// Moves pixels close to each measured colour toward its reference, keeping texture and shading.
    mutating func correct(_ fixes: [(rect: CGRect, measured: LabColor, reference: LabColor)], feather: Bool) {
        let original = data
        let bounds = fixes.reduce(CGRect.null) { $0.union($1.rect) }
        let x0 = max(0, Int(bounds.minX)), x1 = min(width, Int(bounds.maxX))
        let y0 = max(0, Int(bounds.minY)), y1 = min(height, Int(bounds.maxY))
        guard x1 > x0, y1 > y0 else { return }
        for y in y0..<y1 {
            for x in x0..<x1 {
                let i = (y * width + x) * 4
                guard original[i + 3] > 0 else { continue }
                let lab = Self.toLab(original[i], original[i + 1], original[i + 2])
                var dl = 0.0, da = 0.0, db = 0.0, total = 0.0
                for f in fixes {
                    let px = CGFloat(x) + 0.5, py = CGFloat(y) + 0.5
                    guard f.rect.contains(CGPoint(x: px, y: py)) else { continue }
                    let shift = ColorScience.ciede2000(f.measured, f.reference).e00
                    let radius = 16 + 0.6 * shift
                    let el = lab.l - f.measured.l, ea = lab.a - f.measured.a, eb = lab.b - f.measured.b
                    let d = (el * el + ea * ea + eb * eb).squareRoot()
                    guard d < radius else { continue }
                    var w = 1 - (d / radius) * (d / radius)
                    if feather {
                        let edge = min(px - f.rect.minX, f.rect.maxX - px, py - f.rect.minY, f.rect.maxY - py)
                        let band = max(4, min(f.rect.width, f.rect.height) * 0.08)
                        w *= Double(min(1, edge / band))
                    }
                    dl += w * (f.reference.l - f.measured.l) * 0.6
                    da += w * (f.reference.a - f.measured.a)
                    db += w * (f.reference.b - f.measured.b)
                    total += w
                }
                guard total > 0.001 else { continue }
                if total > 1 { dl /= total; da /= total; db /= total }
                // Brightness moves at most a sixth of a stop: a bigger lightness shift reads as a glowing patch.
                dl = max(-6, min(6, dl))
                let (r, g, b) = Self.toRGB(LabColor(l: lab.l + dl, a: lab.a + da, b: lab.b + db))
                data[i] = r; data[i + 1] = g; data[i + 2] = b
            }
        }
    }

    /// Try-on correction: each pixel moves toward the garment whose colour group it belongs to, blended by how
    /// much nearer it is to that group than to the zone's others, weighted by the person mask and feathered at edges.
    mutating func correctOutfit(_ fixes: [ColorCalibrator.Fix], mask: [UInt8]?) {
        let original = data
        let bounds = fixes.reduce(CGRect.null) { acc, f in f.zone.rects.reduce(acc) { $0.union($1) } }
        guard !bounds.isNull else { return }
        let x0 = max(0, Int(bounds.minX)), x1 = min(width, Int(bounds.maxX))
        let y0 = max(0, Int(bounds.minY)), y1 = min(height, Int(bounds.maxY))
        guard x1 > x0, y1 > y0 else { return }
        func dist(_ p: LabColor, _ q: LabColor) -> Double {
            let dl = p.l - q.l, da = p.a - q.a, db = p.b - q.b
            return (dl * dl + da * da + db * db).squareRoot()
        }
        func smooth(_ e0: Double, _ e1: Double, _ v: Double) -> Double {
            let t = max(0, min(1, (v - e0) / (e1 - e0)))
            return t * t * (3 - 2 * t)
        }
        let limit = ColorCalibrator.maxLightness
        for y in y0..<y1 {
            for x in x0..<x1 {
                let i = (y * width + x) * 4
                guard original[i + 3] > 0 else { continue }
                let m = mask.map { Double($0[y * width + x]) / 255 } ?? 1
                guard m > 0.02 else { continue }
                let p = CGPoint(x: CGFloat(x) + 0.5, y: CGFloat(y) + 0.5)
                let lab = Self.toLab(original[i], original[i + 1], original[i + 2])
                var dl = 0.0, da = 0.0, db = 0.0, total = 0.0
                for f in fixes {
                    guard f.zone.contains(p) else { continue }
                    let d1 = dist(lab, f.measured)
                    let d2 = f.others.map { dist(lab, $0) }.min() ?? 40
                    let denom = d1 * d1 + d2 * d2
                    guard denom > 0 else { continue }
                    var w = smooth(0.4, 0.7, d2 * d2 / denom)
                    if d1 > 45 { w *= max(0, (60 - d1) / 15) }
                    w *= m
                    w *= Double(min(1, f.zone.edge(p) / f.zone.band))
                    guard w > 0.001 else { continue }
                    dl += w * max(-limit, min(limit, f.reference.l - f.measured.l))
                    da += w * (f.reference.a - f.measured.a)
                    db += w * (f.reference.b - f.measured.b)
                    total += w
                }
                guard total > 0.001 else { continue }
                if total > 1 { dl /= total; da /= total; db /= total }
                let (r, g, b) = Self.toRGB(LabColor(l: lab.l + dl, a: lab.a + da, b: lab.b + db))
                data[i] = r; data[i + 1] = g; data[i + 2] = b
            }
        }
    }

    var image: UIImage? {
        var copy = data
        return copy.withUnsafeMutableBytes { buf -> UIImage? in
            guard let ctx = CGContext(data: buf.baseAddress, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
                                      space: CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB(),
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue),
                  let cg = ctx.makeImage() else { return nil }
            return UIImage(cgImage: cg)
        }
    }
}
