import Foundation

struct Profile: Codable {
    var bodyPhotos: [String] = []
    var portraitFace, portraitBody: String?
    var faceShapeManual = "方脸"
}
struct Item: Codable { var owned = true }
struct AppState: Codable {
    var portraitConsent: Bool?
    var profile = Profile()
    var pendingPortraitPhoto: String?
    var tryOns = [String:String](), closeups = [String:String](), spins = [String:[String]]()
    var items = [Item()], logs = [String](), journal = ["local"]
    var onboarded = true
}
struct Meta { var version = 2; var updatedAt = 0.0 }
struct Snapshot { var meta = Meta(); let data: Data }
enum SessionKeychain { static func read() -> String? { "fake" } }
@MainActor enum VaultService {
    static var snap: Snapshot?
    static func readState(token: String) async throws -> Snapshot? { snap }
    static func meta(token: String) async throws -> Meta? { snap?.meta }
}
@main @MainActor final class Probe {
    struct Side: Equatable { let items, logs: Int; let updated: Date? }
    enum Phase: Equatable { case idle, syncing, choosing(local: Side, cloud: Side) }
    struct User { var id = "fake" }
    struct Account { var user: User? = User() }
    struct Store { var state = AppState() }
    var account = Account(), store = Store(), phase = Phase.idle
    var busy = false, pendingCloud: Snapshot?, lastError: String?
    static var events = [String]()
    static func setVersion(_ n: Int, _ uid: String) { events.append("version") }
    static func setHash(_ h: Data?, _ uid: String) { events.append("hash") }
    static func encode(_ s: AppState) -> Data {
        let e = JSONEncoder()
        e.outputFormatting = .sortedKeys
        return try! e.encode(s)
    }
    static func digest(_ d: Data) -> Data { d }
    func markSynced(_ uid: String) { Self.events.append("mark") }
    func handle(_ error: Error) async { Self.events.append("error") }
    func apply(_ s: Snapshot, uid: String, token: String, showProgress: Bool) async throws { Self.events.append("apply") }
    func push(force: Bool = false) async { Self.events.append(force ? "force" : "push") }
    // METHODS

    static func main() async {
        let ref = "file:body-12345678.jpg"
        let revoked = AppState(portraitConsent:false)
        let cases: [(inout AppState) -> Void] = [
            { $0.portraitConsent = true }, { $0.profile.bodyPhotos = [ref] },
            { $0.profile.portraitFace = ref }, { $0.profile.portraitBody = ref },
            { $0.pendingPortraitPhoto = ref }, { $0.tryOns["day"] = ref },
            { $0.closeups["hair"] = ref }, { $0.spins["day"] = [ref] }
        ]
        for edit in cases {
            events = []
            let p = Probe()
            edit(&p.store.state)
            let original = encode(p.store.state)
            VaultService.snap = Snapshot(data:encode(revoked))
            await p.reconcile(uid:"fake", token:"fake")
            await p.choose(useCloud:false)
            precondition(p.choiceWarning != nil)
            precondition(events.isEmpty && p.pendingCloud != nil && encode(p.store.state) == original)
        }
        print("PASS 8 portrait sources blocked, local state unchanged")
        let p = Probe()
        p.store.state.portraitConsent = true
        var empty = revoked
        empty.items = []
        VaultService.snap = Snapshot(data:encode(empty))
        await p.reconcile(uid:"fake", token:"fake")
        await p.choose(useCloud:false)
        precondition(events.isEmpty && p.choiceWarning != nil)
        p.deferChoice()
        precondition(p.phase == .idle && p.store.state.portraitConsent == true)
        print("PASS empty cloud and defer")
        VaultService.snap = Snapshot(data:encode(revoked))
        p.store.state.portraitConsent = false
        p.store.state.profile.faceShapeManual = "圆脸"
        await p.reconcile(uid:"fake", token:"fake")
        await p.choose(useCloud:false)
        precondition(events == ["version","hash","force"])
        print("PASS unrelated manual edit")
        events = []
        p.store.state.portraitConsent = true
        VaultService.snap = Snapshot(data:encode(AppState()))
        await p.reconcile(uid:"fake", token:"fake")
        VaultService.snap = Snapshot(meta:Meta(version:3),data:encode(revoked))
        await p.choose(useCloud:false)
        await p.choose(useCloud:true)
        precondition(events.isEmpty && p.choiceWarning != nil)
        print("PASS snapshot changed while choosing")
        p.deferChoice()
        await p.reconcile(uid:"fake", token:"fake")
        await p.choose(useCloud:false)
        await p.choose(useCloud:true)
        precondition(events == ["apply"])
        print("PASS explicit cloud restore available")
    }
}
