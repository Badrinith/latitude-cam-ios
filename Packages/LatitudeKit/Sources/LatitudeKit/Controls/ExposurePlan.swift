import Foundation

/// What this camera can do, read from the device by the app.
public struct ExposureAbilities: Sendable, Equatable {
    public var canLockISO: Bool                  // false on the iPhone Duo's main camera
    public var canSetShutterWithAutoISO: Bool    // true where the system offers an automatic ISO beside a set shutter
    public var hasVariableAperture: Bool
    public init(canLockISO: Bool, canSetShutterWithAutoISO: Bool, hasVariableAperture: Bool) {
        self.canLockISO = canLockISO; self.canSetShutterWithAutoISO = canSetShutterWithAutoISO; self.hasVariableAperture = hasVariableAperture
    }
}

public enum KeyMark: Sendable, Equatable { case none, auto, held, fixed, card }

/// `.automatic`: the camera chooses that value continuously. `.held`: freeze it at its live value. `.value`: set it.
public enum ExposureSetting: Sendable, Equatable { case automatic, held, value(Double) }

public enum ExposureCommand: Sendable, Equatable {
    case automatic                                                                       // the camera sets everything
    case manual(shutter: ExposureSetting, iso: ExposureSetting, aperture: ExposureSetting)
}

public struct ExposurePlan: Sendable, Equatable {
    public let command: ExposureCommand
    public let marks: [ControlKey: KeyMark]      // for shutter, iso, aperture; always agree with the command's settings

    /// `shutter`, `iso`, `aperture`: the dial's values; nil (or a value that is not finite and above zero) means that key is on its automatic stop.
    public static func resolve(shutter: Double?, iso: Double?, aperture: Double?, abilities: ExposureAbilities) -> ExposurePlan {
        func usable(_ v: Double?) -> Double? { v.flatMap { $0.isFinite && $0 > 0 ? $0 : nil } }
        let shutter = usable(shutter)
        let iso = abilities.canLockISO ? usable(iso) : nil
        let apertureSetting: ExposureSetting = !abilities.hasVariableAperture ? .held : (usable(aperture).map { .value($0) } ?? .automatic)
        // A key left over is automatic where the system can do that, otherwise frozen. ISO is never frozen on a camera that cannot lock it.
        let shutterLeft: ExposureSetting = abilities.canSetShutterWithAutoISO ? .automatic : .held
        let isoLeft: ExposureSetting = abilities.canSetShutterWithAutoISO || !abilities.canLockISO ? .automatic : .held

        var apertureIsValue = false
        if case .value = apertureSetting { apertureIsValue = true }
        let settings: (shutter: ExposureSetting, iso: ExposureSetting)
        switch (shutter, iso) {
        case (nil, nil): settings = apertureIsValue ? (shutterLeft, isoLeft) : (.automatic, .automatic)
        case (let s?, nil): settings = (.value(s), isoLeft)
        case (nil, let i?): settings = (.held, .value(i))
        case (let s?, let i?): settings = (.value(s), .value(i))
        }
        func mark(_ x: ExposureSetting, fixed: Bool = false) -> KeyMark {
            switch x { case .value: return .none; case .automatic: return .auto; case .held: return fixed ? .fixed : .held }
        }
        let everythingAutomatic = shutter == nil && iso == nil && !apertureIsValue
        let command: ExposureCommand = everythingAutomatic ? .automatic : .manual(shutter: settings.shutter, iso: settings.iso, aperture: apertureSetting)
        return ExposurePlan(command: command, marks: [.shutter: mark(settings.shutter), .iso: mark(settings.iso), .aperture: mark(apertureSetting, fixed: !abilities.hasVariableAperture)])
    }
}
