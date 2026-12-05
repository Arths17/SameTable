import SwiftUI

enum Theme {
    static let paper = Color(light: 0xF3EEE4, dark: 0x14120E)
    static let ink = Color(light: 0x17140F, dark: 0xF1EBDD)
    static let latch = Color(light: 0xE8431A, dark: 0xFF6A3D)
    static let moss = Color(light: 0x2E6B4E, dark: 0x6FBF98)
    static let slate = Color(light: 0x6B6558, dark: 0xA39C8B)
    /// Text colour for things drawn on top of `latch`.
    static let onLatch = Color(light: 0xFFFFFF, dark: 0x14120E)
    static let rule = Color(light: 0xD9D2C3, dark: 0x2E2A22)

    // Type scale. All text styles, so Dynamic Type works.
    static let display = Font.system(.largeTitle, design: .serif).weight(.bold)
    static let displayBig = Font.system(.largeTitle, design: .serif).weight(.black)
    static let title = Font.system(.title2).weight(.semibold)
    static let body = Font.system(.body)
    static let label = Font.system(.footnote).weight(.semibold)
    static let time = Font.system(.largeTitle, design: .default).weight(.bold).monospacedDigit()
}

extension Color {
    init(light: UInt32, dark: UInt32) {
        self = Color(UIColor { trait in
            let v = trait.userInterfaceStyle == .dark ? dark : light
            return UIColor(red: CGFloat((v >> 16) & 0xFF) / 255, green: CGFloat((v >> 8) & 0xFF) / 255,
                           blue: CGFloat(v & 0xFF) / 255, alpha: 1)
        })
    }
}

/// Small uppercase section label.
struct Label2: View {
    let text: String
    init(_ text: String) { self.text = text }
    var body: some View {
        Text(text.uppercased()).font(Theme.label).tracking(0.8).foregroundStyle(Theme.slate)
            .accessibilityAddTraits(.isHeader)
    }
}

struct PrimaryButtonStyle: ButtonStyle {
    var tint: Color = Theme.latch
    @Environment(\.isEnabled) private var isEnabled
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .opacity(isEnabled ? 1 : 0.4)
            .font(.body.weight(.semibold))
            .foregroundStyle(tint == Theme.latch ? Theme.onLatch : Theme.paper)
            .frame(maxWidth: .infinity, minHeight: 50)
            .padding(.horizontal, 16)
            .background(tint.opacity(configuration.isPressed ? 0.8 : 1), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
    }
}

struct QuietButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.body.weight(.medium))
            .foregroundStyle(Theme.ink)
            .frame(maxWidth: .infinity, minHeight: 50)
            .padding(.horizontal, 16)
            .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).stroke(Theme.ink, lineWidth: 1.5))
            .opacity(configuration.isPressed ? 0.6 : 1)
    }
}

extension Block {
    /// "22 min left", or "no end time" for a lock that stays on until the locker unlocks it.
    func leftText(at now: Date) -> String {
        isIndefinite ? "no end time" : "\(TimeText.words(remaining(at: now))) left"
    }
}

enum TimeText {
    static func clock(_ seconds: TimeInterval) -> String {
        let s = Int(seconds.rounded(.up))
        let h = s / 3600, m = (s % 3600) / 60, sec = s % 60
        return h > 0 ? String(format: "%d:%02d:%02d", h, m, sec) : String(format: "%d:%02d", m, sec)
    }
    /// "22 min left", "1 h 5 min left", for spoken and short labels.
    static func words(_ seconds: TimeInterval) -> String {
        let m = Int((seconds / 60).rounded(.up))
        if m >= 60 { return m % 60 == 0 ? "\(m / 60) h" : "\(m / 60) h \(m % 60) min" }
        return "\(max(m, 1)) min"
    }
}
