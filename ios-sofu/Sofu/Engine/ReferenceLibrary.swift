import Foundation

/// 参考库: real outfits from fashion magazines, street-style reports and outfit bloggers, each broken
/// down into pieces, inside-out order, colours, silhouette and the move that makes it work. The backend
/// adds new ones twice a week and never replaces old ones, so the library keeps growing. The phone only
/// downloads it (nothing about the user is sent), keeps a copy, and every recommendation starts from it:
/// the AI stylist gets the references closest to this person and their wardrobe, and the rule fallback
/// picks the outfits that land closest to one of them.
nonisolated struct RefItem: Codable, Sendable, Hashable {
    var name: String
    var color: String
    var layer: String
}

nonisolated struct RefSource: Codable, Sendable, Hashable {
    var publisher: String
    var url: String
    var title: String
    var date: String
}

nonisolated struct RefLook: Codable, Sendable, Hashable, Identifiable {
    var id: String
    var family: String
    var title: String
    var items: [RefItem]
    var order: String
    var palette: [String]
    var silhouette: String
    var technique: String
    var why: String
    var season: String
    var formality: String
    /// 1–5: how wearable tomorrow. 5 = office or errands, 1 = editorial only. Older entries have none.
    var daily: Int?
    var source: RefSource

    var wearables: [RefItem] { items.filter { $0.layer != "accessory" } }

    /// Short name of where it comes from, e.g. "GQ" or "vogue.com".
    var publisherName: String {
        let p = source.publisher.lowercased()
        let names: [(String, String)] = [("vogue.com.cn", "Vogue 中国"), ("vogue", "Vogue"), ("gq.com.cn", "GQ 中国"), ("gq", "GQ"),
                                         ("harpersbazaar", "Harper's Bazaar"), ("elle", "ELLE"), ("whowhatwear", "Who What Wear"),
                                         ("highsnobiety", "Highsnobiety"), ("permanentstyle", "Permanent Style"), ("putthison", "Put This On"),
                                         ("dieworkwear", "Die, Workwear!"), ("esquire", "Esquire"), ("mrporter", "Mr Porter"),
                                         ("hypebeast", "Hypebeast"), ("popeye", "POPEYE"), ("dazed", "Dazed"), ("wwd", "WWD"),
                                         ("businessoffashion", "BoF"), ("nytimes", "纽约时报"), ("theguardian", "卫报"), ("instyle", "InStyle"),
                                         ("glamour", "Glamour"), ("marieclaire", "Marie Claire"), ("refinery29", "Refinery29")]
        return names.first { p.contains($0.0) }?.1 ?? source.publisher
    }

    /// Magazines and fashion desks, as opposed to outfit bloggers and street style (everything else).
    private static let magazineDomains = ["vogue", "gq", "harpersbazaar", "elle", "whowhatwear", "marieclaire", "instyle",
                                          "glamour", "esquire", "dazed", "wwd", "businessoffashion", "bof", "nytimes",
                                          "theguardian", "refinery29", "mrporter", "thepaper", "popeye", "cosmopolitan",
                                          "rayli", "modern-weekly", "ifeng", "sina", "163.com"]

    /// 9.0: the four sources each look fuses. Magazines give direction; bloggers and street style show it worn.
    var isMagazine: Bool {
        let p = (source.publisher + " " + source.url).lowercased()
        return Self.magazineDomains.contains { p.contains($0) }
    }

    /// "GQ·白T叠敞开牛津衬衫": what the outfit card says it borrowed.
    var label: String { "\(publisherName)·\(title)" }

    var formalityLevel: Double {
        switch formality {
        case "formal": 4.5
        case "smart": 3.2
        default: 2.0
        }
    }

    /// The line the stylist reads.
    func promptLine(_ tag: String) -> String {
        let pieces = items.map { "\($0.color == "未注明" ? "" : $0.color)\($0.name)" }.joined(separator: "、")
        return "\(tag)｜\(title)（\(publisherName) \(source.date)）从里到外：\(order)；单品：\(pieces)；配色：\(palette.joined(separator: "、"))；廓形：\(silhouette)；手法：\(technique)；好在：\(why)"
    }
}

nonisolated struct RefLibraryBody: Codable, Sendable {
    var version: Int
    var count: Int
    var updated: String
    var looks: [RefLook]
}

/// Matching real outfits to a wardrobe: by garment kind and colour words, no AI involved.
nonisolated enum RefMatch {
    /// Garment words, each folded to one token (English words from translated articles included).
    private static let garments: [(token: String, words: [String])] = [
        ("tee", ["T恤", "t恤", "T 恤", "短袖", "长袖T", "打底衫"]),
        ("polo", ["polo", "Polo", "POLO", "翻领T"]),
        ("shirt", ["衬衫", "牛津纺", "衬衣"]),
        ("turtleneck", ["高领"]),
        ("knit", ["毛衣", "针织衫", "羊毛衫", "羊绒衫", "套头针织", "针织"]),
        ("cardigan", ["开衫"]),
        ("vest", ["马甲"]),
        ("tank", ["吊带", "无袖"]),
        ("hoodie", ["卫衣", "连帽"]),
        ("sweatshirt", ["圆领卫衣"]),
        ("blazer", ["西装外套", "西服", "西装"]),
        ("jacket", ["夹克", "飞行员", "工装外套", "衬衫外套", "教练夹克", "牛仔外套"]),
        ("leather", ["皮夹克", "皮衣", "机车"]),
        ("coat", ["大衣", "长外套"]),
        ("trench", ["风衣"]),
        ("down", ["羽绒"]),
        ("fleece", ["抓绒", "摇粒绒"]),
        ("shell", ["冲锋衣", "防风"]),
        ("jeans", ["牛仔裤"]),
        ("trousers", ["西裤", "直筒裤", "阔腿裤", "宽裤", "长裤", "休闲裤"]),
        ("chinos", ["卡其裤", "斜纹裤", "奇诺"]),
        ("cargo", ["工装裤", "多口袋"]),
        ("track", ["运动裤", "卫裤", "束脚裤"]),
        ("shorts", ["短裤"]),
        ("skirt", ["半身裙", "半裙", "百褶裙", "长裙", "短裙", "马面裙", "迷你裙", "格纹裙"]),
        ("heels", ["高跟", "细跟", "猫跟", "船鞋"]),
        ("leggings", ["打底裤", "紧身裤"]),
        ("dress", ["连衣裙", "长裙装", "衬衫裙"]),
        ("loafer", ["乐福"]),
        ("boots", ["靴"]),
        ("derby", ["德比", "布洛克", "皮鞋", "牛津鞋"]),
        ("sneaker", ["板鞋", "球鞋", "帆布鞋", "小白鞋", "德训", "运动鞋"]),
        ("runner", ["跑鞋", "复古跑鞋", "训练鞋"]),
        ("flats", ["芭蕾", "玛丽珍", "平底鞋"]),
        ("sandal", ["凉鞋", "拖鞋", "勃肯"]),
        ("scarf", ["围巾", "丝巾"]),
        ("cap", ["帽"]),
        ("belt", ["腰带", "皮带"]),
        ("bag", ["包"]),
    ]

    private static let colours: [(token: String, words: [String])] = [
        ("black", ["黑"]), ("white", ["白", "奶油", "米白", "象牙"]), ("grey", ["灰", "炭"]),
        ("navy", ["藏青", "海军", "深蓝", "藏蓝"]), ("blue", ["蓝", "靛"]), ("camel", ["驼", "焦糖"]),
        ("beige", ["米色", "燕麦", "卡其", "沙色", "杏"]), ("brown", ["棕", "咖", "巧克力", "褐"]),
        ("burgundy", ["酒红", "勃艮第"]), ("red", ["红"]), ("olive", ["橄榄", "军绿", "墨绿"]),
        ("green", ["绿"]), ("pink", ["粉"]), ("yellow", ["黄", "芥末"]), ("purple", ["紫"]), ("orange", ["橙", "砖红"]),
    ]

    static func garmentTokens(_ text: String) -> Set<String> {
        var out = Set<String>()
        for g in garments where g.words.contains(where: { text.contains($0) }) { out.insert(g.token) }
        // A jacket word inside "牛仔外套" is not jeans; "牛仔裤" is.
        if out.contains("jacket") && text.contains("牛仔外套") { out.remove("jeans") }
        return out
    }

    static func colourTokens(_ text: String) -> Set<String> {
        var out = Set<String>()
        for c in colours where c.words.contains(where: { text.contains($0) }) { out.insert(c.token) }
        return out
    }

    /// The app's own garment kinds, folded onto the same tokens: every wardrobe piece has one.
    static func token(_ kind: GarmentKind) -> String {
        switch kind {
        case .down, .padded: "down"
        case .coat: "coat"
        case .trench: "trench"
        case .blazer: "blazer"
        case .jacket, .baseball: "jacket"
        case .zipHoodie, .hoodie: "hoodie"
        case .cardigan: "cardigan"
        case .vest: "vest"
        case .sweater, .knit: "knit"
        case .shirt: "shirt"
        case .polo: "polo"
        case .longTee, .tee: "tee"
        case .tank: "tank"
        case .jeans: "jeans"
        case .trousers, .casualPants: "trousers"
        case .sweatpants: "track"
        case .shorts: "shorts"
        case .leggings: "leggings"
        case .jumpsuit: "jumpsuit"
        case .dress: "dress"
        case .skirt, .miniSkirt, .longSkirt: "skirt"
        case .sneakers, .skate: "sneaker"
        case .leather: "derby"
        case .boots: "boots"
        case .heels: "heels"
        case .flats: "flats"
        case .sandals: "sandal"
        case .tote, .crossbody, .shoulder, .handbag, .backpack, .clutch, .waistBag: "bag"
        }
    }

    /// A reference piece's tokens: its words, plus the kind the app's own classifier gives the name.
    static func refTokens(_ name: String) -> Set<String> {
        tokenLock.lock()
        if let hit = tokenMemo[name] { tokenLock.unlock(); return hit }
        tokenLock.unlock()
        var out = garmentTokens(name)
        if let k = GarmentKind.infer(name: name, style: nil, sleeve: nil, tags: [], slot: nil) { out.insert(token(k)) }
        tokenLock.lock(); tokenMemo[name] = out; tokenLock.unlock()
        return out
    }

    /// 2000 references × 5 pieces are parsed once per launch, not once per pick.
    private nonisolated(unsafe) static var tokenMemo: [String: Set<String>] = [:]
    private static let tokenLock = NSLock()

    static func tokens(of item: Item) -> Set<String> {
        var out = garmentTokens(item.name)
        if let k = item.garmentKind { out.insert(token(k)) }
        return out
    }

    /// How much of the reference these pieces can actually reproduce (0…1).
    /// Garments carry most of it; colours the rest.
    static func affinity(_ look: RefLook, pieces: [(garments: Set<String>, colours: Set<String>)]) -> Double {
        let wear = look.wearables
        guard !wear.isEmpty else { return 0 }
        var hit = 0.0
        var known = 0
        for ref in wear {
            let g = refTokens(ref.name)
            guard !g.isEmpty else { continue }
            known += 1
            let c = colourTokens(ref.color + ref.name)
            if let best = pieces.filter({ !$0.garments.isDisjoint(with: g) }).max(by: { $0.colours.intersection(c).count < $1.colours.intersection(c).count }) {
                hit += c.isEmpty || !best.colours.isDisjoint(with: c) ? 1 : 0.65
            }
        }
        // Pieces the article named too vaguely ("内搭上衣") are left out, not counted as missing.
        guard known > 0 else { return 0 }
        let garmentShare = hit / Double(known)
        let palette = look.palette.map(colourTokens).filter { !$0.isEmpty }
        let allColours = pieces.reduce(into: Set<String>()) { $0.formUnion($1.colours) }
        let colourShare = palette.isEmpty ? garmentShare : Double(palette.filter { !$0.isDisjoint(with: allColours) }.count) / Double(palette.count)
        return 0.75 * garmentShare + 0.25 * colourShare
    }

    /// Distinct (garment, colour) pairs only: 980 pieces fold to a few hundred, so matching 2000
    /// references stays fast on a big wardrobe.
    static func pieces(_ items: [Item]) -> [(garments: Set<String>, colours: Set<String>)] {
        var seen = Set<String>()
        var out: [(garments: Set<String>, colours: Set<String>)] = []
        for item in items {
            let g = tokens(of: item), c = colourTokens("\(item.colorName) \(item.name)")
            let key = g.sorted().joined(separator: ",") + "|" + c.sorted().joined(separator: ",")
            if seen.insert(key).inserted { out.append((g, c)) }
        }
        return out
    }

    static func season(coldest: Int?, date: Date) -> String {
        if let c = coldest {
            if c <= 6 { return "winter" }
            if c >= 22 { return "summer" }
        }
        let m = Calendar.current.component(.month, from: date)
        switch m {
        case 3...5: return "spring"
        case 6...8: return "summer"
        case 9...11: return "fall"
        default: return "winter"
        }
    }

    private static func seasonFit(_ look: String, _ now: String) -> Double {
        if look == "all" || look == now { return 0.3 }
        let near: [String: Set<String>] = ["spring": ["fall"], "fall": ["spring", "winter"], "winter": ["fall"], "summer": ["spring"]]
        return near[now]?.contains(look) == true ? 0.05 : -0.8
    }

    /// The references this person can actually wear today, best first:
    /// close to their style families, right for the season and occasion, reproducible from their wardrobe.
    static func pick(_ all: [RefLook], families: [String], formality: Int, season: String,
                     wardrobe: [Item], limit: Int = 12) -> [(look: RefLook, fit: Double)] {
        guard !all.isEmpty else { return [] }
        let owned = pieces(wardrobe)
        let scored: [(RefLook, Double, Double)] = all.map { look in
            let aff = affinity(look, pieces: owned)
            var s = 1.6 * aff + seasonFit(look.season, season)
            s -= 0.25 * abs(look.formalityLevel - Double(formality))
            if let i = families.firstIndex(of: look.family) { s += i == 0 ? 0.8 : 0.55 }
            // Everyday-wearable references first; editorial-only ones stay out of the pick.
            if let d = look.daily { s += d >= 4 ? 0.25 : (d <= 2 ? -1.0 : 0) }
            return (look, s, aff)
        }
        .filter { $0.2 >= 0.45 }
        .sorted { $0.1 > $1.1 }
        // No more than four from one family and two from one article, so the five looks can differ.
        var perFamily: [String: Int] = [:]
        var perSource: [String: Int] = [:]
        var out: [(look: RefLook, fit: Double)] = []
        // 9.0: magazines and bloggers/street style weigh the same: half the picks from each pool, taken in
        // turn, so every day's stylist has both to fuse. A pool that runs short leaves its room to the other.
        let mags = scored.filter { $0.0.isMagazine }, street = scored.filter { !$0.0.isMagazine }
        var mi = 0, si = 0, takeMag = true
        func next(_ pool: [(RefLook, Double, Double)], _ i: inout Int) -> (RefLook, Double)? {
            while i < pool.count {
                let (look, s, _) = pool[i]; i += 1
                guard perFamily[look.family, default: 0] < 4, perSource[look.source.url, default: 0] < 2 else { continue }
                return (look, s)
            }
            return nil
        }
        while out.count < limit {
            let got = takeMag ? (next(mags, &mi) ?? next(street, &si)) : (next(street, &si) ?? next(mags, &mi))
            guard let (look, s) = got else { break }
            perFamily[look.family, default: 0] += 1
            perSource[look.source.url, default: 0] += 1
            out.append((look, s))
            takeMag.toggle()
        }
        return out
    }

    /// The reference an outfit lands closest to, with how close (0…1).
    static func closest(_ outfit: [Item], among refs: [RefLook]) -> (look: RefLook, fit: Double)? {
        let mine = pieces(outfit.filter { $0.slot != .acc && $0.slot != .bag })
        guard !mine.isEmpty else { return nil }
        let mineGarments = mine.reduce(into: Set<String>()) { $0.formUnion($1.garments) }
        var best: (RefLook, Double)?
        for look in refs {
            let forward = affinity(look, pieces: mine)
            // And the other way: an outfit with pieces the reference does not have is further from it.
            let refGarments = look.wearables.reduce(into: Set<String>()) { $0.formUnion(refTokens($1.name)) }
            let back = mineGarments.isEmpty ? 0 : Double(mineGarments.intersection(refGarments).count) / Double(mineGarments.count)
            let fit = 0.65 * forward + 0.35 * back
            if fit > (best?.1 ?? 0) { best = (look, fit) }
        }
        return best
    }
}

@Observable
final class ReferenceLibrary {
    static let shared = ReferenceLibrary()

    private(set) var looks: [RefLook] = []
    private(set) var updated: String?

    private static var cacheURL: URL { URL.applicationSupportDirectory.appending(path: "reference-looks.json") }
    private let etagKey = "sofu.looks.etag"
    private let fetchedKey = "sofu.looks.fetchedAt"

    private init() {
        if let data = try? Data(contentsOf: Self.cacheURL),
           let body = try? JSONDecoder().decode(RefLibraryBody.self, from: data) {
            looks = body.looks
            updated = body.updated
        }
    }

    /// Checks at most every 12 hours; most checks answer 304.
    func refreshIfNeeded(force: Bool = false) async {
        let defaults = UserDefaults.standard
        let last = defaults.double(forKey: fetchedKey)
        if !force, !looks.isEmpty, last > 0, Date().timeIntervalSince1970 - last < 12 * 3600 { return }
        guard let url = URL(string: "\(Backend.baseURL)/v1/looks") else { return }
        var request = URLRequest(url: url)
        request.timeoutInterval = 20
        if let tag = defaults.string(forKey: etagKey), !looks.isEmpty {
            request.setValue(tag, forHTTPHeaderField: "If-None-Match")
        }
        do {
            let (data, response) = try await URLSession.shared.data(for: request)
            guard let http = response as? HTTPURLResponse else { return }
            if http.statusCode == 304 {
                defaults.set(Date().timeIntervalSince1970, forKey: fetchedKey)
                return
            }
            guard http.statusCode == 200, let body = try? JSONDecoder().decode(RefLibraryBody.self, from: data) else { return }
            defaults.set(Date().timeIntervalSince1970, forKey: fetchedKey)
            // An empty library (still being seeded) is not cached, so the next check tries again.
            guard !body.looks.isEmpty else { return }
            try? FileManager.default.createDirectory(at: URL.applicationSupportDirectory, withIntermediateDirectories: true)
            try? data.write(to: Self.cacheURL, options: .atomic)
            if let tag = http.value(forHTTPHeaderField: "ETag") { defaults.set(tag, forKey: etagKey) }
            looks = body.looks
            updated = body.updated
            #if DEBUG
            print("reference_library_loaded count=\(body.looks.count) updated=\(body.updated)")
            #endif
        } catch {
            #if DEBUG
            print("reference_library_failed \(error.localizedDescription)")
            #endif
        }
    }
}
