import SwiftUI

struct SignInView: View {
    @Environment(AppModel.self) private var model
    @State private var creating = true
    @State private var name = ""
    @State private var email = ""
    @State private var password = ""
    @State private var birthYear = ""
    @State private var busy = false
    @State private var blocked = AgeGate.blockedThisRun

    private var ready: Bool {
        !email.isEmpty && password.count >= 6 && (!creating || (!name.trimmingCharacters(in: .whitespaces).isEmpty && !birthYear.isEmpty))
    }

    var body: some View {
        if blocked { blockedScreen } else { form }
    }

    private var blockedScreen: some View {
        VStack(alignment: .leading, spacing: Theme.Space.l) {
            Spacer()
            NibView(mood: .sigh, cover: 5, size: 90)
            Text("Sorry, we can't make an account for you.").font(Theme.display).foregroundStyle(Theme.ink)
            Spacer()
        }
        .padding(Theme.Space.xl).frame(maxWidth: .infinity, alignment: .leading)
        .background(PaperBackground(lamp: 0.2))
    }

    private var form: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Theme.Space.l) {
                Text("SameTable").font(Theme.display).foregroundStyle(Theme.ink).padding(.top, Theme.Space.xxl)
                Text("Lock in together.").font(Theme.hand(30, relativeTo: .title)).foregroundStyle(Theme.ink)
                PencilLine(seed: "signin").stroke(Theme.amber, lineWidth: 2).frame(width: 160, height: 5)
                Text("Choose one thing, make a little room to focus, and tell Nib how it went. Keep a private table with people you know, even when you study at different times.")
                    .font(Theme.body).foregroundStyle(Theme.inkSoft).padding(.bottom, Theme.Space.s)

                if !model.guestAccess {
                    TextField("Year you were born", text: $birthYear).keyboardType(.numberPad).paperField("guestyear")
                    Button("Focus without an account") {
                        switch AgeGate.check(birthYear) {
                        case .invalid: model.errorText = "Enter the year you were born first."
                        case .tooYoung:
                            AgeGate.blockedThisRun = true; blocked = true
                            name = ""; email = ""; password = ""; birthYear = ""
                        case .ok:
                            UserDefaults.standard.set(true, forKey: "focus.guestAccess")
                            model.guestAccess = true
                        }
                    }
                    .buttonStyle(OutlineButtonStyle())
                    Text("Your personal focus stays on this phone. Core focus, commitments and standard nook rewards are free. You can add friends later.").font(.footnote).foregroundStyle(Theme.inkSoft)
                }

                Picker("", selection: $creating) {
                    Text("New here").tag(true)
                    Text("I have an account").tag(false)
                }
                .pickerStyle(.segmented)

                if creating {
                    TextField("First name", text: $name).textContentType(.givenName).paperField("name")
                    if model.guestAccess {
                        TextField("Year you were born", text: $birthYear).keyboardType(.numberPad).paperField("year")
                    }
                }
                TextField("Email", text: $email)
                    .textContentType(.emailAddress).keyboardType(.emailAddress)
                    .textInputAutocapitalization(.never).autocorrectionDisabled().paperField("email")
                SecureField("Password (6+ characters)", text: $password)
                    .textContentType(.password)   // not .newPassword: iOS then covers the screen with a "Use Strong Password?" sheet that blocks sign-up
                    .paperField("password")

                Button(creating ? "Make my account" : "Sign in") {
                    if creating {
                        switch AgeGate.check(birthYear) {
                        case .invalid: model.errorText = "Enter a four-digit year."; return
                        case .tooYoung:
                            AgeGate.blockedThisRun = true; blocked = true
                            name = ""; email = ""; password = ""; birthYear = ""    // nothing is sent or kept
                            return
                        case .ok: break
                        }
                    }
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
        .onAppear { name = ""; email = ""; password = ""; birthYear = "" }
        .onDisappear { name = ""; email = ""; password = ""; birthYear = "" }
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
