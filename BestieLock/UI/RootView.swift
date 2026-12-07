import SwiftUI

struct RootView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        Group {
            if !model.isAuthed && !model.guestAccess {
                SignInView()
            } else if model.isAuthed && !model.signedIn {
                FinishingAccountView()
            } else if model.needsUsername {
                UsernameView()
            } else {
                MainTabs()
            }
        }
        .background(PaperBackground())
        .fullScreenCover(isPresented: Binding(
            get: { (model.signedIn || (!model.backend.signedIn && model.guestAccess)) && model.participation != nil && !model.studyHidden },
            set: { if !$0 { model.studyHidden = true } })) { StudyingView() }
        .overlay(alignment: .top) { ErrorBanner() }
    }
}

/// Shown when you're signed in but the profile isn't there yet (account made halfway, or the network dropped).
struct FinishingAccountView: View {
    @Environment(AppModel.self) private var model
    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Space.l) {
            Spacer()
            if let err = model.snapshot.setupError {
                Text("Couldn't finish your account").font(Theme.display).foregroundStyle(Theme.ink)
                Text(err).foregroundStyle(Theme.inkSoft)
                Button("Try again") { model.retrySetup() }.buttonStyle(PrimaryButtonStyle())
            } else {
                ProgressView()
                Text("Setting out your chair…").font(Theme.title).foregroundStyle(Theme.ink)
            }
            Button("Sign out") { model.signOut() }.buttonStyle(QuietButtonStyle())
            Spacer()
        }
        .padding(Theme.Space.xl)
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
                .foregroundStyle(Color(light: 0x2B2118, dark: 0x1A120A))
                .padding(Theme.Space.m)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Theme.amber)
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

private struct LinkedDestination: Identifiable {
    let id = UUID()
    let route: AppRoute
}
struct MainTabs: View {
    @Environment(AppModel.self) private var model
    @State private var linked: LinkedDestination?
    @State private var selectedTab = 0
    var body: some View {
        TabView(selection: $selectedTab) {
            NavigationStack { TablesView() }
                .tabItem { Label("Home", systemImage: "chair.lounge") }
                .badge(model.tableInvites.count).tag(0)
            NavigationStack { if model.signedIn { FriendsView() } else { SignInView() } }
                .tabItem { Label("Friends", systemImage: "person.2") }
                .badge(model.incomingRequests.count).tag(1)
            NavigationStack { SettingsView() }
                .tabItem { Label("Settings", systemImage: "gearshape") }.tag(2)
        }
        .onChange(of: model.route, initial: true) { _, route in
            guard let route else { return }
            model.route = nil
            selectedTab = 0
            switch route {
            case .resume:
                if model.participation != nil { model.studyHidden = false }
            case .home: break
            case .focus where model.participation != nil: model.studyHidden = false
            default: linked = LinkedDestination(route: route)
            }
        }
        .sheet(item: $linked, onDismiss: { model.revealStudy() }) { destination in
            NavigationStack {
                switch destination.route {
                case .focus(let minutes): PullUpChairView(table: nil, initialMinutes: minutes)
                case .friend(let code):
                    if model.signedIn { FriendsView(invitationCode: code).toolbar { Button("Done") { linked = nil } } }
                    else { SignInView().toolbar { Button("Cancel") { linked = nil } } }
                case .table(let id):
                    if !model.signedIn { SignInView().toolbar { Button("Cancel") { linked = nil } } }
                    else if model.tables.contains(where: { $0.id == id }) { TableView(tableId: id).toolbar { Button("Done") { linked = nil } } }
                    else {
                        VStack(spacing: 16) {
                            Text("A private table").font(Theme.title)
                            Text("A link doesn't grant access. Ask your friend for a table invitation, then accept it on Home.")
                            Button("Back to Home") { linked = nil }
                        }.padding()
                    }
                default: EmptyView()
                }
            }.withErrorBanner()
        }
    }
}
