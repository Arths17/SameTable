import DeviceActivity
import ManagedSettings
import Foundation

/// Runs when iOS says a scheduled interval started or ended, even if Offlimits is closed or killed.
/// This is what makes a block end on time without the server or the network.
/// Target: "OfflimitsMonitor" (Device Activity Monitor Extension). Needs: Family Controls, App Group.
/// Also add BestieLock/Shared/*.swift to this target's membership.
final class DeviceActivityMonitorExtension: DeviceActivityMonitor {

    override func intervalDidStart(for activity: DeviceActivityName) {
        super.intervalDidStart(for: activity)
        // Starting inside an interval fires this straight away, so it doubles as "make sure the shield is up".
        if activity.rawValue.hasPrefix("block-"), let block = SharedStore.activeBlock, SharedStore.blockingEnabled {
            ShieldController.raise(block)
        }
    }

    override func intervalDidEnd(for activity: DeviceActivityName) {
        super.intervalDidEnd(for: activity)
        let id = activity.rawValue
        if id.hasPrefix("block-") {
            ShieldController.lower()                 // the block ran out
        } else if id.hasPrefix("resume-") {
            // A pause ended. Put the shield back if the block is still going.
            if let block = SharedStore.activeBlock, block.expiresAt > .now, SharedStore.blockingEnabled {
                ShieldController.raise(block)
            }
        }
        ShieldController.expireIfNeeded()
    }
}
