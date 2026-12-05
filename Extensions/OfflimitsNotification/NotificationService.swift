import UserNotifications
import FamilyControls

/// EXPERIMENT. Tries to put the shield up when a lock push arrives and Offlimits is closed.
/// Whether iOS lets a Notification Service Extension change ManagedSettings is NOT confirmed (docs/research.md, section 2).
/// If it doesn't work on a real phone, delete this target: the app applies the block when it opens (reconcile),
/// and the fallback in docs/real-device-tests.md takes over.
/// Target: "OfflimitsNotification" (Notification Service Extension). Needs: Family Controls, App Group.
/// Also add BestieLock/Shared/*.swift to this target's membership.
final class NotificationService: UNNotificationServiceExtension {
    private var handler: ((UNNotificationContent) -> Void)?
    private var content: UNMutableNotificationContent?

    override func didReceive(_ request: UNNotificationRequest, withContentHandler contentHandler: @escaping (UNNotificationContent) -> Void) {
        handler = contentHandler
        content = request.content.mutableCopy() as? UNMutableNotificationContent
        let info = request.content.userInfo

        switch info["type"] as? String {
        case "block": handleBlock(info)
        case "unblock": handleUnblock(info)
        default: break
        }
        finish()
    }

    override func serviceExtensionTimeWillExpire() { finish() }

    private func finish() {
        if let content { handler?(content) }
        handler = nil
    }

    private func handleBlock(_ info: [AnyHashable: Any]) {
        // Respect the user's own switch, and never trust a push for more than the 12h hard cap.
        guard !SharedConfig.tapToAccept, SharedStore.blockingEnabled,
              AuthorizationCenter.shared.authorizationStatus == .approved,
              let blockId = info["blockId"] as? String, let fromId = info["fromId"] as? String,
              let ms = (info["expiresAt"] as? String).flatMap(Double.init) else { return }
        let expires = min(Date(timeIntervalSince1970: ms / 1000), Date.now.addingTimeInterval(SharedConfig.hardCapSeconds))
        let groupId = (info["groupId"] as? String).flatMap { $0.isEmpty ? nil : $0 }
        let block = AppliedBlock(blockId: blockId, scope: groupId.map { .group($0) } ?? .blocker(fromId),
                                 senderName: info["fromName"] as? String ?? "A friend", expiresAt: expires,
                                 message: (info["message"] as? String).flatMap { $0.isEmpty ? nil : $0 })
        guard ShieldController.raise(block) else { return }
        try? ShieldController.scheduleEnd(for: block)
        SharedStore.appliedRemotely = true
    }

    private func handleUnblock(_ info: [AnyHashable: Any]) {
        guard let id = info["blockId"] as? String, SharedStore.activeBlock?.blockId == id else { return }
        ShieldController.lower()
    }
}
