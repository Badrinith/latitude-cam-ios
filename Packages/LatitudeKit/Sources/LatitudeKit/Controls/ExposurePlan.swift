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

public enum KeyMark: Sendable, Equatable { case none, auto, held, fixed }

public enum ExposureCommand: Sendable, Equatable {
    case automatic                                                   // the camera sets everything
    case manual(shutter: Double?, iso: Double?, aperture: Double?)   // nil means "keep the camera's current value" for shutter and aperture, "automatic ISO" for iso
}

public struct ExposurePlan: Sendable, Equatable {
    public let command: ExposureCommand
    public let marks: [ControlKey: KeyMark]      // for shutter, iso, aperture

    /// `shutter`, `iso`, `aperture`: the dial's values; nil means that key is on its automatic stop.
    public static func resolve(shutter: Double?, iso: Double?, aperture: Double?, abilities: ExposureAbilities) -> ExposurePlan {
        let aperture = abilities.hasVariableAperture ? aperture : nil
        let apertureMark: KeyMark = !abilities.hasVariableAperture ? .fixed : (aperture == nil ? .auto : .none)
        let iso = abilities.canLockISO ? iso : nil
        // The key left on automatic is either honestly automatic or, where the system cannot do that, frozen at its live value.
        let left: KeyMark = abilities.canSetShutterWithAutoISO ? .auto : .held

        func plan(_ command: ExposureCommand, _ s: KeyMark, _ i: KeyMark) -> ExposurePlan {
            ExposurePlan(command: command, marks: [.shutter: s, .iso: i, .aperture: apertureMark])
        }
        switch (shutter, iso) {
        case (nil, nil) where aperture == nil: return plan(.automatic, .auto, .auto)
        case (nil, nil): return plan(.manual(shutter: nil, iso: nil, aperture: aperture), left, left)
        case (let s?, nil): return plan(.manual(shutter: s, iso: nil, aperture: aperture), .none, left)
        case (nil, let i?): return plan(.manual(shutter: nil, iso: i, aperture: aperture), .held, .none)
        case (let s?, let i?): return plan(.manual(shutter: s, iso: i, aperture: aperture), .none, .none)
        }
    }
}
