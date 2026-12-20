import Foundation
import Testing

// Only synthetic labels cross this boundary. No photo or service access.
private struct UIImage {
    let ref: String
    func jpeg(maxEdge: Int) -> Data? { Data(ref.utf8) }
}
private typealias PortraitInfo = String
private struct Profile {
    var gender = "female", hairLength: String?, skinTone: String?
    var bodyPhotos: [String] = []
    var portraitInfo: PortraitInfo?
    var portraitVersion = 0
    var portraitFace, portraitBody, portraitDate: String?
    // PORTRAIT_RESULTS
    var styleChoice: String?
    var height, weight: Int?
    var faceShapeManual = "方脸"
}
private struct State {
    struct Entry { let id = "entry", date = "day", img = "journal" }
    var journal = [Entry()]
    var items = [Item()]
    var personalization = true
    var plans: [String: Plan] = [:]
    var profile = Profile()
    var portraitConsent: Bool? = true, journalConsent: Bool? = true
    var aiConsent, curatorConsent, photoConsent: Bool?
    var pendingPortraitPhoto, pendingPortrait, styleDNA: String?
    var likePhotos: [String]?
    var tryOns: [String: String] = [:], closeups: [String: String] = [:]
    var spins: [String: [String]] = [:]
}

@MainActor private final class Store {
    var state = State()
    var v8 = DirectionFixture()
    var todayKey: String { "today" }
    var tryOnReady: Bool { state.portraitConsent == true && !state.profile.bodyPhotos.isEmpty }
    static var writes: [String] = []
    static var saved: AsyncStream<String>.Continuation?
    var likePhotos: [String] { [] }
    func clearV8Portrait() {}
    func analyzeStyleDNA() async {}
    static func deleteImage(_ ref: String) {}
    static func saveImage(_ image: UIImage, prefix: String) -> String? {
        if prefix == "flat" { Service.flatWrites.append(image.ref); return image.ref }
        if prefix == "tryon" { Service.writes.append(image.ref); return image.ref }
        if prefix == "body" { return image.ref }
        writes.append(prefix + ":" + image.ref)
        saved?.yield(prefix)
        return image.ref == "fail-write" ? nil : image.ref
    }
    static func loadImage(_ ref: String) -> UIImage? { ref == "missing" ? nil : UIImage(ref: ref) }
    let PortraitAnalyzer = ControlledAnalyzer()
    func startJournal() async {
        let review = beginJournalReview(entryId: "entry", date: "day", photo: "journal")
        await checkJournalPortrait(UIImage(ref: "journal"), review: review)
    }
    // STORE_METHODS
}

@MainActor private final class ControlledAnalyzer {
    var pending: [CheckedContinuation<String, Error>] = []
    var started: CheckedContinuation<Bool, Never>?
    struct Check {
        let info: String
        let changed = true, samePerson = true
    }
    func check(_ data: Data, against: String) async throws -> Check {
        Check(info: try await analyze([data]))
    }
    func analyze(_ photos: [Data]) async throws -> String {
        try await withCheckedThrowingContinuation { continuation in
            pending.append(continuation)
            signal(true)
        }
    }
    func signal(_ sent: Bool) {
        started?.resume(returning: sent)
        started = nil
    }
    // Wait for either a suspended service call or an early return, never a timer.
    func start(_ operation: @escaping @MainActor () async -> Void) async -> (Bool, Task<Void, Never>) {
        var task: Task<Void, Never>!
        let sent = await withCheckedContinuation { continuation in
            started = continuation
            task = Task { await operation(); self.signal(false) }
        }
        return (sent, task)
    }
}

@MainActor struct PortraitTextTests {
    @Test func replacementOwnsBusyState() async {
        let store = Store(), a = UIImage(ref: "A"), b = UIImage(ref: "B")
        let service = store.PortraitAnalyzer
        let (_, first) = await service.start { await store.setBodyPhotos([a]) }
        let (sent, second) = await service.start { await store.setBodyPhotos([b]) }
        #expect(sent)
        service.pending.removeFirst().resume(returning: "obsolete")
        await first.value
        #expect(store.state.profile.portraitInfo == nil)
        #expect(store.analyzingPortrait)
        if sent { service.pending.removeFirst().resume(returning: "current") }
        await second.value
        #expect(store.state.profile.portraitInfo == "current")
        #expect(!store.analyzingPortrait)
    }

    @Test func removalOrRevocationRetiresText() async {
        for revoke in [true, false] {
            let store = Store()
            store.state.profile.bodyPhotos = ["A"]
            store.state.profile.portraitInfo = "old"
            let service = store.PortraitAnalyzer
            let (_, task) = await service.start { await store.analyzePortrait() }
            if revoke { store.setPortraitConsent(false) } else { store.removeBodyPhoto("A") }
            #expect(!store.analyzingPortrait)
            #expect(store.state.profile.portraitInfo == nil)
            service.pending.removeFirst().resume(returning: "obsolete")
            await task.value
            #expect(store.state.profile.portraitInfo == nil)
            #expect(store.state.profile.faceShapeManual == "方脸")
        }
    }

    @Test func newerResultSurvivesLateOldCompletion() async {
        let store = Store()
        let service = store.PortraitAnalyzer
        store.state.profile.bodyPhotos = ["A"]
        store.state.profile.portraitInfo = "previous"
        let (_, a) = await service.start { await store.analyzePortrait() }
        let (sent, b) = await service.start { await store.addBodyPhotos([UIImage(ref: "B")]) }
        #expect(sent)
        #expect(store.state.profile.portraitInfo == nil)
        if sent { service.pending.removeLast().resume(returning: "current") }
        await b.value
        service.pending.removeFirst().resume(returning: "obsolete")
        await a.value
        #expect(store.state.profile.portraitInfo == "current")
    }

    @Test func duplicateAndFailedRefreshKeepValidObservation() async {
        struct Failure: Error {}
        let store = Store()
        store.state.profile.bodyPhotos = ["A"]
        store.state.profile.portraitInfo = "valid"
        let service = store.PortraitAnalyzer
        let (_, first) = await service.start { await store.analyzePortrait() }
        let (sent, duplicate) = await service.start { await store.analyzePortrait() }
        #expect(!sent)
        if sent { service.pending.removeLast().resume(returning: "duplicate") }
        await duplicate.value
        service.pending.removeFirst().resume(throwing: Failure())
        await first.value
        #expect(store.state.profile.portraitInfo == "valid")
        #expect(!store.analyzingPortrait)
        let (_, next) = await service.start { await store.analyzePortrait() }
        store.state.profile.portraitVersion += 1 // accepted style only
        service.pending.removeFirst().resume(returning: "updated")
        await next.value
        #expect(store.state.profile.portraitInfo == "updated")
    }

    @Test func staleJournalCheckCannotRestorePendingText() async {
        let store = Store()
        store.state.profile.bodyPhotos = ["A"]
        store.state.profile.portraitInfo = "current"
        let service = store.PortraitAnalyzer
        let (_, task) = await service.start { await store.startJournal() }
        store.setPortraitConsent(false)
        service.pending.removeFirst().resume(returning: "obsolete")
        await task.value
        #expect(store.state.pendingPortrait == nil)
        #expect(store.state.pendingPortraitPhoto == nil)
    }
}

@MainActor private enum Imagery {
    struct Failure: Error {}
    static var pending: [String: CheckedContinuation<UIImage, Error>] = [:]
    static var events: AsyncStream<String>.Continuation?
    nonisolated static func portrait(person: [Data], body: Bool) async throws -> UIImage {
        try await suspended(person: person, body: body)
    }
    private static func suspended(person: [Data], body: Bool) async throws -> UIImage {
        let key = String(decoding: person[0], as: UTF8.self) + (body ? "-body" : "-face")
        return try await withCheckedThrowingContinuation { c in
            pending[key] = c
            events?.yield(key)
        }
    }

    // Both calls suspended, or a rejected request returned without calling either.
    static func start(_ store: Store) async -> Task<Void, Never>? {
        let (stream, continuation) = AsyncStream<String>.makeStream()
        events = continuation
        defer { events = nil }
        let task = Task {
            await store.regeneratePortrait()
            continuation.finish()
        }
        var it = stream.makeAsyncIterator()
        guard await it.next() != nil, await it.next() != nil else { return nil }
        return task
    }

    static func finish(_ key: String, _ value: String? = nil) {
        if value == "fail-service" { pending.removeValue(forKey: key)?.resume(throwing: Failure()) }
        else { pending.removeValue(forKey: key)?.resume(returning: UIImage(ref: value ?? key)) }
    }
}

@Suite(.serialized) @MainActor struct PortraitDrawingTests {
    private func fixture() -> Store {
        Store.writes = []
        let store = Store()
        store.state.profile.bodyPhotos = ["A"]
        store.state.profile.portraitFace = "legacy-face"
        store.state.profile.portraitBody = "legacy-body"
        store.state.profile.portraitDate = "old"
        return store
    }

    @Test func revokedDeletedOrReplacedCannotSave() async {
        for action in ["revoke", "delete", "remove", "replace"] {
            let store = fixture()
            let task = await Imagery.start(store)
            switch action {
            case "revoke": store.setPortraitConsent(false)
            case "delete": store.deletePortraitAndPhotos()
            case "remove": store.removeBodyPhoto("A")
            default:
                store.state.pendingPortrait = "B-info"
                store.state.pendingPortraitPhoto = "B"
                store.acceptPendingPortrait()
            }
            #expect(store.state.profile.portraitFace == nil)
            Imagery.finish("A-body")
            Imagery.finish("A-face")
            await task?.value
            #expect(Store.writes.isEmpty)
            #expect(store.state.profile.portraitFace == nil && store.state.profile.portraitBody == nil)
            #expect(store.state.profile.portraitDate == nil)
        }
    }

    @Test func partialFailureKeepsValidOtherSideAndDate() async {
        let store = fixture()
        store.state.profile.bodyPhotos.append("missing")
        store.state.profile.bodyStamp = .init(day: "old", output: "legacy-body", sources: ["A"])
        let task = await Imagery.start(store)
        Imagery.finish("A-body", "fail-write")
        Imagery.finish("A-face")
        await task?.value
        #expect(store.state.profile.portraitFace == "A-face")
        #expect(store.state.profile.faceStamp?.day == "today")
        #expect(store.state.profile.faceStamp?.sourceIDs == ["asset:A"])
        #expect(store.state.profile.bodyStamp?.day == "old")
        #expect(store.state.profile.portraitBody == "legacy-body")
        #expect(store.state.profile.portraitDate == "old")
    }

    @Test func replacementStartsDuringTextAndOwnsBothWrites() async throws {
        let store = fixture()
        let old = try #require(await Imagery.start(store))
        let (_, text) = await store.PortraitAnalyzer.start {
            await store.setBodyPhotos([UIImage(ref: "B")])
        }
        #expect(store.state.profile.portraitBody == nil && !store.drawingPortrait)
        let next = try #require(await Imagery.start(store))
        let duplicate = await Imagery.start(store)
        #expect(duplicate == nil)
        Imagery.finish("A-face")
        Imagery.finish("A-body")
        await old.value
        #expect(store.drawingPortrait && Store.writes.isEmpty)
        store.state.profile.portraitVersion += 1
        Imagery.finish("B-body")
        Imagery.finish("B-face")
        await next.value
        #expect(store.state.profile.portraitFace == "B-face")
        #expect(store.state.profile.portraitBody == "B-body")
        #expect(store.state.profile.portraitDate == "today")
        #expect(store.state.profile.faceStamp?.sourceIDs == ["asset:B"])
        #expect(store.state.profile.bodyStamp?.sourceIDs == ["asset:B"])
        #expect(!store.drawingPortrait)
        store.PortraitAnalyzer.pending.removeFirst().resume(returning: "B")
        await text.value
    }

    @Test func faceServiceFailurePreservesLegacyFace() async throws {
        let store = fixture()
        let task = try #require(await Imagery.start(store))
        Imagery.finish("A-body")
        Imagery.finish("A-face", "fail-service")
        await task.value
        #expect(store.state.profile.portraitFace == "legacy-face")
        #expect(store.state.profile.portraitBody == "A-body")
        #expect(store.state.profile.portraitDate == "old")
        #expect(Store.writes == ["pbody:A-body"])
        #expect(store.state.profile.bodyStamp?.day == "today")
        #expect(store.state.profile.faceStamp == nil)
    }

    @Test func revokeBetweenIndependentWrites() async throws {
        let store = fixture()
        let task = try #require(await Imagery.start(store))
        let (stream, continuation) = AsyncStream<String>.makeStream()
        Store.saved = continuation
        defer { Store.saved = nil }
        Imagery.finish("A-face")
        var it = stream.makeAsyncIterator()
        _ = await it.next()
        #expect(store.state.profile.portraitFace == "A-face")
        #expect(store.state.profile.portraitBody == "legacy-body")
        #expect(store.state.profile.portraitDate == "old")
        store.setPortraitConsent(false)
        #expect(store.state.profile.faceStamp == nil && store.state.profile.bodyStamp == nil)
        store.setPortraitConsent(true)
        store.state.profile.bodyPhotos = ["A"] // Same refs cannot revive a revoked request.
        Imagery.finish("A-body")
        await task.value
        #expect(Store.writes == ["pface:A-face"])
        #expect(store.state.profile.portraitFace == nil && store.state.profile.portraitBody == nil)
        #expect(store.state.profile.portraitDate == nil)
    }
}
