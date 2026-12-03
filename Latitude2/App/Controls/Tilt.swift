import CoreMotion
import Foundation
import Observation

/// Depth for the screen's layers: each one slides a little against the hand's tilt, the nearer ones further.
enum Tilt {
    /// Radians of tilt, from the pose when the screen appeared, that give a layer its full shift.
    private static let fullTilt = 0.35
    private static let pointsPerDepth = 0.09

    static func offset(roll: Double, pitch: Double, depth: Double) -> CGSize {
        func axis(_ radians: Double) -> Double {
            guard radians.isFinite else { return 0 }
            return min(max(radians / fullTilt, -1), 1) * depth * pointsPerDepth
        }
        return CGSize(width: axis(roll), height: axis(pitch))
    }
}

/// The hand's tilt in radians from the pose when `start()` was called, sampled at 60 Hz and low-passed so the layers glide.
/// Silent where there is no motion hardware.
@MainActor @Observable final class TiltSource {
    private(set) var roll = 0.0
    private(set) var pitch = 0.0

    @ObservationIgnored private let motion = CMMotionManager()
    @ObservationIgnored private var reference: CMAttitude?

    func start() {
        guard motion.isDeviceMotionAvailable, !motion.isDeviceMotionActive else { return }
        reference = nil
        motion.deviceMotionUpdateInterval = 1.0 / 60
        motion.startDeviceMotionUpdates(to: .main) { [weak self] data, _ in
            guard let attitude = data?.attitude else { return }
            MainActor.assumeIsolated { self?.update(attitude) }
        }
    }

    func stop() {
        motion.stopDeviceMotionUpdates()
        reference = nil
        roll = 0
        pitch = 0
    }

    private func update(_ attitude: CMAttitude) {
        guard let reference else { self.reference = attitude.copy() as? CMAttitude; return }
        attitude.multiply(byInverseOf: reference)   // now the turn since the reference pose
        guard attitude.roll.isFinite, attitude.pitch.isFinite else { return }   // one bad sample must not stick in the filter
        // A short low-pass (α 0.15 a sample, about 0.1 s): the 60 Hz samples step on a 120 Hz screen without it.
        roll += 0.15 * (attitude.roll - roll)
        pitch += 0.15 * (attitude.pitch - pitch)
    }
}
