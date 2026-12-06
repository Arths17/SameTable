import ManagedSettings
import ManagedSettingsUI
import UIKit

/// The custom shield screen on blocked apps.
/// Target: "OfflimitsShield" (Shield Configuration Extension). Needs: Family Controls, App Group.
/// Also add BestieLock/Shared/*.swift to this target's membership.
final class ShieldConfigurationExtension: ShieldConfigurationDataSource {

    // A deep amber-brown: iOS tints shield colours, and white text must stay readable on it.
    private let orange = UIColor(red: 30/255, green: 58/255, blue: 43/255, alpha: 1)   // deep green

    private func config() -> ShieldConfiguration {
        // Rendering the shield is a good moment to notice the block is over (belt and braces).
        ShieldController.expireIfNeeded()
        let block = SharedStore.activeBlock
        var subtitle = "You chose this. Open SameTable to see how long."
        if let block {
            let mins = max(1, Int((block.expiresAt.timeIntervalSinceNow / 60).rounded(.up)))
            subtitle = "You chose this for \(block.tableName). About \(mins >= 60 ? "\(mins / 60) h \(mins % 60) min" : "\(mins) min") left."
            if let g = block.goal, !g.isEmpty { subtitle += " Your goal: \(g)" }
        }
        return ShieldConfiguration(
            backgroundBlurStyle: nil,
            backgroundColor: orange,
            icon: UIImage(systemName: "lock.fill")?.withTintColor(.white, renderingMode: .alwaysOriginal),
            title: .init(text: "You locked this for now", color: .white),
            subtitle: .init(text: subtitle, color: .white),
            primaryButtonLabel: .init(text: "OK", color: .black),
            primaryButtonBackgroundColor: .white,
            secondaryButtonLabel: .init(text: "Unlock my apps now", color: .white))
    }

    override func configuration(shielding application: Application) -> ShieldConfiguration { config() }
    override func configuration(shielding application: Application, in category: ActivityCategory) -> ShieldConfiguration { config() }
    override func configuration(shielding webDomain: WebDomain) -> ShieldConfiguration { config() }
    override func configuration(shielding webDomain: WebDomain, in category: ActivityCategory) -> ShieldConfiguration { config() }
}

