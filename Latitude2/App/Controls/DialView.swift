import LatitudeKit
import SwiftUI

/// The control dial: one glass ring rising from the screen's edge, its knurled rim turning with the lit key's value, the ladder's ticks
/// and numerals, walls at the ladder's ends, and the value in use under an amber index. A drag on the ring turns it; a flick coasts.
/// Drawn in screen coordinates.
struct DialView: View {
    let model: ControlsModel
    let layout: CameraLayout
    let screen: CGSize

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.uprightDegrees) private var degrees
    @Environment(\.dynamicTypeSize) private var type

    @State private var rim = 0.0                 // the rotation drawn: the model's, sprung across jumps made with no finger down
    @State private var flashes = 0               // one more for each stop crossed, unless it came hard on the last
    @State private var lastStop = Date.distantPast
    @State private var drag = Drag.idle
    @State private var moves: [(time: Date, degrees: Double)] = []
    /// Where the touch in progress began; the system resets it when it cancels a gesture without ending it.
    @GestureState private var touch: CGPoint?

    private enum Drag: Equatable {
        case idle
        case turning(ControlKey, start: CGPoint, last: CGPoint)
        case ignored(start: CGPoint)
    }

    private var fingerDown: Bool { if case .turning = drag { true } else { false } }

    var body: some View {
        let (rect, drawn) = collar
        let band = Band(centre: layout.dialCentre, inner: layout.labelBandInner, outer: layout.dialRadius, clip: drawn)
        let lit = model.dial.lit
        let face = model.keys[lit.rawValue]
        let automatic = model.dial.stop.value == nil && model.dial.ladders[lit]?.autoIndex != nil   // on its automatic stop: "A" over the camera's live value
        let scale = ControlStyle.dialScale(layout), strong = contrast == .increased
        ZStack(alignment: .topLeading) {
            backing(drawn)
                .frame(width: screen.width, height: screen.height)
                .allowsHitTesting(false)
                .accessibilityHidden(true)
            Color.clear
                .place(drawn)
                .accessibilityElement()
                .accessibilityLabel(ControlStyle.dialName(face.name))
                .accessibilityHint("Swipe up or down to change it.")
                .accessibilityValue([ControlStyle.spoken(face.value, iso: lit == .iso, focus: lit == .focus), ControlStyle.spoken(face.mark)].compactMap { $0 }.joined(separator: ", "))
                .accessibilityAdjustableAction { direction in
                    switch direction {
                    case .increment: model.step(1)
                    case .decrement: model.step(-1)
                    @unknown default: break
                    }
                }
            DialFaceLayer(rotation: rim, turn: model.dial.turn, ladder: model.dial.ladders[lit], layout: layout,
                          collar: band.path(in: .zero), flashes: flashes, scale: scale, strong: strong, onlyLit: type > .accessibility3)
                .frame(width: screen.width, height: screen.height)
                .allowsHitTesting(false)
                .accessibilityHidden(true)
            CollarEdge(layout: layout, right: layout.dialCentre.x > screen.width / 2, collar: band.path(in: .zero), strong: strong)
                .frame(width: screen.width, height: screen.height)
                .allowsHitTesting(false)
                .accessibilityHidden(true)
            DialIndexLayer(upright: degrees, value: automatic ? model.dial.stop.label : face.value,
                           mark: automatic ? Self.automaticLine(face, stopLabel: model.dial.stop.label) : ControlStyle.markText(for: face),
                           layout: layout, scale: scale, flashes: flashes, strong: strong, onlyMark: type > .accessibility3)
                .equatable()
                .frame(width: screen.width, height: screen.height)
                .allowsHitTesting(false)
                .accessibilityHidden(true)
            Color.clear
                .frame(width: screen.width, height: screen.height)
                .contentShape(Ring(layout: layout, clip: reach(rect)))
                .gesture(turning)
                .accessibilityHidden(true)
            if model.dial.isCoasting {
                TimelineView(.animation) { context in
                    Color.clear.onChange(of: context.date) { old, new in model.tick(seconds: new.timeIntervalSince(old)) }
                }
                .frame(width: 0, height: 0)
                .accessibilityHidden(true)
            }
        }
        .frame(width: screen.width, height: screen.height, alignment: .topLeading)
        // Under a finger the dial swells a little about its centre and settles back when it lifts; only the scale animates.
        .animation(reduceMotion ? nil : ControlStyle.engage) {
            $0.scaleEffect(fingerDown ? ControlStyle.engagedDial : 1,
                           anchor: UnitPoint(x: layout.dialCentre.x / max(1, screen.width), y: layout.dialCentre.y / max(1, screen.height)))
        }
        .onChange(of: Rim(lit: lit, rotation: model.dial.rotation), initial: true) { old, new in
            // Under a finger or in a coast the rim tracks exactly, so it never lags the detents felt. With no finger down a settle,
            // a step or a skipped refused stop jumps it: spring it there. A new key's ladder just appears.
            if old.lit == new.lit, !reduceMotion, !fingerDown, !model.dial.isCoasting, new.rotation != rim {
                withAnimation(.spring(response: 0.22, dampingFraction: 0.86)) { rim = new.rotation }
            } else {
                rim = new.rotation
            }
        }
        .onChange(of: Rim(lit: lit, rotation: Double(model.dial.index[lit] ?? 0))) { old, new in
            // Only a stop that stands alone flashes: during a fast turn or a coast the flash would strobe.
            let now = Date()
            if old.lit == new.lit, !reduceMotion, now.timeIntervalSince(lastStop) >= 0.06 { flashes += 1 }
            lastStop = now
        }
        .onChange(of: layout) {
            guard case .turning(_, let start, _) = drag else { return }
            model.dragCancelled()
            drag = .ignored(start: start)
        }
        .onChange(of: touch) { _, now in
            // Reset without an end: the system took the touch (Control Centre, a call, the app going inactive).
            guard now == nil else { return }
            abandon()
        }
    }

    /// The small line under "A": the camera's live value, led by HELD while the lens rest holds it, so the dial never hides a hold.
    static func automaticLine(_ face: KeyFace, stopLabel: String) -> String? {
        if face.mark == .held { return "HELD · \(face.value)" }
        return face.value == stopLabel ? nil : face.value
    }

    private struct Rim: Equatable { let lit: ControlKey; let rotation: Double }

    // MARK: - Touch

    private var turning: some Gesture {
        DragGesture(minimumDistance: 0)
            .updating($touch) { value, state, _ in state = value.startLocation }
            .onChanged { value in
                // A new start means the last touch ended unseen.
                switch drag {
                case .turning(_, let start, _) where start != value.startLocation: abandon()
                case .ignored(let start) where start != value.startLocation: drag = .idle
                default: break
                }
                switch drag {
                case .idle:
                    guard ControlStyle.isOnRing(value.startLocation, layout: layout) else { drag = .ignored(start: value.startLocation); return }
                    model.dragBegan()
                    moves = []
                    drag = .turning(model.dial.lit, start: value.startLocation, last: value.startLocation)
                    turn(to: value.location, at: value.time)
                case .turning: turn(to: value.location, at: value.time)
                case .ignored: break
                }
            }
            .onEnded { value in
                defer { drag = .idle; moves = [] }
                guard case .turning(let key, let start, _) = drag, key == model.dial.lit, start == value.startLocation else { return }
                model.dragEnded(velocity: ControlStyle.releaseVelocity(velocity(at: value.time), degreesPerStop: model.dial.ladders[key]?.degreesPerStop ?? 6))
            }
    }

    /// Ends a drag that will get no end of its own.
    private func abandon() {
        if fingerDown { model.dragCancelled() }
        drag = .idle
        moves = []
    }

    /// Higher stops sit clockwise of the index and the rim follows the finger, so a clockwise movement lowers the value.
    private func turn(to point: CGPoint, at time: Date) {
        guard case .turning(let key, let start, let last) = drag else { return }
        // A key lit by another finger ends this drag: its movement must not turn the new key.
        guard key == model.dial.lit else { drag = .ignored(start: start); return }
        let degrees = -ControlStyle.dragTurn(from: last, to: point, layout: layout)
        drag = .turning(key, start: start, last: point)
        guard degrees != 0 else { return }
        model.dragged(byDegrees: degrees)
        moves.append((time, degrees))
        moves.removeAll { time.timeIntervalSince($0.time) > 0.08 }
    }

    /// Degrees per second over the last 80 ms of movement.
    private func velocity(at end: Date) -> Double {
        let recent = moves.filter { end.timeIntervalSince($0.time) <= 0.08 }
        guard let first = recent.first else { return 0 }
        let span = max(end.timeIntervalSince(first.time), 1.0 / 60)
        return recent.reduce(0) { $0 + $1.degrees } / span
    }

    /// Where a drag may start, besides the ring itself: the collar, 12 pt beyond its curved edge, never past the screen-edge side
    /// of a quarter dial (that side is the safe inset).
    private func reach(_ rect: CGRect) -> CGRect {
        switch layout.dial {
        case .half: return CGRect(x: rect.minX - 12, y: rect.minY - 12, width: rect.width + 24, height: rect.height + 12)
        case .quarter where layout.dialCentre.x > screen.width / 2:
            return CGRect(x: rect.minX - 12, y: rect.minY - 12, width: rect.width + 12, height: rect.height + 12)
        case .quarter: return CGRect(x: rect.minX, y: rect.minY - 12, width: rect.width + 12, height: rect.height + 12)
        }
    }

    // MARK: - Collar

    /// What the ring sits on. Under the picture it has no plate: its ticks and keys sit straight on the room colour. Where it lies over
    /// the picture (the open Duo's quarter ring, the folded Duo's half ring) it gets a smoked glass disc, enough to hold its ticks over
    /// a bright sky.
    @ViewBuilder private func backing(_ drawn: CGRect) -> some View {
        if layout.dial == .quarter || layout.frame.maxY > layout.dialCentre.y - layout.dialRadius + 1 {
            let c = layout.dialCentre, R = layout.dialRadius
            let disc = Path(ellipseIn: CGRect(x: c.x - R, y: c.y - R, width: 2 * R, height: 2 * R)).intersection(Path(drawn))
            ZStack {
                if reduceTransparency {
                    disc.fill(ControlStyle.plate)
                } else {
                    Rectangle().fill(.ultraThinMaterial).clipShape(disc)
                    disc.fill(Color(hex: 0x05070A).opacity(0.45))
                }
            }
        }
    }

    /// The ring's extent, as the mockup draws it: a half ring rising from the bottom edge, or a quarter ring in a bottom corner.
    /// Returns where a touch may reach and the drawn rectangle: the quarter ring ends at the safe edge, so it never runs under a side
    /// strip's status icons.
    private var collar: (CGRect, CGRect) {
        let c = layout.dialCentre, R = layout.dialRadius, height = max(0, screen.height - (c.y - R))
        switch layout.dial {
        case .half:
            let r = CGRect(x: c.x - R, y: c.y - R, width: 2 * R, height: height)
            return (r, r)
        case .quarter where c.x > screen.width / 2:
            // The centre sits 6 in from the safe side.
            let r = CGRect(x: c.x - R, y: c.y - R, width: R + 6, height: height)
            return (r, r)
        case .quarter:
            let r = CGRect(x: c.x - 6, y: c.y - R, width: R + 6, height: height)
            return (r, r)
        }
    }
}

/// The collar's curved edge under one light from above: a lit lip, white 55% where the light falls (the top of the half ring,
/// the index on the quarter ring) fading to 10% a quarter turn away, and the 1 pt rim over it. Increase Contrast: the rim alone, full white.
private struct CollarEdge: View {
    let layout: CameraLayout
    let right: Bool
    let collar: Path
    let strong: Bool

    var body: some View {
        let c = layout.dialCentre, R = layout.dialRadius, strong = strong, collar = collar
        let (from, to): (Double, Double) = switch layout.dial {
        case .half: (-.pi, 0)
        case .quarter: right ? (-.pi, -.pi / 2) : (-.pi / 2, 0)
        }
        let top = layout.dial == .half ? -Double.pi / 2 : Double(layout.dialIndex)
        Canvas { g, _ in
            g.clip(to: collar)
            func arc(_ a0: Double, _ a1: Double, _ r: CGFloat) -> Path {
                Path { $0.addArc(center: c, radius: r, startAngle: .radians(a0), endAngle: .radians(a1), clockwise: false) }
            }
            if !strong {
                let steps = 90, d = (to - from) / Double(steps)
                for i in 0..<steps {
                    let a = from + (Double(i) + 0.5) * d
                    g.stroke(arc(from + Double(i) * d, from + Double(i + 1) * d + d * 0.1, R - 0.75),
                             with: .color(.white.opacity(0.1 + 0.45 * max(0, cos(a - top)))), lineWidth: 1.5)
                }
            }
            g.stroke(arc(from, to, R - 0.5), with: .color(strong ? .white : .white.opacity(0.18)), lineWidth: 1)
            // The ring's inner edge: a hairline, or the 2 pt edge under Increase Contrast.
            g.stroke(arc(from, to, layout.labelBandInner + (strong ? 1 : 0.5)), with: .color(strong ? .white : .white.opacity(0.3)), lineWidth: strong ? 2 : 1)
        }
    }
}

/// Where a drag may start: the ring between the label band's inner edge and the rim + 12 pt, inside `clip`
/// (keys sit above it and take their own taps).
private struct Ring: Shape {
    let layout: CameraLayout
    let clip: CGRect

    func path(in rect: CGRect) -> Path {
        let c = layout.dialCentre, outer = layout.dialRadius + 12, inner = max(0, layout.labelBandInner)
        return Path(ellipseIn: CGRect(x: c.x - outer, y: c.y - outer, width: 2 * outer, height: 2 * outer))
            .subtracting(Path(ellipseIn: CGRect(x: c.x - inner, y: c.y - inner, width: 2 * inner, height: 2 * inner)))
            .intersection(Path(clip))
    }
}

/// The ring's glass, in screen coordinates: the band between the ring's inner edge and its rim, inside `clip`.
private struct Band: Shape {
    let centre: CGPoint
    let inner: CGFloat
    let outer: CGFloat
    let clip: CGRect

    func path(in rect: CGRect) -> Path {
        let c = centre, r0 = max(0, inner), r1 = max(r0, outer)
        return Path(ellipseIn: CGRect(x: c.x - r1, y: c.y - r1, width: 2 * r1, height: 2 * r1))
            .subtracting(Path(ellipseIn: CGRect(x: c.x - r0, y: c.y - r0, width: 2 * r0, height: 2 * r0)))
            .intersection(Path(clip))
    }
}

/// The turning parts, in screen coordinates. `rotation` animates, so a spring carries the ticks with the rim.
private struct DialFaceLayer: View, Animatable {
    nonisolated var rotation: Double
    let turn: Double
    let ladder: Ladder?
    let layout: CameraLayout
    let collar: Path
    let flashes: Int
    let scale: CGFloat
    let strong: Bool                // Increase Contrast: the fade toward the ends is floored so nothing goes near-invisible
    var onlyLit = false             // above AX3 only the value in use is printed (DialIndexLayer), large

    nonisolated var animatableData: Double {
        get { rotation }
        set { rotation = newValue }
    }

    /// The knurl's two faces about the origin, made once per radius and turned with the context: fine teeth at a 3.25 pt pitch
    /// whatever the radius, light and dark faces 1 : 1, no land, in a band 1.5 pt inside the rim (the lip has that 1.5 pt).
    private static var knurls: [CGFloat: [Path]] = [:]

    private static func knurl(_ R: CGFloat) -> [Path] {
        if let made = knurls[R] { return made }
        let teeth = max(1, Int((2 * Double.pi * Double(R) / 3.25).rounded()))
        let tooth = 2 * Double.pi / Double(teeth)
        var faces = [Path(), Path()]                  // light, dark
        for i in 0..<teeth {
            let a = Double(i) * tooth
            band(&faces[0], R - 6.5, R - 1.5, a, a + tooth / 2)
            band(&faces[1], R - 6.5, R - 1.5, a + tooth / 2, a + tooth)
        }
        knurls[R] = faces
        return faces
    }

    /// One label per tick that shows one. The automatic stop gives way near the index (17 degrees for shutter and white balance,
    /// 12 for the rest) unless it is the stop in use. Between NEAR and FAR focus prints only its middle, 10; the rest are ticks.
    private func labelled(_ ticks: [DialTick], _ ladder: Ladder, index: Double) -> [(DialTick, String)] {
        let near = ladder.key == .shutter || ladder.key == .whiteBalance ? 17.0 : 12
        return ticks.compactMap { t in
            guard !t.isSelected, var label = t.label else { return nil }
            let off = (t.angle - index) * 180 / .pi
            let i = Int(((off - rotation) / ladder.degreesPerStop).rounded())
            guard ladder.stops.indices.contains(i) else { return nil }
            if i == ladder.autoIndex, abs(off) < near { return nil }
            if label.isEmpty, ladder.key == .focus, i == 10 { label = "10" }
            return label.isEmpty ? nil : (t, label)
        }
    }

    var body: some View {
        let c = layout.dialCentre, R = layout.dialRadius, index = Double(layout.dialIndex)
        let ticks = ladder.map { DialFace.ticks(ladder: $0, rotation: rotation, index: index, shape: layout.dial, turn: turn) } ?? []
        let labels = onlyLit ? [] : ladder.map { labelled(ticks, $0, index: index) } ?? []
        // Walls half a stop past each end of the ladder, where the travel stops, when they are in sight.
        let walls: [Double] = ladder.map { l in
            [-0.5, Double(l.stops.count) - 0.5].map { $0 * l.degreesPerStop + rotation }.filter { abs($0) <= DialFace.visibleSpan(layout.dial) }
                .map { index + $0 * .pi / 180 }
        } ?? []
        let names = Array(Set(labels.map(\.1))).sorted()
        let faces = Self.knurl(R), turned = Angle.degrees(rotation), collar = collar, size = 11.5 * scale, k = scale
        let tickFloor = strong ? 0.5 : 0, numeralFloor = strong ? 0.6 : 0
        ZStack {
            // Knurled rim, turning with the value. One light from above: each light face is multiplied by 0.35 + 0.65 × its height
            // above the centre (as a share of R), which is linear in y, so one vertical gradient lights them all.
            Canvas { g, _ in
                g.clip(to: collar)
                g.drawLayer { l in
                    var t = l
                    t.translateBy(x: c.x, y: c.y)
                    t.rotate(by: turned)
                    t.fill(faces[0], with: .color(.white.opacity(strong ? 0.5 : 0.26)))
                    l.blendMode = .destinationIn
                    l.fill(Path(CGRect(x: c.x - R, y: c.y - R, width: 2 * R, height: 2 * R)),
                           with: .linearGradient(Gradient(colors: [.white, .white.opacity(0.35)]),
                                                 startPoint: CGPoint(x: c.x, y: c.y - R), endPoint: CGPoint(x: c.x, y: c.y)))
                }
                g.translateBy(x: c.x, y: c.y)
                g.rotate(by: turned)
                g.fill(faces[1], with: .color(.black.opacity(0.22)))
            }
            // Ticks and numerals. A stop reached flashes only the tick under the index (the value flashes with it, in DialIndexLayer).
            KeyframeAnimator(initialValue: 0.0, trigger: flashes) { glow in
                Canvas { g, _ in
                    for t in ticks {
                        let a = t.angle, cs = cos(a), sn = sin(a)
                        let long = t.isWhole || t.isSelected
                        // The tick under the index starts below the index's tip.
                        let outer = R - (t.isSelected ? 11 : 7) * k, inner = R - (t.isSelected ? 17 : long ? 19 : 12) * k
                        var line = Path()
                        line.move(to: CGPoint(x: c.x + outer * cs, y: c.y + outer * sn))
                        line.addLine(to: CGPoint(x: c.x + inner * cs, y: c.y + inner * sn))
                        let alpha = t.isSelected ? min(1, 0.95 * (1 + glow)) : (t.isWhole ? 0.95 : 0.5) * max(t.fade, tickFloor)
                        g.stroke(line, with: .color(.white.opacity(alpha)), lineWidth: (long ? 1.6 : 1) * (t.isSelected ? 1 + glow * 0.6 : 1))
                    }
                    for a in walls {
                        var wall = Path()
                        wall.move(to: CGPoint(x: c.x + (R - 2) * cos(a), y: c.y + (R - 2) * sin(a)))
                        // Only through the tick band: any deeper and it runs into the numeral (or the lit value) beside it.
                        wall.addLine(to: CGPoint(x: c.x + (R - 20 * k) * cos(a), y: c.y + (R - 20 * k) * sin(a)))
                        g.stroke(wall, with: .color(.white), style: StrokeStyle(lineWidth: 4, lineCap: .round))
                    }
                    for (t, label) in labels {
                        guard let symbol = g.resolveSymbol(id: label) else { continue }
                        var n = g
                        n.translateBy(x: c.x + (R - 31 * k) * cos(t.angle), y: c.y + (R - 31 * k) * sin(t.angle))
                        n.rotate(by: .radians(t.angle + .pi / 2))
                        n.opacity = 0.85 * max(t.fade, numeralFloor)
                        n.draw(symbol, at: .zero, anchor: .center)
                    }
                } symbols: {
                    ForEach(names, id: \.self) { name in
                        ControlStyle.valueText(name, size: size, weight: .semibold).foregroundStyle(.white).tag(name)
                    }
                }
            } keyframes: { _ in
                MoveKeyframe(0.9)
                LinearKeyframe(0, duration: 0.13)
            }
        }
    }

    /// Adds the part of the ring about the origin between radii `r0` and `r1` from angle `a0` to `a1`.
    private static func band(_ p: inout Path, _ r0: CGFloat, _ r1: CGFloat, _ a0: Double, _ a1: Double) {
        p.move(to: CGPoint(x: r1 * cos(a0), y: r1 * sin(a0)))
        p.addArc(center: .zero, radius: r1, startAngle: .radians(a0), endAngle: .radians(a1), clockwise: false)
        p.addLine(to: CGPoint(x: r0 * cos(a1), y: r0 * sin(a1)))
        p.addArc(center: .zero, radius: r0, startAngle: .radians(a1), endAngle: .radians(a0), clockwise: true)
        p.closeSubpath()
    }
}

/// The value in use, standing under the index, its mark beneath, and the amber index. Does not move with the rim.
/// Each lone stop reached brightens the value for 130 ms.
private struct DialIndexLayer: View, Equatable {
    let upright: Double              // degrees to turn the value and its mark, about their own place, so they read upright
    let value: String
    let mark: String?
    let layout: CameraLayout
    let scale: CGFloat
    let flashes: Int
    let strong: Bool                // Increase Contrast: the mark line at full white
    var onlyMark = false            // above AX3 the lit key's plate carries the value; printing it here too would sit under the plate

    var body: some View {
        let c = layout.dialCentre, R = layout.dialRadius, index = Double(layout.dialIndex), scale = scale
        let value = value, mark = mark, tri = ControlStyle.indexMark(layout), onlyMark = onlyMark
        KeyframeAnimator(initialValue: 0.0, trigger: flashes) { glow in
            Canvas { g, _ in
                var v = g
                // On the half ring the value's place does not scale: the index above it and the top key below it bound it. The quarter
                // ring's band grows with its type, so there the place scales too, keeping the value under the index's tick and the
                // mark line inside the band.
                let depth = 31 * (layout.dial == .quarter ? scale : 1)
                v.translateBy(x: c.x + (R - depth) * cos(index), y: c.y + (R - depth) * sin(index))
                v.rotate(by: .radians(index + .pi / 2))
                v.rotate(by: .degrees(upright))               // 0 unless the interface is locked, where the index is at the top
                let text = ControlStyle.valueText(value, size: 17 * scale, weight: .bold)
                let fixed = mark == ControlStyle.markText(.fixed)     // a fixed value is not set here: muted, and no needle
                if !onlyMark { v.draw(text.foregroundStyle(fixed ? ControlStyle.muted : Color.amber), at: .zero, anchor: .center) }
                if glow > 0 && !onlyMark {
                    var w = v
                    w.opacity = glow * 0.4
                    w.draw(text.foregroundStyle(.white), at: .zero, anchor: .center)
                }
                if let mark, !onlyMark {
                    v.draw(Text(mark).font(.system(size: 8 * scale, weight: .semibold, design: .monospaced)).foregroundStyle(.white.opacity(strong ? 1 : 0.6)),
                           at: CGPoint(x: 0, y: 13 * scale), anchor: .center)     // 13, not 15: clear of the top key's cap
                }
                if !fixed { g.fill(tri, with: .color(.amber)) }
            }
        } keyframes: { _ in
            MoveKeyframe(0.9)
            LinearKeyframe(0, duration: 0.13)
        }
    }
}
