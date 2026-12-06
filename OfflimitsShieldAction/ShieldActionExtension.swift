import ManagedSettings
import Foundation

/// What the shield's buttons do. Apps can't open Offlimits from here; "OK" just closes the app that was shielded.
/// Target: "OfflimitsShieldAction" (Shield Action Extension). Needs: Family Controls, App Group.
/// Also add BestieLock/Shared/*.swift to this target's membership.
final class ShieldActionExtension: ShieldActionDelegate {

    override func handle(action: ShieldAction, for application: ApplicationToken, completionHandler: @escaping (ShieldActionResponse) -> Void) {
        respond(to: action, completionHandler: completionHandler)
    }

    override func handle(action: ShieldAction, for webDomain: WebDomainToken, completionHandler: @escaping (ShieldActionResponse) -> Void) {
        respond(to: action, completionHandler: completionHandler)
    }

    override func handle(action: ShieldAction, for category: ActivityCategoryToken, completionHandler: @escaping (ShieldActionResponse) -> Void) {
        respond(to: action, completionHandler: completionHandler)
    }
    private func respond(to action: ShieldAction, completionHandler: @escaping (ShieldActionResponse) -> Void) {
        if action == .secondaryButtonPressed {
            if let block = SharedStore.activeBlock { SharedStore.releasedBlockId = block.blockId }
            ShieldController.lower()
        } else { ShieldController.expireIfNeeded() }
        completionHandler(.close)
    }

}

