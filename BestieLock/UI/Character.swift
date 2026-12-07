import SwiftUI

// Nib: a small book creature with page-ear flaps. Drawn entirely from shapes in code, no image files.
// Original design: a closed book with a spine, a title plate, a bookmark tail, and two paper flaps for ears.

enum NibMood: CaseIterable { case focused, idle, sleepy, happy, shrug, sigh }

enum NibPalette {
    struct Cover { let base: UInt32; let shade: UInt32 }
    /// Warm cover colours. No purples or blues.
    static let covers: [Cover] = [
        .init(base: 0xC8643C, shade: 0x9E4A28),   // terracotta
        .init(base: 0x6F9A72, shade: 0x4F7552),   // sage
        .init(base: 0xD9A23A, shade: 0xAD7B20),   // mustard
        .init(base: 0xC98789, shade: 0xA06265),   // rose
        .init(base: 0x2F6B5A, shade: 0x1F4D40),   // pine
        .init(base: 0x7B5A46, shade: 0x5A3F30),   // cocoa
    ]
    static func index(for id: String) -> Int { var g = Seeded(id); return Int(g.next() % UInt64(covers.count)) }
}

private let paperCream = Color(UIColor(hex: 0xF8F0DD))

struct NibView: View {
    var mood: NibMood = .idle
    var cover = 0
    var size: CGFloat = 80
    var pencil = false
    var accessory: NibAccessory = .none
    var staticArtwork = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var scenePhase
    @State private var visible = false

    var body: some View {
        let resting = reduceMotion || staticArtwork || scenePhase != .active || !visible
        TimelineView(.animation(minimumInterval: 1.0 / 30, paused: resting)) { tl in
            let t = resting ? 1 : tl.date.timeIntervalSinceReferenceDate
            Canvas { ctx, sz in Self.draw(&ctx, sz, mood, NibPalette.covers[cover % NibPalette.covers.count], t, pencil, accessory) }
        }
        .frame(width: size, height: size * 1.25)
        .onAppear { visible = true }
        .onDisappear { visible = false }
        .accessibilityHidden(true)
    }

    private static func draw(_ ctx: inout GraphicsContext, _ sz: CGSize, _ mood: NibMood, _ cv: NibPalette.Cover, _ t: Double, _ pencil: Bool, _ accessory: NibAccessory) {
        let line = Theme.line
        let base = Color(UIColor(hex: cv.base)), shade = Color(UIColor(hex: cv.shade))
        let lw: CGFloat = 2.3
        let stroke = StrokeStyle(lineWidth: lw, lineCap: .round, lineJoin: .round)
        ctx.scaleBy(x: sz.width / 100, y: sz.width / 100)

        let breathe = sin(t * 2.1) * 0.012
        let hop = mood == .happy ? -abs(sin(t * 4.5)) * 5 : 0
        let blink = t.truncatingRemainder(dividingBy: 4.3) < 0.13
        // soft shadow on the floor
        ctx.fill(Path(ellipseIn: CGRect(x: 24 + hop * 0.6, y: 113, width: 52 - hop * 1.2, height: 8)), with: .color(.black.opacity(0.14)))
        ctx.translateBy(x: 0, y: 116 + hop)
        ctx.scaleBy(x: 1, y: 1 + breathe)
        ctx.translateBy(x: 0, y: -116)

        // feet
        for x in [30.0, 54.0] {
            let foot = Path(roundedRect: CGRect(x: x, y: 104, width: 17, height: 11), cornerRadius: 5)
            ctx.fill(foot, with: .color(shade)); ctx.stroke(foot, with: .color(line), style: stroke)
        }

        // page-ear flaps, drawn first so the cover overlaps their roots
        let (la, ra): (Double, Double) = {
            switch mood {
            case .focused: return (-4, 4)
            case .idle: return (-8 + sin(t * 1.7) * 4, 8 - sin(t * 1.7 + 1) * 4)
            case .sleepy: return (-58, 58)
            case .happy: return (-14 - sin(t * 9) * 14, 14 + sin(t * 9) * 14)
            case .shrug: return (-12, 44)
            case .sigh: return (-38, 38)
            }
        }()
        for (px, ang) in [(32.0, la), (66.0, ra)] {
            ctx.drawLayer { l in
                l.translateBy(x: px, y: 20)
                l.rotate(by: .degrees(ang))
                var f = Path()
                f.move(to: .zero)
                f.addCurve(to: CGPoint(x: 4, y: -21), control1: CGPoint(x: -5, y: -6), control2: CGPoint(x: -3, y: -17))
                f.addCurve(to: CGPoint(x: 17, y: -1), control1: CGPoint(x: 11, y: -19), control2: CGPoint(x: 17, y: -10))
                f.closeSubpath()
                l.fill(f, with: .color(paperCream)); l.stroke(f, with: .color(line), style: stroke)
                var fold = Path(); fold.move(to: CGPoint(x: 4, y: -21)); fold.addLine(to: CGPoint(x: 5, y: -12)); fold.addLine(to: CGPoint(x: 13, y: -10))
                l.stroke(fold, with: .color(line.opacity(0.45)), style: StrokeStyle(lineWidth: 1.3, lineCap: .round, lineJoin: .round))
            }
        }

        // page block peeking out behind the cover
        let pages = Path(roundedRect: CGRect(x: 19, y: 22, width: 71, height: 80), cornerRadius: 14)
        ctx.fill(pages, with: .color(paperCream)); ctx.stroke(pages, with: .color(line), style: stroke)
        for y in [93.0, 96.0] {
            var pl = Path(); pl.move(to: CGPoint(x: 34, y: y)); pl.addLine(to: CGPoint(x: 80, y: y))
            ctx.stroke(pl, with: .color(line.opacity(0.28)), style: StrokeStyle(lineWidth: 1, lineCap: .round))
        }

        // cover and spine
        let coverPath = Path(roundedRect: CGRect(x: 12, y: 16, width: 72, height: 82), cornerRadius: 18)
        ctx.fill(coverPath, with: .color(base))
        ctx.drawLayer { l in
            l.clip(to: coverPath)
            l.fill(Path(CGRect(x: 12, y: 16, width: 15, height: 82)), with: .color(shade))
            for y in [34.0, 56.0, 78.0] {
                var band = Path(); band.move(to: CGPoint(x: 12, y: y)); band.addLine(to: CGPoint(x: 27, y: y))
                l.stroke(band, with: .color(line.opacity(0.35)), style: StrokeStyle(lineWidth: 1.4, lineCap: .round))
            }
            var grain = Seeded("cover\(cv.base)")
            for _ in 0..<26 {
                let x = CGFloat.random(in: 28...84, using: &grain), y = CGFloat.random(in: 16...98, using: &grain)
                l.fill(Path(ellipseIn: CGRect(x: x, y: y, width: 1.4, height: 1.4)), with: .color(.black.opacity(0.10)))
            }
        }
        var seam = Path(); seam.move(to: CGPoint(x: 27, y: 18)); seam.addLine(to: CGPoint(x: 27, y: 96))
        ctx.stroke(seam, with: .color(line.opacity(0.55)), style: StrokeStyle(lineWidth: 1.4, lineCap: .round))
        ctx.stroke(coverPath, with: .color(line), style: stroke)

        // title plate
        let plate = Path(roundedRect: CGRect(x: 36, y: 25, width: 36, height: 9), cornerRadius: 4)
        ctx.fill(plate, with: .color(paperCream)); ctx.stroke(plate, with: .color(line.opacity(0.7)), style: StrokeStyle(lineWidth: 1.2))
        var scribble = Path(); scribble.move(to: CGPoint(x: 40, y: 29.5))
        scribble.addCurve(to: CGPoint(x: 68, y: 29.5), control1: CGPoint(x: 50, y: 27), control2: CGPoint(x: 58, y: 32))
        ctx.stroke(scribble, with: .color(line.opacity(0.5)), style: StrokeStyle(lineWidth: 1.2, lineCap: .round))

        // arms
        ctx.fill(Path(ellipseIn: CGRect(x: 5, y: 62, width: 11, height: 17)), with: .color(shade))
        ctx.stroke(Path(ellipseIn: CGRect(x: 5, y: 62, width: 11, height: 17)), with: .color(line), style: stroke)
        if pencil {
            ctx.drawLayer { l in
                l.translateBy(x: 84, y: 66); l.rotate(by: .degrees(-38))
                let arm = Path(ellipseIn: CGRect(x: -3, y: -8, width: 11, height: 17))
                l.fill(arm, with: .color(shade)); l.stroke(arm, with: .color(line), style: stroke)
                let pen = Path(roundedRect: CGRect(x: 2, y: -24, width: 5, height: 22), cornerRadius: 1.5)
                l.fill(pen, with: .color(Color(UIColor(hex: 0xE8A64A)))); l.stroke(pen, with: .color(line), style: StrokeStyle(lineWidth: 1.4, lineJoin: .round))
                var tip = Path(); tip.move(to: CGPoint(x: 2, y: -24)); tip.addLine(to: CGPoint(x: 4.5, y: -30)); tip.addLine(to: CGPoint(x: 7, y: -24)); tip.closeSubpath()
                l.fill(tip, with: .color(line))
            }
        } else {
            ctx.fill(Path(ellipseIn: CGRect(x: 81, y: 62, width: 11, height: 17)), with: .color(shade))
            ctx.stroke(Path(ellipseIn: CGRect(x: 81, y: 62, width: 11, height: 17)), with: .color(line), style: stroke)
        }

        // face
        let blush = Color(UIColor(hex: 0xE9917E)).opacity(mood == .happy ? 0.75 : 0.5)
        ctx.fill(Path(ellipseIn: CGRect(x: 30, y: 58, width: 12, height: 7)), with: .color(blush))
        ctx.fill(Path(ellipseIn: CGRect(x: 58, y: 58, width: 12, height: 7)), with: .color(blush))
        func eyesOpen() {
            let h: CGFloat = blink ? 0.8 : 4.4
            for x in [41.0, 59.0] { ctx.fill(Path(ellipseIn: CGRect(x: x - 2.4, y: 52 - h / 2, width: 4.8, height: h)), with: .color(line)) }
        }
        func arc(_ cx: CGFloat, _ cy: CGFloat, up: Bool) {
            var a = Path(); a.move(to: CGPoint(x: cx - 4, y: cy + (up ? 1.5 : -1.5)))
            a.addQuadCurve(to: CGPoint(x: cx + 4, y: cy + (up ? 1.5 : -1.5)), control: CGPoint(x: cx, y: cy + (up ? -5 : 5)))
            ctx.stroke(a, with: .color(line), style: StrokeStyle(lineWidth: 2.2, lineCap: .round))
        }
        func smile(_ w: CGFloat, _ depth: CGFloat) {
            var m = Path(); m.move(to: CGPoint(x: 50 - w, y: 65))
            m.addQuadCurve(to: CGPoint(x: 50 + w, y: 65), control: CGPoint(x: 50, y: 65 + depth))
            ctx.stroke(m, with: .color(line), style: StrokeStyle(lineWidth: 2.2, lineCap: .round))
        }
        switch mood {
        case .focused:
            eyesOpen()
            for (a, b) in [((36.0, 45.0), (45.0, 47.0)), ((55.0, 47.0), (64.0, 45.0))] {
                var br = Path(); br.move(to: CGPoint(x: a.0, y: a.1)); br.addLine(to: CGPoint(x: b.0, y: b.1))
                ctx.stroke(br, with: .color(line), style: StrokeStyle(lineWidth: 2, lineCap: .round))
            }
            smile(3, 1.5)
        case .idle: eyesOpen(); smile(5, 6)
        case .sleepy:
            arc(41, 52, up: false); arc(59, 52, up: false)
            ctx.fill(Path(ellipseIn: CGRect(x: 47.5, y: 63, width: 5, height: 6)), with: .color(line))
            let phase = (t * 0.5).truncatingRemainder(dividingBy: 1)
            ctx.draw(Text("z").font(.system(size: 15, weight: .bold, design: .rounded)).foregroundColor(line.opacity(0.65 * (1 - phase))), at: CGPoint(x: 86 + phase * 6, y: 14 - phase * 12))
        case .happy:
            arc(41, 52, up: true); arc(59, 52, up: true)
            var m = Path(); m.addArc(center: CGPoint(x: 50, y: 63), radius: 6, startAngle: .degrees(0), endAngle: .degrees(180), clockwise: false); m.closeSubpath()
            ctx.fill(m, with: .color(line))
        case .shrug:
            eyesOpen()
            var m = Path(); m.move(to: CGPoint(x: 43, y: 66))
            m.addCurve(to: CGPoint(x: 57, y: 66), control1: CGPoint(x: 47, y: 62), control2: CGPoint(x: 53, y: 70))
            ctx.stroke(m, with: .color(line), style: StrokeStyle(lineWidth: 2.2, lineCap: .round))
        case .sigh:
            arc(41, 52, up: false); arc(59, 52, up: false)
            smile(4, -4)
        }

        switch accessory {
        case .none: break
        case .scarf:
            let scarf = Path(roundedRect: CGRect(x: 28, y: 74, width: 46, height: 8), cornerRadius: 3)
            ctx.fill(scarf, with: .color(Color(UIColor(hex: 0xD4A34D)))); ctx.stroke(scarf, with: .color(line), lineWidth: 1.5)
            let tail = Path(roundedRect: CGRect(x: 61, y: 80, width: 8, height: 14), cornerRadius: 2)
            ctx.fill(tail, with: .color(Color(UIColor(hex: 0xD4A34D)))); ctx.stroke(tail, with: .color(line), lineWidth: 1.5)
        case .glasses:
            for x in [34.0, 52.0] { ctx.stroke(Path(ellipseIn: CGRect(x: x, y: 45, width: 14, height: 14)), with: .color(line), lineWidth: 1.8) }
            var bridge = Path(); bridge.move(to: CGPoint(x: 48, y: 51)); bridge.addLine(to: CGPoint(x: 52, y: 51))
            ctx.stroke(bridge, with: .color(line), lineWidth: 1.8)
        case .flower:
            var stem = Path(); stem.move(to: CGPoint(x: 75, y: 31)); stem.addLine(to: CGPoint(x: 71, y: 44))
            ctx.stroke(stem, with: .color(Color(UIColor(hex: 0x3E6B45))), lineWidth: 2)
            for (dx, dy) in [(-3.0, 0.0), (3.0, 0.0), (0.0, -3.0), (0.0, 3.0)] {
                ctx.fill(Path(ellipseIn: CGRect(x: 72 + dx, y: 28 + dy, width: 5, height: 5)), with: .color(Color(UIColor(hex: 0xE8A64A))))
            }
            ctx.fill(Path(ellipseIn: CGRect(x: 74, y: 30, width: 3, height: 3)), with: .color(line))
        }

        // bookmark tail
        var rib = Path(); rib.move(to: CGPoint(x: 62, y: 96)); rib.addLine(to: CGPoint(x: 62, y: 113)); rib.addLine(to: CGPoint(x: 66, y: 109)); rib.addLine(to: CGPoint(x: 70, y: 113)); rib.addLine(to: CGPoint(x: 70, y: 96)); rib.closeSubpath()
        ctx.fill(rib, with: .color(Color(UIColor(hex: 0xE8A64A)))); ctx.stroke(rib, with: .color(line), style: StrokeStyle(lineWidth: 1.8, lineJoin: .round))
    }
}

/// A speech bubble for a goal, in handwriting.
struct BubbleShape: Shape {
    func path(in r: CGRect) -> Path {
        let body = CGRect(x: r.minX, y: r.minY, width: r.width, height: r.height - 9)
        var p = Path(roundedRect: body, cornerRadius: 16)
        var tail = Path()
        tail.move(to: CGPoint(x: r.midX - 7, y: body.maxY - 1)); tail.addLine(to: CGPoint(x: r.midX + 2, y: r.maxY)); tail.addLine(to: CGPoint(x: r.midX + 8, y: body.maxY - 1))
        p.addPath(tail)
        return p
    }
}
struct GoalBubble: View {
    var text: String
    var seed: String
    var body: some View {
        Text(text).font(Theme.hand(18, relativeTo: .footnote)).foregroundStyle(Color(UIColor(hex: 0x2B2118)))
            .multilineTextAlignment(.center).lineLimit(2).minimumScaleFactor(0.7)
            .padding(.horizontal, 9).padding(.top, 5).padding(.bottom, 14)
            .background(paperCream, in: BubbleShape())
            .overlay(BubbleShape().stroke(Theme.line, lineWidth: 1.6))
            .rotationEffect(.degrees(seed.wobble * 2))
    }
}

// MARK: - The nook

struct NookSeatInfo: Identifiable, Hashable {
    let id: String
    var name: String
    var goal: String?
    var mood: NibMood
    var cover: Int
    var present: Bool
    var pencil = false
}

/// A cozy study nook seen from the front: everyone's Nib sits behind the table. It grows with the group's streak:
/// 0 bare corner, 1 rug, 2 plant, 3 bookshelf, 4 window and fairy lights.
struct NookScene: View {
    var level: Int
    var seats: [NookSeatInfo]
    var compact = false
    var lampOn = true
    var highlight: String? = nil
    var arrived = true
    var label: String
    var style: NookStyle? = nil
    var staticArtwork = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    static func level(forDays d: Int) -> Int { d >= 30 ? 4 : d >= 14 ? 3 : d >= 7 ? 2 : d >= 3 ? 1 : 0 }

    private struct Layout {
        let W: CGFloat, H: CGFloat, n: Int
        var surfaceTop: CGFloat { H * (0.665 - 0.03) }
        var tableTop: CGFloat { H * 0.665 }
        var slotW: CGFloat { (W * 0.66) / CGFloat(max(n, 1)) }
        func cx(_ i: Int) -> CGFloat { W * 0.17 + slotW * (CGFloat(i) + 0.5) }
        var nib: CGFloat { n == 1 ? min(W * 0.34, 130) : min(slotW * 0.86, W * 0.24) }
    }

    var body: some View {
        GeometryReader { geo in
            let L = Layout(W: geo.size.width, H: geo.size.height, n: seats.count)
            ZStack(alignment: .topLeading) {
                Canvas { ctx, sz in Self.back(&ctx, sz, level, lampOn && seats.contains { $0.present }, style) }
                ForEach(Array(seats.enumerated()), id: \.element.id) { i, s in
                    seatView(s, i, L)
                }
                Canvas { ctx, sz in Self.front(&ctx, sz, L.n, seats.map(\.present), L) }
                if !compact {
                    ForEach(Array(seats.enumerated()), id: \.element.id) { i, s in
                        Text(s.name).font(.system(.caption, design: .serif).weight(.semibold))
                            .foregroundStyle(Color(UIColor(hex: 0xF1E7D0)).opacity(s.present ? 1 : 0.55))
                            .lineLimit(1).frame(width: L.slotW)
                            .position(x: L.cx(i), y: L.H * 0.765)
                    }
                }
            }
            .frame(width: L.W, height: L.H)
        }
        .aspectRatio(compact ? 1 / 0.46 : 1 / 0.86, contentMode: .fit)
        .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 22, style: .continuous).stroke(Theme.line.opacity(0.55), lineWidth: 2))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(label)
    }

    @ViewBuilder private func seatView(_ s: NookSeatInfo, _ i: Int, _ L: Layout) -> some View {
        let size = compact ? L.nib * 0.9 : L.nib
        let u = size / 100
        let y0 = L.surfaceTop - 84 * u
        let isMe = s.id == highlight
        if s.present {
            NibView(mood: s.mood, cover: s.cover, size: size, pencil: s.pencil, accessory: style?.accessory ?? .none, staticArtwork: staticArtwork || compact)
                .position(x: L.cx(i), y: y0 + size * 1.25 / 2)
                .offset(x: isMe && !arrived && !reduceMotion ? -L.W * 0.7 : 0)
                .opacity(isMe && !arrived && reduceMotion ? 0 : 1)
                .animation(reduceMotion ? .easeIn(duration: 0.3) : .spring(response: 0.85, dampingFraction: 0.62), value: arrived)
            if !compact, let g = s.goal, !g.isEmpty {
                let bw = L.n == 1 ? L.W * 0.5 : (L.n == 2 ? L.slotW * 0.95 : L.slotW * 1.5)
                let stagger: CGFloat = L.n >= 3 && i % 2 == 1 ? 58 : 0
                GoalBubble(text: g, seed: s.id)
                    .frame(width: bw, height: 62, alignment: .bottom)
                    .position(x: min(max(L.cx(i), bw / 2 + 4), L.W - bw / 2 - 4), y: max(34, y0 - 6 - 31 - stagger))
                    .opacity(isMe && !arrived ? 0 : 1)
                    .animation(.easeIn(duration: 0.4).delay(0.5), value: arrived)
            }
        } else {
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .stroke(Theme.line.opacity(0.35), style: StrokeStyle(lineWidth: 1.6, dash: [4, 4]))
                .frame(width: size * 0.62, height: size * 0.7)
                .position(x: L.cx(i), y: L.surfaceTop - size * 0.26)
        }
    }

    // Everything behind the Nibs: wall, floor, clock, decorations that unlock, lamp glow.
    private static func back(_ ctx: inout GraphicsContext, _ sz: CGSize, _ level: Int, _ glow: Bool, _ style: NookStyle?) {
        let W = sz.width, H = sz.height
        let line = Theme.line
        let wall: Color = switch style?.theme ?? .library {
        case .library: Theme.wall
        case .garden: Color(light: 0xDFDEC1, dark: 0x273327)
        case .afterHours: Color(light: 0xCBBE9B, dark: 0x1B2E24)
        }
        ctx.fill(Path(CGRect(x: 0, y: 0, width: W, height: H)), with: .color(wall))
        ctx.fill(Path(CGRect(x: 0, y: H * 0.5, width: W, height: H * 0.12)), with: .color(Theme.wallDeep))   // wainscot
        ctx.fill(Path(CGRect(x: 0, y: H * 0.62, width: W, height: H * 0.38)), with: .color(Theme.floor))
        var seam = Path(); seam.move(to: CGPoint(x: 0, y: H * 0.62)); seam.addLine(to: CGPoint(x: W, y: H * 0.62))
        ctx.stroke(seam, with: .color(line.opacity(0.5)), lineWidth: 1.6)
        var g = Seeded("floor")
        for i in 0..<9 {   // floorboards
            let y = H * (0.66 + CGFloat(i) * 0.04)
            var b = Path(); b.move(to: CGPoint(x: 0, y: y)); b.addLine(to: CGPoint(x: W, y: y))
            ctx.stroke(b, with: .color(line.opacity(0.14)), lineWidth: 1)
            _ = g.next()
        }
        // paper grain on the wall
        var gr = Seeded("wallgrain")
        for _ in 0..<260 {
            let x = CGFloat.random(in: 0...W, using: &gr), y = CGFloat.random(in: 0...(H * 0.6), using: &gr)
            ctx.fill(Path(ellipseIn: CGRect(x: x, y: y, width: 1.3, height: 1.3)), with: .color(line.opacity(0.07)))
        }
        // wall clock
        let ck = CGRect(x: W * 0.5 - 12, y: H * 0.07, width: 24, height: 24)
        ctx.fill(Path(ellipseIn: ck), with: .color(paperCream)); ctx.stroke(Path(ellipseIn: ck), with: .color(line), lineWidth: 2)
        var hands = Path(); hands.move(to: CGPoint(x: ck.midX, y: ck.midY - 8)); hands.addLine(to: CGPoint(x: ck.midX, y: ck.midY)); hands.addLine(to: CGPoint(x: ck.midX + 6, y: ck.midY + 2))
        ctx.stroke(hands, with: .color(line), style: StrokeStyle(lineWidth: 1.8, lineCap: .round, lineJoin: .round))

        if style.map({ $0.decorations.contains(.window) }) ?? (level >= 4) {   // window with a night sky, and fairy lights
            let win = CGRect(x: W * 0.07, y: H * 0.1, width: W * 0.2, height: H * 0.3)
            let wp = Path(roundedRect: win, cornerRadius: 12)
            ctx.fill(wp, with: .color(Color(UIColor(hex: 0x1B2E24))))
            var st = Seeded("stars")
            for _ in 0..<9 { ctx.fill(Path(ellipseIn: CGRect(x: win.minX + CGFloat.random(in: 8...(win.width - 8), using: &st), y: win.minY + CGFloat.random(in: 8...(win.height - 8), using: &st), width: 2.4, height: 2.4)), with: .color(Color(UIColor(hex: 0xF3D58A)))) }
            var cross = Path(); cross.move(to: CGPoint(x: win.midX, y: win.minY)); cross.addLine(to: CGPoint(x: win.midX, y: win.maxY)); cross.move(to: CGPoint(x: win.minX, y: win.midY)); cross.addLine(to: CGPoint(x: win.maxX, y: win.midY))
            ctx.stroke(cross, with: .color(Theme.wood), lineWidth: 3)
            ctx.stroke(wp, with: .color(Theme.wood), lineWidth: 5); ctx.stroke(wp, with: .color(line), lineWidth: 1.4)
            var wire = Path(); wire.move(to: CGPoint(x: 0, y: H * 0.05))
            wire.addCurve(to: CGPoint(x: W, y: H * 0.05), control1: CGPoint(x: W * 0.3, y: H * 0.2), control2: CGPoint(x: W * 0.7, y: H * 0.2))
            ctx.stroke(wire, with: .color(line.opacity(0.5)), lineWidth: 1.2)
            for i in 1..<9 {
                let f = CGFloat(i) / 9, x = W * f, y = H * (0.05 + 0.1 * sin(.pi * f) * 1.0) + H * 0.02
                ctx.fill(Path(ellipseIn: CGRect(x: x - 9, y: y - 9, width: 18, height: 18)), with: .color(Color(UIColor(hex: 0xE8A64A)).opacity(0.25)))
                ctx.fill(Path(ellipseIn: CGRect(x: x - 3, y: y - 3, width: 6, height: 6)), with: .color(Color(UIColor(hex: 0xF3D58A))))
            }
        }
        if style.map({ $0.decorations.contains(.bookshelf) }) ?? (level >= 3) {   // bookshelf
            let sx = W * 0.64, sw = W * 0.31
            for (k, y) in [H * 0.22, H * 0.39].enumerated() {
                var bx = sx + 6
                var seed = Seeded("shelf\(k)")
                while bx < sx + sw - 14 {
                    let bw = CGFloat.random(in: 7...12, using: &seed), bh = CGFloat.random(in: 18...30, using: &seed)
                    let col = NibPalette.covers[Int(seed.next() % 6)]
                    let book = Path(roundedRect: CGRect(x: bx, y: y - bh, width: bw, height: bh), cornerRadius: 2)
                    ctx.fill(book, with: .color(Color(UIColor(hex: col.base)))); ctx.stroke(book, with: .color(line), lineWidth: 1.3)
                    bx += bw + 1.5
                }
                ctx.fill(Path(roundedRect: CGRect(x: sx, y: y, width: sw, height: 5), cornerRadius: 2), with: .color(Theme.wood))
                ctx.stroke(Path(roundedRect: CGRect(x: sx, y: y, width: sw, height: 5), cornerRadius: 2), with: .color(line), lineWidth: 1.3)
            }
        }
        if style.map({ $0.decorations.contains(.rug) }) ?? (level >= 1) {   // rug
            let rug = CGRect(x: W * 0.12, y: H * 0.8, width: W * 0.76, height: H * 0.15)
            ctx.fill(Path(ellipseIn: rug), with: .color(Color(UIColor(hex: 0xB5532F)).opacity(0.85)))
            ctx.stroke(Path(ellipseIn: rug.insetBy(dx: 8, dy: 4)), with: .color(Color(UIColor(hex: 0xF1E7D0)).opacity(0.7)), style: StrokeStyle(lineWidth: 1.6, dash: [5, 4]))
            ctx.stroke(Path(ellipseIn: rug), with: .color(line.opacity(0.7)), lineWidth: 1.6)
        }
        if style.map({ $0.decorations.contains(.fern) }) ?? (level >= 2) {   // plant
            let px = W * 0.085, py = H * 0.6
            for (dx, dy, rot) in [(-9.0, -22.0, -30.0), (9.0, -24.0, 30.0), (0.0, -30.0, 0.0), (-3.0, -16.0, -12.0)] {
                ctx.drawLayer { l in
                    l.translateBy(x: px + dx, y: py + dy); l.rotate(by: .degrees(rot))
                    let leaf = Path(ellipseIn: CGRect(x: -6, y: -14, width: 12, height: 28))
                    l.fill(leaf, with: .color(Color(UIColor(hex: 0x5F8F5A)))); l.stroke(leaf, with: .color(line), lineWidth: 1.4)
                }
            }
            var pot = Path(); pot.move(to: CGPoint(x: px - 13, y: py - 6)); pot.addLine(to: CGPoint(x: px + 13, y: py - 6)); pot.addLine(to: CGPoint(x: px + 9, y: py + 14)); pot.addLine(to: CGPoint(x: px - 9, y: py + 14)); pot.closeSubpath()
            ctx.fill(pot, with: .color(Color(UIColor(hex: 0xC8643C)))); ctx.stroke(pot, with: .color(line), style: StrokeStyle(lineWidth: 1.8, lineJoin: .round))
        }
        if style?.decorations.contains(.pennant) == true {
            var banner = Path(); banner.move(to: CGPoint(x: W * 0.43, y: H * 0.21)); banner.addLine(to: CGPoint(x: W * 0.57, y: H * 0.21))
            banner.addLine(to: CGPoint(x: W * 0.57, y: H * 0.4)); banner.addLine(to: CGPoint(x: W * 0.5, y: H * 0.36))
            banner.addLine(to: CGPoint(x: W * 0.43, y: H * 0.4)); banner.closeSubpath()
            ctx.fill(banner, with: .color(Color(UIColor(hex: 0xD4A34D))))
            ctx.stroke(banner, with: .color(line), lineWidth: 1.6)
            ctx.draw(Text("kept").font(.custom("Caveat", size: max(10, W * 0.045))).foregroundColor(line), at: CGPoint(x: W * 0.5, y: H * 0.28))
        }
        if glow {   // lamp light on the wall
            let c = CGPoint(x: W * 0.9, y: H * 0.42)
            ctx.fill(Path(ellipseIn: CGRect(x: c.x - W * 0.5, y: c.y - H * 0.5, width: W, height: H)),
                     with: .radialGradient(Gradient(colors: [Color(UIColor(hex: 0xE8A64A)).opacity(0.38), .clear]), center: c, startRadius: 0, endRadius: W * 0.5))
        }
    }

    // Everything in front of the Nibs: the table, teacups, the lamp.
    private static func front(_ ctx: inout GraphicsContext, _ sz: CGSize, _ n: Int, _ present: [Bool], _ L: Layout) {
        let W = L.W, H = L.H, line = Theme.line
        let top = CGRect(x: W * 0.06, y: L.surfaceTop, width: W * 0.88, height: H * 0.06)
        let apron = Path(roundedRect: CGRect(x: W * 0.09, y: top.maxY - 4, width: W * 0.82, height: H * 0.1), cornerRadius: 8)
        for lx in [W * 0.12, W * 0.84] {
            let leg = Path(roundedRect: CGRect(x: lx, y: top.maxY, width: W * 0.04, height: H * 0.27), cornerRadius: 4)
            ctx.fill(leg, with: .color(Theme.wood)); ctx.stroke(leg, with: .color(line), lineWidth: 1.6)
        }
        ctx.fill(apron, with: .color(Theme.wood)); ctx.stroke(apron, with: .color(line), lineWidth: 1.8)
        let tp = Path(roundedRect: top, cornerRadius: 12)
        ctx.fill(tp, with: .color(Theme.cloth)); ctx.stroke(tp, with: .color(line), lineWidth: 2)
        var hem = Path(); hem.move(to: CGPoint(x: top.minX + 10, y: top.maxY - 5)); hem.addLine(to: CGPoint(x: top.maxX - 10, y: top.maxY - 5))
        ctx.stroke(hem, with: .color(Color(UIColor(hex: 0xF1E7D0)).opacity(0.35)), style: StrokeStyle(lineWidth: 1.2, dash: [4, 4]))
        // teacups, one per person sitting
        for i in 0..<min(n, present.count) where present[i] {
            let x = L.cx(i) + L.slotW * 0.28, y = top.minY + top.height * 0.45
            let cup = Path(roundedRect: CGRect(x: x - 7, y: y - 8, width: 14, height: 11), cornerRadius: 4)
            ctx.fill(cup, with: .color(paperCream)); ctx.stroke(cup, with: .color(line), lineWidth: 1.5)
            var handle = Path(); handle.addArc(center: CGPoint(x: x + 8, y: y - 3), radius: 3.5, startAngle: .degrees(-90), endAngle: .degrees(90), clockwise: false)
            ctx.stroke(handle, with: .color(line), lineWidth: 1.5)
            var steam = Path(); steam.move(to: CGPoint(x: x - 2, y: y - 11)); steam.addCurve(to: CGPoint(x: x - 1, y: y - 20), control1: CGPoint(x: x - 6, y: y - 14), control2: CGPoint(x: x + 3, y: y - 17))
            ctx.stroke(steam, with: .color(line.opacity(0.35)), style: StrokeStyle(lineWidth: 1.4, lineCap: .round))
        }
        // desk lamp
        let lx = W * 0.9, ly = top.minY + top.height * 0.35
        var arm = Path(); arm.move(to: CGPoint(x: lx, y: ly)); arm.addLine(to: CGPoint(x: lx - 4, y: ly - H * 0.13))
        ctx.stroke(arm, with: .color(line), style: StrokeStyle(lineWidth: 3, lineCap: .round))
        let base = Path(roundedRect: CGRect(x: lx - 11, y: ly - 3, width: 22, height: 6), cornerRadius: 3)
        ctx.fill(base, with: .color(Theme.wood)); ctx.stroke(base, with: .color(line), lineWidth: 1.5)
        var shade = Path(); shade.move(to: CGPoint(x: lx - 4 - 14, y: ly - H * 0.13 + 12)); shade.addLine(to: CGPoint(x: lx - 4 - 6, y: ly - H * 0.13 - 4)); shade.addLine(to: CGPoint(x: lx - 4 + 6, y: ly - H * 0.13 - 4)); shade.addLine(to: CGPoint(x: lx - 4 + 14, y: ly - H * 0.13 + 12)); shade.closeSubpath()
        ctx.fill(shade, with: .color(Color(UIColor(hex: 0xE8A64A)))); ctx.stroke(shade, with: .color(line), style: StrokeStyle(lineWidth: 1.8, lineJoin: .round))
    }
}

// MARK: - Debug gallery (Settings, debug builds only)

struct NibGalleryView: View {
    private let sample: [NookSeatInfo] = [
        .init(id: "a", name: "Maya", goal: "Finish organic chem set 4", mood: .focused, cover: 0, present: true, pencil: true),
        .init(id: "b", name: "Dev", goal: "Read two papers", mood: .focused, cover: 1, present: true),
        .init(id: "c", name: "Juno", goal: nil, mood: .idle, cover: 2, present: false),
    ]
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Theme.Space.l) {
                Text("Nib").font(Theme.display).foregroundStyle(Theme.ink)
                SectionLabel("Moods")
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: Theme.Space.m) {
                        ForEach(Array(NibMood.allCases.enumerated()), id: \.offset) { i, m in
                            VStack { NibView(mood: m, cover: i, size: 74, pencil: m == .focused); Text("\(String(describing: m))").font(.caption).foregroundStyle(Theme.inkSoft) }
                        }
                    }.padding(.vertical, 6)
                }
                SectionLabel("Covers")
                HStack { ForEach(0..<NibPalette.covers.count, id: \.self) { NibView(mood: .idle, cover: $0, size: 46) } }
                SectionLabel("The nook as it grows (streak days 0, 3, 7, 14, 30)")
                ForEach([0, 3, 7, 14, 30], id: \.self) { d in
                    NookScene(level: NookScene.level(forDays: d), seats: d == 30 ? sample : Array(sample.prefix(d == 0 ? 1 : 2)), compact: false, label: "Nook at \(d) days")
                }
            }
            .padding(Theme.Space.xl)
        }
        .background(PaperBackground(lamp: 0.3))
        .navigationTitle("Nib gallery").navigationBarTitleDisplayMode(.inline)
    }
}
