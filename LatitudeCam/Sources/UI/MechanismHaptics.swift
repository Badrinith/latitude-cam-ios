//
//  MechanismHaptics.swift
//  LatitudeCam
//
//  One Core Haptics pattern per MechanismEvent, so each Waist Level control
//  has its own character. Scaled by the existing Subtle / Standard / Strong
//  preference and silenced by the existing haptics switch.
//

import CoreHaptics

@MainActor
final class MechanismHaptics {
    private var engine: CHHapticEngine?
    private var running = false

    func play(_ event: MechanismEvent) {
        guard Haptics.isEnabled, CHHapticEngine.capabilitiesForHardware().supportsHaptics else { return }
        do {
            if engine == nil {
                let e = try CHHapticEngine()
                // Either handler means the engine is no longer running; restart on next play.
                e.stoppedHandler = { [weak self] _ in Task { @MainActor in self?.running = false } }
                e.resetHandler = { [weak self] in Task { @MainActor in self?.running = false } }
                engine = e
            }
            guard let engine else { return }
            if !running { try engine.start(); running = true }
            let pattern = try Self.pattern(for: event, level: Float(Haptics.strength.level))
            try engine.makePlayer(with: pattern).start(atTime: CHHapticTimeImmediate)
        } catch {
            running = false   // a refused engine just stays quiet
        }
    }

    nonisolated static func pattern(for event: MechanismEvent, level: Float) throws -> CHHapticPattern {
        func tap(_ i: Float, _ s: Float, at t: TimeInterval = 0) -> CHHapticEvent {
            CHHapticEvent(eventType: .hapticTransient, parameters: [
                CHHapticEventParameter(parameterID: .hapticIntensity, value: i * level),
                CHHapticEventParameter(parameterID: .hapticSharpness, value: s),
            ], relativeTime: t)
        }
        let events: [CHHapticEvent]
        switch event {
        case .ratchet: events = [tap(0.55, 0.85)]
        case .crankStop:
            events = [tap(1.0, 0.3),
                      CHHapticEvent(eventType: .hapticContinuous, parameters: [
                          CHHapticEventParameter(parameterID: .hapticIntensity, value: 0.4 * level),
                          CHHapticEventParameter(parameterID: .hapticSharpness, value: 0.1),
                      ], relativeTime: 0, duration: 0.060)]
        case .focusTexture: events = [tap(0.18, 0.15)]
        case .focusEndStop: events = [tap(0.7, 0.2)]
        case .afDetent: events = [tap(0.9, 0.6)]
        case .wheelDetent: events = [tap(0.7, 0.95)]
        case .wheelAutoDetent: events = [tap(0.5, 0.7), tap(0.5, 0.7, at: 0.040)]
        case .halfPress: events = [tap(0.4, 0.3)]
        case .shutterFire: events = [tap(0.9, 1.0), tap(0.6, 0.8, at: 0.055)]
        case .shutterLocked: events = [tap(1.0, 0.0)]
        case .loupeOn, .loupeOff: events = [tap(0.25, 0.6)]
        case .rewindDrag: events = [tap(0.2, 0.1)]
        case .rewindDone: events = [tap(0.8, 0.7)]
        case .endStop: events = [tap(0.8, 0.1)]
        case .windAbandoned: events = [tap(0.3, 0.4)]
        }
        return try CHHapticPattern(events: events, parameters: [])
    }
}
