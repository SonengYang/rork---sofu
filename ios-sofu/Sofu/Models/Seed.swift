import Foundation

/// Item builder, makeup look texts and the fresh state after onboarding.
enum Seed {
    static func item(_ id: String, _ name: String, _ slot: Slot, _ color: String, _ colorName: String,
                     _ tone: ColorTone, accent: Bool = false, style: [String] = [], tags: [String] = [],
                     f: Int, temp: ClosedRange<Int>, owned: Bool = true, img: String? = nil, price: Int? = nil,
                     line: String = "unisex") -> Item {
        Item(id: id, name: name, slot: slot, color: color, colorName: colorName, tone: tone, isAccent: accent,
             style: [], tags: tags, formality: f, minTemp: temp.lowerBound, maxTemp: temp.upperBound,
             owned: owned, img: img ?? "symbol:\(slot.symbol)", source: nil, price: price, line: line)
    }

    static let looks: [MakeupLook] = [
        MakeupLook(id: "none", name: "素颜", img: "makeup_none", steps: "只做保湿和防晒，眉毛用眉刷顺一遍，不上色。", minutes: 2, lipColor: "无", intensity: 0),
        MakeupLook(id: "commute", name: "通勤淡妆", img: "makeup_commute", steps: "底妆薄到还能看见毛孔，重点只有两处：眉形修顺、唇用裸粉。", minutes: 6, lipColor: "裸粉", intensity: 1),
        MakeupLook(id: "date", name: "约会妆", img: "makeup_date", steps: "腮红打在颧骨偏上，眼窝只铺一层暖棕，唇用玫瑰豆沙薄涂两遍。", minutes: 12, lipColor: "玫瑰豆沙", intensity: 2),
        MakeupLook(id: "redlip", name: "正式红唇", img: "makeup_redlip", steps: "眼线只拉到眼尾，其余全部收住，唇用正红先描边再填满。", minutes: 15, lipColor: "正红", intensity: 3),
        MakeupLook(id: "weekend", name: "周末清透", img: "makeup_weekend", steps: "用润色乳代替粉底，脸颊点桃色膏状腮红，唇只涂有色润唇膏。", minutes: 5, lipColor: "有色润唇", intensity: 1),
    ]

    /// A fresh wardrobe: only what the user ticked or photographed. No invented history.
    static func initialState(items: [Item], taste: TasteProfile, profile: Profile, previous: AppState, today: Date = .now) -> AppState {
        var state = AppState()
        state.items = items
        state.taste = taste
        state.profile = profile
        state.firstUse = DateKey.string(today)
        state.aiConsent = previous.aiConsent
        state.photoConsent = previous.photoConsent
        state.curatorConsent = previous.curatorConsent
        state.portraitConsent = previous.portraitConsent
        state.liveCity = previous.liveCity
        state.forecast = previous.forecast
        state.trends = previous.trends
        state.trendsDate = previous.trendsDate
        state.personalization = previous.personalization
        state.onboarded = true
        return state
    }
}

nonisolated enum DateKey {
    static let formatter: DateFormatter = {
        let f = DateFormatter()
        f.calendar = Calendar(identifier: .gregorian)
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM-dd"
        return f
    }()

    static func string(_ date: Date) -> String { formatter.string(from: date) }
    static func date(_ key: String) -> Date? {
        if let date = formatter.date(from: key) { return date }
        // Some time zones advance at midnight. Recover only a real local day
        // whose first valid instant round-trips to the exact persisted key.
        guard key.utf8.count == 10 else { return nil }
        let parts = key.split(separator: "-")
        guard parts.count == 3, let year = Int(parts[0]), let month = Int(parts[1]),
              let day = Int(parts[2]), (1...9999).contains(year), (1...12).contains(month),
              (1...31).contains(day) else { return nil }
        let calendar = Calendar(identifier: .gregorian)
        guard let noon = calendar.date(from: DateComponents(year: year, month: month, day: day, hour: 12)),
              string(noon) == key else { return nil }
        return calendar.startOfDay(for: noon)
    }

    static var tomorrow: Date { Calendar.current.date(byAdding: .day, value: 1, to: .now) ?? .now }
    static var today: Date { Calendar.current.startOfDay(for: .now) }
    static func add(_ days: Int, to date: Date = .now) -> Date {
        Calendar.current.date(byAdding: .day, value: days, to: Calendar.current.startOfDay(for: date)) ?? date
    }

    static func headline(_ date: Date) -> String {
        let cal = Calendar.current
        let m = cal.component(.month, from: date)
        let d = cal.component(.day, from: date)
        let weekdays = ["周日", "周一", "周二", "周三", "周四", "周五", "周六"]
        let w = weekdays[cal.component(.weekday, from: date) - 1]
        return "\(m)月\(d)日 \(w)"
    }
}
