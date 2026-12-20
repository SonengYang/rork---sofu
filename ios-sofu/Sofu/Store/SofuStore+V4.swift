import SwiftUI
import UIKit

/// 4.0: days ahead, 360°, close-ups, flat lays, the portrait, milestones, notes, export.
extension SofuStore {
    // MARK: Weather by day

    private static func cityName(_ raw: String) -> String {
        let name = raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return name.hasSuffix("市") ? String(name.dropLast()) : name
    }

    func weather(on key: String, matching place: String = "") -> City? {
        let current = state.liveCity ?? state.forecast.first { $0.forDate == todayKey }
        let expected = place.isEmpty ? current.map { Self.cityName($0.name) } : Self.cityName(place)
        func matches(_ city: City) -> Bool {
            guard city.forDate == key, !city.isUnknown else { return false }
            let name = Self.cityName(city.name)
            return !name.isEmpty && (expected == nil || name == expected)
        }
        return state.forecast.first(where: { matches($0) }) ?? current.flatMap { matches($0) ? $0 : nil }
    }

    // MARK: Days ahead

    func futurePlan(on key: String) -> FuturePlan? {
        state.futurePlans.first { $0.date == key }
    }

    /// Read the adopted daily plan in place. Calendar records take precedence.
    func journalInspiration(on key: String) -> DayPlan? {
        guard let plan = state.plans[key], plan.date == key,
              plan.source == "inspiration", plan.picked == true, !plan.worn,
              futurePlan(on: key) == nil, journalEntry(key) == nil,
              !state.logs.contains(where: { $0.date == key }) else { return nil }
        return plan
    }

    func journalInspirationContents(_ plan: DayPlan) -> (pieces: [Item], issue: String?) {
        let pieces = items(plan)
        if let issue = inspirationIssue(plan, pieces: pieces) { return ([], issue) }
        return (pieces, nil)
    }

    /// A day the user wrote down. Two outfits from the wardrobe right away, no credits.
    func addFuturePlan(date: Date, text: String, tag: String?) async {
        let key = DateKey.string(date)
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        var occasion = OccasionBook.recognise(trimmed + (tag ?? ""))?.occasion ?? Self.occasion(forTag: tag)
        // A tag-only plan is local. Unparsed free text may specify another city.
        var place: String? = trimmed.isEmpty ? "" : nil
        if state.curatorConsent == true, !trimmed.isEmpty, let intent = try? await TripPlanner.parse(trimmed) {
            occasion = Occasion(rawValue: intent.occasion) ?? occasion
            place = intent.place.trimmingCharacters(in: .whitespacesAndNewlines)
        }
        let weather = await scheduleWeather(on: date, place: place)
        var plan = FuturePlan(id: UUID().uuidString, date: key, text: trimmed.isEmpty ? (tag ?? "") : trimmed,
                              occasion: occasion, tag: tag)
        plan.outfits = outfits(for: occasion, weather: weather, date: date, count: 2)
        plan.tryOns = plan.outfits.map { _ in nil }
        plan.weatherLine = weather.isUnknown ? "未确认当天当地预报，未按天气筛选。出发前请核对气温和降雨。" : "\(weather.name) · \(weather.low)–\(weather.high)° \(weather.sky)"
        state.futurePlans.removeAll { $0.date == key }
        state.futurePlans.append(plan)
        state.futurePlans.sort { $0.date < $1.date }
        await tuneFuturePlans()
    }

    private func scheduleWeather(on date: Date, place: String?) async -> City {
        guard let place else { return .unknown }
        let key = DateKey.string(date)
        let requested = Self.cityName(place)
        if !place.isEmpty {
            guard !requested.isEmpty else { return .unknown }
            if let there = await WeatherService.forecast(place: place, date: date),
               there.forDate == key, Self.cityName(there.name) == requested, !there.isUnknown {
                return there
            }
        }
        // Only fall back to a forecast that independently matches the request.
        // Re-read the local source after the destination lookup may have suspended.
        return weather(on: key, matching: place) ?? .unknown
    }

    static func occasion(forTag tag: String?) -> Occasion {
        switch tag {
        case "见客户": .client
        case "约会": .date
        case "聚会", "出游", "运动": .party
        default: .commute
        }
    }

    func outfits(for occasion: Occasion, weather: City, date: Date, count: Int) -> [[String]] {
        let st = Stylist(items: state.items, logs: state.logs, city: weather, date: date, taste: effectiveTaste, profile: state.profile)
        var seen: [[String]] = []
        var result: [[String]] = []
        for _ in 0..<count {
            let ids = st.recommend(occasion, excluding: seen).itemIds
            guard !ids.isEmpty else { break }
            let sig = Stylist.signature(ids, items: itemsById)
            if seen.contains(sig) { break }
            seen.append(sig)
            result.append(ids)
        }
        return result
    }

    /// 10.0 固化：出行计划前晚不再重排、不再自动画图。
    func tuneFuturePlans() async {
        return
    }

    func futurePieces(_ fp: FuturePlan, index: Int) -> [Item]? {
        guard fp.outfits.indices.contains(index) else { return nil }
        let ids = fp.outfits[index]
        let map = itemsById
        let skip = Set(v11.skipped[fp.date] ?? [])
        let known = ids.compactMap { map[$0] }
        let pieces = known.filter { Self.usable($0, skip: skip) }
        // The legacy stylist can intentionally omit shoes. Once an ID is
        // missing we cannot infer its slot, so require a complete remaining look.
        guard Set(ids).count == ids.count,
              known.allSatisfy({ $0.slot == .bag || $0.slot == .acc || Self.usable($0, skip: skip) }),
              Self.completeInspiration(pieces) || (known.count == ids.count
                  && pieces.contains { $0.slot == .top }
                  && pieces.contains { $0.slot == .bottom || ($0.slot == .top && $0.isOnePiece) }) else { return nil }
        return pieces
    }

    func futureSelectionIssue(_ fp: FuturePlan, index: Int) -> String? {
        guard fp.date > todayKey else { return "安排日期已到，请回到首页查看当天搭配。" }
        let plan = state.plans[fp.date]
        guard plan?.worn != true, !state.logs.contains(where: { $0.date == fp.date }) else {
            return "这天已有穿着记录，已保留原搭配。"
        }
        guard let pieces = futurePieces(fp, index: index) else {
            return "这套搭配有必要单品缺失或不可用，请重新选一套。"
        }
        if let plan, plan.source == "inspiration", plan.picked == true {
            let ids = pieces.map(\.id)
            let selected = Set(ids)
            guard fp.date == displayKey, plan.date == fp.date, Self.completeInspiration(pieces),
                  plan.lockedItemId.map({ selected.contains($0) }) ?? true,
                  plan.favoriteItemId.map({ selected.contains($0) }) ?? true,
                  plan.rejected?.contains(where: { $0.sorted() == ids.sorted() }) != true else {
                return "日期、单品或锁定条件已变化，已保留原搭配。"
            }
        }
        return nil
    }

    func drawFutureTryOn(_ preview: FuturePlan, index: Int, expectedKey: String) async {
        guard availableTryOn(expectedKey) == nil,
              let plan = state.futurePlans.first(where: { $0.id == preview.id }), plan.matchesPreview(preview),
              let plannedDate = DateKey.date(plan.date), futureSelectionIssue(plan, index: index) == nil,
              let items = futurePieces(plan, index: index),
              futureTryOnKey(plan, pieces: items) == expectedKey else { return }
        func currentIndex() -> Int? {
            guard tryOnReady, let i = state.futurePlans.firstIndex(where: { $0.id == plan.id }) else { return nil }
            let live = state.futurePlans[i]
            guard live.date == plan.date, live.outfits.indices.contains(index),
                  live.outfits[index] == plan.outfits[index],
                  futureSelectionIssue(live, index: index) == nil,
                  let current = futurePieces(live, index: index),
                  futureTryOnKey(live, pieces: current) == expectedKey else { return nil }
            return i
        }
        await generateTryOn(items: items, key: expectedKey, occasion: plan.occasion,
                            plannedDate: plannedDate, stillCurrent: { currentIndex() != nil })
        guard let i = currentIndex(), let ref = availableTryOn(expectedKey) else { return }
        while state.futurePlans[i].tryOns.count <= index { state.futurePlans[i].tryOns.append(nil) }
        state.futurePlans[i].tryOns[index] = ref
    }

    func futureTryOnKey(_ plan: FuturePlan, pieces: [Item]) -> String {
        let stamp = tryOnInputStamp(pieces, occasion: plan.occasion, text: plan.text)
        // Earlier calendar images could carry today's grooming. Include the
        // exact accent signal consumed by DailyStyler in the corrected key.
        let accent = pieces.contains { $0.isAccent }
        return "\(plan.date)|plan|v\(state.profile.portraitVersion)|planned:\(accent):\(stamp)|\(pieces.map(\.id).sorted().joined(separator: ","))"
    }

    func chooseFuture(_ preview: FuturePlan, index: Int, expected: DayPlan?, displayed: [Item]) -> String? {
        guard let i = state.futurePlans.firstIndex(where: { $0.id == preview.id }),
              state.futurePlans[i].outfits.indices.contains(index) else { return "安排已变化，请重新选择。" }
        let fp = state.futurePlans[i]
        let key = fp.date
        guard fp.matchesPreview(preview), state.plans[key] == expected else { return "安排或首页计划已变化，请重新选择。" }
        if let issue = futureSelectionIssue(fp, index: index) { return issue }
        guard let pieces = futurePieces(fp, index: index),
              Self.matchesDisplayedPieces(pieces, displayed) else { return "单品已变化，请重新确认。" }
        // Only this live tap establishes that the calendar choice is newer.
        if var plan = state.plans[key], plan.source == "inspiration", plan.picked == true {
            let ids = pieces.map(\.id)
            plan.occasion = fp.occasion
            plan.occasionText = fp.text
            plan.intent = nil
            plan.baseItemIds = ids
            plan.overrides = [:]
            plan.pack = nil
            plan.gapAdvice = nil
            plan.styleRelaxed = nil
            state.curations[curationKey(plan)] = nil
            state.plans[key] = plan
        }
        state.futurePlans[i].chosen = index
        return nil
    }

    func deleteFuturePlan(_ id: String) {
        state.futurePlans.removeAll { $0.id == id }
    }

    /// The chosen outfit of a planned day becomes that day's plan when it arrives.
    func applyChosenFuturePlan() {
        let key = todayKey
        guard let fp = futurePlan(on: key), !state.logs.contains(where: { $0.date == key }),
              state.plans[key]?.worn != true else { return }
        // A persisted index has no timestamp. Never replay it (or the implicit
        // first suggestion) over an adoption; chooseFuture handles new taps.
        guard let pieces = futurePieces(fp, index: fp.chosen ?? 0) else { return }
        let ids = pieces.map(\.id)
        if let current = state.plans[key] {
            guard current.date == key, current.overrides.isEmpty, current.source != "swap",
                  current.lockedItemId == nil, current.favoriteItemId == nil else { return }
            if current.picked == true && (fp.chosen == nil || current.source != nil) { return }
            // A calendar selection is identified by the usable outfit and occasion, not its caption.
            if current.occasion == fp.occasion, current.baseItemIds == ids {
                if fp.chosen != nil && current.picked != true { state.plans[key]?.picked = true }
                return
            }
        }
        var plan = DayPlan(date: key, occasion: fp.occasion, occasionText: fp.text,
                           baseItemIds: ids, makeupId: Copywriter.suggestedLook(for: fp.occasion))
        // Only a confirmed calendar choice is settled. The implicit first look remains a suggestion.
        if fp.chosen != nil { plan.picked = true }
        state.plans[key] = plan
    }

    // MARK: 360°

    var spinKey: String? {
        let outfit = items()
        guard !outfit.isEmpty else { return nil }
        return tryOnKey(outfit.map(\.id))
    }

    func spinImage(_ key: String, angleIndex: Int) -> UIImage? {
        if angleIndex == 0 { return tryOnImage(key) }
        guard let refs = state.spins[key], angleIndex < refs.count, !refs[angleIndex].isEmpty else { return nil }
        return Self.loadImage(refs[angleIndex])
    }

    func generateSpin(_ key: String, angleIndex: Int) async {
        guard angleIndex > 0, angleIndex < Imagery.angles.count, spinImage(key, angleIndex: angleIndex) == nil,
              let front = tryOnImage(key)?.jpeg(maxEdge: 896) else { return }
        let busy = "\(key)#\(angleIndex)"
        guard !generatingTryOns.contains(busy) else { return }
        generatingTryOns.insert(busy)
        tryOnFailed.remove(busy)
        defer { generatingTryOns.remove(busy) }
        let outfit = items()
        let pieces = outfit.compactMap { Self.loadImage($0.shownImg)?.jpeg(maxEdge: 512, quality: 0.72) }
        let deg = Imagery.angles[angleIndex]
        let showsBack = deg >= 90 && deg <= 270
        let backs = showsBack ? outfit.compactMap { $0.backImg.flatMap(Self.loadImage)?.jpeg(maxEdge: 512, quality: 0.72) } : []
        let names = outfit.map { "\($0.styleName ?? $0.name)（\($0.color)）" }.joined(separator: "、")
        do {
            let img = try await Imagery.spin(front: front, pieces: pieces, backs: backs, names: names, deg: deg)
            let fixed = await ColorCalibrator.calibrateOutfit(img, pieces: Self.calibrationPieces(outfit))
            guard let ref = Self.saveImage(fixed, prefix: "spin") else { return }
            var refs = state.spins[key] ?? []
            // 旧数据的角度数组可能比现在短，先补齐再写，防下标越界崩溃。
            if refs.count < Imagery.angles.count {
                refs += Array(repeating: "", count: Imagery.angles.count - refs.count)
            }
            refs[angleIndex] = ref
            state.spins[key] = refs
        } catch {
            tryOnFailed.insert(busy)
            #if DEBUG
            print("spin_failed \(error.localizedDescription)")
            #endif
        }
    }

    // MARK: Makeup / hair close-ups

    /// 8.0: keyed by what the close-up shows, so the same hair or makeup reuses its picture on any day.
    func closeupKey(_ kind: String) -> String {
        let text = kind == "hair" ? dailyStyle.hair : dailyStyle.makeup
        return "cu|\(kind)|v\(state.profile.portraitVersion)|\(Self.stableHash(Self.normalized(text)))"
    }

    func closeup(_ kind: String) -> UIImage? {
        state.closeups[closeupKey(kind)].flatMap(Self.loadImage)
    }

    func generateCloseup(_ kind: String) async {
        let key = closeupKey(kind)
        guard tryOnReady, state.closeups[key] == nil, !generatingTryOns.contains(key) else { return }
        let person = state.profile.bodyPhotos.prefix(3).compactMap { Self.loadImage($0)?.jpeg(maxEdge: 896) }
        guard !person.isEmpty else { return }
        generatingTryOns.insert(key)
        tryOnFailed.remove(key)
        defer { generatingTryOns.remove(key) }
        let text = kind == "hair" ? dailyStyle.hair : dailyStyle.makeup
        do {
            let img = try await Imagery.closeup(person: Array(person), kind: kind, text: text)
            if let ref = Self.saveImage(img, prefix: "close") { state.closeups[key] = ref }
        } catch {
            tryOnFailed.insert(key)
        }
    }

    // 7.2: a hairstyle / grooming preview from a suggestion, drawn before the user commits.
    func stylePreviewKey(_ text: String) -> String {
        "\(displayKey)|pre|v\(state.profile.portraitVersion)|\(Self.stableHash(text))"
    }

    func stylePreview(_ text: String) -> UIImage? {
        state.closeups[stylePreviewKey(text)].flatMap(Self.loadImage)
    }

    func generateStylePreview(_ text: String) async {
        let key = stylePreviewKey(text)
        guard tryOnReady, state.closeups[key] == nil, !generatingTryOns.contains(key) else { return }
        let person = state.profile.bodyPhotos.prefix(3).compactMap { Self.loadImage($0)?.jpeg(maxEdge: 896) }
        guard !person.isEmpty else { return }
        generatingTryOns.insert(key)
        tryOnFailed.remove(key)
        defer { generatingTryOns.remove(key) }
        do {
            let img = try await Imagery.closeup(person: Array(person), kind: "hair", text: text)
            if let ref = Self.saveImage(img, prefix: "close") { state.closeups[key] = ref }
        } catch {
            tryOnFailed.insert(key)
        }
    }

    /// "以后按这个造型": keeps the look and redraws the day's try-on with it.
    func acceptStyleChoice(_ text: String) {
        guard !text.isEmpty, state.profile.styleChoice != text else { return }
        state.profile.styleChoice = text
        state.profile.portraitVersion += 1
        Task { await autoTryOnIfNeeded() }
    }

    // MARK: Flat lays

    var generatingFlats: Set<String> { generatingTryOns.filter { $0.hasPrefix("flat#") } }

    /// Draws the flat lay in the background; replaces the cut-out when ready.
    @discardableResult
    func generateFlat(itemId: String, photo: UIImage) async -> String? {
        guard state.aiConsent == true, !Task.isCancelled, let item = itemsById[itemId],
              flatJobs[itemId] == nil, let data = photo.jpeg(maxEdge: 1024) else { return nil }
        let busy = "flat#" + itemId
        let id = UUID(), source = FlatSource(item)
        flatJobs[itemId] = (id, source)
        generatingTryOns.insert(busy)
        defer {
            if flatJobs[itemId]?.id == id {
                flatJobs[itemId] = nil
                generatingTryOns.remove(busy)
            }
        }
        func current() -> Bool {
            !Task.isCancelled && state.aiConsent == true && flatJobs[itemId]?.id == id
                && itemsById[itemId].map(FlatSource.init) == source
        }
        do {
            let img = try await Imagery.flatLay(data, name: source.name, isShoe: source.slot == .shoes)
            guard current() else { return nil }
            let fixed = await ColorCalibrator.calibrateFlat(img, reference: photo)
            guard current(), let i = state.items.firstIndex(where: { $0.id == itemId }),
                  let ref = Self.saveImage(fixed, prefix: "flat") else { return nil }
            state.items[i].flatImg = ref
            return ref
        } catch {
            #if DEBUG
            if current() { print("flat_failed \(error.localizedDescription)") }
            #endif
            return nil
        }
    }

    /// 8.3: shoes drawn before the one-shoe rule are redrawn once as a single shoe in side profile.
    /// One at a time, in the background; finished ids are remembered so a relaunch picks up where it stopped.
    func redoShoeFlatsIfNeeded() async {
        let doneKey = "sofu.shoeFlats.v84"
        guard state.aiConsent == true, !UserDefaults.standard.bool(forKey: doneKey) else { return }
        var done = Set(UserDefaults.standard.stringArray(forKey: doneKey + ".ids") ?? [])
        let shoes = state.items.filter { $0.owned && $0.slot == .shoes && $0.flatImg != nil && !done.contains($0.id) }
        for shoe in shoes {
            guard state.aiConsent == true, let live = itemsById[shoe.id], live.owned,
                  FlatSource(live) == FlatSource(shoe) else { return }
            let source = shoe.originalImg ?? (shoe.isPlaceholderImage ? nil : shoe.img)
            guard let photo = source.flatMap({ Self.loadImage($0, maxEdge: 1024) }) else {
                done.insert(shoe.id)
                continue
            }
            let old = shoe.flatImg
            guard let now = await generateFlat(itemId: shoe.id, photo: photo),
                  now != old, itemsById[shoe.id]?.flatImg == now else { return } // failed or offline: retry next launch
            if let old { Self.deleteImage(old) }
            done.insert(shoe.id)
            UserDefaults.standard.set(Array(done), forKey: doneKey + ".ids")
        }
        UserDefaults.standard.set(true, forKey: doneKey)
    }

    /// Optional photo of the garment's back, used for side and back views.
    func setBackPhoto(itemId: String, image: UIImage) {
        guard let i = state.items.firstIndex(where: { $0.id == itemId }),
              let ref = Self.saveImage(image, prefix: "back") else { return }
        if let old = state.items[i].backImg { Self.deleteImage(old) }
        state.items[i].backImg = ref
    }

    func updateItem(_ item: Item) {
        guard let i = state.items.firstIndex(where: { $0.id == item.id }) else { return }
        var item = item
        if item.brand != state.items[i].brand {
            item.brand = BrandNames.canonical(item.brand, known: state.items.filter { $0.id != item.id }.compactMap(\.brand))
        }
        state.items[i] = item
        ensurePlan()
    }

    // MARK: Portrait images

    // Detach the old pair from the current profile without deleting historical files.
    func retirePortraitDrawings() {
        retireTryOnJobs()
        portraitDrawingID = nil
        state.profile.portraitFace = nil
        state.profile.portraitBody = nil
        state.profile.portraitDate = nil
        state.profile.faceStamp = nil
        state.profile.bodyStamp = nil
    }

    func regeneratePortrait() async {
        guard tryOnReady, !drawingPortrait else { return }
        let refs = Array(state.profile.bodyPhotos.prefix(4))
        let inputs = refs.compactMap { ref in
            Self.loadImage(ref)?.jpeg(maxEdge: 896).map { (ref, $0) }
        }
        let person = inputs.map { $0.1 }
        let sources = inputs.map { $0.0 }
        guard !person.isEmpty else { return }
        let id = UUID()
        portraitDrawingID = id
        defer { if portraitDrawingID == id { portraitDrawingID = nil } }
        async let face = drawPortrait(person, sources: sources, body: false, id: id, refs: refs)
        async let body = drawPortrait(person, sources: sources, body: true, id: id, refs: refs)
        let (savedFace, savedBody) = await (face, body)
        if savedFace && savedBody && canSavePortrait(id, refs: refs) {
            state.profile.portraitDate = todayKey
        }
    }

    private func canSavePortrait(_ id: UUID, refs: [String]) -> Bool {
        portraitDrawingID == id && state.portraitConsent == true &&
            state.profile.bodyPhotos.prefix(4).elementsEqual(refs)
    }

    private func drawPortrait(_ person: [Data], sources: [String], body: Bool, id: UUID, refs: [String]) async -> Bool {
        guard canSavePortrait(id, refs: refs),
              let image = try? await Imagery.portrait(person: person, body: body),
              canSavePortrait(id, refs: refs),
              let ref = Self.saveImage(image, prefix: body ? "pbody" : "pface") else { return false }
        let old = body ? state.profile.portraitBody : state.profile.portraitFace
        let stamp = Profile.PortraitStamp(day: todayKey, output: ref, sources: sources, requestedSources: refs)
        if body {
            state.profile.portraitBody = ref
            state.profile.bodyStamp = stamp
        } else {
            state.profile.portraitFace = ref
            state.profile.faceStamp = stamp
        }
        if let old, old != state.profile.portraitFace, old != state.profile.portraitBody {
            Self.deleteImage(old)
        }
        return true
    }

    func deletePortraitAndPhotos() {
        portraitDrawingID = nil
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
        setPortraitConsent(false)
    }

    // MARK: Wear stats

    /// 9.0: one pass over the logs per state change instead of one per piece per redraw.
    private var wearStats: [String: (count: Int, last: String)] {
        memo("wearStats") {
            var out: [String: (count: Int, last: String)] = [:]
            for log in state.logs {
                for id in Set(log.itemIds) {
                    let old = out[id]
                    out[id] = ((old?.count ?? 0) + 1, max(old?.last ?? "", log.date))
                }
            }
            return out
        }
    }

    func timesWorn(_ id: String) -> Int { wearStats[id]?.count ?? 0 }

    func lastWorn(_ id: String) -> String? { wearStats[id]?.last }

    /// Outfits from the wardrobe that use this piece.
    func outfitsWith(_ item: Item, limit: Int = 3) -> [(name: String, items: [Item])] {
        var pool = owned.filter { $0.id != item.id && $0.slot != item.slot }
        if item.isOnePiece { pool.removeAll { $0.slot == .bottom } }
        var piece = item
        piece.minTemp = -30; piece.maxTemp = 45
        pool.append(piece)
        let map = Dictionary(pool.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        let st = Stylist(items: pool, logs: [], city: city, date: today, taste: effectiveTaste, profile: state.profile)
        var seen: [[String]] = []
        var result: [(String, [Item])] = []
        for o in [Occasion.commute, .date, .client, .party] {
            let ids = st.recommend(o, excluding: seen).itemIds
            guard ids.contains(item.id) else { continue }
            let sig = Stylist.signature(ids, items: map)
            guard !seen.contains(sig) else { continue }
            seen.append(sig)
            let others = ids.compactMap { map[$0] }.filter { $0.id != item.id }
            let name = others.prefix(2).map(\.colorName).joined(separator: " + ")
            let total = st.breakdown(ids.compactMap { map[$0] }, occasion: o).total
            let level = DimensionScore.level(total / 100)
            result.append(("\(o.rawValue) · \(level)\n\(item.colorName) + \(name)", ids.compactMap { map[$0] }))
            if result.count >= limit { break }
        }
        return result.map { (name: $0.0, items: $0.1) }
    }

    /// What one piece can do in this wardrobe: how many outfits pass, how many score high,
    /// which colours it pairs best with and which occasions suit it. Weather is ignored on purpose.
    func potential(of item: Item) -> ItemPotential {
        let others = owned.filter { $0.id != item.id }
        func pick(_ slot: Slot, _ cap: Int) -> [Item] {
            others.filter { $0.slot == slot }
                .sorted { a, b in
                    let da = abs(a.formality - item.formality), db = abs(b.formality - item.formality)
                    return da != db ? da < db : a.id < b.id
                }
                .prefix(cap).map { $0 }
        }
        let tops: [Item] = item.slot == .top ? [item] : pick(.top, 8)
        let bottoms: [Item] = item.slot == .bottom ? [item] : pick(.bottom, 8)
        let outers: [Item?] = item.slot == .outer ? [item] : [nil] + pick(.outer, 4).map { $0 }
        let shoeList = item.slot == .shoes ? [item] : pick(.shoes, 4)
        let shoes: [Item?] = shoeList.isEmpty ? [nil] : shoeList.map { $0 }
        let extra: [Item] = (item.slot == .acc || item.slot == .bag) ? [item] : []

        let rule = OccasionBook.rule(item.formality >= 5 ? .business : item.formality == 4 ? .client : .commute)
        let st = stylist
        let scorer = st.makeScorer(rule)
        var scored: [(items: [Item], score: OutfitScore)] = []
        for top in tops {
            let bs: [Item?] = top.isOnePiece ? [nil] : bottoms.map { $0 }
            for b in bs {
                if !top.isOnePiece && b == nil { continue }
                if top.isOnePiece && item.slot == .bottom { continue }
                for o in outers {
                    for s in shoes {
                        var outfit = [top]
                        if let b { outfit.append(b) }
                        if let o { outfit.append(o) }
                        if let s { outfit.append(s) }
                        outfit += extra
                        let sc = scorer.score(outfit)
                        if sc.veto == nil { scored.append((outfit, sc)) }
                    }
                }
            }
        }
        scored.sort { $0.score.total > $1.score.total }
        let strong = scored.filter { $0.score.total >= 78 }

        // Colours that show up most in its best outfits.
        var tally: [String: (hex: String, weight: Double)] = [:]
        for (rank, o) in (strong.isEmpty ? Array(scored.prefix(8)) : strong).enumerated() {
            let w = 1 / Double(rank + 1).squareRoot()
            for p in o.items where p.id != item.id && p.slot != .acc && !p.colorName.isEmpty {
                tally[p.colorName, default: (p.color, 0)].weight += w
            }
        }
        let colours = tally.sorted { $0.value.weight > $1.value.weight }.prefix(3).map { (name: $0.key, hex: $0.value.hex) }

        // Occasions: the best few outfits judged under each occasion.
        var occasions: [(Occasion, Double)] = []
        for occ in [Occasion.commute, .date, .party, .client, .business] {
            let sc = st.makeScorer(OccasionBook.rule(occ))
            let best = scored.prefix(6).compactMap { o -> Double? in
                let s = sc.score(o.items)
                return s.veto == nil ? s.total : nil
            }.max() ?? 0
            if best >= 72 { occasions.append((occ, best)) }
        }
        occasions.sort { $0.1 > $1.1 }

        return ItemPotential(valid: scored.count, strong: strong.count,
                             best: scored.first.map { Int($0.score.total.rounded()) },
                             colours: colours.map { ItemPotential.Swatch(name: $0.name, hex: $0.hex) },
                             occasions: occasions.prefix(2).map(\.0.rawValue))
    }

    func combinations(for item: Item) -> Int {
        let o = owned
        let tops = o.filter { $0.slot == .top }.count
        let bottoms = o.filter { $0.slot == .bottom }.count
        let shoes = max(1, o.filter { $0.slot == .shoes }.count)
        switch item.slot {
        case .top: return item.isOnePiece ? shoes : max(0, bottoms) * shoes
        case .bottom: return tops * shoes
        case .shoes: return tops * max(1, bottoms)
        default: return tops * max(1, bottoms)
        }
    }

    // MARK: Notes ("今天读一点")

    var todayTip: Tip {
        if let id = state.tipsSeen[todayKey], let t = TipLibrary.tip(id) { return t }
        return TipLibrary.pick(for: items(), seen: Set(state.tipsSeen.values), date: today)
    }

    func markTipShown() {
        guard state.tipsSeen[todayKey] == nil else { return }
        state.tipsSeen[todayKey] = todayTip.id
    }

    /// Three more notes for the small cards, not yet shown.
    var moreTips: [Tip] {
        let seen = Set(state.tipsSeen.values).union([todayTip.id])
        let cats = ["叠穿", "比例", "面料", "场合", "季节", "跳色"]
        let day = Calendar.current.ordinality(of: .day, in: .era, for: today) ?? 0
        return (0..<3).compactMap { i in
            let cat = cats[(day + i) % cats.count]
            let pool = TipLibrary.all.filter { $0.category == cat && !seen.contains($0.id) }
            return pool.isEmpty ? nil : pool[(day / cats.count + i) % pool.count]
        }
    }

    // MARK: Day notes

    func setComfort(_ key: String, _ value: String?) {
        var n = state.dayNotes[key] ?? DayNote()
        n.comfort = value
        state.dayNotes[key] = n
    }

    func setPlace(_ key: String, _ value: String) {
        var n = state.dayNotes[key] ?? DayNote()
        n.place = value
        state.dayNotes[key] = n
    }

    func journalEntry(_ key: String) -> JournalEntry? { state.journal.first { $0.date == key } }

    // MARK: Journey & milestones

    var daysTogether: Int {
        guard let first = state.firstUse.flatMap(DateKey.date) else { return 1 }
        return (Calendar.current.dateComponents([.day], from: first, to: today).day ?? 0) + 1
    }

    var recordedDays: Set<String> {
        Set(state.logs.map(\.date)).union(state.journal.map(\.date))
    }

    var streak: Int {
        let days = recordedDays
        var n = 0
        var d = today
        if !days.contains(DateKey.string(d)) { d = DateKey.add(-1, to: d) }
        while days.contains(DateKey.string(d)) {
            n += 1
            d = DateKey.add(-1, to: d)
        }
        return n
    }

    /// Colours worn for the first time after the first week.
    var newColors: [String] {
        let sorted = state.logs.sorted { $0.date < $1.date }
        guard let start = state.firstUse else { return [] }
        let weekLater = DateKey.date(start).map { DateKey.string(DateKey.add(7, to: $0)) } ?? start
        let map = itemsById
        var seen = Set<String>()
        var fresh: [String] = []
        for log in sorted {
            for id in log.itemIds {
                guard let c = map[id]?.colorName, !seen.contains(c) else { continue }
                seen.insert(c)
                if log.date >= weekLater { fresh.append(c) }
            }
        }
        return fresh
    }

    struct Milestone: Identifiable {
        let id: String
        let title: String
        let line: String
        let reached: Bool
    }

    var milestoneList: [Milestone] {
        let worn = Set(state.logs.flatMap(\.itemIds))
        let ownedIds = owned.map(\.id)
        let maxWear = ownedIds.map { timesWorn($0) }.max() ?? 0
        let s = streak
        let best = max(s, state.milestones.contains { $0.id == "streak100" } ? 100 : s)
        return [
            Milestone(id: "first", title: "第一件衣服", line: "衣橱有了第一件", reached: !owned.isEmpty),
            Milestone(id: "streak7", title: "连续 7 天", line: "连着记录了一周", reached: best >= 7 || done("streak7")),
            Milestone(id: "streak30", title: "连续 30 天", line: "连着记录了一个月", reached: best >= 30 || done("streak30")),
            Milestone(id: "streak100", title: "连续 100 天", line: "连着记录了一百天", reached: best >= 100 || done("streak100")),
            Milestone(id: "newcolor", title: "第一次穿新颜色", line: newColors.first.map { "第一次穿了\($0)" } ?? "试一种没穿过的颜色", reached: !newColors.isEmpty),
            Milestone(id: "allworn", title: "每件都穿过", line: "衣橱里每一件都上过身", reached: ownedIds.count >= 5 && ownedIds.allSatisfy(worn.contains)),
            Milestone(id: "fifty", title: "一件穿满 50 次", line: "有一件衣服陪你穿了 50 次", reached: maxWear >= 50),
        ]
    }

    private func done(_ id: String) -> Bool { state.milestones.contains { $0.id == id } }

    /// Marks the first newly reached milestone as waiting to be shown.
    func checkMilestones() {
        guard state.onboarded, state.pendingMilestone == nil else { return }
        if let m = milestoneList.first(where: { $0.reached && !done($0.id) }) {
            state.pendingMilestone = m.id
        }
    }

    func keepMilestone(_ id: String, note: String) {
        state.milestones.removeAll { $0.id == id }
        let trimmed = note.trimmingCharacters(in: .whitespacesAndNewlines)
        state.milestones.append(MilestoneEntry(id: id, date: todayKey, note: trimmed.isEmpty ? nil : trimmed))
        state.pendingMilestone = nil
    }

    var nextMilestone: Milestone? { milestoneList.first { !$0.reached } }

    // MARK: Year recap

    var showsRecapEntry: Bool {
        let c = Calendar.current
        return c.component(.month, from: .now) == 12 && c.component(.day, from: .now) >= 15 || !state.recaps.isEmpty
    }

    func recap(year: Int) -> YearRecap {
        if year < Calendar.current.component(.year, from: .now), let saved = state.recaps[year] { return saved }
        let prefix = "\(year)-"
        let logs = state.logs.filter { $0.date.hasPrefix(prefix) }
        let days = Set(logs.map(\.date)).union(state.journal.filter { $0.date.hasPrefix(prefix) }.map(\.date)).count
        var counts: [String: Int] = [:]
        for l in logs { for id in l.itemIds { counts[id, default: 0] += 1 } }
        let map = itemsById
        let top = counts.max { $0.value < $1.value }
        var hexes: [String] = []
        var seen = Set<String>()
        for l in logs.sorted(by: { $0.date < $1.date }) {
            for id in l.itemIds {
                if let i = map[id], !seen.contains(i.colorName) {
                    seen.insert(i.colorName)
                    hexes.append(i.color)
                }
            }
        }
        let r = YearRecap(year: year, days: days, items: owned.count, firstColors: newColors,
                          colorHexes: Array(hexes.prefix(12)), topItemId: top?.key, topItemName: top.flatMap { map[$0.key]?.name },
                          topItemImg: top.flatMap { map[$0.key]?.shownImg }, topItemCount: top?.value ?? 0,
                          milestones: state.milestones.filter { $0.date.hasPrefix(prefix) }
                              .compactMap { m in milestoneList.first { $0.id == m.id }?.title })
        return r
    }

    func keepRecap(_ r: YearRecap) {
        if state.recaps[r.year] != r { state.recaps[r.year] = r }
    }

    // MARK: Data

    func exportData() -> URL? {
        let enc = JSONEncoder()
        enc.outputFormatting = [.prettyPrinted, .sortedKeys]
        guard let data = try? enc.encode(state) else { return nil }
        let url = URL.temporaryDirectory.appending(path: "索服-数据-\(todayKey).json")
        try? data.write(to: url, options: .atomic)
        return url
    }

    /// Clears wear records, journal, notes and plans. Clothes and the portrait stay.
    func clearRecords() {
        state.journal.forEach { e in
            Self.deleteImage(e.img)
            e.toonImg.map(Self.deleteImage)
        }
        state.journal = []
        state.logs = []
        state.dayNotes = [:]
        state.futurePlans = []
        state.milestones = []
        state.recaps = [:]
        state.tipsSeen = [:]
        state.pendingMilestone = nil
        state.plans = [:]
        ensurePlan()
    }
}

/// What one wardrobe piece can do; shown on its detail page.
struct ItemPotential: Equatable {
    struct Swatch: Equatable, Hashable {
        var name: String
        var hex: String
    }
    var valid: Int
    var strong: Int
    var best: Int?
    var colours: [Swatch]
    var occasions: [String]
}
