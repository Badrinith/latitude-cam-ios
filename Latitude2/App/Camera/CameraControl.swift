import LatitudeKit

/// What the camera is doing right now. Published at most ten times a second, and at once after a command lands.
struct CameraReadback: Sendable, Equatable {
    var shutter: Double            // seconds
    var iso: Double
    var aperture: Double           // f-number
    var lensPosition: Double       // 0 nearest ... 1 farthest
    var kelvin: Double
    var tint: Double = 0           // device tint units, automatic or set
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

/// The phone's own light: a flash at each photograph, or a steady light, which the viewfinder shows too. Steady is never remembered:
/// the app must not open with a light in someone's eyes.
enum Flash: String, CaseIterable, Sendable {
    case off, auto, on, quarter, half, most, full

    /// How strong the steady light is; nil for the rest.
    var level: Float? { switch self { case .quarter: 0.25; case .half: 0.5; case .most: 0.75; case .full: 1; default: nil } }
    /// It may fire at the photograph, which then takes the flash's light, not the viewfinder's.
    var fires: Bool { self == .auto || self == .on }
    var label: String { switch self { case .off: "Off"; case .auto: "Auto"; case .on: "On"; default: "\(Int((level ?? 0) * 100))%" } }

    /// What there is to choose from. While filming there is no flash: Auto lights the clip where it is dark.
    static func offered(films: Bool, flash: Bool, torch: Bool) -> [Flash] {
        allCases.filter { f in
            switch f { case .off: true; case .auto: films ? torch : flash; case .on: !films && flash; default: torch }
        }
    }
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
