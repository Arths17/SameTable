import SwiftUI
import AuthenticationServices

struct SignInView: View {
    @Environment(AppModel.self) private var model
    @State private var name = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            Spacer(minLength: 24)
            LatchView(progress: 1, height: 40).frame(maxWidth: 240)
            Text("BestieLock")
                .font(Theme.displayBig).foregroundStyle(Theme.ink)
            Text("Lock your friends out of their apps for a bit. They can do it to you too.")
                .font(Theme.body).foregroundStyle(Theme.slate)
            Spacer()

            if AppConfig.appleSignInEnabled {
                SignInWithAppleButton(.continue) { _ in } onCompletion: { _ in
                    // Wired to FirebaseBackend.signInWithApple once the paid team is active (docs/setup.md, part 3).
                }
                .signInWithAppleButtonStyle(.black)
                .frame(height: 50)
            }

            if AppConfig.developmentSignInEnabled {
                VStack(alignment: .leading, spacing: 10) {
                    Label2("Development sign-in")
                    TextField("Your name", text: $name)
                        .textContentType(.givenName)
                        .padding(12)
                        .overlay(RoundedRectangle(cornerRadius: 10).stroke(Theme.rule, lineWidth: 1.5))
                    Button("Continue") {
                        let n = name.trimmingCharacters(in: .whitespaces)
                        model.run { try await model.backend.signInForDevelopment(name: n.isEmpty ? "Me" : n) }
                    }
                    .buttonStyle(PrimaryButtonStyle())
                    Text("Only in test builds. The real app uses Sign in with Apple.")
                        .font(.footnote).foregroundStyle(Theme.slate)
                }
            }
        }
        .padding(24)
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

struct UsernameView: View {
    @Environment(AppModel.self) private var model
    @State private var username = ""
    @State private var busy = false

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Pick a username")
                .font(Theme.display).foregroundStyle(Theme.ink)
            Text("Friends find you with this. 3 to 20 letters, numbers, _ or .")
                .foregroundStyle(Theme.slate)
            TextField("username", text: $username)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .padding(12)
                .overlay(RoundedRectangle(cornerRadius: 10).stroke(Theme.rule, lineWidth: 1.5))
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
        .padding(24)
    }
}
