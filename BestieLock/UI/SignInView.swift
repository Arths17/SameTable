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
            VStack(alignment: .leading, spacing: 18) {
                LatchView(progress: 1, height: 40).frame(maxWidth: 240).padding(.top, 24)
                Text("Offlimits").font(Theme.displayBig).foregroundStyle(Theme.ink)
                Text("Lock your friends out of their apps for a bit. They can do it to you too, if you let them.")
                    .font(Theme.body).foregroundStyle(Theme.slate)

                VStack(alignment: .leading, spacing: 12) {
                    Picker("", selection: $creating) {
                        Text("New here").tag(true)
                        Text("I have an account").tag(false)
                    }
                    .pickerStyle(.segmented)

                    if creating {
                        field("First name", text: $name).textContentType(.givenName)
                    }
                    field("Email", text: $email)
                        .textContentType(.emailAddress).keyboardType(.emailAddress)
                        .textInputAutocapitalization(.never).autocorrectionDisabled()
                    SecureField("Password (6+ characters)", text: $password)
                        .textContentType(.password)   // not .newPassword: iOS then covers the screen with a "Use Strong Password?" sheet that blocks sign-up
                        .padding(12)
                        .overlay(RoundedRectangle(cornerRadius: 10).stroke(Theme.rule, lineWidth: 1.5))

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
                    .opacity(ready ? 1 : 0.5)

                    if !creating {
                        Button("Forgot password?") {
                            Task {
                                if await model.attempt({ try await model.backend.sendPasswordReset(email: email) }) {
                                    model.errorText = "Check your email."
                                }
                            }
                        }
                        .font(.footnote).foregroundStyle(Theme.slate)
                        .disabled(email.isEmpty)
                    }
                }
            }
            .padding(24)
        }
        .scrollDismissesKeyboard(.interactively)
        // Never keep someone's email or password around after they sign out.
        .onAppear { name = ""; email = ""; password = "" }
        .onDisappear { name = ""; email = ""; password = "" }
    }

    private func field(_ title: String, text: Binding<String>) -> some View {
        TextField(title, text: text)
            .padding(12)
            .overlay(RoundedRectangle(cornerRadius: 10).stroke(Theme.rule, lineWidth: 1.5))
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
