import Foundation

/// AI stylist: reads the whole wardrobe and builds looks the way an editor would, from the
/// formula library, the handbook, this season's points and the week's inspiration. The rules
/// only check the result (warmth, taboos, layering). Text only; needs curatorConsent.
nonisolated enum StyleComposer {
    nonisolated struct Look: Codable, Sendable {
        var items: [String]
        var formula: String
        var reason: String
        var step: Bool?
        /// 8.0: what is not ordinary about it.
        var highlight: String?
        /// 8.0: a specific word of recognition, or empty.
        var praise: String?
        /// 8.1: how to put it on, from the skin out (what is tucked, open, rolled, what peeks out).
        var wear: String?
        /// 9.0: the four sources fused into it, all equal: a magazine reference (M-tag), a blogger or
        /// street-style reference (W-tag), the colour scheme and the art movement's principle.
        var magazine: String?
        var street: String?
        var colour: String?
        var art: String?
    }

    nonisolated struct Result: Codable, Sendable {
        var looks: [Look]
        var finishing: [FinishingTip]
    }

    struct Input: Sendable {
        /// Code ("T3") → item line.
        var wardrobe: [(code: String, line: String)]
        var occasion: String
        var formality: Int
        var taboos: [String]
        var weather: String
        var warmthNeeded: Double
        var needsOuter: Bool
        var formulas: String
        var trends: [String]
        var inspirations: [String]
        var recent: [String]
        var avoid: [String]
        var taste: String
        var tasteLines: [String]
        var finishing: [String]
        var hair: String
        var skinTone: String
        var glasses: Bool
        /// 7.9: the user's own style record; nil until photos were read.
        var dna: String? = nil
        /// Knowledge of the one or two style families closest to the user.
        var families: String = "无"
        /// The third look may take one small step past their usual style.
        var allowStep: Bool = false
        var stepSize: String = ""
        /// 8.0: how to build and talk for this person (persona mix).
        var personaGuide: String = ""
        /// Recognition already said this week.
        var praisesUsed: [String] = []
        /// Codes of pieces not worn for a long time.
        var neglected: [String] = []
        /// Whole outfits worn in the last 14 days (codes joined by +).
        var repeats: [String] = []
        /// The direction the user chose to move towards, and how far along.
        var direction: String? = nil
        /// Feedback from the critic when the first round failed.
        var critique: String? = nil
        /// 8.2: the design-language direction (soft signal).
        var design: String = "无"
        /// 8.2: the weekly 当季趋势报告 (empty when it has not loaded yet).
        var trendGuide: String = ""
        /// 8.2: 一句“这个场合欢迎什么价位的衣服”，很小的参考。
        var valueHint: String = ""
        /// 8.3: real outfits from the growing 参考库, closest to this person and wardrobe, tagged R1…
        var references: String = ""
        /// 8.3: tag → the label the card shows ("GQ·白T叠敞开牛津衬衫"). 9.0: M… magazines, W… bloggers and street style.
        var referenceLabels: [String: String] = [:]
        var hasMagazines: Bool { referenceLabels.keys.contains { $0.hasPrefix("M") } }
        var hasStreet: Bool { referenceLabels.keys.contains { $0.hasPrefix("W") } }
    }

    private static var schema: [String: Any] {
        [
            "type": "object",
            "additionalProperties": false,
            "required": ["looks", "finishing"],
            "properties": [
                "looks": [
                    "type": "array",
                    "items": [
                        "type": "object",
                        "additionalProperties": false,
                        "required": ["items", "formula", "reason", "step", "highlight", "praise", "wear", "magazine", "street", "colour", "art"],
                        "properties": [
                            "items": ["type": "array", "items": ["type": "string"]],
                            "formula": ["type": "string"],
                            "reason": ["type": "string"],
                            "step": ["type": "boolean"],
                            "highlight": ["type": "string"],
                            "praise": ["type": "string"],
                            "wear": ["type": "string"],
                            "magazine": ["type": "string"],
                            "street": ["type": "string"],
                            "colour": ["type": "string"],
                            "art": ["type": "string"],
                        ] as [String: Any],
                    ] as [String: Any],
                ] as [String: Any],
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

    static func compose(_ input: Input, actionId: String) async throws -> Result {
        let wardrobe = input.wardrobe.map { "\($0.code) \($0.line)" }.joined(separator: "\n")
        let ownStyle = input.dna ?? "还没有他的照片分析。以他的衣橱和下面的审美坐标代表他的风格：他买了什么、常穿什么，就是他喜欢什么。"
        let stepLine = input.direction.map { "往他选定的新方向走：\($0)" } ?? "在他的风格上往“顺着他的提升方向”走一小步。幅度：\(input.stepSize)"
        let plan = input.allowStep
            ? """
              - 第 1–3 套 step=false：是他自己的穿法，但搭得比他平时更出彩（颜色更协调、比例更对、质感更好、多一个亮点）。他穿上会觉得“就是我，但今天特别顺”。
              - 第 4、5 套 step=true：\(stepLine)。仍然不能越过硬边界，要他穿得出门。
              """
            : "- 5 套都 step=false：完全是他自己的穿法，只是搭得比他平时更出彩。这段时间只顺着他，不引导变化。"
        let prompt = """
        你同时是时尚杂志的造型编辑、买手店的买手和奢侈品牌的主理人。你看过无数杂志大片、街拍、品牌 lookbook 和会穿的博主的真实穿搭，知道真实世界里好看的人是怎么穿的。
        你的工作不是按规则拼衣服，而是：先读懂这个人的风格，再从下面的参考库里挑出最适合他的穿法，用他衣橱里的单品把这个穿法翻译出来。
        只用衣橱里有的单品，搭明天的 5 套候选，之后会有一位更挑剔的审美评审逐套把关，平庸的、难看的、现实里没人这么穿的都会被刷掉。
        目标是让他眼前一亮：“原来我的衣橱还能这样穿”。

        每套都按这四步走：
        1. 读懂他：看他自己的风格、常穿的颜色和版型、衣橱的样子，想清楚他是哪一类穿衣的人、他向往什么。
        2. 四个来源同时取、分量相同，每套都必须四样齐全：
           - 杂志（M 编号）：给方向，取它的廓形比例或结构思路。
           - 穿搭博主和街拍（W 编号）：给真实世界的穿法，取它的叠穿方式、里外顺序和露出的细节。
           - 色彩和谐：按 Itten 色彩对比和 Albers 色彩互动，定这套的配色方案（同类色深浅、邻近色、互补色点缀、冷暖对比、明度对比、中性色衬一个焦点等），用他衣橱里真实的颜色落地。
           - 艺术风格库：从下面的艺术风格里取一个运动的原理（极简的留白和单一结构、浪漫的柔软曲线、哥特的深色层次、巴洛克的丰富质感、波普的明快色块、欧普的图案节奏、洛可可的轻盈粉调、超现实的一处意外、色彩理论的色块比例），化成一个具体的穿法。
           这四样都已经按他的风格和衣橱挑过；5 套用的杂志、博主参考和艺术原理各不相同。和他不搭的参考再流行也不用。本周灵感、当季趋势、风格家族和通用公式是辅助。
        3. 融合成日常：四样不是拼贴，而是融成一套他明天能穿去上班或逛街的衣服：杂志定方向，博主教怎么穿，配色定颜色，艺术原理给一个记忆点。参考里为了拍照效果的部分（夸张的廓形、纯展示性的处理）落回日常穿法，只留那个好看的原理；艺术风格只取配色逻辑、线条和材质对比，绝不复刻成戏服。
        4. 现实检验：这身会出现在杂志街拍、品牌 lookbook 或会穿的博主的真实穿搭里吗？里外顺序对不对、领子袖口下摆露得自然吗、颜色和质感放在一起真的好看吗？有一处现实里没人这么穿，整套作废，换一个参考重来。

        不要按“外套+上衣+裤子+鞋各一件”的模板填空：件数不限，可以两三件上衣叠穿、两件外套、裙子叠裤子、毛衣披肩，只要真实世界里有人这么穿而且好看。

        判断的优先级（从高到低）：
        1. 他自己的风格。每套都要一眼看得出是他：保留“要保留”的元素；“硬边界”里的东西绝不出现。
        2. 场合、天气和下面的硬要求。
        3. 参考的穿法翻译得好不好、现实里成不成立。下面的知识是工具，不是模板。

        他自己的风格：
        \(ownStyle)

        5 套的分工（按这个顺序返回）：
        \(plan)

        这个人是什么样的穿衣者（决定怎么搭、怎么说；不要在文字里提到这些判断）：
        \(input.personaGuide)
        \(input.neglected.isEmpty ? "" : "很久没穿的单品（至少有一套让其中一件当主角）：\(input.neglected.joined(separator: "、"))")
        \(input.critique.map { "上一轮评审没通过的原因，这一轮必须改掉：\($0)" } ?? "")
        他偏好的设计感（选参考时优先合这个方向的）：\(input.design)

        场合：\(input.occasion)（正式度 \(input.formality)/5）\(input.taboos.isEmpty ? "" : "，禁忌：\(input.taboos.joined(separator: "、"))")
        天气：\(input.weather)
        保暖：整套“保暖值”加起来要接近 \(String(format: "%.2f", input.warmthNeeded))（叠穿时每件相加）；明显不够或热太多都会被系统否掉。\(input.needsOuter ? "今天需要外套。" : "")
        衣服价位（很小的参考）：\(input.valueHint)；好看永远在第一位，价位从不加分于难看的搭配，不合适就不硬凑，只用他衣橱里已有的相应单品。

        只有这些是硬限制（身体穿不上或场合不允许，系统会作废）：
        - 只用下面清单里的编号；要有上装和下装（或连衣裙），1 双鞋。
        - 下装最多两件，两件时必须是裙子叠在裤子或更长的裙子外面；两条裤子不行，短裤不叠。
        - 上半身：上衣最多 3 件、外套最多 2 件；只能有一件厚上衣、一件卫衣；两件外套时里面那件要薄挺（西装、牛仔、衬衫外套、马甲），外面那件宽松。
        - 收身外套里不塞宽松厚上衣；针织开衫当外套时里面不再塞毛衣；修身西装里不配卫衣（宽松西装可以）。
        - 上衣叠穿的里外顺序按下面“叠穿的里外顺序”那一条原则，系统会按衣服本身算出顺序；顺序不自然的组合会被作废。
        - 包最多 2 个、配饰最多 4 件且每类一件；领带只在正式场合且有衬衫时用。

        叠穿是把他现有衣服穿出“高于平时水平”的第一手法。天气和衣橱允许时，5 套里至少三套要用上叠穿或非常规穿法（见下面“1+1>2 穿法”），并且 5 套各用不同的穿法。保暖按每件相加，总和接近目标即可；天热就用夏天的叠法（背心外叠敞开衬衫、吊带裙里叠 T 恤）。

        \(StyleKnowledge.all)

        其他要求：
        - 5 套之间要有明显区别（不同的下装、外套或穿法），不要只换一个配饰。
        - 5 套的主色调至少分成 3 组明显不同的（深与浅、冷与暖、或主色不同），用户每天会看到两套，两套一眼看上去颜色就要不一样。衣橱颜色很少时，至少做到一套偏深、一套偏浅。
        - 每套至少有一处有意的材质关系（硬配软、哑光配一处光泽、同色不同材质、叠穿相邻层质感不同），依据只用衣橱清单里写的面料；没写面料的不要猜。highlight 优先写材质上的手法。
        \(input.repeats.isEmpty ? "" : "- 这些整套两周内穿过，不要原样再搭：\(input.repeats.joined(separator: "；"))")
        - 尽量不和最近两天穿过的上衣、下装重复\(input.recent.isEmpty ? "" : "（最近穿过：\(input.recent.joined(separator: "、"))）")。
        \(input.avoid.isEmpty ? "" : "- 读者不喜欢这些组合，不要再搭：\(input.avoid.joined(separator: "；"))")

        ===== 参考库（每套先从这里选一个参考） =====
        真实穿搭（来自不断增长的参考库，按他的风格、季节、场合和衣橱挑出；M 是杂志，W 是穿搭博主和街拍，两类各半、分量相同。照着它的配色关系、从里到外顺序和廓形，翻译成他日常能穿的版本，不要照抄它为了拍照效果的处理）：
        \(input.references.isEmpty ? "暂无" : input.references)

        本周灵感（杂志和博主的真实穿法）：\(input.inspirations.isEmpty ? "无" : input.inspirations.joined(separator: "；"))
        \(input.trendGuide.isEmpty ? "当季要点：\(input.trends.isEmpty ? "无" : input.trends.joined(separator: "；"))" : input.trendGuide)

        最接近他的风格家族，行家怎么穿：
        \(input.families)

        \(DesignLanguage.knowledge)

        通用穿搭公式：
        \(input.formulas)
        ===== 参考库结束 =====

        出彩手法库（翻译参考时用的具体手法，写进 highlight）：
        \(FlairTechniques.promptLines)

        审美手册：
        \(StyleBook.rules)

        读者的审美坐标（-1…1）：\(input.taste)
        读者衣橱的样子：\(input.tasteLines.joined(separator: "；"))

        衣橱（编号 部位：名称 颜色 版型 厚薄 保暖值 正式度 层级 近30天穿过次数）：
        \(wardrobe)

        返回 JSON：
        - looks：5 套，按上面的分工和顺序。items 是编号数组；formula 写这套融合后的核心手法（20 字内，如“短上长下叠敞开衬衫”）；step 按分工填；
          magazine：用到的杂志参考编号加借的手法（如“M2·高腰阔腿比例”），没有 M 编号时写借的杂志思路；
          street：用到的博主或街拍参考编号加借的穿法（如“W3·衬衫领翻出毛衣”），没有 W 编号时写借的真实穿法；
          colour：配色方案，写清依据和落在哪几件（如“Itten 冷暖对比·驼色外套配藏青针织”，20 字内）；
          art：艺术运动名加借的原理（如“极简·全身只留一处结构”，20 字内）。四项都要填，缺一项整套作废；
          wear：怎么穿上身，从贴身层往外写，说清每层露出哪里、哪里塞、哪里敞开、哪里卷，不超过 50 字，例如“藏青 polo 打底，领子翻在米色圆领毛衣外；牛仔裤卷边”。没有叠穿就写最关键的一个穿法动作。
          reason 一句中文，不超过 30 字，像杂志图注：说这身借了参考的什么手法、落在他哪两件衣服上、穿出来什么效果。只说衣服和效果，不出现风格名称（如“老钱风”“静奢”“法式”“日系”“极简风”），不评价长相身材。
          highlight：这套不平凡的地方，具体到单品和做法，不超过 24 字，例如“驼色围巾接住了鞋的颜色”。
          praise：一句给他的具体认可或鼓励，必须指向这套里的具体一处（单品、颜色、比例或细节），按上面对这个人的说话方式写，不超过 28 字。没有值得说的就返回空字符串，宁缺毋滥；不要客套，不要“很好看”“很有品味”这种空话；不评价外貌身材，不说“你缺”“不够”“显胖”。
          \(input.praisesUsed.isEmpty ? "" : "这周已经说过这些，不要重复或换个说法再说：\(input.praisesUsed.joined(separator: "；"))")
        - finishing：只针对读者勾选的类别（\(input.finishing.isEmpty ? "无，返回空数组" : input.finishing.joined(separator: "、"))），按第一套写，每类一条，每条不超过 26 字，说具体动作。
          makeup 妆容，hair 发型（读者：\(input.hair)），beard 胡子，acc 配饰（金属色参考肤色冷暖：\(input.skinTone)；\(input.glasses ? "戴眼镜，可以提镜框" : "不戴眼镜")）。不评价五官和脸型。
        """
        let json = try await AIClient.json(name: "compose", schema: schema, content: [AIClient.text(prompt)],
                                           actionId: actionId, maxTokens: 2800, temperature: 0.6)
        guard var result = try? JSONDecoder().decode(Result.self, from: json) else { throw RecognizeError.unreadable }
        result.looks = result.looks.map { look in
            var l = look
            l.reason = Copywriter.clamp(look.reason.trimmingCharacters(in: .whitespacesAndNewlines), 34)
            l.formula = Copywriter.clamp(look.formula.trimmingCharacters(in: .whitespacesAndNewlines), 24)
            func tidy(_ t: String?, _ n: Int) -> String? {
                let v = (t ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
                return v.isEmpty ? nil : Copywriter.clamp(v, n)
            }
            l.magazine = tidy(look.magazine, 28)
            l.street = tidy(look.street, 28)
            l.colour = tidy(look.colour, 28)
            l.art = tidy(look.art, 24)
            l.highlight = look.highlight.map { Copywriter.clamp($0.trimmingCharacters(in: .whitespacesAndNewlines), 28) }
            let wear = (look.wear ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            l.wear = wear.isEmpty ? nil : Copywriter.clamp(wear, 60)
            let praise = (look.praise ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            l.praise = praise.isEmpty ? nil : Copywriter.clamp(praise, 32)
            return l
        }
        result.finishing = result.finishing.filter { input.finishing.contains($0.kind) && !$0.text.isEmpty }
        #if DEBUG
        print("compose looks=\(result.looks.count) formulas=\(result.looks.map(\.formula)) steps=\(result.looks.map { $0.step == true })")
        #endif
        return result
    }

    static let codePrefix: [Slot: String] = [.top: "T", .bottom: "B", .outer: "O", .shoes: "S", .bag: "G", .acc: "A"]

    static func line(_ item: Item, worn: Int) -> String {
        var parts = ["\(item.engineLabel)：\(item.name)", item.colorName]
        if let fit = item.fit { parts.append(fit == "loose" ? "宽松" : fit == "slim" ? "修身" : "常规") }
        if let th = item.thickness { parts.append(th) }
        if let f = item.fabric, !f.isEmpty { parts.append(f) }
        parts.append(String(format: "保暖%.2f", Warmth.value(item)))
        parts.append("正式度\(item.formality)")
        if item.isAccent { parts.append("亮色") }
        switch Layering.level(item) {
        case .base: parts.append("可贴身打底")
        case .mid: parts.append("中间层")
        case .jacket: parts.append("薄外套层")
        case .coat: parts.append("大衣层")
        case .dress, nil: break
        }
        parts.append("穿过\(worn)次")
        return parts.joined(separator: " ")
    }
}
