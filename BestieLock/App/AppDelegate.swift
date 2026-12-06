import UIKit
#if canImport(FirebaseCore)
import FirebaseCore
#endif

/// Firebase start-up. (No push: SameTable has no server to send it.)
final class AppDelegate: NSObject, UIApplicationDelegate {
    func application(_ application: UIApplication,
                     didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil) -> Bool {
        #if DEBUG
        if ProcessInfo.processInfo.arguments.contains("-focusPreview") { return true }
        #endif
        #if canImport(FirebaseCore)
        if FirebaseApp.app() == nil { FirebaseApp.configure() }
        #endif
        return true
    }
}
