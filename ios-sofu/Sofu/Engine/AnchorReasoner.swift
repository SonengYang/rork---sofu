import Foundation

/// 9.0 第 5 步：推荐理由。规则引擎先找出每套最高分和最低分的一维，AI 只负责把它们和锚点 tips 写成一段自然的话。
/// 一次调用写完当天所有的套。
nonisolated enum AnchorReasoner {
    struct Entry: Sendable {
        var garments: String
        var best: String
        var weak: String?
        var tips: String
        var style: String
    }

    static func entry(_ look: FiveLook) -> Entry {
        let r = look.result
        let best = r.best.map { d in
            let plus = d.lines.filter { $0.delta > 0 }.map { "\($0.text) +\($0.delta)" }.joined(separator: "，")
            return "\(d.dim.label)：\(plus.isEmpty ? "\(Int(d.score.rounded())) 分" : plus)"
        } ?? ""
        let weak: String? = r.weakest.flatMap { d in
            let minus = d.lines.filter { $0.delta < 0 }
            guard !minus.isEmpty else { return nil }
            let hint = minus.compactMap { FivePipeline.fixHint($0.text) }.first
            return "\(d.dim.label)：" + minus.map { "\($0.text) \($0.delta)" }.joined(separator: "，") + (hint.map { "（可改：\($0)）" } ?? "")
        }
        let garments = look.items.filter { $0.slot != .acc || $0.accKind != nil }
            .map { "\($0.colorName)\($0.name)" }.joined(separator: " + ")
        return Entry(garments: garments, best: best, weak: weak, tips: look.anchor?.tips ?? "", style: look.anchor?.style ?? "")
    }

    static let schema: [String: Any] = [
        "type": "object",
        "additionalProperties": false,
        "required": ["reasons"],
        "properties": [
            "reasons": ["type": "array", "items": ["type": "string"]] as [String: Any],
        ] as [String: Any],
    ]

    static func write(_ looks: [FiveLook], intent: DayIntent?, occasion: String, actionId: String) async throws -> [String] {
        let list = looks.enumerated().map { i, l in
            let e = entry(l)
            var s = "#\(i)：\(e.garments)\n  最出彩：\(e.best)"
            if let w = e.weak { s += "\n  最弱：\(w)" }
            if !e.tips.isEmpty { s += "\n  气质参考（只可隐性融入，不要念出风格名、不要照抄）：\(e.style)｜\(e.tips)" }
            return s
        }.joined(separator: "\n")
        let prompt = """
        你是一位克制、懂行的造型师，给读者写今天这几套搭配的推荐语。场合：\(occasion)\(intent.map { "；读者今天想要的感觉：\($0.rawValue)" } ?? "")。
        每套写一段中文，40–80 字：先讲“最出彩”那一项用了什么手法、穿出来什么效果，再自然带出读者想要的感觉或气质参考的味道。
        如果有“最弱”项，最后补半句怎么改。只能用下面给出的事实，不编造面料和细节；不出现风格名称（比如“老钱风”“法式”“日系”“韩系”），不出现分数，不评价长相身材。
        配饰只按场景给建议，禁止“因为穿了V领所以必须戴项链”这类因果强制句，不用“必须”“一定要”；只能点名上面列出的单品，不提读者没有的衣服或首饰。
        例：今天这套用了同色搭配，靠针织和缎面的材质对比拉开层次，正好是你喜欢的温柔气质；高腰设计也把比例拉长了。

        \(list)

        返回 JSON：reasons 数组，按编号顺序，每套一段，共 \(looks.count) 段。
        """
        let json = try await AIClient.json(name: "anchor_reasons", schema: schema, content: [AIClient.text(prompt)],
                                           actionId: actionId, maxTokens: 900, temperature: 0.4)
        guard let obj = try? JSONSerialization.jsonObject(with: json) as? [String: Any],
              let reasons = obj["reasons"] as? [String], reasons.count == looks.count else { throw RecognizeError.unreadable }
        return reasons.map { Copywriter.clamp($0.trimmingCharacters(in: .whitespacesAndNewlines), 110) }
    }
}
