import Foundation
import UIKit

/// 9.0: today's scene and intent chips, laundry, and filling the new garment fields from photos.
extension SofuStore {
    /// 10.0：已固化的穿搭不因场景/意图变化而重跑。明日三栏只记偏好，点生成才写。
    func setOccasion(_ occasion: Occasion) {
        guard var p = state.plans[displayKey], !p.worn, p.occasion != occasion else { return }
        if p.solid == true || state.choiceSets[curationKey(p)] != nil || state.curations[curationKey(p)] != nil {
            state.tomorrowPurpose = DressChain.migratePlace(occasion.rawValue)
            return
        }
        p.occasion = occasion
        p.occasionText = nil
        p.picked = false
        p.overrides = [:]
        p.makeupId = Copywriter.suggestedLook(for: occasion)
        state.plans[displayKey] = p
    }

    /// 首页意图按钮；再点一次取消。点选优先于从文字读出的意图。
    func setIntent(_ intent: DayIntent?) {
        guard var p = state.plans[displayKey], !p.worn else { return }
        if p.solid == true || state.choiceSets[curationKey(p)] != nil || state.curations[curationKey(p)] != nil { return }
        p.intent = p.intent == intent ? nil : intent
        p.picked = false
        p.overrides = [:]
        state.plans[displayKey] = p
    }

    /// 详情页修改版型字段。
    func setAttr(_ id: String, key: String, value: String?) {
        guard let idx = state.items.firstIndex(where: { $0.id == id }) else { return }
        ItemAttrs.set(&state.items[idx], key, value)
        if key == "jewelrySub" || key == "metal" || key == "hatStyle" || key == "glassesStyle" {
            refreshGapPoolForNewItem(state.items[idx])
        }
    }

    /// 9.0: older items get the score fields read from their photo once (text answer only, no image is drawn).
    /// Up to 40 per launch, one at a time; an item is marked checked so it is never read twice.
    func backfillAttrsIfNeeded() async {
        guard state.aiConsent == true, attrBatchID == nil, !Task.isCancelled else { return }
        let todo = state.items.filter { $0.owned && ItemAttrs.missing($0) }.prefix(40)
        guard !todo.isEmpty else { return }
        let batch = UUID()
        attrBatchID = batch
        attrSources = Dictionary(todo.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        defer {
            if attrBatchID == batch {
                attrBatchID = nil
                attrSources.removeAll()
            }
        }
        func active() -> Bool {
            attrBatchID == batch && state.aiConsent == true && !Task.isCancelled
        }
        var read = 0
        // 9.0: results are written in batches, so 40 reads cause a few redraws and saves, not 40.
        var pending: [String: Item] = [:]
        var checked: Set<String> = []
        func flush() {
            guard active(), !pending.isEmpty || !checked.isEmpty else { return }
            var items = state.items
            var changed = false
            for i in items.indices {
                let id = items[i].id
                guard attrSources[id] != nil, pending[id] != nil || checked.contains(id) else { continue }
                attrSources[id] = nil
                changed = true
                if let u = pending[id] {
                    // Only the read fields, onto the current item, so an edit made meanwhile is kept.
                    items[i].waistRise = items[i].waistRise ?? u.waistRise
                    items[i].legLength = items[i].legLength ?? u.legLength
                    items[i].coatLength = items[i].coatLength ?? u.coatLength
                    items[i].structure = items[i].structure ?? u.structure
                    items[i].sheen = items[i].sheen ?? u.sheen
                    items[i].knit = items[i].knit ?? u.knit
                    items[i].neckline = items[i].neckline ?? u.neckline
                    items[i].attrsChecked = true
                } else if checked.contains(id) { items[i].attrsChecked = true }
            }
            if changed { state.items = items }
            pending.removeAll(); checked.removeAll()
        }
        defer { flush() }
        for item in todo {
            if pending.count + checked.count >= 10 { flush() }
            guard active() else { return }
            guard attrSources[item.id] == item, pending[item.id] == nil, !checked.contains(item.id) else { continue }
            let source = item.originalImg ?? (item.isPlaceholderImage ? nil : item.img)
            guard let jpeg = source.flatMap({ Self.loadImage($0, maxEdge: 768) })?.jpegForUpload(maxBytes: 600_000) else {
                checked.insert(item.id)
                continue
            }
            do {
                let g = try await GarmentRecognizer.readAttrs(jpeg: jpeg, item: item, actionId: "attrs-\(item.id)")
                guard active() else { return }
                guard attrSources[item.id] != nil, let current = itemsById[item.id] else { continue }
                var updated = current
                // Values the user set by hand stay.
                let before = updated
                GarmentRecognizer.applyAttrs(g, to: &updated)
                updated.waistRise = before.waistRise ?? updated.waistRise
                updated.legLength = before.legLength ?? updated.legLength
                updated.coatLength = before.coatLength ?? updated.coatLength
                updated.structure = before.structure ?? updated.structure
                updated.sheen = before.sheen ?? updated.sheen
                updated.knit = before.knit ?? updated.knit
                updated.neckline = before.neckline ?? updated.neckline
                pending[item.id] = updated
                read += 1
            } catch RecognizeError.unreadable {
                guard active() else { return }
                if attrSources[item.id] != nil { checked.insert(item.id) }
            } catch {
                break // offline or busy: try again next launch
            }
        }
        #if DEBUG
        print("attrs_backfill read=\(read) queued=\(todo.count)")
        #endif
    }

    private func markAttrsChecked(_ id: String) {
        guard let idx = state.items.firstIndex(where: { $0.id == id }) else { return }
        state.items[idx].attrsChecked = true
    }
}
