import SwiftUI
import UIKit
import ImageIO

/// Screen images are decoded at most 1200 px on the long edge and the cache is capped, so a wardrobe of
/// a hundred full-resolution photos never holds gigabytes of pixels in memory (the 98-piece crash).
/// 8.3: decoding happens off the main thread (`load`), so scrolling a wardrobe of a hundred photos never
/// waits on JPEG decoding; views ask `cached` first and show a placeholder for the one frame it takes.
nonisolated enum ImageCache {
    nonisolated(unsafe) static let cache: NSCache<NSString, UIImage> = {
        let c = NSCache<NSString, UIImage>()
        c.totalCostLimit = 80 * 1024 * 1024
        c.countLimit = 150
        return c
    }()

    /// Long edge used for every on-screen picture: sharp on a full-width card, small enough for 150 in memory.
    static let screenEdge: CGFloat = 1000

    static func cached(_ ref: String) -> UIImage? { cache.object(forKey: ref as NSString) }

    /// Synchronous: only for the rare places outside a scrolling list.
    static func image(_ ref: String) -> UIImage? {
        if let hit = cached(ref) { return hit }
        return decodeAndStore(ref)
    }

    /// Decodes on a background thread.
    static func load(_ ref: String) async -> UIImage? {
        if let hit = cached(ref) { return hit }
        return await Task.detached(priority: .userInitiated) { decodeAndStore(ref) }.value
    }

    private static func decodeAndStore(_ ref: String) -> UIImage? {
        guard let img = decode(ref, maxEdge: screenEdge) else { return nil }
        let cost = Int(img.size.width * img.scale * img.size.height * img.scale * 4)
        cache.setObject(img, forKey: ref as NSString, cost: cost)
        return img
    }

    /// Thread-safe ImageIO thumbnail decode (never the full camera bitmap).
    static func decode(_ ref: String, maxEdge: CGFloat) -> UIImage? {
        if ref.hasPrefix("file:") {
            let url = URL.documentsDirectory.appending(path: String(ref.dropFirst(5)))
            guard let src = CGImageSourceCreateWithURL(url as CFURL, [kCGImageSourceShouldCache: false] as CFDictionary) else { return nil }
            let opts: [CFString: Any] = [
                kCGImageSourceCreateThumbnailFromImageAlways: true,
                kCGImageSourceCreateThumbnailWithTransform: true,
                kCGImageSourceShouldCacheImmediately: true,
                kCGImageSourceThumbnailMaxPixelSize: Int(maxEdge)
            ]
            guard let cg = CGImageSourceCreateThumbnailAtIndex(src, 0, opts as CFDictionary) else { return nil }
            return UIImage(cgImage: cg)
        }
        if ref.hasPrefix("symbol:") || ref.isEmpty { return nil }
        return UIImage(named: ref)
    }

    static func forget(_ ref: String) { cache.removeObject(forKey: ref as NSString) }

    /// Picked or downloaded photo data decoded at most `maxEdge` px on the long edge. A 48 MP photo decoded
    /// whole is about 190 MB of pixels; twenty of them at once (batch add) ran the app out of memory.
    static func downsampled(_ data: Data, maxEdge: CGFloat = 2048) -> UIImage? {
        guard let src = CGImageSourceCreateWithData(data as CFData, [kCGImageSourceShouldCache: false] as CFDictionary) else { return nil }
        let opts: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceThumbnailMaxPixelSize: Int(maxEdge)
        ]
        guard let cg = CGImageSourceCreateThumbnailAtIndex(src, 0, opts as CFDictionary) else { return nil }
        return UIImage(cgImage: cg)
    }
}

/// Shows an asset, a locally saved photo, or a "symbol:<sf name>" placeholder tinted with the item colour.
struct RefImage: View {
    let ref: String
    var tint: String? = nil
    @State private var loaded: UIImage?
    @State private var loadedRef: String?

    private var shown: UIImage? {
        if loadedRef == ref, let loaded { return loaded }
        return ImageCache.cached(ref)
    }

    var body: some View {
        Color.clear
            .overlay {
                if ref.hasPrefix("symbol:") {
                    GeometryReader { geo in
                        ZStack {
                            Palette.surface
                            if let tint {
                                Circle()
                                    .fill(Color(hexString: tint))
                                    .frame(width: min(geo.size.width, geo.size.height) * 0.5)
                                    .overlay(Circle().strokeBorder(Palette.hairline, lineWidth: 1))
                                    .offset(y: -min(geo.size.width, geo.size.height) * 0.04)
                            }
                            Image(systemName: String(ref.dropFirst(7)))
                                .font(.system(size: min(geo.size.width, geo.size.height) * 0.22, weight: .light))
                                .foregroundStyle(tint.map { Self.isDark($0) ? Palette.canvas : Palette.ink } ?? Palette.secondary)
                                .offset(y: -min(geo.size.width, geo.size.height) * 0.04)
                        }
                    }
                } else if let ui = shown {
                    Image(uiImage: ui).resizable().scaledToFill()
                } else {
                    Palette.hairline
                }
            }
            .clipped()
            .task(id: ref) {
                guard !ref.hasPrefix("symbol:"), ImageCache.cached(ref) == nil else { return }
                let img = await ImageCache.load(ref)
                guard !Task.isCancelled else { return }
                loaded = img
                loadedRef = ref
            }
    }

    static func isDark(_ hex: String) -> Bool {
        Insights.colourDistance(hex, "#000000") < 230
    }
}

struct Thumb: View {
    let ref: String
    var tint: String? = nil
    var width: CGFloat
    var height: CGFloat
    var radius: CGFloat = 10
    var body: some View {
        RefImage(ref: ref, tint: tint)
            .frame(width: width, height: height)
            .clipShape(RoundedRectangle(cornerRadius: radius, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: radius, style: .continuous).strokeBorder(Palette.hairline, lineWidth: 1))
    }
}

struct ColorDots: View {
    let items: [Item]
    var body: some View {
        HStack(spacing: 10) {
            ForEach(uniqueColors, id: \.self) { hex in
                Circle()
                    .fill(Color(hexString: hex))
                    .frame(width: 22, height: 22)
                    .overlay(Circle().strokeBorder(Palette.hairline, lineWidth: 1))
            }
        }
        .accessibilityLabel("这身的颜色：" + items.map(\.colorName).joined(separator: "、"))
    }

    private var uniqueColors: [String] {
        var seen: [String] = []
        for it in items where !seen.contains(it.color) { seen.append(it.color) }
        return Array(seen.prefix(5))
    }
}

struct AIBadge: View {
    var body: some View {
        Text("效果示意 · AI 生成")
            .font(.system(size: 11))
            .foregroundStyle(Palette.ink.opacity(0.75))
            .padding(.horizontal, 8)
            .padding(.vertical, 4)
            .background(Palette.canvas.opacity(0.85), in: Capsule())
    }
}

struct Hairline: View {
    var body: some View { Rectangle().fill(Palette.hairline).frame(height: 1) }
}

struct SheetHeader: View {
    let title: String
    var body: some View {
        Text(title)
            .font(.serif(26))
            .foregroundStyle(Palette.ink)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.top, 24)
    }
}
