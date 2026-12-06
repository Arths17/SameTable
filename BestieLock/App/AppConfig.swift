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
    /// "Lock myself during this session" needs the Family Controls capability. Only ever on your own phone.
    static let useRealBlocking = true
    static let supportEmail = "support@sametable.example"   // TODO: replace before App Review (guideline 1.2 wants contact info)
    static let inviteScheme = "sametable"
}
