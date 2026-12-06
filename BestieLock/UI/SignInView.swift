import SwiftUI

struct SignInView: View {
    @Environment(AppModel.self) private var model
    @State private var creating = true
    @State private var name = ""
    @State private var email = ""
    @State private var password = ""
    @State private var busy = false

    private var ready: Bool {
        !email.isEmpty && password.count >= 6 && (!creating || !name.trimmingCharacters(in: .whitespaces).isEmpty)
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Theme.Space.l) {
                Text("SameTable").font(Theme.display).foregroundStyle(Theme.ink).padding(.top, Theme.Space.xxl)
                Text("A late-night library with your friends.").font(Theme.hand(30, relativeTo: .title)).foregroundStyle(Theme.ink)
                PencilLine(seed: "signin").stroke(Theme.amber, lineWidth: 2).frame(width: 160, height: 5)
                Text("Pull up a chair with people you know, say what you'll finish, and tell each other how it went.")
                    .font(Theme.body).foregroundStyle(Theme.inkSoft).padding(.bottom, Theme.Space.s)

                Picker("", selection: $creating) {
                    Text("New here").tag(true)
                    Text("I have an account").tag(false)
                }
                .pickerStyle(.segmented)

                if creating { TextField("First name", text: $name).textContentType(.givenName).paperField("name") }
                TextField("Email", text: $email)
                    .textContentType(.emailAddress).keyboardType(.emailAddress)
                    .textInputAutocapitalization(.never).autocorrectionDisabled().paperField("email")
                SecureField("Password (6+ characters)", text: $password)
                    .textContentType(.password)   // not .newPassword: iOS then covers the screen with a "Use Strong Password?" sheet that blocks sign-up
                    .paperField("password")

                Button(creating ? "Make my account" : "Sign in") {
                    busy = true
                    Task {
                        _ = await model.attempt {
                            if creating { try await model.backend.signUp(email: email, password: password, displayName: name.trimmingCharacters(in: .whitespaces)) }
                            else { try await model.backend.signIn(email: email, password: password) }
                        }
                        busy = false
                    }
                }
                .buttonStyle(PrimaryButtonStyle())
                .disabled(!ready || busy)
                .padding(.top, Theme.Space.s)

                if !creating {
                    Button("Forgot password?") {
                        Task {
                            if await model.attempt({ try await model.backend.sendPasswordReset(email: email) }) { model.errorText = "Check your email." }
                        }
                    }
                    .buttonStyle(QuietButtonStyle()).font(.footnote).disabled(email.isEmpty)
                }
                Text("For small private groups of people who already know each other.")
                    .font(.footnote).foregroundStyle(Theme.inkSoft).padding(.top, Theme.Space.l)
            }
            .padding(Theme.Space.xl)
        }
        .scrollDismissesKeyboard(.interactively)
        .background(PaperBackground(lamp: 0.6))
        // Never keep someone's email or password around after they sign out.
        .onAppear { name = ""; email = ""; password = "" }
        .onDisappear { name = ""; email = ""; password = "" }
    }
}

struct UsernameView: View {
    @Environment(AppModel.self) private var model
    @State private var username = ""
    @State private var busy = false

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Space.l) {
            Text("What should we write on your chair?").font(Theme.display).foregroundStyle(Theme.ink)
            Text("Friends find you with this. 3 to 20 letters, numbers, _ or .").foregroundStyle(Theme.inkSoft)
            TextField("username", text: $username)
                .textInputAutocapitalization(.never).autocorrectionDisabled()
                .font(Theme.hand(30, relativeTo: .title)).paperField("username")
            Button("That's me") {
                busy = true
                Task {
                    _ = await model.attempt { try await model.backend.claimUsername(username) }
                    busy = false
                }
            }
            .buttonStyle(PrimaryButtonStyle())
            .disabled(busy || username.isEmpty)
            Spacer()
        }
        .padding(Theme.Space.xl)
        .background(PaperBackground(lamp: 0.4))
    }
}
