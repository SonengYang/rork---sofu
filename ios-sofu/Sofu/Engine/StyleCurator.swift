import Foundation

/// Rule-based finishing touches (makeup, hair, beard, accessories). Used offline and without consent.
/// Talks about clothes and actions only, never about the face or body.
enum FinishingAdvisor {
    static func rules(outfit: [Item], occasion: Occasion, profile: Profile, look: MakeupLook?) -> [FinishingTip] {
        let rule = OccasionBook.rule(occasion)
        let formal = rule.formality >= 4
        let wants = profile.finishing
        var tips: [FinishingTip] = []

        if wants.contains("makeup"), let look {
            tips.append(FinishingTip(kind: "makeup", text: "\(look.name)：\(Copywriter.makeupHint(look))"))
        }

        if wants.contains("hair") {
            let scarf = outfit.contains { $0.slot == .acc && $0.name.contains("围巾") } || outfit.contains { $0.name.contains("高领") }
            let knit = outfit.contains { $0.name.contains("针织") || $0.name.contains("毛衣") }
            let text: String
            switch (profile.hairLength ?? "medium", scarf, formal) {
            case ("long", true, _): text = "围巾在，头发低扎或拨到一侧，别压在围巾里"
            case ("long", _, true): text = "低马尾或低盘发，和这身的正式感对上"
            case ("medium", true, _): text = "头发别到耳后，把领口露出来"
            case ("medium", _, true): text = "吹顺收到耳后，发尾别翘"
            case ("short", _, true): text = "鬓角和后颈收干净，用一点哑光发蜡"
            case ("short", _, _): text = "发尾抓出一点纹理就够，别抹太亮"
            default:
                if profile.hairTexture == "curly" { text = "卷度保留蓬松，别压平" }
                else if knit { text = "随手扎个低丸子，和针织的松弛对上" }
                else { text = "保持自然，出门前只理顺发尾" }
            }
            tips.append(FinishingTip(kind: "hair", text: text))
        }

        if wants.contains("beard") {
            tips.append(FinishingTip(kind: "beard", text: formal ? "胡子修到同一长度，下颌边缘收干净" : "短胡茬可以留，边缘修整齐就行"))
        }

        if wants.contains("acc") {
            var acc: [String] = []
            if let shoe = outfit.first(where: Stylist.isLeatherShoe), !outfit.contains(where: Stylist.isBelt), formal {
                acc.append("系皮带的话，颜色跟\(shoe.colorName)的鞋走")
            }
            switch profile.skinTone {
            case "warm": acc.append("金属选金色或玫瑰金，和暖调对上")
            case "cool": acc.append("金属选银色或白金，整身更干净")
            default: acc.append("金属跟包扣、皮带扣同一个颜色就不会错")
            }
            if profile.glasses == true {
                let dark = outfit.filter { $0.slot != .acc }.filter { Insights.colourDistance($0.color, "#1C1B19") < 120 }.count
                acc.append(dark >= 2 ? "镜框选黑色或玳瑁，和鞋包同一深浅" : "镜框选浅一点的金属或透明框，别把脸压重")
            }
            for a in acc.prefix(2) { tips.append(FinishingTip(kind: "acc", text: a)) }
        }
        return Array(tips.prefix(4))
    }
}

/// AI final review: from the rules' top outfits, picks the one that fits the user's taste best,
/// writes an editor's reason and finishing touches. Needs curatorConsent; sends text only.
nonisolated enum StyleCurator {
    nonisolated struct Result: Codable, Sendable {
        var pick: Int
        var reason: String
        var finishing: [FinishingTip]
    }

    struct Input: Sendable {
        var outfits: [[String]]        // each outfit's lines, one per item
        var occasion: String
        var formality: Int
        var taboos: [String]
        var weather: String
        var taste: String
        var tasteLines: [String]
        var finishing: [String]
        var hair: String
        var skinTone: String
        var glasses: Bool
        /// 7.9: the user's own style record.
        var dna: String? = nil
    }

    private static var schema: [String: Any] {
        [
            "type": "object",
            "additionalProperties": false,
            "required": ["pick", "reason", "finishing"],
            "properties": [
                "pick": ["type": "integer"],
                "reason": ["type": "string"],
                "finishing": [
                    "type": "array",
                    "items": [
                        "type": "object",
                        "additionalProperties": false,
                        "required": ["kind", "text"],
                        "properties": [
                            "kind": ["type": "string", "enum": ["makeup", "hair", "beard", "acc"]],
                            "text": ["type": "string"],
                        ] as [String: Any],
                    ] as [String: Any],
                ] as [String: Any],
            ] as [String: Any],
        ]
    }

    static func curate(_ input: Input, actionId: String) async throws -> Result {
        let list = input.outfits.enumerated().map { i, lines in
            "#\(i)：" + lines.joined(separator: "；")
        }.joined(separator: "\n")
        let prompt = """
        你是一位克制、懂行的时装编辑，替一位读者从衣橱里挑明天穿的一身。下面的候选已经按天气、场合、颜色规则排好序，都能穿。
        你的任务是挑最像读者自己、又最好看的一套，并写一句理由和几条收尾建议。读者自己的风格最重要，不要把他改造成别人。
        \(input.dna.map { "\n读者自己的风格（最优先；硬边界里的东西不选）：\n" + $0 + "\n" } ?? "")

        场合：\(input.occasion)（正式度 \(input.formality)/5）\(input.taboos.isEmpty ? "" : "，禁忌：\(input.taboos.joined(separator: "、"))")
        天气：\(input.weather)
        保暖：候选都已按全天最冷时段的体感温度算过总保暖量；同等好看时选更暖的。
        常识禁忌（候选若还犯，直接不选）：收身外套里不塞宽松厚上衣；西装里不配卫衣；开衫、卫衣这类针织当外套时，里面配衬衫或 T 恤，不塞毛衣，两件开衫也不叠穿。
        读者的审美坐标（-1…1）：\(input.taste)
        读者衣橱的样子：\(input.tasteLines.joined(separator: "；"))

        候选：
        \(list)

        返回 JSON：
        - pick：选中的候选编号。信心低或拿不准时选 #0。
        - reason：一句中文理由，不超过 30 字，像编辑写的图注：说清这身用了什么手法、穿出来什么效果。只描述衣服和效果，不出现任何风格名称（比如“老钱风”“静奢”“法式”“日系”“极简风”），不评价长相身材，不用“土”“过时”这类词。
        - finishing：只针对读者勾选的类别（\(input.finishing.isEmpty ? "无，返回空数组" : input.finishing.joined(separator: "、"))），每类一条，每条不超过 26 字，说具体动作，配合这身的颜色和场合。
          makeup 妆容，hair 发型（读者自选：\(input.hair)），beard 胡子，acc 配饰（金属色参考读者自选的肤色冷暖：\(input.skinTone)；\(input.glasses ? "戴眼镜，可以提镜框" : "不戴眼镜")）。
          不评价五官和脸型，不说“显脸小”“遮肉”这类话。
        """
        let json = try await AIClient.json(name: "curation", schema: schema, content: [AIClient.text(prompt)],
                                           actionId: actionId, maxTokens: 900)
        guard var result = try? JSONDecoder().decode(Result.self, from: json) else { throw RecognizeError.unreadable }
        result.pick = min(max(0, result.pick), max(0, input.outfits.count - 1))
        result.reason = Copywriter.clamp(result.reason.trimmingCharacters(in: .whitespacesAndNewlines), 34)
        result.finishing = result.finishing.filter { input.finishing.contains($0.kind) && !$0.text.isEmpty }
        #if DEBUG
        print("curation pick=\(result.pick) of=\(input.outfits.count) finishing=\(result.finishing.count)")
        #endif
        return result
    }

    static func describe(_ item: Item) -> String {
        let t = TasteEngine.tag(item)
        var parts = ["\(item.engineLabel)：\(item.name)", item.colorName, "正式度\(item.formality)"]
        if let fit = item.fit { parts.append(fit == "loose" ? "宽松" : fit == "slim" ? "修身" : "常规") }
        if let th = item.thickness { parts.append(th) }
        parts.append("[\(t.color)/\(t.texture)/\(t.culture)/\(t.era)]")
        return parts.joined(separator: " ")
    }
}
