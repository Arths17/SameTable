import SwiftUI

struct RootView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        @Bindable var model = model
        Group {
            if !model.signedIn {
                SignInView()
            } else if model.needsUsername {
                UsernameView()
            } else {
                MainTabs()
            }
        }
        .background(Theme.paper.ignoresSafeArea())
        .fullScreenCover(isPresented: $model.showLocked) { LockedView() }
        .overlay(alignment: .top) { ErrorBanner() }
    }
}

struct ErrorBanner: View {
    @Environment(AppModel.self) private var model
    var body: some View {
        if let text = model.errorText {
            Text(text)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(Theme.onLatch)
                .padding(12)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Theme.latch)
                .onTapGesture { model.errorText = nil }
                .task(id: text) {
                    try? await Task.sleep(for: .seconds(4))
                    if model.errorText == text { model.errorText = nil }
                }
                .transition(.move(edge: .top))
                .accessibilityAddTraits(.updatesFrequently)
                .onAppear { UIAccessibility.post(notification: .announcement, argument: text) }
        }
    }
}

struct MainTabs: View {
    @Environment(AppModel.self) private var model
    var body: some View {
        TabView {
            NavigationStack { FriendsView() }
                .tabItem { Label("Friends", systemImage: "person.2") }
                .badge(model.incomingRequests.count + model.requestsForMe.count)
            NavigationStack { GroupsView() }
                .tabItem { Label("Groups", systemImage: "person.3") }
                .badge(model.snapshot.groups.filter { $0.iAmInvited }.count)
            NavigationStack { HistoryView() }
                .tabItem { Label("History", systemImage: "clock") }
            NavigationStack { SettingsView() }
                .tabItem { Label("Settings", systemImage: "gearshape") }
        }
        .task { AppDelegate.requestPushPermission() }
    }
}
