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

/// A small label on the picture: no plate, only a shadow to stand clear of it.
private struct PictureTag<Content: View>: View {
    @ViewBuilder var content: Content
    var body: some View {
        content.font(Barrel.din(14)).foregroundStyle(.white).lineLimit(1).shadow(color: .black.opacity(0.8), radius: 2).shadow(color: .black.opacity(0.5), radius: 5)
    }
}

/// What stands on the picture and is never touched: the film, the histogram, the value being turned, the card's circle, the level, the
/// countdown, and one sentence when something is wrong.
struct PictureOverlay: View {
    let model: ControlsModel
    let film: String
    let bins: () -> MeterReading
    let live: Bool
    /// A panel is up: only what is wrong is said.
    let isQuiet: Bool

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
            if model.isLocked { Corners().stroke(Color.amber, style: .init(lineWidth: 2.5, lineCap: .round)).frame(width: 92, height: 92).shadow(color: .black.opacity(0.7), radius: 2).transition(closing(1.6)) }
            VStack(spacing: 8) {
                HStack { if model.isTurning { bigValue.transition(.opacity) }; Spacer(minLength: 0) }.padding(.horizontal, 16).padding(.top, 12)
                Spacer(minLength: 0)
                if let sentence { banner(sentence).padding(.horizontal, 16).transition(.opacity) }
                if !isQuiet {
                    HStack(alignment: .bottom, spacing: 14) {
                        PictureTag { Text(film) }
                        states
                        Spacer(minLength: 0)
                        if live, model.isPro { LiveHistogram(reading: bins).frame(width: 64, height: 28).shadow(color: .black.opacity(0.6), radius: 3).transition(.opacity) }
                    }
                    .padding(.horizontal, 16).padding(.bottom, 12).transition(.opacity)
                }
            }
            if let n = model.countdown {
                Text("\(n)").font(Barrel.din(150)).foregroundStyle(.white).shadow(color: .black.opacity(0.7), radius: 12)
                    .contentTransition(reduceMotion ? .identity : .numericText(countsDown: true)).animation(reduceMotion ? nil : Motion.slide, value: n)
            }
        }
        .animation(Motion.of(Motion.slide, reduceMotion), value: model.isTurning)
        .animation(Motion.of(Motion.slide, reduceMotion), value: sentence)
        .animation(Motion.of(Motion.key, reduceMotion), value: model.isLocked)
        .animation(Motion.of(Motion.slide, reduceMotion), value: [model.isPro && model.bias != 0, model.showsMeter && model.bias == 0, timer > 0, bracket > 0, model.measuresWhite, model.isPro, isQuiet])
        .clipped()                      // what comes in comes over the picture's own edge
        .allowsHitTesting(false)
        .accessibilityHidden(true)      // each is said where it is raised, or read from the ring and the readouts
        .onChange(of: grid, initial: true) { _, on in if on { level.start() } else { level.stop() } }
        .onDisappear { level.stop() }
    }

    /// Marks that close in on the subject; labels only fade.
    private func closing(_ scale: CGFloat) -> AnyTransition { reduceMotion ? .opacity : .scale(scale: scale).combined(with: .opacity) }

    private var sentence: String? { model.lensIsRefusing ?? model.refusal ?? model.notice }

    /// What is set and would otherwise be forgotten: compensation carried into Pro, the meter's offset by hand, a timer, a bracket.
    @ViewBuilder private var states: some View {
        if model.isPro, model.bias != 0 { PictureTag { Text(Ladder.thirds(Int((model.bias * 3).rounded()))) }.transition(.opacity) }
        if model.showsMeter, model.bias == 0 { PictureTag { Text(model.ev) }.transition(.opacity) }
        if timer > 0 { PictureTag { HStack(spacing: 5) { CameraMark(.timer, size: 16); Text("\(timer)") } }.transition(.opacity) }
        if bracket > 0 { PictureTag { Text("±\(bracket)") }.transition(.opacity) }
    }

    private var bigValue: some View {
        Text(ScreenText.big(model.face(model.dial.lit), model.dial.lit)).font(Barrel.din(40)).foregroundStyle(Color.amber).lineLimit(1).minimumScaleFactor(0.5)
            .shadow(color: .black.opacity(0.8), radius: 3).shadow(color: .black.opacity(0.5), radius: 8)
    }

    private func banner(_ text: String) -> some View {
        Text(text).font(.system(size: 14, weight: .medium)).foregroundStyle(.white).multilineTextAlignment(.center).lineLimit(3)
            .padding(.horizontal, 16).padding(.vertical, 10)
            .background(Barrel.scrim.opacity(0.85), in: .rect(cornerRadius: 14))
    }

    private var whiteTarget: some View {
        VStack(spacing: 14) {
            Circle().strokeBorder(.white, lineWidth: 2.5).frame(width: 120, height: 120).shadow(color: .black.opacity(0.6), radius: 3)
            Text("Press the button to measure").font(.system(size: 14, weight: .medium)).foregroundStyle(.white)
                .padding(.horizontal, 14).padding(.vertical, 8).background(Barrel.scrim.opacity(0.8), in: .rect(cornerRadius: 12))
        }
        .offset(y: 24)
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
