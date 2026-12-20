// Synthetic inputs for the production request and completion guards. No images or providers.
@MainActor enum DirectionAdvisor {
    struct Input {
        let wardrobe: [String], portrait: String, gender: String, hair: String
        let ownStyle: String, persona: String, finishing: [String]
    }
    static var pending: [CheckedContinuation<Void, Error>] = []
    static var inputs: [Input] = []
    static func advise(_ input: Input) async throws {
        inputs.append(input)
        try await withCheckedThrowingContinuation { pending.append($0) }
    }
}
extension Store {
    var needsNewDirections: Bool { true }
    var genderLabel: String { "" }
    // ADVICE
}
@MainActor func checkAdvice() async {
    let store = Store()
    store.state.styleDNA = "old"
    func start() async -> Task<Void, Never> {
        let count = DirectionAdvisor.pending.count
        let task = Task { await store.buildDirections() }
        while DirectionAdvisor.pending.count == count { await Task.yield() }
        return task
    }
    let old = await start()
    store.state.personalization = false
    store.state.styleDNA = nil
    await store.buildDirections()
    precondition(DirectionAdvisor.inputs.count == 1 && !store.buildingDirections)
    store.state.personalization = true
    let retired = !store.buildingDirections
    let retry = retired ? await start() : nil
    DirectionAdvisor.pending.removeFirst().resume()
    await old.value
    precondition(store.accepted.isEmpty, "old learned advice committed after off/on")
    precondition(retired && store.buildingDirections)
    store.state.profile.finishing = ["hair"]
    DirectionAdvisor.pending.removeFirst().resume(throwing: CancellationError())
    await retry?.value
    precondition(store.tryOnFailed.isEmpty && !store.buildingDirections)
    let changed = await start()
    store.state.styleDNA = "new"
    DirectionAdvisor.pending.removeFirst().resume()
    await changed.value
    precondition(store.accepted.isEmpty)
    let same = await start()
    store.state.personalization = false
    store.state.personalization = true
    DirectionAdvisor.pending.removeFirst().resume()
    await same.value
    precondition(store.accepted.isEmpty && !store.buildingDirections)
    let fresh = await start()
    store.state.styleDNA = "new"
    DirectionAdvisor.pending.removeFirst().resume()
    await fresh.value
    precondition(store.accepted == ["new"] && DirectionAdvisor.inputs.last?.finishing == ["hair"])
    print("PASS: direction advice retirement, retry ownership, changed preference, unchanged success")
}
