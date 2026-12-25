import Foundation
import SwiftUI
import UIKit
import ImageIO
import UserNotifications

@Observable
final class SofuStore {
    var state: AppState {
        didSet {
            // Retire immediately, including off → on and A → B → A transitions.
            if state.curatorConsent != true || state.portraitConsent != true { retireDirectionJobs() }
            if state.personalization != oldValue.personalization || state.curatorConsent != true {
                directionAdviceID = nil
            }
            if let job = dnaRequest, !acceptsDNA(job) { dnaRequest = nil }
            if !journalReviews.isEmpty {
                journalReviews = journalReviews.filter { matchesJournalSource($0.value) }
                // Portrait permission can lapse independently of journal commentary.
                if state.portraitConsent != true {
                    for id in journalReviews.keys { journalReviews[id]?.portraitAllowed = false }
                }
            }
            if oldValue.aiConsent == true && state.aiConsent != true {
                recognitionConsentID = UUID()
            }
            itemsCache = nil
            retireStaleFlats()
            retireStaleAttrSources()
            derived.removeAll(keepingCapacity: true)
            retireInvalidPlanTryOns()
            scheduleSave()
        }
    }
    @ObservationIgnored private(set) var recognitionConsentID = UUID()

    // Keep only active batch inputs. Once removed, even an A → B → A edit cannot revive a read.
    @ObservationIgnored var attrBatchID: UUID?
    @ObservationIgnored var attrSources: [String: Item] = [:]

    private func retireStaleAttrSources() {
        guard attrBatchID != nil else { return }
        guard state.aiConsent == true else {
            attrBatchID = nil
            attrSources.removeAll()
            return
        }
        for (id, source) in attrSources {
            guard let live = itemsById[id], live.owned, live.attrsChecked != true,
                  live.name == source.name, live.slot == source.slot,
                  live.originalImg == source.originalImg, live.img == source.img else {
                attrSources[id] = nil
                continue
            }
        }
    }

    @ObservationIgnored private var itemsCache: [String: Item]?
    /// 8.3: values computed from `state` (stylist, scores, swap lists, filtered wardrobe), kept until the state
    /// changes, so a redraw of the home screen does not re-run the stylist over a hundred pieces.
    @ObservationIgnored private var derived: [String: Any] = [:]

    func memo<T>(_ key: String, _ build: () -> T) -> T {
        _ = state.slotRulesVersion   // keeps views observing `state` even when the value comes from the cache
        if let hit = derived[key] as? T { return hit }
        let value = build()
        derived[key] = value
        return value
    }
    @ObservationIgnored private var savePending = false

    /// Plan key currently being reviewed by the AI curator.
    var curatingKey: String?
    /// Keys whose AI review failed this session (fall back to rules, no retry loop).
    private var curateFailed: Set<String> = []
    /// Daily hair / makeup / accessory key being written by the AI.
    var stylingKey: String?
    private var styleFailed: Set<String> = []
    /// Try-on images being generated, and the ones that failed this session.
    var generatingTryOns: Set<String> = []
    var tryOnFailed: Set<String> = []

    // Only the flat-lay source, prompt inputs and destination matter here.
    struct FlatSource: Equatable {
        let name: String, image: String, original: String?, previous: String?
        let slot: Slot

        init(_ item: Item) {
            name = item.name
            image = item.img
            original = item.originalImg
            previous = item.flatImg
            slot = item.slot
        }
    }
    @ObservationIgnored var flatJobs: [String: (id: UUID, source: FlatSource)] = [:]

    private func retireStaleFlats() {
        guard !flatJobs.isEmpty else { return }
        for (key, job) in flatJobs {
            if state.aiConsent != true || itemsById[key].map(FlatSource.init) != job.source {
                flatJobs[key] = nil
                generatingTryOns.remove("flat#" + key)
            }
        }
    }

    // Ordinary try-ons, direction images and hairstyle ideas own these tokens. Other previews
    // share generatingTryOns and must keep their own loading state.
    struct TryOnJob {
        let id = UUID()
        let refs: [String]
        let version: Int
        let priorImage: String?
    }
    private var tryOnJobs: [String: (id: UUID, calendarShoe: String?)] = [:]

    func beginTryOn(_ key: String, calendarShoe: String? = nil) -> TryOnJob {
        let job = TryOnJob(refs: Array(state.profile.bodyPhotos.prefix(3)), version: state.profile.portraitVersion, priorImage: state.tryOns[key])
        tryOnJobs[key] = (job.id, calendarShoe)
        generatingTryOns.insert(key)
        tryOnFailed.remove(key)
        tryOnFailed.remove("source#" + key)
        return job
    }

    func isCurrentTryOn(_ job: TryOnJob, key: String) -> Bool {
        tryOnJobs[key]?.id == job.id && tryOnReady && state.tryOns[key] == job.priorImage
            && availableTryOn(key) == nil && currentDayTryOn(key)
            && state.profile.portraitVersion == job.version
            && state.profile.bodyPhotos.prefix(3).elementsEqual(job.refs)
    }

    func finishTryOn(_ job: TryOnJob, key: String) {
        guard tryOnJobs[key]?.id == job.id else { return }
        tryOnJobs[key] = nil
        generatingTryOns.remove(key)
    }

    // A temporary loss of a required piece must retire ownership even if
    // the same key becomes usable again before the service returns.
    func retireInvalidPlanTryOns() {
        for (key, job) in tryOnJobs {
            if let shoe = job.calendarShoe {
                if state.items.contains(where: { $0.id == shoe && $0.inRecPool }) { continue }
            } else {
                guard key.contains("|adopt:"), !currentDayTryOn(key) else { continue }
            }
            tryOnJobs[key] = nil
            generatingTryOns.remove(key)
        }
    }

    func retireDirectionJobs() {
        let keys = tryOnJobs.keys.filter { $0.hasPrefix("idea|") || $0.hasPrefix("dir|") }
        for key in keys {
            tryOnJobs[key] = nil
            generatingTryOns.remove(key)
        }
    }

    func retireTryOnJobs() {
        generatingTryOns.subtract(tryOnJobs.keys)
        tryOnJobs.removeAll()
    }

    var portraitDrawingID: UUID?
    var drawingPortrait: Bool { portraitDrawingID != nil }
    private var portraitTextRequest: (id: UUID, refs: [String])?
    var analyzingPortrait: Bool { drawingPortrait || portraitTextRequest != nil }
    var analyzingDNA: Bool { dnaRequest != nil }
    var directionAdviceID: UUID?
    private struct DNARequest {
        let id = UUID()
        let own: [String]
        let likes: [String]
        let baseline: StyleDNA?
        let journalID: String?
    }
    private var dnaRequest: DNARequest?

    private var dnaOwnRefs: [String] {
        state.portraitConsent == true ? Array(state.profile.bodyPhotos.prefix(5)) : []
    }
    private var dnaLikeRefs: [String] {
        canReadLikes ? Array(likePhotos.prefix(4)) : []
    }

    private func dnaInputs(journalID: String? = nil) -> DNARequest {
        DNARequest(own: dnaOwnRefs, likes: dnaLikeRefs,
                   baseline: state.styleDNA, journalID: journalID)
    }

    private func acceptsDNA(_ job: DNARequest) -> Bool {
        guard dnaRequest?.id == job.id, state.personalization,
              state.styleDNA == job.baseline else { return false }
        if let id = job.journalID {
            guard state.journalConsent == true, state.portraitConsent == true,
                  state.journal.contains(where: { $0.id == id }) else { return false }
        }
        return job.own == dnaOwnRefs && job.likes == dnaLikeRefs
    }

    // One in-flight review per entry. Consent loss retires the token even if
    // the same entry and permission are restored before the response arrives.
    struct JournalReview {
        let id = UUID()
        let entryId: String
        let date: String
        let photo: String
        var portraitAllowed: Bool
    }
    private var journalReviews: [String: JournalReview] = [:]

    private func beginJournalReview(entryId: String, date: String, photo: String) -> JournalReview {
        let review = JournalReview(entryId: entryId, date: date, photo: photo,
                                   portraitAllowed: state.portraitConsent == true)
        journalReviews[entryId] = review
        return review
    }

    private func matchesJournalSource(_ review: JournalReview) -> Bool {
        state.journalConsent == true && state.journal.contains {
            $0.id == review.entryId && $0.date == review.date && $0.img == review.photo
        }
    }

    func acceptsJournalReview(_ review: JournalReview) -> Bool {
        !Task.isCancelled && journalReviews[review.entryId]?.id == review.id && matchesJournalSource(review)
    }

    var tripBusy = false

    private static var fileURL: URL {
        URL.documentsDirectory.appending(path: "sofu-state.json")
    }

    private static var backupURL: URL {
        URL.documentsDirectory.appending(path: "sofu-state.backup.json")
    }

    #if DEBUG && SOFU_OFFLINE_TEST_HOST
    // A synthetic store must never load, migrate or overwrite the device's state.
    @ObservationIgnored private(set) var previewSaveAttempts: Int? = nil

    init(previewFixture: AppState) {
        state = previewFixture
        previewSaveAttempts = 0
    }
    #endif

    init() {
        if let data = try? Data(contentsOf: Self.fileURL),
           let decoded = try? JSONDecoder().decode(AppState.self, from: data) {
            state = decoded
        } else if let data = try? Data(contentsOf: Self.backupURL),
                  let decoded = try? JSONDecoder().decode(AppState.self, from: data) {
            // 主文件读不出来时先用备份，绝不直接拿空状态覆盖。
            state = decoded
        } else {
            state = AppState()
            // 原文件先留一份备份，再让空状态落盘，避免启动即永久丢数据。
            if let data = try? Data(contentsOf: Self.fileURL) {
                try? data.write(to: Self.backupURL, options: .atomic)
            }
        }
        migrateLoaded()
    }

    /// Called after every save; the account backup listens here.
    @ObservationIgnored var onSave: (() -> Void)?

    /// One-time upgrades of a stored state (also run on a state restored from the account).
    func migrateLoaded() {
        if state.onboarded && state.firstUse == nil {
            // 1.0 users: count from their earliest log so guidance does not restart from zero.
            state.firstUse = state.logs.map(\.date).min() ?? DateKey.string(.now)
        }
        if state.slotRulesVersion < 1 {
            // 7.6: one rule for every cardigan (open front = outerwear), applied once to the existing wardrobe.
            for i in state.items.indices { SlotRules.normalize(&state.items[i]) }
            state.slotRulesVersion = 1
        }
        if state.slotRulesVersion < 2 {
            // 7.7: file every existing piece under a kind, inside the slot it already has.
            for i in state.items.indices where state.items[i].kind == nil {
                if let k = GarmentKind.infer(state.items[i], keepSlot: true) { state.items[i].kind = k.rawValue }
            }
            state.slotRulesVersion = 2
        }
        if state.slotRulesVersion < 3 {
            // 8.3: one spelling per brand (优衣库/uniqlo → UNIQLO, anta → 安踏).
            BrandNames.normalize(&state.items)
            state.slotRulesVersion = 3
        }
    }

    /// The one spelling for a brand, matching what the wardrobe already uses.
    func canonicalBrand(_ raw: String?) -> String? {
        BrandNames.canonical(raw, known: state.items.compactMap(\.brand))
    }

    /// A burst of changes (a batch of 20 pieces, a re-plan) is written once at the end of the run-loop turn,
    /// not once per change: with a hundred pieces each write is a large JSON file.
    private func scheduleSave() {
        #if DEBUG && SOFU_OFFLINE_TEST_HOST
        if let count = previewSaveAttempts {
            previewSaveAttempts = count + 1
            return
        }
        #endif
        guard !savePending else { return }
        savePending = true
        DispatchQueue.main.async { [weak self] in
            guard let self, self.savePending else { return }
            self.save()
        }
    }

    func save() {
        #if DEBUG && SOFU_OFFLINE_TEST_HOST
        if let count = previewSaveAttempts {
            previewSaveAttempts = count + 1
            return
        }
        #endif
        savePending = false
        guard let data = try? JSONEncoder().encode(state) else { return }
        try? data.write(to: Self.fileURL, options: .atomic)
        onSave?()
    }

    // MARK: Basics

    var itemsById: [String: Item] {
        _ = state.slotRulesVersion
        if let itemsCache { return itemsCache }
        let map = Dictionary(state.items.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        itemsCache = map
        return map
    }
    var owned: [Item] { memo("owned") { state.items.filter(\.owned) } }
    var wishlist: [Item] { memo("wishlist") { state.items.filter { !$0.owned } } }
    /// When the forecast was last fetched (this launch only).
    @ObservationIgnored var weatherFetchedAt: Date?

    var city: City {
        if let live = state.forecast.first(where: { $0.forDate == todayKey }) { return live }
        if let live = state.liveCity, live.forDate == todayKey { return live }
        return state.liveCity.map { var c = $0; c.sky = c.sky.isEmpty ? "多云" : c.sky; return c } ?? .unknown
    }
    var today: Date { DateKey.today }
    var todayKey: String { DateKey.string(today) }
    var lucky: String { LuckyColor.of(today) }
    var wearCounts: [String: Int] { memo("wearCounts") { Stylist.wearCounts(logs: state.logs) } }
    var library: SizeLibrary { BrandLibrary.shared.library }

    /// Learned taste blended over the wardrobe. Nil when personalization is off.
    var effectiveTaste: TasteProfile? {
        memo("taste") { state.personalization ? TasteEngine.effective(state.taste, items: state.items) : nil }
    }

    func learn(_ items: [Item], weight: Double) {
        guard state.personalization, !items.isEmpty else { return }
        TasteEngine.learn(&state.taste, items: items, weight: weight)
        // Scalar learning is order-dependent. Keep subsequent independent edits on undo.
        if var undo = state.wearTasteUndo {
            TasteEngine.learn(&undo.withoutWear, items: items, weight: weight)
            state.wearTasteUndo = undo
        }
    }

    // At midnight displayKey may not change: it already showed tomorrow at 20:00.
    @ObservationIgnored private var activatedDay: String?

    func activateDayIfNeeded(restoring: Bool = false) {
        let day = todayKey
        guard restoring || day != activatedDay else { return }
        activatedDay = day
        if let undo = state.wearTasteUndo, undo.log.date != day { state.wearTasteUndo = nil }
        applyChosenFuturePlan()
        ensurePlan()
    }

    func startup() async {
        releaseWashed()
        syncWornPlans()
        activateDayIfNeeded(restoring: true)
        checkMilestones()
        async let weather: Void = refreshWeather()
        async let brands: Void = BrandLibrary.shared.refreshIfNeeded()
        _ = await (weather, brands)
        await refreshTrendsIfNeeded()
        await redoShoeFlatsIfNeeded()
        await backfillAttrsIfNeeded()
    }

    // MARK: Weather and trends

    /// Real 16-day forecast at the phone's location.
    func refreshWeather(force: Bool = false) async {
        guard WeatherService.shared.isAuthorized else { return }
        if !force, let at = weatherFetchedAt, Date.now.timeIntervalSince(at) < 3600,
           state.forecast.contains(where: { $0.forDate == todayKey }) { return }
        let days = await WeatherService.shared.daysHere()
        guard let first = days.first(where: { $0.forDate == todayKey }) ?? days.first else { return }
        weatherFetchedAt = .now
        state.forecast = days
        state.liveCity = first
        await tuneFuturePlans()
    }

    // One outfit a day: the day's pick is final once made; the weather card carries the dressing hint.

    /// Weekly 当季趋势: the shared report the backend builds every Monday; the old on-phone
    /// search only when that report cannot be reached (search terms only, no user data).
    func refreshTrendsIfNeeded() async {
        await refreshInspirationsIfNeeded()
        await TrendFeed.shared.refreshIfNeeded()
        await ReferenceLibrary.shared.refreshIfNeeded()
        if let r = TrendFeed.shared.report {
            state.trends = Array(r.lines.prefix(8))
            state.trendsDate = r.updated
            return
        }
        if let d = state.trendsDate, let last = DateKey.date(d), Date.now.timeIntervalSince(last) < 7 * 86_400 { return }
        guard let points = try? await TrendService.fetch(), !points.isEmpty else { return }
        state.trends = points
        state.trendsDate = DateKey.string(.now)
    }

    /// Weekly outfit formulas from editors and outfit bloggers (search terms only, no user data).
    /// 7.9: searched around the style families closest to the user (family words only, no user data).
    func refreshInspirationsIfNeeded() async {
        let focus = StyleFamilies.closest(personalDNA).map(\.search)
        let focusKey = focus.joined(separator: "|")
        if let d = state.inspirationsDate, let last = DateKey.date(d), Date.now.timeIntervalSince(last) < 7 * 86_400,
           (state.inspirationsFocus ?? "") == focusKey { return }
        guard let points = try? await TrendService.fetchInspirations(focus: focus), !points.isEmpty else { return }
        state.inspirations = points
        state.inspirationsDate = DateKey.string(.now)
        state.inspirationsFocus = focusKey
    }

    // MARK: Onboarding

    func finishOnboarding(items: [Item], picks: [TasteEngine.Pick], profile: Profile) {
        var taste = TasteProfile()
        for p in picks { TasteEngine.learn(&taste, from: p.taste, weight: TasteEngine.pick) }
        let prepared = items.map { i -> Item in
            var item = i
            if item.taste == nil { item.taste = TasteEngine.tag(item) }
            return item
        }
        state = Seed.initialState(items: prepared, taste: taste, profile: profile, previous: state)
        ensurePlan()
    }

    // MARK: Tomorrow's plan

    /// 9.0 新六维评分（每日推荐决定和展示都用它）。
    func outfitScore(_ ids: [String], occasion: Occasion) -> SixResult? {
        let list = ids.compactMap { itemsById[$0] }
        guard !list.isEmpty else { return nil }
        let intent = plan?.effectiveIntent
        return memo("six|\(displayKey)|\(occasion.rawValue)|\(intent?.rawValue ?? "-")|\(ids.joined(separator: ","))") {
            SixScore.score(list, sixContext(occasion: occasion, intent: intent))
        }
    }

    /// 只用真填过的尺寸和身高，没填的不猜。
    func sixContext(occasion: Occasion, intent: DayIntent?) -> SixContext {
        let p = state.profile
        let c = displayCity
        // 任务七：主观痛点不再收集，身形和比例全部由测量数字推算
        let bp = ProportionCalculator.from(p)
        return SixContext(occasion: occasion, intent: intent, height: p.height,
                          bust: p.measured.contains("bust") ? p.bust : nil,
                          waist: p.measured.contains("waist") ? p.waist : nil,
                          hips: p.measured.contains("hips") ? p.hips : nil,
                          coldest: c.isUnknown ? nil : c.coldest,
                          pains: [],
                          legStatus: bp.legStatus, armStatus: bp.armStatus, shape: bp.shape)
    }

    var stylist: Stylist {
        memo("stylist|\(todayKey)|\(displayKey)") { makeStylist() }
    }

    private func makeStylist(for key: String? = nil) -> Stylist {
        let displayKey = key ?? self.displayKey
        // 排今天的搭配时不算今天已穿的记录；晚上排明天（displayKey 是明天）时要看到今天穿了什么，
        // 否则“不和最近两天穿过的上下装重复”就瞎了一天。
        let logs = displayKey == todayKey ? state.logs.filter { $0.date != todayKey } : state.logs
        let skip = Set(state.v11?.skipped[displayKey] ?? [])
        return Stylist(items: skip.isEmpty ? state.items : state.items.filter { !skip.contains($0.id) }, logs: logs, city: weather(on: displayKey) ?? .unknown, date: DateKey.date(displayKey) ?? today,
                taste: effectiveTaste, profile: state.profile,
                design: effectiveDesign)
    }

    // MARK: Morning and evening (one outfit a day)

    /// After 20:00 the home page shows tomorrow's outfit; past midnight it becomes today's without redrawing.
    private static let eveningStartHour = 20
    var eveningMode: Bool { Calendar.current.component(.hour, from: .now) >= Self.eveningStartHour }
    var displayKey: String {
        // Read the clock once so midnight cannot advance an evening plan twice.
        let now = Date.now
        let calendar = Calendar.current
        let offset = calendar.component(.hour, from: now) >= Self.eveningStartHour ? 1 : 0
        return DateKey.string(calendar.date(byAdding: .day, value: offset, to: now) ?? now)
    }
    var displayDate: Date { DateKey.date(displayKey) ?? today }
    var displayCity: City { weather(on: displayKey) ?? .unknown }

    func ensurePlan() {
        guard state.onboarded else { return }
        for key in Set([todayKey, displayKey]) { ensurePlan(for: key) }
    }

    func ensurePlan(for key: String) {
        // 10.0 固化：已有记录只读，不重挑。删衣只影响显示（items 里少一件），不整套重来。
        if state.plans[key] != nil { return }
        let dayCity = weather(on: key) ?? .unknown
        let dayDate = DateKey.date(key) ?? displayDate
        let rec = outfits(for: .commute, weather: dayCity, date: dayDate, count: 1).first
            ?? makeStylist(for: key).recommend(.commute).itemIds
        var p = DayPlan(date: key, occasion: .commute, baseItemIds: rec,
                                   makeupId: Copywriter.suggestedLook(for: .commute))
        p.solid = true; p.source = "routine"
        // 11：常规推荐也走配饰决策流
        let skip = Set(v11.skipped[key] ?? [])
        let main = rec.compactMap { itemsById[$0] }.filter { Self.usable($0, skip: skip) }
        if !main.isEmpty {
            let (deco, pack) = decorated(main, plan: p)
            p.baseItemIds = deco.map(\.id)
            p.pack = pack
        }
        state.plans[key] = p
        logWrite("routine \(key) \(p.baseItemIds.joined(separator: ","))")
    }

    func logWrite(_ line: String) {
        let stamped = "\(Int(Date().timeIntervalSince1970)) \(line)"
        #if DEBUG
        print("solid_write \(stamped)")
        #endif
        state.writeLog.append(stamped)
        state.writeLog = Self.boundedWriteLog(state.writeLog, style: state.tomorrowStyle)
    }

    // Keep the active form's only date evidence inside the existing log budget.
    // Never search past a later clear or a different selection for a matching label.
    static func boundedWriteLog(_ events: [String], style: String?) -> [String] {
        let limit = 200
        guard events.count > limit else { return events }
        if let style, let index = events.lastIndex(where: {
            $0.split(separator: " ", maxSplits: 2).dropFirst().first == "pref_style"
        }), index < events.count - limit {
            let fields = events[index].split(separator: " ", maxSplits: 3)
            if fields.count == 4, fields[3] == style {
                return [events[index]] + events.suffix(limit - 1)
            }
        }
        return Array(events.suffix(limit))
    }

    /// The plan the home page is about: today in the morning, tomorrow after 20:00.
    var plan: DayPlan? { state.plans[displayKey] }

    /// Enough clothes to dress a whole day: at least one top and one bottom (or a one-piece).
    var canDress: Bool {
        let o = owned
        let hasTop = o.contains { $0.slot == .top && !$0.isOnePiece }
        let hasBottom = o.contains { $0.slot == .bottom }
        return (hasTop && hasBottom) || o.contains(where: \.isOnePiece)
    }

    func items(baseOnly: Bool = false) -> [Item] {
        guard let plan else { return [] }
        return items(plan, baseOnly: baseOnly)
    }

    func items(_ dayPlan: DayPlan, baseOnly: Bool = false) -> [Item] {
        let pieces = Self.resolvedItems(dayPlan, map: itemsById, baseOnly: baseOnly)
        guard !baseOnly, dayPlan.source == "inspiration" else { return pieces }
        // Keep required pieces visible to inspirationIssue. Optional accessories
        // follow availability until confirmation, then the actual wear record.
        let recorded = dayPlan.worn ? state.logs.first { $0.date == dayPlan.date } : nil
        return pieces.filter { item in
            guard item.slot == .bag || item.slot == .acc else { return true }
            if dayPlan.worn { return recorded?.itemIds.contains(item.id) ?? true }
            return item.inRecPool
        }
    }

    private static func resolvedItems(_ dayPlan: DayPlan, map: [String: Item], baseOnly: Bool = false) -> [Item] {
        var result = dayPlan.baseItemIds.compactMap { map[$0] }
        guard !baseOnly else { return result }
        for (slotRaw, id) in dayPlan.overrides {
            guard let slot = Slot(rawValue: slotRaw), let item = map[id] else { continue }
            let idx = result.indices.filter { result[$0].slot == slot }
            if idx.count > 1 {
                // Several layers in one slot: swap the one that plays the new piece's role
                // (same layer level for tops and outers; skirt for skirt, trousers for trousers).
                let match = idx.first { i in
                    slot == .bottom ? Stylist.isSkirt(result[i]) == Stylist.isSkirt(item)
                                    : Layering.level(result[i]) == Layering.level(item)
                } ?? idx[0]
                result[match] = item
            } else if let first = idx.first {
                result[first] = item
            } else {
                result.append(item)
            }
        }
        // Slot order for the cards; within one slot, outermost layer first.
        let order: [Slot] = [.outer, .top, .bottom, .shoes, .bag, .acc]
        return order.flatMap { slot in Layering.wearOrder(result.filter { $0.slot == slot }).reversed() }
    }

    /// Applies free-text occasion. Returns the line read back to the user.
    @discardableResult
    func applyOccasion(text: String) -> String {
        let rule = OccasionBook.recognise(text)
        let occasion = rule?.occasion ?? .commute
        let rec = stylist.recommend(occasion)
        state.plans[displayKey] = DayPlan(date: displayKey, occasion: occasion, occasionText: text,
                                          baseItemIds: rec.itemIds, makeupId: Copywriter.suggestedLook(for: occasion))
        if let rule { return OccasionBook.readback(rule) }
        return OccasionBook.fallbackLine
    }

    func swapCandidates(_ slot: Slot) -> [Item] {
        guard let plan else { return [] }
        return memo("swap|\(todayKey)|\(displayKey)|\(slot.rawValue)") {
            let rule = OccasionBook.rule(plan.occasion)
            let currentItems = items()
            let current = currentItems.first { $0.slot == slot }
            let ctx = sixContext(occasion: plan.occasion, intent: plan.effectiveIntent)
            let lockedId = plan.lockedItemId
            if let lockedId, let locked = currentItems.first(where: { $0.id == lockedId }), locked.slot == slot { return [] }
            return stylist.candidates(slot, rule: rule).filter { cand in
                guard cand.id != current?.id, cand.id != lockedId else { return false }
                if slot == .top, cand.isOnePiece != (current?.isOnePiece ?? false) { return false }
                // 10.0：换上会直接不及格的备选不入选
                var trial = currentItems.filter { $0.id != current?.id }
                trial.append(cand)
                // 11：只按剥掉决策配饰后的主件校验
                return SixScore.score(trial.filter { !Jewelry.isDecided($0) }, ctx).fail == nil
            }
        }
    }

    var hasAnySwap: Bool { Slot.swappable.contains { !swapCandidates($0).isEmpty } }

    func swap(_ slot: Slot, to id: String, expected: DayPlan? = nil) {
        // A retained Home button may still describe yesterday's display date.
        let key = displayKey
        guard var plan = state.plans[key], plan.date == key,
              expected == nil || expected == plan else { return }
        let baseId = items(plan, baseOnly: true).first { $0.slot == slot }?.id
        if baseId == id {
            plan.overrides[slot.rawValue] = nil
        } else {
            plan.overrides[slot.rawValue] = id
            if let item = itemsById[id] { learn([item], weight: TasteEngine.swapIn) }
            noteSwap(slot)
        }
        state.plans[key] = plan
    }

    func revertSwaps(expected: DayPlan) {
        let key = expected.date
        guard key == displayKey, state.plans[key] == expected else { return }
        state.plans[key]?.overrides = [:]
    }

    func setMakeup(_ id: String) {
        state.plans[displayKey]?.makeupId = id
    }

    /// Reuse the adoption boundary after wardrobe edits. A missing optional bag
    /// or accessory changes the explanation but does not invalidate the outfit.
    static func completeInspiration(_ pieces: [Item]) -> Bool {
        pieces.contains { $0.slot == .shoes } && hasClothingBase(pieces)
    }

    static func hasClothingBase(_ pieces: [Item]) -> Bool {
        pieces.contains { $0.slot == .top }
            && pieces.contains { $0.slot == .bottom || ($0.slot == .top && $0.isOnePiece) }
    }

    func inspirationIssue(_ plan: DayPlan, pieces: [Item]) -> String? {
        guard plan.source == "inspiration", !plan.worn else { return nil }
        // An outer layer is optional when building a look, but a selected one
        // stays in items(plan) and would be logged and learned as worn.
        let required: [Slot] = [.top, .bottom, .outer, .shoes]
        for slot in required {
            if let id = plan.overrides[slot.rawValue], itemsById[id]?.slot != slot {
                return "换过的单品已不在原位置，请重新选一套。"
            }
        }
        if !pieces.contains(where: { $0.slot == .shoes }) {
            return "这套搭配的鞋已不在衣橱，原计划已保留，请重新选一套。"
        }
        if let item = pieces.first(where: { required.contains($0.slot) && !$0.inRecPool }) {
            let name = item.name.isEmpty ? "必需单品" : item.name
            let reason = item.owned && item.status == .washing ? "正在洗护" : "暂不可用"
            return "「\(name)」\(reason)，原计划已保留，可等恢复或重新选择。"
        }
        return Self.completeInspiration(pieces) ? nil : "这套搭配缺少必要衣物，原计划已保留，请重新选一套。"
    }

    // Evening Home displays tomorrow. Only offer to undo a matching record for today.
    var eveningWearPlan: DayPlan? {
        let key = todayKey
        guard displayKey != key, let plan = state.plans[key], plan.date == key else { return nil }
        let records = state.logs.filter { $0.date == key }
        if !plan.worn { return records.isEmpty ? plan : nil }
        guard records.count == 1, let record = records.first, !record.itemIds.isEmpty else { return nil }
        let ids = record.itemIds.sorted()
        if ids == items(plan).map(\.id).sorted() { return plan }
        // Deleted pieces no longer resolve. Require the full original identity, never a subset.
        guard plan.overrides.isEmpty, ids == plan.baseItemIds.sorted() else { return nil }
        return plan
    }

    /// Legacy evening plans support advance marking. An adopted look is only
    /// a selection until its own local day.
    func toggleWear(_ key: String? = nil) {
        let key = key ?? displayKey
        guard var plan = state.plans[key] else { return }
        if plan.source == "inspiration" {
            guard plan.date == key, key == todayKey else { return }
            if !plan.worn {
                guard !state.logs.contains(where: { $0.date == key }),
                      inspirationIssue(plan, pieces: items(plan)) == nil else { return }
            }
        }
        if let undo = state.wearTasteUndo, undo.log.date == key {
            if plan.worn, state.personalization, state.logs.filter({ $0.date == key }) == [undo.log] {
                state.taste = undo.withoutWear
            }
            state.wearTasteUndo = nil
        }
        state.logs.removeAll { $0.date == key }
        if plan.worn {
            plan.worn = false
            settleDirt(key, plan: plan, worn: false)
        } else {
            // Resolve the same selection shown before dirt settlement changes availability.
            let confirmed = plan.source == "inspiration" ? items(plan) : nil
            settleDirt(key, plan: plan, worn: true)
            plan.worn = true
            if key == todayKey {
                let worn = confirmed ?? items(plan)
                let log = WearLog(date: key, itemIds: worn.map(\.id), unchanged: plan.overrides.isEmpty)
                state.logs.append(log)
                let prior = state.taste
                learn(worn, weight: TasteEngine.wore)
                if state.personalization, state.taste != prior {
                    state.wearTasteUndo = WearTasteUndo(log: log, withoutWear: prior)
                }
            }
        }
        state.plans[key] = plan
        checkMilestones()
    }

    /// Past midnight: a plan marked worn the evening before gets its wear log.
    private func syncWornPlans() {
        for (key, plan) in state.plans where plan.worn && key <= todayKey {
            guard !state.logs.contains(where: { $0.date == key }) else { continue }
            if let log = Self.backfilledWearLog(plan, on: key, map: itemsById) {
                state.logs.append(log)
            }
        }
    }

    static func backfilledWearLog(_ plan: DayPlan, on key: String, map: [String: Item]) -> WearLog? {
        // A missing swap must not silently turn into a wear event for the original item.
        guard plan.worn, plan.date == key, plan.overrides.allSatisfy({ slot, id in
            map[id]?.slot.rawValue == slot
        }) else { return nil }
        let ids = resolvedItems(plan, map: map).map(\.id)
        guard !ids.isEmpty, Set(plan.overrides.values).isSubset(of: Set(ids)) else { return nil }
        return WearLog(date: key, itemIds: ids, unchanged: plan.overrides.isEmpty)
    }

    /// One piece the user especially wants to wear: it replaces the same slot in the plan.
    func setFavoriteItem(_ id: String?) {
        guard var plan = state.plans[displayKey] else { return }
        let had = plan.favoriteItemId
        plan.favoriteItemId = id
        let key = curationKey(plan)
        if let id, let fav = itemsById[id] {
            plan.baseItemIds = withFavorite(plan.baseItemIds, fav: fav)
            plan.overrides = [:]
            // Both outfits on offer wear the piece too.
            if var sets = state.choiceSets[key] {
                for i in sets.indices {
                    let ids = withFavorite(sets[i].ids, fav: fav)
                    guard ids != sets[i].ids else { continue }
                    let outfit = ids.compactMap { itemsById[$0] }
                    sets[i] = Curation(ids: ids,
                                       reason: Copywriter.reason(outfit: outfit, occasion: plan.occasion, city: displayCity, lucky: lucky).why,
                                       finishing: FinishingAdvisor.rules(outfit: outfit, occasion: plan.occasion, profile: state.profile, look: look),
                                       byAI: false)
                }
                if sets.count == 2, Set(sets[0].ids) == Set(sets[1].ids) { sets = [sets[0]] }
                state.choiceSets[key] = sets
                if plan.picked != true { plan.baseItemIds = sets[0].ids }
                if sets.count == 1 {
                    plan.picked = true
                    state.curations[key] = sets[0]
                }
            }
        } else if id == nil, had != nil {
            plan.baseItemIds = outfits(for: plan.occasion, weather: displayCity, date: displayDate, count: 1).first
                ?? stylist.recommend(plan.occasion, excluding: plan.rejected ?? []).itemIds
            plan.overrides = [:]
            // Offer two fresh outfits without the piece.
            state.choiceSets[key] = nil
            state.curations[key] = nil
            curateFailed.remove(key)
            plan.picked = false
        }
        state.plans[displayKey] = plan
    }

    /// The outfit with the favourite piece in its slot (a one-piece also replaces the top).
    private func withFavorite(_ base: [String], fav: Item) -> [String] {
        var ids = base
        ids.removeAll { $0 != fav.id && itemsById[$0]?.slot == fav.slot }
        if fav.slot == .top, fav.isOnePiece, let idx = ids.firstIndex(where: { itemsById[$0]?.slot == .top }) {
            ids.remove(at: idx)
        }
        if fav.isOnePiece { ids.removeAll { itemsById[$0]?.slot == .bottom } }
        if !ids.contains(fav.id) { ids.append(fav.id) }
        return ids
    }

    // 同步后穿着日志可能先于计划标记到达。按钮和提交都以目标日核对。
    func rejectablePlan(on key: String) -> DayPlan? {
        guard let plan = state.plans[key], plan.date == key, !plan.worn,
              !state.logs.contains(where: { $0.date == key }) else { return nil }
        return plan
    }

    /// 重新推荐只排除当前日期的整套，不推断风格或单品偏好。
    func rejectToday() {
        let key = displayKey
        guard var plan = rejectablePlan(on: key) else { return }
        let current = items(plan)
        let sig = Stylist.signature(current.map(\.id), items: itemsById)
        plan.recordSkip(sig)
        let rejected = plan.rejected ?? []
        noteRedo(key)
        let rec = stylist.recommend(plan.occasion, excluding: rejected).itemIds
        let skip = Set(v11.skipped[key] ?? [])
        let (deco, pack) = decorated(rec.compactMap { itemsById[$0] }.filter { Self.usable($0, skip: skip) }, plan: plan)
        plan.baseItemIds = deco.map(\.id)
        plan.pack = pack
        plan.overrides = [:]
        plan.favoriteItemId = nil
        plan.picked = false
        state.plans[key] = plan
        state.curations[curationKey(plan)] = nil
        state.choiceSets[curationKey(plan)] = nil
        curateFailed.remove(curationKey(plan))
        logWrite("reject \(key)")
        #if DEBUG
        print("reject_today rejected=\(rejected.count) next=\(plan.baseItemIds.count)")
        #endif
    }

    // MARK: Final review (AI curator, rules as fallback)

    func curationKey(_ plan: DayPlan) -> String {
        Self.planCurationKey(plan)
    }

    static func planCurationKey(_ plan: DayPlan) -> String {
        let base = "\(plan.date)|\(plan.occasion.rawValue)|\(plan.effectiveIntent?.rawValue ?? "-")|\(plan.rejected?.count ?? 0)"
        // Keep the daily alternatives and their styling separate from an explicit adoption.
        return plan.source == "inspiration" && plan.picked == true ? base + "|inspiration" : base
    }

    private var look: MakeupLook? {
        Seed.looks.first { $0.id == plan?.makeupId } ?? Seed.looks.first
    }

    // Only the dated dropdown event proves which plan the persisted selection was for.
    func inspirationFormStyle(on date: String, occasion: Occasion) -> String? {
        guard chainOccasion.map({ $0 == occasion }) ?? true, let style = state.tomorrowStyle else { return nil }
        for entry in state.writeLog.reversed() {
            let fields = entry.split(separator: " ", maxSplits: 3)
            guard fields.count >= 2, fields[1] == "pref_style" else { continue }
            return fields.count == 4 && fields[2] == date && fields[3] == style ? style : nil
        }
        return nil
    }

    // Same evidence as the planner, independent of card order, photos and wear logs.
    // Reuse the planner's effective tags and measured cue, never the photos,
    // measurements or logs. Store mutations already clear memoized values.
    func inspirationContext(date: String, occasion: Occasion) -> String? {
        let digest = inspirationEvidence(date: date, occasion: occasion).digest
        return digest.isEmpty ? nil : digest
    }

    private func inspirationEvidence(date: String, occasion: Occasion) -> (digest: String, checksHeels: Bool) {
        memo("inspirationContext|\(todayKey)|\(date)|\(occasion.rawValue)") {
            let track = makeStyleTracks(recordedMaterialsOnly: true)?.track(for: date)
            let preferences = LegacyStylingInputAdapter.preferences(
                profile: state.profile, track: track, personalizationEnabled: state.personalization)
            let measured = ProportionCalculator.from(state.profile)
            let highWaist = measured.legMeasured && measured.legStatus == "short"
            let city = shifted(weather(on: date) ?? .unknown, v11.todayInput[date]?.tempShift ?? 0)
            let humidity = city.humidity.flatMap { (0...100).contains($0) ? $0 : nil }
            let mode = state.commuteMode.flatMap { TravelAdvisor.modes.contains($0) ? $0 : nil }
            let length = state.commuteLength.flatMap { occasion == .commute && TravelAdvisor.lengths.contains($0) ? $0 : nil }
            let outdoor = state.outdoorTime.flatMap { occasion == .commute && TravelAdvisor.outdoors.contains($0) ? $0 : nil }
            var context: [String?] = [
                date, occasion.rawValue, String(state.personalization), String(state.noGuidance),
                String(highWaist), mode, length, outdoor,
                city.isUnknown ? nil : city.sky, city.isUnknown ? nil : String(city.feelsLike),
                city.isUnknown ? nil : String(city.warmest), city.isUnknown ? nil : humidity.map { String($0) }
            ]
            // The active form is explicit input even when learning is off.
            // Keep the original digest for plans without a form selection.
            if let style = inspirationFormStyle(on: date, occasion: occasion) { context.append(style) }
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.sortedKeys]
            guard let facts = try? encoder.encode(context),
                  let tags = try? encoder.encode(preferences) else { return ("", false) }
            let trip = TravelAdvisor.Context(mode: mode, length: length, outdoor: outdoor,
                                             humidity: humidity, sky: city.sky, warmest: city.warmest)
            return (Self.stableHash(String(decoding: facts + tags, as: UTF8.self)), trip.bike || trip.muchWalking)
        }
    }

    private func inspirationStamp(_ pieces: [Item], plan: DayPlan) -> String? {
        let evidence = inspirationEvidence(date: plan.date, occasion: plan.occasion)
        guard !evidence.digest.isEmpty else { return nil }
        // Material is already projected. Heel evidence also uses legacy tags
        // and construction text. Stamp only the resolved signal for relevant
        // trips, including false so pre-check stamps cannot revive old advice.
        var context = evidence.digest
        // The rounded daily temperature can stay unchanged while the coldest hour changes.
        if pieces.filter({ $0.slot == .top }).count == 2, pieces.contains(where: \.confirmedMiddleLayer) {
            let city = shifted(weather(on: plan.date) ?? .unknown, v11.todayInput[plan.date]?.tempShift ?? 0)
            let rated = pieces.filter { $0.slot != .bag && $0.slot != .acc }.allSatisfy(\.hasLayerWarmthEvidence)
            context += "|layers:\(city.coldest):\(rated)"
        }
        if evidence.checksHeels {
            context += pieces.contains(where: { TravelAdvisor.isHeel($0) }) ? "|heel:1" : "|heel:0"
        }
        let garments = LegacyItemAdapter.project(pieces).sorted { $0.id < $1.id }
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        // The selected accessory finish can change without changing its ID or swatch.
        let finishes = pieces.filter { $0.slot == .acc && $0.metal != nil }
            .sorted { $0.id < $1.id }.map { [$0.id, $0.metal] }
        if !finishes.isEmpty {
            guard let encoded = try? encoder.encode(finishes) else { return nil }
            context += "|finishes:" + String(decoding: encoded, as: UTF8.self)
        }
        guard let data = try? encoder.encode(garments) else { return nil }
        return "v2-" + Self.stableHash(context + String(decoding: data, as: UTF8.self))
    }

    /// The reason and finishing touches shown under tomorrow's outfit.
    var curation: Curation? {
        guard let plan, !plan.baseItemIds.isEmpty else { return nil }
        let outfit = items()
        if inspirationIssue(plan, pieces: outfit) != nil { return nil }
        if let saved = state.curations[curationKey(plan)], saved.ids == plan.baseItemIds, plan.overrides.isEmpty,
           plan.source != "inspiration" || outfit.count == saved.ids.count {
            if plan.source == "inspiration" {
                let matches = memo("inspirationReason|\(todayKey)|\(curationKey(plan))") {
                    guard let stamp = saved.inspirationStamp else { return false }
                    // Old stamps omitted the selection. After clearing the form,
                    // never revive a saved claim about its previously selected style.
                    if inspirationFormStyle(on: plan.date, occasion: plan.occasion) == nil && saved.reason.contains("这套参考的风格包含当前表单里的「") { return false }
                    return stamp == inspirationStamp(outfit, plan: plan)
                }
                if !matches {
                    // Do not reuse any part of an expired explanation. The current
                    // shoe and dated forecast can still establish independent risks.
                    var reason = "已保留这套计划。原搭配理由无法核实，可在搭配灵感中重新选择。"
                    if rejectablePlan(on: plan.date) != nil, let shoe = outfit.first(where: { $0.slot == .shoes }) {
                        if state.commuteMode == "骑行", TravelAdvisor.cyclingHeelPenalty(shoe) != nil {
                            reason += " 骑行时细跟或高跟鞋踩踏可能不便。"
                        }
                        if TravelAdvisor.recordedWetShoePenalty(shoe) != nil,
                           let city = weather(on: plan.date), LegacyStylingInputAdapter.dailyRain(city) == true {
                            reason += " 雨天请留意鞋面沾水。"
                        }
                    }
                    return Curation(ids: saved.ids, reason: reason, finishing: [], byAI: false)
                }
            }
            return saved
        }
        let why = Copywriter.reason(outfit: outfit, occasion: plan.occasion, city: displayCity, lucky: lucky).why
        let tips = FinishingAdvisor.rules(outfit: outfit, occasion: plan.occasion, profile: state.profile, look: look)
        return Curation(ids: plan.baseItemIds, reason: why, finishing: tips, byAI: false)
    }

    var isCurating: Bool { plan.map { curatingKey == curationKey($0) } ?? false }

    // MARK: Two outfits a day, the user picks one (7.6)

    /// The day's two outfits on offer.
    var choices: [Curation] {
        guard let plan else { return [] }
        return state.choiceSets[curationKey(plan)] ?? []
    }

    /// The day's outfit is settled: picked from the two, or an older plan that never had a choice.
    func isPicked(_ plan: DayPlan) -> Bool {
        if plan.picked == true { return true }
        let key = curationKey(plan)
        if state.choiceSets[key] == nil, state.curations[key] != nil { return true }
        if state.choiceSets[key] == nil {
            if state.tryOns[tryOnKey(plan.baseItemIds, date: plan.date)] != nil { return true }
            // Preserve legacy choice evidence across visual edits, without
            // allowing an older image to stand in for the current outfit.
            if plan.source != "inspiration", !plan.baseItemIds.isEmpty {
                let legacy = tryOnKey(plan.baseItemIds, date: plan.date, legacySelection: true)
                if state.tryOns[legacy] != nil { return true }
                let suffix = "|" + plan.baseItemIds.sorted().joined(separator: ",")
                let prefix = legacy.dropLast(suffix.count) + "|daily:"
                return memo("picked|" + legacy) {
                    state.tryOns.keys.contains { $0.hasPrefix(prefix) && $0.hasSuffix(suffix) }
                }
            }
        }
        return false
    }

    /// The home page shows the two outfits instead of the day's look.
    var needsPick: Bool {
        guard let plan, !plan.worn, !isPicked(plan) else { return false }
        return choices.count >= 2
    }

    // The card and the final commit must agree even after a calendar sync.
    func inspirationAdoptionIssue(on date: String) -> String? {
        if state.plans[date]?.worn == true || state.logs.contains(where: { $0.date == date }) {
            return "这天已记录穿着，可继续试搭。"
        }
        if futurePlan(on: date) != nil {
            return "这天已有安排，请在日历中查看。"
        }
        return nil
    }

    func unavailablePins(_ plan: DayPlan?, excluding selected: Set<String>) -> Set<String> {
        guard let plan, plan.source == "inspiration", plan.picked == true, !plan.worn else { return [] }
        return Set([plan.lockedItemId, plan.favoriteItemId].compactMap { $0 }.filter {
            !selected.contains($0) && itemsById[$0]?.inRecPool != true
        })
    }

    /// Commit only the confirmed selection. pickChoice also learns from the
    /// user's choice, and toggleWear separately records actual wear.
    func adoptInspiration(date: String, expected: DayPlan?, occasion: Occasion, intent: DayIntent?,
                          lock: String?, pieces: [Item], reasons: [String], releasing: Set<String> = [],
                          updateLock: Bool = false) -> String? {
        guard date == displayKey, expected == nil || expected?.date == date else {
            return "首页日期已变化，请重新计算搭配。"
        }
        let saved = state.plans[date]
        if let issue = inspirationAdoptionIssue(on: date) { return issue }
        let ids = pieces.map(\.id)
        let selected = Set(ids)
        let available = state.items.filter { selected.contains($0.id) }
        let skip = Set(v11.skipped[date] ?? [])
        guard ids.count == selected.count, available.count == ids.count,
              Set(available) == Set(pieces), pieces.allSatisfy({
                  $0.inRecPool && ($0.id == lock || Self.usable($0, skip: skip))
              }), Self.completeInspiration(pieces),
              lock.map({ selected.contains($0) }) ?? true,
              saved?.rejected?.contains(where: { $0.sorted() == ids.sorted() }) != true else {
            return "单品或可用状态已变化，请重新计算搭配。"
        }
        var next = expected ?? DayPlan(date: date, occasion: occasion, baseItemIds: [])
        // Release only the unavailable pins covered by this confirmation.
        guard releasing == unavailablePins(saved, excluding: selected) else {
            return "锁定单品状态已变化，请重新确认。"
        }
        if updateLock, next.lockedItemId != lock {
            // Daily generation mirrors its lock into favoriteItemId. Only retire that mirror.
            if next.favoriteItemId == next.lockedItemId { next.favoriteItemId = nil }
            next.lockedItemId = lock
        }
        if let id = next.lockedItemId, releasing.contains(id) { next.lockedItemId = nil }
        if let id = next.favoriteItemId, releasing.contains(id) { next.favoriteItemId = nil }
        if next.occasion != occasion { next.occasionText = nil }
        next.occasion = occasion
        next.intent = intent
        next.baseItemIds = ids
        next.overrides = [:]
        next.pack = nil
        next.gapAdvice = nil
        next.styleRelaxed = nil
        next.solid = true
        next.picked = true
        next.source = "inspiration"
        let stamp = inspirationStamp(pieces, plan: next)
        if saved == next {
            guard saved == expected, let stamp,
                  state.curations[curationKey(next)]?.inspirationStamp != stamp else { return nil }
        }
        guard saved == expected, next.lockedItemId.map({ selected.contains($0) }) ?? true,
              next.favoriteItemId.map({ selected.contains($0) }) ?? true else {
            return "首页方案已变化或有其他锁定单品，请核对后重新计算。"
        }
        let choice = Curation(ids: ids, reason: reasons.joined(separator: " "), finishing: [], byAI: false, inspirationStamp: stamp)
        state.curations[curationKey(next)] = choice
        state.plans[date] = next
        logWrite("adopt \(date)")
        return nil
    }

    // Compare only the reviewed garments, not thumbnails or unrelated wear events.
    static func matchesDisplayedPieces(_ current: [Item], _ displayed: [Item]) -> Bool {
        current.count == displayed.count && zip(current, displayed).allSatisfy { live, shown in
            live.kind == shown.kind && live.metal == shown.metal
                && LegacyItemAdapter.project(live) == LegacyItemAdapter.project(shown)
        }
    }

    // A card index is only meaningful within the plan and options shown at tap time.
    func pickChoice(_ index: Int, expected: DayPlan?, choice: Curation, displayed: [Item]) -> Bool {
        let date = displayKey
        guard var plan = state.plans[date], plan == expected, plan.date == date, !plan.worn,
              !state.logs.contains(where: { $0.date == date }) else { return false }
        let key = curationKey(plan)
        guard let sets = state.choiceSets[key], sets.indices.contains(index), sets[index] == choice,
              choice.ids.allSatisfy({ itemsById[$0]?.inRecPool == true }),
              Self.matchesDisplayedPieces(choice.ids.compactMap { itemsById[$0] }, displayed) else { return false }
        let chosen = sets[index]
        plan.baseItemIds = chosen.ids
        plan.pack = chosen.pack
        plan.overrides = [:]
        plan.picked = true
        state.plans[date] = plan
        state.curations[key] = chosen
        logWrite("pick \(plan.date)")
        learn(chosen.ids.compactMap { itemsById[$0] }, weight: TasteEngine.swapIn)
        notePick(chosen, among: sets)
        // 7.9: how far the small step may go follows what the user actually picks.
        if state.personalization, sets.contains(where: { $0.isStep == true }) {
            let now = state.stretch ?? StyleDNAReader.defaultStretch
            state.stretch = min(1, max(0, now + (chosen.isStep == true ? 0.08 : -0.04)))
        }
        #if DEBUG
        print("choice_picked index=\(index) items=\(chosen.ids.count)")
        #endif
        return true
    }

    /// "换另一套": back to the two outfits.
    func reopenChoices() {
        guard var plan = state.plans[displayKey], !plan.worn, choices.count >= 2 else { return }
        plan.picked = false
        plan.overrides = [:]
        state.plans[displayKey] = plan
    }

    private func topAndBottom(_ ids: [String]) -> [String] {
        ids.filter { id in
            guard let item = itemsById[id] else { return false }
            return item.slot == .bottom || (item.slot == .top)
        }.sorted()
    }

    /// Two outfits count as different when the top or the bottom differs.
    private func distinct(_ a: [String], _ b: [String]) -> Bool { topAndBottom(a) != topAndBottom(b) }
    private func distinct(first: Curation?, _ b: Curation) -> Bool { first.map { distinct($0.ids, b.ids) } ?? true }

    /// 8.2: how different two outfits look in colour. For each garment (top, bottom, outer) the
    /// closest ΔE00 to the other outfit's garments, averaged both ways. 20+ reads as clearly different.
    func colorGap(_ a: [String], _ b: [String]) -> Double {
        func labs(_ ids: [String]) -> [LabColor] {
            ids.compactMap { itemsById[$0] }.filter { [.top, .bottom, .outer].contains($0.slot) }
                .map { ColorScience.lab(hex: $0.color) }
        }
        let la = labs(a), lb = labs(b)
        guard !la.isEmpty, !lb.isEmpty else { return 0 }
        func oneWay(_ x: [LabColor], _ y: [LabColor]) -> Double {
            x.map { p in y.map { ColorScience.ciede2000(p, $0).e00 }.min() ?? 0 }.reduce(0, +) / Double(x.count)
        }
        return (oneWay(la, lb) + oneWay(lb, la)) / 2
    }

    /// Rule-ranked outfits not like any already on offer.
    private func ruleLooks(_ plan: DayPlan, after taken: [Curation], count: Int) -> [Curation] {
        let ranked = stylist.rank(plan.occasion, limit: 20, excluding: plan.rejected ?? [])
        // 8.3: the same knowledge as the AI path: the rules' candidates are re-ranked by how close they
        // land to a real outfit from the reference library, and a close one is credited on the card.
        let refs = todaysReferences(plan).map(\.look)
        let map = itemsById
        let reordered: [(ids: [String], ref: (look: RefLook, fit: Double)?)] = ranked.map { r in
            let outfit = r.itemIds.compactMap { map[$0] }
            return (r.itemIds, refs.isEmpty ? nil : RefMatch.closest(outfit, among: refs))
        }
        .enumerated()
        .sorted { a, b in
            let sa = ranked[a.offset].score + 40 * (a.element.ref?.fit ?? 0)
            let sb = ranked[b.offset].score + 40 * (b.element.ref?.fit ?? 0)
            return sa > sb
        }
        .map(\.element)
        var out: [Curation] = []
        for r in reordered where out.count < count {
            var ids = r.ids
            if let favId = plan.favoriteItemId, let fav = map[favId] { ids = withFavorite(ids, fav: fav) }
            guard (taken + out).allSatisfy({ distinct($0.ids, ids) }) else { continue }
            let outfit = ids.compactMap { map[$0] }
            var curation = Curation(ids: ids,
                                    reason: Copywriter.reason(outfit: outfit, occasion: plan.occasion, city: displayCity, lucky: lucky).why,
                                    finishing: FinishingAdvisor.rules(outfit: outfit, occasion: plan.occasion, profile: state.profile, look: look),
                                    byAI: false)
            if let ref = r.ref, ref.fit >= 0.5 { curation.reference = "\(ref.look.label)｜\(ref.look.technique)" }
            out.append(curation)
        }
        return out
    }

    /// Puts the outfits on offer (up to 3, already distinct); a single one is simply the day's outfit.
    private func offerChoices(_ looks: [Curation], key: String) {
        guard var plan = state.plans[displayKey], curationKey(plan) == key, plan.overrides.isEmpty, !looks.isEmpty else { return }
        let sets = Array(looks.prefix(3))
        state.choiceSets[key] = sets
        plan.baseItemIds = sets[0].ids
        plan.pack = sets[0].pack
        if sets.count == 1 {
            plan.picked = true
            state.curations[key] = sets[0]
        } else {
            plan.picked = false
        }
        plan.solid = true
        if plan.source == nil { plan.source = "routine" }
        state.plans[displayKey] = plan
        let cutoff = DateKey.string(Date.now.addingTimeInterval(-7 * 86_400))
        state.choiceSets = state.choiceSets.filter { ($0.key.split(separator: "|").first.map(String.init) ?? "") >= cutoff }
        #if DEBUG
        print("choices_offered count=\(sets.count) anchors=\(sets.map { $0.anchorStyle ?? "-" })")
        #endif
    }

    // Share the dated projection between the preview task identity and its snapshot.
    // Store mutations clear memo; unrelated log edits leave the signature set equal.
    func plannerWearInputs(on date: String) -> (Set<[String]>, [String: Double]) {
        memo("plannerWear|\(date)") { wearInputs(key: date) }
    }

    /// 9.0 五步流程的输入：衣橱快照、场景、意图、天气、身形、锚点。
    func fiveInput(_ plan: DayPlan, recordedMaterialsOnly: Bool = false) -> FiveInput {
        let intent = plan.effectiveIntent
        var input = FiveInput(items: state.items, occasion: plan.occasion, intent: intent, city: weather(on: plan.date) ?? .unknown,
                         ctx: sixContext(occasion: plan.occasion, intent: intent), anchors: AnchorLibrary.current(),
                         dateKey: plan.date, excluding: Set((plan.rejected ?? []).map { $0.sorted() }),
                         isMale: state.profile.gender == "male", styleGroup: plan.date == displayKey && eveningMode ? state.tomorrowStyle : nil,
                         lockedItemId: plan.date == displayKey && eveningMode ? nil : nil)
        applyV11(&input, plan: plan, recordedMaterialsOnly: recordedMaterialsOnly)
        let (recent, pen) = plannerWearInputs(on: plan.date)
        input.recentOutfits = recent
        input.wornPenalty = pen
        return input
    }

    /// 11：清掉某个 key 的两套方案和定稿，让 curateIfNeeded 重新生成。
    func resetCuration(_ key: String) {
        state.choiceSets[key] = nil
        state.curations[key] = nil
        curateFailed.remove(key)
    }

    /// Last run's step log (DEBUG and tests).
    var lastFiveLog: [String] = []

    /// 9.0 每日推荐：五步流程在后台跑，最多 3 套来自不同锚点；推荐语由 AI 按规则引擎的结论写（需同意），失败用规则兜底。
    func curateIfNeeded() async {
        guard let plan, !plan.worn, plan.overrides.isEmpty, !plan.baseItemIds.isEmpty else { return }
        let key = curationKey(plan)
        guard state.choiceSets[key] == nil, !isPicked(plan), curatingKey == nil else { return }
        curatingKey = key
        defer { curatingKey = nil }
        await AnchorLibrary.refreshIfNeeded()
        let input = fiveInput(plan)
        var run = await Task.detached(priority: .userInitiated) { FivePipeline.run(input) }.value
        if run.looks.isEmpty {
            // 没有一个锚点映射得上：旧排序器出候选，仍按新六维挑。
            let map = itemsById
            let outfits = stylist.rank(plan.occasion, limit: 20, excluding: plan.rejected ?? []).map { $0.itemIds.compactMap { map[$0] } }
            let ctx = input.ctx
            let fallback = await Task.detached(priority: .userInitiated) { FivePipeline.scoreFallback(outfits, ctx: ctx, input: input) }.value
            run.looks = fallback.looks
            run.belowBar = fallback.belowBar
            run.log += fallback.log
        }
        lastFiveLog = run.log
        #if DEBUG
        for line in run.log { print("five_step \(line)") }
        #endif
        guard !run.looks.isEmpty else { return }
        var looks = run.looks
        if let favId = plan.favoriteItemId, let fav = itemsById[favId] {
            looks = looks.map { l in
                let ids = withFavorite(l.items.map(\.id), fav: fav)
                let items = ids.compactMap { itemsById[$0] }
                var copy = l
                copy.items = items
                copy.result = SixScore.score(items, input.ctx)
                return copy
            }
        }
        var reasons = looks.map { FivePipeline.ruleReason($0, belowBar: run.belowBar) }
        var byAI = false
        if state.curatorConsent == true, !curateFailed.contains(key) {
            do {
                let ai = try await AnchorReasoner.write(looks, intent: input.intent,
                                                        occasion: plan.occasionText ?? plan.occasion.rawValue,
                                                        actionId: UUID().uuidString)
                reasons = zip(ai, zip(reasons, looks)).map { a, rl in
                    a.isEmpty ? rl.0 : AccessoryMount.sanitize(a, wardrobe: rl.1.items, anchorItems: rl.1.anchor?.items, fallback: rl.0)
                }
                if run.belowBar, let first = reasons.first {
                    reasons[0] = "今天衣橱里没有超过 75 分的组合，这是最高的一套（\(looks[0].result.points) 分）。" + first
                }
                byAI = true
            } catch {
                curateFailed.insert(key)
                #if DEBUG
                print("anchor_reason_failed \(error.localizedDescription)")
                #endif
            }
        }
        guard let current = state.plans[displayKey], curationKey(current) == key, current.overrides.isEmpty else { return }
        let curations = looks.enumerated().map { i, l in
            let outfit = l.items
            var reason = reasons[i]
            if let note = l.pack?.relaxNote, !reason.contains(note) { reason = note + reason }
            if let note = l.pack?.degradeNote, !reason.contains(note) { reason = note + reason }
            if let subs = l.pack?.subs { for s in subs where !reason.contains(s) { reason = s + reason } }
            var c = Curation(ids: outfit.map(\.id), reason: reason,
                             finishing: FinishingAdvisor.rules(outfit: outfit, occasion: current.occasion, profile: state.profile, look: look),
                             byAI: byAI)
            c.pack = l.pack
            c.anchorId = l.anchor?.id
            c.anchorStyle = l.anchor?.style
            c.sixTotal = l.result.total
            c.gapAdvice = nil
            c.styleRelaxed = l.styleRelaxed
            return c
        }
        offerChoices(curations, key: key)
    }

    /// When no AI-built look passes, the AI picks among the rules' top 5.
    private func curatePick(_ plan: DayPlan, key: String) async -> Curation? {
        let ranked = stylist.rank(plan.occasion, limit: 5, excluding: plan.rejected ?? [])
        guard !ranked.isEmpty else { return nil }
        let map = itemsById
        let outfits = ranked.map { $0.itemIds.compactMap { map[$0] } }
        let rule = OccasionBook.rule(plan.occasion)
        let taste = effectiveTaste ?? TasteEngine.effective(TasteProfile(), items: state.items)
        let p = state.profile
        let input = StyleCurator.Input(
            outfits: outfits.map { o in
                let s = stylist.breakdown(o, occasion: plan.occasion)
                let why = ([s.scheme].compactMap { $0 } + s.reasons + (s.tip.map { ["可改：" + $0] } ?? [])).joined(separator: "；")
                return o.map(StyleCurator.describe) + ["（\(Warmth.describe(o, city: city))）", "（规则评分 \(s.points)：\(why)）"]
            },
            occasion: plan.occasionText ?? plan.occasion.rawValue,
            formality: rule.formality,
            taboos: rule.tabooLabels,
            weather: displayCity.weatherLine + "，体感 \(displayCity.coldest)–\(displayCity.warmest)℃",
            taste: TasteEngine.promptSummary(taste),
            tasteLines: TasteEngine.describe(taste),
            finishing: Array(p.finishing).sorted(),
            hair: [p.hairLength.map { ["short": "短发", "medium": "中长发", "long": "长发"][$0] ?? $0 },
                   p.hairTexture.map { ["straight": "直发", "wavy": "自然卷", "curly": "卷发"][$0] ?? $0 }]
                .compactMap { $0 }.joined(separator: "、").ifEmpty("未填"),
            skinTone: ["warm": "偏暖", "cool": "偏冷"][p.skinTone ?? ""] ?? "不确定",
            glasses: p.glasses == true,
            dna: personalDNA.map(StyleDNAReader.block)
        )
        do {
            let result = try await StyleCurator.curate(input, actionId: UUID().uuidString)
            guard ranked.indices.contains(result.pick) else { return nil }
            var ids = ranked[result.pick].itemIds
            if let favId = plan.favoriteItemId, let fav = map[favId] { ids = withFavorite(ids, fav: fav) }
            var finishing = result.finishing
            if finishing.isEmpty {
                finishing = FinishingAdvisor.rules(outfit: ids.compactMap { map[$0] }, occasion: plan.occasion,
                                                   profile: p, look: look)
            }
            return Curation(ids: ids, reason: result.reason, finishing: finishing, byAI: true)
        } catch {
            #if DEBUG
            print("curation_failed \(error.localizedDescription)")
            #endif
            return nil
        }
    }

    /// The AI-built looks that passed the checks, best first.
    private func composeLooks(_ plan: DayPlan, key: String) async -> [Curation] {
        let st = stylist
        let rule = OccasionBook.rule(plan.occasion)
        let counts = Stylist.wearCounts(logs: state.logs, until: displayDate)
        // 8.0: who this person is and what they have not worn; 8.3/9.0: today's references (magazines and
        // bloggers/street style in equal measure).
        refreshReading()
        let refs = todaysReferences(plan)
        // 9.0: a big wardrobe (up to 980 pieces) is shortlisted per slot before the stylist sees it: neglected,
        // the favourite, pieces like today's references and pieces in the best rule outfits go first.
        var prefer = Set(v8.reading?.neglected ?? [])
        if let fav = plan.favoriteItemId { prefer.insert(fav) }
        for r in st.rank(plan.occasion, limit: 6, excluding: plan.rejected ?? []) { prefer.formUnion(r.itemIds) }
        let refGarments = refs.reduce(into: Set<String>()) { acc, r in
            for w in r.look.wearables { acc.formUnion(RefMatch.refTokens(w.name)) }
        }
        let caps: [Slot: Int] = [.top: 45, .bottom: 30, .outer: 20, .shoes: 15, .bag: 8, .acc: 20]
        var codes: [String: Item] = [:]
        var wardrobe: [(code: String, line: String)] = []
        for slot in [Slot.top, .bottom, .outer, .shoes, .bag, .acc] {
            let all = st.candidates(slot, rule: rule)
            var slotPrefer = prefer
            if all.count > (caps[slot] ?? 30) {
                for item in all where !RefMatch.tokens(of: item).isDisjoint(with: refGarments) { slotPrefer.insert(item.id) }
            }
            let list = st.shortlist(slot, rule: rule, counts: counts, keep: caps[slot] ?? 30, prefer: slotPrefer)
            for (n, item) in list.enumerated() {
                let code = "\(StyleComposer.codePrefix[slot] ?? "X")\(n + 1)"
                codes[code] = item
                wardrobe.append((code: code, line: StyleComposer.line(item, worn: counts[item.id] ?? 0)))
            }
        }
        guard codes.values.contains(where: { $0.slot == .top }) else { return [] }
        let codeOf = Dictionary(codes.map { ($0.value.id, $0.key) }, uniquingKeysWith: { a, _ in a })
        let cal = Calendar.current
        let recentIds = (1...2).flatMap { back -> [String] in
            let d = cal.date(byAdding: .day, value: -back, to: displayDate) ?? displayDate
            let k = DateKey.string(d)
            return state.logs.filter { $0.date == k }.flatMap(\.itemIds)
        }
        let recent = Array(Set(recentIds.compactMap { id -> String? in
            guard let item = itemsById[id], item.slot == .top || item.slot == .bottom else { return nil }
            return codeOf[id]
        })).sorted()
        let avoid = (plan.rejected ?? []).prefix(6).map { sig in sig.compactMap { codeOf[$0] }.joined(separator: "+") }.filter { !$0.isEmpty }
        let c = displayCity
        let taste = effectiveTaste ?? TasteEngine.effective(TasteProfile(), items: state.items)
        let p = state.profile
        // 7.9: the first two weeks only follow the user; after that one of the looks may take a small step.
        let direction = v8.direction
        let allowStep = state.personalization && (stage == .technique || stage == .gap || direction != nil)
        var input = StyleComposer.Input(
            wardrobe: wardrobe,
            occasion: plan.occasionText ?? plan.occasion.rawValue,
            formality: rule.formality,
            taboos: rule.tabooLabels,
            weather: c.isUnknown ? "未知" : c.weatherLine + "，体感 \(c.coldest)–\(c.warmest)℃",
            warmthNeeded: c.isUnknown ? 1.0 : Warmth.needed(c.coldest),
            needsOuter: st.needsOuter,
            formulas: OutfitFormulas.promptLines(st.activeFormulas(rule)),
            trends: state.trends,
            inspirations: state.inspirations,
            recent: recent,
            avoid: avoid,
            taste: TasteEngine.promptSummary(taste),
            tasteLines: TasteEngine.describe(taste),
            finishing: Array(p.finishing).sorted(),
            hair: [p.hairLength.map { ["short": "短发", "medium": "中长发", "long": "长发"][$0] ?? $0 },
                   p.hairTexture.map { ["straight": "直发", "wavy": "自然卷", "curly": "卷发"][$0] ?? $0 }]
                .compactMap { $0 }.joined(separator: "、").ifEmpty("未填"),
            skinTone: ["warm": "偏暖", "cool": "偏冷"][p.skinTone ?? ""] ?? "不确定",
            glasses: p.glasses == true,
            dna: personalDNA.map(StyleDNAReader.block),
            families: StyleFamilies.promptLines(StyleFamilies.closest(personalDNA), allowStep: allowStep),
            allowStep: allowStep,
            stepSize: StyleDNAReader.stepSize(state.stretch ?? StyleDNAReader.defaultStretch)
        )
        // 8.0: what was already said, what they have not worn, what they wore lately.
        input.personaGuide = UserReader.guide(v8.reading)
        input.praisesUsed = recentPraises
        input.neglected = (v8.reading?.neglected ?? []).compactMap { codeOf[$0] }
        input.repeats = recentOutfitSignatures.map { sig in sig.compactMap { codeOf[$0] }.joined(separator: "+") }.filter { !$0.isEmpty }
        if let d = direction { input.direction = directionPrompt(d) }
        input.design = designPromptLine
        input.trendGuide = TrendFeed.shared.report?.promptBlock ?? ""
        input.valueHint = OccasionBook.valueLine(plan.occasion)
        // 8.3: real outfits from the growing reference library, picked for this person and wardrobe.
        var tagged: [(tag: String, look: RefLook)] = []
        var mN = 0, wN = 0
        for r in refs {
            if r.look.isMagazine { mN += 1; tagged.append(("M\(mN)", r.look)) } else { wN += 1; tagged.append(("W\(wN)", r.look)) }
        }
        input.references = tagged.map { $0.look.promptLine($0.tag) }.joined(separator: "\n")
        input.referenceLabels = Dictionary(uniqueKeysWithValues: tagged.map { ($0.tag, $0.look.label) })
        #if DEBUG
        print("references_picked magazines=\(mN) street=\(wN) library=\(ReferenceLibrary.shared.looks.count) wardrobe_lines=\(wardrobe.count)")
        #endif

        guard let first = await composeRound(input, plan: plan, codes: codes, allowStep: allowStep) else { return [] }
        var candidates = first
        var verdicts = await critique(candidates, plan: plan)
        if let v = verdicts, !v.contains(where: \.pass) {
            // Nothing passed: one more round with the critic's reasons.
            input.critique = v.map(\.note).filter { !$0.isEmpty }.prefix(5).joined(separator: "；")
            if let second = await composeRound(input, plan: plan, codes: codes, allowStep: allowStep), !second.isEmpty {
                let v2 = await critique(second, plan: plan)
                if let v2, v2.contains(where: \.pass) {
                    candidates = second
                    verdicts = v2
                } else {
                    // Still nothing: only the safest single look, never an ugly one.
                    let pool = v2 == nil ? first : second
                    let ranks = v2 ?? v
                    let best = ranks.min { $0.rank < $1.rank }.map(\.index) ?? 0
                    return pool.indices.contains(best) ? [pool[best]] : Array(pool.prefix(1))
                }
            } else {
                let best = v.min { $0.rank < $1.rank }.map(\.index) ?? 0
                return candidates.indices.contains(best) ? [candidates[best]] : Array(candidates.prefix(1))
            }
        }
        var passed: [Curation]
        if let verdicts {
            let ok = verdicts.filter { $0.pass && candidates.indices.contains($0.index) }.sorted { $0.rank < $1.rank }
            passed = ok.map { candidates[$0.index] }
        } else {
            passed = candidates
        }
        // The two on offer: the best look in the user's own style, then the step when there is one.
        if let own = passed.firstIndex(where: { $0.isStep != true }), let step = passed.firstIndex(where: { $0.isStep == true }) {
            let a = passed[own], b = passed[step]
            passed = [a, b] + passed.enumerated().filter { $0.offset != own && $0.offset != step }.map(\.element)
        }
        return passed
    }

    /// 9.0: art movements the stylist may borrow from (DesignLanguage plus colour theory).
    static let artMovements = ["极简", "浪漫", "哥特", "巴洛克", "波普", "欧普", "洛可可", "超现实", "色彩理论", "包豪斯", "立体", "野兽", "装饰艺术", "新艺术", "解构", "日本", "侘寂", "印象", "蒙德里安", "孟菲斯"]

    /// 8.3: the real outfits from the reference library this person can wear today; 9.0: half magazines, half bloggers/street.
    private func todaysReferences(_ plan: DayPlan) -> [(look: RefLook, fit: Double)] {
        let c = displayCity
        return RefMatch.pick(ReferenceLibrary.shared.looks,
                             families: StyleFamilies.closest(personalDNA).map(\.id),
                             formality: OccasionBook.rule(plan.occasion).formality,
                             season: RefMatch.season(coldest: c.isUnknown ? nil : c.coldest, date: displayDate),
                             wardrobe: state.items.filter(\.owned))
    }

    /// "M3·高腰比例" → "GQ·标题｜高腰比例": the tag becomes the real source the card credits.
    private func referenceText(_ formula: String, labels: [String: String]) -> String? {
        let f = formula.trimmingCharacters(in: .whitespaces)
        guard !f.isEmpty else { return nil }
        guard let m = f.firstMatch(of: /^([RrMmWw])(\d+)\s*[·:：\.、\-]?\s*/),
              let label = labels["\(m.1.uppercased())\(m.2)"] else { return f }
        let rest = String(f[m.range.upperBound...]).trimmingCharacters(in: .whitespaces)
        return rest.isEmpty ? label : "\(label)｜\(rest)"
    }

    /// One stylist round: the looks that pass the rules, the 14-day repeat limit and the user's rejections.
    private func composeRound(_ input: StyleComposer.Input, plan: DayPlan, codes: [String: Item], allowStep: Bool) async -> [Curation]? {
        guard let result = try? await StyleComposer.compose(input, actionId: UUID().uuidString) else { return nil }
        let st = stylist
        let rule = OccasionBook.rule(plan.occasion)
        let p = state.profile
        var passed: [Curation] = []
        var repeated: [Curation] = []
        var partial: [(look: Curation, fused: Int)] = []
        let worn = Set(recentOutfitSignatures.map { $0.sorted().joined(separator: ",") })
        let rejected = Set((plan.rejected ?? []).map { $0.sorted().joined(separator: "|") })
        let map = itemsById
        // 8.3: the six-dimension score is a floor, relative to the best the rules can do with this wardrobe.
        let ruleBest = st.rank(plan.occasion, limit: 1, excluding: plan.rejected ?? []).first
            .map { st.breakdown($0.itemIds.compactMap { map[$0] }, occasion: plan.occasion).total } ?? 60
        let floor = min(65, max(45, ruleBest - 14))
        for (index, look) in result.looks.enumerated() {
            var outfit: [Item] = []
            for code in look.items {
                guard let item = codes[code.trimmingCharacters(in: .whitespaces).uppercased()],
                      !outfit.contains(where: { $0.id == item.id }) else { continue }
                outfit.append(item)
            }
            // An accessory that does not suit the day is dropped, not the whole look.
            outfit = outfit.filter { $0.slot != .acc || st.accessoryFits($0, outfit: outfit, rule: rule) }
            let sig = Stylist.signature(outfit.map(\.id), items: map).joined(separator: "|")
            guard !rejected.contains(sig), st.validate(outfit, occasion: plan.occasion) != nil else {
                #if DEBUG
                print("compose_rejected look=\(index) items=\(look.items)")
                #endif
                continue
            }
            let breakdown = st.breakdown(outfit, occasion: plan.occasion)
            let six = breakdown.total
            guard six >= floor else {
                #if DEBUG
                print("compose_six_floor look=\(index) six=\(Int(six)) floor=\(Int(floor))")
                #endif
                continue
            }
            var ids = outfit.map(\.id)
            if let favId = plan.favoriteItemId, let fav = map[favId] { ids = withFavorite(ids, fav: fav) }
            guard (passed + repeated).allSatisfy({ distinct($0.ids, ids) }) else { continue }
            // 造型师的收身提示是按第一套写的：跟着第一套通过检查的走，而不是固定第一个候选。
            var finishing = (passed.isEmpty && repeated.isEmpty) ? result.finishing : []
            if finishing.isEmpty {
                finishing = FinishingAdvisor.rules(outfit: ids.compactMap { map[$0] }, occasion: plan.occasion, profile: p, look: self.look)
            }
            // The order is computed from the pieces: a wear line that reverses it is replaced, never shown.
            let pieces = ids.compactMap { map[$0] }
            var wear = look.wear
            if let w = wear, Layering.wearContradicts(w, outfit: pieces) { wear = Layering.orderLine(pieces) }
            var curation = Curation(ids: ids, reason: look.reason, finishing: finishing, byAI: true,
                                    isStep: allowStep && look.step == true ? true : nil,
                                    highlight: look.highlight, praise: look.praise, wear: wear)
            // 9.0: magazine, blogger/street style, colour harmony and art, all four in every look.
            let mag = look.magazine.flatMap { referenceText($0, labels: input.referenceLabels) }
            let street = look.street.flatMap { referenceText($0, labels: input.referenceLabels) }
            let magOK = !input.hasMagazines || (look.magazine ?? "").range(of: #"^[Mm]\d+"#, options: .regularExpression) != nil
                && input.referenceLabels[(look.magazine ?? "").prefix { $0 != "·" && !$0.isWhitespace }.uppercased()] != nil
            let streetOK = !input.hasStreet || (look.street ?? "").range(of: #"^[Ww]\d+"#, options: .regularExpression) != nil
                && input.referenceLabels[(look.street ?? "").prefix { $0 != "·" && !$0.isWhitespace }.uppercased()] != nil
            let colourOK = look.colour != nil && (breakdown.dim(.colour)?.value ?? 0) >= 0.6
            let artOK = look.art.map { a in Self.artMovements.contains { a.contains($0) } } ?? false
            let fused = [magOK && (mag != nil || !input.hasMagazines), streetOK && (street != nil || !input.hasStreet), colourOK, artOK].filter { $0 }.count
            curation.reference = [mag, street].compactMap { $0 }.joined(separator: " × ").ifEmpty(referenceText(look.formula, labels: input.referenceLabels) ?? "")
            if curation.reference?.isEmpty == true { curation.reference = nil }
            curation.fusion = [look.colour.map { "配色 \($0)" }, look.art.map { "艺术 \($0)" }].compactMap { $0 }.joined(separator: " · ")
            if fused < 4 {
                // Missing one of the four sources: kept aside, used only when too few looks have all four.
                partial.append((curation, fused))
                #if DEBUG
                print("compose_fusion_missing look=\(index) fused=\(fused) magazine=\(look.magazine ?? "-") street=\(look.street ?? "-") colour=\(look.colour ?? "-")/\(String(format: "%.2f", breakdown.dim(.colour)?.value ?? 0)) art=\(look.art ?? "-")")
                #endif
                continue
            }
            if worn.contains(ids.sorted().joined(separator: ",")) { repeated.append(curation) } else { passed.append(curation) }
            #if DEBUG
            print("compose_passed look=\(index) formula=\(look.formula) reference=\(curation.reference ?? "-") six=\(Int(six)) step=\(look.step == true)")
            #endif
        }
        // A small wardrobe that cannot avoid repeats may repeat; only then do looks missing a source (3 of 4) come in.
        let full = passed.count >= 2 ? passed : passed + repeated
        guard full.count < 2 else { return full }
        return full + partial.filter { $0.fused >= 3 }.sorted { $0.fused > $1.fused }.map(\.look)
    }

    // MARK: Daily hair, makeup, accessories

    static func selectedAccessories(_ items: [Item]) -> String {
        let names = items.filter { $0.slot == .acc || $0.slot == .bag }.map(\.name)
        return names.isEmpty ? "这套未选配饰，不额外添加" : "仅使用所选配饰：" + names.joined(separator: "、")
    }

    var dailyStyle: DailyStyle {
        guard let plan else {
            return DailyStyler.rules(outfit: [], occasion: .commute, profile: state.profile, date: today)
        }
        if let saved = state.dailyStyles[curationKey(plan)] { return saved }
        return DailyStyler.rules(outfit: items(), occasion: plan.occasion, profile: state.profile, date: displayDate)
    }

    var isStyling: Bool { plan.map { stylingKey == curationKey($0) } ?? false }

    var genderLabel: String {
        switch state.profile.gender {
        case "female": "女性"
        case "male": "男性"
        default: "未说明性别"
        }
    }

    /// AI writes tomorrow's hair, makeup, accessories and lucky colour. Text only; needs curatorConsent.
    func styleIfNeeded() async {
        guard state.curatorConsent == true, let plan, plan.source != "inspiration", !plan.baseItemIds.isEmpty, isPicked(plan) else { return }
        let key = curationKey(plan)
        guard state.dailyStyles[key] == nil, stylingKey == nil, !styleFailed.contains(key) else { return }
        let input = DailyStyler.Input(outfit: items().map(StyleCurator.describe),
                                      occasion: plan.occasionText ?? plan.occasion.rawValue,
                                      weather: city.weatherLine, gender: genderLabel,
                                      portrait: state.profile.portraitInfo, trends: state.trends, luckyHint: lucky,
                                      avoid: finishingLimits.blocked, reuse: finishingLimits.reusable)
        stylingKey = key
        defer { stylingKey = nil }
        do {
            let style = try await DailyStyler.style(input)
            state.dailyStyles[key] = style
            noteFinishing(style)
            let cutoff = DateKey.string(Date.now.addingTimeInterval(-7 * 86_400))
            state.dailyStyles = state.dailyStyles.filter { ($0.key.split(separator: "|").first.map(String.init) ?? "") >= cutoff }
        } catch {
            styleFailed.insert(key)
            #if DEBUG
            print("daily_style_failed \(error.localizedDescription)")
            #endif
        }
    }

    // MARK: Try-on images (the user's own photos + the outfit)

    /// Photos are in and the user agreed to send them.
    var tryOnReady: Bool { state.portraitConsent == true && !state.profile.bodyPhotos.isEmpty }

    /// Keyed by the plan's own date, so an outfit picked the evening before keeps its image past midnight.
    /// 7.8: a day with a written plan (“面试” “约会”) carries its scene in the key, so a new plan draws a new picture.
    func tryOnKey(_ ids: [String], date: String? = nil, trip: Bool = false, legacySelection: Bool = false) -> String {
        let day = date ?? displayKey
        let text = trip ? state.plans[day]?.trip?.text : state.plans[day]?.occasionText
        let scene = SceneBook.marker(text).map { "s:\($0)|" } ?? ""
        let prefix = "\(day)|\(trip ? "trip|" : "")\(scene)v\(state.profile.portraitVersion)|"
        let sorted = ids.sorted()
        let suffix = sorted.joined(separator: ",")
        guard !trip, !legacySelection, let saved = state.plans[day],
              saved.date == day, items(saved).map(\.id).sorted() == sorted else { return prefix + suffix }
        let kind = saved.source == "inspiration" ? "adopt:" : "daily:"
        return memo(kind + prefix + suffix) {
            let stamp = tryOnInputStamp(items(saved), occasion: saved.occasion, text: saved.occasionText)
            return prefix + kind + stamp + "|" + suffix
        }
    }

    func tryOnInputStamp(_ pieces: [Item], occasion: Occasion, text: String?) -> String {
        let ordered = Layering.wearOrder(pieces)
        let profile = state.profile
        var evidence: [[String?]] = [
            [occasion.rawValue, text, profile.gender, profile.styleChoice,
             profile.portraitInfo?.facialHair, profile.effective.undertone],
            profile.bodyPhotos.prefix(3).map { Optional($0) }
        ]
        for piece in ordered {
            if piece.slot == .acc {
                evidence.append([piece.metal, piece.jewelrySub, piece.glassesStyle])
            }
            // TryOnDetail.materialLine also reads recorded structure when the feel
            // does not already determine it. Keep keys unchanged for other pieces.
            if [.top, .bottom, .outer].contains(piece.slot),
               ItemAttrs.feelStructure(piece) == nil, piece.materialFeel != "heavy",
               let structure = piece.structure, structure == "crisp" || structure == "soft" {
                evidence.append([piece.id, structure])
            }
            evidence.append([piece.id, piece.img, piece.isPlaceholderImage ? piece.flatImg : nil,
                             TryOnGenerator.describe(piece, in: ordered), piece.materialText,
                             piece.materialFeel, piece.silhouette, piece.length, piece.legLength, piece.coatLength])
        }
        let data = try? JSONEncoder().encode(evidence)
        return data.map { Self.stableHash(String(decoding: $0, as: UTF8.self)) } ?? UUID().uuidString
    }

    static var tryOnDirectory: URL { .documentsDirectory }

    // A restored snapshot may include an image that never uploaded (vault 404).
    // Check only file metadata and leave the reference intact until success.
    static func hasTryOnFile(_ ref: String) -> Bool {
        guard ref.hasPrefix("file:") else { return !ref.isEmpty }
        let name = String(ref.dropFirst(5))
        guard !name.isEmpty, !name.contains("/"), name != ".", name != ".." else { return false }
        return FileManager.default.fileExists(atPath: tryOnDirectory.appending(path: name).path(percentEncoded: false))
    }

    func availableTryOn(_ key: String) -> String? {
        guard let ref = state.tryOns[key], Self.hasTryOnFile(ref) else { return nil }
        return ref
    }

    func journalTryOn(_ log: WearLog) -> String? {
        guard !log.itemIds.isEmpty else { return nil }
        let key = tryOnKey(log.itemIds, date: log.date)
        if let exact = availableTryOn(key) { return exact }
        // A live plan must not borrow a stale variant. Keep access
        // to unambiguous historical images without guessing among variants.
        if log.date >= todayKey && (key.contains("|adopt:") || key.contains("|daily:")) { return nil }
        let suffix = "|" + log.itemIds.sorted().joined(separator: ",")
        let images = Set(state.tryOns.compactMap { entry in
            entry.key.hasPrefix(log.date + "|") && entry.key.contains("|v") && entry.key.hasSuffix(suffix)
                ? entry.value : nil
        })
        guard images.count == 1, let ref = images.first, Self.hasTryOnFile(ref) else { return nil }
        return ref
    }

    func currentDayTryOn(_ key: String) -> Bool {
        guard key.contains("|adopt:") || key.contains("|daily:") else { return true }
        guard let plan else { return false }
        let pieces = items(plan)
        guard inspirationIssue(plan, pieces: pieces) == nil else { return false }
        return key == tryOnKey(pieces.map(\.id), date: plan.date)
    }

    /// Where the picture is taken: the plan the user wrote for that day, else the occasion's own scene.
    func tryOnSetting(key: String, occasion: Occasion) -> String {
        let parts = key.split(separator: "|").map(String.init)
        let day = parts.first ?? displayKey
        var text: String?
        var place: String?
        if parts.count > 1, parts[1] == "trip" {
            let trip = state.plans[day]?.trip
            text = trip?.text
            if let p = trip?.place, p != city.name { place = p }
        } else if parts.count > 1, parts[1] == "plan" {
            text = state.futurePlans.first { $0.date == day }?.text
        } else {
            text = state.plans[day]?.occasionText
        }
        return SceneBook.setting(text: text, place: place, fallback: Self.setting(occasion))
    }

    func tryOnImage(_ key: String) -> UIImage? {
        state.tryOns[key].flatMap(Self.loadImage)
    }

    static func setting(_ occasion: Occasion) -> String {
        switch occasion {
        case .commute, .casual: "a quiet city street with neutral grey pavement under an overcast sky"
        case .client, .business, .interview: "a modern office lobby with white walls and neutral daylight"
        case .date: "a simple cafe front with neutral grey stone, overcast daylight"
        case .party: "a calm street with neutral grey buildings, overcast daylight"
        case .wedding: "a garden path with neutral stone, overcast daylight"
        }
    }

    var genderPrompt: String {
        switch state.profile.gender {
        case "female": "woman"
        case "male": "man"
        default: "person (keep their own gender presentation)"
        }
    }

    /// Each garment's own cut-out, used to check the generated colours.
    static func calibrationPieces(_ items: [Item]) -> [ColorCalibrator.Piece] {
        items.compactMap { item in
            guard [.top, .bottom, .outer, .shoes].contains(item.slot) else { return nil }
            let ref = loadImage(item.img)
            let hex = ColorScience.isValidHex(item.color) ? ColorScience.lab(hex: item.color) : nil
            guard ref != nil || hex != nil else { return nil }
            return ColorCalibrator.Piece(slot: item.slot, onePiece: item.isOnePiece, reference: ref, referenceColor: hex)
        }
    }

    func tryOnActionTitle(_ key: String) -> String {
        if tryOnFailed.contains("source#" + key) { return "检查本人照后重试" }
        return tryOnFailed.contains(key) ? "再试一次" : "看上身"
    }

    func generateTryOn(items: [Item], key: String, occasion: Occasion, pack: AccPack? = nil,
                       plannedDate: Date? = nil, stillCurrent: @MainActor () -> Bool = { true },
                       preview: (@MainActor (UIImage) -> Void)? = nil) async {
        let isPreview = preview != nil
        guard tryOnReady, stillCurrent(), !items.isEmpty, currentDayTryOn(key), availableTryOn(key) == nil, !generatingTryOns.contains(key),
              !isPreview || !Task.isCancelled else { return }
        // 8.0: the same clothes were already drawn on another day — show that picture, no new image.
        if !isPreview, let kept = reusableTryOn(for: key) {
            state.tryOns[key] = kept
            return
        }
        let person = state.profile.bodyPhotos.prefix(3).compactMap { Self.loadImage($0)?.jpeg(maxEdge: 896) }
        guard !person.isEmpty else {
            // Manual Home and Calendar actions share the actual decoded inputs.
            // Inspiration owns its own transient failure UI and disposable key.
            if !isPreview {
                tryOnFailed.insert(key)
                tryOnFailed.insert("source#" + key)
            }
            return
        }
        // 8.1: layers from the skin out, each with its role, plus the stylist's own wearing note.
        let ordered = Layering.wearOrder(items)
        let idSet = Set(items.map(\.id))
        // Calendar outfits have their own context. Matching IDs alone do
        // not make today's instructions or another day's accessory pack valid.
        // An adopted look has no legacy pack, even if another day used the same IDs.
        let adopted = key.contains("|adopt:")
        let independent = adopted || isPreview || plannedDate != nil
        let wearing = independent ? nil : choices.first(where: { Set($0.ids) == idSet })?.wear
        let usedPack = independent ? pack : (pack ?? choices.first(where: { Set($0.ids) == idSet })?.pack
            ?? state.plans.values.first(where: { Set($0.baseItemIds) == idSet && $0.pack != nil })?.pack)
        let pieces = ordered.map { Self.tryOnPiece($0, in: ordered) }
        // Grooming can carry over within a scene. Accessory advice belongs
        // to the exact outfit, including layers and swaps.
        var style: DailyStyle
        if let plannedDate {
            style = DailyStyler.rules(outfit: items, occasion: occasion, profile: state.profile, date: plannedDate)
        } else {
            style = dailyStyle
        }
        if isPreview && plan?.occasion != occasion {
            style = DailyStyler.rules(outfit: items, occasion: occasion, profile: state.profile, date: displayDate)
        }
        // An empty accessory selection is just as explicit before adoption as after it.
        if adopted || isPreview {
            style.accessory = Self.selectedAccessories(items)
        }
        let setting: String
        if isPreview {
            // Preview keys have no date. Only reuse a known scene from the matching
            // displayed plan; never send unmatched calendar prose in a preview.
            let text = plan.flatMap { $0.date == displayKey && $0.occasion == occasion ? $0.occasionText : nil }
            setting = SceneBook.setting(text: SceneBook.match(text) == nil ? nil : text,
                                        place: nil, fallback: Self.setting(occasion))
        } else {
            setting = tryOnSetting(key: key, occasion: occasion)
        }
        let calendarShoe = key.contains("|plan|") ? items.first { $0.slot == .shoes }?.id : nil
        let job = beginTryOn(key, calendarShoe: calendarShoe)
        defer { finishTryOn(job, key: key) }
        #if DEBUG
        print("tryon_start key=\(key) pieces=\(pieces.count) setting=\(setting.prefix(60))")
        #endif
        do {
            let image = try await TryOnGenerator.generate(person: Array(person), pieces: pieces, style: style,
                                                          gender: genderPrompt, setting: setting,
                                                          actionId: UUID().uuidString,
                                                          styleChoice: state.profile.styleChoice,
                                                          facialHair: state.profile.portraitInfo?.facialHair,
                                                          wearing: wearing,
                                                          details: TryOnDetail.text(items, pack: usedPack),
                                                          body: ProportionCalculator.promptLine(
                                                            ProportionCalculator.from(state.profile),
                                                            height: state.profile.height, weight: state.profile.weight,
                                                            outfit: items),
                                                          avoid: TryOnDetail.avoid(usedPack))
            guard isCurrentTryOn(job, key: key), stillCurrent(), !isPreview || !Task.isCancelled else { return }
            let fixed = await ColorCalibrator.calibrateOutfit(image, pieces: Self.calibrationPieces(items))
            guard isCurrentTryOn(job, key: key), stillCurrent(), !isPreview || !Task.isCancelled else { return }
            if let preview {
                // Only the requesting session can display this image. No official cache or history writes.
                preview(fixed)
                return
            }
            guard let ref = Self.saveImage(fixed, prefix: "tryon") else { return }
            state.tryOns[key] = ref
            pruneTryOns()
        } catch {
            guard !isPreview, isCurrentTryOn(job, key: key), stillCurrent() else { return }
            tryOnFailed.insert(key)
            #if DEBUG
            print("tryon_failed \(error.localizedDescription)")
            #endif
        }
    }

    private func pruneTryOns() {
        pruneKeptImages()
    }

    /// 10.0：上身图只由手动按钮触发，这里不再自动画。
    func autoTryOnIfNeeded() async {
        return
    }

    // MARK: Share poster

    /// Renders the day's look with a small wordmark for sharing (WeChat and others).
    func sharePoster() -> URL? {
        guard let plan else { return nil }
        let outfit = items()
        let photo = tryOnImage(tryOnKey(outfit.map(\.id)))
        guard let photo else { return nil }
        let poster = Self.renderPoster(photo)
        let url = FileManager.default.temporaryDirectory.appending(path: "sofu-\(displayKey).jpg")
        guard let data = poster.jpegData(compressionQuality: 0.9) else { return nil }
        do {
            try data.write(to: url, options: .atomic)
            return url
        } catch {
            return nil
        }
    }

    static func renderPoster(_ photo: UIImage) -> UIImage {
        let width: CGFloat = 900
        let ratio = photo.size.height / max(photo.size.width, 1)
        let height = width * ratio + 170
        let renderer = UIGraphicsImageRenderer(size: CGSize(width: width, height: height))
        return renderer.image { ctx in
            UIColor(red: 0.968, green: 0.961, blue: 0.945, alpha: 1).setFill()
            ctx.fill(CGRect(x: 0, y: 0, width: width, height: height))
            let imgW = width - 80
            let imgH = imgW * ratio
            photo.draw(in: CGRect(x: 40, y: 40, width: imgW, height: imgH))
            let attrs: [NSAttributedString.Key: Any] = [
                .font: UIFont.systemFont(ofSize: 36, weight: .semibold),
                .foregroundColor: UIColor(red: 0.11, green: 0.106, blue: 0.098, alpha: 1),
            ]
            ("索服 · 今天的穿搭" as NSString).draw(at: CGPoint(x: 40, y: imgH + 78), withAttributes: attrs)
        }
    }

    // MARK: Trip / purpose (“周五见客户” “周末去海边”)

    /// Reads the purpose, gets that day's weather at that place and picks a second outfit.
    func applyTrip(_ text: String) async {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, state.plans[displayKey] != nil else { return }
        tripBusy = true
        defer { tripBusy = false }
        var occasion = OccasionBook.recognise(trimmed)?.occasion ?? .commute
        var place = ""
        var offset = 0
        var note = OccasionBook.recognise(trimmed).map(OccasionBook.readback) ?? ""
        if state.curatorConsent == true, let intent = try? await TripPlanner.parse(trimmed) {
            occasion = Occasion(rawValue: intent.occasion) ?? occasion
            place = intent.place
            offset = intent.dayOffset
            note = intent.note
        }
        let day = Calendar.current.date(byAdding: .day, value: offset, to: Calendar.current.startOfDay(for: displayDate)) ?? displayDate
        var weather = city
        if !place.isEmpty, let there = await WeatherService.forecast(place: place, date: day) {
            weather = there
        } else if let lat = city.lat, let lon = city.lon,
                  let here = try? await WeatherService.forecast(lat: lat, lon: lon, name: city.name, district: city.district, date: day) {
            weather = here
        }
        let tripStylist = Stylist(items: state.items, logs: state.logs, city: weather, date: day, taste: effectiveTaste, profile: state.profile)
        let mainSig = Stylist.signature(items().map(\.id), items: itemsById)
        let rec = tripStylist.recommend(occasion, excluding: mainSig.isEmpty ? [] : [mainSig])
        let f = DateFormatter()
        f.locale = Locale(identifier: "zh_CN")
        f.dateFormat = "M月d日 EEE"
        let trip = TripPlan(text: trimmed, occasion: occasion, place: weather.name,
                            weatherLine: "\(f.string(from: day)) · \(weather.name) \(weather.weatherLine)",
                            itemIds: rec.itemIds, note: note)
        state.plans[displayKey]?.trip = trip
        #if DEBUG
        print("trip_planned occasion=\(occasion.rawValue) place=\(place) offset=\(offset) items=\(rec.itemIds.count)")
        #endif
        let map = itemsById
        let outfit = rec.itemIds.compactMap { map[$0] }
        await generateTryOn(items: outfit, key: tryOnKey(rec.itemIds, trip: true), occasion: occasion)
    }

    func clearTrip() {
        state.plans[displayKey]?.trip = nil
    }

    // MARK: Guidance

    var stage: GapAdvisor.Stage { GapAdvisor.stage(state) }

    var technique: GapAdvisor.Technique? {
        guard plan != nil else { return nil }
        return GapAdvisor.technique(for: items(), state: state, date: .now)
    }

    var gapSuggestion: GapAdvisor.Suggestion? {
        let taste = effectiveTaste ?? TasteEngine.effective(TasteProfile(), items: state.items)
        return GapAdvisor.suggestion(state: state, effective: taste)
    }

    func markGuidance(kind: String, key: String, outcome: String) {
        let today = DateKey.string(.now)
        if outcome == "shown", state.guidanceLog.contains(where: { $0.date == today && $0.kind == kind && $0.key == key }) { return }
        state.guidanceLog.append(GuidanceEvent(date: today, kind: kind, key: key, outcome: outcome))
        if state.guidanceLog.count > 400 { state.guidanceLog.removeFirst(state.guidanceLog.count - 400) }
    }

    func declineTechnique(_ id: String) {
        state.rejections.append(Rejection(date: DateKey.string(.now), direction: "tech:\(id)"))
        markGuidance(kind: "technique", key: id, outcome: "declined")
    }

    func acceptGap(_ s: GapAdvisor.Suggestion) {
        var item = s.item
        item.id = "\(s.item.id)-\(UUID().uuidString.prefix(6))"
        item.source = "缺件建议"
        if !state.items.contains(where: { !$0.owned && $0.name == item.name }) {
            state.items.append(item)
        }
        learn([item], weight: TasteEngine.wish)
        markGuidance(kind: "gap", key: s.item.id, outcome: "accepted")
    }

    func declineGap(_ s: GapAdvisor.Suggestion) {
        state.rejections.append(Rejection(date: DateKey.string(.now), direction: s.item.id))
        markGuidance(kind: "gap", key: s.item.id, outcome: "declined")
    }

    // MARK: Settings

    func setAIConsent(_ on: Bool) { state.aiConsent = on }
    func setJournalConsent(_ on: Bool) { state.journalConsent = on }
    func setCuratorConsent(_ on: Bool) {
        state.curatorConsent = on
        if !on { curateFailed.removeAll() }
    }
    func setPhotoConsent(_ on: Bool) { state.photoConsent = on }

    /// Agreeing to send one's own photos also turns on the AI features that use them.
    /// Withdrawing deletes the photos, the portrait and every try-on image.
    func setPortraitConsent(_ on: Bool) {
        if on {
            state.portraitConsent = true
            state.aiConsent = true
            state.curatorConsent = true
            state.photoConsent = true
            return
        }
        portraitTextRequest = nil
        portraitDrawingID = nil
        retireTryOnJobs()
        state.portraitConsent = false
        // 撤回即关闭照片使用：日记照、喜欢的截图也不再发给 AI。
        state.photoConsent = false
        state.profile.bodyPhotos.forEach(Self.deleteImage)
        state.profile.bodyPhotos = []
        state.tryOns.values.forEach(Self.deleteImage)
        state.tryOns = [:]
        state.profile.portraitInfo = nil
        if let p = state.pendingPortraitPhoto { Self.deleteImage(p) }
        state.pendingPortrait = nil
        state.pendingPortraitPhoto = nil
        state.profile.portraitVersion += 1
        state.styleDNA = nil
        likePhotos.forEach(Self.deleteImage)
        state.likePhotos = nil
        // 撤回肖像同意要把已生成的肖像图、特写和 360° 图一并删掉，不能只删源照片。
        state.profile.portraitFace.map(Self.deleteImage)
        state.profile.portraitBody.map(Self.deleteImage)
        state.profile.portraitFace = nil
        state.profile.portraitBody = nil
        state.profile.portraitDate = nil
        state.profile.faceStamp = nil
        state.profile.bodyStamp = nil
        state.closeups.values.forEach(Self.deleteImage)
        state.closeups = [:]
        state.spins.values.flatMap { $0 }.forEach(Self.deleteImage)
        state.spins = [:]
        clearV8Portrait()
    }

    // MARK: Portrait (the user's own photos)

    private func retirePortraitText(replaced: [String] = []) {
        portraitTextRequest = nil
        state.profile.portraitInfo = nil
        let retired = replaced + [state.pendingPortraitPhoto].compactMap { $0 }
        state.pendingPortrait = nil
        state.pendingPortraitPhoto = nil
        guard !retired.isEmpty else { return }
        // Source activation is synchronous. Old files can be cleaned up later.
        Task { @MainActor in
            for ref in retired where !self.state.profile.bodyPhotos.contains(ref)
                && self.state.pendingPortraitPhoto != ref {
                Self.deleteImage(ref)
            }
        }
    }

    /// Replaces the portrait photos (full-body first) and reads them again.
    func setBodyPhotos(_ images: [UIImage]) async {
        guard state.portraitConsent == true else { return }
        let refs = images.prefix(6).compactMap { Self.saveImage($0, prefix: "body") }
        guard !refs.isEmpty else { return }
        let retired = state.profile.bodyPhotos
        retirePortraitDrawings()
        state.profile.bodyPhotos = refs
        retirePortraitText(replaced: retired)
        state.profile.portraitVersion += 1
        await analyzePortrait()
        guard state.portraitConsent == true, state.profile.bodyPhotos == refs else { return }
        await analyzeStyleDNA()
    }

    /// Adds more everyday photos (up to six in all).
    func addBodyPhotos(_ images: [UIImage]) async {
        guard state.portraitConsent == true else { return }
        let room = max(0, 6 - state.profile.bodyPhotos.count)
        let refs = images.prefix(room).compactMap { Self.saveImage($0, prefix: "body") }
        guard !refs.isEmpty else { return }
        if state.profile.bodyPhotos.count < 4 {
            retirePortraitDrawings()
            retirePortraitText()
        }
        state.profile.bodyPhotos += refs
        let updated = state.profile.bodyPhotos
        state.profile.portraitVersion += 1
        await analyzePortrait()
        guard state.portraitConsent == true, state.profile.bodyPhotos == updated else { return }
        await analyzeStyleDNA()
    }

    func removeBodyPhoto(_ ref: String) {
        guard state.profile.bodyPhotos.contains(ref) else { return }
        if state.profile.bodyPhotos.prefix(4).contains(ref) { retirePortraitDrawings() }
        state.profile.bodyPhotos.removeAll { $0 == ref }
        retirePortraitText(replaced: [ref])
        state.profile.portraitVersion += 1
    }

    func analyzePortrait() async {
        // Accepted styling also changes portraitVersion. Only the actual text
        // inputs and this request's identity determine whether it can commit.
        let refs = Array(state.profile.bodyPhotos.prefix(4))
        guard state.portraitConsent == true, portraitTextRequest?.refs != refs else { return }
        let photos = refs.compactMap { Self.loadImage($0)?.jpeg(maxEdge: 1024) }
        guard !photos.isEmpty else { return }
        let id = UUID()
        portraitTextRequest = (id, refs)
        defer {
            if portraitTextRequest?.id == id { portraitTextRequest = nil }
        }
        do {
            let info = try await PortraitAnalyzer.analyze(Array(photos))
            guard portraitTextRequest?.id == id, state.portraitConsent == true,
                  state.profile.bodyPhotos.prefix(4).elementsEqual(refs) else { return }
            state.profile.portraitInfo = info
            #if DEBUG
            print("portrait_analyzed photos=\(photos.count)")
            #endif
        } catch {
            #if DEBUG
            print("portrait_failed \(error.localizedDescription)")
            #endif
        }
    }

    // MARK: Your own style (7.9)

    /// The style record the stylist works from; nothing when learning is off.
    var personalDNA: StyleDNA? { state.personalization ? state.styleDNA : nil }

    var likePhotos: [String] { state.likePhotos ?? [] }

    /// May the like screenshots go to the AI.
    var canReadLikes: Bool { state.photoConsent == true || state.portraitConsent == true }

    func allowStylePhotos() { state.photoConsent = true }

    /// Saves outfits the user likes (screenshots welcome), up to eight, and reads the style again.
    func addLikePhotos(_ images: [UIImage]) async {
        let room = max(0, 8 - likePhotos.count)
        let refs = images.prefix(room).compactMap { Self.saveImage($0, prefix: "like") }
        guard !refs.isEmpty else { return }
        state.likePhotos = likePhotos + refs
        await analyzeStyleDNA()
    }

    func removeLikePhoto(_ ref: String) {
        state.likePhotos = likePhotos.filter { $0 != ref }
        Self.deleteImage(ref)
    }

    /// Reads how the user dresses from their own photos and the outfits they like.
    func analyzeStyleDNA() async {
        guard state.personalization, !analyzingDNA else { return }
        let job = dnaInputs()
        let own = job.own.compactMap { Self.loadImage($0)?.jpeg(maxEdge: 896) }
        let likes = job.likes.compactMap { Self.loadImage($0)?.jpeg(maxEdge: 896) }
        guard !Task.isCancelled, !own.isEmpty || !likes.isEmpty else { return }
        dnaRequest = job
        defer { if dnaRequest?.id == job.id { dnaRequest = nil } }
        do {
            let reading = try await StyleDNAReader.analyze(own: Array(own), likes: Array(likes))
            guard !Task.isCancelled, acceptsDNA(job) else { return }
            state.styleDNA = reading.dna
            // 任务五：新读出的照片标签替换旧的照片证据（日期即本次读取日，之后随时间衰减）
            if !own.isEmpty {
                state.profile.preferredStyleTags = reading.photoTags
            }
            if state.stretch == nil { state.stretch = StyleDNAReader.defaultStretch }
            #if DEBUG
            print("style_dna_analyzed own=\(own.count) likes=\(likes.count) photoTags=\(reading.photoTags.count) families=\(reading.dna.families.map(\.id))")
            #endif
            Task { await refreshInspirationsIfNeeded() }
        } catch {
            guard !Task.isCancelled, acceptsDNA(job) else { return }
            #if DEBUG
            print("style_dna_failed \(error.localizedDescription)")
            #endif
        }
    }

    /// A journal outfit photo nudges the record; with no record yet it starts one.
    func refineStyleDNA(_ image: UIImage, entryId: String) async {
        guard !Task.isCancelled, state.personalization, state.portraitConsent == true,
              state.journalConsent == true, state.journal.contains(where: { $0.id == entryId }),
              !analyzingDNA, let data = image.jpeg(maxEdge: 768) else { return }
        guard let current = state.styleDNA else {
            await analyzeStyleDNA()
            return
        }
        let job = dnaInputs(journalID: entryId)
        dnaRequest = job
        defer { if dnaRequest?.id == job.id { dnaRequest = nil } }
        if let next = try? await StyleDNAReader.refine(current, photo: data),
           !Task.isCancelled, acceptsDNA(job) {
            state.styleDNA = next
            #if DEBUG
            print("style_dna_refined sources=\(next.sources ?? 0)")
            #endif
        }
    }

    /// The user strikes out a line that is not them.
    func removeDNALine(_ line: String) {
        guard var dna = state.styleDNA else { return }
        dna.signatures.removeAll { $0 == line }
        dna.keep.removeAll { $0 == line }
        dna.never.removeAll { $0 == line }
        dna.growth.removeAll { $0 == line }
        state.styleDNA = dna
    }

    /// Each outfit photo in the journal tunes the portrait; a clear change asks first.
    private func acceptsJournalPortrait(_ review: JournalReview) -> Bool {
        acceptsJournalReview(review) && state.portraitConsent == true
            && journalReviews[review.entryId]?.portraitAllowed == true
    }

    func checkJournalPortrait(_ image: UIImage, review: JournalReview) async {
        let refs = state.profile.bodyPhotos
        guard acceptsJournalPortrait(review), let current = state.profile.portraitInfo,
              let data = image.jpeg(maxEdge: 768),
              let check = try? await PortraitAnalyzer.check(data, against: current), check.samePerson,
              acceptsJournalPortrait(review),
              state.profile.bodyPhotos == refs, state.profile.portraitInfo == current else { return }
        #if DEBUG
        print("portrait_check changed=\(check.changed)")
        #endif
        if check.changed {
            if let old = state.pendingPortraitPhoto { Self.deleteImage(old) }
            state.pendingPortraitPhoto = Self.saveImage(image, prefix: "body")
            state.pendingPortrait = check.info
        } else if state.profile.bodyPhotos.count < 6, let ref = Self.saveImage(image, prefix: "body") {
            if state.profile.bodyPhotos.count < 4 { retirePortraitDrawings() }
            state.profile.bodyPhotos.append(ref)
        }
    }

    func acceptPendingPortrait() {
        guard state.portraitConsent == true, let info = state.pendingPortrait else { return }
        portraitTextRequest = nil
        state.profile.portraitInfo = info
        if let photo = state.pendingPortraitPhoto {
            retirePortraitDrawings()
            var photos = state.profile.bodyPhotos
            photos.insert(photo, at: min(1, photos.count))
            while photos.count > 6 { Self.deleteImage(photos.removeLast()) }
            state.profile.bodyPhotos = photos
        }
        state.pendingPortrait = nil
        state.pendingPortraitPhoto = nil
        state.profile.portraitVersion += 1
    }

    func declinePendingPortrait() {
        if let p = state.pendingPortraitPhoto { Self.deleteImage(p) }
        state.pendingPortrait = nil
        state.pendingPortraitPhoto = nil
    }
    func setNoGuidance(_ on: Bool) { state.noGuidance = on }

    func setPersonalization(_ on: Bool) {
        state.personalization = on
        if !on {
            // Off means nothing learned is kept.
            state.taste = TasteProfile()
            state.wearTasteUndo = nil
            state.styleDNA = nil
            state.stretch = nil
            clearV8Learning()
        }
        if var plan = state.plans[todayKey], !plan.worn, plan.source != "inspiration" {
            plan.baseItemIds = stylist.recommend(plan.occasion, excluding: plan.rejected ?? []).itemIds
            plan.overrides = [:]
            state.plans[todayKey] = plan
        }
    }

    // MARK: Wardrobe

    /// Adds an item from the add sheet (AI-recognised or filled in by hand).
    func addItem(_ draft: Item, image: UIImage?, recognized: Bool) {
        var item = draft
        item.id = UUID().uuidString
        item.owned = true
        item.source = recognized ? "拍照识别" : "手动"
        item.img = image.flatMap { Self.saveImage($0, prefix: "item") } ?? "symbol:\(item.slot.symbol)"
        if item.taste == nil { item.taste = TasteEngine.tag(item) }
        item.addedDate = DateKey.string(.now)
        item.brand = canonicalBrand(item.brand)
        state.items.insert(item, at: 0)
        refreshGapPoolForNewItem(item)
        ensurePlan()
        checkMilestones()
    }

    /// Adds and returns the new id (the flat lay is drawn afterwards).
    @discardableResult
    func addItemReturningId(_ draft: Item, image: UIImage?, original: UIImage?, recognized: Bool = true) -> String {
        addItem(draft, image: image, recognized: recognized)
        guard var item = state.items.first else { return "" }
        if let original { item.originalImg = Self.saveImage(original, prefix: "orig") }
        state.items[0] = item
        return item.id
    }

    func deleteItem(_ id: String) {
        guard let item = state.items.first(where: { $0.id == id }) else {
            state.items.removeAll { $0.id == id }
            ensurePlan()
            return
        }
        state.items.removeAll { $0.id == id }
        // 单品的图片文件一并删除；还有别的单品在用同一文件时不删，避免误删。
        for ref in [item.img, item.flatImg, item.originalImg, item.backImg].compactMap({ $0 }) where ref.hasPrefix("file:") {
            let stillUsed = state.items.contains { $0.img == ref || $0.flatImg == ref || $0.originalImg == ref || $0.backImg == ref }
            if !stillUsed { Self.deleteImage(ref) }
        }
        ensurePlan()
    }

    // MARK: Wishlist and sizes

    func brand(for item: Item) -> BrandEntry? {
        let lib = library
        if let b = item.brand, let hit = lib.findBrand(in: b) { return hit }
        return lib.findBrand(in: item.name)
    }

    func sizeAdvice(for item: Item, brand: BrandEntry?, screen: ScreenChart? = nil) -> SizeAdvice? {
        SizeAdvisor.advise(item: item, brand: brand, profile: state.profile, records: state.sizeRecords,
                           library: library, screen: screen)
    }

    /// Item built from a pasted product link (not yet saved).
    static func draft(from guess: ProductGuess, product: SharedProduct) -> Item {
        let slot = Slot(rawValue: guess.slot) ?? .top
        var item = Item(id: UUID().uuidString, name: guess.name, slot: slot, color: guess.colorHex, colorName: guess.colorName,
                    tone: ColorTone(rawValue: guess.tone) ?? .neutral, isAccent: guess.isAccent, style: [],
                    tags: guess.tags, formality: min(5, max(1, guess.formality)),
                    minTemp: guess.minTemp, maxTemp: guess.maxTemp, owned: false, img: "symbol:\(slot.symbol)",
                    source: product.platformLabel, price: nil, line: guess.line, fit: guess.fit,
                    brand: BrandNames.canonical(guess.brand), link: product.url?.absoluteString, taste: guess.taste)
        SlotRules.classify(&item, aiKind: guess.kind)
        item.img = "symbol:\(item.slot.symbol)"
        return item
    }

    @discardableResult
    func addWish(_ draft: Item, image: UIImage?, advice: SizeAdvice?) -> String {
        var item = draft
        item.owned = false
        if let image, let ref = Self.saveImage(image, prefix: "wish") {
            item.img = ref
        } else if item.img.isEmpty {
            item.img = "symbol:\(item.slot.symbol)"
        }
        item.sizeAdvice = advice
        item.brand = canonicalBrand(item.brand)
        state.items.append(item)
        learn([item], weight: TasteEngine.wish)
        matchGap(itemId: item.id)
        return item.id
    }

    /// Two outfits from the user's own wardrobe that use a wished-for piece.
    func wishOutfits(for id: String) -> [(occasion: Occasion, items: [Item])] {
        guard let wish = itemsById[id] else { return [] }
        return wishOutfits(item: wish)
    }

    /// Two outfits a wished-for piece makes with the wardrobe; works for a draft not yet saved.
    func wishOutfits(item: Item) -> [(occasion: Occasion, items: [Item])] {
        var wish = item
        let id = item.id
        wish.owned = true
        wish.minTemp = -30
        wish.maxTemp = 45
        var pool = state.items.filter { $0.owned && $0.id != id && $0.slot != wish.slot }
        if wish.isOnePiece { pool.removeAll { $0.slot == .bottom } }
        pool.append(wish)
        let map = Dictionary(pool.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        let st = Stylist(items: pool, logs: [], city: city, date: today, taste: effectiveTaste, profile: state.profile)
        let occasions: [Occasion] = wish.formality >= 4 ? [.client, .date] : [.commute, .party]
        var result: [(occasion: Occasion, items: [Item])] = []
        var seen: [[String]] = []
        for o in occasions {
            let ids = st.recommend(o, excluding: seen).itemIds
            guard ids.contains(wish.id) else { continue }
            seen.append(Stylist.signature(ids, items: map))
            result.append((o, ids.compactMap { map[$0] }))
        }
        return result
    }

    func updateAdvice(_ id: String, advice: SizeAdvice?) {
        guard let idx = state.items.firstIndex(where: { $0.id == id }) else { return }
        state.items[idx].sizeAdvice = advice
    }

    /// "已买到": moves the item into the wardrobe and remembers the size and fit.
    func purchased(_ id: String, size: String?, feeling: String?) {
        guard let idx = state.items.firstIndex(where: { $0.id == id }) else { return }
        state.items[idx].owned = true
        markGapBought(itemId: id)
        let item = state.items[idx]
        if let size, !size.isEmpty {
            state.items[idx].size = size
            state.items[idx].fitFeedback = feeling
            let line = SizeAdvisor.line(for: item, profile: state.profile)
            if let category = SizeAdvisor.category(for: item, line: line) {
                let b = brand(for: item)
                state.sizeRecords.append(SizeRecord(id: UUID().uuidString, brandId: b?.id, brandName: b?.name ?? item.brand ?? "未知品牌",
                                                    category: category, line: line, size: size, feeling: feeling ?? "fit",
                                                    date: DateKey.string(.now)))
            }
        }
        ensurePlan()
    }

    func addSizeRecord(brand: BrandEntry, category: String, line: String, size: String, feeling: String) {
        state.sizeRecords.append(SizeRecord(id: UUID().uuidString, brandId: brand.id, brandName: brand.name, category: category,
                                            line: line, size: size, feeling: feeling, date: DateKey.string(.now)))
    }

    func deleteSizeRecord(_ id: String) {
        state.sizeRecords.removeAll { $0.id == id }
    }

    // MARK: Journal

    func addJournalPhoto(_ image: UIImage, date: Date = .now) {
        let key = DateKey.string(date)
        guard let real = Self.saveImage(image, prefix: "journal") else { return }
        let toon = Cartoonizer.render(image).flatMap { Self.saveImage($0, prefix: "toon") }
        state.journal.removeAll { $0.date == key }
        let entryId = UUID().uuidString
        state.journal.append(JournalEntry(id: entryId, date: key, img: real, toonImg: toon))
        if let log = state.logs.first(where: { $0.date == key }) {
            let map = itemsById
            learn(log.itemIds.compactMap { map[$0] }, weight: TasteEngine.journal)
        }
        // 日记照只在用户同意“AI 点评日记照”后才发给 AI。
        guard state.journalConsent == true else { return }
        let review = beginJournalReview(entryId: entryId, date: key, photo: real)
        Task {
            defer {
                if journalReviews[entryId]?.id == review.id { journalReviews[entryId] = nil }
            }
            guard acceptsJournalReview(review) else { return }
            await checkJournalPortrait(image, review: review)
            guard acceptsJournalReview(review) else { return }
            await refineStyleDNA(image, entryId: entryId)
            await readJournalPhoto(image, review: review)
        }
    }

    // MARK: Profile

    func setReminder(_ on: Bool) async -> Bool {
        let center = UNUserNotificationCenter.current()
        center.removePendingNotificationRequests(withIdentifiers: ["sofu.nightly"])
        guard on else {
            state.profile.reminderOn = false
            return true
        }
        let granted = (try? await center.requestAuthorization(options: [.alert, .sound])) ?? false
        guard granted else {
            state.profile.reminderOn = false
            return false
        }
        let content = UNMutableNotificationContent()
        content.title = "今天穿什么"
        content.body = "按今天的天气配好了一身，出门前看一眼。"
        var comps = DateComponents()
        comps.hour = 7
        comps.minute = 30
        let request = UNNotificationRequest(identifier: "sofu.nightly", content: content,
                                            trigger: UNCalendarNotificationTrigger(dateMatching: comps, repeats: true))
        try? await center.add(request)
        state.profile.reminderOn = true
        return true
    }

    // MARK: Files

    static func saveImage(_ image: UIImage, prefix: String) -> String? {
        let name = "\(prefix)-\(UUID().uuidString).jpg"
        // Camera photos are 12–48 MP; 2048 px keeps every stitch and button readable at a tenth of the size.
        guard let data = image.jpeg(maxEdge: 2048, quality: 0.85) else { return nil }
        do {
            try data.write(to: URL.documentsDirectory.appending(path: name), options: .atomic)
            return "file:\(name)"
        } catch {
            return nil
        }
    }

    static func deleteImage(_ ref: String) {
        guard ref.hasPrefix("file:") else { return }
        try? FileManager.default.removeItem(at: URL.documentsDirectory.appending(path: String(ref.dropFirst(5))))
    }

    /// Decodes straight to at most `maxEdge` pixels (ImageIO thumbnail), never the full camera bitmap.
    static func loadImage(_ ref: String) -> UIImage? { loadImage(ref, maxEdge: 2048) }

    /// 8.3: the real photo of the garment (not the drawn flat lay) at 1024 px, so prints, buttons and texture survive.
    static func tryOnPiece(_ item: Item, in ordered: [Item]) -> TryOnGenerator.Piece {
        let ref = item.isPlaceholderImage ? item.flatImg : item.img
        let data = ref.flatMap { loadImage($0, maxEdge: 1024)?.jpeg(maxEdge: 1024, quality: 0.9) }
        return TryOnGenerator.Piece(line: TryOnGenerator.describe(item, in: ordered), image: data)
    }

    static func loadImage(_ ref: String, maxEdge: CGFloat) -> UIImage? {
        if ref.hasPrefix("file:") {
            let url = URL.documentsDirectory.appending(path: String(ref.dropFirst(5)))
            guard let src = CGImageSourceCreateWithURL(url as CFURL, [kCGImageSourceShouldCache: false] as CFDictionary) else { return nil }
            let opts: [CFString: Any] = [
                kCGImageSourceCreateThumbnailFromImageAlways: true,
                kCGImageSourceCreateThumbnailWithTransform: true,
                kCGImageSourceShouldCacheImmediately: true,
                kCGImageSourceThumbnailMaxPixelSize: Int(maxEdge)
            ]
            guard let cg = CGImageSourceCreateThumbnailAtIndex(src, 0, opts as CFDictionary) else { return nil }
            return UIImage(cgImage: cg)
        }
        if ref.hasPrefix("symbol:") { return nil }
        return UIImage(named: ref)
    }
}

extension String {
    func ifEmpty(_ fallback: String) -> String { isEmpty ? fallback : self }
}
