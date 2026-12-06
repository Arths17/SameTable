import SwiftUI

/// Everything about actually shielding apps on THIS phone sits behind this protocol.
/// `MockBlockingService` pretends. `ScreenTimeBlockingService` (needs the Family Controls entitlement) does it for real.
enum BlockingAuthorization: Equatable {
    case notDetermined
    case approved
    case denied
    /// Mock mode, or a build without the entitlement.
    case unavailable
}

protocol BlockingService: AnyObject {
    var authorization: BlockingAuthorization { get }
    /// Re-reads the real state. Call on every foreground. Returns true if it just got worse (approved to not approved).
    func refreshAuthorization() -> Bool
    func requestAuthorization() async -> BlockingAuthorization

    /// How many apps and categories the user allowed in this scope. Never the tokens themselves.
    func selectionCount(for scope: SelectionScope) -> Int
    /// The picker the user uses to choose what this scope may block.
    func picker(for scope: SelectionScope, onChange: @escaping () -> Void) -> AnyView

    /// Puts shields up until `block.expiresAt`, and arranges for them to come down by themselves at that time.
    func apply(_ block: AppliedBlock) throws
    /// Takes all shields down.
    func release(sessionId: String)
    func wasReleased(sessionId: String) -> Bool
    func clear()
    /// Takes shields down now and puts them back at `until`.
    func pause(_ block: AppliedBlock, until: Date) throws
    var appliedBlock: AppliedBlock? { get }
}

enum BlockingError: LocalizedError {
    case notAuthorized
    case nothingSelected
    case sharedStorageUnavailable
    var errorDescription: String? {
        switch self {
        case .notAuthorized: return "Screen Time access is off."
        case .nothingSelected: return "No apps chosen for this."
        case .sharedStorageUnavailable: return "The shared Screen Time storage isn't available. Check this build's App Group signing."
        }
    }
}

// MARK: - Mock

/// Pretends to block. Lets all the screens and flows be built and tested without the Family Controls entitlement.
@Observable
final class MockBlockingService: BlockingService {
    private(set) var authorization: BlockingAuthorization = .unavailable
    private(set) var appliedBlock: AppliedBlock?
    private(set) var pausedUntil: Date?
    private var counts: [String: Int]

    static let fakeApps = ["Instagram", "TikTok", "YouTube", "Reddit", "X", "Snapchat", "Discord", "Netflix"]
    private let defaults = UserDefaults.standard

    init() {
        counts = (UserDefaults.standard.dictionary(forKey: "mock.selection") as? [String: Int]) ?? [:]
    }

    func refreshAuthorization() -> Bool { false }
    func requestAuthorization() async -> BlockingAuthorization { authorization }

    func selectionCount(for scope: SelectionScope) -> Int {
        let chosen = defaults.stringArray(forKey: "mock.apps.\(scope.key)") ?? []
        return chosen.count
    }

    func picker(for scope: SelectionScope, onChange: @escaping () -> Void) -> AnyView {
        AnyView(MockPicker(scope: scope, onChange: onChange))
    }

    func apply(_ block: AppliedBlock) throws {
        guard selectionCount(for: block.scope) > 0 else { throw BlockingError.nothingSelected }
        appliedBlock = block
        pausedUntil = nil
    }

    func release(sessionId: String) { defaults.set(sessionId, forKey: "mock.releasedSession"); clear() }
    func wasReleased(sessionId: String) -> Bool { defaults.string(forKey: "mock.releasedSession") == sessionId }
    func clear() { appliedBlock = nil; pausedUntil = nil }

    func pause(_ block: AppliedBlock, until: Date) throws {
        appliedBlock = block
        pausedUntil = until
    }
}

private struct MockPicker: View {
    let scope: SelectionScope
    let onChange: () -> Void
    @State private var chosen: Set<String> = []

    var body: some View {
        List(MockBlockingService.fakeApps, id: \.self) { app in
            Button {
                if chosen.contains(app) { chosen.remove(app) } else { chosen.insert(app) }
                UserDefaults.standard.set(Array(chosen), forKey: "mock.apps.\(scope.key)")
                onChange()
            } label: {
                HStack {
                    Text(app).foregroundStyle(Theme.ink)
                    Spacer()
                    if chosen.contains(app) { Image(systemName: "checkmark").foregroundStyle(Theme.green) }
                }
            }
            .accessibilityAddTraits(chosen.contains(app) ? .isSelected : [])
        }
        .listStyle(.plain)
        .onAppear { chosen = Set(UserDefaults.standard.stringArray(forKey: "mock.apps.\(scope.key)") ?? []) }
    }
}
