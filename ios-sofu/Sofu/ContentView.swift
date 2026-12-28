import SwiftUI

/// Root: first-run flow until onboarded, then the four tabs.
struct ContentView: View {
    @Environment(SofuStore.self) private var store
    @Environment(CloudSync.self) private var sync
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        Group {
            if store.state.onboarded {
                MainTabs()
                    .transition(.opacity)
            } else {
                OnboardingView()
                    .transition(.opacity)
            }
        }
        .overlay {
            if case .restoring(let done, let total) = sync.phase {
                RestoringOverlay(done: done, total: total)
                    .transition(.opacity)
            }
        }
        .animation(.smooth(duration: 0.4), value: store.state.onboarded)
        .animation(.smooth(duration: 0.3), value: sync.isRestoring)
        .task { await store.startup() }
        .alert("日常穿搭照", isPresented: Binding(
            get: { store.onboardingPhotoNotice != nil },
            set: { if !$0 { store.onboardingPhotoNotice = nil } }
        )) {
            Button("知道了", role: .cancel) {}
        } message: {
            Text(store.onboardingPhotoNotice ?? "")
        }
        .onChange(of: scenePhase) { _, phase in
            // Back from the background: refresh the weather when it is over an hour old.
            if phase == .active, store.state.onboarded {
                store.releaseWashed()
                Task { await store.refreshWeather() }
            }
            if phase == .active { Task { await sync.refresh() } }
            if phase == .background { sync.flush() }
        }
        .sheet(isPresented: Binding(get: { sync.isChoosing }, set: { _ in })) {
            if case .choosing(let local, let cloud) = sync.phase {
                SyncChoiceSheet(local: local, cloud: cloud)
                    .presentationDetents([.medium, .large])
            }
        }
    }
}

struct MainTabs: View {
    @AppStorage("interfaceArt") private var art = InterfaceArt.botanical
    @Environment(SofuStore.self) private var store

    var body: some View {
        TabView {
            Tab("今日", systemImage: "house") { TodayView() }
            Tab("衣橱", systemImage: "hanger") { WardrobeView() }
            Tab("图鉴", systemImage: "book") { JournalView() }
            Tab("我的", systemImage: "person") { ProfileView() }
        }
        .environment(\.interfaceArt, art)
        .tint(art.accent)
        .sheet(item: Binding(
            get: { store.state.pendingMilestone.map(PendingMilestone.init) },
            set: { item in
                // Swiping the sheet away still records the milestone (without a note);
                // the button path already cleared pending, so this only fires on swipe.
                if item == nil, let id = store.state.pendingMilestone { store.keepMilestone(id, note: "") }
            }
        )) { m in
            MilestoneSheet(milestoneId: m.id)
                .presentationDetents([.medium])
                .presentationDragIndicator(.visible)
        }
        .onAppear { store.checkMilestones() }
    }
}

private struct PendingMilestone: Identifiable {
    let id: String
}
