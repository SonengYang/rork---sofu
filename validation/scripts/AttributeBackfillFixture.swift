import Foundation
// MODELS
extension Item {
    init(tags: [String] = [], name: String = "单品", img: String = "", id: String, slot: Slot) {
        self.init(id: id, name: name, slot: slot, color: "#FFFFFF", colorName: "白",
                  tone: .neutral, isAccent: false, style: [], tags: tags, formality: 3,
                  minTemp: 10, maxTemp: 26, owned: true, img: img)
    }
}
// The shorts branch must never consult unrelated dress-code rules.
enum Warmth { static func isHoodie(_ i: Item) -> Bool { fatalError() } }
enum SixScore {
    static func isChunkySneaker(_ i: Item) -> Bool { fatalError() }
    static func isSporty(_ i: Item) -> Bool { fatalError() }
    static func isSlipper(_ i: Item) -> Bool { fatalError() }
}
extension ItemAttrs { struct Unused { var ripped: Bool }
    static func resolve(_ i: Item) -> Unused { fatalError() } }
struct State {
    var aiConsent: Bool? = true
    var items = ["a", "b", "c"].map { Item(img: $0, id: $0, slot: .bottom) }
}
struct Photo {
    let encodable: Bool
    func jpegForUpload(maxBytes: Int) -> Data? { encodable ? Data() : nil }
}
enum ItemAttrs {
    // Fixed eligibility for three synthetic legacy rows.
    static func missing(_ item: Item) -> Bool { item.attrsChecked != true }
    // OPTIONS
}
enum RecognizeError: Error { case unreadable, busy }
struct GarmentGuess {
    var waistRise = "high", legLength = "floor", structure = "crisp"
    var coatLength = "", sheen = "", knit = "", neckline = "", silhouette = "", sleeveType = ""
    var length = "", materialFeel = "", jewelrySub = "", metal = "", hatStyle = "", glassesStyle = ""
}
@MainActor enum GarmentRecognizer {
    static var calls = [String]()
    static var empty = false
    static var onRead: (String) throws -> Void = { _ in }
    static func readAttrs(jpeg: Data, item: Item, actionId: String) async throws -> GarmentGuess {
        calls.append(item.id)
        await Task.yield()
        try onRead(item.id)
        return empty ? GarmentGuess(waistRise: "", legLength: "", structure: "") : GarmentGuess()
    }
    // APPLY
}
@MainActor final class Store {
    var state = State() { didSet { /* OBSERVE */ } }
    var itemsById: [String:Item] { Dictionary(state.items.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first }) }
    static var absent = Set<String>(), corrupt = Set<String>(), cannotEncode = Set<String>()
    static func hasTryOnFile(_ ref: String) -> Bool { !absent.contains(ref) && !ref.isEmpty }
    static func loadImage(_ ref: String, maxEdge: Int) -> Photo? {
        guard hasTryOnFile(ref), !corrupt.contains(ref) else { return nil }
        return Photo(encodable: !cannotEncode.contains(ref))
    }
    // JOB
    // BATCH
}
@main struct Probe {
    @MainActor static func main() async {
        var knit = Item(tags: ["middle-layer"], name: "上衣 A", id: "same", slot: .top)
        knit.setKind(.knit)
        precondition(LegacyItemAdapter.project(knit).legacyTags == ["中间层"], "explicit layer lost at adapter")
        func roundTrip(_ item: Item) throws -> Item {
            try JSONDecoder().decode(Item.self, from: JSONEncoder().encode(item))
        }
        knit.tags = ["white"]
        knit.fit = "loose"
        knit.fitExtreme = "oversize"
        let oldKnit = try! roundTrip(knit) // Missing optional field in older JSON.
        precondition(oldKnit.unconfirmedAttributes == nil && LegacyItemAdapter.project(oldKnit).legacyTags == nil)
        for field in ["slot", "kind", " Tags "] {
            var pending = oldKnit
            pending.tags.append("中间层")
            pending.unconfirmedAttributes = [field, "colorName"]
            let saved = try! roundTrip(pending)
            precondition(LegacyItemAdapter.project(saved).legacyTags == nil)
            var draft = saved
            draft.selectReviewedKind(.knit)
            precondition(saved.unconfirmedAttributes == [field, "colorName"] && !saved.confirmedMiddleLayer)
            precondition(draft.confirmedMiddleLayer == (field != " Tags "))
            precondition(draft.unconfirmedAttributes?.contains("colorName") == true)
        }
        var reviewed = oldKnit
        reviewed.recordLayerUncertainty(["slot", " Kind ", "styleName"])
        precondition(reviewed.unconfirmedAttributes == ["slot", "kind"])
        reviewed.setMiddleLayer(true)
        precondition(reviewed.tags == ["white"])
        reviewed.selectReviewedKind(.knit)
        precondition(!reviewed.confirmedMiddleLayer)
        reviewed.setMiddleLayer(true)
        reviewed.name = "随手改名"
        let garment = LegacyItemAdapter.project(try! roundTrip(reviewed))
        precondition(garment.id == "same" && garment.role == .top && garment.legacyTags == ["中间层"])
        precondition(garment.fitObservation == .unknown && garment.recordedFitTag == "Oversize")
        reviewed.setMiddleLayer(false)
        precondition(reviewed.tags == ["white"] && LegacyItemAdapter.project(reviewed).legacyTags == nil)
        reviewed.setMiddleLayer(true)
        reviewed.selectReviewedKind(.trousers)
        precondition(reviewed.tags == ["white"] && LegacyItemAdapter.project(reviewed).legacyTags == nil)
        print("PASS: real Item Codable, pending layer, draft isolation, explicit role, rename, clear and recategorize")
        var change = Item(tags: ["shorts"], name: "短裤裙", id: "changed", slot: .bottom)
        change.setKind(.trousers)
        let trousers = ItemAttrs.isPants(change) && !Stylist.isSkirt(change) && !PipelineProbe.tabooHit(change, "shorts")
        change.tags = []
        change.name = "藏蓝百褶"
        change.setKind(.shorts)
        let shorts = PipelineProbe.tabooHit(change, "shorts") && !ItemAttrs.isPants(change)
        change.setKind(.skirt)
        let skirt = Stylist.isSkirt(change) && !ItemAttrs.isShorts(change)
        change.kind = nil
        change.name = "短裤"
        let legacy = PipelineProbe.tabooHit(change, "shorts")
        precondition(trousers && shorts && skirt && legacy, "trousers=\(trousers) shorts=\(shorts) skirt=\(skirt) legacy=\(legacy)")
        print("PASS: setKind → category and FivePipeline shorts exclusion, legacy fallback")
        var edited = Item(name: "长裤", id: "edited", slot: .bottom)
        ItemAttrs.set(&edited, "legLength", "full")
        edited.name = "藏蓝百褶"
        edited.kind = GarmentKind.skirt.rawValue
        ItemAttrs.set(&edited, ItemAttrs.isPants(edited) ? "legLength" : "length", "floor")
        precondition(edited.legLength == "full" && LegacyItemAdapter.project(edited).length == "floor")
        edited.kind = nil
        edited.name = "短裤"
        ItemAttrs.set(&edited, "length", "short")
        precondition(LegacyItemAdapter.project(edited).length == "short")
        print("PASS: edited skirt and shorts use recorded length despite retained trouser field")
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
                    || projected.recordedStructure != (stale ? nil : structure)
                    || item.structure != (stale ? nil : structure) || (item.attrsChecked == true) == stale {
                    failures.append(mode + ":" + item.id)
                }
            }
        }
        let recovery = ["absent", "decode", "encode", "busy", "malformed", "empty", "placeholder", "legacy", "budget", "duplicate"]
        for mode in recovery {
            let s = Store()
            let ref = "file:original"
            s.state.items[0].originalImg = ref
            s.state.items[0].waistRise = "low"
            if mode == "duplicate" { s.state.items.append(s.state.items[0]) }
            Store.absent = mode == "absent" ? [ref] : []
            Store.corrupt = mode == "decode" ? [ref] : []
            Store.cannotEncode = mode == "encode" ? [ref] : []
            if mode == "legacy" { s.state.items[0].attrsChecked = true }
            if mode == "placeholder" { s.state.items[0].originalImg = nil; s.state.items[0].img = "symbol:shirt" }
            if mode == "budget" {
                Store.absent = [ref]
                s.state.items.insert(contentsOf: (0..<40).map { Item(img: ref, id: "missing-\($0)", slot: .bottom) }, at: 0)
            }
            GarmentRecognizer.calls = []
            GarmentRecognizer.empty = mode == "empty"
            GarmentRecognizer.onRead = { id in
                if id == "a" && mode == "busy" { throw RecognizeError.busy }
                if id == "a" && ["malformed", "duplicate"].contains(mode) { throw RecognizeError.unreadable }
            }
            await s.backfillAttrsIfNeeded()
            let first = GarmentRecognizer.calls
            if mode == "duplicate" {
                if first != ["a", "b", "c"] { failures.append("duplicate model request") }
                continue
            }
            if mode == "budget" {
                if first != ["b", "c"] { failures.append("missing refs starved valid rows") }
                continue
            }
            let retry = !["legacy", "empty", "placeholder"].contains(mode)
            if retry && s.state.items[0].attrsChecked == true { failures.append(mode + ": false completion") }
            if mode == "empty" && (s.state.items[0].legLength != nil || s.state.items[0].attrsChecked != true) { failures.append("empty") }
            Store.absent = []; Store.corrupt = []; Store.cannotEncode = []
            GarmentRecognizer.empty = false
            GarmentRecognizer.onRead = { _ in }
            s.state.aiConsent = false
            await s.backfillAttrsIfNeeded()
            precondition(GarmentRecognizer.calls == first)
            s.state.aiConsent = true
            await s.backfillAttrsIfNeeded()
            let second = Array(GarmentRecognizer.calls.dropFirst(first.count))
            if second.contains("a") != retry || (retry && s.state.items[0].legLength != "floor") { failures.append(mode + ": recovery") }
            precondition(s.state.items[0].waistRise == "low")
            let calls = GarmentRecognizer.calls
            await s.backfillAttrsIfNeeded()
            precondition(calls == GarmentRecognizer.calls)
            for id in ["b", "c"] { precondition(calls.filter { $0 == id }.count == 1) }
        }
        precondition(failures.isEmpty, failures.joined(separator: ", "))
        print("PASS: \(recovery.count) restoration, no findings, permission, legacy and budget cases")
        print("PASS: \(scenarios.count) attribute batch cases with real Store method and LegacyItemAdapter")
    }
}
