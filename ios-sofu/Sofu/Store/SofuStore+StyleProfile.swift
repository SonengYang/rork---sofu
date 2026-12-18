import Foundation

/// 任务五：冷启动穿搭照 + 图鉴收藏 → 工作日/周末双轨画像。
extension SofuStore {
    /// 收藏日的证据：标签从那天穿着记录里的单品属性推出，不调 AI。
    private func likedDayEvidence(recordedMaterialsOnly: Bool) -> [StyleTagEvidence] {
        let map = itemsById
        let days = state.journal.filter { $0.liked == true }.compactMap { e -> (date: String, items: [Item])? in
            guard let log = state.logs.first(where: { $0.date == e.date }) else { return nil }
            let items = log.itemIds.compactMap { map[$0] }
            return items.isEmpty ? nil : (e.date, items)
        }
        return StyleProfileEngine.journalEvidence(days, recordedMaterialsOnly: recordedMaterialsOnly)
    }

    /// 双轨画像；关闭“学习我的风格”或没有任何证据时为 nil。
    var styleTracks: StyleTracks? { makeStyleTracks(recordedMaterialsOnly: false) }

    func makeStyleTracks(recordedMaterialsOnly: Bool) -> StyleTracks? {
        guard state.personalization else { return nil }
        let ev = (state.profile.preferredStyleTags ?? []) + likedDayEvidence(recordedMaterialsOnly: recordedMaterialsOnly)
        return StyleProfileEngine.build(ev, today: todayKey)
    }

    func toggleJournalLike(_ date: String) {
        guard let i = state.journal.firstIndex(where: { $0.date == date }) else { return }
        let on = state.journal[i].liked != true
        state.journal[i].liked = on ? true : nil
        #if DEBUG
        print("journal_like date=\(date) on=\(on)")
        #endif
    }
}
