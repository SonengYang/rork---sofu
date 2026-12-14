import Foundation

/// 8.0: the taste gate. A second, stricter AI reads every candidate look and lets through only
/// the ones that are not ordinary, not ugly to most eyes, and a little above how this person
/// usually dresses while still wearable for them. Text only.
nonisolated enum StyleCritic {
    nonisolated struct Verdict: Codable, Sendable {
        var index: Int
        var pass: Bool
        /// 1 = best. Internal only.
        var rank: Int
        /// Why it failed, or what would make it better (for a retry).
        var note: String
    }

    nonisolated struct Result: Codable, Sendable {
        var verdicts: [Verdict]
    }

    struct Candidate: Sendable {
        var lines: [String]
        var highlight: String
        var step: Bool
        /// 8.1: how it is worn, layer by layer.
        var wear: String? = nil
        /// 8.3: the reference the stylist says it translated.
        var reference: String? = nil
        /// 8.3: the inside-out order computed from the pieces themselves.
        var orderLine: String? = nil
        /// 8.3: the six-dimension score the rules give it (silhouette, colour, occasion, proportion, skin, style).
        var six: String? = nil
        /// 8.3: the real outfit it was built from, in full, so the critic can compare.
        var referenceDetail: String? = nil
        /// 9.0: the colour scheme and art principle the stylist fused in.
        var fusion: String? = nil
    }

    static func review(_ looks: [Candidate], occasion: String, weather: String, persona: String,
                       ownStyle: String, actionId: String) async throws -> Result {
        let list = looks.enumerated().map { i, look in
            "第 \(i) 套\(look.step ? "（往前走一步）" : "（贴近他）")（从里到外）：\(look.lines.joined(separator: "；"))\n  造型师说的亮点：\(look.highlight)\(look.wear.map { "\n  穿法：\($0)" } ?? "")\(look.reference.map { "\n  参考（杂志 × 博主/街拍）：\($0)" } ?? "")\(look.fusion.map { "\n  \($0)" } ?? "")\(look.orderLine.map { "\n  系统按衣服结构算出的顺序：\($0)" } ?? "")\(look.referenceDetail.map { "\n  参考的真实原套：\($0)" } ?? "")\(look.six.map { "\n  六维评分：\($0)" } ?? "")"
        }.joined(separator: "\n")
        let prompt = """
        你是一位眼光很高的时装编辑，负责给一位造型师的方案把审美关。标准比造型师更严，宁可刷掉，也不放平庸或难看的出去。

        逐套判断：
        1. 平庸：是不是像随手穿的、没有任何亮点？造型师写的亮点是否真的成立？
        2. 难看：大多数人眼里有没有明显问题——颜色打架、冷暖乱混、比例失调（上下都松或都紧且无处理）、叠穿穿错（薄的穿在外面、两件都厚、领口下摆看不出层次）、风格不搭、正式度和场合不符、天气不合适。
        3. 高度：是否高于这位用户平时的水平，同时他穿得出去、不突兀、仍然像他。为了拍照效果、普通人明天穿不出去的（秀场化、戏服化、夸张廓形没有日常处理）不算高度，算不过关；艺术风格的借用也一样——看它化进了配色、线条和材质，还是只挂了个名。
        4. 现实：这身会出现在杂志街拍、品牌 lookbook 或会穿的博主的真实穿搭里吗？只要有一处现实里没人这么穿，或“穿法”和“系统算出的顺序”矛盾（比如把毛衣写成打底、polo 套在外面），就不过关。
        5. 参考：造型师写的参考是否真的翻译出来了、是否适合这个人？有“参考的真实原套”时逐项对照：配色关系、里外顺序、廯形比例至少保住两样。只挂了个名字、穿出来看不到的算平庸。
        6. 四源融合：杂志、穿搭博主/街拍、色彩和谐（Itten/Albers）、艺术风格四样是否分量相当、真正融成一套日常穿搭？缺一样、某一样只是挂名、或者是四样生硬拼贴，都不过关。
        六维评分是系统用色彩科学和比例规则算的：低于 0.6 的维度要重点检查，确实有问题就不过关。
        六条都过才 pass=true。叠穿、双外套、裙叠裤这类非常规穿法本身不扣分，只看穿得对不对、好不好看；用对了是加分的亮点。
        颜色按色彩科学判断：色相、明度、饱和度三者至少两个协调；60/30/10 的面积比例；中性色冷暖统一或有意图的冷暖对比。不要凭“颜色多”或“件数多”直接刷掉。

        出彩手法参考：
        \(FlairTechniques.promptLines)

        专业知识：
        \(StyleKnowledge.criticChecks)

        审美手册：
        \(StyleBook.rules)

        场合：\(occasion)；天气：\(weather)
        他平时怎么穿：\(ownStyle)
        这个人：\(persona)

        候选：
        \(list)

        返回 JSON：verdicts 每套一条（index 从 0 起），pass 是否过关，rank 按好看程度排名（1 最好，不重复），
        note 一句话（不超过 30 字）：没过关写具体原因，过关写可以更好的地方。
        """
        let schema: [String: Any] = [
            "type": "object", "additionalProperties": false,
            "required": ["verdicts"],
            "properties": [
                "verdicts": [
                    "type": "array",
                    "items": [
                        "type": "object", "additionalProperties": false,
                        "required": ["index", "pass", "rank", "note"],
                        "properties": [
                            "index": ["type": "integer"], "pass": ["type": "boolean"],
                            "rank": ["type": "integer"], "note": ["type": "string"],
                        ] as [String: Any],
                    ] as [String: Any],
                ] as [String: Any],
            ] as [String: Any],
        ]
        let json = try await AIClient.json(name: "critic", schema: schema, content: [AIClient.text(prompt)],
                                           actionId: actionId, maxTokens: 900,
                                           model: AIConfig.fastModel, fallbacks: AIConfig.fastFallbacks, temperature: 0)
        guard let result = try? JSONDecoder().decode(Result.self, from: json) else { throw RecognizeError.unreadable }
        #if DEBUG
        print("critic verdicts=\(result.verdicts.map { "\($0.index):\($0.pass ? "ok" : "no")#\($0.rank)" })")
        #endif
        return result
    }
}
