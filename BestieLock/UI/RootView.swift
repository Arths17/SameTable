import SwiftUI

struct RootView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        @Bindable var model = model
        Group {
            if !model.isAuthed {
                SignInView()
            } else if !model.signedIn {
                FinishingAccountView()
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

/// Shown when you're signed in but the profile isn't there yet (account made halfway, or the network dropped).
struct FinishingAccountView: View {
    @Environment(AppModel.self) private var model
    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Spacer()
            if let err = model.snapshot.setupError {
                Text("Couldn't finish your account").font(Theme.display).foregroundStyle(Theme.ink)
                Text(err).foregroundStyle(Theme.slate)
                Button("Try again") { model.retrySetup() }.buttonStyle(PrimaryButtonStyle())
            } else {
                ProgressView()
                Text("Finishing your account…").font(Theme.title).foregroundStyle(Theme.ink)
            }
            Button("Sign out") { model.signOut() }.buttonStyle(QuietButtonStyle())
            Spacer()
        }
        .padding(24)
    }
}

extension View {
    /// Sheets sit above the app's own banner, so each one shows errors itself.
    func withErrorBanner() -> some View { overlay(alignment: .top) { ErrorBanner() } }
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
