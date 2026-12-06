import Foundation

/// Accounts, friends, tables. `MockBackend` keeps it in memory; `FirebaseBackend` talks to Firestore (free Spark plan, no server code).
/// The backend pushes whole `Snapshot`s so the app has one source of truth.
protocol BackendService: AnyObject {
    func start(onUpdate: @escaping (Snapshot) -> Void)

    // Accounts
    var signedIn: Bool { get }
    var userID: String? { get }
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
    /// Goes to the admin-only reports collection. `excerpt` keeps a copy of the reported message or goal.
    func report(userId: String, reason: String, kind: ReportKind, groupId: String?, excerpt: String?) async throws
    /// Hides them from me, stops them messaging me or asking to be friends, and ends any friendship.
    func block(_ userId: String) async throws
    func unblock(_ userId: String) async throws

    // Tables (2 to 6 friends)
    func createTable(name: String, inviteIds: [String]) async throws
    func respondToTableInvite(_ tableId: String, accept: Bool) async throws
    func leaveTable(_ tableId: String) async throws
    /// Friends' "still here" beats are only read while a table screen is open (saves the free read quota). nil = none open.
    func watchTable(_ tableId: String?)

    // Shared accountability: bounded fetches, no permanent additional listeners.
    func cooperation(tableID: String, afterID: String?) async throws -> CooperationSnapshot
    func createCommitment(_ commitment: FocusCommitment) async throws
    func joinCommitment(tableID: String, commitmentID: String) async throws
    func recordCommitment(_ entry: CommitmentEntry) async throws
    func decorateNook(tableID: String, style: NookStyle, legacyUserID: String?) async throws
    func changeCommitment(tableID: String, commitmentID: String, audience: [String], archived: Bool) async throws

    // Sessions
    func startSession(tableId: String, minutes: Int, goal: String, lockedMyself: Bool) async throws -> String
    func sitDown(tableId: String, goal: String, lockedMyself: Bool) async throws -> String
    func beat(tableId: String, sessionId: String) async throws
    func checkOut(tableId: String, sessionId: String, outcome: Outcome, note: String, studiedMinutes: Int) async throws
    func closeTable(tableId: String) async throws
    func send(_ kind: NoteKind, to id: String, in tableId: String, text: String) async throws
    func deleteNote(_ noteId: String, in tableId: String) async throws
    func recap(tableId: String) async throws -> Recap
}

enum BackendError: LocalizedError {
    case notSignedIn
    case usernameTaken
    case invalidUsername
    case userNotFound
    case alreadyFriends
    case message(String)

    var errorDescription: String? {
        switch self {
        case .notSignedIn: return "Sign in first."
        case .usernameTaken: return "Someone has that one."
        case .invalidUsername: return "3 to 20 letters, numbers, _ or ."
        case .userNotFound: return "Couldn't find them."
        case .alreadyFriends: return "Already friends."
        case .message(let s): return s
        }
    }
}
