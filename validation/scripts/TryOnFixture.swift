
// Same synthetic Store as the portrait probe. Only the two Store methods and
// direction/cache keys are extracted. No real images, prompts or calibration.
private extension String { var facialHair: String? { nil } }
private extension String {
    var hairLength: String? { nil }
    var undertone: String? { nil }
}
private enum LuckyColor { static func of(_ date: Date) -> String { "雾蓝" } }
private struct AccPack {}
private struct Plan { var source = "inspiration", date = "today", imageStamp = "A"; var occasion: Occasion = .casual; var baseItemIds: [String]; var pack: AccPack? }
private struct Choice { var ids: [String]; var pack: AccPack?; var wear: String? }
private struct Item { var id = "shirt"; var isAccent = false }
private struct StyleDirection: Equatable, Sendable {
    var id = "day", itemIds = ["shirt"], hair = "hair", makeup = "makeup"
}
private typealias Style = DailyStyle
private enum Layering { static func wearOrder(_ items: [Item]) -> [Item] { items } }
private enum TryOnDetail {
    static func text(_ items: [Item], pack: AccPack? = nil) -> String? { nil }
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
    // Key construction is exercised separately by check-adoption.py.
    func items(_ plan: Plan) -> [Item] { plan.baseItemIds.map { Item(id: $0) } }
    func tryOnKey(_ ids: [String], date: String) -> String {
        date + "|v0|adopt:" + (plan?.imageStamp ?? "") + "|" + ids.sorted().joined(separator: ",")
    }
    func items() -> [Item] { (plan?.baseItemIds ?? []).map { Item(id: $0) } }
    var dailyStyle: Style {
        DailyStyler.rules(outfit: items(), occasion: plan?.occasion ?? .casual, profile: state.profile, date: displayDate)
    }
    var genderPrompt: String { "" }
    var itemsById: [String: Item] { ["shirt": Item()] }
    static func tryOnPiece(_ item: Item, in ordered: [Item]) -> String { item.id }
    static func calibrationPieces(_ items: [Item]) -> [Item] { items }
    static func setting(_ occasion: Occasion) -> String { "" }
    func tryOnSetting(key: String, occasion: Occasion) -> String { "" }
    func pruneTryOns() {}
    func run(_ direction: Bool) async {
        if direction { state.curatorConsent = true; await generateDirectionTryOn(StyleDirection()) }
        else { await generateTryOn(items: [Item()], key: "today|v0|shirt", occasion: .commute) }
    }
}

private enum TryOnGenerator {
    static func generate(person: [Data], pieces: [String], style: Style, gender: String, setting: String,
                         actionId: String, styleChoice: String?, facialHair: String?, wearing: String? = nil,
                         details: String?, body: String? = nil, avoid: String? = nil) async throws -> UIImage {
        let ref = String(decoding: person[0], as: UTF8.self)
        await MainActor.run { Service.lastPieces = pieces; Service.lastMakeup = style.makeup; Service.lastAccessory = style.accessory }
        let ok = await Service.pause("generate-" + ref)
        if !ok { throw Imagery.Failure() }
        return UIImage(ref: ref)
    }
}
private enum ColorCalibrator {
    static func calibrateOutfit(_ image: UIImage, pieces: [Item]) async -> UIImage {
        _ = await Service.pause("calibrate-" + image.ref)
        return image
    }
}

@MainActor private enum Service {
    static var writes: [String] = []
    static var lastAccessory = ""
    static var lastMakeup = ""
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

    @Test func sameSceneAccentLookUsesItsOwnAccessoryAdvice() async {
        Service.writes = []
        let store = Store()
        store.state.profile.bodyPhotos = ["A"]
        store.state.plans[store.todayKey] = Plan(baseItemIds: ["plain"])
        let selected = [Item(id: "red-shirt", isAccent: true), Item(id: "trousers"), Item(id: "shoes")]
        let expected = DailyStyler.rules(outfit: selected, occasion: .casual, profile: store.state.profile, date: store.displayDate)
        #expect(expected.accessory != store.dailyStyle.accessory)
        let job = Task {
            await store.generateTryOn(items: selected, key: "preview-red", occasion: .casual, preview: { _ in })
        }
        #expect(await Service.next() == "generate-A")
        #expect(Service.lastAccessory == expected.accessory)
        #expect(Service.lastMakeup == store.dailyStyle.makeup)
        Service.finish("generate-A")
        #expect(await Service.next() == "calibrate-A")
        Service.finish("calibrate-A")
        await job.value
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
    struct SetOfLooks {
        var directions = [StyleDirection()]
        let hairs: [String] = []
    }
    var directionSet: SetOfLooks? = SetOfLooks()
}
private extension Store {
    func generateHairIdea(_ h: String) async { Issue.record("unexpected hair generation") }
}
extension TryOnTests {
    @Test func restoredBatchKeepsExistingAndRetriesOnlyMissing() async throws {
        Service.writes = []
        let store = Store()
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
        let store = Store()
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
