import SwiftUI
import UIKit

/// 8.0: reading each person, the taste gate, repeat limits, kept images, "换个感觉",
/// journal recognition, gaps and budget.
extension SofuStore {
    var v8: V8State {
        get { state.v8 ?? V8State() }
        set { state.v8 = newValue }
    }

    // MARK: Design language (8.2, learned silently)

    /// The design-language vector learned from what the user picks; nil while nothing is known (neutral).
    var effectiveDesign: DesignLanguage.Profile? {
        guard state.personalization, let p = v8.designPrefs, !p.isEmpty else { return nil }
        return DesignLanguage.unflatten(p)
    }

    /// The user never picks art styles or answers questions: when they choose one of the two
    /// looks, the vector quietly moves 10% towards that look's design language. Small steps
    /// that add up over days; no UI, no quiz.
    func designLearn(_ ids: [String]) {
        guard state.personalization else { return }
        let outfit = ids.compactMap { itemsById[$0] }
        guard !outfit.isEmpty else { return }
        let seen = DesignLanguage.read(outfit)
        var flat = v8.designPrefs ?? DesignLanguage.initial(styles: [])
        let step = 0.10
        for g in DesignLanguage.Group.allCases {
            guard let dist = seen[g] else { continue }
            for k in g.keys {
                let key = "\(g.rawValue).\(k)"
                flat[key] = (flat[key] ?? 0) * (1 - step) + (dist[k] ?? 0) * step
            }
        }
        v8.designPrefs = flat
        #if DEBUG
        print("design_learn groups=\(seen.count)")
        #endif
    }

    /// The soft direction line for the stylist prompt.
    var designPromptLine: String {
        DesignLanguage.promptLine(effectiveDesign, intent: nil, trends: [], chosen: [])
    }

    // MARK: Reading the person

    /// Updates the persona mix at most once a day, smoothly.
    func refreshReading() {
        guard state.personalization else { return }
        if let r = v8.reading, r.updated == todayKey { return }
        let input = UserReader.Input(owned: owned, logs: state.logs,
                                     plans: state.plans.values.sorted { $0.date < $1.date },
                                     finishing: state.profile.finishing, dna: state.styleDNA,
                                     likePhotos: state.likePhotos?.count ?? 0, stretch: state.stretch,
                                     swapCounts: v8.swapCounts, previous: v8.reading, today: today)
        v8.reading = UserReader.read(input)
        #if DEBUG
        print("reading_updated mix=\(UserReader.leading(v8.reading).map { "\($0.0.rawValue):\(Int($0.1 * 100))" })")
        #endif
    }

    /// Persona guide plus what the user keeps swapping out.
    var personaPrompt: String {
        var text = UserReader.guide(state.personalization ? v8.reading : nil)
        let swaps = v8.swapCounts.filter { $0.value >= 3 }.sorted { $0.value > $1.value }
        if let top = swaps.first, let slot = Slot(rawValue: top.key) {
            text += "\n- 他常在“换一件”里改掉\(slot.label)：这个部位多用他自己常穿的，别太冒险。"
        }
        return text
    }

    func noteSwap(_ slot: Slot) {
        guard state.personalization else { return }
        v8.swapCounts[slot.rawValue, default: 0] += 1
    }

    // MARK: Said lines and repeats

    private var weekAgo: String { DateKey.string(today.addingTimeInterval(-7 * 86_400)) }

    var recentPraises: [String] {
        v8.praises.filter { $0.date >= weekAgo }.map(\.text)
    }

    /// Whole outfits worn or picked in the last 14 days (not counting the day being planned).
    var recentOutfitSignatures: [[String]] {
        let cutoff = DateKey.string(today.addingTimeInterval(-14 * 86_400))
        var out: [[String]] = []
        var seen = Set<String>()
        for (day, sig) in v8.outfits where day >= cutoff && day != displayKey {
            let ids = sig.split(separator: ",").map(String.init)
            if seen.insert(sig).inserted { out.append(ids) }
        }
        for log in state.logs where log.date >= cutoff && log.date != displayKey {
            let sig = log.itemIds.sorted().joined(separator: ",")
            if seen.insert(sig).inserted { out.append(log.itemIds) }
        }
        return out
    }

    /// Called when the user picks one of the two looks.
    func notePick(_ chosen: Curation, among sets: [Curation]) {
        var s = v8
        s.outfits[displayKey] = chosen.ids.sorted().joined(separator: ",")
        let cutoff = DateKey.string(today.addingTimeInterval(-30 * 86_400))
        s.outfits = s.outfits.filter { $0.key >= cutoff }
        if let praise = chosen.praise, !praise.isEmpty {
            s.praises.removeAll { $0.date == displayKey }
            s.praises.append(SaidLine(date: displayKey, text: praise))
        }
        s.praises = s.praises.filter { $0.date >= weekAgo }
        if var d = s.direction, sets.contains(where: { $0.isStep == true }) {
            if chosen.isStep == true { d.newPicks += 1 } else { d.oldPicks += 1 }
            s.direction = d
        }
        v8 = s
    }

    // MARK: Taste gate

    func critique(_ looks: [Curation], plan: DayPlan) async -> [StyleCritic.Verdict]? {
        guard !looks.isEmpty else { return nil }
        let map = itemsById
        let c = displayCity
        let st = stylist
        let refs = ReferenceLibrary.shared.looks
        let candidates = looks.map { look in
            let outfit = look.ids.compactMap { map[$0] }
            let six = st.breakdown(outfit, occasion: plan.occasion)
            let sixLine = "\(six.points) 分（" + six.dims.map { "\($0.dimension.label) \(String(format: "%.2f", $0.value))" }.joined(separator: "，") + "）"
            let ref = look.reference.flatMap { r in refs.first { r.hasPrefix($0.label) } }
            return StyleCritic.Candidate(lines: Layering.wearOrder(outfit).map(StyleCurator.describe),
                                         highlight: look.highlight ?? look.reason, step: look.isStep == true, wear: look.wear,
                                         reference: look.reference, orderLine: Layering.orderLine(outfit),
                                         six: sixLine, referenceDetail: ref?.promptLine("原套"), fusion: look.fusion)
        }
        let own = personalDNA.map(StyleDNAReader.block) ?? "以衣橱为准：\(TasteEngine.describe(effectiveTaste ?? TasteEngine.effective(TasteProfile(), items: state.items)).joined(separator: "；"))"
        do {
            let result = try await StyleCritic.review(candidates, occasion: plan.occasionText ?? plan.occasion.rawValue,
                                                      weather: c.isUnknown ? "未知" : c.weatherLine + "，体感 \(c.coldest)–\(c.warmest)℃",
                                                      persona: personaPrompt, ownStyle: own, actionId: UUID().uuidString)
            let valid = result.verdicts.filter { looks.indices.contains($0.index) }
            return valid.isEmpty ? nil : valid
        } catch {
            #if DEBUG
            print("critic_failed \(error.localizedDescription)")
            #endif
            return nil
        }
    }

    // MARK: Direction pacing

    /// How the chosen direction enters the daily looks: two weeks of one new + one old, then more new
    /// unless the user keeps picking the old one.
    func directionPrompt(_ d: ChosenDirection) -> String {
        let start = DateKey.date(d.started) ?? today
        let days = Calendar.current.dateComponents([.day], from: start, to: today).day ?? 0
        let base = "\(d.direction.line)（\(d.direction.keywords.joined(separator: "、"))；参考搭法：\(d.direction.technique)）"
        let picks = d.newPicks + d.oldPicks
        let likesOld = picks >= 4 && Double(d.oldPicks) / Double(picks) > 0.6
        if days < 14 || likesOld {
            return base + "。只让第 4、5 套往这里走，前 3 套保持他原来的样子。"
        }
        return base + "。他已经适应了：第 4、5 套完全按新方向，第 2、3 套也带上新方向的一个元素。"
    }

    // MARK: Makeup / hair use this week

    func noteFinishing(_ style: DailyStyle) {
        var s = v8
        s.finishes.removeAll { $0.date == displayKey }
        s.finishes.append(FinishUse(date: displayKey, kind: "hair", text: style.hair))
        s.finishes.append(FinishUse(date: displayKey, kind: "makeup", text: style.makeup))
        s.finishes = s.finishes.filter { $0.date >= weekAgo }
        v8 = s
    }

    /// Hair or makeup already used twice this week (may not be used again), and ones used once (may be reused as written).
    var finishingLimits: (blocked: [String], reusable: [String]) {
        let week = v8.finishes.filter { $0.date >= weekAgo && $0.date != displayKey }
        var count: [String: Int] = [:]
        for f in week { count[f.text, default: 0] += 1 }
        return (count.filter { $0.value >= 2 }.map(\.key), count.filter { $0.value == 1 }.map(\.key))
    }

    // MARK: Kept images

    /// Stable across launches (Swift's hashValue is not).
    static func stableHash(_ s: String) -> String {
        var h: UInt64 = 1469598103934665603
        for b in s.utf8 { h = (h ^ UInt64(b)) &* 1099511628211 }
        return String(h, radix: 36)
    }

    static func normalized(_ s: String) -> String {
        s.filter { !$0.isWhitespace && !"，。、；,.;".contains($0) }
    }

    /// A daily try-on already drawn for the same clothes (same portrait, no special scene) on another day.
    func reusableTryOn(for key: String) -> String? {
        let parts = key.split(separator: "|", maxSplits: 1).map(String.init)
        guard parts.count == 2, parts[1].hasPrefix("v") else { return nil }
        let tail = "|" + parts[1]
        return state.tryOns.first { $0.key != key && $0.key.hasSuffix(tail) && !$0.key.contains("|trip|") && !$0.key.contains("|s:") && Self.hasTryOnFile($0.value) }?.value
    }

    /// Keeps every image, up to a generous cap; the oldest go first.
    func pruneKeptImages() {
        let cap = 240
        guard state.tryOns.count > cap else { return }
        let sorted = state.tryOns.sorted { $0.key < $1.key }
        let inUse = Set(sorted.suffix(cap).map(\.value))
        for (key, ref) in sorted.prefix(state.tryOns.count - cap) {
            if !inUse.contains(ref) { Self.deleteImage(ref) }
            state.tryOns[key] = nil
        }
    }

    /// 10.0：发型/妆容特写改为手动按钮触发，不再自动画。
    func autoCloseupsIfNeeded() async {
        return
    }

    // MARK: "换个感觉"

    var refreshEligible: Bool {
        guard state.personalization, !state.noGuidance, state.curatorConsent == true, v8.direction == nil else { return false }
        let r = v8.refresh
        if r.lastOffered == todayKey && r.lastDeclined != todayKey { return true }
        guard r.declines < 2, stage != .mirror else { return false }
        let plainish = UserReader.share(v8.reading, .plain) + UserReader.share(v8.reading, .aspiring)
        guard plainish >= 0.3 else { return false }
        let twoWeeks = DateKey.string(today.addingTimeInterval(-14 * 86_400))
        let month = DateKey.string(today.addingTimeInterval(-30 * 86_400))
        if let last = r.lastOffered, last > twoWeeks { return false }
        if let dec = r.lastDeclined, dec > month { return false }
        return true
    }

    func markRefreshOffered() {
        guard v8.refresh.lastOffered != todayKey else { return }
        v8.refresh.lastOffered = todayKey
    }

    func declineRefresh() {
        v8.refresh.lastDeclined = todayKey
        v8.refresh.declines += 1
    }

    var buildingDirections: Bool { directionAdviceID != nil }

    // Directions promise an exact outfit, including shoes. Never draw a partial substitute.
    func directionPieces(_ ids: [String]) -> [Item]? {
        let map = itemsById
        let pieces = ids.compactMap { map[$0] }
        guard pieces.count == ids.count, Set(ids).count == ids.count,
              pieces.allSatisfy({ Self.usable($0, skip: []) }),
              Self.completeInspiration(pieces) else { return nil }
        return pieces
    }

    var needsNewDirections: Bool {
        guard let set = v8.directionSet, !set.directions.isEmpty,
              set.directions.allSatisfy({ directionPieces($0.itemIds) != nil }) else { return true }
        return set.date < DateKey.string(today.addingTimeInterval(-7 * 86_400))
    }

    func buildDirections() async {
        guard !buildingDirections, state.personalization, state.curatorConsent == true else { return }
        guard needsNewDirections else { return }
        let job = UUID()
        directionAdviceID = job
        tryOnFailed.remove("directions#")
        defer { if directionAdviceID == job { directionAdviceID = nil } }
        var codes: [String: Item] = [:]
        var wardrobe: [(code: String, line: String)] = []
        let counts = wearCounts
        for slot in [Slot.top, .bottom, .outer, .shoes, .bag, .acc] {
            for (n, item) in owned.filter({ $0.slot == slot && Self.usable($0, skip: []) }).enumerated() {
                let code = "\(StyleComposer.codePrefix[slot] ?? "X")\(n + 1)"
                codes[code] = item
                wardrobe.append((code: code, line: StyleComposer.line(item, worn: counts[item.id] ?? 0)))
            }
        }
        func currentStyle() -> String {
            personalDNA.map(StyleDNAReader.block) ?? TasteEngine.describe(effectiveTaste ?? TasteEngine.effective(TasteProfile(), items: state.items)).joined(separator: "；")
        }
        let p = state.profile
        let input = DirectionAdvisor.Input(
            wardrobe: wardrobe, portrait: p.directionPortrait, gender: genderLabel,
            hair: p.directionHair,
            ownStyle: currentStyle(),
            persona: personaPrompt, finishing: Array(p.finishing).sorted())
        // Match the submitted codes by identity, independent of wardrobe order.
        func wardrobeStillMatches() -> Bool {
            let current = Dictionary(owned.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
            let counts = wearCounts
            return wardrobe.allSatisfy { entry in
                guard let original = codes[entry.code], let item = current[original.id],
                      item.slot == original.slot else { return false }
                return StyleComposer.line(item, worn: counts[item.id] ?? 0) == entry.line
            }
        }
        func isCurrent() -> Bool {
            directionAdviceID == job && state.personalization && state.curatorConsent == true && !Task.isCancelled
                && state.profile.directionPortrait == input.portrait && state.profile.directionHair == input.hair
                && currentStyle() == input.ownStyle && personaPrompt == input.persona
                && state.profile.finishing.sorted() == input.finishing && genderLabel == input.gender && wardrobeStillMatches()
        }
        do {
            let raw = try await DirectionAdvisor.advise(input)
            guard isCurrent() else { return }
            let directions = raw.directions.prefix(3).compactMap { d -> StyleDirection? in
                var ids: [String] = []
                for c in d.items {
                    if let item = codes[c.trimmingCharacters(in: .whitespaces).uppercased()], !ids.contains(item.id) { ids.append(item.id) }
                }
                guard directionPieces(ids) != nil else { return nil }
                return StyleDirection(id: UUID().uuidString, line: Copywriter.clamp(d.line, 26), itemIds: ids,
                                      technique: Copywriter.clamp(d.technique, 22), hair: Copywriter.clamp(d.hair, 26),
                                      makeup: Copywriter.clamp(d.makeup, 26), keywords: Array(d.keywords.prefix(4)))
            }
            let hairs = raw.hairs.prefix(3).map { HairIdea(id: UUID().uuidString, name: Copywriter.clamp($0.name, 12),
                                                            why: Copywriter.clamp($0.why, 30), barber: Copywriter.clamp($0.barber, 44)) }
            guard !directions.isEmpty else { throw RecognizeError.unreadable }
            v8.directionSet = DirectionSet(date: todayKey, directions: Array(directions), hairs: Array(hairs))
        } catch {
            guard isCurrent() else { return }
            tryOnFailed.insert("directions#")
            return
        }
        await drawDirectionImages()
    }

    func directionKey(_ d: StyleDirection) -> String {
        "dir|\(d.id)|v\(state.profile.portraitVersion)|\(d.itemIds.sorted().joined(separator: ","))"
    }

    func hairIdeaKey(_ h: HairIdea) -> String { "idea|v\(state.profile.portraitVersion)|\(Self.stableHash(h.name + h.barber))" }

    /// Try-ons for the three directions and close-ups of the hairstyles, drawn in parallel.
    func drawDirectionImages() async {
        guard state.curatorConsent == true, tryOnReady, let set = v8.directionSet else { return }
        await withTaskGroup(of: Void.self) { group in
            for d in set.directions {
                group.addTask { await self.generateDirectionTryOn(d) }
            }
            for h in set.hairs {
                group.addTask { await self.generateHairIdea(h) }
            }
        }
    }

    func generateDirectionTryOn(_ d: StyleDirection) async {
        let key = directionKey(d)
        func isActive() -> Bool {
            state.curatorConsent == true && v8.directionSet?.directions.contains(d) == true
                && directionPieces(d.itemIds) != nil
        }
        guard isActive(), tryOnReady, availableTryOn(key) == nil, !generatingTryOns.contains(key) else { return }
        guard let items = directionPieces(d.itemIds) else { return }
        let person = state.profile.bodyPhotos.prefix(3).compactMap { Self.loadImage($0)?.jpeg(maxEdge: 896) }
        guard !items.isEmpty, !person.isEmpty else { return }
        let ordered = Layering.wearOrder(items)
        let pieces = ordered.map { Self.tryOnPiece($0, in: ordered) }
        var style = dailyStyle
        style.hair = d.hair
        style.makeup = d.makeup
        let job = beginTryOn(key)
        defer { finishTryOn(job, key: key) }
        do {
            let image = try await TryOnGenerator.generate(person: Array(person), pieces: pieces, style: style,
                                                          gender: genderPrompt, setting: Self.setting(.commute),
                                                          actionId: UUID().uuidString,
                                                          styleChoice: d.hair,
                                                          facialHair: state.profile.portraitInfo?.facialHair,
                                                          details: TryOnDetail.text(items))
            guard isActive(), isCurrentTryOn(job, key: key) else { return }
            let fixed = await ColorCalibrator.calibrateOutfit(image, pieces: Self.calibrationPieces(items))
            guard isActive(), isCurrentTryOn(job, key: key) else { return }
            if let ref = Self.saveImage(fixed, prefix: "tryon") { state.tryOns[key] = ref }
        } catch {
            guard isActive(), isCurrentTryOn(job, key: key) else { return }
            tryOnFailed.insert(key)
        }
    }

    func availableHairIdea(_ key: String) -> String? {
        guard let ref = state.closeups[key], Self.hasTryOnFile(ref) else { return nil }
        return ref
    }

    func generateHairIdea(_ h: HairIdea) async {
        let key = hairIdeaKey(h)
        let previous = state.closeups[key]
        let selected = v8.direction?.direction
        func isActive() -> Bool {
            state.curatorConsent == true && tryOnReady && !Task.isCancelled
                && v8.direction?.direction == selected && v8.directionSet?.hairs.contains(h) == true
                && state.closeups[key] == previous && availableHairIdea(key) == nil
        }
        guard isActive(), !generatingTryOns.contains(key) else { return }
        let person = state.profile.bodyPhotos.prefix(3).compactMap { Self.loadImage($0)?.jpeg(maxEdge: 896) }
        guard !person.isEmpty else { return }
        let job = beginTryOn(key)
        defer { finishTryOn(job, key: key) }
        do {
            let img = try await Imagery.closeup(person: Array(person), kind: "hair", text: "\(h.name)：\(h.barber)")
            guard isActive(), isCurrentTryOn(job, key: key) else { return }
            if let ref = Self.saveImage(img, prefix: "close") { state.closeups[key] = ref }
            else { tryOnFailed.insert(key) }
        } catch {
            guard isActive(), isCurrentTryOn(job, key: key) else { return }
            tryOnFailed.insert(key)
        }
    }

    /// The user picks a direction (and optionally a hairstyle); daily looks start moving towards it.
    @discardableResult
    func chooseDirection(_ d: StyleDirection, hair: HairIdea?) -> Bool {
        guard state.personalization, v8.directionSet?.directions.contains(d) == true,
              directionPieces(d.itemIds) != nil else { return false }
        v8.direction = ChosenDirection(direction: d, started: todayKey)
        v8.refresh.lastOffered = todayKey
        if let hair { acceptStyleChoice("\(hair.name)：\(hair.barber)") }
        return true
    }

    func leaveDirection() {
        v8.direction = nil
    }

    // MARK: Journal recognition

    func readJournalPhoto(_ image: UIImage, review: JournalReview) async {
        // 日记照有自己的同意开关：同意存穿搭截图不等于同意日记照也发给 AI。
        guard acceptsJournalReview(review),
              let data = image.jpeg(maxEdge: 768) else { return }
        let entryId = review.entryId
        let date = review.date
        let map = itemsById
        let outfit = state.logs.first { $0.date == date }?.itemIds.compactMap { map[$0] }.map(StyleCurator.describe) ?? []
        guard let note = try? await JournalPraiser.read(photo: data, outfit: outfit, persona: personaPrompt, used: recentPraises),
              acceptsJournalReview(review) else { return }
        var s = v8
        s.journalNotes[entryId] = note
        if !note.praise.isEmpty { s.praises.append(SaidLine(date: todayKey, text: note.praise)) }
        let ids = Set(state.journal.map(\.id))
        s.journalNotes = s.journalNotes.filter { ids.contains($0.key) }
        v8 = s
    }

    // MARK: Gaps and budget

    static let budgetTiers: [(id: String, label: String, total: Int?)] = [
        ("1000", "1000 以内", 1000), ("3000", "1000–3000", 3000), ("8000", "3000–8000", 8000), ("none", "不设上限", nil),
    ]

    var budgetTotal: Int? {
        guard let tier = v8.gapPlan?.tier else { return nil }
        return Self.budgetTiers.first { $0.id == tier }?.total
    }

    func budget(for pick: GapPick) -> Int? {
        if let b = pick.budget { return b }
        guard let total = budgetTotal else { return nil }
        return Int((Double(total) * pick.share / 50).rounded()) * 50
    }

    var budgetLeft: Int? {
        guard let total = budgetTotal else { return nil }
        return total - (v8.gapPlan?.picks.compactMap(\.spent).reduce(0, +) ?? 0)
    }

    /// When it is too early to suggest buying, the one line shown instead. Timing follows the reading.
    var gapWait: String? {
        if v8.gapPlan != nil { return nil }
        if state.logs.count < 3 { return "先穿几天现有的搭配，再来看缺什么。" }
        let r = v8.reading
        if UserReader.share(r, .repeater) >= 0.35, (r?.neglected.count ?? 0) >= 3 {
            return "衣橱里还有几件很久没穿，先把它们穿起来。"
        }
        if UserReader.leading(r).first?.0 == .aspiring, v8.direction == nil, v8.refresh.declines < 2 {
            return "先在今天页挑一个想试的方向，再按它来补。"
        }
        return nil
    }

    /// The old single gap card yields to the reading: those who barely wear what they own see it less.
    var showsGapCard: Bool {
        UserReader.share(v8.reading, .repeater) < 0.35
    }

    var planningGaps: Bool { generatingTryOns.contains("gaps#") }
    var gapsFailed: Bool { tryOnFailed.contains("gaps#") }

    func buildGapPlan(tier: String) async {
        guard !planningGaps, state.curatorConsent == true else { return }
        generatingTryOns.insert("gaps#")
        tryOnFailed.remove("gaps#")
        defer { generatingTryOns.remove("gaps#") }
        refreshReading()
        let counts = wearCounts
        let wardrobe = owned.map { StyleComposer.line($0, worn: counts[$0.id] ?? 0) }
        let label = Self.budgetTiers.first { $0.id == tier }?.label ?? "不设上限"
        let sizes = state.sizeRecords.suffix(8).map { "\($0.brandName) \($0.category) \($0.size)" }.joined(separator: "；").ifEmpty("无")
        let input = GapPlanner.Input(
            wardrobe: wardrobe, persona: personaPrompt, direction: v8.direction?.direction.line,
            budget: tier == "none" ? "不设上限，按性价比推荐" : "总预算 \(label) 元",
            gender: genderLabel, sizes: sizes,
            ownStyle: personalDNA.map(StyleDNAReader.block) ?? "以衣橱为准")
        do {
            let picks = try await GapPlanner.plan(input)
            guard !picks.isEmpty else { throw RecognizeError.unreadable }
            v8.gapPlan = GapPlan(date: todayKey, tier: tier, picks: picks)
        } catch {
            tryOnFailed.insert("gaps#")
        }
    }

    func setGapTier(_ tier: String) {
        guard var plan = v8.gapPlan else { return }
        plan.tier = tier
        for i in plan.picks.indices { plan.picks[i].budget = nil }
        v8.gapPlan = plan
    }

    func setGapBudget(_ pickId: String, yuan: Int?) {
        guard var plan = v8.gapPlan, let i = plan.picks.firstIndex(where: { $0.id == pickId }) else { return }
        plan.picks[i].budget = yuan
        v8.gapPlan = plan
    }

    func gapStyleKey(_ s: GapStyle) -> String { "gapstyle#\(s.id)" }

    /// One illustration per style, drawn when the user opens it.
    func drawGapStyle(_ pick: GapPick, _ style: GapStyle) async {
        let busy = gapStyleKey(style)
        guard style.image == nil, !generatingTryOns.contains(busy) else { return }
        generatingTryOns.insert(busy)
        tryOnFailed.remove(busy)
        defer { generatingTryOns.remove(busy) }
        let shoe = pick.category.contains("鞋")
            ? " Exactly ONE single shoe in side profile facing left; never a pair, never multiple shoes in one image."
            : ""
        let prompt = """
        Product photo of a single garment on a plain warm off-white background (#F7F5F1), soft daylight, no person, no text, no logo.\(shoe)
        Item: \(pick.color) \(pick.category), \(pick.fabric), \(pick.fit). Style: \(style.name), \(style.points).
        Centered, full item visible, realistic fabric texture, catalogue style.
        """
        do {
            let data = try await AIClient.generateImage(prompt: prompt, images: [], actionId: UUID().uuidString)
            guard let img = ImageCache.downsampled(data), let ref = Self.saveImage(img, prefix: "gap") else { throw RecognizeError.unreadable }
            guard var plan = v8.gapPlan, let i = plan.picks.firstIndex(where: { $0.id == pick.id }),
                  let j = plan.picks[i].styles.firstIndex(where: { $0.id == style.id }) else { return }
            plan.picks[i].styles[j].image = ref
            v8.gapPlan = plan
        } catch {
            tryOnFailed.insert(busy)
        }
    }

    /// A pasted wish item: which gap does it fill?
    func matchGap(itemId: String) {
        guard var plan = v8.gapPlan, let item = itemsById[itemId] else { return }
        let open = plan.picks.indices.filter { !plan.picks[$0].done && plan.picks[$0].matchedItemId == nil && plan.picks[$0].slot == item.slot.rawValue }
        guard !open.isEmpty else { return }
        let text = item.name + (item.styleName ?? "") + item.colorName
        let best = open.max { a, b in
            score(plan.picks[a], text) < score(plan.picks[b], text)
        } ?? open[0]
        plan.picks[best].matchedItemId = itemId
        v8.gapPlan = plan
    }

    private func score(_ p: GapPick, _ text: String) -> Int {
        var s = 0
        for word in [p.category, p.color, p.fabric] {
            for ch in Set(word) where text.contains(ch) { s += 1 }
        }
        return s
    }

    func gapFor(itemId: String) -> GapPick? {
        v8.gapPlan?.picks.first { $0.matchedItemId == itemId }
    }

    /// "已买到": tick the gap and take the price off the budget.
    func markGapBought(itemId: String) {
        guard var plan = v8.gapPlan, let i = plan.picks.firstIndex(where: { $0.matchedItemId == itemId }) else { return }
        plan.picks[i].done = true
        plan.picks[i].spent = itemsById[itemId]?.price ?? budget(for: plan.picks[i]) ?? 0
        v8.gapPlan = plan
    }

    static func searchURL(_ keyword: String, shop: String) -> URL? {
        let q = keyword.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? keyword
        return shop == "jd"
            ? URL(string: "https://search.jd.com/Search?keyword=\(q)&enc=utf-8")
            : URL(string: "https://s.taobao.com/search?q=\(q)")
    }

    // MARK: Privacy

    /// Personalisation off: forget the reading and what was said.
    func clearV8Learning() {
        var s = v8
        s.reading = nil
        s.praises = []
        s.swapCounts = [:]
        s.journalNotes = [:]
        v8 = s
    }

    /// Photos withdrawn: the directions' pictures go with them.
    func clearV8Portrait() {
        v8.directionSet = nil
    }
}
