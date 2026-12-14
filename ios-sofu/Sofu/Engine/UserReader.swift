import Foundation

/// 8.0: reads, on this phone only, what kind of dresser this person is: from the wardrobe, what they
/// wear, how they finish a look, their style record, the outfits they saved and what they pick.
/// Several personas can apply at once; the result is a mix that shapes how looks are built and
/// how the app talks. Never shown as a label.
nonisolated enum UserReader {
    nonisolated enum Persona: String, CaseIterable, Sendable {
        case skilled      // 会搭、有自己审美
        case plain        // 衣橱很素、几乎不打理
        case repeater     // 衣服不少但总穿那几件
        case colorful     // 颜色很多、容易撞得太满
        case commuter     // 通勤为主、怕出错
        case aspiring     // 想改变、存了很多喜欢的穿搭
        case comfort      // 讲究舒适、实用

        /// How to build and how to talk for this persona (for the AI, never shown).
        var guide: String {
            switch self {
            case .skilled:
                "他会搭、有自己的审美：认可他的思路，顺着他的方向，给一个他没想到的处理（一处呼应、一个比例、一种穿法）。认可要说到点上，像懂行的朋友，不客套。"
            case .plain:
                "他衣橱很素、几乎不打理：语气温暖、鼓励，只让他迈一小步，从最容易改的地方开始（下摆半塞、卷袖、换双鞋、加一件配饰）。不堆手法，一套里最多一个新动作。"
            case .repeater:
                "他衣服不少但总穿那几件：优先点亮被冷落的单品，让它当主角，说清楚这样搭它为什么好看。"
            case .colorful:
                "他爱颜色、容易撞得太满：帮他收，一身只留一个焦点色，其他用中性色或同色深浅托住；不否定他爱颜色，认可他选的那个焦点。"
            case .commuter:
                "他通勤为主、怕出错：先保证得体，再加一个有记忆点的细节（一处质感、一件配饰、一个比例），做到“稳又不闷”。"
            case .aspiring:
                "他想改变、存了不少喜欢的穿搭：用他向往的样子去搭他现有的衣服，让他看到“离那个样子其实很近”。"
            case .comfort:
                "他讲究舒适实用：先保证舒服（不勒、不硬、好活动），再在比例和颜色上提升；不推紧身、硬挺、难走的鞋。"
            }
        }
    }

    struct Input: Sendable {
        var owned: [Item]
        var logs: [WearLog]
        var plans: [DayPlan]
        var finishing: Set<String>
        var dna: StyleDNA?
        var likePhotos: Int
        var stretch: Double?
        var swapCounts: [String: Int]
        var previous: UserReading?
        var today: Date
    }

    static func read(_ input: Input) -> UserReading {
        let owned = input.owned
        let clothes = owned.filter { [.top, .bottom, .outer].contains($0.slot) }
        var raw: [Persona: Double] = [:]

        // Colour: how many distinct colour names, how much is neutral, how many accents.
        let names = Set(clothes.map(\.colorName))
        let neutralShare = clothes.isEmpty ? 0 : Double(clothes.filter { $0.tone == .neutral }.count) / Double(clothes.count)
        let accentShare = clothes.isEmpty ? 0 : Double(clothes.filter(\.isAccent).count) / Double(clothes.count)
        raw[.colorful] = clamp((Double(names.count) - 5) / 6) * 0.5 + clamp((accentShare - 0.15) / 0.25) * 0.5

        // Plain: mostly neutral basics, few accessories, no finishing habits.
        let accs = owned.filter { $0.slot == .acc }.count
        let noFinish = input.finishing.subtracting(["acc"]).isEmpty ? 1.0 : 0.3
        raw[.plain] = clamp((neutralShare - 0.55) / 0.35) * 0.5 + (accs <= 1 ? 0.25 : 0) + noFinish * 0.25

        // Repeater: a decent wardrobe but wear concentrated on a few pieces.
        let counts = Stylist.wearCounts(logs: input.logs, until: input.today)
        let total = counts.values.reduce(0, +)
        if clothes.count >= 12, total >= 8 {
            let sorted = clothes.map { counts[$0.id] ?? 0 }.sorted(by: >)
            let topN = max(2, clothes.count / 5)
            let share = Double(sorted.prefix(topN).reduce(0, +)) / Double(max(1, total))
            raw[.repeater] = clamp((share - 0.5) / 0.35)
        } else {
            raw[.repeater] = 0
        }

        // Commuter: most planned days are commute / work.
        let recentPlans = input.plans.suffix(30)
        let work = recentPlans.filter { [.commute, .client, .business].contains($0.occasion) }.count
        raw[.commuter] = recentPlans.count < 3 ? 0.2 : clamp((Double(work) / Double(recentPlans.count) - 0.4) / 0.5)

        // Aspiring: saved outfits, or keeps picking the step look.
        let picksNew = input.stretch.map { clamp(($0 - StyleDNAReader.defaultStretch) / 0.3) } ?? 0
        raw[.aspiring] = clamp(Double(input.likePhotos) / 5) * 0.7 + picksNew * 0.3

        // Comfort: loose fits, knits, sneakers.
        let loose = clothes.isEmpty ? 0 : Double(clothes.filter { $0.fit == "loose" }.count) / Double(clothes.count)
        let soft = clothes.isEmpty ? 0 : Double(clothes.filter { item in
            let f = (item.fabric ?? "") + item.name
            return ["针织", "棉", "卫衣", "抓绒", "加绒", "运动"].contains { f.contains($0) }
        }.count) / Double(clothes.count)
        let shoes = owned.filter { $0.slot == .shoes }
        let sneakers = shoes.isEmpty ? 0 : Double(shoes.filter { $0.tags.contains("sneakers") }.count) / Double(shoes.count)
        raw[.comfort] = clamp(loose * 0.4 + soft * 0.35 + sneakers * 0.25 - 0.15) * 1.3

        // Skilled: a rich style record, layering pieces, accessories, and a lot of signature habits.
        let dnaDepth = input.dna.map { Double($0.signatures.count + $0.keep.count) / 8 } ?? 0
        let variety = Double(Set(clothes.compactMap(\.kind)).count) / 10
        raw[.skilled] = clamp(dnaDepth) * 0.45 + clamp(variety) * 0.25 + clamp(Double(accs) / 5) * 0.2
            + (input.finishing.count >= 2 ? 0.1 : 0)

        // Normalise; keep a floor so a near-empty profile still has a gentle default.
        var mix: [String: Double] = [:]
        let sum = raw.values.reduce(0, +)
        for p in Persona.allCases {
            mix[p.rawValue] = sum > 0.05 ? (raw[p] ?? 0) / sum : (p == .plain ? 0.5 : p == .commuter ? 0.5 : 0)
        }
        // Smooth against the last reading so a new batch of clothes never flips the type overnight.
        if let prev = input.previous?.mix, !prev.isEmpty {
            for p in Persona.allCases {
                let k = p.rawValue
                mix[k] = (prev[k] ?? 0) * 0.7 + (mix[k] ?? 0) * 0.3
            }
        }

        // Neglected: owned clothes not worn for 30 days (and owned at least two weeks).
        let cutoff = DateKey.string(input.today.addingTimeInterval(-14 * 86_400))
        let neglected = clothes.filter { item in
            (counts[item.id] ?? 0) == 0 && (item.addedDate ?? "") <= cutoff
        }.prefix(6).map(\.id)

        return UserReading(mix: mix, neglected: Array(neglected), updated: DateKey.string(input.today))
    }

    static func share(_ reading: UserReading?, _ p: Persona) -> Double { reading?.mix[p.rawValue] ?? 0 }

    /// The personas that matter (≥ 15%), strongest first.
    static func leading(_ reading: UserReading?) -> [(Persona, Double)] {
        guard let mix = reading?.mix else { return [] }
        return Persona.allCases.compactMap { p in
            let v = mix[p.rawValue] ?? 0
            return v >= 0.15 ? (p, v) : nil
        }.sorted { $0.1 > $1.1 }
    }

    /// Prompt block: how to build and talk for this person, mixed by share.
    static func guide(_ reading: UserReading?) -> String {
        let lead = leading(reading)
        guard !lead.isEmpty else { return "还不太了解他：稳妥、好看、语气平实。" }
        return lead.map { "- （约\(Int(($0.1 * 100).rounded()))%）\($0.0.guide)" }.joined(separator: "\n")
    }

    private static func clamp(_ v: Double) -> Double { min(1, max(0, v)) }
}
