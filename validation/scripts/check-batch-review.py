"""Production batch state transitions with fake media, recognizer and in-memory writes."""
from pathlib import Path
from tempfile import TemporaryDirectory
import subprocess
from swift_declaration import declaration

app = Path(__file__).resolve().parents[2] / "ios-sofu/Sofu"
source = (app / "Views/Wardrobe/BatchAddView.swift").read_text()
assert 'Button("手填") { openReview(entry) }' in source
methods = "\n".join(declaration(source, "    " + key) for key in [
    "private enum Status:", "private struct Entry:", "struct ReviewTarget:",
    "private var readyCount:", "private var bulkDrafts:", *["private func " + name + "(" for name in
    ("process", "retry", "index", "openReview", "saveDraft", "saveAllReady")]])
form = (app / "Views/Wardrobe/AddItemSheet.swift").read_text()
kind = declaration((app / "Models/Models.swift").read_text(), "nonisolated enum AccKind:").removeprefix("nonisolated ")
metal = declaration(form, "    static func needsMetalConfirm(")
metal += "\n" + declaration(form, "    static func missingMetalConfirmation(")
assert "ItemReviewForm.missingMetalConfirmation(draft)" in declaration(source, "    private var canSave:")
store = (app / "Store/SofuStore.swift").read_text()
retire = declaration(store, "            if oldValue.aiConsent == true && state.aiConsent != true")
single = "\n".join(declaration(form, "    private func " + name + "(")
                   for name in ("runRecognition", "save"))
probe = """
import Foundation
struct UIImage {
    let value: String
    func jpeg(maxEdge: Int, quality: Double) -> String? { value }
    func jpegForUpload() -> String? { nil }
}
enum Cutout { static func make(_ image: UIImage) async -> UIImage { image } }
enum RecognizeError: LocalizedError { case unavailable, tooLarge }
struct GarmentGuess: Decodable {
    struct Uncertain: Equatable {}
    let name: String, formality: Int
    var uncertain: [Uncertain] { [] }
}
@MainActor enum GarmentRecognizer {
    static var beforeReply: (() -> Void)?
    static func recognize(jpeg: String, actionId: String) async throws -> GarmentGuess {
        beforeReply?()
        return try JSONDecoder().decode(GarmentGuess.self, from: Data(jpeg.utf8))
    }
}
""" + kind + """
enum Slot: String { case top, acc; var symbol: String { rawValue }; var label: String { rawValue } }
struct Item: Equatable {
    var img = ""; var name: String
    var slot: Slot = .top
    var tags: [String] = []
    var metal: String?
    var accKind: AccKind? { AccKind.of(self) }
}
enum ItemReviewForm {
""" + metal + """
}
enum AddItemSheet {
    static let blankDraft = Item(name: "")
    static func item(from g: GarmentGuess) -> Item { Item(name: g.name) }
}
@MainActor final class Store {
    var state: Store { self }
    struct State { var aiConsent: Bool? }
    var recognitionConsentID = UUID()
    var aiConsent = true {
        didSet {
            let oldValue = State(aiConsent: oldValue)
""" + retire + """
        }
    }
    let done = AsyncStream<Void>.makeStream()
    var flags: [Bool] = []
    func addWish(_ item: Item, image: UIImage?, advice: String?) -> String { fatalError() }
    func wishOutfits(for id: String) -> [Item] { [] }
    func addItem(_ item: Item, image: UIImage?, recognized: Bool) { fatalError() }
    var added: [String] = [], flats: [String] = []
    func addItemReturningId(_ item: Item, image: UIImage?, original: UIImage?, recognized: Bool) -> String {
        flags.append(recognized)
        added.append(item.name)
        return item.name
    }
    func generateFlat(itemId: String, photo: UIImage) async { flats.append(itemId); done.continuation.yield(()) }
}
@MainActor final class Single {
    let store = Store()
    static let blankDraft = AddItemSheet.blankDraft
    static func item(from g: GarmentGuess) -> Item { AddItemSheet.item(from: g) }
    let original: UIImage? = UIImage(value: "local")
    let image: UIImage? = UIImage(value: #"{"name":"识别结果","formality":3}"#)
    var draft = Item(name: "手填")
    var task: Task<Void, Never>?, errorText: String?, startedAt: Date?, seconds: Int?
    var recognitionID: UUID?
    var recognized = false, saved = false, wishMode = false
    var uncertain: [GarmentGuess.Uncertain] = [], wishOutfits: [Item] = []
    var onSave: ((Item, UIImage?, UIImage?, Bool) -> Void)?
    enum Phase { case recognizing, review, wished }
    var phase = Phase.review
    func dismiss() {}
""" + single + """
    static func check() async {
        let a = Single()
        let revoke = { a.store.aiConsent = false; a.store.aiConsent = true }
        GarmentRecognizer.beforeReply = revoke
        a.runRecognition()
        await a.task?.value
        print("late single", a.recognized, a.draft.name)
        let discarded = !a.recognized && a.phase == .review && a.draft.name == "手填" && a.errorText != nil
        GarmentRecognizer.beforeReply = nil
        a.runRecognition()
        await a.task?.value
        precondition(a.recognized && a.draft.name == "识别结果")
        a.draft.name = "已修改"
        revoke()
        a.save()
        await Task.yield()
        print("stale review", a.store.flags, a.store.flats)
        guard discarded, a.store.flags == [false], a.store.added == ["已修改"],
              a.store.flats.isEmpty, a.original?.value == "local" else { exit(6) }
        let b = Single()
        b.runRecognition()
        await b.task?.value
        b.save()
        for await _ in b.store.done.stream.prefix(1) {}
        precondition(b.store.flags == [true] && b.store.flats == ["识别结果"])
        print("PASS: single stale reply, retry, edited manual save, current flat")
    }
}
@main @MainActor final class Batch {
    private var entries: [Entry] = []
    var review: ReviewTarget?
    let store = Store()
    func pump() {}
""" + methods + """
    static func main() async {
        await Single.check()
        let pendingBatch = Batch()
        let row = Entry(original: UIImage(value: #"{"name":"长裤","formality":3}"#))
        pendingBatch.entries = [row]
        GarmentRecognizer.beforeReply = {
            pendingBatch.store.aiConsent = false
            pendingBatch.store.aiConsent = true
        }
        await pendingBatch.process(row.id)
        GarmentRecognizer.beforeReply = nil
        print("revoked bulk eligible", pendingBatch.readyCount)
        guard pendingBatch.readyCount == 0 else { exit(3) }
        pendingBatch.saveAllReady()
        pendingBatch.openReview(row)
        guard pendingBatch.review?.manual == true, pendingBatch.store.added.isEmpty else { exit(4) }
        pendingBatch.review = nil
        pendingBatch.retry(row.id)
        guard pendingBatch.entries[0].status == .queued else { exit(5) }
        await pendingBatch.process(row.id)
        precondition(pendingBatch.readyCount == 1)
        print("PASS: withdrawn recognition discarded, manual or explicit retry available")
        let b = Batch()
        b.entries = [#"{"name":"衬衫","formality":4}"#, #"{"name":"鞋"}"#,
                     #"{"name":"长裤","formality":3}"#].map { Entry(original: UIImage(value: $0)) }
        for entry in b.entries { await b.process(entry.id) }
        let failed = b.entries[1]
        precondition(b.readyCount == 2)
        b.saveAllReady()
        b.saveDraft(b.entries[0].id, Item(name:"衬衫"))
        b.openReview(failed)
        for await _ in b.store.done.stream.prefix(2) {}
        precondition(b.review?.entryId == failed.id && b.entries[1].status == failed.status)
        if b.review?.manual == true {
            b.saveDraft(failed.id, Item(name:"鞋"))
        }
        b.saveDraft(failed.id, Item(name:"鞋"))
        print("saved", b.store.added.sorted(), "manual", b.review?.manual == true)
        guard b.store.added.sorted() == ["衬衫","长裤","鞋"].sorted(),
              !b.store.flats.contains("鞋") else { exit(1) }
        b.retry(failed.id)
        precondition(b.entries[1].status == .saved)
        let c = Batch()
        c.entries = [failed]
        c.retry(failed.id)
        precondition(c.entries[0].status == .queued)
        c.store.aiConsent = false
        await c.process(failed.id)
        precondition(c.readyCount == 0)
        c.saveAllReady()
        c.openReview(c.entries[0])
        precondition(c.review?.manual == true && c.entries[0].status != .flating)
        let d = Batch()
        var accessory = Item(name: "项链", slot: .acc)
        let pending = Entry(original: UIImage(value:""), status:.ready(draft: accessory, uncertain: [], seconds: 1, manual: false))
        d.entries = [pending, Entry(original: UIImage(value:""), status:.ready(draft: Item(name:"上衣"), uncertain: [], seconds: 1, manual: false))]
        print("bulk eligible", d.readyCount)
        guard d.readyCount == 1 else { exit(2) }
        d.saveAllReady()
        d.openReview(pending)
        for await _ in d.store.done.stream.prefix(1) {}
        precondition(d.review?.draft == accessory && d.store.added == ["上衣"])
        accessory.metal = "silver"
        d.saveDraft(pending.id, accessory)
        for await _ in d.store.done.stream.prefix(1) {}
        precondition(d.store.added == ["上衣","项链"])
        print("PASS: review retained through sibling save, accessory confirmed separately")
        print("PASS: retry, manual review, no bulk placeholder or duplicate")
    }
}
"""
with TemporaryDirectory() as tmp:
    path = Path(tmp) / "Batch.swift"
    path.write_text(probe)
    subprocess.run(["swiftc", "-parse-as-library", "-swift-version", "6", str(path), "-o", tmp+"/batch"], check=True, timeout=30)
    subprocess.run([tmp+"/batch"], check=True, timeout=30)
