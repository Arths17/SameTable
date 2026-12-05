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
    /// The push relay's address, once it's deployed (docs/instant-block.md). nil means: no push, locks arrive when the app is opened.
    static let pushRelayURL: URL? = nil
    static let supportEmail = "support@offlimits.example"   // TODO: replace before App Review (guideline 1.2 wants contact info)
    static let inviteScheme = "offlimits"
}
