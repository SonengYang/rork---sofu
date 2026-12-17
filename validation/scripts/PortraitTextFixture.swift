import Foundation
import Testing

// Only synthetic labels cross this boundary. No photo or service access.
private struct UIImage {
    let ref: String
    func jpeg(maxEdge: Int) -> Data? { Data(ref.utf8) }
}
private typealias PortraitInfo = String
private struct Profile {
    var bodyPhotos: [String] = []
    var portraitInfo: PortraitInfo?
    var portraitVersion = 0
    var portraitFace, portraitBody, portraitDate: String?
    var faceShapeManual = "方脸"
}
private struct State {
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
    var likePhotos: [String] { [] }
    func clearV8Portrait() {}
    func analyzeStyleDNA() async {}
    static func deleteImage(_ ref: String) {}
    static func saveImage(_ image: UIImage, prefix: String) -> String? { image.ref }
    static func loadImage(_ ref: String) -> UIImage? { UIImage(ref: ref) }
    let PortraitAnalyzer = ControlledAnalyzer()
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
        let (_, task) = await service.start { await store.checkJournalPortrait(UIImage(ref: "journal")) }
        store.setPortraitConsent(false)
        service.pending.removeFirst().resume(returning: "obsolete")
        await task.value
        #expect(store.state.pendingPortrait == nil)
        #expect(store.state.pendingPortraitPhoto == nil)
    }
}
