import LatitudeKit
import SwiftUI

/// The control dial: a raised glass collar with a knurled rim that turns with the lit key's value, the ladder's ticks and numerals,
/// and the value in use under an amber index. A drag on the ring turns it; a flick coasts. Drawn in screen coordinates.
struct DialView: View {
    let model: ControlsModel
    let layout: CameraLayout
    let screen: CGSize

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.colorSchemeContrast) private var contrast

    @State private var rim = 0.0                 // the rotation drawn: the model's, sprung across jumps made with no finger down
    @State private var flashes = 0               // one more for each stop crossed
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
        let (rect, shape) = collar
        let lit = model.dial.lit
        let face = model.keys[lit.rawValue]
        let automatic = model.dial.stop.value == nil && model.dial.ladders[lit]?.autoIndex != nil   // on its automatic stop: "A" over the camera's live value
        let scale = min(max(layout.dialRadius / 196, 0.9), 1.3)    // type grows with the dial; the 196 pt half dial is the reference
        ZStack(alignment: .topLeading) {
            plate(shape, height: rect.height)
                .place(rect)
                .accessibilityElement()
                .accessibilityLabel("\(ControlStyle.fullName(face.name)) dial")
                .accessibilityValue([ControlStyle.spoken(face.value, iso: lit == .iso), ControlStyle.spoken(face.mark)].compactMap { $0 }.joined(separator: ", "))
                .accessibilityAdjustableAction { direction in
                    switch direction {
                    case .increment: model.step(1)
                    case .decrement: model.step(-1)
                    @unknown default: break
                    }
                }
            DialFaceLayer(rotation: rim, turn: model.dial.turn, ladder: model.dial.ladders[lit], layout: layout,
                          collar: shape.path(in: rect), flashes: flashes, scale: scale)
                .frame(width: screen.width, height: screen.height)
                .allowsHitTesting(false)
                .accessibilityHidden(true)
            DialIndexLayer(value: automatic ? model.dial.stop.label : face.value,
                           mark: automatic ? Self.automaticLine(face, stopLabel: model.dial.stop.label) : ControlStyle.markText(for: face),
                           layout: layout, scale: scale)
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
            if old.lit == new.lit, !reduceMotion { flashes += 1 }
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
                model.dragEnded(velocity: velocity(at: value.time))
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
        let degrees = -ControlStyle.turn(from: last, to: point, about: layout.dialCentre)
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

    @ViewBuilder private func plate(_ shape: UnevenRoundedRectangle, height: CGFloat) -> some View {
        let strong = contrast == .increased
        ZStack {
            if reduceTransparency {
                shape.fill(ControlStyle.plate)
            } else {
                Color.clear.glassEffect(.smoked, in: shape)
                shape.fill(LinearGradient(colors: [.white.opacity(0.16), .white.opacity(0.05)], startPoint: .top, endPoint: .bottom))
                // The inner top highlight: a 1 pt line just inside the rim, along the top of the curve only.
                shape.inset(by: 1).stroke(LinearGradient(colors: [.white.opacity(0.45), .clear], startPoint: .top,
                                                         endPoint: UnitPoint(x: 0.5, y: 60 / max(height, 60))), lineWidth: 1)
                if !strong {
                    // The deep shade at the foot: the outside, moved up into the collar, blurred, kept inside.
                    Rectangle().fill(.black.opacity(0.3)).padding(-80)
                        .overlay { shape.blendMode(.destinationOut) }
                        .compositingGroup()
                        .offset(y: -30)
                        .blur(radius: 25)
                        .mask(shape)
                }
            }
            shape.strokeBorder(strong ? .white : .white.opacity(0.18), lineWidth: 1)
        }
        .outerShadow(shape, color: strong ? nil : .black.opacity(0.4), radius: 20, y: -12)
    }

    /// The dial's collar, as the mockup draws it: a half ring standing on the bottom edge, or a quarter ring in a bottom corner.
    private var collar: (CGRect, UnevenRoundedRectangle) {
        let c = layout.dialCentre, R = layout.dialRadius
        switch layout.dial {
        case .half:
            return (CGRect(x: c.x - R, y: c.y - R, width: 2 * R, height: screen.height - (c.y - R)),
                    UnevenRoundedRectangle(topLeadingRadius: R, topTrailingRadius: R))
        case .quarter where c.x > screen.width / 2:
            // The centre sits 6 in from the safe side, so the collar ends at the safe edge and stays out of any side inset.
            return (CGRect(x: c.x - R, y: c.y - R, width: R + 6, height: screen.height - (c.y - R)),
                    UnevenRoundedRectangle(topLeadingRadius: R))
        case .quarter:
            return (CGRect(x: c.x - 6, y: c.y - R, width: R + 6, height: screen.height - (c.y - R)),
                    UnevenRoundedRectangle(topTrailingRadius: R))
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

/// The turning parts, in screen coordinates. `rotation` animates, so a spring carries the ticks with the rim.
private struct DialFaceLayer: View, Animatable {
    nonisolated var rotation: Double
    let turn: Double
    let ladder: Ladder?
    let layout: CameraLayout
    let collar: Path
    let flashes: Int
    let scale: CGFloat

    nonisolated var animatableData: Double {
        get { rotation }
        set { rotation = newValue }
    }

    /// The knurl's three faces about the origin, made once per radius and turned with the context.
    private static var knurls: [CGFloat: [Path]] = [:]

    private static func knurl(_ R: CGFloat) -> [Path] {
        if let made = knurls[R] { return made }
        let tooth = 2 * Double.pi / Double(DialFace.teeth)
        var faces = [Path(), Path(), Path()]          // light, dark, land: 1 : 1 : 2
        for i in 0..<DialFace.teeth {
            let a = Double(i) * tooth
            band(&faces[0], R - 5, R, a, a + tooth / 4)
            band(&faces[1], R - 5, R, a + tooth / 4, a + tooth / 2)
            band(&faces[2], R - 5, R, a + tooth / 2, a + tooth)
        }
        knurls[R] = faces
        return faces
    }

    /// One label per tick that shows one. The automatic stop gives way near the index (17 degrees for shutter and white balance,
    /// 12 for the rest) unless it is the stop in use; focus's whole stops between NEAR and FAR read as percentages.
    private func labelled(_ ticks: [DialTick], _ ladder: Ladder, index: Double) -> [(DialTick, String)] {
        let near = ladder.key == .shutter || ladder.key == .whiteBalance ? 17.0 : 12
        return ticks.compactMap { t in
            guard !t.isSelected, var label = t.label else { return nil }
            let off = (t.angle - index) * 180 / .pi
            let i = Int(((off - rotation) / ladder.degreesPerStop).rounded())
            guard ladder.stops.indices.contains(i) else { return nil }
            if i == ladder.autoIndex, abs(off) < near { return nil }
            if label.isEmpty, ladder.key == .focus, t.isWhole, let v = ladder.stops[i].value { label = "\(Int((v * 100).rounded()))%" }
            return label.isEmpty ? nil : (t, label)
        }
    }

    var body: some View {
        let c = layout.dialCentre, R = layout.dialRadius, index = Double(layout.dialIndex)
        let ticks = ladder.map { DialFace.ticks(ladder: $0, rotation: rotation, index: index, shape: layout.dial, turn: turn) } ?? []
        let labels = ladder.map { labelled(ticks, $0, index: index) } ?? []
        let names = Array(Set(labels.map(\.1))).sorted()
        let faces = Self.knurl(R), turned = Angle.degrees(rotation), collar = collar, size = 11.5 * scale
        ZStack {
            // Knurled rim: 128 teeth, each a light face, a dark face and a land, turning with the value.
            Canvas { g, _ in
                g.clip(to: collar)
                g.translateBy(x: c.x, y: c.y)
                g.rotate(by: turned)
                g.fill(faces[0], with: .color(.white.opacity(0.42)))
                g.fill(faces[1], with: .color(.black.opacity(0.3)))
                g.fill(faces[2], with: .color(.white.opacity(0.06)))
            }
            // Ticks and numerals; each stop crossed flashes them to 1.9 times their brightness and back over 130 ms.
            KeyframeAnimator(initialValue: 0.0, trigger: flashes) { glow in
                Canvas { g, _ in
                    for t in ticks {
                        let a = t.angle, cs = cos(a), sn = sin(a)
                        let long = t.isWhole || t.isSelected, inner = R - (long ? 17 : 11)   // the tick under the index is always the full bright one
                        var line = Path()
                        line.move(to: CGPoint(x: c.x + (R - 5) * cs, y: c.y + (R - 5) * sn))
                        line.addLine(to: CGPoint(x: c.x + inner * cs, y: c.y + inner * sn))
                        let alpha = t.isSelected ? 0.95 : min(1, (t.isWhole ? 0.95 : 0.5) * t.fade * (1 + glow))
                        g.stroke(line, with: .color(.white.opacity(alpha)), lineWidth: long ? 1.6 : 1)
                    }
                    for (t, label) in labels {
                        guard let symbol = g.resolveSymbol(id: label) else { continue }
                        var n = g
                        n.translateBy(x: c.x + (R - 31) * cos(t.angle), y: c.y + (R - 31) * sin(t.angle))
                        n.rotate(by: .radians(t.angle + .pi / 2))
                        n.opacity = min(1, 0.85 * t.fade * (1 + glow))
                        n.draw(symbol, at: .zero, anchor: .center)
                    }
                } symbols: {
                    ForEach(names, id: \.self) { name in
                        Text(name).font(.system(size: size, weight: .semibold, design: .monospaced)).foregroundStyle(.white).tag(name)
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
private struct DialIndexLayer: View, Equatable {
    let value: String
    let mark: String?
    let layout: CameraLayout
    let scale: CGFloat

    var body: some View {
        let c = layout.dialCentre, R = layout.dialRadius, index = Double(layout.dialIndex), scale = scale
        let value = value, mark = mark
        Canvas { g, _ in
            var v = g
            v.translateBy(x: c.x + (R - 32) * cos(index), y: c.y + (R - 32) * sin(index))
            v.rotate(by: .radians(index + .pi / 2))
            v.draw(Text(value).font(.system(size: 17 * scale, weight: .bold, design: .monospaced)).foregroundStyle(Color.amber),
                   at: .zero, anchor: .center)
            if let mark {
                v.draw(Text(mark).font(.system(size: 8 * scale, weight: .semibold, design: .monospaced)).foregroundStyle(Color.amber.opacity(0.7)),
                       at: CGPoint(x: 0, y: 15 * scale), anchor: .center)
            }
            var m = g
            m.translateBy(x: c.x + (R + 1) * cos(index), y: c.y + (R + 1) * sin(index))
            m.rotate(by: .radians(index + .pi / 2))
            var tri = Path()
            tri.move(to: CGPoint(x: -6, y: -9))
            tri.addLine(to: CGPoint(x: 6, y: -9))
            tri.addLine(to: CGPoint(x: 0, y: 2))
            tri.closeSubpath()
            m.fill(tri, with: .color(.amber))
        }
    }
}
