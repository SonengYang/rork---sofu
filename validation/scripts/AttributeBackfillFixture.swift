import Foundation
// MODELS
struct State {
    var aiConsent: Bool? = true
    var items = ["a", "b", "c"].map { Item(img: $0, id: $0, slot: .bottom) }
}
struct Photo {
    func jpegForUpload(maxBytes: Int) -> Data { Data() }
}
enum ItemAttrs {
    // Fixed eligibility for three synthetic legacy rows.
    static func missing(_ item: Item) -> Bool { item.attrsChecked != true }
    // OPTIONS
}
enum RecognizeError: Error { case unreadable }
struct GarmentGuess {
    var waistRise = "high", legLength = "floor", structure = "crisp"
    var coatLength = "", sheen = "", knit = "", neckline = "", silhouette = "", sleeveType = ""
    var length = "", materialFeel = "", jewelrySub = "", metal = "", hatStyle = "", glassesStyle = ""
}
@MainActor enum GarmentRecognizer {
    static var calls = [String]()
    static var onRead: (String) throws -> Void = { _ in }
    static func readAttrs(jpeg: Data, item: Item, actionId: String) async throws -> GarmentGuess {
        calls.append(item.id)
        await Task.yield()
        try onRead(item.id)
        return GarmentGuess()
    }
    // APPLY
}
@MainActor final class Store {
    var state = State() { didSet { /* OBSERVE */ } }
    var itemsById: [String:Item] { Dictionary(uniqueKeysWithValues: state.items.map { ($0.id, $0) }) }
    static func loadImage(_ ref: String, maxEdge: Int) -> Photo? { Photo() }
    // JOB
    // BATCH
}
@main struct Probe {
    @MainActor static func main() async {
        var failures = [String]()
        let scenarios = ["valid", "source", "revert", "rename", "delete", "queued", "staged", "manual", "regrant", "unreadable", "reinsert", "batch"]
        for mode in scenarios {
            let s = Store()
            if mode == "batch" {
                s.state.items += (3...10).map { Item(img: String($0), id: String($0), slot: .bottom) }
            }
            GarmentRecognizer.calls = []
            GarmentRecognizer.onRead = { id in
                switch (mode, id) {
                case ("source", "a"): s.state.items[0].originalImg = "new"
                case ("revert", "a"): s.state.items[0].img = "new"; s.state.items[0].img = "a"
                case ("rename", "a"): s.state.items[0].name = "new"
                case ("reinsert", "a"):
                    let removed = s.state.items.removeFirst()
                    s.state.items.append(removed)
                case ("batch", "9"):
                    s.state.items[0].originalImg = "new"
                    s.state.items[1].structure = "soft"
                case ("batch", "10"):
                    precondition(s.state.items[0].attrsChecked == nil && s.state.items[1].attrsChecked == true)
                case ("delete", "a"): s.state.items.removeFirst()
                case ("queued", "a"): s.state.items[1].img = "new"
                case ("staged", "b"): s.state.items[0].img = "new"
                case ("manual", "b"): s.state.items[0].waistRise = "low"
                case ("regrant", "b"): s.state.aiConsent = false; s.state.aiConsent = true
                case ("unreadable", "a"): s.state.items[0].img = "new"; throw RecognizeError.unreadable
                default: break
                }
            }
            await s.backfillAttrsIfNeeded()
            let calls = GarmentRecognizer.calls
            if mode == "queued" && calls.contains("b") || mode == "regrant" && calls.contains("c") {
                failures.append(mode + ": extra read")
            }
            if mode == "delete" { precondition(!s.state.items.contains { $0.id == "a" }) }
            if mode == "batch" { precondition(calls.count == 11) }
            for item in s.state.items {
                let stale = mode == "regrant" || mode == "queued" && item.id == "b"
                    || item.id == "a" && ["source", "revert", "rename", "staged", "unreadable", "reinsert", "batch"].contains(mode)
                let projected = LegacyItemAdapter.project(item)
                let waist = mode == "manual" && item.id == "a" ? "low" : "high"
                let structure = mode == "batch" && item.id == "b" ? "soft" : "crisp"
                if projected.waistRise != (stale ? nil : waist) || projected.length != (stale ? nil : "floor")
                    || item.structure != (stale ? nil : structure) || (item.attrsChecked == true) == stale {
                    failures.append(mode + ":" + item.id)
                }
            }
        }
        precondition(failures.isEmpty, failures.joined(separator: ", "))
        print("PASS: \(scenarios.count) attribute batch cases with real Store method and LegacyItemAdapter")
    }
}
