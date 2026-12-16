import SwiftUI

#if DEBUG && SOFU_OFFLINE_TEST_HOST
// Unit tests need the application module, without onboarding, account or sync tasks.
@main
struct OfflineTestHost: App {
    var body: some Scene { WindowGroup { Color.clear } }
}
#else
@main
struct SofuApp: App {
    @State private var store: SofuStore
    @State private var account: AccountStore
    @State private var sync: CloudSync

    init() {
        SerifFont.register()
        let store = SofuStore()
        let account = AccountStore()
        _store = State(initialValue: store)
        _account = State(initialValue: account)
        _sync = State(initialValue: CloudSync(store: store, account: account))
    }

    var body: some Scene {
        WindowGroup {
            ContentView()
                .environment(store)
                .environment(account)
                .environment(sync)
                .task {
                    await account.refresh()
                    await sync.refresh()
                }
                .preferredColorScheme(.light)
        }
    }
}
#endif
