
// Same synthetic Store as the portrait probe. Only the two Store methods and
// direction/cache keys are extracted. No real images, prompts or calibration.
private extension String { var facialHair: String? { nil } }
private extension String {
    var hairLength: String? { nil }
    var undertone: String? { self == "warm" ? "warm" : nil }
}
private enum LuckyColor { static func of(_ date: Date) -> String { "雾蓝" } }
private struct AccPack { var hint = "old gold" }
private struct ScenePlan { var date: String, text: String, place: String? }
private extension State { var futurePlans: [ScenePlan] { [] } }
private struct Plan { var occasionText: String?, trip: ScenePlan?; var source = "inspiration", date = "today", imageStamp = "A"; var occasion: Occasion = .casual; var baseItemIds: [String]; var pack: AccPack? }
private struct Choice { var ids: [String]; var pack: AccPack?; var wear: String? }
private enum Slot { case top, bottom, shoes, acc, bag, outer }
private struct Item {
    var inRecPool = true, userDisliked: Bool? = nil, isOnePiece = false
    var id = "shirt", isAccent = false, name = "shirt", img = "cut"
    var originalImg: String? = "original", flatImg: String? = "previous", slot = Slot.top
}
private struct StyleDirection: Equatable, Sendable {
    var id = "day", itemIds = ["shirt", "pants", "shoe"], hair = "hair", makeup = "makeup"
}
private typealias Style = DailyStyle
private enum Layering { static func wearOrder(_ items: [Item]) -> [Item] { items } }
private enum TryOnDetail {
    static func text(_ items: [Item], pack: AccPack? = nil) -> String? { pack?.hint }
    static func avoid(_ pack: AccPack?) -> String? { nil }
}
private enum ProportionCalculator {
    static func from(_ p: Profile) -> Profile { p }
    static func promptLine(_ p: Profile, height: Int?, weight: Int?, outfit: [Item]) -> String? { nil }
}

private extension Store {
    var choices: [Choice] { [] }
    var displayDate: Date { Date(timeIntervalSince1970: 0) }
    var plan: Plan? { state.plans[todayKey] }
    // Complete synthetic plans here. Real availability and keys run in check-adoption.py.
    func inspirationIssue(_ plan: Plan, pieces: [Item]) -> String? { state.items.contains { !$0.inRecPool && plan.baseItemIds.contains($0.id) } ? "washing" : nil }
    func items(_ plan: Plan) -> [Item] { plan.baseItemIds.map { Item(id: $0) } }
    func tryOnKey(_ ids: [String], date: String) -> String {
        let kind = plan?.source == "inspiration" ? "adopt:" : "daily:"
        return date + "|v0|" + kind + (plan?.imageStamp ?? "") + "|" + ids.sorted().joined(separator: ",")
    }
    func items() -> [Item] { (plan?.baseItemIds ?? []).map { Item(id: $0) } }
    var dailyStyle: Style {
        DailyStyler.rules(outfit: items(), occasion: plan?.occasion ?? .casual, profile: state.profile, date: displayDate)
    }
    var genderPrompt: String { "" }
    var itemsById: [String: Item] { Dictionary(uniqueKeysWithValues: state.items.map { ($0.id, $0) }) }
    static func tryOnPiece(_ item: Item, in ordered: [Item]) -> String { item.id }
    static func calibrationPieces(_ items: [Item]) -> [Item] { items }
    var displayKey: String { todayKey }
    struct City { let name = "fixture" }
    var city: City { City() }
    func pruneTryOns() {}
    func run(_ direction: Bool) async {
        if direction { state.items = Self.directionItems; state.curatorConsent = true; await generateDirectionTryOn(StyleDirection()) }
        else { await generateTryOn(items: [Item()], key: "today|v0|shirt", occasion: .commute) }
    }
}

private enum TryOnGenerator {
    static func generate(person: [Data], pieces: [String], style: Style, gender: String, setting: String,
                         actionId: String, styleChoice: String?, facialHair: String?, wearing: String? = nil,
                         details: String?, body: String? = nil, avoid: String? = nil) async throws -> UIImage {
        let ref = String(decoding: person[0], as: UTF8.self)
        await MainActor.run { Service.lastSetting = setting; Service.lastDetails = details; Service.lastPieces = pieces; Service.lastMakeup = style.makeup; Service.lastAccessory = style.accessory }
        let ok = await Service.pause("generate-" + ref)
        if !ok { throw Imagery.Failure() }
        return UIImage(ref: ref)
    }
}
private extension Imagery {
    static func flatLay(_ data: Data, name: String, isShoe: Bool) async throws -> UIImage {
        let label = String(decoding: data, as: UTF8.self)
        guard await Service.pause("flat-" + label) else { throw Failure() }
        return UIImage(ref: label)
    }
}
private enum ColorCalibrator {
    static func calibrateFlat(_ image: UIImage, reference: UIImage) async -> UIImage {
        _ = await Service.pause("color-" + image.ref)
        return image
    }
    static func calibrateOutfit(_ image: UIImage, pieces: [Item]) async -> UIImage {
        _ = await Service.pause("calibrate-" + image.ref)
        return image
    }
}

@MainActor private enum Service {
    static var flatWrites: [String] = []
    static var writes: [String] = []
    static var lastAccessory = ""
    static var lastSetting = ""
    static var lastMakeup = ""
    static var lastDetails: String?
    static var lastPieces: [String] = []
    static var paused: [String: CheckedContinuation<Bool, Never>] = [:]
    static let events = AsyncStream<String>.makeStream()
    static func pause(_ key: String) async -> Bool {
        await withCheckedContinuation { c in
            paused[key] = c
            events.continuation.yield(key)
        }
    }
    static func next() async -> String {
        var it = events.stream.makeAsyncIterator()
        return await it.next()!
    }
    static func finish(_ key: String, success: Bool = true) {
        paused.removeValue(forKey: key)?.resume(returning: success)
    }
    static func launch(_ store: Store, _ direction: Bool) {
        Task {
            await store.run(direction)
            events.continuation.yield("done")
        }
    }
}

@Suite(.serialized) @MainActor struct TryOnTests {
    @Test func revokedFlatStopsBeforeCalibration() async {
        let store = Store()
        store.state.aiConsent = true
        Service.flatWrites = []
        let job = Task {
            let output = await store.generateFlat(itemId: "shirt", photo: UIImage(ref: "A"))
            Service.events.continuation.yield("finished")
            return output
        }
        #expect(await Service.next() == "flat-A")
        store.state.aiConsent = false
        store.state.aiConsent = true
        #expect(store.generatingTryOns.isEmpty)
        Service.finish("flat-A")
        let event = await Service.next()
        #expect(event == "finished")
        if event == "color-A" { Service.finish(event); _ = await Service.next() }
        #expect(await job.value == nil)
        #expect(Service.flatWrites.isEmpty && store.state.items[0].flatImg == "previous")
    }

    @Test func flatCommitChecksSourceAndPermissionAfterCalibration() async {
        for mode in ["valid", "regrant", "delete", "replace", "rename", "restore", "new-flat"] {
            let store = Store()
            store.state.aiConsent = true
            Service.flatWrites = []
            let task = Task { await store.generateFlat(itemId: "shirt", photo: UIImage(ref: "A")) }
            #expect(await Service.next() == "flat-A")
            Service.finish("flat-A")
            #expect(await Service.next() == "color-A")
            switch mode {
            case "regrant": store.state.aiConsent = false; store.state.aiConsent = true
            case "delete": store.state.items.removeAll()
            case "replace": store.state.items[0].originalImg = "B"
            case "rename": store.state.items[0].name = "jacket"
            case "restore": store.state.items[0].img = "B"; store.state.items[0].img = "cut"
            case "new-flat": store.state.items[0].flatImg = "synced"
            default: break
            }
            let expected = mode == "valid" ? "A" : store.state.items.first?.flatImg
            Service.finish("color-A")
            let output = await task.value
            #expect(output == (mode == "valid" ? "A" : nil))
            #expect(Service.flatWrites == (mode == "valid" ? ["A"] : []), "\(mode)")
            #expect(store.state.items.first?.flatImg == expected, "\(mode)")
            #expect(store.generatingTryOns.isEmpty)
        }
    }

    @Test func oldFlatDoesNotClearNewJob() async {
        let store = Store()
        store.state.aiConsent = true
        Service.flatWrites = []
        let old = Task { await store.generateFlat(itemId: "shirt", photo: UIImage(ref: "A")) }
        #expect(await Service.next() == "flat-A")
        Service.finish("flat-A")
        #expect(await Service.next() == "color-A")
        store.state.items[0].originalImg = "B"
        let new = Task { await store.generateFlat(itemId: "shirt", photo: UIImage(ref: "B")) }
        #expect(await Service.next() == "flat-B")
        Service.finish("color-A")
        #expect(await old.value == nil)
        #expect(store.generatingTryOns.contains("flat#shirt") && Service.flatWrites.isEmpty)
        Service.finish("flat-B")
        #expect(await Service.next() == "color-B")
        Service.finish("color-B")
        #expect(await new.value == "B")
        #expect(Service.flatWrites == ["B"] && store.state.items[0].flatImg == "B")
        #expect(store.generatingTryOns.isEmpty)
    }

    @Test func unreadablePortraitAllowsExplicitHomeAndCalendarRetry() async {
        for future in [false, true] {
            Service.writes = []
            let store = Store()
            store.state.plans[store.todayKey] = Plan(baseItemIds: ["shirt"])
            store.state.profile.bodyPhotos = ["missing", "missing", "missing", "A"]
            let key = future ? "tomorrow|plan|look" : store.tryOnKey(["shirt"], date: store.todayKey)
            let date = future ? store.displayDate : nil
            await store.generateTryOn(items: store.items(), key: key, occasion: .casual, plannedDate: date)
            #expect(store.tryOnFailed.contains(key), "unreadable portrait silently ignored: \(key)")
            #expect(store.generatingTryOns.isEmpty && Service.writes.isEmpty && store.state.tryOns.isEmpty)
            #expect(store.tryOnActionTitle(key) == "检查本人照后重试")
            store.state.profile.bodyPhotos[1] = "A"
            #expect(Service.writes.isEmpty)
            let retry = Task {
                await store.generateTryOn(items: store.items(), key: key, occasion: .casual, plannedDate: date)
            }
            #expect(await Service.next() == "generate-A")
            Service.finish("generate-A")
            #expect(await Service.next() == "calibrate-A")
            Service.finish("calibrate-A")
            await retry.value
            #expect(store.state.tryOns[key] == "A" && Service.writes == ["A"])
            #expect(store.tryOnFailed.isEmpty && store.generatingTryOns.isEmpty)
            #expect(store.plan?.baseItemIds == ["shirt"])
        }
    }

    @Test func adoptedMakeupRespectsCorrectionDuringAnalysis() async {
        let store = Store()
        store.state.profile.bodyPhotos = ["A"]
        let service = store.PortraitAnalyzer
        let (_, analysis) = await service.start { await store.analyzePortrait() }
        store.state.profile.skinTone = "cool"
        service.pending.removeFirst().resume(returning: "warm")
        await analysis.value
        let ids = ["shirt", "pants", "shoe"]
        store.state.plans[store.todayKey] = Plan(baseItemIds: ids)
        let key = store.tryOnKey(ids, date: store.todayKey)
        let job = Task { await store.generateTryOn(items: store.items(), key: key, occasion: .casual) }
        #expect(await Service.next() == "generate-A")
        #expect(Service.lastMakeup.contains("粉调腮红"))
        Service.finish("generate-A", success: false)
        await job.value
        store.state.profile.skinTone = "neutral"
        #expect(store.dailyStyle.makeup.contains("只做底妆"))
        store.state.profile.skinTone = nil
        #expect(store.dailyStyle.makeup.contains("杏色腮红"))
    }

    @Test func adoptedLookNeverBorrowsAnotherDaysDecoration() async {
        for source in ["inspiration", "routine"] {
            let store = Store()
            store.state.profile.bodyPhotos = ["A"]
            let ids = ["shirt", "pants", "shoe", "chain"]
            store.state.plans["prior"] = Plan(source: "routine", date: "prior", baseItemIds: ids, pack: AccPack())
            store.state.plans[store.todayKey] = Plan(source: source, baseItemIds: ids)
            let key = store.tryOnKey(ids, date: store.todayKey)
            let selected = Array(store.items().dropLast()) + [Item(id: "chain", name: "银链", slot: .acc)]
            let job = Task { await store.generateTryOn(items: selected, key: key, occasion: .casual) }
            #expect(await Service.next() == "generate-A")
            #expect(Service.lastPieces == ids)
            if source == "inspiration" { #expect(Service.lastAccessory == "仅使用所选配饰：银链") }
            else { #expect(Service.lastAccessory == store.dailyStyle.accessory) }
            #expect(Service.lastDetails == (source == "inspiration" ? nil : "old gold"))
            Service.finish("generate-A", success: false)
            await job.value
        }
    }

    @Test func editedAdoptedGarmentRejectsLateCalibrationAndAllowsRetry() async {
        Service.writes = []
        let store = Store()
        store.state.profile.bodyPhotos = ["A"]
        store.state.plans[store.todayKey] = Plan(baseItemIds: ["shirt"])
        let old = store.tryOnKey(["shirt"], date: store.todayKey)
        let job = Task { await store.generateTryOn(items: [Item()], key: old, occasion: .casual) }
        #expect(await Service.next() == "generate-A")
        Service.finish("generate-A")
        #expect(await Service.next() == "calibrate-A")
        store.state.plans[store.todayKey]?.imageStamp = "B"
        Service.finish("calibrate-A")
        await job.value
        #expect(store.state.tryOns.isEmpty && Service.writes.isEmpty && store.generatingTryOns.isEmpty)
        let fresh = store.tryOnKey(["shirt"], date: store.todayKey)
        let retry = Task { await store.generateTryOn(items: [Item()], key: fresh, occasion: .casual) }
        #expect(await Service.next() == "generate-A")
        Service.finish("generate-A")
        #expect(await Service.next() == "calibrate-A")
        Service.finish("calibrate-A")
        await retry.value
        #expect(store.state.tryOns[old] == nil && store.state.tryOns[fresh] != nil)
        #expect(Service.writes.count == 1 && store.generatingTryOns.isEmpty)
    }

    @Test func previewBusinessSceneDoesNotInheritCasualMakeup() async {
        Service.writes = []
        let store = Store()
        store.state.profile.bodyPhotos = ["A"]
        store.state.profile.skinTone = "warm"
        store.state.plans[store.todayKey] = Plan(baseItemIds: ["weekend"])
        let items = ["shirt", "trousers", "coat", "shoes", "bag"].map { Item(id: $0) }
        let business = DailyStyler.rules(outfit: items, occasion: .business, profile: store.state.profile, date: store.displayDate)
        #expect(business.makeup != store.dailyStyle.makeup)
        let job = Task {
            await store.generateTryOn(items: items, key: "preview-business", occasion: .business, preview: { _ in })
        }
        #expect(await Service.next() == "generate-A")
        #expect(Service.lastPieces == items.map(\.id))
        #expect(Service.lastMakeup == business.makeup)
        Service.finish("generate-A")
        #expect(await Service.next() == "calibrate-A")
        Service.finish("calibrate-A")
        await job.value
        #expect(store.state.tryOns.isEmpty && Service.writes.isEmpty)
    }

    @Test func formalPreviewUsesOnlyTheMatchingDaysKnownScene() async {
        let store = Store()
        store.state.profile.bodyPhotos = ["A"]
        let ids = ["shirt", "coat", "pants", "flats"]
        store.state.plans["prior"] = Plan(occasionText: "约会", date: "prior", baseItemIds: ids)
        store.state.plans[store.todayKey] = Plan(occasionText: "明天面试", occasion: .interview, baseItemIds: ids)
        let items = store.items()
        let key = store.tryOnKey(ids, date: store.todayKey)
        let home = store.tryOnSetting(key: key, occasion: .interview)
        #expect(home.contains("reception area"))
        for (scene, text, expected) in [(Occasion.interview, "明天面试", home),
                                        (.casual, "明天面试", Store.setting(.casual)),
                                        (.interview, "私人备注", Store.setting(.interview))] {
            store.state.plans[store.todayKey]?.occasionText = text
            let job = Task {
                await store.generateTryOn(items: items, key: "debug-preview-test", occasion: scene, preview: { _ in })
            }
            #expect(await Service.next() == "generate-A")
            #expect(Service.lastSetting == expected)
            #expect(Service.lastPieces == ids)
            #expect(Service.lastMakeup == DailyStyler.rules(outfit: items, occasion: scene, profile: store.state.profile, date: store.displayDate).makeup)
            Service.finish("generate-A", success: false)
            await job.value
        }
        #expect(store.state.tryOns.isEmpty)
    }

    @Test func sameSceneSwapKeepsExactAccessoriesThroughAdoption() async {
        Service.writes = []
        let store = Store()
        store.state.profile.bodyPhotos = ["A"]
        store.state.plans[store.todayKey] = Plan(baseItemIds: ["plain"])
        let shoe = Item(id: "flats", slot: .shoes)
        let selected = [Item(id: "knit", isAccent: true), shoe]
        let ids = selected.map(\.id)
        for phase in ["alternative", "preview", "adopted"] {
            let adopted = phase == "adopted"
            let pieces = phase == "alternative" ? [Item(id: "twin"), shoe, Item(id: "bag", name: "帆布包", slot: .bag)] : selected
            if adopted { store.state.plans[store.todayKey] = Plan(source: "inspiration", baseItemIds: ids) }
            let key = adopted ? store.tryOnKey(ids, date: store.todayKey) : "preview-" + phase
            let job = Task {
                if adopted {
                    await store.generateTryOn(items: pieces, key: key, occasion: .casual)
                } else {
                    await store.generateTryOn(items: pieces, key: key, occasion: .casual, preview: { _ in })
                }
            }
            #expect(await Service.next() == "generate-A")
            #expect(Service.lastPieces == pieces.map(\.id))
            #expect(Service.lastAccessory == (phase == "alternative" ? "仅使用所选配饰：帆布包" : "这套未选配饰，不额外添加"), "\(phase)")
            #expect(Service.lastMakeup == store.dailyStyle.makeup)
            Service.finish("generate-A")
            #expect(await Service.next() == "calibrate-A")
            Service.finish("calibrate-A")
            await job.value
            if !adopted { #expect(store.state.tryOns.isEmpty && Service.writes.isEmpty) }
        }
        Service.writes = []
    }

    @Test func sharedShoesAndSameNamesKeepEachPreviewsSelectedAccessories() async {
        Service.writes = []
        let store = Store()
        store.state.profile.bodyPhotos = ["A"]
        let shared = [Item(id: "coat", slot: .outer), Item(id: "pants", slot: .bottom),
                      Item(id: "locked", slot: .shoes)]
        for accessory in [Item(id: "watch", name: "腕表", slot: .acc),
                          Item(id: "tote", name: "帆布包", slot: .bag)] {
            let pieces = [Item(id: "top-" + accessory.id, name: "衬衫")] + shared + [accessory]
            let job = Task {
                await store.generateTryOn(items: pieces, key: "preview-" + accessory.id,
                                          occasion: .casual, preview: { _ in })
            }
            #expect(await Service.next() == "generate-A")
            #expect(Service.lastPieces == pieces.map(\.id))
            #expect(Service.lastAccessory == "仅使用所选配饰：" + accessory.name)
            Service.finish("generate-A")
            #expect(await Service.next() == "calibrate-A")
            Service.finish("calibrate-A")
            await job.value
        }
        #expect(store.state.tryOns.isEmpty && Service.writes.isEmpty)
    }

    @Test func previewUsesExactPiecesAndDoesNotSave() async {
        Service.writes = []
        let store = Store()
        store.state.profile.bodyPhotos = ["A"]
        var preview: String?
        let job = Task {
            await store.generateTryOn(items: [Item(), Item(id: "trousers"), Item(id: "flats")],
                                      key: "debug-preview", occasion: .commute,
                                      preview: { preview = $0.ref })
        }
        #expect(await Service.next() == "generate-A")
        #expect(Service.lastPieces == ["shirt", "trousers", "flats"])
        Service.finish("generate-A")
        #expect(await Service.next() == "calibrate-A")
        Service.finish("calibrate-A")
        await job.value
        #expect(preview == "A")
        #expect(Service.writes.isEmpty)
        #expect(store.state.tryOns.isEmpty)
        #expect(store.generatingTryOns.isEmpty)
    }

    @Test func cancelledAndFailedPreviewsReleaseLoadingForExplicitRetry() async {
        Service.writes = []
        let store = Store()
        store.state.profile.bodyPhotos = ["A"]
        var received: [String] = []
        for step in ["cancel", "fail", "retry"] {
            let job = Task {
                await store.generateTryOn(items: [Item()], key: "trial", occasion: .commute,
                                          preview: { received.append($0.ref) })
            }
            #expect(await Service.next() == "generate-A")
            if step == "cancel" { job.cancel() }
            Service.finish("generate-A", success: step != "fail")
            if step == "retry" {
                #expect(await Service.next() == "calibrate-A")
                Service.finish("calibrate-A")
            }
            await job.value
            #expect(received == (step == "retry" ? ["A"] : []))
            #expect(store.generatingTryOns.isEmpty && store.tryOnFailed.isEmpty)
            #expect(Service.writes.isEmpty && store.state.tryOns.isEmpty)
        }
    }

    @Test func previewDropsImageAfterConsentRevocation() async {
        Service.writes = []
        let store = Store()
        store.state.profile.bodyPhotos = ["A"]
        var preview: String?
        let job = Task {
            await store.generateTryOn(items: [Item()], key: "debug-preview", occasion: .commute,
                                      preview: { preview = $0.ref })
        }
        #expect(await Service.next() == "generate-A")
        Service.finish("generate-A")
        #expect(await Service.next() == "calibrate-A")
        store.setPortraitConsent(false)
        Service.finish("calibrate-A")
        await job.value
        #expect(preview == nil)
        #expect(Service.writes.isEmpty)
        #expect(store.state.tryOns.isEmpty)
    }

    @Test func revokeDuringCalibration() async {
        for direction in [false, true] {
            Service.writes = []
            let store = Store()
            store.state.profile.bodyPhotos = ["A"]
            Service.launch(store, direction)
            #expect(await Service.next() == "generate-A")
            Service.finish("generate-A")
            #expect(await Service.next() == "calibrate-A")
            store.setPortraitConsent(false)
            Service.finish("calibrate-A")
            #expect(await Service.next() == "done")
            #expect(Service.writes.isEmpty)
            #expect(store.state.tryOns.isEmpty)
        }
    }

    @Test func lateFailureCannotFlagReplacement() async {
        for direction in [false, true] {
            let store = Store()
            store.state.profile.bodyPhotos = ["A"]
            Service.launch(store, direction)
            #expect(await Service.next() == "generate-A")
            store.setPortraitConsent(false)
            store.setPortraitConsent(true)
            store.state.profile.bodyPhotos = ["B"]
            Service.finish("generate-A", success: false)
            #expect(await Service.next() == "done")
            #expect(store.tryOnFailed.isEmpty)
        }
    }

    @Test func sameKeyReplacementOwnsLoadingAndCache() async throws {
        for direction in [false, true] {
            Service.writes = []
            let store = Store()
            store.state.profile.bodyPhotos = ["A"]
            store.generatingTryOns.insert("unrelated")
            Service.launch(store, direction)
            #expect(await Service.next() == "generate-A")
            let (_, text) = await store.PortraitAnalyzer.start {
                await store.setBodyPhotos([UIImage(ref: "B")])
            }
            store.state.profile.portraitVersion = 0 // deliberately reuse A's key
            Service.launch(store, direction)
            try #require(await Service.next() == "generate-B")
            Service.finish("generate-A")
            try #require(await Service.next() == "done")
            #expect(store.generatingTryOns.count == 2)
            Service.finish("generate-B")
            try #require(await Service.next() == "calibrate-B")
            Service.finish("calibrate-B")
            #expect(await Service.next() == "done")
            #expect(store.generatingTryOns == ["unrelated"])
            #expect(Service.writes == ["B"])
            #expect(Array(store.state.tryOns.values) == ["B"])
            Service.launch(store, direction)
            #expect(await Service.next() == "done")
            store.PortraitAnalyzer.pending.removeFirst().resume(returning: "text")
            await text.value
        }
    }

    @Test func changedSnapshotDuringCalibration() async {
        for direction in [false, true] {
            Service.writes = []
            let store = Store()
            store.state.profile.bodyPhotos = ["A"]
            Service.launch(store, direction)
            #expect(await Service.next() == "generate-A")
            Service.finish("generate-A")
            #expect(await Service.next() == "calibrate-A")
            store.state.profile.bodyPhotos = ["B"]
            Service.finish("calibrate-A")
            #expect(await Service.next() == "done")
            #expect(Service.writes.isEmpty)
            #expect(store.state.tryOns.isEmpty)
        }
    }
}

private extension Store {
    static var tryOnDirectory: URL { FileManager.default.temporaryDirectory }
}

extension TryOnTests {
    @Test func missingCloudImageAllowsManualRetryAndProtectsRestoration() async throws {
        Service.writes = []
        let store = Store()
        store.state.profile.bodyPhotos = ["A"]
        let key = "today|v0|shirt"
        let file = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let ref = "file:" + file.lastPathComponent
        store.state.tryOns["yesterday|v0|shirt"] = ref
        store.state.tryOns[key] = ref
        #expect(store.reusableTryOn(for: key) == nil)
        Service.launch(store, false)
        let started = await Service.next()
        try #require(started == "generate-A")
        Service.finish(started)
        #expect(await Service.next() == "calibrate-A")
        try Data([1]).write(to: file)
        defer { try? FileManager.default.removeItem(at: file) }
        Service.finish("calibrate-A")
        #expect(await Service.next() == "done")
        #expect(Service.writes.isEmpty && store.state.tryOns[key] == ref)
        #expect(store.reusableTryOn(for: key) == ref)
        try FileManager.default.removeItem(at: file)
        Service.launch(store, false)
        #expect(await Service.next() == "generate-A")
        Service.finish("generate-A")
        #expect(await Service.next() == "calibrate-A")
        Service.finish("calibrate-A")
        #expect(await Service.next() == "done")
        #expect(Service.writes == ["A"] && store.state.tryOns[key] == "A")
        #expect(store.state.tryOns["yesterday|v0|shirt"] == ref)
    }
}

private struct DirectionFixture {
    struct Refresh { var lastOffered = "" }; var refresh = Refresh()
    struct SetOfLooks {
        var date = "today"
        var directions = [StyleDirection()]
        var hairs: [HairIdea] = []
    }
    var direction: Pick?
    struct Pick { var direction: StyleDirection; var started = "" }
    var directionSet: SetOfLooks? = SetOfLooks()
}
extension TryOnTests {
    @Test func restoredBatchKeepsExistingAndRetriesOnlyMissing() async throws {
        Service.writes = []
        let store = Store(); store.state.items = Store.directionItems
        store.state.profile.bodyPhotos = ["A"]
        store.state.curatorConsent = true
        let ready = StyleDirection(id: "ready")
        let missing = StyleDirection()
        store.v8.directionSet?.directions = [ready, missing]
        let file = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try Data([1]).write(to: file)
        defer { try? FileManager.default.removeItem(at: file) }
        let ref = "file:" + file.lastPathComponent
        store.state.tryOns[store.directionKey(ready)] = ref
        let key = store.directionKey(missing)
        store.state.tryOns[key] = ref + "-absent"
        Task {
            await store.drawDirectionImages()
            Service.events.continuation.yield("batch-done")
        }
        try #require(await Service.next() == "generate-A")
        Service.finish("generate-A")
        #expect(await Service.next() == "calibrate-A")
        Service.finish("calibrate-A")
        #expect(await Service.next() == "batch-done")
        #expect(store.state.tryOns[store.directionKey(ready)] == ref)
        #expect(store.state.tryOns[key] == "A" && Service.writes == ["A"])
    }
}
extension TryOnTests {
    @Test func singleRetryRejectsReplacedDirectionAndRestoredOriginal() async throws {
        Service.writes = []
        let store = Store(); store.state.items = Store.directionItems
        store.state.profile.bodyPhotos = ["A"]
        let look = StyleDirection()
        let other = StyleDirection(id: "other")
        store.v8.directionSet?.directions = [look, other]
        let file = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: file) }
        let ref = "file:" + file.lastPathComponent
        let key = store.directionKey(look)
        store.state.tryOns[key] = ref
        store.state.curatorConsent = false
        await store.generateDirectionTryOn(look)
        #expect(Service.paused.isEmpty)
        store.state.curatorConsent = true
        for restore in [false, true] {
            store.v8.directionSet?.directions = [look, other]
            let task = Task { await store.generateDirectionTryOn(look) }
            #expect(await Service.next() == "generate-A")
            await store.generateDirectionTryOn(look)
            Service.finish("generate-A")
            #expect(await Service.next() == "calibrate-A")
            if restore { try Data([1]).write(to: file) }
            else { store.v8.directionSet?.directions = [other] }
            Service.finish("calibrate-A")
            await task.value
            #expect(store.generatingTryOns.isEmpty && store.tryOnFailed.isEmpty)
            #expect(store.state.tryOns == [key: ref] && Service.writes.isEmpty)
        }
        #expect(store.availableTryOn(key) == ref)
    }
}

private struct HairIdea: Equatable, Sendable {
    var id = "h1", name = "短发", barber = "齐耳"
}
private extension Imagery {
    static func closeup(person: [Data], kind: String, text: String) async throws -> UIImage {
        #expect(kind == "hair" && text == "短发：齐耳")
        let ref = String(decoding: person[0], as: UTF8.self)
        guard await Service.pause("hair-" + ref) else { throw Failure() }
        return UIImage(ref: ref)
    }
}
private extension Store {
    func startHair(_ idea: HairIdea) {
        Task {
            await generateHairIdea(idea)
            Service.events.continuation.yield("hair-done")
        }
    }
}
extension TryOnTests {
    @Test func missingHairFileAndRecoveryDuringRetry() async throws {
        let s = Store(), h = HairIdea()
        s.state.curatorConsent = true
        s.state.profile.bodyPhotos = ["A"]
        s.v8.directionSet?.hairs = [h]
        let key = s.hairIdeaKey(h)
        let file = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: file) }
        let ref = "file:" + file.lastPathComponent
        s.state.closeups[key] = ref
        s.startHair(h)
        try #require(await Service.next() == "hair-A")
        try Data([1]).write(to: file)
        Service.finish("hair-A")
        #expect(await Service.next() == "hair-done")
        #expect(s.state.closeups[key] == ref)
        s.startHair(h)
        #expect(await Service.next() == "hair-done")
        try FileManager.default.removeItem(at: file)
        s.startHair(h)
        try #require(await Service.next() == "hair-A")
        Service.finish("hair-A")
        #expect(await Service.next() == "hair-done")
        #expect(s.state.closeups[key] == "A")
    }

    @Test func retiredHairResultsCannotWrite() async throws {
        for change in ["photo", "consent", "curator", "direction", "removed", "late-error"] {
            let s = Store(), h = HairIdea()
            s.state.curatorConsent = true
            s.state.profile.bodyPhotos = ["A"]
            s.v8.directionSet?.hairs = [h]
            s.startHair(h)
            try #require(await Service.next() == "hair-A")
            switch change {
            case "photo": s.state.profile.bodyPhotos = ["B"]
            case "consent": s.setPortraitConsent(false); s.setPortraitConsent(true); s.state.profile.bodyPhotos = ["A"]
            case "curator": s.state.curatorConsent = false; s.state.curatorConsent = true
            case "direction": s.v8.direction = .init(direction: StyleDirection())
            default: s.v8.directionSet = nil
            }
            Service.finish("hair-A", success: change != "late-error")
            #expect(await Service.next() == "hair-done")
            #expect(s.state.closeups.isEmpty && s.tryOnFailed.isEmpty && s.generatingTryOns.isEmpty, "stale: \(change)")
        }
    }
}

extension TryOnTests {
    @Test func futureRequestFenceChecksServiceCalibrationAndErrors() async throws {
        for phase in ["service", "calibration", "failure", "current"] {
            Service.writes = []
            let store = Store()
            store.state.profile.bodyPhotos = ["A"]
            let key = "tomorrow|plan|v0|input:fixture|shirt"
            let task = Task {
                await store.generateTryOn(items: [Item()], key: key, occasion: .commute,
                                          stillCurrent: { store.state.plans.isEmpty })
                Service.events.continuation.yield("returned")
            }
            try #require(await Service.next() == "generate-A")
            if phase == "service" || phase == "failure" {
                store.state.plans["changed"] = Plan(baseItemIds: ["other"])
            }
            Service.finish("generate-A", success: phase != "failure")
            if phase == "calibration" || phase == "current" {
                try #require(await Service.next() == "calibrate-A")
                if phase == "calibration" { store.state.plans["changed"] = Plan(baseItemIds: ["other"]) }
                Service.finish("calibrate-A")
            }
            try #require(await Service.next() == "returned")
            await task.value
            #expect(store.tryOnFailed.isEmpty && store.generatingTryOns.isEmpty)
            #expect(Service.writes == (phase == "current" ? ["A"] : []))
            #expect(store.state.tryOns[key] == (phase == "current" ? "A" : nil))
        }
    }
}

extension TryOnTests {
    @Test func dailyEditsRetireDelayedImagesAndErrors() async throws {
        for phase in ["service", "calibration", "failure", "valid"] {
            Service.writes = []
            let s = Store()
            s.state.profile.bodyPhotos = ["A"]
            s.state.plans[s.todayKey] = Plan(source: "routine", baseItemIds: ["shirt"])
            let key = s.tryOnKey(["shirt"], date: s.todayKey)
            let job = Task {
                await s.generateTryOn(items: [Item()], key: key, occasion: .casual)
                Service.events.continuation.yield("returned")
            }
            try #require(await Service.next() == "generate-A")
            if phase == "service" || phase == "failure" { s.state.plans[s.todayKey]?.imageStamp = "B" }
            Service.finish("generate-A", success: phase != "failure")
            if phase == "calibration" || phase == "valid" {
                try #require(await Service.next() == "calibrate-A")
                if phase == "calibration" { s.state.plans[s.todayKey]?.baseItemIds = ["other"] }
                Service.finish("calibrate-A")
            }
            try #require(await Service.next() == "returned")
            await job.value
            #expect(s.generatingTryOns.isEmpty && s.tryOnFailed.isEmpty)
            #expect(Service.writes == (phase == "valid" ? ["A"] : []))
            #expect(s.state.tryOns[key] == (phase == "valid" ? "A" : nil))
        }
    }
}

extension TryOnTests {
    @Test func calendarTripUsesPlannedSceneAndActualGarments() async throws {
        let store = Store()
        store.state.profile.bodyPhotos = ["A"]
        store.state.profile.skinTone = "warm"
        store.state.plans[store.todayKey] = Plan(baseItemIds: ["weekend"])
        let outfit = [Item(id: "red-shirt", isAccent: true), Item(id: "trousers"), Item(id: "shoes")]
        let day = Date(timeIntervalSince1970: 86400)
        let expected = DailyStyler.rules(outfit: outfit, occasion: .business, profile: store.state.profile, date: day)
        let key = "1970-01-02|plan|v0|planned:true:fixture|red-shirt,shoes,trousers"
        let job = Task {
            await store.generateTryOn(items: outfit, key: key, occasion: .business, plannedDate: day, stillCurrent: { true })
        }
        try #require(await Service.next() == "generate-A")
        #expect(Service.lastPieces == outfit.map(\.id))
        #expect(Service.lastMakeup == expected.makeup)
        #expect(Service.lastAccessory == expected.accessory)
        Service.finish("generate-A")
        try #require(await Service.next() == "calibrate-A")
        Service.finish("calibrate-A")
        await job.value
        #expect(store.state.tryOns[key] == "A")
    }
}
private enum DateKey { static func string(_ date: Date) -> String { "earlier" } }
private typealias ChosenDirection = DirectionFixture.Pick
private extension Store {
    var today: Date { Date(timeIntervalSince1970: 0) }
    static var directionItems: [Item] { [Item(), Item(id: "pants", slot: .bottom), Item(id: "shoe", slot: .shoes)] }
    func acceptStyleChoice(_ text: String) {}
}
extension TryOnTests {
    @Test func directionRequiresCurrentClothes() async {
        let store = Store()
        store.state.profile.bodyPhotos = ["A"]
        store.state.curatorConsent = true
        let d = StyleDirection()
        for change in ["deleted", "laundry", "category"] {
            store.state.items = Store.directionItems
            switch change {
            case "deleted": store.state.items.removeLast()
            case "laundry": store.state.items[1].inRecPool = false
            default: store.state.items[1].slot = .bag
            }
            _ = store.chooseDirection(d, hair: nil)
            #expect(store.needsNewDirections)
            await store.generateDirectionTryOn(d)
            #expect(Service.paused.isEmpty)
            #expect(store.v8.direction == nil, "accepted \(change)")
        }
        store.state.items = Store.directionItems
        _ = store.chooseDirection(d, hair: nil)
        #expect(store.v8.direction?.direction == d)
        #expect(!store.needsNewDirections)
    }
}

extension TryOnTests {
    @Test(arguments: [false, true]) func restoredShoeDoesNotReviveOldFailure(calendar: Bool) async throws {
        let s = Store()
        s.state.profile.bodyPhotos = ["A"]
        s.state.items = [Item(), Item(id: "shoe", slot: .shoes)]
        let ids = ["shirt", "shoe"]
        s.state.plans[s.todayKey] = Plan(baseItemIds: ids)
        let key = calendar ? "tomorrow|plan|v0|planned:false:test|shirt,shoe" : s.tryOnKey(ids, date: s.todayKey)
        let old = Task { await s.generateTryOn(items: s.state.items, key: key, occasion: .casual, stillCurrent: { s.state.items[1].inRecPool }) }
        try #require(await Service.next() == "generate-A")
        s.state.items[1].inRecPool = false
        s.state.items[1].inRecPool = true
        let ready = !s.generatingTryOns.contains(key)
        let retry = ready ? s.beginTryOn(key) : nil
        Service.finish("generate-A", success: false)
        await old.value
        #expect(ready)
        if let retry { #expect(s.isCurrentTryOn(retry, key: key) && s.generatingTryOns.contains(key)) }
        #expect(!s.tryOnFailed.contains(key))
    }
}
