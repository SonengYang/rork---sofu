import SwiftUI

struct Suitcases: View {
    @Environment(SofuStore.self) private var store
    var start: Date = DateKey.tomorrow

    var body: some View {
        List {
            NavigationLink("安排旅行") { PackingView(trip: PackingTrip(start: DateKey.string(start))) }
            ForEach(store.state.packingTrips) { trip in
                NavigationLink { PackingView(trip: trip) } label: {
                    VStack(alignment: .leading) {
                        Text(trip.destination)
                        Text(trip.start + " — " + (trip.dates.last ?? "")).foregroundStyle(.secondary)
                    }
                }
            }
        }.navigationTitle("行李箱")
    }
}

struct PackingView: View {
    @Environment(SofuStore.self) private var store
    @State var trip: PackingTrip
    @State private var busy = false
    @State private var error = ""
    @State private var job: Task<Void, Never>?
    private var pool: [Item] { trip.pool(store.state.items) }

    var body: some View {
        Form {
            Section {
                TextField("目的地城市", text: $trip.destination)
                DatePicker("出发", selection: Binding(get: { DateKey.date(trip.start) ?? DateKey.today },
                    set: { trip.start = DateKey.string($0) }), displayedComponents: .date)
                Stepper("共 \(trip.count) 天", value: $trip.count, in: 1...14)
                Text("返程 " + (trip.dates.last ?? ""))
            }.disabled(trip.departed || !trip.looks.isEmpty || !trip.packed.isEmpty)
            ForEach(trip.dates, id: \.self) { key in
                Section(key) {
                    requirements(key)
                    if let weather = trip.forecasts[key] {
                        Text(weather.name + " · " + weather.weatherLine)
                    } else { Text("天气未获取").foregroundStyle(.secondary) }
                    if let rows = trip.looks[key] {
                        if rows.isEmpty { Text("暂无符合条件的完整搭配") }
                        ForEach(rows.indices, id: \.self) { i in
                            let row = rows[i]
                            let items = row.ids.compactMap { store.itemsById[$0] }
                            if items.count != row.ids.count || !items.allSatisfy({ $0.inRecPool && (!trip.departed || trip.packed.contains($0.id)) }) {
                                Text("原搭配有不可用单品，请重新安排")
                            } else {
                                DisclosureGroup((i == 0 ? "首选 · " : "备选 · ") + items.map(\.name).joined(separator: "、")) {
                                    Text(row.reason)
                                }
                            }
                        }
                    }
                }
            }
            Section {
                Button(busy ? "正在安排…" : (trip.departed ? "只用已打包衣物调整" : "生成每日搭配")) {
                    busy = true
                    job = Task { await generate() }
                }.disabled(trip.destination.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                if !error.isEmpty { Text(error) }
            }
            if !trip.looks.isEmpty || !trip.packed.isEmpty { checklist }
        }
        .disabled(busy)
        .navigationTitle("行李箱")
        .onDisappear { job?.cancel() }
    }

    @ViewBuilder private func requirements(_ key: String) -> some View {
        Picker("活动", selection: Binding(get: { trip.scenes[key] ?? "日常休闲" }, set: {
            trip.scenes[key] = $0
            trip.looks[key] = nil
        })) {
            ForEach(DressChain.homeScenes, id: \.key) { scene in Text(scene.label).tag(scene.key) }
        }
        Picker("感觉", selection: Binding(get: { trip.goals[key] }, set: {
            trip.goals[key] = $0
            trip.looks[key] = nil
        })) {
            Text("不限").tag(DayIntent?.none)
            ForEach(DressChain.homeGoals, id: \.intent) { goal in Text(goal.label).tag(Optional(goal.intent)) }
        }
        Picker("指定单品", selection: Binding(get: { trip.locks[key] }, set: {
            trip.locks[key] = $0
            trip.looks[key] = nil
        })) {
            Text("不限").tag(String?.none)
            if let id = trip.locks[key], !pool.contains(where: { $0.id == id }) {
                Text("原指定单品不可用").tag(Optional(id))
            }
            ForEach(pool) { item in Text(item.colorName + " " + item.name).tag(Optional(item.id)) }
        }
    }

    @ViewBuilder private var checklist: some View {
        let usage = trip.usage
        let ids = Set(usage.keys).union(trip.packed).sorted()
        Section("打包清单 · 已装 \(trip.packed.count) 件") {
            ForEach(ids, id: \.self) { id in
                let item = store.itemsById[id]
                let days = usage[id]?.plannedDays.map(String.init).joined(separator: "、") ?? ""
                Toggle(isOn: Binding(get: { trip.packed.contains(id) }, set: { checked in
                    if checked { trip.packed.insert(id) } else { trip.packed.remove(id) }
                    save()
                })) {
                    HStack {
                        if let item { Thumb(ref: item.shownImg, tint: item.color, width: 48, height: 48) }
                        VStack(alignment: .leading) {
                            Text(item?.name ?? "原单品已移除")
                            if item?.inRecPool != true { Text("不可用") }
                            else if !days.isEmpty { Text((usage[id]?.requirement == .required ? "必带" : "备选") + " · 第" + days + "天") }
                        }
                    }
                }.disabled(item?.inRecPool != true && !trip.packed.contains(id))
            }
            Text("缺少折叠体积，暂不能估算箱型").foregroundStyle(.secondary)
            if !trip.departed {
                Button("已出发，后续只用已打包衣物") { trip.departed = true; save() }
                    .disabled(trip.packed.isEmpty)
            }
        }
    }

    private func save() {
        if let i = store.state.packingTrips.firstIndex(where: { $0.id == trip.id }) {
            store.state.packingTrips[i] = trip
        } else { store.state.packingTrips.append(trip) }
    }

    private func generate() async {
        defer { busy = false }
        var next = trip
        let items = pool
        let stamp = store.memo("packingRevision") { UUID() }
        do {
            for key in trip.dates {
                try Task.checkCancellation()
                guard let day = DateKey.date(key) else { continue }
                if trip.departed && key < store.todayKey { continue }
                let city = await WeatherService.forecast(place: trip.destination, date: day)
                next.forecasts[key] = city?.forDate == key ? city : nil
                let scene = trip.scenes[key] ?? "日常休闲"
                var plan = DayPlan(date: key, occasion: SofuStore.occasion(forPurpose: scene), occasionText: scene, baseItemIds: [])
                plan.intent = trip.goals[key]
                plan.lockedItemId = trip.locks[key]
                var input = store.fiveInput(plan)
                input.items = items
                input.city = next.forecasts[key] ?? .unknown
                input.lockedItemId = plan.lockedItemId
                let rows = try await LegacyStylingShadowRunner().preflight(plan: plan, input: input,
                    profile: store.state.profile, dna: store.personalDNA, taste: store.effectiveTaste)
                next.looks[key] = LegacyStylingShadowRunner.homeChoices(from: rows)
            }
            try Task.checkCancellation()
            guard stamp == store.memo("packingRevision", { UUID() }) else {
                error = "资料有变化，请重新安排"
                return
            }
            trip = next
            save()
            error = ""
        } catch { self.error = "未能完成，请重试" }
    }
}
