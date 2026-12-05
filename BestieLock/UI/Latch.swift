import SwiftUI

/// The one drawn object in the app: a slot with a bolt. `progress` 0 = open, 1 = thrown.
struct LatchView: View {
    var progress: CGFloat
    var height: CGFloat = 30
    var bolt: Color = Theme.latch

    var body: some View {
        GeometryReader { geo in
            let boltW = height * 2.1
            let travel = max(0, geo.size.width - boltW - 6)
            ZStack(alignment: .leading) {
                Capsule().fill(Theme.ink.opacity(0.10))
                Capsule().stroke(Theme.ink, lineWidth: 2)
                Capsule()
                    .fill(bolt)
                    .frame(width: boltW, height: height - 8)
                    .overlay(Capsule().stroke(Theme.ink, lineWidth: 2))
                    .shadow(color: Theme.ink, radius: 0, x: 2, y: 2)
                    .offset(x: 3 + travel * progress)
            }
        }
        .frame(height: height)
        .accessibilityHidden(true)
    }
}

/// Tiny version for list rows.
struct LatchGlyph: View {
    let locked: Bool
    var body: some View {
        LatchView(progress: locked ? 1 : 0, height: 16)
            .frame(width: 44)
            .accessibilityHidden(true)
    }
}

/// Press and hold; the bolt follows your hold and throws at the end.
struct HoldToLock: View {
    var title: String
    var enabled: Bool = true
    var onLock: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var progress: CGFloat = 0
    @State private var fired = false
    private let hold = 0.6

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            LatchView(progress: progress, height: 44)
            Text(fired ? "Locked" : title)
                .font(.body.weight(.semibold))
                .foregroundStyle(enabled ? Theme.ink : Theme.slate)
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.paper)
        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).stroke(Theme.rule, lineWidth: 1.5))
        .contentShape(Rectangle())
        .opacity(enabled ? 1 : 0.5)
        .onLongPressGesture(minimumDuration: hold, maximumDistance: 40, perform: {
            guard enabled, !fired else { return }
            fired = true
            progress = 1
            UIImpactFeedbackGenerator(style: .rigid).impactOccurred()
            onLock()
        }, onPressingChanged: { pressing in
            guard enabled, !fired else { return }
            if pressing {
                withAnimation(reduceMotion ? nil : .linear(duration: hold)) { progress = 1 }
            } else {
                withAnimation(reduceMotion ? nil : .easeOut(duration: 0.2)) { progress = 0 }
            }
        })
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(title)
        .accessibilityHint("Press and hold, or use the action")
        .accessibilityAddTraits(.isButton)
        .accessibilityAction(named: title) { if enabled, !fired { fired = true; progress = 1; onLock() } }
    }
}
