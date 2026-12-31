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

/// What stands on the picture and is never touched: the value being set, the histogram, the card's circle, the level, the countdown, and
/// one sentence when something is wrong.
struct PictureOverlay: View {
    let deck: FilmDeck
    let bins: () -> MeterReading
    let capture: CaptureModel?

    @State private var level = LevelSource()
    @Environment(\.uprightDegrees) private var degrees
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    private var model: ControlsModel { deck.controls }

    var body: some View {
        let shown = figure
        ZStack {
            // The tally: the frame is edged in red for as long as it is being filmed.
            if deck.rolls { Rectangle().strokeBorder(Film.red, lineWidth: 3).transition(.opacity) }
            if deck.grid { GridLines(level: level).allowsHitTesting(false) }
            if model.measuresWhite { whiteTarget.transition(closing(1.5)) }
            if model.isLocked { Corners().stroke(.white, style: .init(lineWidth: 2.5, lineCap: .round)).frame(width: 92, height: 92).shadow(color: .black.opacity(0.7), radius: 2).transition(closing(1.6)) }
            VStack(spacing: 8) {
                HStack(alignment: .top, spacing: 14) {
                    states
                    Spacer(minLength: 0)
                    if deck.histogram { LiveHistogram(reading: bins).frame(width: 84, height: 40).shadow(color: .black.opacity(0.6), radius: 3).transition(.opacity) }
                }
                .padding(.horizontal, 14).padding(.top, 12)
                Spacer(minLength: 0)
                if deck.films, shown == nil { SoundMeter(clips: deck.clips).padding(.horizontal, 14).padding(.bottom, sentence == nil ? 12 : 0).transition(.opacity) }
                if let sentence { banner(sentence).padding(.horizontal, 16).transition(.opacity) }
                if let shown {
                    VStack(spacing: 0) {
                        Text(shown.value).font(Barrel.din(shown.value.count > 7 ? 34 : 54)).monospacedDigit().contentTransition(.numericText())
                            .animation(reduceMotion ? nil : .snappy(duration: 0.16), value: shown.value).lineLimit(1).minimumScaleFactor(0.5)
                        Text(shown.name).font(.system(size: 13, weight: .medium)).opacity(0.8)
                    }
                    .foregroundStyle(.white).shadow(color: .black.opacity(0.8), radius: 3).shadow(color: .black.opacity(0.5), radius: 8)
                    .padding(.bottom, 14).transition(reduceMotion ? .opacity : .offset(y: 26).combined(with: .opacity))
                }
            }
            if let n = model.countdown {
                Text("\(n)").font(Barrel.din(150)).foregroundStyle(.white).shadow(color: .black.opacity(0.7), radius: 12)
                    .contentTransition(reduceMotion ? .identity : .numericText(countsDown: true)).animation(reduceMotion ? nil : Motion.slide, value: n)
            }
        }
        .animation(Motion.of(Film.pull, reduceMotion), value: shown == nil)
        .animation(Motion.of(Motion.slide, reduceMotion), value: sentence)
        .animation(Motion.of(Motion.key, reduceMotion), value: model.isLocked)
        .animation(Motion.of(Motion.slide, reduceMotion), value: [deck.films, deck.rolls, model.isPro, model.bias != 0, model.showsMeter, deck.light != .off, deck.timer > 0, deck.bracket > 0, model.measuresWhite, deck.histogram])
        .clipped()                      // what comes in comes over the picture's own edge
        .allowsHitTesting(false)
        .accessibilityHidden(true)      // each is said where it is raised, or read from the film's edge
        .onChange(of: deck.grid, initial: true) { _, on in if on { level.start() } else { level.stop() } }
        .onDisappear { level.stop() }
    }

    /// Marks that close in on the subject; labels only fade.
    private func closing(_ scale: CGFloat) -> AnyTransition { reduceMotion ? .opacity : .scale(scale: scale).combined(with: .opacity) }

    private var sentence: String? { model.lensIsRefusing ?? model.refusal ?? model.notice }

    /// What is being set now, large over the picture's foot.
    private var figure: (value: String, name: String)? {
        if deck.isZooming { return (FilmDeck.written(deck.zoom), "Zoom") }
        guard let c = deck.held ?? deck.open, !model.measuresWhite else { return nil }
        if c == .film, degrees == 0 { return nil }      // the edge under the picture says it, unless the phone is held sideways
        return (deck.value(c), c == .film ? deck.seen.character : c.name)
    }

    /// What is set and would otherwise be forgotten, as the film's edge may not show it: compensation in Auto, the meter's offset by
    /// hand, the flash, a timer, a bracket.
    @ViewBuilder private var states: some View {
        if !model.isPro, model.bias != 0 { PictureTag { Text(Ladder.thirds(Int((model.bias * 3).rounded()))) }.transition(.opacity) }
        if model.showsMeter, model.bias == 0 { PictureTag { Text(model.ev) }.transition(.opacity) }
        if deck.light != .off { PictureTag { HStack(spacing: 4) { CameraMark(.flash, size: 16); Text(deck.light.label) } }.transition(.opacity) }
        if deck.timer > 0, !deck.rolls { PictureTag { HStack(spacing: 5) { CameraMark(.timer, size: 16); Text("\(deck.timer)") }.accessibilityElement().accessibilityLabel("Self-timer, \(deck.timer) seconds") }.transition(.opacity) }
        if deck.bracket > 0, !deck.films { PictureTag { Text("±\(deck.bracket)") }.transition(.opacity) }
    }

    private func banner(_ text: String) -> some View {
        Text(text).font(.system(size: 14, weight: .medium)).foregroundStyle(.white).multilineTextAlignment(.center).lineLimit(3)
            .padding(.horizontal, 16).padding(.vertical, 10)
            .background(Film.base.opacity(0.85), in: .rect(cornerRadius: 14))
    }

    private var whiteTarget: some View {
        VStack(spacing: 14) {
            Circle().strokeBorder(.white, lineWidth: 2.5).frame(width: 120, height: 120).shadow(color: .black.opacity(0.6), radius: 3)
            Text("Press the button to measure").font(.system(size: 14, weight: .medium)).foregroundStyle(.white)
                .padding(.horizontal, 14).padding(.vertical, 8).background(Film.base.opacity(0.8), in: .rect(cornerRadius: 12))
        }
        .offset(y: 24)
    }
}

/// How loud each channel is, from -60 dB to 0: white, and red for what comes too near the top to be kept clean.
struct SoundMeter: View {
    let clips: ClipModel?
    var body: some View {
        if clips?.hasSound == false { HStack { PictureTag { Text("No sound") }; Spacer(minLength: 0) } }
        else {
            TimelineView(.periodic(from: .now, by: 1.0 / 15)) { _ in
                let levels = clips?.levels ?? []
                Canvas { c, size in Self.draw(c, size, levels) }
            }
            .frame(maxWidth: .infinity).frame(height: 9).shadow(color: .black.opacity(0.7), radius: 2)
        }
    }
    /// How far along a level stands, 0 to 1.
    static func share(_ dB: Float) -> CGFloat { dB.isFinite ? CGFloat(min(1, max(0, (dB + 60) / 60))) : 0 }
    static func draw(_ c: GraphicsContext, _ size: CGSize, _ levels: [Float]) {
        let hot = share(-6) * size.width
        for (i, level) in (levels.isEmpty ? [-.infinity, -.infinity] : levels.prefix(2)).enumerated() {
            let y = CGFloat(i) * 6, long = share(level) * size.width
            c.fill(Path(roundedRect: CGRect(x: 0, y: y, width: size.width, height: 3), cornerRadius: 1.5), with: .color(.white.opacity(0.28)))
            c.fill(Path(roundedRect: CGRect(x: 0, y: y, width: min(long, hot), height: 3), cornerRadius: 1.5), with: .color(.white))
            if long > hot { c.fill(Path(CGRect(x: hot, y: y, width: long - hot, height: 3)), with: .color(Film.red)) }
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
        if ScreenText.lostPercent(r.lost) != nil { c.fill(Path(roundedRect: CGRect(x: b.maxX - 5, y: b.minY + 4, width: 5, height: b.height - 4), cornerRadius: 1.5), with: .color(Film.red)) }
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

/// When the level clicks: once each time the phone comes to rest on level. A hand is never still, so it has to have leaned clearly away before it clicks again.
struct LevelClick {
    private var since: Double?, felt = false
    mutating func clicks(_ lean: Double?, at t: Double) -> Bool {
        guard let lean, abs(lean) < 1.5 else { since = nil; felt = false; return false }
        if since == nil, abs(lean) < 0.6 { since = t }
        guard !felt, let since, t - since >= 0.25 else { return false }
        felt = true
        return true
    }
}

/// Thirds, and a level line that turns red, with one firm click, when the camera is straight.
private struct GridLines: View {
    let level: LevelSource
    @Environment(\.feel) private var feel
    @State private var click = LevelClick()
    @State private var straight = false

    var body: some View {
        let lean = level.lean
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
                Capsule().fill(straight ? Color.accent : .white.opacity(0.85)).frame(width: 110, height: 2)
                    .rotationEffect(.degrees(straight ? 0 : lean)).shadow(color: .black.opacity(0.6), radius: 2)
            }
        }
        .onChange(of: lean) { _, now in
            straight = now.map { abs($0) < (straight ? 0.9 : 0.6) } ?? false       // it lets go later than it takes, so a trembling hand does not flicker it
            if click.clicks(now, at: ProcessInfo.processInfo.systemUptime) { feel(.fullStop) }
        }
    }
}
