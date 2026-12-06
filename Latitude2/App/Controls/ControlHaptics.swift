import CoreHaptics
import LatitudeKit

/// Plays each ControlFeel as a Core Haptics pattern. The engine lives on its own queue, so a slow start never holds up the main thread;
/// it is made as the player is made, started again after the system stops or resets it, and stays silent where there is no haptic hardware.
@MainActor final class ControlHaptics: FeelPlayer {
    private let player = Player()

    init() { prepare() }

    /// Starts the engine ahead of the first feel, on the haptics queue.
    func prepare() { player.queue.async { [player] in _ = player.ready() } }

    func play(_ feel: ControlFeel) {
        guard Preferences.clicks else { return }
        player.queue.async { [player] in player.play(feel) } }
}

// @unchecked: every stored property except `queue` is touched only on `queue`.
private final class Player: @unchecked Sendable {
    let queue = DispatchQueue(label: "Latitude2.haptics", qos: .userInteractive)
    private lazy var supported = CHHapticEngine.capabilitiesForHardware().supportsHaptics
    private var engine: CHHapticEngine?
    private var running = false
    private var patterns: [ControlFeel: CHHapticPattern] = [:]
    private var lastDetent = 0.0                 // uptime of the last tick or stop played

    func play(_ feel: ControlFeel) {
        guard let engine = ready() else { return }
        do {
            let pattern = try patterns[feel] ?? Self.pattern(for: feel)
            patterns[feel] = pattern
            let player = try engine.makePlayer(with: pattern)
            // Detents coming fast (a coast, a quick turn) play softer, by 6 ÷ stops a second, so a run is felt as a run, not a buzz.
            if feel == .tick || feel == .fullStop || feel == .autoStop {
                let now = ProcessInfo.processInfo.systemUptime, gap = now - lastDetent
                lastDetent = now
                let scale = Float(min(1, 6 * max(gap, 0)))
                if scale < 1 {
                    try player.sendParameters([CHHapticDynamicParameter(parameterID: .hapticIntensityControl, value: scale, relativeTime: 0)],
                                              atTime: CHHapticTimeImmediate)
                }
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

    /// Intensity and sharpness from the current app's tuned values.
    private static func pattern(for feel: ControlFeel) throws -> CHHapticPattern {
        func tap(_ i: Float, _ s: Float, at t: TimeInterval = 0) -> CHHapticEvent {
            CHHapticEvent(eventType: .hapticTransient, parameters: [
                CHHapticEventParameter(parameterID: .hapticIntensity, value: i),
                CHHapticEventParameter(parameterID: .hapticSharpness, value: s),
            ], relativeTime: t)
        }
        let events: [CHHapticEvent] = switch feel {
        case .tick: [tap(0.45, 0.7)]
        case .fullStop: [tap(0.8, 1.0)]
        case .autoStop: [tap(0.5, 0.7), tap(0.5, 0.7, at: 0.040)]
        case .wall: [tap(0.8, 0.1)]
        case .keyClick: [tap(0.6, 0.9)]
        case .lockBump: [tap(0.4, 0.3)]
        case .shutterSnap: [tap(0.9, 1.0), tap(0.6, 0.8, at: 0.055)]
        case .refused: [tap(1.0, 0.0), CHHapticEvent(eventType: .hapticContinuous, parameters: [
            CHHapticEventParameter(parameterID: .hapticIntensity, value: 0.4),
            CHHapticEventParameter(parameterID: .hapticSharpness, value: 0.1),
        ], relativeTime: 0, duration: 0.060)]
        }
        return try CHHapticPattern(events: events, parameters: [])
    }
}
