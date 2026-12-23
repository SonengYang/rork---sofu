import Foundation

nonisolated struct FamilyWeight: Codable, Sendable, Hashable {
    var id: String
    var weight: Double
}

/// The user's own way of dressing, read from their everyday photos and the outfits they like.
/// Kept only on this phone. Everything the stylist does starts from here; fashion knowledge is a tool.
nonisolated struct StyleEvidenceSource: Codable, Sendable, Hashable {
    /// own_photo / liked_reference / journal / user_feedback
    var kind: String
    var count: Int
    var updated: String
}

nonisolated struct StyleDNA: Codable, Sendable, Hashable {
    /// Two or three plain sentences about how they dress; no style names.
    var summary: [String]
    /// Habits that keep coming back: colours, cuts, layering, shoes, details.
    var signatures: [String]
    /// Current habits from the user's own photos; never hard constraints.
    var keep: [String]
    /// Soft preferred directions inferred only from liked reference images.
    var likedDirections: [String]? = nil
    /// Only explicit user-confirmed boundaries are stored here.
    var never: [String]
    var palette: [String]
    /// Internal only, never shown.
    var families: [FamilyWeight]
    /// Small steps that suit them and most people find good-looking.
    var growth: [String]
    var updated: String
    /// Legacy aggregate count retained for decoding and existing UI.
    var sources: Int?
    /// Explicit attribution; unlike the legacy aggregate this preserves what each source represents.
    var sourceBreakdown: [StyleEvidenceSource]? = nil

    var habits: [String] { summary + signatures + keep }
    var preferences: [String] { likedDirections ?? [] }
    var hardBoundaries: [String] { never }
    var exploration: [String] { growth }
}

extension StyleDNA {
    /// Remove durable claims derived from the own-photo set before rebuilding from remaining sources.
    /// User-confirmed boundaries live separately and are deliberately preserved.
    func removingOwnPhotoEvidence() -> StyleDNA? {
        var copy = self
        copy.summary = []
        copy.signatures = []
        copy.keep = []
        copy.palette = []
        copy.families = []
        copy.sourceBreakdown = (copy.sourceBreakdown ?? []).filter { $0.kind != "own_photo" }
        copy.sources = copy.sourceBreakdown?.reduce(0) { $0 + $1.count }
        guard !(copy.likedDirections ?? []).isEmpty || !copy.growth.isEmpty ||
              !(copy.sourceBreakdown ?? []).isEmpty else { return nil }
        return copy
    }

    /// Split mixed model output by its actual source before merging into a durable profile.
    /// Own photos may update habits; liked references may update soft preferences only.
    func normalizedForSources(ownPhotoCount: Int, likedReferenceCount: Int) -> StyleDNA {
        var copy = self
        if ownPhotoCount == 0 {
            copy.summary = []
            copy.signatures = []
            copy.keep = []
            copy.palette = []
            copy.families = []
        }
        if likedReferenceCount == 0 {
            copy.likedDirections = []
            copy.growth = []
        }
        // AI output is never allowed to create a user-confirmed hard boundary.
        copy.never = []
        return copy
    }
    /// Re-analysis adds source evidence but never replaces an established identity with one batch.
    static func mergingStable(current: StyleDNA?, incoming: StyleDNA, ownPhotoCount: Int, likedReferenceCount: Int) -> StyleDNA {
        guard let current else { return incoming.normalizedForSources(ownPhotoCount: ownPhotoCount, likedReferenceCount: likedReferenceCount) }
        var merged = current
        if ownPhotoCount > 0 {
            // Current habits remain stable. New analysis may add genuinely new signatures, not erase prior ones.
            merged.signatures = Array((current.signatures + incoming.signatures).reduce(into: [String]()) { result, value in
                if !result.contains(value) { result.append(value) }
            }.prefix(8))
            merged.keep = Array((current.keep + incoming.keep).reduce(into: [String]()) { result, value in
                if !result.contains(value) { result.append(value) }
            }.prefix(6))
            if current.summary.isEmpty { merged.summary = incoming.summary }
            if current.palette.isEmpty { merged.palette = incoming.palette }
            if current.families.isEmpty { merged.families = incoming.families }
        }
        if likedReferenceCount > 0 {
            // Reference images contribute to soft preferences and exploration only.
            merged.likedDirections = Array(((current.likedDirections ?? []) + (incoming.likedDirections ?? [])).reduce(into: [String]()) { result, value in
                if !result.contains(value) { result.append(value) }
            }.prefix(5))
            merged.growth = Array((current.growth + incoming.growth).reduce(into: [String]()) { result, value in
                if !result.contains(value) { result.append(value) }
            }.prefix(5))
        }
        // User boundaries are maintained outside AI-generated output.
        merged.never = current.never
        merged.updated = current.updated
        merged.sources = (current.sources ?? 0) + (incoming.sources ?? 0)
        var counts = Dictionary((current.sourceBreakdown ?? []).map { ($0.kind, $0) }, uniquingKeysWith: { _, last in last })
        for item in incoming.sourceBreakdown ?? [] {
            if var existing = counts[item.kind] {
                existing.count = max(existing.count, item.count)
                existing.updated = item.updated
                counts[item.kind] = existing
            } else {
                counts[item.kind] = item
            }
        }
        merged.sourceBreakdown = counts.values.sorted { $0.kind < $1.kind }
        merged.sources = counts.values.reduce(0) { $0 + $1.count }
        return merged
    }
    /// Applies explicit user corrections after every model read; inferred output cannot silently restore a deleted line.
    func applyingUserRemovals(_ removed: Set<String>) -> StyleDNA {
        var copy = self
        copy.signatures.removeAll { removed.contains($0) }
        copy.keep.removeAll { removed.contains($0) }
        copy.never.removeAll { removed.contains($0) }
        copy.growth.removeAll { removed.contains($0) }
        copy.likedDirections?.removeAll { removed.contains($0) }
        copy.palette.removeAll { removed.contains($0) }
        copy.summary.removeAll { removed.contains($0) }
        return copy
    }
}

nonisolated enum StyleDNAReader {
    nonisolated private struct Raw: Codable, Sendable {
        var usable: Bool?
        var summary: [String]
        var signatures: [String]
        var keep: [String]
        var likedDirections: [String]?
        var never: [String]
        var palette: [String]
        var families: [FamilyWeight]
        var growth: [String]
        var photos: [PhotoTags]?
    }

    nonisolated private struct PhotoTags: Codable, Sendable {
        var usable: Bool
        var scene: String
        var styles: [String]
        var colors: [String]
        var materials: [String]
        var fits: [String]
    }

    /// 任务五：一次读出风格记录和每张生活照的标签。
    nonisolated struct Reading: Sendable {
        var dna: StyleDNA
        var photoTags: [StyleTagEvidence]
    }

    private static var schema: [String: Any] { schema(photos: false) }

    private static func schema(photos: Bool) -> [String: Any] {
        let list: [String: Any] = ["type": "array", "items": ["type": "string"]]
        func vocab(_ v: [String]) -> [String: Any] { ["type": "array", "items": ["type": "string", "enum": v] as [String: Any]] }
        var required = ["usable", "summary", "signatures", "keep", "likedDirections", "never", "palette", "families", "growth"]
        var props: [String: Any] = [
                "usable": ["type": "boolean"],
                "summary": list, "signatures": list, "keep": list, "likedDirections": list, "never": list, "palette": list, "growth": list,
                "families": [
                    "type": "array",
                    "items": [
                        "type": "object", "additionalProperties": false, "required": ["id", "weight"],
                        "properties": [
                            "id": ["type": "string", "enum": StyleFamilies.ids],
                            "weight": ["type": "number"],
                        ] as [String: Any],
                    ] as [String: Any],
                ] as [String: Any],
            ]
        if photos {
            required.append("photos")
            props["photos"] = [
                "type": "array",
                "items": [
                    "type": "object", "additionalProperties": false,
                    "required": ["usable", "scene", "styles", "colors", "materials", "fits"],
                    "properties": [
                        "usable": ["type": "boolean"],
                        "scene": ["type": "string", "enum": StyleProfileEngine.scenes],
                        "styles": vocab(StyleProfileEngine.styles),
                        "colors": vocab(StyleProfileEngine.colors),
                        "materials": vocab(StyleProfileEngine.materials),
                        "fits": vocab(StyleProfileEngine.fits),
                    ] as [String: Any],
                ] as [String: Any],
            ] as [String: Any]
        }
        return ["type": "object", "additionalProperties": false, "required": required, "properties": props]
    }

    private static let guide = """
    字段：
    - usable：照片里能看清穿着时为 true。
    - summary：2–3 句白话，每句不超过 22 字，像朋友描述他平时怎么穿（如“常穿宽松的深色上衣配直筒裤，看着松弛但不邋遢”）。
    - signatures：最多 6 条，每条不超过 16 字，他反复出现的穿法：常用颜色、版型、叠穿习惯、塞不塞衣角、卷不卷裤脚、鞋、配饰、小细节。
    - keep：最多 4 条，每条不超过 16 字，从本人生活照中反复出现且能代表其习惯的正向元素；它是保留建议，不是禁止探索的硬约束。
    - likedDirections：只从后面的喜欢参考照片中提炼 1–4 条软喜好方向；本人照片不能生成此字段。喜欢不等于已经形成习惯，更不能成为硬约束。
    - never：模型必须始终返回空数组。明确拒绝由用户在产品中亲自确认后单独保存，不从任何照片推断。
    - palette：最多 5 个他常穿的颜色名。
    - families：从下面的方向里选最接近的 1–3 个，weight 0–1，加起来约等于 1。只用于后台，不会给他看。
    - growth：2–3 条，每条不超过 24 字，是“喜欢但尚未尝试”的探索方向；只从 likedDirections 中选择相邻的小步，不得把软喜好升级成硬约束。

    可选方向：
    \(StyleFamilies.catalogue)

    所有文字只说衣服和穿法，不出现任何风格名称（如“极简风”“街头风”“法式”“日系”“韩系”“老钱风”），不评价长相、身材、胖瘦。
    """

    /// Reads the whole picture from the user's own photos and the outfits they saved because they like them.
    /// ownPhotoIDs follows the exact same order as own, allowing every photo tag to be traced to its source.
    static func analyze(own: [Data], likes: [Data], ownPhotoIDs: [String]? = nil) async throws -> Reading {
        let prompt = """
        你是一位尊重个人风格的造型师。先看懂一个人自己怎么穿，再谈怎么变好看，绝不把他改造成别人。
        前 \(own.count) 张是他本人的生活照\(likes.isEmpty ? "" : "，后 \(likes.count) 张是他存下来的、喜欢的穿搭（可能是别人，可能是截图）")。
        只看衣服、颜色、版型、搭配和配饰，不看也不描述脸和身材。
        本人生活照只用于识别“习惯/当前状态”；喜欢的参考照片只用于识别“喜好/想靠近方向”，绝不能把参考照片当成本人已形成的习惯。
        summary 和 signatures 只依据本人生活照；growth 只可从参考照片中提炼相邻、可尝试的软方向。
        keep 仅表达本人反复出现的正向习惯，不是硬约束；likedDirections 只来自参考照片，never 必须始终留空。
        \(own.isEmpty ? "没有本人生活照时，只描述参考图显示的喜好方向，不得伪造本人现状或习惯；never 留空。" : "")
        返回 JSON。
        \(guide)
        - photos：只对前 \(own.count) 张生活照逐张给标签，按顺序，正好 \(own.count) 条（没有生活照时为空数组）。每条：
          usable（看得清穿着为 true）；scene：像上班/通勤/正式的穿着为 work，否则 weekend；
          styles 选 1–2 个，colors 选 1–3 个（这身衣服的主要颜色），materials 选 1–2 个，fits 选 1–2 个，都只能从给定的选项里选。
        """
        let json = try await AIClient.json(name: "style_dna", schema: schema(photos: true),
                                           content: [AIClient.text(prompt)] + (own + likes).map(AIClient.image),
                                           actionId: UUID().uuidString, maxTokens: 1300)
        let raw = try JSONDecoder().decode(Raw.self, from: json)
        let today = DateKey.string(.now)
        let tags = (raw.photos ?? []).enumerated().prefix(own.count).compactMap { index, p -> StyleTagEvidence? in
            guard p.usable else { return nil }
            let t = StyleProfileEngine.clean(StyleTagSet(styles: p.styles, colors: p.colors, materials: p.materials, fits: p.fits))
            guard !t.isEmpty else { return nil }
            let photoRef = ownPhotoIDs.flatMap { $0.indices.contains(index) ? $0[index] : nil }
            return StyleTagEvidence(date: today, source: "photo",
                                    scene: StyleProfileEngine.scenes.contains(p.scene) ? p.scene : "weekend",
                                    tags: t, photoRef: photoRef)
        }
        var dna = clean(raw, sources: own.count + likes.count)
        dna.sourceBreakdown = [
            StyleEvidenceSource(kind: "own_photo", count: own.count, updated: today),
            StyleEvidenceSource(kind: "liked_reference", count: likes.count, updated: today)
        ].filter { $0.count > 0 }
        return Reading(dna: dna, photoTags: Array(tags))
    }

    /// Read a journal outfit into source-attributed short-term evidence. This does not update StyleDNA.
    static func readJournalEvidence(photo: Data, entryID: String, date: String) async throws -> StyleTagEvidence? {
        func vocab(_ values: [String]) -> [String: Any] {
            ["type": "array", "items": ["type": "string", "enum": values] as [String: Any]]
        }
        let schema: [String: Any] = [
            "type": "object", "additionalProperties": false,
            "required": ["usable", "scene", "styles", "colors", "materials", "fits"],
            "properties": [
                "usable": ["type": "boolean"],
                "scene": ["type": "string", "enum": StyleProfileEngine.scenes],
                "styles": vocab(StyleProfileEngine.styles),
                "colors": vocab(StyleProfileEngine.colors),
                "materials": vocab(StyleProfileEngine.materials),
                "fits": vocab(StyleProfileEngine.fits)
            ]
        ]
        let prompt = """
        只分析这张日历照片中可见的穿搭，不推断身份、脸或身材。
        看不清衣服时 usable=false。只输出给定词表中的服装风格、颜色、材质感觉和版型标签。
        scene 只能是 work 或 weekend。
        """
        let json = try await AIClient.json(
            name: "style_dna_journal_tags", schema: schema,
            content: [AIClient.text(prompt), AIClient.image(photo)],
            actionId: UUID().uuidString, maxTokens: 180,
            model: AIConfig.fastModel, fallbacks: AIConfig.fastFallbacks
        )
        let payload = try JSONSerialization.jsonObject(with: json) as? [String: Any] ?? [:]
        guard (payload["usable"] as? Bool) == true, let scene = payload["scene"] as? String else { return nil }
        let tags = StyleProfileEngine.clean(StyleTagSet(
            styles: payload["styles"] as? [String] ?? [],
            colors: payload["colors"] as? [String] ?? [],
            materials: payload["materials"] as? [String] ?? [],
            fits: payload["fits"] as? [String] ?? []
        ))
        guard !tags.isEmpty else { return nil }
        return StyleTagEvidence(
            date: date, source: "journal",
            scene: StyleProfileEngine.scenes.contains(scene) ? scene : "weekend",
            tags: tags, journalEntryID: entryID
        )
    }

    /// Journal photos are event evidence, not permission to rewrite stable identity.
    /// One new day can add one attributed journal observation but cannot replace habits,
    /// liked directions, user boundaries, palette or long-term family weights.
    static func refine(_ current: StyleDNA, photo: Data) async throws -> StyleDNA? {
        let prompt = """
        判断这张日历穿搭照片是否清楚可见本人穿着。不要重写任何长期风格档案，也不要推断拒绝边界。
        只返回 usable 布尔值；看不清、不是本人或无法判断时为 false。
        """
        let schema: [String: Any] = [
            "type": "object", "additionalProperties": false,
            "required": ["usable"],
            "properties": ["usable": ["type": "boolean"]]
        ]
        let json = try await AIClient.json(name: "style_dna_journal_evidence", schema: schema,
                                           content: [AIClient.text(prompt), AIClient.image(photo)],
                                           actionId: UUID().uuidString, maxTokens: 80,
                                           model: AIConfig.fastModel, fallbacks: AIConfig.fastFallbacks)
        let payload = try JSONSerialization.jsonObject(with: json) as? [String: Any] ?? [:]
        guard (payload["usable"] as? Bool) == true else { return nil }
        return current.addingJournalEvidence(updated: DateKey.string(.now))
    }

    private static func clean(_ raw: Raw, sources: Int) -> StyleDNA {
        func tidy(_ list: [String], _ n: Int, _ cap: Int) -> [String] {
            list.map { Copywriter.clamp($0.trimmingCharacters(in: .whitespacesAndNewlines), cap) }
                .filter { !$0.isEmpty }
                .prefix(n).map { $0 }
        }
        var fams = raw.families.filter { StyleFamilies.byId[$0.id] != nil }.map { FamilyWeight(id: $0.id, weight: max(0, min(1, $0.weight))) }
        let total = fams.reduce(0) { $0 + $1.weight }
        if total > 0 { fams = fams.map { FamilyWeight(id: $0.id, weight: $0.weight / total) } }
        return StyleDNA(summary: tidy(raw.summary, 3, 26),
                        signatures: tidy(raw.signatures, 6, 18),
                        keep: tidy(raw.keep, 4, 18),
                        likedDirections: tidy(raw.likedDirections ?? [], 4, 20),
                        never: [],
                        palette: tidy(raw.palette, 5, 8),
                        families: fams.sorted { $0.weight > $1.weight },
                        growth: tidy(raw.growth, 3, 28),
                        updated: DateKey.string(.now),
                        sources: sources)
    }

    /// The record as the AI stylist reads it. Family names stay out: they are a tool, not the person.
    static func block(_ dna: StyleDNA) -> String {
        var lines = ["他平时的样子：\(dna.summary.joined(separator: "；"))"]
        if !dna.signatures.isEmpty { lines.append("反复出现的穿法：\(dna.signatures.joined(separator: "；"))") }
        if !dna.keep.isEmpty { lines.append("本人反复出现的习惯（软参考）：\(dna.keep.joined(separator: "；"))") }
        if let liked = dna.likedDirections, !liked.isEmpty { lines.append("本人喜欢、但不代表已经形成习惯的方向（软偏好）：\(liked.joined(separator: "；"))") }
        if !dna.never.isEmpty { lines.append("他不碰的（硬边界）：\(dna.never.joined(separator: "；"))") }
        if !dna.palette.isEmpty { lines.append("常穿颜色：\(dna.palette.joined(separator: "、"))") }
        if !dna.growth.isEmpty { lines.append("顺着他的提升方向：\(dna.growth.joined(separator: "；"))") }
        return lines.joined(separator: "\n")
    }

    /// How far the "one small step" look may go, learnt from what the user picks.
    static func stepSize(_ stretch: Double) -> String {
        switch stretch {
        case ..<0.3: "只动一处小地方：一件配饰、一个颜色、一种塞法或卷法，主体仍是他平时的穿法"
        case ..<0.6: "可以换一件单品或调整一次比例，其余保持他平时的穿法"
        default: "可以动两处，试一个他喜欢、但还没怎么穿过的相邻穿法，但仍要一眼看出是他"
        }
    }

    static let defaultStretch = 0.25
}

extension StyleDNA {
    /// Append a journal event without changing the stable identity or long-term preference fields.
    nonisolated func addingJournalEvidence(updated: String) -> StyleDNA {
        var copy = self
        var sources = copy.sourceBreakdown ?? []
        if let index = sources.firstIndex(where: { $0.kind == "journal" }) {
            sources[index].count += 1
            sources[index].updated = updated
        } else {
            sources.append(StyleEvidenceSource(kind: "journal", count: 1, updated: updated))
        }
        copy.sourceBreakdown = sources
        copy.sources = sources.reduce(0) { $0 + $1.count }
        return copy
    }
}
