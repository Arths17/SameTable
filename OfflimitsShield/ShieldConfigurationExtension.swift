import ManagedSettings
import ManagedSettingsUI
import UIKit

/// The custom shield screen on blocked apps.
/// Target: "OfflimitsShield" (Shield Configuration Extension). Needs: Family Controls, App Group.
/// Also add BestieLock/Shared/*.swift to this target's membership.
final class ShieldConfigurationExtension: ShieldConfigurationDataSource {

    // A touch darker than the app's orange: iOS tints shield colours, and white text must stay readable on it.
    private let orange = UIColor(red: 200/255, green: 58/255, blue: 20/255, alpha: 1)

    private func config() -> ShieldConfiguration {
        // Rendering the shield is a good moment to notice the block is over (belt and braces).
        ShieldController.expireIfNeeded()
        let block = SharedStore.activeBlock
        let who = block?.senderName ?? "A friend"
        var subtitle = "Open Offlimits to ask for time."
        if let block {
            if block.isIndefinite {
                subtitle = "No end time. It stays until \(who) unlocks it."
            } else {
                let mins = max(1, Int((block.expiresAt.timeIntervalSinceNow / 60).rounded(.up)))
                subtitle = mins >= 60 ? "About \(mins / 60) h \(mins % 60) min left." : "About \(mins) min left."
            }
            if let m = block.message, !m.isEmpty { subtitle += " “\(m)”" }
        }
        return ShieldConfiguration(
            backgroundBlurStyle: nil,
            backgroundColor: orange,
            icon: UIImage(systemName: "lock.fill")?.withTintColor(.white, renderingMode: .alwaysOriginal),
            title: .init(text: "\(who) locked this", color: .white),
            subtitle: .init(text: subtitle, color: .white),
            primaryButtonLabel: .init(text: "OK", color: .black),
            primaryButtonBackgroundColor: .white,
            secondaryButtonLabel: nil)
    }

    override func configuration(shielding application: Application) -> ShieldConfiguration { config() }
    override func configuration(shielding application: Application, in category: ActivityCategory) -> ShieldConfiguration { config() }
    override func configuration(shielding webDomain: WebDomain) -> ShieldConfiguration { config() }
    override func configuration(shielding webDomain: WebDomain, in category: ActivityCategory) -> ShieldConfiguration { config() }
}

