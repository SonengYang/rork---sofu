import Foundation

typealias StyleDNA = String
struct UIImage {
    let ref: String
    func jpeg(maxEdge: Int) -> String? { ref }
}
struct JournalEntry { let id: String; var date = ""; var img = ""; var toonImg: String? }
struct Profile { var directionPortrait = "", directionHair = ""; var finishing: Set<String> = []; var portraitInfo: String?; var bodyPhotos = ["A"]; var preferredStyleTags: String? }
struct AppState {
    var pendingPortraitPhoto, pendingPortrait: String?
    var personalization = true
    var curatorConsent: Bool? = true
    var portraitConsent: Bool? = true
    var photoConsent: Bool? = true
    var journalConsent: Bool? = true
    var logs: [Log] = []
    var journal = [JournalEntry(id: "entry")]
    var profile = Profile()
    var likePhotos: [String]?
    var styleDNA: String?
    var stretch: Int?
}
@MainActor enum StyleDNAReader {
    static var pending: [CheckedContinuation<String, Error>] = []
    static let defaultStretch = 1
    static func analyze(own: [String], likes: [String]) async throws -> (dna: String, photoTags: String) {
        let value = try await withCheckedThrowingContinuation { pending.append($0) }
        return (value, value)
    }
    static func refine(_ current: String, photo: String) async throws -> String {
        try await withCheckedThrowingContinuation { pending.append($0) }
    }
}
@MainActor final class Store {
    var owned = [Item(id: "shirt", slot: .top), Item(id: "pants", slot: .bottom)]
    var wearCounts: [String: Int] = [:]
    var accepted: [String] = []
    var tryOnFailed: Set<String> = []
    private var tryOnJobs: [String: UUID] = [:]
    var generatingTryOns: Set<String> = []
    init() { state = AppState() }
    var itemsCache: Int?
    var derived: [String:Int] = [:]
    func scheduleSave() {}
    func retireStaleAttrSources() {} // No attribute batch in this probe.
    func retireStaleFlats() {} // No flat-lay jobs in the DNA probe.
    func refreshInspirationsIfNeeded() async {}
    static func loadImage(_ ref: String) -> UIImage? { ref == "missing" ? nil : UIImage(ref: ref) }
    var tasks: [String: Task<Void, Never>] = [:]
    var v8 = V8()
    // STORE_METHODS
}
@main struct Probe {
    @MainActor static func main() async {
        await checkAdvice()
        await checkJournalSources()
        await checkReviews()
        let s = Store()
        func start() async -> Task<Void, Never> {
            let task = Task { await s.analyzeStyleDNA() }
            while StyleDNAReader.pending.isEmpty { await Task.yield() }
            return task
        }
        func finish(_ task: Task<Void, Never>, _ result: String?) async {
            let c = StyleDNAReader.pending.removeFirst()
            if let result { c.resume(returning: result) }
            else { c.resume(throwing: CancellationError()) }
            await task.value
        }
        let old = await start()
        s.state.personalization = false
        s.state.personalization = true
        await finish(old, "stale")
        precondition(s.state.styleDNA == nil && s.state.profile.preferredStyleTags == nil && s.state.stretch == nil,
                     "disabled then re-enabled: stale result committed")
        for late in ["old", nil] {
            let a = await start()
            await s.analyzeStyleDNA()
            precondition(StyleDNAReader.pending.count == 1)
            s.state.profile.bodyPhotos = late == nil ? ["A"] : ["B"]
            precondition(!s.analyzingDNA)
            let b = Task { await s.analyzeStyleDNA() }
            while StyleDNAReader.pending.count < 2 { await Task.yield() }
            let previous = s.state.styleDNA
            await finish(a, late)
            precondition(s.analyzingDNA && s.state.styleDNA == previous)
            await finish(b, "valid")
            precondition(!s.analyzingDNA && s.state.styleDNA == "valid" && s.state.profile.preferredStyleTags == "valid")
        }
        let retry = await start()
        await finish(retry, nil)
        precondition(!s.analyzingDNA && s.state.styleDNA == "valid")
        s.state.likePhotos = ["L"]
        let replaced = await start()
        s.state.likePhotos = ["M"]
        await finish(replaced, "removed")
        precondition(s.state.styleDNA == "valid")
        let revoked = await start()
        s.state.portraitConsent = false
        await finish(revoked, "revoked")
        precondition(s.state.styleDNA == "valid")
        let likes = await start()
        await finish(likes, "likes")
        precondition(s.state.styleDNA == "likes" && s.state.profile.preferredStyleTags == "valid")
        s.state.portraitConsent = true
        let journal = Task { await s.refineStyleDNA(UIImage(ref: "J"), entryId: "entry") }
        while StyleDNAReader.pending.isEmpty { await Task.yield() }
        s.state.journal.removeAll()
        await finish(journal, "deleted")
        precondition(s.state.styleDNA == "likes" && !s.analyzingDNA)
        let manual = await start()
        s.state.styleDNA = "edited"
        await finish(manual, "overwrite")
        precondition(s.state.styleDNA == "edited")
        s.state.journal = [JournalEntry(id: "new")]
        let refine = Task { await s.refineStyleDNA(UIImage(ref: "J2"), entryId: "new") }
        while StyleDNAReader.pending.isEmpty { await Task.yield() }
        s.state.journalConsent = false
        s.state.journalConsent = true
        await finish(refine, "revoked")
        precondition(s.state.styleDNA == "edited")
        let valid = Task { await s.refineStyleDNA(UIImage(ref: "J2"), entryId: "new") }
        while StyleDNAReader.pending.isEmpty { await Task.yield() }
        await finish(valid, "refined")
        precondition(s.state.styleDNA == "refined" && !s.analyzingDNA)
        print("PASS: journal deletion, manual edit, journal revoke/regrant, current refinement")
        print("PASS: re-enable, duplicate, replacement, stale success/error, valid completion, failure, likes, revoke")
    }
}
