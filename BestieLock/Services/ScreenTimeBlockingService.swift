#if canImport(FamilyControls) && canImport(ManagedSettings) && canImport(DeviceActivity)
import SwiftUI
import FamilyControls

/// The real thing. Needs the Family Controls capability on a paid team; flip AppConfig.useRealBlocking after that works.
/// NOT verified on a device yet. See docs/setup.md and the testing list in docs/real-device-tests.md.
@Observable
final class ScreenTimeBlockingService: BlockingService {
    private(set) var authorization: BlockingAuthorization = .notDetermined

    init() { authorization = Self.current() }

    var appliedBlock: AppliedBlock? { SharedStore.activeBlock }

    private static func current() -> BlockingAuthorization {
        switch AuthorizationCenter.shared.authorizationStatus {
        case .approved: return .approved
        case .denied: return .denied
        default: return .notDetermined
        }
    }

    func refreshAuthorization() -> Bool {
        let before = SharedStore.lastAuthorizedApproved
        authorization = Self.current()
        let now = authorization == .approved
        SharedStore.lastAuthorizedApproved = now
        // Apple does not reliably tell us when access is switched off (docs/research.md, section 1),
        // so this only catches it when the app is opened. That's the best we can do.
        return before && !now
    }

    func requestAuthorization() async -> BlockingAuthorization {
        do {
            try await AuthorizationCenter.shared.requestAuthorization(for: .individual)
        } catch {
            authorization = .denied
            return authorization
        }
        _ = refreshAuthorization()
        return authorization
    }

    func selectionCount(for scope: SelectionScope) -> Int { SharedStore.count(for: scope) }

    func picker(for scope: SelectionScope, onChange: @escaping () -> Void) -> AnyView {
        AnyView(ScreenTimePicker(scope: scope, onChange: onChange))
    }

    func apply(_ block: AppliedBlock) throws {
        guard SharedStore.isAvailable else { throw BlockingError.sharedStorageUnavailable }
        guard authorization == .approved else { throw BlockingError.notAuthorized }
        guard ShieldController.raise(block) else { throw BlockingError.nothingSelected }
        do { try ShieldController.scheduleEnd(for: block) }
        catch {
            // Never leave a shield up without a registered end callback.
            ShieldController.lower()
            throw error
        }
    }

    func release(sessionId: String) {
        SharedStore.releasedBlockId = sessionId
        ShieldController.lower()
    }
    func wasReleased(sessionId: String) -> Bool { SharedStore.releasedBlockId == sessionId }
    func clear() { ShieldController.lower() }

    func pause(_ block: AppliedBlock, until: Date) throws {
        guard authorization == .approved else { throw BlockingError.notAuthorized }
        try ShieldController.pause(block, until: until)
    }
}

private struct ScreenTimePicker: View {
    let scope: SelectionScope
    let onChange: () -> Void
    @State private var selection = FamilyActivitySelection()

    var body: some View {
        FamilyActivityPicker(selection: $selection)
            .onAppear { selection = SharedStore.selection(for: scope) ?? FamilyActivitySelection() }
            .onChange(of: selection) { _, new in
                SharedStore.save(new, for: scope)
                onChange()
            }
    }
}
#endif
