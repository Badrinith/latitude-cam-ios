import CoreMotion
import Foundation
import Observation
import SwiftUI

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

/// Shifts a layer by the hand's tilt. Its own modifier, so a change of tilt redraws only the offsets, not the layers' contents.
/// Always on, with no setting; nothing moves with Reduce Motion. Touchable layers are held to 6 pt so the layout's no-overlap rules still hold;
/// the lens is not held: it moves its full 9 pt, and the keys' 7 pt clearance round it (CameraLayout's socket) covers the 3 pt it moves past them.
struct TiltShift: ViewModifier {
    let tilt: TiltSource
    let depth: Double
    var touchable = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        content.offset(shift)
    }

    private var shift: CGSize {
        guard !reduceMotion else { return .zero }
        let o = Tilt.offset(roll: tilt.roll, pitch: tilt.pitch, depth: depth)
        return touchable ? CGSize(width: min(max(o.width, -6), 6), height: min(max(o.height, -6), 6)) : o
    }
}

extension View {
    func tilted(_ tilt: TiltSource, depth: Double, touchable: Bool = false) -> some View {
        modifier(TiltShift(tilt: tilt, depth: depth, touchable: touchable))
    }
}

/// The hand's tilt in radians from the pose when `start()` was called, sampled at 60 Hz and low-passed so the layers glide.
/// Silent where there is no motion hardware.
@MainActor @Observable final class TiltSource {
    private(set) var roll = 0.0
    private(set) var pitch = 0.0

    @ObservationIgnored private let motion = CMMotionManager()
    @ObservationIgnored private var reference: CMAttitude?
    @ObservationIgnored private var smooth = (roll: 0.0, pitch: 0.0)   // the filter's state; published only when it moves enough to see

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
        smooth = (0, 0)
        roll = 0
        pitch = 0
    }

    private func update(_ attitude: CMAttitude) {
        guard let reference else { self.reference = attitude.copy() as? CMAttitude; return }
        attitude.multiply(byInverseOf: reference)   // now the turn since the reference pose
        guard attitude.roll.isFinite, attitude.pitch.isFinite else { return }   // one bad sample must not stick in the filter
        // A short low-pass (α 0.15 a sample, about 0.1 s): the 60 Hz samples step on a 120 Hz screen without it.
        smooth.roll += 0.15 * (attitude.roll - smooth.roll)
        smooth.pitch += 0.15 * (attitude.pitch - smooth.pitch)
        // Under 0.01 rad (about half a point of shift) is not worth redrawing the glass over the live picture: hand tremor stays under it.
        if abs(smooth.roll - roll) >= 0.01 || abs(smooth.pitch - pitch) >= 0.01 { (roll, pitch) = smooth }
    }
}
