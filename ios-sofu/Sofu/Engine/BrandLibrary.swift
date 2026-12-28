import Foundation

/// Where the read-only size library lives. Preview while developing, published for release.
nonisolated enum Backend {
    #if DEBUG && SOFU_PRIVATE_PREVIEW
    static let previewSlot: String? = {
        switch Bundle.main.bundleIdentifier {
        case "app.rork.dojuuirdwahcwtvkk8ilb.preview.a": return "a"
        case "app.rork.dojuuirdwahcwtvkk8ilb.preview.b": return "b"
        default: return nil
        }
    }()
    static let baseURL = previewSlot == nil ? "https://invalid.invalid" : "https://dojuuirdwahcwtvkk8ilb-web-sofu-api.rork.live"
    final class NoRedirect: NSObject, URLSessionTaskDelegate {
        func urlSession(_ session: URLSession, task: URLSessionTask,
                        willPerformHTTPRedirection response: HTTPURLResponse,
                        newRequest request: URLRequest,
                        completionHandler: @escaping @Sendable (URLRequest?) -> Void) {
            completionHandler(nil)
        }
    }
    #elseif DEBUG
    static let baseURL = "https://dojuuirdwahcwtvkk8ilb-web-sofu-api.rork.live"
    #else
    static let baseURL = "https://sofu-outfit.rork.app"
    #endif
}

nonisolated struct SizeRow: Codable, Sendable, Hashable {
    var size: String
    var labels: [String: String]?
    var chest: [Double]?
    var waist: [Double]?
    var hips: [Double]?
    var shoulder: [Double]?
    var neck: [Double]?
    var foot: [Double]?

    func range(_ key: String) -> [Double]? {
        switch key {
        case "chest": chest
        case "waist": waist
        case "hips": hips
        case "shoulder": shoulder
        case "neck": neck
        default: foot
        }
    }

    func label(_ system: String?) -> String {
        guard let system, let l = labels?[system] else { return size }
        return l
    }

    /// True when `text` names this row in any label system.
    func matches(_ text: String) -> Bool {
        let t = text.trimmingCharacters(in: .whitespaces).uppercased()
        if size.uppercased() == t { return true }
        return labels?.values.contains { $0.uppercased() == t } ?? false
    }
}

nonisolated struct SizeChart: Codable, Sendable, Hashable {
    var id: String
    var line: String
    var category: String
    var keys: [String]
    var rows: [SizeRow]
}

nonisolated struct BrandLine: Codable, Sendable, Hashable {
    var system: String
    var bottomSystem: String?
    var runs: Double
    var cut: String
    var note: String
}

nonisolated struct BrandEntry: Codable, Sendable, Hashable, Identifiable {
    var id: String
    var name: String
    var aliases: [String]
    var tier: String
    var women: BrandLine?
    var men: BrandLine?
    var shoeRuns: Double?
    var shoeNote: String?

    var isLuxury: Bool { tier == "luxury" }
    func line(_ l: String) -> BrandLine? { l == "men" ? (men ?? women) : (women ?? men) }
}

nonisolated struct SizeLibrary: Codable, Sendable {
    var version: Int
    var updated: String
    var source: String
    var charts: [SizeChart]
    var brands: [BrandEntry]

    func chart(line: String, category: String) -> SizeChart? {
        let l = line == "men" ? "men" : "women"
        var cat = category
        if l == "women" && (cat == "shirt" || cat == "suit") { cat = "top" }
        if l == "men" && cat == "dress" { cat = "top" }
        return charts.first { $0.id == "\(l)-\(cat)" } ?? charts.first { $0.id == "\(l)-top" }
    }

    /// Longest brand name or alias found in `text` (case and spaces ignored).
    func findBrand(in text: String) -> BrandEntry? {
        let hay = text.lowercased().replacingOccurrences(of: " ", with: "")
        var best: (BrandEntry, Int)?
        for b in brands {
            for n in [b.name] + b.aliases {
                let k = n.lowercased().replacingOccurrences(of: " ", with: "")
                guard k.count >= 2, hay.contains(k) else { continue }
                if k.count > (best?.1 ?? 0) { best = (b, k.count) }
            }
        }
        return best?.0
    }
}

/// Keeps the whole brand library on the phone. Bundled copy first, then a weekly refresh
/// with If-None-Match. Only brand charts travel; nothing about the user is sent.
@Observable
final class BrandLibrary {
    static let shared = BrandLibrary()

    private(set) var library: SizeLibrary

    private static var cacheURL: URL { URL.applicationSupportDirectory.appending(path: "size-library.json") }
    private let etagKey = "sofu.library.etag"
    private let fetchedKey = "sofu.library.fetchedAt"

    private init() {
        if let data = try? Data(contentsOf: Self.cacheURL),
           let lib = try? JSONDecoder().decode(SizeLibrary.self, from: data) {
            library = lib
        } else {
            library = Self.bundled()
        }
    }

    /// Brands shipped with the app (used for one spelling per brand).
    nonisolated static var bundledBrands: [BrandEntry] { bundled().brands }

    nonisolated private static func bundled() -> SizeLibrary {
        if let url = Bundle.main.url(forResource: "size-library", withExtension: "json"),
           let data = try? Data(contentsOf: url),
           let lib = try? JSONDecoder().decode(SizeLibrary.self, from: data) {
            return lib
        }
        return SizeLibrary(version: 0, updated: "", source: "", charts: [], brands: [])
    }

    func refreshIfNeeded(force: Bool = false) async {
        let defaults = UserDefaults.standard
        let last = defaults.double(forKey: fetchedKey)
        if !force, last > 0, Date().timeIntervalSince1970 - last < 7 * 86_400 { return }
        guard let url = URL(string: "\(Backend.baseURL)/v1/library") else { return }
        var request = URLRequest(url: url)
        request.timeoutInterval = 15
        if let tag = defaults.string(forKey: etagKey),
           FileManager.default.fileExists(atPath: Self.cacheURL.path()) {
            request.setValue(tag, forHTTPHeaderField: "If-None-Match")
        }
        do {
            let (data, response) = try await URLSession.shared.data(for: request)
            guard let http = response as? HTTPURLResponse else { return }
            if http.statusCode == 304 {
                defaults.set(Date().timeIntervalSince1970, forKey: fetchedKey)
                return
            }
            guard http.statusCode == 200, let lib = try? JSONDecoder().decode(SizeLibrary.self, from: data) else { return }
            try? FileManager.default.createDirectory(at: URL.applicationSupportDirectory, withIntermediateDirectories: true)
            try? data.write(to: Self.cacheURL, options: .atomic)
            if let tag = http.value(forHTTPHeaderField: "ETag") { defaults.set(tag, forKey: etagKey) }
            defaults.set(Date().timeIntervalSince1970, forKey: fetchedKey)
            library = lib
            #if DEBUG
            print("library_refreshed brands=\(lib.brands.count)")
            #endif
        } catch {
            #if DEBUG
            print("library_refresh_failed \(error.localizedDescription)")
            #endif
        }
    }
}
