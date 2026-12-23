import CoreHaptics
import LatitudeKit

/// Plays each ControlFeel as a Core Haptics pattern. The engine lives on its own queue, so a slow start never holds up the main thread;
/// it is made as the player is made, started again after the system stops or resets it, and stays silent where there is no haptic hardware.
@MainActor final class ControlHaptics: FeelPlayer {
    static let shared = ControlHaptics()     // one engine for the whole app
    private let player = Player()
    /// While a clip is filmed: its microphones would hear the clicks.
    var isQuiet = false

    init() { prepare() }

    /// Starts the engine ahead of the first feel, on the haptics queue.
    func prepare() { player.queue.async { [player] in _ = player.ready() } }

    func play(_ feel: ControlFeel) {
        guard Preferences.clicks, !isQuiet else { return }
        player.queue.async { [player] in player.play(feel) } }
}

/// Detents coming fast (a coast, a quick turn of the shutter's 40 stops) are thinned out and play softer, by 6 ÷ stops a second: closer than
/// 70 ms the motor runs them into one buzz. Never below 0.6, so each that plays is still a click under the finger.
struct Detents {
    private var last = -Double.infinity          // uptime of the last one played
    /// How strongly to play one now; nil not to.
    mutating func strength(at now: Double) -> Float? {
        let gap = now - last
        guard gap >= 0.07 else { return nil }
        last = now
        return Float(max(0.6, min(1, 6 * gap)))
    }
}

// @unchecked: every stored property except `queue` is touched only on `queue`.
private final class Player: @unchecked Sendable {
    let queue = DispatchQueue(label: "Latitude2.haptics", qos: .userInteractive)
    private lazy var supported = CHHapticEngine.capabilitiesForHardware().supportsHaptics
    private var engine: CHHapticEngine?
    private var running = false
    private var patterns: [ControlFeel: CHHapticPattern] = [:]
    private var detents = Detents()

    func play(_ feel: ControlFeel) {
        var strength: Float = 1
        if feel == .tick || feel == .fullStop {
            guard let s = detents.strength(at: ProcessInfo.processInfo.systemUptime) else { return }
            strength = s
        }
        guard let engine = ready() else { return }
        do {
            let pattern = try patterns[feel] ?? ControlHaptics.pattern(for: feel)
            patterns[feel] = pattern
            let player = try engine.makePlayer(with: pattern)
            if strength < 1 {
                try player.sendParameters([CHHapticDynamicParameter(parameterID: .hapticIntensityControl, value: strength, relativeTime: 0)],
                                          atTime: CHHapticTimeImmediate)
            }
            try player.start(atTime: CHHapticTimeImmediate)
        } catch {
            running = false   // a refused engine stays quiet, and is started again on the next feel
        }
    }

    /// The running engine, made and started if need be; nil where there is none.
    func ready() -> CHHapticEngine? {
        guard supported else { return nil }
        do {
            if engine == nil {
                let made = try CHHapticEngine()
                made.isAutoShutdownEnabled = true   // the engine sleeps when idle; the next feel starts it again
                // Either handler means the engine is no longer running; it is started again on the next feel.
                made.stoppedHandler = { [weak self] _ in self?.stopped() }
                made.resetHandler = { [weak self] in self?.stopped() }
                engine = made
            }
            if !running, let engine { try engine.start(); running = true }
            return engine
        } catch {
            running = false
            return nil
        }
    }

    private func stopped() { queue.async { [self] in running = false } }
}

extension ControlHaptics {
    /// Each feel as a mechanism would make it: a sharp transient for the click of metal on metal, and under it a short, dull
    /// continuous "body" for the mass that moves, so a detent lands as a thing being stopped, not a buzz.
    nonisolated static func pattern(for feel: ControlFeel) throws -> CHHapticPattern {
        func click(_ i: Float, _ s: Float, at t: TimeInterval = 0) -> CHHapticEvent {
            CHHapticEvent(eventType: .hapticTransient, parameters: [
                CHHapticEventParameter(parameterID: .hapticIntensity, value: i),
                CHHapticEventParameter(parameterID: .hapticSharpness, value: s),
            ], relativeTime: t)
        }
        func body(_ i: Float, _ s: Float, _ d: TimeInterval, at t: TimeInterval = 0) -> CHHapticEvent {
            CHHapticEvent(eventType: .hapticContinuous, parameters: [
                CHHapticEventParameter(parameterID: .hapticIntensity, value: i),
                CHHapticEventParameter(parameterID: .hapticSharpness, value: s),
            ], relativeTime: t, duration: d)
        }
        let events: [CHHapticEvent] = switch feel {
        case .tick: [click(0.8, 0.85), body(0.45, 0.25, 0.012)]                                     // a detent
        case .fullStop: [click(1.0, 1.0), body(0.75, 0.2, 0.022)]                                   // a whole stop: the deeper notch
        case .autoStop: [click(0.85, 0.8), click(0.85, 0.8, at: 0.045), body(0.5, 0.2, 0.015, at: 0.045)]
        case .wall: [click(1.0, 0.1), body(0.8, 0.0, 0.040)]                                        // the end stop: a dull thud
        case .keyClick: [click(0.95, 0.75), body(0.55, 0.3, 0.018)]                                 // a key going down onto its seat
        case .lockBump: [click(0.75, 0.35), body(0.5, 0.15, 0.025)]
        case .shutterSnap: [click(1.0, 1.0), body(0.9, 0.2, 0.030), click(0.8, 0.7, at: 0.065), body(0.5, 0.1, 0.020, at: 0.065)]
        case .refused: [click(1.0, 0.0), body(0.75, 0.1, 0.080)]
        }
        return try CHHapticPattern(events: events, parameters: [])
    }
}
