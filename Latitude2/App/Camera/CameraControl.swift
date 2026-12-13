import LatitudeKit

/// What the camera is doing right now. Published at most ten times a second, and at once after a command lands.
struct CameraReadback: Sendable, Equatable {
    var shutter: Double            // seconds
    var iso: Double
    var aperture: Double           // f-number
    var lensPosition: Double       // 0 nearest ... 1 farthest
    var kelvin: Double
    var tint: Double = 0           // device tint units; 0 when automatic
    var meterOffset: Double        // stops; positive is over
    var isLocked: Bool             // exposure and focus held by the lens rest
}

/// What this camera can be asked for. Changes when the camera or its format changes.
struct CameraLimits: Sendable, Equatable {
    var abilities: ExposureAbilities
    var shutterFastest: Double, shutterSlowest: Double      // seconds
    var isoLowest: Double, isoHighest: Double
    var apertureStops: [Double]                             // one entry on a fixed lens
    var kelvinCoolest: Double, kelvinWarmest: Double
    var canSetFocus: Bool

    /// Nothing settable; used before a camera exists.
    static let none = CameraLimits(
        abilities: ExposureAbilities(canLockISO: false, canSetShutterWithAutoISO: false, hasVariableAperture: false),
        shutterFastest: 1.0 / 30, shutterSlowest: 1.0 / 30, isoLowest: 100, isoHighest: 100,
        apertureStops: [], kelvinCoolest: 5500, kelvinWarmest: 5500, canSetFocus: false)
}

@MainActor protocol CameraControl: AnyObject {
    var limits: CameraLimits { get }
    var onLimits: (@MainActor (CameraLimits) -> Void)? { get set }
    var onReadback: (@MainActor (CameraReadback) -> Void)? { get set }
    /// The camera would not take the value it was given for this key, and kept on as it was.
    var onRefused: (@MainActor (ControlKey) -> Void)? { get set }
    func setExposure(_ command: ExposureCommand)
    /// Exposure compensation in stops, which automatic exposure aims off its meter by; manual exposure ignores it.
    func setBias(_ stops: Double)
    func setFocus(lensPosition: Double?)          // nil is autofocus
    func setWhiteBalance(kelvin: Double?, tint: Double)   // nil kelvin is automatic and ignores tint
    /// Makes a held grey card neutral: locks the white balance to it and returns where that lands, or nil (changing nothing) when the
    /// card is too dark, clipped, not grey, or out of the camera's reach. `centre` is its mean linear RGB.
    func measureWhite(centre: SIMD3<Double>) async -> (kelvin: Double, tint: Double)?
    func setLocked(_ locked: Bool)                // the lens rest: hold exposure and focus where they are
}

extension CameraFeed: CameraControl {}
extension SyntheticFeed: CameraControl {}
