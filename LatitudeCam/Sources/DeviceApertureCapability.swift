//
//  DeviceApertureCapability.swift
//  LatitudeCam
//
//  Adapts a real AVCaptureDevice.Format to ApertureCapability. On iOS 27+ the
//  format answers for itself; below that there is no iris and no ISO-priority
//  auto, so the pure `supportsFixed` rules apply. Nothing is clamped: an
//  out-of-range request is simply unsupported.
//

import AVFoundation
import CoreMedia

struct DeviceApertureCapability: ApertureCapability {
    private let format: AVCaptureDevice.Format
    private let isoRange: ClosedRange<Float>
    private let durationRange: ClosedRange<Double>

    init(format: AVCaptureDevice.Format) {
        self.format = format
        self.isoRange = format.minISO...max(format.minISO, format.maxISO)
        let lo = CMTimeGetSeconds(format.minExposureDuration)
        let hi = CMTimeGetSeconds(format.maxExposureDuration)
        self.durationRange = lo...max(lo, hi)
    }

    var recommendedStops: [Float] {
        if #available(iOS 27.0, *) {
            // recommendedLensApertureStops is NS_REFINED_FOR_SWIFT and the SDK
            // ships no Swift overlay, so only the double-underscore [NSNumber] exists.
            return format.__recommendedLensApertureStops.map { $0.floatValue }
        }
        return []
    }

    var isVariable: Bool {
        if #available(iOS 27.0, *) {
            return format.minLensAperture < format.maxLensAperture && !recommendedStops.isEmpty
        }
        return false
    }

    func supports(aperture: Float?, duration: CMTime?, iso: Float) -> Bool {
        if #available(iOS 27.0, *) {
            return sensorISO(aperture: aperture, duration: duration, iso: iso) != nil
        }
        return Self.supportsFixed(aperture: aperture, duration: duration, iso: iso,
                                  isoRange: isoRange, durationRange: durationRange)
    }

    /// The ISO to hand the sensor: the film's own where the format can lock it, else
    /// auto. Some formats lock no ISO at all (the Duo's main camera takes only full
    /// auto or a set speed with auto ISO), and asking anyway throws.
    @available(iOS 27.0, *)
    func sensorISO(aperture: Float?, duration: CMTime?, iso: Float) -> Float? {
        let a = aperture ?? AVCaptureDevice.currentLensAperture
        let d = duration ?? AVCaptureDevice.autoExposureDuration
        if format.supportsExposureModeCustom(lensAperture: a, duration: d, iso: iso) { return iso }
        if format.supportsExposureModeCustom(lensAperture: a, duration: d, iso: AVCaptureDevice.autoISO) {
            return AVCaptureDevice.autoISO
        }
        return nil
    }

    /// Pre-iOS 27: fixed iris, manual shutter only (no ISO-priority auto).
    static func supportsFixed(aperture: Float?, duration: CMTime?, iso: Float,
                              isoRange: ClosedRange<Float>,
                              durationRange: ClosedRange<Double>) -> Bool {
        guard aperture == nil, let duration else { return false }
        let seconds = CMTimeGetSeconds(duration)
        guard seconds.isFinite else { return false }
        return isoRange.contains(iso) && durationRange.contains(seconds)
    }
}
