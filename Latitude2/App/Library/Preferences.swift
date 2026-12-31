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
    /// The ids of the films the owner has starred.
    static var favouriteFilms: [String] {
        get { defaults.stringArray(forKey: "latitude2.favouriteFilms") ?? [] }
        set { defaults.set(newValue, forKey: "latitude2.favouriteFilms") }
    }
    /// The scene's brightness over the picture.
    static var histogram: Bool {
        get { defaults.bool(forKey: "latitude2.histogram") }
        set { defaults.set(newValue, forKey: "latitude2.histogram") }
    }
    /// What the camera is doing now, printed on the film's edge.
    static var edgePrint: Bool {
        get { defaults.object(forKey: "latitude2.edgePrint") as? Bool ?? true }
        set { defaults.set(newValue, forKey: "latitude2.edgePrint") }
    }
    /// The viewfinder on the Duo's front screen while it is open, for the people being photographed. Off unless chosen.
    static var frontScreen: Bool {
        get { defaults.bool(forKey: "latitude2.frontScreen") }
        set { defaults.set(newValue, forKey: "latitude2.frontScreen") }
    }
    /// The editor and viewfinder show HDR highlights brighter than white. Off unless chosen: the photo kept has none, so it looked darker than the viewfinder.
    static var hdrOnScreen: Bool {
        get { defaults.bool(forKey: "latitude2.hdrOnScreen") }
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
    /// Frames a second for video: 24, 25, 30 or 60.
    static var videoRate: Int {
        get { let r = defaults.integer(forKey: "latitude2.videoRate"); return VideoFormat.rates.contains(r) ? r : 30 }
        set { defaults.set(newValue, forKey: "latitude2.videoRate") }
    }
    /// What a clip is filmed as, where the camera can; HEVC until changed.
    static var videoKind: ClipKind {
        get { defaults.string(forKey: "latitude2.videoKind").flatMap(ClipKind.init(rawValue:)) ?? .hevc }
        set { defaults.set(newValue.rawValue, forKey: "latitude2.videoKind") }
    }
    /// Settings → Depth: HEIF and JPEG shots on the 1× lens keep the camera's depth beside the photo. Off until turned on:
    /// the depth camera takes each shot 0.1–0.3 s after the press, and some a second after.
    static var keepDepth: Bool {
        get { defaults.bool(forKey: "latitude2.keepDepth") }
        set { defaults.set(newValue, forKey: "latitude2.keepDepth") }
    }
    /// New selfies are kept as the viewfinder shows them, mirrored. Off until turned on: they are kept as others see you.
    static var mirrorSelfies: Bool {
        get { defaults.bool(forKey: "latitude2.mirrorSelfies") }
        set { defaults.set(newValue, forKey: "latitude2.mirrorSelfies") }
    }
    /// New shots remember where they were taken. Off until turned on.
    static var location: Bool {
        get { defaults.bool(forKey: "latitude2.location") }
        set { defaults.set(newValue, forKey: "latitude2.location") }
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
    /// The tour has been seen. Version 1's tour was kept as latitude2.firstRun: whoever updates from it sees the new design's once.
    static var firstRunDone: Bool {
        get { defaults.bool(forKey: "latitude2.tour2") }
        set { defaults.set(newValue, forKey: "latitude2.tour2") }
    }
    /// Seconds the self-timer waits before the photograph; 0 is off.
    static var timer: Int {
        get { defaults.integer(forKey: "latitude2.timer") }
        set { defaults.set(newValue, forKey: "latitude2.timer") }
    }
    /// The flash, as it was left; a steady light is never kept.
    static var flash: Flash {
        get { defaults.string(forKey: "latitude2.flash").flatMap(Flash.init(rawValue:)).flatMap { $0.level == nil ? $0 : nil } ?? .off }
        set { if newValue.level == nil { defaults.set(newValue.rawValue, forKey: "latitude2.flash") } }
    }
    /// Stops between a bracket's three frames; 0 is off.
    static var bracket: Int {
        get { defaults.integer(forKey: "latitude2.bracket") }
        set { defaults.set(newValue, forKey: "latitude2.bracket") }
    }
    /// Sharp edges are marked in the viewfinder while focus is set by hand.
    static var peaking: Bool {
        get { defaults.bool(forKey: "latitude2.peaking") }
        set { defaults.set(newValue, forKey: "latitude2.peaking") }
    }
    /// What a slide on the Camera Control changes.
    static var buttonMode: ButtonMode {
        get { defaults.string(forKey: "latitude2.buttonMode").flatMap(ButtonMode.init(rawValue:)) ?? .everyday }
        set { defaults.set(newValue.rawValue, forKey: "latitude2.buttonMode") }
    }
    /// The ones picked for `ButtonMode.own`.
    static var buttonOwn: [ButtonControl] {
        get { defaults.stringArray(forKey: "latitude2.buttonOwn")?.compactMap(ButtonControl.init(rawValue:)) ?? [.zoom, .exposure, .shutter, .iso] }
        set { defaults.set(newValue.map(\.rawValue), forKey: "latitude2.buttonOwn") }
    }
    static var buttonControls: [ButtonControl] { buttonMode.controls ?? buttonOwn }
    /// Thirds and a level line over the picture.
    static var grid: Bool {
        get { defaults.bool(forKey: "latitude2.grid") }
        set { defaults.set(newValue, forKey: "latitude2.grid") }
    }
    /// Lost highlights and shadows are striped while a ring turns.
    static var warnClipping: Bool {
        get { defaults.bool(forKey: "latitude2.warnClipping") }
        set { defaults.set(newValue, forKey: "latitude2.warnClipping") }
    }
}
