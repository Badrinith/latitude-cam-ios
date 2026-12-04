import Foundation
import LatitudeKit

/// Every setting the owner can change, in one place. Tests swap `defaults` for a throwaway suite.
enum Preferences {
    nonisolated(unsafe) static var defaults: UserDefaults = .standard

    static var hand: Hand {
        get { defaults.string(forKey: "latitude2.hand").flatMap(Hand.init(rawValue:)) ?? .right }
        set { defaults.set(newValue.rawValue, forKey: "latitude2.hand") }
    }
    static var clicks: Bool {
        get { defaults.object(forKey: "clicks") as? Bool ?? true }
        set { defaults.set(newValue, forKey: "clicks") }
    }
    static var tilt: Bool {
        get { defaults.object(forKey: "tilt") as? Bool ?? true }
        set { defaults.set(newValue, forKey: "tilt") }
    }
    /// The manual controls are shown and used; off, the camera shoots on automatic exposure, focus and white balance.
    static var pro: Bool {
        get { defaults.object(forKey: "latitude2.pro") as? Bool ?? true }
        set { defaults.set(newValue, forKey: "latitude2.pro") }
    }
    /// Each photo is shown for a moment on the camera screen after it is taken.
    static var quickPreview: Bool {
        get { defaults.object(forKey: "latitude2.quickPreview") as? Bool ?? true }
        set { defaults.set(newValue, forKey: "latitude2.quickPreview") }
    }
    /// Stored as "12" or "48" under the key earlier versions used.
    static var size: StillSize {
        get { defaults.string(forKey: "latitude2.size") == "48" ? .proRAW48 : .sensor12 }
        set { defaults.set(newValue == .proRAW48 ? "48" : "12", forKey: "latitude2.size") }
    }
    /// Stops above mid grey where the sensor clips, learned from the RAW of each shot; nil until one has been measured.
    static var meterLimit: Double? {
        get { defaults.object(forKey: "latitude2.meterLimit") as? Double }
        set { defaults.set(newValue, forKey: "latitude2.meterLimit") }
    }
    /// The first-run screen has been shown, or was not needed.
    static var firstRunDone: Bool {
        get { defaults.bool(forKey: "latitude2.firstRun") }
        set { defaults.set(newValue, forKey: "latitude2.firstRun") }
    }
}
