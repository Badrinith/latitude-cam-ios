import LatitudeKit
import QuartzCore
import SwiftUI

/// One value as the bar's dial turns it. A plain value: the engine and the views below read it, the closures change the edit.
struct Dial {
    let label: String
    let readout: String
    /// 0...1 along the dial, and where the value means nothing changed.
    let position: Double, origin: Double
    let begin: () -> Void
    let move: (Double) -> Void
    let end: () -> Void
    let reset: () -> Void
    /// VoiceOver: one step up (+1) or down (−1).
    let adjust: (Int) -> Void
    var hint: String?
    /// Away from home: the figure is red and the reset key is out.
    var changed = false
    /// False once something else ended the edit under way (Undo, Reset, Paste): a turn or coast still going must not write over it.
    var isLive: () -> Bool = { true }
    /// Points of finger from one end to the other, the marks along it, and how many to each long one.
    var run: CGFloat = 500, marks = 100, every = 10
    /// A few named settings: it lands on one, and never coasts.
    var isList = false
    /// The colours the value runs through, in the marks.
    var tints: [Color] = []

    /// A few named settings, each a stop on the dial. `home` is where a reset goes.
    static func list(_ label: String, _ names: [String], at i: Int, home: Int = 0, begin: @escaping () -> Void, end: @escaping () -> Void, isLive: @escaping () -> Bool, go: @escaping (Int) -> Void) -> Dial {
        let n = max(1, names.count - 1), to = { (j: Int) in go(min(names.count - 1, max(0, j))) }
        return Dial(label: label, readout: names[i], position: Double(i) / Double(n), origin: Double(home) / Double(n), begin: begin, move: { to(Int(($0 * Double(n)).rounded())) }, end: end,
                    reset: { end(); to(home) }, adjust: { to(i + $0) }, changed: i != home, isLive: isLive, run: 74 * CGFloat(n), marks: n, every: 1, isList: true)
    }
}

/// Calls `step` with the seconds since the last frame until it returns false.
@MainActor final class Ticker: NSObject {
    private var link: CADisplayLink?, last = 0.0, step: (Double) -> Bool = { _ in false }
    func run(_ step: @escaping (Double) -> Bool) {
        stop()
        self.step = step
        let l = CADisplayLink(target: self, selector: #selector(tick))
        l.preferredFrameRateRange = CAFrameRateRange(minimum: 80, maximum: 120, preferred: 120)
        l.add(to: .main, forMode: .common)
        link = l; last = CACurrentMediaTime()
    }
    func stop() { link?.invalidate(); link = nil; step = { _ in false } }
    @objc private func tick() {
        let now = CACurrentMediaTime(), dt = min(0.05, max(0, now - last)); last = now
        if !step(dt) { stop() }
    }
}

/// The turning of the dial, by a finger on the bar or on the photo: it keeps under the finger, gives a little past an end, coasts by its own
/// weight when let go, and clicks into home. One turn, coast and all, is one undo step.
@MainActor @Observable final class DialSpin {
    /// Where the dial stands while it moves, past its ends too; nil at rest, when it stands on its value.
    private(set) var at: Double?
    /// −1...1: how far the finger has pulled, which the photo leans with.
    private(set) var lean = 0.0
    @ObservationIgnored private var dial: Dial?
    @ObservationIgnored private var start = 0.0
    @ObservationIgnored private var base: CGFloat?
    @ObservationIgnored private var value = 0.0
    @ObservationIgnored private var speed = 0.0
    @ObservationIgnored private let ticker = Ticker()
    @ObservationIgnored var feel: (ControlFeel) -> Void = { ControlHaptics.shared.play($0) }
    @ObservationIgnored var calm = false             // Reduce Motion: no coast

    var turning: Bool { at != nil }
    static let slop: CGFloat = 4

    /// A finger down. On a coasting dial it carries on the same turn.
    func grab(_ d: Dial) {
        ticker.stop()
        if at != nil, dial?.label != d.label { finish() }
        dial = d; base = nil
        start = at ?? d.position; value = start
    }

    /// The finger has gone `dx` since it came down. Nothing turns for the first 4 pt, so a tap is a tap.
    func pull(_ dx: CGFloat) {
        guard let d = dial else { return }
        if base == nil {
            guard abs(dx) > Self.slop else { return }
            base = dx
            if at == nil { d.begin(); at = start }
        }
        lean = min(1, max(-1, Double(dx - (base ?? 0)) / 170))
        turn(to: start - Double((dx - (base ?? 0)) / d.run))
    }

    /// Lifted at `v` points a second.
    func release(_ v: CGFloat) {
        lean = 0
        guard let d = dial, at != nil else { dial = nil; return }
        speed = -Double(min(420, max(-420, v)))
        guard base != nil, !d.isList, !calm, abs(speed) > 22, let x = at, (0...1).contains(x) else { return finish() }
        ticker.run { [weak self] dt in self?.coast(dt) ?? false }
    }

    /// Something else took the touch, or the tool: the turn ends where it is.
    func finish() {
        ticker.stop()
        lean = 0
        let d = dial
        dial = nil; base = nil
        if at != nil { at = nil; d?.end() }
    }

    /// Friction takes the speed off a little every millisecond; an end stops it.
    func coast(_ dt: Double) -> Bool {
        guard let d = dial, let x = at else { return false }
        speed *= pow(0.993, dt * 1000)
        turn(to: x + speed * dt / Double(d.run))
        guard let now = at else { return false }
        if abs(speed) < 16 || now <= 0 || now >= 1 { finish(); return false }
        return true
    }

    private func turn(to x: Double) {
        guard let d = dial else { return }
        guard d.isLive() else { at = nil; dial = nil; return }
        var p = min(1, max(0, x))
        at = p + (x - p) * 0.28
        if !d.isList, abs(p - d.origin) * Double(d.run) < 4.3 { p = d.origin }          // home holds it a moment
        if let f = EditorFeel.slider(from: value, to: p, origin: d.origin, marks: Double(d.marks)) { feel(f) }
        value = p
        d.move(p)
    }
}

/// The dial's marks, drawn: they part round the figure, close up as it lifts, fade towards the ends, and are red from home to the value.
struct DialFace: View, Animatable {
    var position: Double
    /// 0 with the figure in the bar, 1 while it is up.
    var lift: Double
    let dial: Dial
    var gap: CGFloat = 40

    nonisolated var animatableData: AnimatablePair<Double, Double> {
        get { .init(position, lift) }
        set { position = newValue.first; lift = newValue.second }
    }

    var body: some View {
        Canvas { ctx, size in
            let mid = size.width / 2, y = size.height / 2, up = min(1, max(0, lift)), pitch = dial.run / CGFloat(max(1, dial.marks))
            let reach = mid - 8, open = gap * (1 - up), here = position * Double(dial.marks), home = dial.origin * Double(dial.marks)
            let first = max(0, Int((here - Double(reach / pitch)).rounded(.up))), last = min(dial.marks, Int(here + Double(reach / pitch)))
            if first <= last { for i in first...last {
                let dx = (CGFloat(i) - CGFloat(here)) * pitch, a = abs(dx)
                let clear = up > 0.5 ? 1 : min(1, max(0, (a - open) / 16)), long = i % dial.every == 0
                let set = !dial.isList && dial.tints.isEmpty && (Double(i) - home) * (Double(i) - here) <= 0 && abs(here - home) > 0.5
                var c = ctx; c.opacity = min(1, max(0, (reach - a) / 60)) * clear * (long || set ? 1 : 0.5)
                let h: CGFloat = long ? 17 : 9
                let colour = dial.tints.count > 1 ? tint(Double(i) / Double(dial.marks)) : set ? Color.accent : .white
                c.stroke(Path { $0.move(to: CGPoint(x: mid + dx, y: y - h / 2)); $0.addLine(to: CGPoint(x: mid + dx, y: y + h / 2)) },
                         with: .color(colour), style: StrokeStyle(lineWidth: dial.tints.isEmpty ? 1.5 : min(3, pitch * 0.55), lineCap: .round))
            } }
            var c = ctx; c.opacity = min(1, up * 1.4)
            c.stroke(Path { $0.move(to: CGPoint(x: mid, y: y - 13)); $0.addLine(to: CGPoint(x: mid, y: y + 13)) }, with: .color(.accent),
                     style: StrokeStyle(lineWidth: 3, lineCap: .round))
        }
        .accessibilityHidden(true)
    }

    private func tint(_ t: Double) -> Color {
        let n = dial.tints.count - 1, x = t * Double(n), k = min(n - 1, Int(x))
        return dial.tints[k].mix(with: dial.tints[k + 1], by: x - Double(k))
    }
}
