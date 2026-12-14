import Foundation
import UserNotifications

/// 任务四：脏衣篓确认流转与 48 小时洗护冷却。
/// clean →（丢进脏衣篓 / 脏污满 100）→ dirty →（勾选确认送洗）→ washing →（满 48 小时自动）→ clean
///                                       dirty →（还能再穿 / 没勾选就退出）→ clean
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

    /// 冷却检查：洗护满 48 小时的自动回到干净；没有开始时间的老数据从现在开始计时。返回放回衣橱的单品。
    @discardableResult
    func releaseWashed(now: Date = .now) -> [Item] {
        var back: [Item] = []
        for i in state.items.indices where state.items[i].status == .washing {
            guard let t = state.items[i].washStartTime else {
                state.items[i].washStartTime = now.timeIntervalSince1970
                continue
            }
            if now.timeIntervalSince1970 - t >= Item.washCooldown {
                state.items[i].status = .clean
                back.append(state.items[i])
            }
        }
        if !back.isEmpty { logWrite("wash_done \(back.map(\.id).joined(separator: ","))") }
        return back
    }

    /// 本地推送：冷却结束时提示。没授权就不提示，冷却照样按时间算。
    private func scheduleWashReminders(_ items: [Item]) {
        guard !items.isEmpty else { return }
        let list = items.map { ($0.id, $0.name, $0.washStartTime ?? Date.now.timeIntervalSince1970) }
        Task {
            let center = UNUserNotificationCenter.current()
            let granted = (try? await center.requestAuthorization(options: [.alert, .sound])) ?? false
            guard granted else { return }
            for (id, name, start) in list {
                let content = UNMutableNotificationContent()
                content.title = "洗护完成"
                content.body = "你的【\(name)】洗护冷却完毕，已放回衣橱。"
                let fire = max(1, start + Item.washCooldown - Date.now.timeIntervalSince1970)
                let req = UNNotificationRequest(identifier: "sofu.wash.\(id)", content: content,
                                                trigger: UNTimeIntervalNotificationTrigger(timeInterval: fire, repeats: false))
                try? await center.add(req)
            }
        }
    }
}
