import Foundation

/// Accounts, friends, blocks. `MockBackend` keeps it in memory; `FirebaseBackend` talks to Firestore and Cloud Functions.
/// The backend pushes whole `Snapshot`s so the app has one source of truth.
protocol BackendService: AnyObject {
    func start(onUpdate: @escaping (Snapshot) -> Void)

    // Accounts
    var signedIn: Bool { get }
    func signInForDevelopment(name: String) async throws
    func signInWithApple(idToken: String, rawNonce: String) async throws
    func claimUsername(_ raw: String) async throws
    func signOut()
    func deleteAccount() async throws

    // Friends
    func addFriend(usernameOrCode: String) async throws
    func respondToFriendRequest(from id: String, accept: Bool) async throws
    func removeFriend(_ id: String) async throws
    func setMuted(_ id: String, muted: Bool) async throws
    func report(userId: String, reason: String) async throws

    // Blocks
    func sendBlock(to id: String, duration: BlockDuration, message: String?) async throws
    func endBlock(_ blockId: String) async throws          // sender lifts it
    func emergencyUnblock(blockId: String) async throws    // receiver, 2 a day
    func setBlockingEnabled(_ on: Bool) async throws       // receiver switch
    func reportScreenTimeRevoked() async throws

    // Partners
    func setPartnership(with id: String, agree: Bool, choseApps: Bool) async throws  // agree == false: unpair
    func requestUnblock(blockId: String, ask: UnblockAsk) async throws
    func respondToUnblockRequest(_ id: String, approve: Bool) async throws
}

enum BackendError: LocalizedError {
    case notSignedIn
    case usernameTaken
    case invalidUsername
    case userNotFound
    case alreadyFriends
    case notImplemented(String)
    case message(String)

    var errorDescription: String? {
        switch self {
        case .notSignedIn: return "Sign in first."
        case .usernameTaken: return "Someone has that one."
        case .invalidUsername: return "3 to 20 letters, numbers, _ or ."
        case .userNotFound: return "Couldn't find them."
        case .alreadyFriends: return "Already friends."
        case .notImplemented(let s): return "\(s) isn't wired up yet."
        case .message(let s): return s
        }
    }
}
