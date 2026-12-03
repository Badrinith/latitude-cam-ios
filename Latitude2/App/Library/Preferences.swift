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
    /// Stored as "12" or "48" under the key earlier versions used.
    static var size: StillSize {
        get { defaults.string(forKey: "latitude2.size") == "48" ? .proRAW48 : .sensor12 }
        set { defaults.set(newValue == .proRAW48 ? "48" : "12", forKey: "latitude2.size") }
    }
}
