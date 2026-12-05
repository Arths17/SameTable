import Foundation

/// Switches that change as accounts and entitlements become available. See docs/setup.md.
enum AppConfig {
    /// true until Firebase is added and GoogleService-Info.plist is in the app (setup.md, part 2).
    static var useMockBackend: Bool {
        #if canImport(FirebaseCore)
        return false
        #else
        return true
        #endif
    }
    /// Needs the Family Controls capability on a paid team (setup.md, part 1). Flip to true after that works.
    static let useRealBlocking = false
    /// Needs the Sign in with Apple capability on a paid team.
    static let appleSignInEnabled = false
    /// Development-only sign-in. Compiled out of Release builds.
    static var developmentSignInEnabled: Bool {
        #if DEBUG
        return true
        #else
        return false
        #endif
    }
    static let supportEmail = "support@bestielock.example"   // TODO: replace before App Review (guideline 1.2 wants contact info)
    static let inviteScheme = "bestielock"
}
