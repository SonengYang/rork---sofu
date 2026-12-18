// In-memory collaborators for the real addJournalPhoto → readJournalPhoto chain.
struct Log { let date: String; let itemIds: [String] }
struct SaidLine { let date: String; let text: String }
struct Note { let praise: String }
struct V8 { var journalNotes: [String: Note] = [:]; var praises: [SaidLine] = [] }
enum DateKey { static func string(_ date: Date) -> String { String(Int(date.timeIntervalSince1970)) } }
enum Cartoonizer { static func render(_ image: UIImage) -> UIImage? { nil } }
enum TasteEngine { static let journal = 1 }
enum StyleCurator { static func describe(_ item: String) -> String { item } }
@MainActor enum JournalPraiser {
    static var pending: [String: CheckedContinuation<Note, Error>] = [:]
    static func read(photo: String, outfit: [String], persona: String, used: [String]) async throws -> Note {
        try await withCheckedThrowingContinuation { pending[photo] = $0 }
    }
}
extension Store {
    var itemsById: [String: String] { [:] }
    var personaPrompt: String { "" }
    var recentPraises: [String] { [] }
    var todayKey: String { "today" }
    static func saveImage(_ image: UIImage, prefix: String) -> String? { image.ref }
    func learn(_ items: [String], weight: Int) {}
    static func deleteImage(_ ref: String) { preconditionFailure("unexpected deletion") }
    func retirePortraitDrawings() {}
    // REVIEW_METHOD
}

@MainActor func checkReviews() async {
    let s = Store()
    s.state.portraitConsent = false // Journal permission is independent.
    func submit(_ ref: String, day: Int = 1) async {
        s.addJournalPhoto(UIImage(ref: ref), date: Date(timeIntervalSince1970: Double(day)))
        while JournalPraiser.pending[ref] == nil { await Task.yield() }
    }
    func finish(_ ref: String, failed: Bool = false) async {
        let c = JournalPraiser.pending.removeValue(forKey: ref)!
        if failed { c.resume(throwing: CancellationError()) }
        else { c.resume(returning: Note(praise: ref)) }
        await s.tasks.removeValue(forKey: ref)!.value
    }
    // No suspension between enqueue and revoke. A later regrant must not
    // authorize sending a photo still queued behind the earlier stages.
    s.addJournalPhoto(UIImage(ref: "queued"), date: Date(timeIntervalSince1970: 1))
    s.state.journalConsent = false
    s.state.journalConsent = true
    await s.tasks.removeValue(forKey: "queued")!.value
    precondition(JournalPraiser.pending.isEmpty)
    precondition(s.state.journal.contains { $0.img == "queued" })
    await submit("revoked")
    s.state.journalConsent = false
    s.state.journalConsent = true
    await finish("revoked")
    precondition(s.v8.praises.isEmpty && s.v8.journalNotes.isEmpty, "revoked review returned after regrant")
    await submit("removed")
    s.state.journal.removeAll()
    await finish("removed")
    await submit("changed")
    s.state.journal[0].img = "another"
    await finish("changed")
    precondition(s.v8.praises.isEmpty && s.v8.journalNotes.isEmpty)
    await submit("old")
    await submit("error")
    await submit("new")
    await submit("other", day: 2)
    await finish("error", failed: true)
    await finish("other")
    await finish("old")
    await finish("new")
    precondition(s.v8.praises.map(\.text) == ["other", "new"])
    for e in s.state.journal { precondition(s.v8.journalNotes[e.id]?.praise == e.img) }
    precondition(s.v8.journalNotes.count == 2)
    s.state.journalConsent = false
    s.addJournalPhoto(UIImage(ref: "local"), date: Date(timeIntervalSince1970: 3))
    precondition(s.tasks.isEmpty && s.state.journal.contains { $0.img == "local" })
    precondition(s.v8.praises.count == 2 && s.v8.journalNotes.count == 2)
    print("PASS: local save without consent, queued revoke, journal revoke/regrant, removal, changed photo, late failure/success, two valid dates")
}

@MainActor enum PortraitAnalyzer {
    struct Check { let info: String; let changed: Bool; let samePerson = true }
    static var pending: [String: CheckedContinuation<Check, Error>] = [:]
    static func check(_ photo: String, against: String) async throws -> Check {
        try await withCheckedThrowingContinuation { pending[photo] = $0 }
    }
}

@MainActor func checkJournalSources() async {
    let s = Store()
    s.state.personalization = false
    s.state.profile.portraitInfo = "current"
    func start(_ ref: String, day: Int = 1) async {
        s.addJournalPhoto(UIImage(ref: ref), date: Date(timeIntervalSince1970: Double(day)))
        while PortraitAnalyzer.pending[ref] == nil { await Task.yield() }
    }
    func finish(_ ref: String, changed: Bool, valid: Bool = false) async {
        PortraitAnalyzer.pending.removeValue(forKey: ref)!.resume(returning: .init(info: ref, changed: changed))
        if valid {
            while JournalPraiser.pending[ref] == nil { await Task.yield() }
            JournalPraiser.pending.removeValue(forKey: ref)!.resume(returning: Note(praise: ref))
        }
        await s.tasks.removeValue(forKey: ref)!.value
    }
    await start("deleted")
    s.state.journal.removeAll()
    await finish("deleted", changed: true)
    precondition(s.state.pendingPortrait == nil && s.state.pendingPortraitPhoto == nil, "deleted entry became pending portrait")
    await start("revoked")
    s.state.journalConsent = false
    s.state.journalConsent = true
    await finish("revoked", changed: false)
    await start("portrait-off")
    s.state.portraitConsent = false
    s.state.portraitConsent = true
    await finish("portrait-off", changed: false, valid: true)
    await start("photo")
    s.state.journal[0].img = "different"
    await finish("photo", changed: false)
    await start("old")
    await start("new")
    await start("second", day: 2)
    await finish("new", changed: true, valid: true)
    await finish("old", changed: true)
    precondition(s.state.pendingPortrait == "new" && s.state.pendingPortraitPhoto == "new")
    await finish("second", changed: false, valid: true)
    precondition(s.state.profile.bodyPhotos == ["A", "second"])
    precondition(s.v8.praises.map(\.text) == ["portrait-off", "new", "second"])
    print("PASS: journal portrait deletion, revoke/regrant, changed source, late replacement, two live dates")
}
