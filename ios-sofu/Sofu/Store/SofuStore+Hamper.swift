import Foundation
import UserNotifications

/// 48 小时只提醒检查，洗护状态由本人确认。
extension SofuStore {

    var hamperItems: [Item] { owned.filter { $0.status == .dirty } }
    var washingItems: [Item] { owned.filter { $0.status == .washing } }

    /// 入篓：立刻退出推荐池。只动干净的衣服。
    func toHamper(_ ids: [String]) {
        let set = Set(ids)
        for i in state.items.indices where set.contains(state.items[i].id) && state.items[i].status == .clean {
            state.items[i].status = .dirty
        }
        logWrite("hamper_in \(ids.joined(separator: ","))")
    }

    /// 分支 B：还能再穿，立刻回到推荐池。
    func wearAgain(_ ids: [String]) {
        let set = Set(ids)
        for i in state.items.indices where set.contains(state.items[i].id) && state.items[i].status == .dirty {
            state.items[i].status = .clean
        }
        logWrite("hamper_back \(ids.joined(separator: ","))")
    }

    /// 分支 A：勾选的送去清洗，记下开始时间。
    func sendToWash(_ ids: [String], now: Date = .now) {
        let set = Set(ids)
        var sent: [Item] = []
        for i in state.items.indices where set.contains(state.items[i].id) && state.items[i].status == .dirty {
            state.items[i].status = .washing
            state.items[i].washStartTime = now.timeIntervalSince1970
            sent.append(state.items[i])
        }
        logWrite("wash_start \(sent.map(\.id).joined(separator: ","))")
        scheduleWashReminders(sent)
    }

    /// 脏衣篓页底部【确认送去清洗】：勾选的送洗，没勾选的放回衣橱。
    func confirmHamper(washing ids: Set<String>, now: Date = .now) {
        let all = hamperItems.map(\.id)
        sendToWash(all.filter { ids.contains($0) }, now: now)
        wearAgain(all.filter { !ids.contains($0) })
    }

    /// 脏衣篓页底部【退出】：全部还能再穿。
    func exitHamper() {
        wearAgain(hamperItems.map(\.id))
    }

    /// 保留旧调用入口，仅返回到期提醒。老记录没有开始时间时从现在计时。
    @discardableResult
    func releaseWashed(now: Date = .now) -> [Item] {
        for i in state.items.indices where state.items[i].status == .washing && state.items[i].washStartTime == nil {
            state.items[i].washStartTime = now.timeIntervalSince1970
        }
        return washingItems.filter { $0.washRemaining(at: now) == 0 }
    }

    func confirmDry(_ ids: Set<String>) {
        var done: [String] = []
        for i in state.items.indices where state.items[i].owned && state.items[i].status == .washing && ids.contains(state.items[i].id) {
            done.append(state.items[i].id)
            state.items[i].status = .clean
        }
        guard !done.isEmpty else { return }
        cancelWashReminders(done)
        logWrite("wash_done \(done.joined(separator: ","))")
    }

    private func cancelWashReminders(_ ids: [String]) {
        UNUserNotificationCenter.current().removePendingNotificationRequests(withIdentifiers: ids.map { "sofu.wash." + $0 })
    }

    private func scheduleWashReminders(_ items: [Item]) {
        guard !items.isEmpty else { return }
        let list = items.map { ($0.id, $0.name, $0.washStartTime ?? Date.now.timeIntervalSince1970) }
        Task {
            let center = UNUserNotificationCenter.current()
            let granted = (try? await center.requestAuthorization(options: [.alert, .sound])) ?? false
            guard granted else { return }
            for (id, name, start) in list {
                guard self.itemsById[id]?.washStartTime == start else { continue }
                let content = UNMutableNotificationContent()
                content.title = "检查洗护进度"
                content.body = "你的【\(name)】洗好晾干了吗？确认可穿后再放回衣橱。"
                let fire = max(1, start + Item.washCooldown - Date.now.timeIntervalSince1970)
                let req = UNNotificationRequest(identifier: "sofu.wash.\(id)", content: content,
                                                trigger: UNTimeIntervalNotificationTrigger(timeInterval: fire, repeats: false))
                try? await center.add(req)
            }
        }
    }
}
