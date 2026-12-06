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
        if let block = SharedStore.activeBlock, activity == ShieldController.endActivity(block.blockId) {
            ShieldController.raise(block)
        }
    }

    /// iOS calls this a set time before a window closes. We use it to deliver ends/breaks shorter than iOS's 15 minute minimum:
    /// the window is 15 minutes long and the warning fires when the short time is up.
    override func intervalWillEndWarning(for activity: DeviceActivityName) {
        super.intervalWillEndWarning(for: activity)
        guard let active = SharedStore.activeBlock else { return }
        guard activity == ShieldController.endActivity(active.blockId) || activity == ShieldController.resumeActivity(active.blockId) else { return }
        let id = activity.rawValue
        if id.hasPrefix("block-") {
            ShieldController.lower()
        } else if id.hasPrefix("resume-"), let block = SharedStore.activeBlock, block.expiresAt > .now {
            var live = block
            live.pausedUntil = nil
            ShieldController.raise(live)
        }
    }

    override func intervalDidEnd(for activity: DeviceActivityName) {
        super.intervalDidEnd(for: activity)
        guard let active = SharedStore.activeBlock else { return }
        guard activity == ShieldController.endActivity(active.blockId) || activity == ShieldController.resumeActivity(active.blockId) else { return }
        let id = activity.rawValue
        if id.hasPrefix("block-") {
            ShieldController.lower()                 // the block ran out
        } else if id.hasPrefix("resume-") {
            // A pause ended. Put the shield back if the block is still going.
            if let block = SharedStore.activeBlock, block.expiresAt > .now {
                var live = block
                live.pausedUntil = nil
                ShieldController.raise(live)
            }
        }
        ShieldController.expireIfNeeded()
    }
}
