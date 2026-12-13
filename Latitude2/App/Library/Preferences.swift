import CoreGraphics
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
    /// The viewfinder on the Duo's front screen while it is open, for the people being photographed. Off unless chosen.
    static var frontScreen: Bool {
        get { defaults.bool(forKey: "latitude2.frontScreen") }
        set { defaults.set(newValue, forKey: "latitude2.frontScreen") }
    }
    /// The editor and viewfinder show HDR highlights brighter than white. On until turned off.
    static var hdrOnScreen: Bool {
        get { defaults.object(forKey: "latitude2.hdrOnScreen") as? Bool ?? true }
        set { defaults.set(newValue, forKey: "latitude2.hdrOnScreen") }
    }
    /// The resolution, shared by Settings and the film sheet. Stored as "12" or "48" (full) under the key earlier versions used.
    static var size: StillSize {
        get { defaults.string(forKey: "latitude2.size") == "48" ? .full : .twelve }
        set { defaults.set(newValue == .full ? "48" : "12", forKey: "latitude2.size") }
    }
    /// The files each shot keeps; RAW, as earlier versions always kept, until changed.
    static var format: StillFormat {
        get { defaults.string(forKey: "latitude2.format").flatMap(StillFormat.init(rawValue:)) ?? .raw }
        set { defaults.set(newValue.rawValue, forKey: "latitude2.format") }
    }
    /// Settings → Depth: HEIF and JPEG shots on the 1× lens keep the camera's depth beside the photo. On until turned off.
    static var keepDepth: Bool {
        get { defaults.object(forKey: "latitude2.keepDepth") as? Bool ?? true }
        set { defaults.set(newValue, forKey: "latitude2.keepDepth") }
    }
    /// The chosen camera's id (`Lens.id`); nil until one is chosen, which is the back wide.
    static var lens: String? {
        get { defaults.string(forKey: "latitude2.lens") }
        set { defaults.set(newValue, forKey: "latitude2.lens") }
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
    /// The camera screen's design; Classic until another is chosen, or if the stored one is unknown or not built yet.
    static var design: CameraDesign {
        get { defaults.string(forKey: "latitude2.design").flatMap(CameraDesign.init(rawValue:)).flatMap { CameraDesign.offered.contains($0) ? $0 : nil } ?? .classic }
        set { defaults.set(newValue.rawValue, forKey: "latitude2.design") }
    }
    /// Loaded: the film winds on by itself after each shot.
    static var autoWind: Bool {
        get { defaults.bool(forKey: "latitude2.autoWind") }
        set { defaults.set(newValue, forKey: "latitude2.autoWind") }
    }
    /// Wellglass: the picture mirror-reversed, as on a waist-level finder. On until turned round; the saved photo is never mirrored.
    static var mirror: Bool {
        get { defaults.object(forKey: "latitude2.mirror") as? Bool ?? true }
        set { defaults.set(newValue, forKey: "latitude2.mirror") }
    }
    /// Drop: where the bead was left, as a fraction of the screen (so it carries to another size); nil until it is moved. Clamped on use.
    static var dropPlace: CGPoint? {
        get {
            guard let xy = defaults.array(forKey: "latitude2.dropPlace") as? [Double], xy.count == 2, xy.allSatisfy(\.isFinite) else { return nil }
            return CGPoint(x: xy[0], y: xy[1])
        }
        set { defaults.set(newValue.map { [Double($0.x), Double($0.y)] }, forKey: "latitude2.dropPlace") }
    }
    /// A design's first-use hint has been shown.
    static func hintSeen(_ d: CameraDesign) -> Bool {
        (defaults.stringArray(forKey: "latitude2.hints") ?? []).contains(d.rawValue)
    }
    static func sawHint(_ d: CameraDesign) {
        var seen = defaults.stringArray(forKey: "latitude2.hints") ?? []
        if !seen.contains(d.rawValue) { seen.append(d.rawValue) }
        defaults.set(seen, forKey: "latitude2.hints")
    }
}
