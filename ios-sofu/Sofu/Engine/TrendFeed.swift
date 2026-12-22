import Foundation

/// 8.2: 当季趋势报告. The backend rebuilds it every Monday from the newest runway, street-style
/// and trend reporting in established fashion media; each element is backed by at least two
/// different publications. The phone only downloads it (nothing about the user is sent),
/// keeps a copy, and hands it to the stylist.
nonisolated struct TrendSource: Codable, Sendable, Hashable {
    var title: String
    var url: String
    var publisher: String
    var date: String
}

nonisolated struct TrendElement: Codable, Sendable, Hashable {
    var name: String
    var kind: String
    var stage: String
    var what: String
    var howToWear: String
    var pairsWith: String
    var avoid: String
    var sources: [TrendSource]

    var stageWord: String {
        switch stage {
        case "emerging": "新兴"
        case "rising": "上升"
        default: "普及"
        }
    }
}

nonisolated struct TrendReport: Codable, Sendable, Hashable {
    var version: Int
    var updated: String
    var season: String
    var summary: String
    var elements: [TrendElement]
    var fading: [String]
    var sourceCount: Int?

    /// Short lines for the home screen and older prompts, freshest elements first.
    var lines: [String] {
        let order = ["emerging": 0, "rising": 1, "mainstream": 2]
        return elements.sorted { (order[$0.stage] ?? 3) < (order[$1.stage] ?? 3) }
            .map { "\($0.name)：\($0.howToWear)" }
    }

    /// The block the stylist reads.
    var promptBlock: String {
        let rows = elements.map { e in
            let pubs = Array(Set(e.sources.map(\.publisher))).sorted().prefix(3).joined(separator: "、")
            return "- \(e.stageWord)｜\(e.name)：\(e.what) 日常借用：\(e.howToWear) 好搭：\(e.pairsWith)。注意：\(e.avoid)（\(pubs)）"
        }.joined(separator: "\n")
        return """
        【当季趋势报告】（\(season)，\(updated) 更新；每周一从秀场、街拍和时尚媒体自动更新，每条至少两家媒体佐证）
        本季气氛：\(summary)
        \(rows)
        \(fading.isEmpty ? "" : "正在退潮（不要当亮点用）：\(fading.joined(separator: "、"))")
        用法：要走在潮流前面，但他穿得出门。5 套里有 1–2 套借用一个当季元素，优先“新兴”和“上升”的，只借一处，用他衣橱里已有的单品表达；和他的风格或场合冲突就不借。借用时 highlight 点明“借了本季的…”。
        """
    }
}

@Observable
final class TrendFeed {
    static let shared = TrendFeed()

    private(set) var report: TrendReport?

    private static var cacheURL: URL { URL.applicationSupportDirectory.appending(path: "trend-report.json") }
    private let etagKey = "sofu.trends.etag"
    private let fetchedKey = "sofu.trends.fetchedAt"

    private init() {
        if let data = try? Data(contentsOf: Self.cacheURL),
           let r = try? JSONDecoder().decode(TrendReport.self, from: data) {
            report = r
        }
    }

    /// Checks at most every 12 hours; a weekly report means most checks answer 304.
    func refreshIfNeeded(force: Bool = false) async {
        let defaults = UserDefaults.standard
        let last = defaults.double(forKey: fetchedKey)
        if !force, report != nil, last > 0, Date().timeIntervalSince1970 - last < 12 * 3600 { return }
        guard let url = URL(string: "\(Backend.baseURL)/v1/trends") else { return }
        var request = URLRequest(url: url)
        request.timeoutInterval = 15
        if let tag = defaults.string(forKey: etagKey), report != nil {
            request.setValue(tag, forHTTPHeaderField: "If-None-Match")
        }
        do {
            let (data, response) = try await URLSession.shared.data(for: request)
            guard let http = response as? HTTPURLResponse else { return }
            if http.statusCode == 304 {
                defaults.set(Date().timeIntervalSince1970, forKey: fetchedKey)
                return
            }
            guard http.statusCode == 200, let r = try? JSONDecoder().decode(TrendReport.self, from: data),
                  !r.elements.isEmpty else { return }
            try? FileManager.default.createDirectory(at: URL.applicationSupportDirectory, withIntermediateDirectories: true)
            try? data.write(to: Self.cacheURL, options: .atomic)
            if let tag = http.value(forHTTPHeaderField: "ETag") { defaults.set(tag, forKey: etagKey) }
            defaults.set(Date().timeIntervalSince1970, forKey: fetchedKey)
            report = r
            #if DEBUG
            print("trend_report_loaded updated=\(r.updated) elements=\(r.elements.count)")
            #endif
        } catch {
            #if DEBUG
            print("trend_report_failed \(error.localizedDescription)")
            #endif
        }
    }
}
