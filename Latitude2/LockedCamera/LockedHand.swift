import AVFoundation
import LatitudeKit
import os

/// The locked camera's lens set by hand from the Camera Control: a value, or nil to give it back to the camera.
/// Used on the camera's own queue only.
final class LockedHand {
    private let device: AVCaptureDevice
    private var set: [LockedControl: Double] = [:]
    private static let log = Logger(subsystem: "com.latitude.cam.two", category: "locked")
    init(_ device: AVCaptureDevice) { self.device = device }

    /// The stops this lens has for a control, named as in the app; nil if it has none.
    func offers(_ control: LockedControl) -> (title: String, symbol: String, ladder: Ladder)? {
        let format = device.activeFormat, custom = device.isExposureModeSupported(.custom), white = device.isWhiteBalanceModeSupported(.locked)
        switch control {
        case .shutter:
            guard custom else { return nil }
            // shortcut: no slower than a frame, so the picture never stalls; slow the frame rate as CameraFeed does if long shutters are asked for here.
            return ("Shutter", "button.programmable", .shutter(fastest: format.minExposureDuration.seconds, slowest: min(format.maxExposureDuration, device.activeVideoMaxFrameDuration).seconds))
        case .iso:
            guard custom, locksISO else { return nil }
            return ("ISO", "film", .iso(lowest: Double(format.minISO), highest: Double(format.maxISO)))
        case .aperture:
            let lens = DeviceApertureCapability(format: format)
            return custom && lens.isVariable ? ("Aperture", "camera.aperture", .aperture(stops: lens.recommendedStops.map(Double.init))) : nil
        case .focus: return device.isLockingFocusWithCustomLensPositionSupported ? ("Focus", "dot.viewfinder", .focus) : nil
        case .white: return white ? ("White Balance", "thermometer.medium", .whiteBalance(coolest: 2500, warmest: 10000)) : nil
        case .tint: return white ? ("Tint", "paintpalette", .tint) : nil
        case .zoom, .exposure, .film: return nil
        }
    }
    /// The Duo's main camera locks no ISO.
    private var locksISO: Bool {
        guard #available(iOS 27.0, *) else { return true }
        let f = device.activeFormat, middle = (f.minISO * f.maxISO).squareRoot()
        return DeviceApertureCapability(format: f).sensorISO(aperture: nil, duration: CMTime(value: 1, timescale: 60), iso: middle).map { abs($0 - middle) <= max(0.5, middle * 0.01) } ?? false
    }

    func set(_ control: LockedControl, to value: Double?) {
        do { try device.lockForConfiguration() } catch { return Self.log.error("the camera refused a change: \(error, privacy: .public)") }
        defer { device.unlockForConfiguration() }
        set[control] = value
        switch control {
        case .shutter, .iso, .aperture: expose()
        case .focus:
            if let value { device.setFocusModeLocked(lensPosition: Float(value)) }
            else if device.isFocusModeSupported(.continuousAutoFocus) { device.focusMode = .continuousAutoFocus }
        case .white, .tint: balance()
        case .zoom, .exposure, .film: break
        }
    }

    private func expose() {
        guard set[.shutter] != nil || set[.iso] != nil || set[.aperture] != nil else {
            if device.isExposureModeSupported(.continuousAutoExposure) { device.exposureMode = .continuousAutoExposure }
            return
        }
        let f = device.activeFormat, range = CMTimeRange(start: f.minExposureDuration, end: f.maxExposureDuration)
        // A set ISO holds the shutter where it is, as in the app.
        let held = CMTimeClampToRange(set[.shutter].map { CMTime(seconds: $0, preferredTimescale: 1_000_000) } ?? device.exposureDuration, range: range)
        let iso = min(max(set[.iso].map { Float($0) } ?? device.iso, f.minISO), f.maxISO)
        guard #available(iOS 27.0, *) else { return device.setExposureModeCustom(duration: held, iso: iso) }
        let lens = DeviceApertureCapability(format: f)
        let opening = set[.aperture].map { min(max(Float($0), f.minLensAperture), f.maxLensAperture) } ?? (lens.isVariable ? AVCaptureDevice.autoLensAperture : AVCaptureDevice.currentLensAperture)
        let time = set[.shutter] == nil && set[.iso] == nil ? AVCaptureDevice.autoExposureDuration : held
        let asked = (set[.iso] == nil ? lens.sensorISO(aperture: opening, duration: time, iso: AVCaptureDevice.autoISO) : nil) ?? lens.sensorISO(aperture: opening, duration: time, iso: iso)
        guard let asked else { return Self.log.notice("the camera refused that exposure") }
        device.setExposureModeCustom(lensAperture: opening, duration: time, iso: asked)
    }

    /// A tint alone keeps the camera's present warmth.
    private func balance() {
        let tint = set[.tint] ?? 0, most = device.maxWhiteBalanceGain
        guard set[.white] != nil || tint != 0 else {
            if device.isWhiteBalanceModeSupported(.continuousAutoWhiteBalance) { device.whiteBalanceMode = .continuousAutoWhiteBalance }
            return
        }
        // Gains outside 1...max throw, both ways.
        func held(_ g: AVCaptureDevice.WhiteBalanceGains) -> AVCaptureDevice.WhiteBalanceGains {
            .init(redGain: min(max(g.redGain, 1), most), greenGain: min(max(g.greenGain, 1), most), blueGain: min(max(g.blueGain, 1), most))
        }
        let warmth = set[.white].map { Float($0) } ?? device.temperatureAndTintValues(for: held(device.deviceWhiteBalanceGains)).temperature
        device.setWhiteBalanceModeLocked(with: held(device.deviceWhiteBalanceGains(for: .init(temperature: warmth, tint: Float(tint)))))
    }
}
