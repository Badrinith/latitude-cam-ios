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

    @State private var rim = 0.0                 // the rotation drawn: the model's, sprung across jumps
    @State private var flashes = 0               // one more for each stop crossed
    @State private var drag = Drag.idle
    @State private var moves: [(time: Date, degrees: Double)] = []

    private enum Drag: Equatable { case idle, turning(ControlKey, last: CGPoint), ignored }

    var body: some View {
        let (rect, shape) = collar
        let lit = model.dial.lit
        let face = model.keys[lit.rawValue]
        ZStack(alignment: .topLeading) {
            plate(shape)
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
                          collar: shape.path(in: rect), flashes: flashes, value: face.value, mark: ControlStyle.markText(face.mark))
                .frame(width: screen.width, height: screen.height)
                .allowsHitTesting(false)
                .accessibilityHidden(true)
            Color.clear
                .frame(width: screen.width, height: screen.height)
                .contentShape(Ring(layout: layout), eoFill: true)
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
            // A refused stop skipped, a settle or a step jumps the rim: spring it there. A new key's ladder just appears.
            if old.lit == new.lit, !reduceMotion, abs(new.rotation - rim) > 2 {
                withAnimation(.spring(response: 0.22, dampingFraction: 0.86)) { rim = new.rotation }
            } else {
                rim = new.rotation
            }
        }
        .onChange(of: Rim(lit: lit, rotation: Double(model.dial.index[lit] ?? 0))) { old, new in
            if old.lit == new.lit, !reduceMotion { flashes += 1 }
        }
        .onChange(of: layout) {
            guard case .turning = drag else { return }
            model.dragCancelled()
            drag = .ignored
        }
    }

    private struct Rim: Equatable { let lit: ControlKey; let rotation: Double }

    // MARK: - Touch

    private var turning: some Gesture {
        DragGesture(minimumDistance: 0)
            .onChanged { value in
                switch drag {
                case .idle:
                    guard ControlStyle.isOnRing(value.startLocation, layout: layout) else { drag = .ignored; return }
                    model.dragBegan()
                    moves = []
                    drag = .turning(model.dial.lit, last: value.startLocation)
                    turn(to: value.location, at: value.time)
                case .turning: turn(to: value.location, at: value.time)
                case .ignored: break
                }
            }
            .onEnded { value in
                defer { drag = .idle; moves = [] }
                guard case .turning(let key, _) = drag, key == model.dial.lit else { return }
                model.dragEnded(velocity: velocity(at: value.time))
            }
    }

    /// Higher stops sit clockwise of the index and the rim follows the finger, so a clockwise movement lowers the value.
    private func turn(to point: CGPoint, at time: Date) {
        guard case .turning(let key, let last) = drag else { return }
        // A key lit by another finger ends this drag: its movement must not turn the new key.
        guard key == model.dial.lit else { drag = .ignored; return }
        let degrees = -ControlStyle.turn(from: last, to: point, about: layout.dialCentre)
        drag = .turning(key, last: point)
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

    // MARK: - Collar

    @ViewBuilder private func plate(_ shape: UnevenRoundedRectangle) -> some View {
        let strong = contrast == .increased
        ZStack {
            if reduceTransparency {
                shape.fill(ControlStyle.plate)
            } else {
                Color.clear.glassEffect(.smoked, in: shape)
                shape.fill(LinearGradient(colors: [.white.opacity(0.16), .white.opacity(0.05)], startPoint: .top, endPoint: .bottom)
                    .shadow(.inner(color: .white.opacity(0.45), radius: 0, y: 1)))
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
        .outerShadow(shape, color: strong ? .clear : .black.opacity(0.4), radius: 20, y: -12)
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

/// Where a drag may start: the ring between the label band's inner edge and the rim + 12 pt (keys sit above it and take their own taps).
private struct Ring: Shape {
    let layout: CameraLayout

    func path(in rect: CGRect) -> Path {
        let c = layout.dialCentre, outer = layout.dialRadius + 12, inner = max(0, layout.labelBandInner)
        var p = Path()
        p.addEllipse(in: CGRect(x: c.x - outer, y: c.y - outer, width: 2 * outer, height: 2 * outer))
        p.addEllipse(in: CGRect(x: c.x - inner, y: c.y - inner, width: 2 * inner, height: 2 * inner))
        return p
    }
}

/// The turning parts and the fixed index, in screen coordinates. `rotation` animates, so a spring carries the ticks with the rim.
private struct DialFaceLayer: View, Animatable {
    nonisolated var rotation: Double
    let turn: Double
    let ladder: Ladder?
    let layout: CameraLayout
    let collar: Path
    let flashes: Int
    let value: String
    let mark: String?

    nonisolated var animatableData: Double {
        get { rotation }
        set { rotation = newValue }
    }

    var body: some View {
        let c = layout.dialCentre, R = layout.dialRadius, index = Double(layout.dialIndex)
        let ticks = ladder.map { DialFace.ticks(ladder: $0, rotation: rotation, index: index, shape: layout.dial, turn: turn) } ?? []
        let rotation = rotation, collar = collar, value = value, mark = mark
        ZStack {
            // Knurled rim: 128 teeth, each a light face, a dark face and a land, 1 : 1 : 2, turning with the value.
            Canvas { g, _ in
                g.clip(to: collar)
                let tooth = 2 * Double.pi / Double(DialFace.teeth), start = rotation * .pi / 180
                var light = Path(), dark = Path(), land = Path()
                for i in 0..<DialFace.teeth {
                    let a = start + Double(i) * tooth
                    Self.band(&light, c, R - 5, R, a, a + tooth / 4)
                    Self.band(&dark, c, R - 5, R, a + tooth / 4, a + tooth / 2)
                    Self.band(&land, c, R - 5, R, a + tooth / 2, a + tooth)
                }
                g.fill(light, with: .color(.white.opacity(0.42)))
                g.fill(dark, with: .color(.black.opacity(0.3)))
                g.fill(land, with: .color(.white.opacity(0.06)))
            }
            // Ticks and numerals; each stop crossed flashes them to 1.9 times their brightness and back over 130 ms.
            KeyframeAnimator(initialValue: 0.0, trigger: flashes) { glow in
                Canvas { g, _ in
                    for t in ticks {
                        let a = t.angle, cs = cos(a), sn = sin(a), inner = R - (t.isWhole ? 17 : 11)
                        var line = Path()
                        line.move(to: CGPoint(x: c.x + (R - 5) * cs, y: c.y + (R - 5) * sn))
                        line.addLine(to: CGPoint(x: c.x + inner * cs, y: c.y + inner * sn))
                        let alpha = min(1, (t.isWhole ? 0.95 : 0.5) * t.fade * (1 + glow))
                        g.stroke(line, with: .color(.white.opacity(alpha)), lineWidth: t.isWhole ? 1.6 : 1)
                        guard let label = t.label, !t.isSelected else { continue }
                        var n = g
                        n.translateBy(x: c.x + (R - 31) * cs, y: c.y + (R - 31) * sn)
                        n.rotate(by: .radians(a + .pi / 2))
                        n.opacity = min(1, 0.85 * t.fade * (1 + glow))
                        n.draw(Text(label).font(.system(size: 11.5, weight: .semibold, design: .monospaced)).foregroundStyle(.white),
                               at: .zero, anchor: .center)
                    }
                }
            } keyframes: { _ in
                MoveKeyframe(0.9)
                LinearKeyframe(0, duration: 0.13)
            }
            // The value in use, standing under the index, and the index itself.
            Canvas { g, _ in
                var v = g
                v.translateBy(x: c.x + (R - 32) * cos(index), y: c.y + (R - 32) * sin(index))
                v.rotate(by: .radians(index + .pi / 2))
                v.draw(Text(value).font(.system(size: 17, weight: .bold, design: .monospaced)).foregroundStyle(Color.amber),
                       at: .zero, anchor: .center)
                if let mark {
                    v.draw(Text(mark).font(.system(size: 8, weight: .semibold, design: .monospaced)).foregroundStyle(Color.amber.opacity(0.7)),
                           at: CGPoint(x: 0, y: 15), anchor: .center)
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

    /// Adds the part of the ring between radii `r0` and `r1` from angle `a0` to `a1`.
    private static func band(_ p: inout Path, _ c: CGPoint, _ r0: CGFloat, _ r1: CGFloat, _ a0: Double, _ a1: Double) {
        p.move(to: CGPoint(x: c.x + r1 * cos(a0), y: c.y + r1 * sin(a0)))
        p.addArc(center: c, radius: r1, startAngle: .radians(a0), endAngle: .radians(a1), clockwise: false)
        p.addLine(to: CGPoint(x: c.x + r0 * cos(a1), y: c.y + r0 * sin(a1)))
        p.addArc(center: c, radius: r0, startAngle: .radians(a1), endAngle: .radians(a0), clockwise: true)
        p.closeSubpath()
    }
}
