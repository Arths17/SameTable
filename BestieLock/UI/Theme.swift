import SwiftUI

// The whole look of SameTable lives in this file: colours, type, spacing, corner shapes and the few shared components
// (paper background, table seat, goal card, buttons). Screens only use these, so changing the look is one edit here.
// Direction: a late-night library with your friends. Warm, dim, a little hand-made. Nothing perfectly aligned.

extension Color {
    /// A colour that changes with light / dark mode ("lights low").
    init(light: UInt32, dark: UInt32) {
        self = Color(UIColor { $0.userInterfaceStyle == .dark ? UIColor(hex: dark) : UIColor(hex: light) })
    }
}
extension UIColor {
    convenience init(hex: UInt32) {
        self.init(red: CGFloat((hex >> 16) & 255) / 255, green: CGFloat((hex >> 8) & 255) / 255, blue: CGFloat(hex & 255) / 255, alpha: 1)
    }
}

enum Theme {
    // MARK: Colour
    /// Cream paper. Dark mode is the library with the big lights off.
    static let paper = Color(light: 0xF1E7D0, dark: 0x17110C)
    /// Slightly lighter paper for note cards and seats.
    static let card = Color(light: 0xF8F0DD, dark: 0x251B13)
    /// Deep green: table top, primary buttons.
    static let green = Color(light: 0x1E3A2B, dark: 0x3E7A5B)
    static let onGreen = Color(light: 0xF1E7D0, dark: 0xF6EDD8)
    /// The desk lamp. Used for fills, glow and icons, never for small text on paper.
    static let amber = Color(light: 0xD9902F, dark: 0xE8A64A)
    static let ink = Color(light: 0x2B2118, dark: 0xF1E7D0)
    static let inkSoft = Color(light: 0x6B5A47, dark: 0xB9AA8E)
    static let rule = Color(light: 0x2B2118, dark: 0xF1E7D0).opacity(0.16)
    /// Outline brown for the drawn characters and room. Stays dark in both modes so the drawings keep their ink look.
    static let line = Color(UIColor(hex: 0x2B2118))
    // The room
    static let wall = Color(light: 0xE9D8B2, dark: 0x3B2B1D)
    static let wallDeep = Color(light: 0xDCC79A, dark: 0x30231A)
    static let floor = Color(light: 0xC99E68, dark: 0x5A4029)
    static let wood = Color(light: 0x8A5E3B, dark: 0x6A4A31)
    static let cloth = Color(light: 0x1E3A2B, dark: 0x2F5E46)

    // MARK: Type (system fonts scale with Dynamic Type; Caveat is bundled, SIL OFL)
    static let display = Font.system(.largeTitle, design: .serif).weight(.bold)
    static let title = Font.system(.title2, design: .serif).weight(.semibold)
    static let headline = Font.system(.headline, design: .serif)
    static let body = Font.body
    static let label = Font.footnote.weight(.semibold)
    static let time = Font.system(.largeTitle, design: .serif).weight(.semibold).monospacedDigit()
    static func hand(_ size: CGFloat = 24, relativeTo style: Font.TextStyle = .title3) -> Font { .custom("Caveat", size: size, relativeTo: style) }

    // MARK: Space and shape
    enum Space { static let xs: CGFloat = 4, s: CGFloat = 8, m: CGFloat = 12, l: CGFloat = 16, xl: CGFloat = 24, xxl: CGFloat = 36 }
    enum Radius { static let small: CGFloat = 6, card: CGFloat = 10, button: CGFloat = 9 }
    static let minTap: CGFloat = 44
}

// MARK: - Hand-made touches

/// A tiny deterministic random source so "uneven" always looks the same for the same thing.
struct Seeded: RandomNumberGenerator {
    var state: UInt64
    init(_ seed: String) { state = seed.unicodeScalars.reduce(0xcbf29ce484222325) { ($0 ^ UInt64($1.value)) &* 0x100000001b3 } }
    mutating func next() -> UInt64 {
        state &+= 0x9e3779b97f4a7c15
        var z = state
        z = (z ^ (z >> 30)) &* 0xbf58476d1ce4e5b9
        z = (z ^ (z >> 27)) &* 0x94d049bb133111eb
        return z ^ (z >> 31)
    }
}
extension String {
    /// -1 ... 1, the same every time for the same text.
    var wobble: Double { var g = Seeded(self); return Double.random(in: -1...1, using: &g) }
}

/// A card cut by hand: corners that don't quite match.
struct HandCut: Shape {
    var seed: String
    func path(in rect: CGRect) -> Path {
        var g = Seeded(seed)
        func r() -> CGFloat { CGFloat.random(in: 14...22, using: &g) }
        return UnevenRoundedRectangle(topLeadingRadius: r(), bottomLeadingRadius: r(), bottomTrailingRadius: r(), topTrailingRadius: r()).path(in: rect)
    }
}

/// A pencil line that wobbles a little.
struct PencilLine: Shape {
    var seed: String
    func path(in rect: CGRect) -> Path {
        var g = Seeded(seed)
        var p = Path()
        let y = rect.midY
        p.move(to: CGPoint(x: rect.minX, y: y + CGFloat.random(in: -1...1, using: &g)))
        let steps = 6
        for i in 1...steps {
            let x = rect.minX + rect.width * CGFloat(i) / CGFloat(steps)
            p.addLine(to: CGPoint(x: x, y: y + CGFloat.random(in: -1.6...1.6, using: &g)))
        }
        return p
    }
}

/// The ring a hot mug leaves on paper. Marks a streak.
struct CoffeeRing: View {
    var seed: String
    var body: some View {
        Circle()
            .trim(from: 0.04, to: 0.93)
            .stroke(Theme.amber.opacity(0.55), style: StrokeStyle(lineWidth: 3, lineCap: .round))
            .overlay(Circle().inset(by: 3).trim(from: 0.2, to: 0.7).stroke(Theme.amber.opacity(0.25), lineWidth: 1.2))
            .rotationEffect(.degrees(seed.wobble * 80))
            .accessibilityHidden(true)
    }
}

// MARK: - Components

/// Cream paper with a faint grain, and optionally a soft amber pool of lamp light from above.
struct PaperBackground: View {
    var lamp: Double = 0
    var body: some View {
        ZStack {
            Theme.paper
            Canvas { ctx, size in
                var g = Seeded("grain")
                for _ in 0..<650 {
                    let x = CGFloat.random(in: 0...size.width, using: &g), y = CGFloat.random(in: 0...size.height, using: &g)
                    let s = CGFloat.random(in: 0.6...1.6, using: &g)
                    ctx.fill(Path(ellipseIn: CGRect(x: x, y: y, width: s, height: s)), with: .color(Theme.ink.opacity(0.045)))
                }
            }
            .allowsHitTesting(false)
            RadialGradient(colors: [Theme.amber.opacity(0.34 * lamp), .clear], center: .init(x: 0.5, y: 0), startRadius: 0, endRadius: 460)
                .allowsHitTesting(false)
        }
        .ignoresSafeArea()
        .accessibilityHidden(true)
    }
}

/// A note card, slightly tilted, with the goal written by hand and underlined in pencil.
struct GoalCard: View {
    var title: String? = nil
    var text: String
    var seed: String
    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Space.xs) {
            if let title { Text(title).font(Theme.label).foregroundStyle(Theme.inkSoft).textCase(.uppercase).tracking(0.6) }
            Text(text).font(Theme.hand(30, relativeTo: .title)).foregroundStyle(Theme.ink)
            PencilLine(seed: seed).stroke(Theme.amber, lineWidth: 2).frame(height: 5)
        }
        .padding(Theme.Space.l)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background {
            HandCut(seed: seed).fill(Theme.card).shadow(color: .black.opacity(0.10), radius: 0, x: 2, y: 3)
        }
        .overlay(HandCut(seed: seed).stroke(Theme.rule, lineWidth: 1))
        .overlay(HandCut(seed: seed).stroke(Theme.ink.opacity(0.14), lineWidth: 1).offset(x: 1.6, y: 1.8))   // a slightly misregistered second ink line
        .rotationEffect(.degrees(seed.wobble * 1.4))
        .accessibilityElement(children: .combine)
    }
}

/// One person's chair at the table.
struct TableSeat: View {
    var name: String
    var goal: String?
    var status: String
    var here: Bool
    var streak: Int
    var seed: String
    var body: some View {
        HStack(alignment: .top, spacing: Theme.Space.m) {
            ZStack {
                Circle().fill(here ? Theme.amber : Theme.rule).frame(width: 14, height: 14)
                if here { Circle().stroke(Theme.amber.opacity(0.4), lineWidth: 5).frame(width: 22, height: 22) }
            }
            .frame(width: 26, height: 26).padding(.top, 3)
            VStack(alignment: .leading, spacing: 2) {
                Text(name).font(Theme.headline).foregroundStyle(Theme.ink)
                if let goal, !goal.isEmpty { Text(goal).font(Theme.hand(24)).foregroundStyle(Theme.ink) }
                Text(status).font(.footnote).foregroundStyle(Theme.inkSoft)
            }
            Spacer(minLength: 0)
            if streak > 0 {
                ZStack { CoffeeRing(seed: seed); Text("\(streak)").font(Theme.headline).foregroundStyle(Theme.ink) }
                    .frame(width: 40, height: 40)
            }
        }
        .padding(.vertical, Theme.Space.m).padding(.horizontal, Theme.Space.m)
        .frame(minHeight: Theme.minTap)
        .background(Theme.card.opacity(here ? 1 : 0.6), in: HandCut(seed: seed))
        .overlay(HandCut(seed: seed).stroke(Theme.rule, lineWidth: 1))
        .rotationEffect(.degrees(seed.wobble * 0.8))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(name), \(status)\(goal.map { ", goal: \($0)" } ?? "")\(streak > 0 ? ", \(streak) day streak" : "")")
    }
}

struct PrimaryButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var enabled
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.body.weight(.semibold))
            .foregroundStyle(Theme.onGreen)
            .frame(maxWidth: .infinity, minHeight: 52)
            .background {
                HandCut(seed: "button").fill(Theme.green)
                    .shadow(color: .black.opacity(0.18), radius: 0, x: 0, y: configuration.isPressed ? 1 : 3)
            }
            .offset(y: configuration.isPressed ? 2 : 0)
            .opacity(enabled ? 1 : 0.45)
    }
}
/// The lamp button: amber, for the one moment that matters (pulling up a chair).
struct AmberButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var enabled
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.body.weight(.bold))
            .foregroundStyle(Color(light: 0x2B2118, dark: 0x1A120A))
            .frame(maxWidth: .infinity, minHeight: 54)
            .background {
                HandCut(seed: "amber").fill(Theme.amber)
                    .shadow(color: .black.opacity(0.2), radius: 0, x: 0, y: configuration.isPressed ? 1 : 3)
            }
            .offset(y: configuration.isPressed ? 2 : 0)
            .opacity(enabled ? 1 : 0.45)
    }
}
/// A real button that isn't the main action: cream with an ink outline.
struct OutlineButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.body.weight(.semibold))
            .foregroundStyle(Theme.ink)
            .frame(maxWidth: .infinity, minHeight: 50)
            .background(Theme.card, in: HandCut(seed: "outline"))
            .overlay(HandCut(seed: "outline").stroke(Theme.ink.opacity(0.55), lineWidth: 1.6))
            .offset(y: configuration.isPressed ? 1 : 0)
            .opacity(configuration.isPressed ? 0.8 : 1)
    }
}
struct QuietButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.body.weight(.medium))
            .foregroundStyle(Theme.ink)
            .frame(minHeight: Theme.minTap)
            .opacity(configuration.isPressed ? 0.55 : 1)
    }
}

/// Small caps label above a block of content.
struct SectionLabel: View {
    var text: String
    init(_ text: String) { self.text = text }
    var body: some View { Text(text).font(Theme.label).foregroundStyle(Theme.inkSoft).textCase(.uppercase).tracking(0.7) }
}
typealias Label2 = SectionLabel

/// A writing line: text on paper with a pencil rule under it.
struct PaperField: ViewModifier {
    var seed = "field"
    func body(content: Content) -> some View {
        VStack(spacing: 2) {
            content.frame(minHeight: Theme.minTap)
            PencilLine(seed: seed).stroke(Theme.ink.opacity(0.45), lineWidth: 1.4).frame(height: 4)
        }
    }
}
extension View {
    func paperField(_ seed: String = "field") -> some View { modifier(PaperField(seed: seed)) }
    /// Lists and forms sit on the paper, not on iOS grey.
    func onPaper() -> some View { scrollContentBackground(.hidden).background(PaperBackground()) }
}

/// Initials in a hand-cut chip. A friend's "face" without photos.
struct Initials: View {
    var name: String
    var body: some View {
        Text(String(name.prefix(1)).uppercased())
            .font(Theme.headline).foregroundStyle(Theme.ink)
            .frame(width: 34, height: 34)
            .background(Theme.amber.opacity(0.35), in: HandCut(seed: name))
            .rotationEffect(.degrees(name.wobble * 4))
            .accessibilityHidden(true)
    }
}

enum TimeText {
    /// 3725 -> "1:02:05", 125 -> "2:05".
    static func clock(_ seconds: TimeInterval) -> String {
        let s = max(0, Int(seconds.rounded(.up)))
        return s >= 3600 ? String(format: "%d:%02d:%02d", s / 3600, (s % 3600) / 60, s % 60) : String(format: "%d:%02d", s / 60, s % 60)
    }
    static func words(_ seconds: TimeInterval) -> String {
        let m = max(0, Int((seconds / 60).rounded(.up)))
        return TimeLabel.minutes(m)
    }
    static func time(_ d: Date) -> String { d.formatted(date: .omitted, time: .shortened) }
}
