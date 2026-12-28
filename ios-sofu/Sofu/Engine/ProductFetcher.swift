import Foundation
import SwiftUI
import UIKit
import WebKit

/// Title and main pictures of a product page.
nonisolated struct ProductPage: Sendable, Equatable {
    var title: String
    var images: [URL]
    var price: String
    var brand: String?
    var color: String?
    var material: String?
    var listedSize: String?

    var listedDetails: String {
        [color, material, listedSize.map { "页面尺码 " + $0 }].compactMap { $0 }.joined(separator: " · ")
    }
}

/// Reads product pages. JD: the phone first, then our backend. Other shops: the page's own og tags.
nonisolated enum ProductFetcher {
    static let mobileUA = "Mozilla/5.0 (iPhone; CPU iPhone OS 18_0 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.0 Mobile/15E148 Safari/604.1"

    static func jd(_ url: URL) async -> ProductPage? {
        if let page = await jdOnPhone(url), !page.images.isEmpty, page.title.count >= 2 { return page }
        return await jdFromBackend(url)
    }

    private static func html(_ url: URL) async -> (String, URL)? {
        var request = URLRequest(url: url)
        request.timeoutInterval = 9
        request.setValue(mobileUA, forHTTPHeaderField: "User-Agent")
        request.setValue("zh-CN,zh;q=0.9", forHTTPHeaderField: "Accept-Language")
        guard let (data, response) = try? await URLSession.shared.data(for: request),
              let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode) else { return nil }
        return (String(decoding: data.prefix(600_000), as: UTF8.self), response.url ?? url)
    }

    private static func jdOnPhone(_ url: URL) async -> ProductPage? {
        var target = url
        // Short links (3.cn, u.jd.com) redirect to the item; follow them first to find the id.
        if jdItemId(url) == nil, let (_, final) = await html(url) { target = final }
        if let id = jdItemId(target), let mobile = URL(string: "https://item.m.jd.com/product/\(id).html") { target = mobile }
        guard let (page, _) = await html(target) else { return nil }
        var title = first(#"<meta[^>]+property=["']og:title["'][^>]+content=["']([^"']+)"#, in: page)
            ?? first(#"<title[^>]*>([^<]{2,200})</title>"#, in: page) ?? ""
        title = cleanTitle(title)
        var images: [URL] = []
        var seen = Set<String>()
        let og = first(#"<meta[^>]+property=["']og:image["'][^>]+content=["']([^"']+)"#, in: page)
        let candidates = [og].compactMap { $0 } + all(#"(?:https?:)?//[a-z0-9.]*360buyimg\.com/[^"'\s)>]+?\.(?:jpg|jpeg|png|webp)"#, in: page)
        for raw in candidates {
            var c = raw.hasPrefix("//") ? "https:" + raw : raw
            guard c.contains("jfs/") else { continue }
            c = c.replacingOccurrences(of: #"/s\d+x\d+_jfs/"#, with: "/s800x800_jfs/", options: .regularExpression)
            let key = c.components(separatedBy: "jfs/").last ?? c
            guard !seen.contains(key), let u = URL(string: c) else { continue }
            seen.insert(key)
            images.append(u)
            if images.count >= 4 { break }
        }
        let price = first(#""(?:jdPrice|price)"\s*:\s*"?(\d+(?:\.\d+)?)"#, in: page) ?? ""
        #if DEBUG
        print("jd_phone title=\(title.count) images=\(images.count)")
        #endif
        return title.isEmpty && images.isEmpty ? nil : ProductPage(title: title, images: images, price: price)
    }

    nonisolated private struct BackendAnswer: Decodable, Sendable {
        var ok: Bool
        var title: String
        var images: [String]
        var price: String
    }

    private static func jdFromBackend(_ url: URL) async -> ProductPage? {
        var comps = URLComponents(string: "\(Backend.baseURL)/v1/product")
        comps?.queryItems = [URLQueryItem(name: "url", value: url.absoluteString)]
        guard let api = comps?.url,
              let (data, _) = try? await URLSession.shared.data(from: api),
              let a = try? JSONDecoder().decode(BackendAnswer.self, from: data), a.ok
        else { return nil }
        #if DEBUG
        print("jd_backend title=\(a.title.count) images=\(a.images.count)")
        #endif
        return ProductPage(title: a.title, images: a.images.compactMap(URL.init(string:)), price: a.price)
    }

    /// Public metadata only. Do not resolve linked graphs or combine multiple variants.
    static func generic(_ url: URL) async -> ProductPage? {
        guard ["http", "https"].contains(url.scheme?.lowercased() ?? ""), url.host != nil,
              url.user == nil, url.password == nil, let (page, final) = await html(url) else { return nil }
        func text(_ value: Any?) -> String? {
            guard let s = (value as? String)?.trimmingCharacters(in: .whitespacesAndNewlines),
                  !s.isEmpty, s.count <= 300 else { return nil }
            return s
        }
        func attribute(_ name: String, _ tag: String) -> String? {
            first("\\s" + name + #"\s*=\s*"([^"]*)""#, in: tag)
                ?? first("\\s" + name + #"\s*=\s*'([^']*)'"#, in: tag)
        }
        var meta: [String: String] = [:]
        for tag in all(#"<meta\s[^>]*>"#, in: page).prefix(256) {
            guard let key = attribute("property", tag)?.lowercased(), meta[key] == nil,
                  let value = attribute("content", tag) else { continue }
            meta[key] = value.replacingOccurrences(of: "&amp;", with: "&")
        }
        typealias Object = [String: Any]
        var products: [Object] = []
        for script in all(#"(?s)<script\b[^>]*>.*?</script\s*>"#, in: page).prefix(128) {
            guard let end = script.firstIndex(of: ">"),
                  attribute("type", String(script[...end]))?.lowercased() == "application/ld+json",
                  let start = script.lastIndex(of: "<"), start > end,
                  let json = try? JSONSerialization.jsonObject(with: Data(script[script.index(after: end)..<start].utf8)) else { continue }
            let roots = json as? [Object] ?? [json as? Object ?? [:]]
            for node in roots + roots.flatMap({ $0["@graph"] as? [Object] ?? [] }) {
                let types = node["@type"] as? [String] ?? [node["@type"] as? String ?? ""]
                if types.contains(where: { ["Product", "https://schema.org/Product", "http://schema.org/Product"].contains($0) }) {
                    products.append(node)
                }
            }
        }
        let product = products.count == 1 ? products[0] : [:]
        let title = cleanTitle(text(product["name"]) ?? text(meta["og:title"])
            ?? first(#"<title[^>]*>([^<]{2,200})</title>"#, in: page) ?? "")
        var images: [URL] = []
        func image(_ raw: Any?) -> URL? {
            guard let value = raw as? String, !value.isEmpty,
                  let u = URL(string: value, relativeTo: final)?.absoluteURL,
                  u.scheme == "https", u.host != nil, u.user == nil, u.password == nil, u.port == nil else { return nil }
            return u
        }
        // Only same-origin images from the new JSON path. Keep existing OG CDN support.
        let refs = product["image"] as? [Any] ?? [product["image"]].compactMap { $0 }
        for ref in refs.prefix(8) {
            let object = ref as? Object
            if let u = image(object?["contentUrl"] ?? object?["url"] ?? ref), u.host == final.host {
                images.append(u)
                break
            }
        }
        if images.isEmpty, let og = image(meta["og:image"]) {
            // Do not expand cross-host downloads beyond the existing OG path.
            let legacy = first(#"<meta[^>]+property=["']og:image["'][^>]+content=["']([^"']+)"#, in: page)
            if og.host == final.host || image(legacy) == og { images.append(og) }
        }
        guard !title.isEmpty || !images.isEmpty else { return nil }
        let brand = text((product["brand"] as? Object)?["name"]) ?? text(product["brand"])
        return ProductPage(title: title, images: images, price: "",
                           brand: brand ?? text(meta["product:brand"]), color: text(product["color"]) ?? text(meta["product:color"]),
                           material: text(product["material"]) ?? text(meta["product:material"]),
                           listedSize: text(product["size"]) ?? text(meta["product:size"]))
    }

    static func download(_ url: URL) async -> UIImage? {
        var request = URLRequest(url: url)
        request.timeoutInterval = 12
        request.setValue(mobileUA, forHTTPHeaderField: "User-Agent")
        guard let (data, _) = try? await URLSession.shared.data(for: request) else { return nil }
        return ImageCache.downsampled(data)
    }

    static func jdItemId(_ url: URL) -> String? {
        if let id = first(#"(\d{5,})\.html"#, in: url.path) { return id }
        let q = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems
        return q?.first { $0.name == "sku" || $0.name == "wareId" }?.value
    }

    static func cleanTitle(_ raw: String) -> String {
        var t = raw
        for cut in ["-京东", "- 京东", "_京东", "【行情 报价 价格 评测】", "【图片 价格 品牌 报价】", "-淘宝网", "-tmall.com天猫", "-天猫Tmall.com", "-天猫", "- 淘宝"] {
            if let r = t.range(of: cut), r.lowerBound > t.startIndex { t = String(t[..<r.lowerBound]) }
        }
        t = t.replacingOccurrences(of: "&amp;", with: "&").replacingOccurrences(of: "&quot;", with: "\"")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let generic = ["京东", "京东商城", "淘宝", "天猫", "淘宝网", "登录", "安全验证", "页面不存在", "商品详情"]
        return generic.contains(t) ? "" : t
    }

    static func first(_ pattern: String, in s: String) -> String? {
        guard let re = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]),
              let m = re.firstMatch(in: s, range: NSRange(s.startIndex..., in: s)) else { return nil }
        let idx = m.numberOfRanges > 1 ? 1 : 0
        guard let r = Range(m.range(at: idx), in: s) else { return nil }
        return String(s[r])
    }

    static func all(_ pattern: String, in s: String) -> [String] {
        guard let re = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) else { return [] }
        return re.matches(in: s, range: NSRange(s.startIndex..., in: s)).compactMap { Range($0.range, in: s).map { String(s[$0]) } }
    }
}

/// Taobao / Tmall pages render in the browser only, so they load in a hidden web view on the phone.
/// When the shop asks for a slider check or sign-in, `needsUser` turns on and the page is shown to the user.
@Observable
final class TaobaoFetcher: NSObject, WKNavigationDelegate {
    let webView: WKWebView
    var active = false
    var needsUser = false
    private var continuation: CheckedContinuation<ProductPage?, Never>?
    private var poll: Task<Void, Never>?
    private var startedAt = Date.now
    /// Bumped on every fetch/cancel so a stale `check()` still awaiting JS
    /// cannot finish the next fetch's continuation with the old page.
    private var generation = 0

    override init() {
        let config = WKWebViewConfiguration()
        config.websiteDataStore = .default()
        webView = WKWebView(frame: CGRect(x: 0, y: 0, width: 390, height: 844), configuration: config)
        webView.customUserAgent = ProductFetcher.mobileUA
        super.init()
        webView.navigationDelegate = self
    }

    func fetch(_ url: URL) async -> ProductPage? {
        cancel()
        generation += 1
        let gen = generation
        active = true
        needsUser = false
        startedAt = .now
        webView.load(URLRequest(url: url))
        let page = await withCheckedContinuation { (c: CheckedContinuation<ProductPage?, Never>) in
            continuation = c
            poll = Task { [weak self] in
                while !Task.isCancelled {
                    try? await Task.sleep(for: .seconds(1))
                    await self?.check(gen)
                }
            }
        }
        active = false
        needsUser = false
        return page
    }

    /// The user closed the check page without finishing.
    func cancel() {
        generation += 1
        finish(nil)
    }

    private func finish(_ page: ProductPage?) {
        poll?.cancel()
        poll = nil
        if let c = continuation {
            continuation = nil
            c.resume(returning: page)
        }
    }

    private static let script = """
    (function(){
      var href = location.href;
      var text = document.body ? document.body.innerText.slice(0, 300) : '';
      var imgs = [];
      var og = document.querySelector('meta[property="og:image"]');
      if (og && og.content) imgs.push(og.content);
      document.querySelectorAll('img').forEach(function(i){
        var s = i.currentSrc || i.src || i.getAttribute('data-src') || '';
        if (/alicdn\\.com|taobaocdn|tbcdn/.test(s) && (i.naturalWidth >= 300 || i.width >= 200)) imgs.push(s);
      });
      var titleEl = document.querySelector('[class*="mainTitle"], [class*="ItemTitle"], [class*="title--"], .title, h1');
      var captcha = !!document.querySelector('#nc_1_n1z, .nc_iconfont, #baxia-dialog-content, iframe[src*="punish"], #nocaptcha')
        || /punish|captcha|x5sec|_____tmd_____/.test(href) || /滑动|拖动|验证/.test(text);
      var login = /login\\.(taobao|tmall)\\.com|havanaone|login\\.m\\.taobao/.test(href);
      return JSON.stringify({ title: document.title || '', h1: titleEl ? titleEl.innerText.slice(0, 120) : '',
        imgs: imgs.slice(0, 40), captcha: captcha, login: login });
    })()
    """

    nonisolated private struct Snapshot: Decodable, Sendable {
        var title: String
        var h1: String
        var imgs: [String]
        var captcha: Bool
        var login: Bool
    }

    private func check(_ gen: Int) async {
        guard gen == generation, continuation != nil else { return }
        guard let raw = try? await webView.evaluateJavaScript(Self.script) as? String,
              let snap = try? JSONDecoder().decode(Snapshot.self, from: Data(raw.utf8)) else { return }
        guard gen == generation, continuation != nil else { return }
        if snap.captcha || snap.login {
            if !needsUser {
                #if DEBUG
                print("taobao_needs_user captcha=\(snap.captcha) login=\(snap.login)")
                #endif
                needsUser = true
            }
            return
        }
        // The check is gone: clear the latch so the >20s timeout below can fire
        // again instead of polling forever when the page has no main picture.
        needsUser = false
        let title = ProductFetcher.cleanTitle(snap.h1.count > 4 ? snap.h1 : snap.title)
        var seen = Set<String>()
        var images: [URL] = []
        for var s in snap.imgs {
            if s.hasPrefix("//") { s = "https:" + s }
            // Drop the size suffix to get the original picture: ...jpg_440x440q90.jpg → ...jpg
            if let r = s.range(of: #"\.(jpg|jpeg|png)_.*$"#, options: .regularExpression) {
                let ext = s[r].split(separator: "_").first.map(String.init) ?? ".jpg"
                s = String(s[..<r.lowerBound]) + ext
            }
            guard !seen.contains(s), let u = URL(string: s) else { continue }
            seen.insert(s)
            images.append(u)
            if images.count >= 4 { break }
        }
        let waited = Date.now.timeIntervalSince(startedAt)
        if (!title.isEmpty && !images.isEmpty) || (waited > 20 && !needsUser) {
            #if DEBUG
            print("taobao_read title=\(title.count) images=\(images.count) waited=\(Int(waited))")
            #endif
            finish(title.isEmpty && images.isEmpty ? nil : ProductPage(title: title, images: images, price: ""))
        }
    }
}

/// Shows the fetcher's web view (hidden while it reads, full screen when the user must slide).
struct WebHost: UIViewRepresentable {
    let webView: WKWebView
    func makeUIView(context: Context) -> WKWebView { webView }
    func updateUIView(_ uiView: WKWebView, context: Context) {}
}
