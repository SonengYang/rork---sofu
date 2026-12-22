import Foundation

/// 8.0 "换个感觉": three directions built only from clothes the user owns, plus two or three
/// hairstyles. No style names reach the user. Text only.
nonisolated enum DirectionAdvisor {
    nonisolated struct RawDirection: Codable, Sendable {
        var line: String
        var items: [String]
        var technique: String
        var hair: String
        var makeup: String
        var keywords: [String]
    }

    nonisolated struct RawHair: Codable, Sendable {
        var name: String
        var why: String
        var barber: String
    }

    nonisolated struct Raw: Codable, Sendable {
        var directions: [RawDirection]
        var hairs: [RawHair]
    }

    struct Input: Sendable {
        var wardrobe: [(code: String, line: String)]
        var portrait: String
        var gender: String
        var hair: String
        var ownStyle: String
        var persona: String
        var finishing: [String]
    }

    static func advise(_ input: Input) async throws -> Raw {
        let wardrobe = input.wardrobe.map { "\($0.code) \($0.line)" }.joined(separator: "\n")
        let prompt = """
        你是一位温和、懂行的形象顾问。这位读者平时穿得比较固定，愿意试试换个感觉。
        根据他的身形、脸型、轮廓和肤色冷暖，加上他现在怎么穿，挑 3 个最容易上手、又最适合他的新方向。
        三个方向要彼此明显不同，但都离他现在不远，第一次就穿得出门。

        读者：\(input.gender)；\(input.portrait)；现在的发型：\(input.hair)
        他现在怎么穿：\(input.ownStyle)
        这个人：\(input.persona)

        出彩手法参考：
        \(FlairTechniques.promptLines)

        衣橱（编号 部位：名称 颜色 版型…）：
        \(wardrobe)

        返回 JSON：
        - directions：3 个方向。
          line：一句话描述这个方向给人的感觉，不超过 22 字，不出现任何风格名（如“法式”“日系”“老钱”“极简”“街头”）。
          items：只用上面的编号搭一套：1 件上衣（或连衣裙）+ 1 件下装、最多 1 件外套、1 双鞋、可选包和配饰。
          technique：这套用了什么搭法，不超过 18 字。
          hair、makeup：配这套的发型和妆容（读者不化妆时写面部打理），各不超过 22 字。\(input.finishing.contains("makeup") ? "" : "读者平时不化妆，makeup 写护肤、眉毛等简单打理。")
          keywords：3–4 个短词，给以后搭配参考（颜色、版型、手法），不要风格名。
        - hairs：2–3 款适合他的发型。name 不超过 10 字；why 一句说为什么适合（从脸型、发质、打理难度说，不评价长相），不超过 26 字；
          barber 跟理发师怎么说，具体到长度、层次、刘海，不超过 40 字。
        """
        let dir: [String: Any] = [
            "type": "object", "additionalProperties": false,
            "required": ["line", "items", "technique", "hair", "makeup", "keywords"],
            "properties": [
                "line": ["type": "string"], "items": ["type": "array", "items": ["type": "string"]],
                "technique": ["type": "string"], "hair": ["type": "string"], "makeup": ["type": "string"],
                "keywords": ["type": "array", "items": ["type": "string"]],
            ] as [String: Any],
        ]
        let hair: [String: Any] = [
            "type": "object", "additionalProperties": false,
            "required": ["name", "why", "barber"],
            "properties": ["name": ["type": "string"], "why": ["type": "string"], "barber": ["type": "string"]] as [String: Any],
        ]
        let schema: [String: Any] = [
            "type": "object", "additionalProperties": false,
            "required": ["directions", "hairs"],
            "properties": [
                "directions": ["type": "array", "items": dir] as [String: Any],
                "hairs": ["type": "array", "items": hair] as [String: Any],
            ] as [String: Any],
        ]
        let json = try await AIClient.json(name: "directions", schema: schema, content: [AIClient.text(prompt)],
                                           actionId: UUID().uuidString, maxTokens: 1800,
                                           model: AIConfig.fastModel, fallbacks: AIConfig.fastFallbacks, temperature: 0.6)
        guard let raw = try? JSONDecoder().decode(Raw.self, from: json) else { throw RecognizeError.unreadable }
        return raw
    }
}

/// 8.0: one specific word about a journal outfit, and an idea only when something clearly could be better.
nonisolated enum JournalPraiser {
    nonisolated private struct Raw: Codable, Sendable {
        var praise: String
        var better: String
    }

    static func read(photo: Data, outfit: [String], persona: String, used: [String]) async throws -> JournalNote? {
        let prompt = """
        这是读者自己记录的一天穿搭照片。你是懂行又真诚的朋友，只看衣服和搭配，不评价长相、身材、脸。
        \(outfit.isEmpty ? "" : "他记的单品：\(outfit.joined(separator: "；"))")
        这个人：\(persona)

        返回 JSON：
        - praise：这身好在哪里，一句，不超过 28 字，必须指向具体一处（单品、颜色、比例或细节），比如“灰卫衣配燕麦色裤，同色深浅很耐看”。
          看不清或真的没有值得说的就返回空字符串，不要客套话。\(used.isEmpty ? "" : "这周说过：\(used.joined(separator: "；"))，不要重复。")
        - better：只有明显可以更出彩时才写，以“如果想再出彩一点，可以”开头，一个具体动作，不超过 30 字；否则空字符串。
        """
        let schema: [String: Any] = [
            "type": "object", "additionalProperties": false,
            "required": ["praise", "better"],
            "properties": ["praise": ["type": "string"], "better": ["type": "string"]] as [String: Any],
        ]
        let json = try await AIClient.json(name: "journal_praise", schema: schema,
                                           content: [AIClient.text(prompt), AIClient.image(photo)],
                                           actionId: UUID().uuidString, maxTokens: 300, temperature: 0.3)
        let raw = try JSONDecoder().decode(Raw.self, from: json)
        let praise = raw.praise.trimmingCharacters(in: .whitespacesAndNewlines)
        let better = raw.better.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !praise.isEmpty || !better.isEmpty else { return nil }
        return JournalNote(praise: Copywriter.clamp(praise, 32), better: better.isEmpty ? nil : Copywriter.clamp(better, 36))
    }
}

/// 8.0: the few pieces that would open the most new outfits, with styles and a budget split.
nonisolated enum GapPlanner {
    nonisolated private struct RawStyle: Codable, Sendable {
        var name: String
        var points: String
        var price: String
        var keyword: String
    }

    nonisolated private struct RawPick: Codable, Sendable {
        var slot: String
        var category: String
        var color: String
        var fabric: String
        var fit: String
        var why: String
        var extraLooks: Int
        var size: String
        var share: Double
        var styles: [RawStyle]
    }

    nonisolated private struct Raw: Codable, Sendable {
        var picks: [RawPick]
    }

    struct Input: Sendable {
        var wardrobe: [String]
        var persona: String
        var direction: String?
        var budget: String
        var gender: String
        var sizes: String
        var ownStyle: String
    }

    static func plan(_ input: Input) async throws -> [GapPick] {
        let prompt = """
        你是一位务实的私人造型师，帮读者找出衣橱里最值得补的 3–5 件。标准：补上这一件，能和他现有的衣服多搭出最多好看的整套；
        先保证现有衣服能穿出效果，不推和他风格不搭的，不推重复的。

        读者：\(input.gender)
        他怎么穿：\(input.ownStyle)
        这个人：\(input.persona)
        \(input.direction.map { "他选定要慢慢靠近的方向：\($0)。补的单品要帮他往这里走。" } ?? "")
        预算：\(input.budget)
        他的尺码记录：\(input.sizes)

        衣橱：
        \(input.wardrobe.joined(separator: "\n"))

        返回 JSON：picks 3–5 件，按优先级从高到低。
        - slot：top / bottom / outer / shoes / bag / acc。
        - category 品类（如“直筒西裤”），color 颜色，fabric 面料，fit 版型，各不超过 10 字。
        - why：一句说它能接住衣橱里哪些单品，点名 1–2 件，不超过 30 字，不说“你缺”“不够”。
        - extraLooks：加上它之后，能和现有衣服新搭出几套好看的整套（如实估计的整数）。
        - size：按尺码记录给建议尺码，没有记录就空字符串。
        - share：这一件占总预算的比例（0–1，各件加起来为 1，越重要越高）。
        - styles：2–3 个具体款式。name 款式名（不超过 12 字）；points 款式要点（不超过 24 字）；price 参考价位（如“300–500 元”，在预算内）；
          keyword 在淘宝或京东搜索用的关键词（不超过 16 字，不带品牌也可以）。
        """
        let style: [String: Any] = [
            "type": "object", "additionalProperties": false,
            "required": ["name", "points", "price", "keyword"],
            "properties": ["name": ["type": "string"], "points": ["type": "string"],
                           "price": ["type": "string"], "keyword": ["type": "string"]] as [String: Any],
        ]
        let pick: [String: Any] = [
            "type": "object", "additionalProperties": false,
            "required": ["slot", "category", "color", "fabric", "fit", "why", "extraLooks", "size", "share", "styles"],
            "properties": [
                "slot": ["type": "string", "enum": ["top", "bottom", "outer", "shoes", "bag", "acc"]],
                "category": ["type": "string"], "color": ["type": "string"], "fabric": ["type": "string"],
                "fit": ["type": "string"], "why": ["type": "string"], "extraLooks": ["type": "integer"],
                "size": ["type": "string"], "share": ["type": "number"],
                "styles": ["type": "array", "items": style] as [String: Any],
            ] as [String: Any],
        ]
        let schema: [String: Any] = [
            "type": "object", "additionalProperties": false, "required": ["picks"],
            "properties": ["picks": ["type": "array", "items": pick] as [String: Any]] as [String: Any],
        ]
        let json = try await AIClient.json(name: "gap_plan", schema: schema, content: [AIClient.text(prompt)],
                                           actionId: UUID().uuidString, maxTokens: 2200,
                                           model: AIConfig.fastModel, fallbacks: AIConfig.fastFallbacks, temperature: 0.4)
        guard let raw = try? JSONDecoder().decode(Raw.self, from: json) else { throw RecognizeError.unreadable }
        let total = max(0.01, raw.picks.prefix(5).map(\.share).reduce(0, +))
        return raw.picks.prefix(5).map { p in
            GapPick(id: UUID().uuidString, slot: p.slot, category: p.category, color: p.color, fabric: p.fabric, fit: p.fit,
                    why: Copywriter.clamp(p.why, 34), extraLooks: max(1, p.extraLooks),
                    size: p.size.trimmingCharacters(in: .whitespaces).isEmpty ? nil : p.size,
                    styles: p.styles.prefix(3).map { s in
                        GapStyle(id: UUID().uuidString, name: s.name, points: s.points, price: s.price, keyword: s.keyword)
                    },
                    share: p.share / total)
        }
    }
}
