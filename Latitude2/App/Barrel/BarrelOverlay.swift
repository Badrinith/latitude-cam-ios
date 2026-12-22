import CoreMotion
import LatitudeKit
import SwiftUI

/// Lays its content upright for the way the phone is held, filling the same frame: turned a quarter, the content gets the frame's sides swapped.
struct TurnedLayer<Content: View>: View {
    @ViewBuilder var content: Content
    @Environment(\.uprightDegrees) private var degrees

    var body: some View {
        GeometryReader { geo in
            let sideways = Int(degrees) % 180 != 0
            content
                .environment(\.uprightDegrees, 0)
                .frame(width: sideways ? geo.size.height : geo.size.width, height: sideways ? geo.size.width : geo.size.height)
                .rotationEffect(.degrees(degrees))
                .position(x: geo.size.width / 2, y: geo.size.height / 2)
        }
    }
}

/// A small dark label on the picture.
private struct PictureTag<Content: View>: View {
    var padding: CGFloat = 12
    @ViewBuilder var content: Content
    var body: some View {
        content.font(Barrel.din(17)).foregroundStyle(.white).lineLimit(1)
            .padding(.horizontal, padding).frame(height: 36)
            .background(Barrel.scrim.opacity(0.67), in: .rect(cornerRadius: 12))
    }
}

/// What stands on the picture and is never touched: the film, the histogram, the value being turned, the card's circle, the level, the
/// countdown, and one sentence when something is wrong.
struct PictureOverlay: View {
    let model: ControlsModel
    let film: String
    let bins: () -> MeterReading
    let live: Bool
    /// The histogram and values stand beside the picture instead (the open Duo).
    let hasReadouts: Bool

    @State private var level = LevelSource()
    // Preferences' own keys, followed so a change in the options shows at once.
    @AppStorage("latitude2.grid") private var grid = false
    @AppStorage("latitude2.timer") private var timer = 0
    @AppStorage("latitude2.bracket") private var bracket = 0
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ZStack {
            if grid { GridLines(level: level).allowsHitTesting(false) }
            if model.measuresWhite { whiteTarget.transition(closing(1.5)) }
            if model.isLocked { LockMarks().transition(closing(1.6)) }
            VStack(spacing: 8) {
                HStack { if model.isTurning { bigValue.transition(reduceMotion ? .opacity : .offset(x: -360)) }; Spacer(minLength: 0) }.padding(.horizontal, 20).padding(.top, 16)
                Spacer(minLength: 0)
                if let sentence { banner(sentence).padding(.horizontal, 16).transition(rising(150)) }
                HStack(alignment: .bottom, spacing: 8) {
                    if !hasReadouts { PictureTag { HStack(spacing: 6) { if model.isLocked { CameraMark(.lock, size: 14).foregroundStyle(Color.amber) }; Text(film) } }.transition(rising(60)) }
                    states
                    Spacer(minLength: 0)
                    if !hasReadouts, live { LiveHistogram(reading: bins).frame(width: 74, height: 36).background(Barrel.scrim.opacity(0.67), in: .rect(cornerRadius: 8)).transition(rising(60)) }
                }
                .padding(.horizontal, 16).padding(.bottom, 14)
            }
            if let n = model.countdown {
                Text("\(n)").font(Barrel.din(150)).foregroundStyle(.white).shadow(color: .black.opacity(0.7), radius: 12)
                    .contentTransition(reduceMotion ? .identity : .numericText(countsDown: true)).animation(reduceMotion ? nil : Motion.slide, value: n)
            }
        }
        .animation(Motion.of(Motion.slide, reduceMotion), value: model.isTurning)
        .animation(Motion.of(Motion.slide, reduceMotion), value: sentence)
        .animation(Motion.of(Motion.key, reduceMotion), value: model.isLocked)
        .animation(Motion.of(Motion.slide, reduceMotion), value: [model.isPro && model.bias != 0, model.showsMeter && model.bias == 0, timer > 0, bracket > 0, model.measuresWhite])
        .clipped()                      // what comes in comes over the picture's own edge
        .allowsHitTesting(false)
        .accessibilityHidden(true)      // each is said where it is raised, or read from the ring and the readouts
        .onChange(of: grid, initial: true) { _, on in if on { level.start() } else { level.stop() } }
        .onDisappear { level.stop() }
    }

    /// Marks that close in on the subject, and labels that come up from under the picture's foot.
    private func closing(_ scale: CGFloat) -> AnyTransition { reduceMotion ? .opacity : .scale(scale: scale).combined(with: .opacity) }
    private func rising(_ y: CGFloat) -> AnyTransition { reduceMotion ? .opacity : .offset(y: y) }

    private var sentence: String? { model.lensIsRefusing ?? model.refusal ?? model.notice }

    /// What is set and would otherwise be forgotten: compensation carried into Pro, the meter's offset by hand, a timer, a bracket.
    @ViewBuilder private var states: some View {
        if model.isPro, model.bias != 0 { PictureTag(padding: 10) { Text(Ladder.thirds(Int((model.bias * 3).rounded()))) }.transition(rising(60)) }
        if model.showsMeter, model.bias == 0 { PictureTag(padding: 10) { Text(model.ev) }.transition(rising(60)) }
        if timer > 0 { PictureTag(padding: 10) { HStack(spacing: 5) { CameraMark(.timer, size: 20); Text("\(timer)") } }.transition(rising(60)) }
        if bracket > 0 { PictureTag(padding: 10) { Text("±\(bracket)") }.transition(rising(60)) }
    }

    private var bigValue: some View {
        Text(ScreenText.big(model.face(model.dial.lit), model.dial.lit)).font(Barrel.din(60)).foregroundStyle(Color.amber).lineLimit(1).minimumScaleFactor(0.5)
            .padding(.horizontal, 18).padding(.vertical, 10)
            .background(Barrel.scrim.opacity(0.72), in: .rect(cornerRadius: 20))
    }

    private func banner(_ text: String) -> some View {
        Text(text).font(.system(size: 15, weight: .semibold)).foregroundStyle(.white).multilineTextAlignment(.center).lineLimit(3)
            .padding(.horizontal, 16).padding(.vertical, 10)
            .background(Barrel.scrim.opacity(0.85), in: .rect(cornerRadius: 14))
    }

    private var whiteTarget: some View {
        VStack(spacing: 14) {
            Circle().strokeBorder(.white, lineWidth: 2.5).frame(width: 120, height: 120).shadow(color: .black.opacity(0.6), radius: 3)
            Text("Press the button to measure").font(.system(size: 15, weight: .semibold)).foregroundStyle(.white)
                .padding(.horizontal, 14).padding(.vertical, 8).background(Barrel.scrim.opacity(0.8), in: .rect(cornerRadius: 12))
        }
        .offset(y: 24)
    }
}

/// Amber corner brackets: exposure and focus are held.
private struct LockMarks: View {
    var body: some View {
        Canvas { c, size in
            let b = CGRect(x: size.width / 2 - 46, y: size.height / 2 - 46, width: 92, height: 92), l: CGFloat = 20
            var p = Path()
            for (x, y, dx, dy) in [(b.minX, b.minY, l, l), (b.maxX, b.minY, -l, l), (b.minX, b.maxY, l, -l), (b.maxX, b.maxY, -l, -l)] {
                p.move(to: CGPoint(x: x + dx, y: y)); p.addLine(to: CGPoint(x: x, y: y)); p.addLine(to: CGPoint(x: x, y: y + dy))
            }
            c.stroke(p, with: .color(.black.opacity(0.5)), lineWidth: 5)
            c.stroke(p, with: .color(.amber), lineWidth: 2.5)
        }
    }
}

/// The scene's brightness, dark to light, as one shape; the last bar turns red when highlights are lost.
struct LiveHistogram: View {
    let reading: () -> MeterReading
    var body: some View {
        TimelineView(.periodic(from: .now, by: 1.0 / 8)) { _ in
            let r = reading()
            Canvas { c, size in Self.draw(c, size, r) }
        }
    }

    static func draw(_ c: GraphicsContext, _ size: CGSize, _ r: MeterReading) {
        let b = CGRect(origin: .zero, size: size).insetBy(dx: 7, dy: 6), most = CGFloat(r.bins.max() ?? 0)
        guard most > 0 else { return }
        var p = Path()
        p.move(to: CGPoint(x: b.minX, y: b.maxY))
        for (i, bin) in r.bins.enumerated() {
            p.addLine(to: CGPoint(x: b.minX + b.width * CGFloat(i) / CGFloat(r.bins.count - 1), y: b.maxY - b.height * sqrt(CGFloat(bin) / most)))
        }
        p.addLine(to: CGPoint(x: b.maxX, y: b.maxY)); p.closeSubpath()
        c.fill(p, with: .color(.white.opacity(0.85)))
        if ScreenText.lostPercent(r.lost) != nil { c.fill(Path(roundedRect: CGRect(x: b.maxX - 5, y: b.minY + 4, width: 5, height: b.height - 4), cornerRadius: 1.5), with: .color(Barrel.refuse)) }
    }
}

/// The open Duo's values in large type: the film, then aperture, shutter, ISO, and the histogram.
struct Readouts: View {
    let model: ControlsModel, film: String, bins: () -> MeterReading, live: Bool, isRow: Bool

    var body: some View {
        let layout = isRow ? AnyLayout(HStackLayout(alignment: .bottom, spacing: 24)) : AnyLayout(VStackLayout(alignment: .leading, spacing: 10))
        layout {
            VStack(alignment: .leading, spacing: 4) {
                Text(film).font(Barrel.din(19)).foregroundStyle(.white)
                let values = AnyLayout(isRow ? AnyLayout(HStackLayout(spacing: 22)) : AnyLayout(VStackLayout(alignment: .leading, spacing: 4)))
                values {
                    Text(model.face(.aperture).value); Text(model.face(.shutter).value); Text("ISO " + model.face(.iso).value)
                }
                .font(Barrel.din(36)).foregroundStyle(.white).lineLimit(1).minimumScaleFactor(0.5)
            }
            if isRow { Spacer(minLength: 0) }
            if live { LiveHistogram(reading: bins).frame(width: 118, height: 52).background(Color(hex: 0x141517), in: .rect(cornerRadius: 10)) }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Exposure")
        .accessibilityValue([film, ControlStyle.spoken(model.face(.aperture).value), ControlStyle.spoken(model.face(.shutter).value), ControlStyle.spoken(model.face(.iso).value, iso: true)].joined(separator: ", "))
    }
}

/// How far the phone leans from level, in degrees within ±45, from gravity; nil while it lies flat. Runs only while the grid is up.
@MainActor @Observable final class LevelSource {
    private(set) var lean: Double?
    @ObservationIgnored private let motion = CMMotionManager()

    func start() {
        guard motion.isDeviceMotionAvailable, !motion.isDeviceMotionActive else { return }
        motion.deviceMotionUpdateInterval = 1.0 / 20
        motion.startDeviceMotionUpdates(to: .main) { [weak self] m, _ in
            guard let g = m?.gravity else { return }
            let lean = Self.lean(x: g.x, y: g.y, z: g.z)
            MainActor.assumeIsolated { self?.lean = lean }
        }
    }
    func stop() { motion.stopDeviceMotionUpdates(); lean = nil }

    nonisolated static func lean(x: Double, y: Double, z: Double) -> Double? {
        guard abs(z) < 0.9 else { return nil }
        let a = atan2(-x, -y) * 180 / .pi
        return a - (a / 90).rounded() * 90
    }
}

/// Thirds, and a level line that turns amber, with one firm click, when the camera is straight.
private struct GridLines: View {
    let level: LevelSource
    @Environment(\.feel) private var feel

    var body: some View {
        let lean = level.lean, straight = lean.map { abs($0) < 0.6 } ?? false
        ZStack {
            Canvas { c, size in
                var p = Path()
                for i in 1...2 {
                    let x = size.width * CGFloat(i) / 3, y = size.height * CGFloat(i) / 3
                    p.move(to: CGPoint(x: x, y: 0)); p.addLine(to: CGPoint(x: x, y: size.height))
                    p.move(to: CGPoint(x: 0, y: y)); p.addLine(to: CGPoint(x: size.width, y: y))
                }
                c.stroke(p, with: .color(.white.opacity(0.38)), lineWidth: 0.75)
            }
            if let lean {
                Capsule().fill(straight ? Color.amber : .white.opacity(0.85)).frame(width: 110, height: 2)
                    .rotationEffect(.degrees(straight ? 0 : lean)).shadow(color: .black.opacity(0.6), radius: 2)
            }
        }
        .onChange(of: straight) { _, now in if now { feel(.fullStop) } }
    }
}
