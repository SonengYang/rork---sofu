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
    "private var readyCount:", *["private func " + name + "(" for name in
    ("process", "retry", "index", "openReview", "saveDraft", "saveAllReady")]])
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
enum GarmentRecognizer {
    static func recognize(jpeg: String, actionId: String) async throws -> GarmentGuess {
        try JSONDecoder().decode(GarmentGuess.self, from: Data(jpeg.utf8))
    }
}
struct Item: Equatable { var name: String; let slot = "上装" }
extension String { var label: String { self } }
enum AddItemSheet {
    static let blankDraft = Item(name: "")
    static func item(from g: GarmentGuess) -> Item { Item(name: g.name) }
}
@MainActor final class Store {
    var state: Store { self }
    var aiConsent = true
    let done = AsyncStream<Void>.makeStream()
    var added: [String] = [], flats: [String] = []
    func addItemReturningId(_ item: Item, image: UIImage?, original: UIImage?, recognized: Bool) -> String {
        added.append(item.name)
        return item.name
    }
    func generateFlat(itemId: String, photo: UIImage) async { flats.append(itemId); done.continuation.yield(()) }
}
@main @MainActor final class Batch {
    private var entries: [Entry] = []
    var review: ReviewTarget?
    let store = Store()
    func pump() {}
""" + methods + """
    static func main() async {
        let b = Batch()
        b.entries = [#"{"name":"衬衫","formality":4}"#, #"{"name":"鞋"}"#,
                     #"{"name":"长裤","formality":3}"#].map { Entry(original: UIImage(value: $0)) }
        for entry in b.entries { await b.process(entry.id) }
        let failed = b.entries[1]
        precondition(b.readyCount == 2)
        b.saveAllReady()
        b.saveDraft(b.entries[0].id, Item(name:"衬衫"))
        b.openReview(failed)
        if b.review?.manual == true {
            b.saveDraft(failed.id, Item(name:"鞋"))
        }
        for await _ in b.store.done.stream.prefix(2) {}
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
        print("PASS: retry, manual review, no bulk placeholder or duplicate")
    }
}
"""
with TemporaryDirectory() as tmp:
    path = Path(tmp) / "Batch.swift"
    path.write_text(probe)
    subprocess.run(["swiftc", "-parse-as-library", "-swift-version", "6", str(path), "-o", tmp+"/batch"], check=True, timeout=30)
    subprocess.run([tmp+"/batch"], check=True, timeout=30)
