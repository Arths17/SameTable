import Foundation

/// Accounts, friends, blocks. `MockBackend` keeps it in memory; `FirebaseBackend` talks to Firestore and Cloud Functions.
/// The backend pushes whole `Snapshot`s so the app has one source of truth.
protocol BackendService: AnyObject {
    func start(onUpdate: @escaping (Snapshot) -> Void)

    // Accounts
    var signedIn: Bool { get }
    func signUp(email: String, password: String, displayName: String) async throws
    func signIn(email: String, password: String) async throws
    func sendPasswordReset(email: String) async throws
    /// Writes the profile documents for a signed-in account that doesn't have them yet. Safe to call again.
    func finishProfile() async throws
    func claimUsername(_ raw: String) async throws
    func signOut()
    /// Needs the password again: Firebase only deletes an account that signed in a moment ago.
    func deleteAccount(password: String) async throws

    // Friends
    func addFriend(usernameOrCode: String) async throws
    func respondToFriendRequest(from id: String, accept: Bool) async throws
    func removeFriend(_ id: String) async throws
    func setMuted(_ id: String, muted: Bool) async throws
    func report(userId: String, reason: String) async throws

    // Blocks
    /// `groupId` is set when the lock goes through a group; otherwise it's a direct permission between two friends.
    func sendBlock(to id: String, duration: BlockDuration, message: String?, groupId: String?) async throws
    func endBlock(_ blockId: String) async throws          // sender lifts it
    func emergencyUnblock(blockId: String) async throws    // receiver, 2 a day
    func setBlockingEnabled(_ on: Bool) async throws       // receiver switch
    func reportScreenTimeRevoked() async throws

    // Permission: "they may lock me". Each person decides only about themselves.
    func setPermission(for id: String, allow: Bool, choseApps: Bool) async throws  // allow == false takes it back
    /// Ask for a break (a number of minutes) or a full unlock, with an optional short note.
    func requestUnblock(blockId: String, ask: UnblockAsk, message: String?) async throws
    func respondToUnblockRequest(_ id: String, approve: Bool) async throws

    // Groups
    func createGroup(name: String, inviteIds: [String]) async throws
    func respondToGroupInvite(_ groupId: String, accept: Bool) async throws
    func leaveGroup(_ groupId: String) async throws
    func setGroupPermission(groupId: String, memberId: String, allow: Bool, choseApps: Bool) async throws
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
