import Foundation

/// 任务五：一张照片（或一天穿着）读出的风格标签，取值都在固定词表里。
nonisolated struct StyleTagSet: Codable, Sendable, Hashable {
    var styles: [String] = []
    var colors: [String] = []
    var materials: [String] = []
    var fits: [String] = []

    var isEmpty: Bool { styles.isEmpty && colors.isEmpty && materials.isEmpty && fits.isEmpty }
}

/// 一条带时间的证据：建档穿搭照（photo）或日历图鉴里收藏的一天（journal）。
nonisolated struct StyleTagEvidence: Codable, Sendable, Hashable {
    var date: String
    /// photo / journal
    var source: String
    /// work / weekend
    var scene: String
    var tags: StyleTagSet
    /// Stable local photo reference for own-photo evidence; nil on legacy records.
    var photoRef: String? = nil
    /// Journal entry identity makes short-term evidence independently replaceable/removable.
    var journalEntryID: String? = nil
}

/// 一条画像轨道：各词 0–1 的偏好强度（最高的为 1）。
nonisolated struct StyleTrack: Sendable, Hashable {
    /// workday / weekend
    var kind: String
    var styles: [String: Double] = [:]
    var colors: [String: Double] = [:]
    var materials: [String: Double] = [:]
    var fits: [String: Double] = [:]

    static func top(_ d: [String: Double], _ n: Int) -> [String] {
        d.filter { $0.value >= 0.2 }.sorted { $0.value != $1.value ? $0.value > $1.value : $0.key < $1.key }.prefix(n).map(\.key)
    }
}

nonisolated struct StyleTracks: Sendable, Hashable {
    var workday: StyleTrack
    var weekend: StyleTrack

    /// 周一到周五取工作日画像，周末取周末画像。
    func track(for dateKey: String) -> StyleTrack {
        StyleProfileEngine.isWorkday(dateKey) ? workday : weekend
    }
}

/// Authorization is evaluated for the specific data use, not inferred from another AI permission.
nonisolated enum StyleDataUseAuthorization {
    static func mayAnalyzeOwnPortrait(portraitConsent: Bool?) -> Bool { portraitConsent == true }
    static func mayAnalyzeJournalOutfit(journalConsent: Bool?) -> Bool { journalConsent == true }
    static func mayAnalyzeLikedReferences(referencePhotoConsent: Bool?) -> Bool { referencePhotoConsent == true }
    static func mayCheckPortraitChangeFromJournal(journalConsent: Bool?, portraitConsent: Bool?) -> Bool {
        mayAnalyzeJournalOutfit(journalConsent: journalConsent) &&
        mayAnalyzeOwnPortrait(portraitConsent: portraitConsent)
    }
}

nonisolated enum StyleProfileEngine {
    // 词表：风格前五个和首页风格选择一致，能直接对上锚点；后三个只作记录。
    static let styles = ["干练", "温柔", "慵懒", "复古", "极简", "街头", "运动", "甜美"]
    static let colors = ["黑", "白", "灰", "藏青", "浅蓝", "卡其", "棕色", "酒红", "橄榄绿", "米色", "亮色"]
    static let materials = ["挺括", "垂坠", "软糯", "厚重", "轻薄", "光泽感", "哑光感"]
    static let fits = ["紧身", "修身", "合身", "微宽松", "Oversize"]
    static let scenes = ["work", "weekend"]

    /// Remove only evidence attributable to the deleted own photo. Legacy un-attributed
    /// photo evidence is retained until a successful complete re-analysis replaces it.
    static func removingPhotoEvidence(_ evidence: [StyleTagEvidence], photoRef: String) -> [StyleTagEvidence] {
        evidence.filter { $0.source != "photo" || $0.photoRef != photoRef }
    }

    /// A successful read of the current own-photo set replaces the old photo evidence set.
    /// Journal evidence is independent and remains untouched.
    static func replacingPhotoEvidence(in existing: [StyleTagEvidence], with incoming: [StyleTagEvidence]) -> [StyleTagEvidence] {
        existing.filter { $0.source != "photo" } + incoming.filter { $0.source == "photo" }
    }

    /// A journal entry can be revised without deleting evidence from any other day.
    static func replacingJournalEvidence(in existing: [StyleTagEvidence], with incoming: StyleTagEvidence) -> [StyleTagEvidence] {
        existing.filter { $0.source != "journal" || $0.journalEntryID != incoming.journalEntryID } + [incoming]
    }

    static func removingJournalEvidence(_ evidence: [StyleTagEvidence], entryIDs: Set<String>) -> [StyleTagEvidence] {
        evidence.filter { $0.source != "journal" || !entryIDs.contains($0.journalEntryID ?? "") }
    }

    /// 只保留词表里的词，去重，保序。
    static func clean(_ t: StyleTagSet) -> StyleTagSet {
        func keep(_ list: [String], _ vocab: [String]) -> [String] {
            var seen = Set<String>()
            return list.filter { vocab.contains($0) && seen.insert($0).inserted }
        }
        return StyleTagSet(styles: keep(t.styles, styles), colors: keep(t.colors, colors),
                           materials: keep(t.materials, materials), fits: keep(t.fits, fits))
    }

    // MARK: 时间衰减

    /// ≤90 天 1.0；90–365 天线性降到 0.1；一年以上 0.05。
    static func decay(ageDays: Int) -> Double {
        let a = max(0, ageDays)
        if a <= 90 { return 1.0 }
        if a <= 365 { return 1.0 - 0.9 * Double(a - 90) / 275.0 }
        return 0.05
    }

    static func age(_ dateKey: String, today: String) -> Int {
        guard let d = DateKey.date(dateKey), let t = DateKey.date(today) else { return 0 }
        return Calendar(identifier: .gregorian).dateComponents([.day], from: d, to: t).day ?? 0
    }

    static func isWorkday(_ dateKey: String) -> Bool {
        guard let d = DateKey.date(dateKey) else { return true }
        let w = Calendar(identifier: .gregorian).component(.weekday, from: d)
        return w != 1 && w != 7
    }

    // MARK: 双轨画像

    /// 没有任何证据时返回 nil：推荐结果与没有画像时完全一样。
    static func build(_ evidence: [StyleTagEvidence], today: String) -> StyleTracks? {
        let ev = evidence.filter { !$0.tags.isEmpty }
        guard !ev.isEmpty else { return nil }
        func track(_ kind: String, sceneWeight: (String) -> Double) -> StyleTrack {
            var s: [String: Double] = [:], c: [String: Double] = [:], m: [String: Double] = [:], f: [String: Double] = [:]
            for e in ev {
                let w = decay(ageDays: age(e.date, today: today)) * sceneWeight(e.scene)
                for x in e.tags.styles { s[x, default: 0] += w }
                for x in e.tags.colors { c[x, default: 0] += w }
                for x in e.tags.materials { m[x, default: 0] += w }
                for x in e.tags.fits { f[x, default: 0] += w }
            }
            var t = StyleTrack(kind: kind, styles: norm(s), colors: norm(c), materials: norm(m), fits: norm(f))
            if kind == "workday" {
                // 工作日偏置：得体、简约
                func bias(_ d: inout [String: Double], _ keys: [String], _ v: Double) {
                    for k in keys { d[k] = min(1, (d[k] ?? 0) + v) }
                }
                bias(&t.styles, ["极简", "干练"], 0.3)
                bias(&t.fits, ["合身", "修身"], 0.3)
                bias(&t.colors, ["黑", "白", "灰"], 0.2)
            }
            return t
        }
        return StyleTracks(workday: track("workday") { $0 == "work" ? 1 : 0.5 },
                           weekend: track("weekend") { $0 == "weekend" ? 1 : 0.4 })
    }

    private static func norm(_ d: [String: Double]) -> [String: Double] {
        guard let mx = d.values.max(), mx > 0 else { return [:] }
        return d.mapValues { $0 / mx }
    }

    // MARK: 从单品推标签（收藏的日子用，不调 AI）

    static func colorTag(_ i: Item) -> String? {
        let n = i.colorName
        func has(_ w: [String]) -> Bool { w.contains(where: n.contains) }
        if has(["藏青", "海军", "深蓝", "藏蓝"]) { return "藏青" }
        if has(["酒红", "勃艮第", "枣红"]) { return "酒红" }
        if has(["橄榄", "军绿", "墨绿"]) { return "橄榄绿" }
        if has(["黑"]) { return "黑" }
        if has(["米", "奶", "杏", "燕麦"]) { return "米色" }
        if has(["白"]) { return "白" }
        if has(["灰"]) { return "灰" }
        if has(["卡其", "驼"]) { return "卡其" }
        if has(["棕", "咖", "巧克力", "焦糖"]) { return "棕色" }
        if has(["浅蓝", "天蓝", "牛仔", "蓝"]) && !i.isAccent { return "浅蓝" }
        if i.isAccent || has(["红", "黄", "粉", "橙", "紫"]) { return "亮色" }
        return nil
    }

    static func materialTag(_ i: Item) -> String? {
        switch i.materialFeel {
        case "crisp": return "挺括"
        case "drape": return "垂坠"
        case "soft": return "软糯"
        case "heavy": return "厚重"
        case "light": return "轻薄"
        case "glossy": return "光泽感"
        case "matte": return "哑光感"
        default:
            switch ItemAttrs.structure(i, ItemAttrs.text(i)) {
            case "crisp": return "挺括"
            case "soft": return "垂坠"
            default: return nil
            }
        }
    }

    static func fitTag(_ i: Item) -> String? {
        if i.fitExtreme == "tight" { return "紧身" }
        if i.fitExtreme == "oversize" { return "Oversize" }
        switch i.fit {
        case "slim": return "修身"
        case "regular": return "合身"
        case "loose": return "微宽松"
        default: return nil
        }
    }

    /// 一身衣服的标签：只看主件；风格词从单品自带风格里认词表里有的。
    static func tags(of items: [Item]) -> StyleTagSet {
        let main = items.filter { $0.slot != .acc && $0.slot != .bag }
        var seen = Set<String>()
        func uniq(_ l: [String]) -> [String] { seen = []; return l.filter { seen.insert($0).inserted } }
        return StyleTagSet(styles: uniq(main.flatMap { $0.style }.filter { styles.contains($0) }),
                           colors: uniq(main.compactMap(colorTag)),
                           materials: uniq(main.compactMap(materialTag)),
                           fits: uniq(main.filter { $0.slot != .shoes }.compactMap(fitTag)))
    }

    /// 收藏的日子 → 证据（场景按那天是不是工作日）。
    static func journalEvidence(_ days: [(date: String, items: [Item])]) -> [StyleTagEvidence] {
        days.compactMap { d in
            let t = tags(of: d.items)
            return t.isEmpty ? nil : StyleTagEvidence(date: d.date, source: "journal",
                                                     scene: isWorkday(d.date) ? "work" : "weekend", tags: t)
        }
    }

    // MARK: 推荐加分（只调排序，不碰门槛）

    /// 锚点：命中偏好风格时加分，最多 +1.2。
    static func anchorBonus(_ a: InspirationAnchor, track: StyleTrack) -> Double {
        let hits = ["干练", "温柔", "慵懒", "复古", "极简"].compactMap { g -> Double? in
            guard let w = track.styles[g], w >= 0.2, a.inFamily(g) else { return nil }
            return w
        }
        return 1.2 * (hits.max() ?? 0)
    }

    /// 一套衣服：颜色、材质、版型对上偏好的平均程度，最多 +2 分（总分百分制）。
    static func lookBonus(_ items: [Item], track: StyleTrack) -> Double {
        let main = items.filter { $0.slot != .acc && $0.slot != .bag }
        guard !main.isEmpty else { return 0 }
        var sum = 0.0
        for i in main {
            var s = 0.0
            if let c = colorTag(i) { s += track.colors[c] ?? 0 }
            if let m = materialTag(i) { s += track.materials[m] ?? 0 }
            if i.slot != .shoes, let f = fitTag(i) { s += track.fits[f] ?? 0 }
            sum += s / 3
        }
        return 2 * sum / Double(main.count)
    }
}
