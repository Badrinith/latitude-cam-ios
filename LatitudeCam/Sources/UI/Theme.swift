//
//  Theme.swift
//  LatitudeCam
//
//  Design tokens transcribed from the Latitude design handoff.
//

import SwiftUI
import UIKit

// MARK: - Color tokens

extension Color {
    init(hex: UInt32) {
        self.init(
            .sRGB,
            red: Double((hex >> 16) & 0xFF) / 255,
            green: Double((hex >> 8) & 0xFF) / 255,
            blue: Double(hex & 0xFF) / 255,
            opacity: 1
        )
    }
}

enum Ink {
    /// Screen background
    static let base = Color(hex: 0x0D0D0D)
    /// Sheet + icon-mark background
    static let raised = Color(hex: 0x161616)
    /// Grouped cards, chips
    static let card = Color(hex: 0x1C1C1E)
}

enum Tone {
    /// Warm white — headlines, primary text
    static let primary = Color(hex: 0xF2EFE8)
    static let secondary = Color.white.opacity(0.55)
    static let tertiary = Color.white.opacity(0.45)
    static let quaternary = Color.white.opacity(0.4)
    static let separator = Color.white.opacity(0.1)
    static let hairline = Color.white.opacity(0.12)
}

enum Accent {
    static let amber = Color(hex: 0xD98A52)
    static let amberDeep = Color(hex: 0x8A5A34)
}

enum FilmSwatch {
    static let neutral = Color(hex: 0x8C8C8C)
    static let vermilion = Color(hex: 0xA33F2C)
    static let meridian = Color(hex: 0x8C8570)
    static let porcelain = Color(hex: 0xB08D74)
    static let harbour = Color(hex: 0x4E7A88)
    static let ledger = Color(hex: 0x7A766C)
    static let ash = Color(hex: 0x8E918B)
    static let amber = Color(hex: 0x8A7A63)
    static let slate = Color(hex: 0x6B6A63)
    static let rust = Color(hex: 0x9C3F2E)
    static let mono = Color(hex: 0x2B2B2B)
}

// MARK: - Type ramp
//
// UI text uses San Francisco. Technical readouts use SF Mono so they read as
// instrument data, per the handoff.

extension Font {
    static func ui(_ size: CGFloat, _ weight: Font.Weight = .regular) -> Font {
        .system(size: size, weight: weight)
    }

    static func mono(_ size: CGFloat, _ weight: Font.Weight = .medium) -> Font {
        .system(size: size, weight: weight, design: .monospaced)
    }
}

// MARK: - Film presets

struct FilmPreset: Identifiable, Hashable {
    let id: String
    let name: String
    let blurb: String
    let swatch: Color
    /// Reversal · Print · Monochrome · Signature. Eleven names in a row is a list;
    /// grouped, it is a shelf you can find things on — reversal stocks are
    /// saturated because a slide is the finished object, print stocks are flat
    /// because a negative is only the middle of the process.
    let family: String

    /// Ordered by family, so rolling the barrel walks the shelf rather than
    /// jumping between kinds of film.
    static let all: [FilmPreset] = [
        // First and default. A camera should show you the scene before it shows
        // you an opinion about it — a look is something you reach for. Outside
        // the families: it is the absence of one, not one of them.
        .init(id: "neutral", name: "Neutral", blurb: "Straight capture", swatch: FilmSwatch.neutral, family: "Neutral"),

        .init(id: "vermilion", name: "Vermilion", blurb: "Landscape", swatch: FilmSwatch.vermilion, family: "Reversal"),
        .init(id: "meridian", name: "Meridian", blurb: "General", swatch: FilmSwatch.meridian, family: "Reversal"),
        .init(id: "porcelain", name: "Porcelain", blurb: "Portrait", swatch: FilmSwatch.porcelain, family: "Reversal"),

        .init(id: "amber", name: "Amber", blurb: "Warm highlights", swatch: FilmSwatch.amber, family: "Print"),
        .init(id: "harbour", name: "Harbour", blurb: "Overcast", swatch: FilmSwatch.harbour, family: "Print"),
        .init(id: "ledger", name: "Ledger", blurb: "Cine, for grading", swatch: FilmSwatch.ledger, family: "Print"),

        .init(id: "mono", name: "Mono", blurb: "Street", swatch: FilmSwatch.mono, family: "Monochrome"),
        .init(id: "ash", name: "Ash", blurb: "Portrait, detail", swatch: FilmSwatch.ash, family: "Monochrome"),

        .init(id: "slate", name: "Slate", blurb: "Cool, muted", swatch: FilmSwatch.slate, family: "Signature"),
        .init(id: "rust", name: "Rust", blurb: "Deep reds, punchy", swatch: FilmSwatch.rust, family: "Signature")
    ]

    /// Short label used on the viewfinder filmstrip.
    var shortName: String { name.split(separator: " ").first.map(String.init) ?? name }

    /// The engraving colour on the film barrel. `swatch` is chosen to sit on a
    /// dark card and Mono in particular disappears against milled metal, so these
    /// are the same hues lifted until they read — the barrel is meant to show
    /// what the frame will look like, which it cannot do if a stock is invisible.
    var engraved: Color {
        switch id {
        case "neutral":   return Color(hex: 0xD9D7D3)
        case "vermilion": return Color(hex: 0xE0644A)
        case "meridian":  return Color(hex: 0xD6CDBA)
        case "porcelain": return Color(hex: 0xEBC9B4)
        case "harbour":   return Color(hex: 0x7FB3C4)
        case "ledger":    return Color(hex: 0xB9B4A8)
        case "ash":       return Color(hex: 0xC9CCC6)
        case "amber": return Color(hex: 0xE3BA83)
        case "slate": return Color(hex: 0xA6B2B6)
        case "rust":  return Color(hex: 0xDE7455)
        default:      return Color(hex: 0xE9E7E2)   // mono
        }
    }
}

// MARK: - Image helpers

extension UIImage {
    /// Centre-crops to a height ÷ width ratio. Nil ratio returns self, so the
    /// "keep the sensor frame" case costs nothing.
    func centerCropped(toHeightOverWidth ratio: CGFloat?) -> UIImage {
        guard let ratio, ratio > 0, let cg = cgImage else { return self }

        let w = CGFloat(cg.width)
        let h = CGFloat(cg.height)
        var cropW = w
        var cropH = w * ratio
        if cropH > h {
            cropH = h
            cropW = h / ratio
        }

        let rect = CGRect(
            x: ((w - cropW) / 2).rounded(),
            y: ((h - cropH) / 2).rounded(),
            width: cropW.rounded(),
            height: cropH.rounded()
        )
        guard let cropped = cg.cropping(to: rect) else { return self }
        return UIImage(cgImage: cropped, scale: scale, orientation: imageOrientation)
    }

    /// Rotates the pixels themselves by re-rendering into a new bitmap.
    ///
    /// Not an EXIF/orientation-tag change — three attempts at rotating through
    /// AVFoundation's connection angle and the file's orientation metadata all
    /// failed on device, because there was never a way to confirm what either
    /// mechanism actually did to the file. Baking the rotation into the pixels
    /// here is fully within this code, in the same units already verified
    /// correct for the on-screen dial/control rotation.
    func rotatedForCapture(byDegrees degrees: Double) -> UIImage {
        let normalized = degrees.truncatingRemainder(dividingBy: 360)
        guard normalized != 0 else { return self }

        let radians = CGFloat(normalized * .pi / 180)
        let swapsDimensions = Int(normalized.rounded()) % 180 != 0
        let newSize = swapsDimensions
            ? CGSize(width: size.height, height: size.width)
            : size

        let format = UIGraphicsImageRendererFormat()
        format.scale = scale
        format.opaque = true
        let renderer = UIGraphicsImageRenderer(size: newSize, format: format)
        return renderer.image { context in
            context.cgContext.translateBy(x: newSize.width / 2, y: newSize.height / 2)
            context.cgContext.rotate(by: radians)
            draw(in: CGRect(x: -size.width / 2, y: -size.height / 2, width: size.width, height: size.height))
        }
    }
}

// MARK: - Preferences
//
// Settings live in UserDefaults rather than on AppState so the Settings screen
// can bind to them with @AppStorage and every reader — viewfinder grid, render
// pipeline, gallery compression — picks the change up without threading it
// through the view tree.

enum Pref {
    static let grid = "settings.grid"
    static let aspect = "settings.aspect"
    static let jpegQuality = "settings.jpegQuality"
    static let peakingColor = "settings.peakingColor"
    static let histogramStyle = "settings.histogramStyle"
    static let haptics = "settings.haptics"
    static let hapticStrength = "settings.hapticStrength"
    static let mirrorToPhotos = "settings.mirrorToPhotos"
    static let captureFormat = "settings.captureFormat"
    static let rawCaptureSource = "settings.rawCaptureSource"
    static let rawProgressDesign = "settings.rawProgressDesign"
    static let captureResolution = "settings.captureResolution"
    static let proMode = "settings.proMode"
    static let cameraStyle = "settings.cameraStyle"
    static let galleryLayout = "settings.galleryLayout"
    static let viewfinderControls = "settings.viewfinderControls"
    /// Records that the one-time move to Top Plate has happened, so it is not
    /// re-applied on every launch — which would make the Controls picker
    /// useless the moment it is put back.
    static let viewfinderControlsPinned = "settings.viewfinderControls.pinnedTopPlate"
    /// Set once the entry flow has been completed, so later cold launches go
    /// straight from the splash to the viewfinder.
    static let onboarded = "app.onboarded"
    /// The roll currently loaded in the camera, JSON-encoded.
    static let currentRoll = "roll.current"
    /// Finished and rewound rolls, newest first, JSON-encoded.
    static let rollHistory = "roll.history"
    /// Waist Level shows the live view mirrored left to right, like a TLR's ground glass.
    static let mirrorGroundGlass = "settings.mirrorGroundGlass"

    static let gridOptions = ["Rule of Thirds", "Golden Ratio", "Off"]
    static let aspectOptions = ["3:2", "4:3", "1:1", "16:9"]
    static let jpegQualityOptions = ["Maximum", "High", "Balanced"]
    static let peakingColorOptions = ["Amber", "Red", "Green", "White"]
    static let histogramStyleOptions = ["Luma", "RGB"]
    static let hapticStrengthOptions = ["Subtle", "Standard", "Strong"]
    static let captureFormatOptions = ["RAW Only", "JPEG Only", "RAW + JPEG"]
    static let rawCaptureSourceOptions = ["Sensor RAW", "Apple ProRAW"]
    static let rawProgressDesignOptions = [
        "01 Aperture Bloom", "02 Film Advance", "03 Amber Scanline",
        "05 Darkroom Bath", "07 Sensor Mosaic", "10 Quiet Progress"
    ]
    static let captureResolutionOptions = ["4MP", "8MP", "12MP", "Full"]
    /// Organizer is the grid every photo app has — everything visible at once,
    /// no metaphor to learn. The other four are picks from the fifteen gallery
    /// concepts: Contact Roll (continuous filmstrip, sprockets both edges),
    /// Archive (drawers by family), Storyboard (unequal panels, newest gets the
    /// big one), and Darkroom (prints clipped to a line).
    static let galleryLayoutOptions = ["Organizer", "Contact Roll", "Archive", "Storyboard", "Darkroom"]
    /// How the viewfinder presents its settings. Film Label keeps the active
    /// stock readable below the shutter and opens its selector only on intent.
    static let viewfinderControlOptions = ["Film Label", "Bellows Drawer", "Crown", "Top Plate", "Strip", "Pill", "Waist Level"]

    static func string(_ key: String, default fallback: String) -> String {
        UserDefaults.standard.string(forKey: key) ?? fallback
    }

    /// Height ÷ width. Nil keeps the sensor's own frame.
    static func aspectRatio(_ name: String) -> CGFloat? {
        switch name {
        case "3:2":  return 3.0 / 2.0
        case "4:3":  return 4.0 / 3.0
        case "1:1":  return 1
        case "16:9": return 16.0 / 9.0
        default:     return nil
        }
    }

    /// Nil means the sensor's own largest size.
    static func megapixels(_ name: String) -> Int? {
        switch name {
        case "4MP":  return 4
        case "8MP":  return 8
        case "12MP": return 12
        default:     return nil   // Full
        }
    }

    static func compressionQuality(_ name: String) -> CGFloat {
        switch name {
        case "Maximum":  return 1.0
        case "Balanced": return 0.75
        default:         return 0.92   // High
        }
    }

    static func peakingTint(_ name: String) -> (r: Double, g: Double, b: Double) {
        switch name {
        case "Red":   return (0.90, 0.20, 0.18)
        case "Green": return (0.20, 0.85, 0.35)
        case "White": return (1.00, 1.00, 1.00)
        default:      return (0.85, 0.54, 0.32)   // Amber
        }
    }
}

// MARK: - Navigation state

enum Screen {
    case splash, onboarding, login, viewfinder, filmSim, library, edit, review, settings, waistLevel
}

@MainActor
final class AppState: ObservableObject {
    // Cold launch only: AppState is built once per process, so the splash cannot
    // replay when the app returns from the background.
    @Published var screen: Screen = .splash
    /// Manual controls are hidden until asked for, and the choice is remembered.
    /// A camera that opens in full manual is a camera you have to set up before
    /// you can use it.
    @Published var proMode: Bool = UserDefaults.standard.bool(forKey: Pref.proMode) {
        didSet {
            UserDefaults.standard.set(proMode, forKey: Pref.proMode)
            if !proMode { returnToAuto() }
        }
    }

    @Published var proSheetOpen = false
    /// Which manual control the Pro sheet should call attention to, set when the
    /// user taps that value in the viewfinder HUD.
    @Published var proFocus: String?
    @Published var exportSheetOpen = false

    let cameraManager = CameraManager()
    /// Set while the Waist Level screen is up; its roll and wheels then own the exposure.
    var waistLevel: WaistLevelModel?
    /// Kept for the whole launch, so a trip to Settings (a new style) keeps the wheels where they were.
    private lazy var waistLevelModel = WaistLevelModel(readout: cameraManager.readout)
    let gallery = PhotoGallery()
    /// Encoding and library writes, kept off the main queue so the shutter stays
    /// responsive while a frame is still being filed.
    private let exportQueue = DispatchQueue(label: "com.latitude.export", qos: .utility)

    /// The frame the shutter froze, held for the Review screen.
    @Published var capturedImage: UIImage?
    /// The library photo the Edit screen is working on.
    @Published var editingPhoto: PhotoGallery.Photo?
    /// The roll entry the shutter just wrote, so Review can take it back.
    private var savedPhotoID: String?
    /// Briefly set when something goes wrong. Successful captures say nothing.
    @Published var lastSaveMessage: String?
    /// Bumped on every release. The pro cluster watches this to close itself,
    /// which it used to do by watching the save banner that no longer exists.
    @Published private(set) var captureTick = 0
    @Published private(set) var rawCaptureInProgress = false
    @Published private(set) var rawCaptureProgress = 0.0
    private var rawProgressTimer: Timer?

    // Every control below feeds the render pipeline, so each one syncs on write.
    @Published var selectedFilm: FilmPreset = FilmPreset.all[0] { didSet { syncCamera() } }
    @Published var intensity: Double = 0.8 { didSet { syncCamera() } }
    @Published var grainOn = false { didSet { syncCamera() } }
    @Published var halationOn = false { didSet { syncCamera() } }
    @Published var vignetteOn = false { didSet { syncCamera() } }

    // Manual controls — stored 0…1 so the sliders and the viewfinder HUD read
    // from one source of truth.
    // Where the dials sit once taken off A. 1/60 at ISO 400 is a room, not a
    // beach — the old 1/240 at ISO 100 was a sunlit exposure and the reason the
    // viewfinder looked several stops down on the stock camera indoors.
    @Published var shutter: Double = 0.36 { didSet { syncCamera() } }
    @Published var iso: Double = 0.50 { didSet { syncCamera() } }
    @Published var whiteBalance: Double = 0.58 { didSet { syncCamera() } }
    @Published var exposureComp: Double = 0.5 { didSet { syncCamera() } }
    @Published var focusPeaking = true { didSet { syncCamera() } }
    @Published var autoFocus = true { didSet { syncCamera() } }
    /// Position on the focus ladder: index 0 is AF, the rest are distances.
    @Published var focus: Double = 1.0 { didSet { syncCamera() } }
    @Published var metering = "MATRIX" { didSet { syncCamera() } }
    /// Which lens is selected, by id. Held as an id rather than a zoom factor so
    /// it survives a camera flip, where the ladder is a different one entirely.
    @Published var lensID = "wide" { didSet { syncCamera() } }
    /// The live zoom factor. Held here rather than derived from the lens, because
    /// a pinch lands between lenses and the selector then reports whichever it is
    /// nearest — the same way a zoom ring passes through the marked focal lengths
    /// without stopping on them.
    @Published var zoom: Double = 1 { didSet { syncCamera() } }
    /// Whether the camera has yet told the app where its wide lens sits, so the
    /// opening zoom can be moved off its placeholder exactly once.
    ///
    /// This used to be inferred from `zoom == 1`, which is not a placeholder at
    /// all: on a virtual back camera the ultra-wide *is* factor 1.0. Every time
    /// the lens list was republished — which a RAW capture does, because it
    /// swaps to the physical sensor and back — a genuine 0.5× read as "not set
    /// yet" and was overwritten with the wide lens.
    private var hasAdoptedWideZoom = false
    /// Set from what the camera reported, not from the tap — a body that cannot
    /// separate depth must not leave the control claiming it did.
    @Published private(set) var portrait = false
    /// Ladder position for the aperture barrel.
    /// Aperture's position on its ladder, 0…1 — continuous, like every other
    /// control here.
    ///
    /// It used to be stored as the index alone, which made it the one dial that
    /// could not be turned slowly. A scrub recomputed the position *from the
    /// rounded index* on every frame, so movement smaller than half a stop was
    /// discarded rather than accumulated: the control did nothing until it
    /// jumped a whole stop. Worst with the body turned, where the drag is
    /// projected onto the rotated axis and each frame's delta is smaller still.
    @Published var aperture: Double = 2.5 / 8 { didSet { syncCamera() } }

    /// The stop the position currently falls on. Derived, so index and position
    /// cannot disagree — and published through `aperture`, so views reading it
    /// still update.
    var apertureIndex: Int {
        get { stopIndex(Self.apertureStops.count, at: aperture) }
        set { aperture = position(forIndex: newValue, of: Self.apertureStops.count) }
    }

    static let apertureStops: [Double] = [1.4, 2.0, 2.8, 4.0, 5.6, 8.0, 11.0, 16.0]
    static var apertureLabels: [String] {
        apertureStops.map { $0 < 10 ? String(format: "f/%.1f", $0) : String(format: "f/%.0f", $0) }
    }
    var apertureValue: Double { Self.apertureStops[min(max(apertureIndex, 0), Self.apertureStops.count - 1)] }
    var apertureLabel: String { Self.apertureLabels[min(max(apertureIndex, 0), Self.apertureStops.count - 1)] }

    func togglePortrait() {
        Haptics.toggle()
        let wanted = !portrait
        cameraManager.setPortrait(wanted) { [weak self] actual in
            guard let self else { return }
            if actual != wanted {
                self.lastSaveMessage = "This camera cannot separate depth"
                self.clearMessageSoon()
            }
            self.portrait = actual
            self.syncCamera()
        }
    }
    /// Where the meter reads and the lens focuses, set by tapping the viewfinder.
    @Published var pointOfInterest = CGPoint(x: 0.5, y: 0.5) { didSet { syncCamera() } }
    @Published var proRAW = false
    /// Either dial on A. Kept as one flag because AVFoundation's continuous auto
    /// mode governs shutter and ISO together — there is no half-auto.
    /// On by default: the camera meters the scene, which is what every other
    /// camera app does and what "as the camera sees it" means. Manual exposure was
    /// forced from launch, pinning the sensor at a fixed shutter and ISO no matter
    /// the light — turning either dial off A is what opts into that.
    @Published var autoExposure = true { didSet { syncCamera() } }

    static let shutterStops = [15, 30, 60, 125, 240, 500, 1000]
    static let isoStops = [50, 100, 200, 400, 800, 1600, 3200]
    /// Named lighting temperatures rather than a continuous sweep — a WB dial
    /// clicks between presets, and the readouts stay round numbers.
    static let whiteBalanceStops = [2500, 3200, 4000, 5000, 5600, 6500, 7500]
    /// 11 half-stop positions across ±2.5 EV.
    static let evDetents = 11
    /// Marked distances rather than a continuous ring: a manual focus you can
    /// return to is worth more than one you can place anywhere.
    static let focusStops: [(label: String, position: Double)] = [
        ("0.1m", 0.00), ("0.2m", 0.14), ("0.3m", 0.28), ("0.5m", 0.44),
        ("1m", 0.60), ("2m", 0.74), ("5m", 0.86), ("∞", 1.00)
    ]
    static let meteringModes = ["MATRIX", "SPOT", "LOCK"]

    static var focusLabels: [String] { ["AF"] + focusStops.map(\.label) }

    /// A leads both scales, as it does on an X-series or an M body: turn past the
    /// slowest speed and the camera takes the exposure back.
    static var shutterLabels: [String] { ["A"] + shutterStops.map { "1/\($0)" } }
    static var isoLabels: [String] { ["A"] + isoStops.map(String.init) }
    static var whiteBalanceLabels: [String] { whiteBalanceStops.map { "\($0)K" } }
    static var exposureLabels: [String] {
        (0..<evDetents).map { String(format: "%+.1f", -2.5 + Double($0) * 0.5) }
    }

    func stop<T>(_ ladder: [T], at position: Double) -> T {
        ladder[min(ladder.count - 1, max(0, Int(position * Double(ladder.count))))]
    }

    var shutterValue: Int { stop(Self.shutterStops, at: shutter) }
    var isoValue: Int { stop(Self.isoStops, at: iso) }
    var kelvinValue: Double { Double(stop(Self.whiteBalanceStops, at: whiteBalance)) }

    /// −2.5…+2.5 EV in half-stop detents. Derived from the same band index the
    /// slider uses for its clicks, so a click always coincides with a change.
    var evValue: Double {
        let index = min(Self.evDetents - 1, max(0, Int(exposureComp * Double(Self.evDetents))))
        return -2.5 + Double(index) * 0.5
    }

    /// Dial index 0 is AF; the stops follow.
    /// The focus dial's own position, uniform across its ladder.
    ///
    /// `focus` is a *lens position*, and its stops are deliberately not evenly
    /// spaced — 0.1m to 0.5m occupies less of the barrel's travel than 1m to ∞,
    /// as it does on a real lens. A dial turning uniformly cannot drive that
    /// directly: every mark would sit somewhere the reading disagreed with.
    /// So the dial gets an even ladder and the lens position is derived.
    var focusDial: Double {
        get { position(forIndex: max(0, focusIndex - 1), of: Self.focusStops.count) }
        set { focusIndex = stopIndex(Self.focusStops.count, at: newValue) + 1 }
    }

    var focusIndex: Int {
        get {
            guard !autoFocus else { return 0 }
            let nearest = Self.focusStops.enumerated().min {
                abs($0.element.position - focus) < abs($1.element.position - focus)
            }
            return (nearest?.offset ?? Self.focusStops.count - 1) + 1
        }
        set {
            if newValue <= 0 { autoFocus = true }
            else {
                autoFocus = false
                focus = Self.focusStops[min(newValue - 1, Self.focusStops.count - 1)].position
            }
        }
    }

    var meteringIndex: Int {
        get { Self.meteringModes.firstIndex(of: metering) ?? 0 }
        set { metering = Self.meteringModes[min(max(newValue, 0), Self.meteringModes.count - 1)] }
    }

    var focusLabel: String {
        autoFocus ? "AF" : (Self.focusStops.first { abs($0.position - focus) < 0.01 }?.label ?? "MF")
    }

    var shutterLabel: String { autoExposure ? "AUTO" : "1/\(shutterValue)" }
    var isoLabel: String { autoExposure ? "ISO A" : "ISO \(isoValue)" }
    var kelvinLabel: String { "\(Int(kelvinValue))K" }
    var exposureLabel: String { String(format: "%+.1f EV", evValue) }

    // Dials address stops by index; the 0…1 storage stays so persistence and the
    // HUD keep reading from one source of truth.
    func stopIndex(_ count: Int, at position: Double) -> Int {
        min(count - 1, max(0, Int(position * Double(count))))
    }

    func position(forIndex index: Int, of count: Int) -> Double {
        (Double(min(max(index, 0), count - 1)) + 0.5) / Double(count)
    }

    // Dial index 0 is A; stops start at 1.
    var shutterIndex: Int {
        get { autoExposure ? 0 : stopIndex(Self.shutterStops.count, at: shutter) + 1 }
        set {
            if newValue <= 0 { autoExposure = true }
            else {
                autoExposure = false
                shutter = position(forIndex: newValue - 1, of: Self.shutterStops.count)
            }
        }
    }
    var isoIndex: Int {
        get { autoExposure ? 0 : stopIndex(Self.isoStops.count, at: iso) + 1 }
        set {
            if newValue <= 0 { autoExposure = true }
            else {
                autoExposure = false
                iso = position(forIndex: newValue - 1, of: Self.isoStops.count)
            }
        }
    }
    var whiteBalanceIndex: Int {
        get { stopIndex(Self.whiteBalanceStops.count, at: whiteBalance) }
        set { whiteBalance = position(forIndex: newValue, of: Self.whiteBalanceStops.count) }
    }
    var exposureIndex: Int {
        get { stopIndex(Self.evDetents, at: exposureComp) }
        set { exposureComp = position(forIndex: newValue, of: Self.evDetents) }
    }

    // MARK: - One ladder per control

    /// What a control is, flattened: its name, the stops it offers, where it
    /// sits, and whether it is currently on automatic.
    ///
    /// The Strip needs the same six answers for every token, and asking each
    /// control in its own dialect is how the plate ended up with a switch
    /// statement per question. One shape, asked once.
    struct DialLadder: Equatable {
        var name: String
        /// The stops, without any "A" at the head — the ladder the index
        /// actually addresses.
        var labels: [String]
        var index: Int
        /// True when the camera is deciding this one for itself.
        var isAuto: Bool
        /// Whether handing it back to the camera is even meaningful. Aperture
        /// and white balance have no automatic on this camera, so offering it
        /// would be a control that does nothing.
        var hasAuto: Bool
    }

    func ladder(for key: ActiveDial.Key) -> DialLadder {
        switch key {
        case .shutter:
            return DialLadder(
                name: "SHUTTER", labels: Self.shutterStops.map { "1/\($0)" },
                index: stopIndex(Self.shutterStops.count, at: shutter),
                isAuto: autoExposure, hasAuto: true)
        case .iso:
            return DialLadder(
                name: "ISO", labels: Self.isoStops.map(String.init),
                index: stopIndex(Self.isoStops.count, at: iso),
                isAuto: autoExposure, hasAuto: true)
        case .aperture:
            return DialLadder(
                name: "APERTURE", labels: Self.apertureLabels,
                index: stopIndex(Self.apertureStops.count, at: aperture),
                isAuto: false, hasAuto: false)
        case .white:
            return DialLadder(
                name: "WHITE BALANCE", labels: Self.whiteBalanceLabels,
                index: stopIndex(Self.whiteBalanceStops.count, at: whiteBalance),
                isAuto: false, hasAuto: false)
        case .exposure:
            return DialLadder(
                name: "EXPOSURE", labels: Self.exposureLabels,
                index: stopIndex(Self.evDetents, at: exposureComp),
                isAuto: false, hasAuto: false)
        case .focus:
            return DialLadder(
                name: "FOCUS", labels: Self.focusStops.map(\.label),
                index: max(0, focusIndex - 1),
                isAuto: autoFocus, hasAuto: true)
        }
    }

    /// Puts a control on a stop. Shutter, ISO and focus come off automatic on
    /// the way through, for the same reason touching their dial does it.
    func select(_ key: ActiveDial.Key, stop: Int) {
        switch key {
        case .shutter:
            if autoExposure { autoExposure = false }
            shutter = position(forIndex: stop, of: Self.shutterStops.count)
        case .iso:
            if autoExposure { autoExposure = false }
            iso = position(forIndex: stop, of: Self.isoStops.count)
        case .aperture:
            aperture = position(forIndex: stop, of: Self.apertureStops.count)
        case .white:
            whiteBalance = position(forIndex: stop, of: Self.whiteBalanceStops.count)
        case .exposure:
            exposureComp = position(forIndex: stop, of: Self.evDetents)
        case .focus:
            if autoFocus { autoFocus = false }
            focusDial = position(forIndex: stop, of: Self.focusStops.count)
        }
    }

    /// Hands one control back to the camera.
    func handBackToAuto(_ key: ActiveDial.Key) {
        switch key {
        case .shutter, .iso: autoExposure = true
        case .focus:         autoFocus = true
        case .aperture:      aperture = Self.defaultControls.aperture
        case .white:         whiteBalance = Self.defaultControls.whiteBalance
        case .exposure:      exposureComp = Self.defaultControls.exposureComp
        }
    }

    /// Everything back to the camera at once — what the strip's leading A does.
    func handEverythingBack() {
        autoExposure = true
        autoFocus = true
        aperture = Self.defaultControls.aperture
        whiteBalance = Self.defaultControls.whiteBalance
        exposureComp = Self.defaultControls.exposureComp
    }

    /// True when the camera is deciding everything itself.
    var isFullyAutomatic: Bool {
        autoExposure && autoFocus
            && abs(aperture - Self.defaultControls.aperture) < 0.001
            && abs(whiteBalance - Self.defaultControls.whiteBalance) < 0.001
            && abs(exposureComp - Self.defaultControls.exposureComp) < 0.001
    }

    // MARK: - The hardware Camera Control

    /// The ladders offered to the button, built from the same arrays the dials
    /// index. Note the "A"-headed label lists are deliberately not used: they
    /// carry an entry the stop count knows nothing about, and the button would
    /// be off by one for every stop past the first.
    func hardwareControlLadders() -> [CameraControlDial: CameraControlLadder] {
        // Copied out before the closures capture them. The title closures are
        // @Sendable — the system calls them off the main thread — and these
        // ladders are main-actor state. Snapshotting the values here is what
        // makes them safe to read from the HUD; reaching back into `Self` from
        // inside the closure would not be.
        let shutterStops = Self.shutterStops
        let isoStops = Self.isoStops
        let apertureLabels = Self.apertureLabels

        return [
            .shutter: CameraControlLadder(
                count: shutterStops.count,
                selected: stopIndex(shutterStops.count, at: shutter),
                title: { "1/\(shutterStops[min(max($0, 0), shutterStops.count - 1)])" }
            ),
            .iso: CameraControlLadder(
                count: isoStops.count,
                selected: stopIndex(isoStops.count, at: iso),
                title: { "\(isoStops[min(max($0, 0), isoStops.count - 1)])" }
            ),
            .aperture: CameraControlLadder(
                count: apertureLabels.count,
                selected: stopIndex(apertureLabels.count, at: aperture),
                title: { apertureLabels[min(max($0, 0), apertureLabels.count - 1)] }
            ),
            .exposure: CameraControlLadder(
                count: Self.evDetents,
                selected: stopIndex(Self.evDetents, at: exposureComp),
                title: { String(format: "%+.1f EV", -2.5 + Double($0) * 0.5) }
            )
        ]
    }

    /// A turn of the hardware button, routed to the same setters the dials use.
    ///
    /// Shutter and ISO leave automatic on the way through, for the same reason
    /// touching their dial does: a camera the user is setting by hand is not
    /// metering for itself, and a control that moves while the exposure does
    /// not is a dead control.
    func applyHardwareControl(_ dial: CameraControlDial, index: Int) {
        Haptics.detent()
        switch dial {
        case .shutter:
            if autoExposure { autoExposure = false }
            shutter = position(forIndex: index, of: Self.shutterStops.count)
        case .iso:
            if autoExposure { autoExposure = false }
            iso = position(forIndex: index, of: Self.isoStops.count)
        case .aperture:
            aperture = position(forIndex: index, of: Self.apertureStops.count)
        case .exposure:
            exposureComp = position(forIndex: index, of: Self.evDetents)
        }
    }

    /// Haptics live here rather than at each call site, so a new navigation
    /// cannot ship without feedback.
    func go(_ next: Screen) {
        guard next != screen else { return }
        Haptics.tap()
        withAnimation(.easeInOut(duration: 0.28)) { screen = next }
    }

    /// Where the splash hands off. First run gets the tour; every run after it
    /// goes straight to the camera.
    func finishSplash() {
        go(UserDefaults.standard.bool(forKey: Pref.onboarded) ? .viewfinder : .onboarding)
    }

    func completeOnboarding() {
        UserDefaults.standard.set(true, forKey: Pref.onboarded)
        go(.viewfinder)
    }

    func enterWaistLevel() -> WaistLevelModel {
        waistLevel = waistLevelModel
        syncCamera()
        return waistLevelModel
    }

    /// A wind or press in progress ends with the screen; the settings stay for the next visit.
    func leaveWaistLevel() {
        waistLevel?.interruptGestures()
        waistLevel = nil
        cameraManager.setPortrait(portrait) { _ in }
        syncCamera()
    }

    // MARK: - Camera

    /// Mirror the UI state onto the render pipeline. Cheap enough to call on
    /// every slider tick — the camera queue picks it up on the next frame.
    func syncCamera() {
        var s = RenderSettings()
        s.filmID = selectedFilm.id
        s.intensity = intensity
        s.ev = evValue
        s.iso = isoValue
        s.shutterDenominator = shutterValue
        s.kelvin = kelvinValue
        s.grain = grainOn
        s.halation = halationOn
        s.vignette = vignetteOn
        s.focusPeaking = focusPeaking
        s.peakingColorName = Pref.string(Pref.peakingColor, default: "Amber")
        s.autoExposure = autoExposure
        s.autoFocus = autoFocus
        s.lensPosition = focus
        s.metering = metering
        s.pointOfInterest = pointOfInterest
        s.zoomFactor = zoom
        s.portrait = portrait
        s.aperture = apertureValue
        if let w = waistLevel { s = w.renderSettings(base: s) }
        cameraManager.apply(s)
        // Every path that changes a setting comes through here, so this is the
        // one place the hardware HUD has to be told the dial moved without it.
        // Both calls are no-ops on a body without the button.
        //
        // The ladders are read here, on the main actor, and handed over — the
        // camera never reaches back for them.
        cameraManager.setCameraControlLadders(hardwareControlLadders())
        cameraManager.refreshCameraControls()
    }

    /// Families in shelf order, derived from the roll so the two cannot disagree.
    static var filmFamilies: [String] {
        var seen: [String] = []
        for preset in FilmPreset.all where !seen.contains(preset.family) {
            seen.append(preset.family)
        }
        return seen
    }

    static func stocks(in family: String) -> [FilmPreset] {
        FilmPreset.all.filter { $0.family == family }
    }

    var familyIndex: Int {
        get { Self.filmFamilies.firstIndex(of: selectedFilm.family) ?? 0 }
        set {
            let families = Self.filmFamilies
            let family = families[min(max(newValue, 0), families.count - 1)]
            guard family != selectedFilm.family else { return }
            // Land on the first stock of the family rather than the nearest
            // index: a family is a shelf, and you take the first thing on it.
            if let first = Self.stocks(in: family).first { selectedFilm = first }
        }
    }

    var stockIndex: Int {
        get {
            let family = Self.stocks(in: selectedFilm.family)
            return family.firstIndex(of: selectedFilm) ?? 0
        }
        set {
            let family = Self.stocks(in: selectedFilm.family)
            guard !family.isEmpty else { return }
            selectedFilm = family[min(max(newValue, 0), family.count - 1)]
        }
    }

    /// Reflects the camera actually in use, set from what the switch reported
    /// rather than assumed — a flip the hardware refused must not leave the button
    /// claiming otherwise.
    @Published private(set) var usingFrontCamera = false

    /// The lens the selector is on, or nil before the camera has reported what it
    /// has. Resolved by id every time so a flip cannot leave a zoom factor from
    /// the other camera's ladder in force.
    var currentLens: CameraManager.Lens? {
        cameraManager.lenses.first { $0.id == lensID } ?? cameraManager.lenses.first
    }

    private var isSensorRAWActive: Bool {
        Pref.string(Pref.captureFormat, default: "RAW + JPEG") != "JPEG Only"
            && Pref.string(Pref.rawCaptureSource, default: "Sensor RAW") == "Sensor RAW"
    }

    private func supportsActiveCaptureMode(_ lens: CameraManager.Lens) -> Bool {
        // This iPhone's Bayer DNG path accepts only the primary wide sensor at
        // native 1x. Apple ProRAW and JPEG keep their full lens ladder.
        !isSensorRAWActive || lens.id == "wide"
    }

    private var sensorRAWAvailableFocalLengths: String {
        let labels = cameraManager.lenses
            .filter { $0.id == "wide" }
            .map(\.label)
        return labels.isEmpty ? "the primary wide camera" : labels.joined(separator: " and ")
    }

    private func showSensorRAWLensMessage() {
        lastSaveMessage = "Sensor RAW is available at \(sensorRAWAvailableFocalLengths). Use JPEG or Apple ProRAW for the other lenses."
        clearMessageSoon()
    }

    func selectLens(_ lens: CameraManager.Lens) {
        guard lens.id != lensID else { return }
        guard supportsActiveCaptureMode(lens) else {
            Haptics.tap()
            showSensorRAWLensMessage()
            return
        }
        Haptics.detent()
        lensID = lens.id
        zoom = Double(lens.zoom)
    }

    /// Pinch. Multiplicative, because zoom is — adding a delta makes the gesture
    /// feel heavy at the wide end and skittish at the long one.
    func pinchZoom(by scale: Double) {
        let range = cameraManager.zoomRange
        var next = min(max(zoom * scale, Double(range.lowerBound)), Double(range.upperBound))
        if isSensorRAWActive {
            let allowed = cameraManager.lenses.filter(supportsActiveCaptureMode)
            if let low = allowed.map(\.zoom).min(), let high = allowed.map(\.zoom).max() {
                let constrained = min(max(next, Double(low)), Double(high))
                if abs(constrained - next) > 0.0001 {
                    showSensorRAWLensMessage()
                }
                next = constrained
            }
        }
        guard abs(next - zoom) > 0.0001 else { return }
        zoom = next

        // The selector follows the pinch to the nearest marked lens, so the two
        // never disagree about what you are looking through.
        if let nearest = cameraManager.lenses.filter(supportsActiveCaptureMode).min(by: {
            abs(Double($0.zoom) - next) < abs(Double($1.zoom) - next)
        }), nearest.id != lensID {
            lensID = nearest.id
        }
    }

    func flipCamera() {
        Haptics.toggle()
        cameraManager.flipCamera { [weak self] position in
            guard let self else { return }
            let front = position == .front
            if front == self.usingFrontCamera {
                self.lastSaveMessage = "No second camera"
                self.clearMessageSoon()
                return
            }
            self.usingFrontCamera = front
            // Both ladders happen to start at an id of "wide" — 1× on the back,
            // the full field on the front — so the selector lands somewhere real
            // whichever camera answered.
            self.lensID = "wide"
            // The front camera cannot deliver either DNG or ProRAW. Switching to
            // JPEG prevents a stale rear-camera RAW choice from reaching the
            // capture path while the Pro sheet also disables those choices.
            if front, Pref.string(Pref.captureFormat, default: "RAW + JPEG") != "JPEG Only" {
                UserDefaults.standard.set("JPEG Only", forKey: Pref.captureFormat)
                self.lastSaveMessage = "Selfie camera uses JPEG. RAW and Apple ProRAW require a rear camera."
                self.clearMessageSoon()
            }
            self.syncCamera()
        }
    }

    /// Take a full-resolution frame off the sensor, save it, and stay on the
    /// viewfinder so the next shot needs only the shutter.
    ///
    /// The saved photo comes from `AVCapturePhotoOutput`, not from the preview
    /// stream. The preview is 2MP and only ever a viewfinder — saving it was what
    /// made every file 250KB.
    /// `rotationDegrees` is the physical device rotation at the moment the
    /// shutter was pressed — the same value already driving the on-screen
    /// dial/control rotation — so a photo taken with the phone turned
    /// sideways is rotated upright before it is saved.
    @discardableResult
    func capture(rotationDegrees: Double = 0) -> Bool {
        guard cameraManager.status.isLive else {
            lastSaveMessage = "No frame yet — camera still starting"
            clearMessageSoon()
            return false
        }

        let format = Pref.string(Pref.captureFormat, default: "RAW + JPEG")
        let rawCaptureSource = Pref.string(Pref.rawCaptureSource, default: "Sensor RAW")
        let resolution = Pref.string(Pref.captureResolution, default: "Full")
        let wantsRAW = format != "JPEG Only"
        let wantsProcessed = format != "RAW Only"

        guard !self.usingFrontCamera || !wantsRAW else {
            lastSaveMessage = "RAW and Apple ProRAW are unavailable on the selfie camera. Select JPEG Only."
            clearMessageSoon()
            return false
        }

        if isSensorRAWActive,
           let lens = currentLens,
           !supportsActiveCaptureMode(lens) {
            showSensorRAWLensMessage()
            return false
        }

        captureTick &+= 1
        if wantsRAW { beginRAWProgress() }

        cameraManager.captureStill(
            wantsRAW: wantsRAW,
            wantsProcessed: wantsProcessed,
            targetMegapixels: Pref.megapixels(resolution),
            rawCaptureSource: CameraManager.RawCaptureSource(rawValue: rawCaptureSource) ?? .sensor,
            captureLensID: lensID,
            captureZoomFactor: 1,
            rotationDegrees: rotationDegrees
        ) { [weak self] still in
            self?.store(still, requestedFormat: format, rotationDegrees: rotationDegrees)
        }
        return true
    }

    /// Writes one finished capture to the roll, to Apple Photos, and to the DNG
    /// folder, then reports what actually landed.
    ///
    /// Confirms as soon as the frame is in the roll rather than waiting on the
    /// library. Encoding and the Photos write take a moment and the shutter should
    /// not be held hostage to either; only a failure revises the message.
    private func store(_ still: CameraManager.CapturedStill, requestedFormat: String, rotationDegrees: Double) {
        if still.rawUnavailable && requestedFormat != "JPEG Only" {
            lastSaveMessage = "Selected RAW source is unavailable on this active camera; no processed substitute was saved"
            clearMessageSoon()
            finishRAWProgress()
            return
        }
        guard still.raw != nil || still.image != nil else {
            lastSaveMessage = "Capture failed"
            clearMessageSoon()
            finishRAWProgress()
            return
        }

        let quality = Pref.compressionQuality(Pref.string(Pref.jpegQuality, default: "Maximum"))
        proRAW = still.raw != nil
        let exportsProcessedImage = requestedFormat != "RAW Only"

        // The capture output already has the hardware-derived orientation. Keep
        // the full sensor frame for the master export: the viewfinder aspect is a
        // framing guide, not permission to discard camera pixels.
        //
        // A preview frame is never a valid export fallback. It is intentionally
        // 2MP, so using it here is exactly how a full-quality capture became a
        // visibly soft photo in Apple Photos.
        let full = still.image

        if let full {
            capturedImage = full
            // The roll is a contact sheet and holds a display-sized copy. The
            // master lives in Apple Photos. Keeping 48MP frames in the photos
            // array is what exhausted memory and emptied the roll.
            // A Waist Level frame is filed as its roll, not as Top Plate's dials.
            let w = waistLevel
            savedPhotoID = gallery.addPhoto(
                PhotoGallery.downscaled(full, maxEdge: PhotoGallery.inMemoryEdge),
                filmID: w?.roll.stockID ?? selectedFilm.id,
                iso: w?.roll.iso ?? isoValue,
                shutterDenominator: w?.shutterDenominator ?? shutterValue
            )
        }
        let frame = full

        // No confirmation banner. The shutter's sound and haptic already say the
        // frame was taken, and the thumbnail updating says where it went — a
        // caption naming the file format was reporting plumbing, not news.
        // Failures still speak up, below.
        let mirrorEnabled = UserDefaults.standard.object(forKey: Pref.mirrorToPhotos) as? Bool ?? true

        let filename = savedPhotoID.map(PhotoGallery.filename(for:))

        exportQueue.async { [weak self] in
            guard let self else { return }
            guard mirrorEnabled else {
                self.finishRAWProgress()
                return
            }

            // A full-resolution encode is far too slow for the main queue; running
            // it there froze the whole viewfinder for the duration.
            //
            // The DNG no longer goes to a folder of its own either — it rides with
            // the JPEG into Photos, so a frame exists once on the phone rather than
            // three times.
            // RAW Only writes the untouched DNG. A RAW request is never silently
            // replaced with a processed image; the caller has already rejected an
            // unavailable RAW source above.
            let jpeg = exportsProcessedImage ? frame?.jpegData(compressionQuality: quality) : nil
            guard jpeg != nil || still.raw != nil else {
                Task { @MainActor in
                    self.lastSaveMessage = "Full-resolution capture could not be encoded"
                    self.clearMessageSoon()
                    self.finishRAWProgress()
                }
                return
            }
            PhotoExporter.saveCapture(jpeg: jpeg, dng: still.raw, filename: filename) { ok, problem in
                Task { @MainActor in
                    if !ok {
                        self.lastSaveMessage = problem ?? "Could not save to Photos"
                        self.clearMessageSoon()
                    }
                    self.finishRAWProgress()
                }
            }
        }
    }

    private func beginRAWProgress() {
        rawProgressTimer?.invalidate()
        rawCaptureProgress = 0.08
        rawCaptureInProgress = true
        rawProgressTimer = Timer.scheduledTimer(withTimeInterval: 0.16, repeats: true) { [weak self] _ in
            guard let self else { return }
            self.rawCaptureProgress = min(0.92, self.rawCaptureProgress + 0.045)
        }
    }

    private func finishRAWProgress() {
        guard Thread.isMainThread else {
            DispatchQueue.main.async { [weak self] in self?.finishRAWProgress() }
            return
        }
        rawProgressTimer?.invalidate()
        rawProgressTimer = nil
        rawCaptureProgress = 1
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.28) { [weak self] in
            self?.rawCaptureInProgress = false
            self?.rawCaptureProgress = 0
        }
    }

    /// Writes to the roll, mirrors to Apple Photos when enabled, and saves RAW backup.
    private func keep(_ image: UIImage) {
        savedPhotoID = gallery.addPhoto(
            image,
            filmID: selectedFilm.id,
            iso: isoValue,
            shutterDenominator: shutterValue
        )

        // Save high-quality RAW (HEIF) backup
        PhotoExporter.saveAsRAW(image) { _, _ in }

        let mirrorEnabled = UserDefaults.standard.object(forKey: Pref.mirrorToPhotos) as? Bool ?? true
        guard mirrorEnabled else { return }

        PhotoExporter.saveToPhotos(image) { [weak self] ok, problem in
            Task { @MainActor in
                guard let self else { return }
                if ok {
                    self.lastSaveMessage = "✓ Saved to Photos"
                } else {
                    self.lastSaveMessage = problem ?? "Could not save to Photos"
                }
                self.clearMessageSoon()
            }
        }
    }

    /// One-off mirror for a frame taken while the setting was off.
    func mirrorCaptureToPhotos() {
        guard let image = capturedImage else { return }
        PhotoExporter.saveToPhotos(image) { [weak self] ok, problem in
            Task { @MainActor in
                guard let self else { return }
                self.lastSaveMessage = ok ? "Saved to Apple Photos" : (problem ?? "Could not save")
                self.clearMessageSoon()
            }
        }
    }

    /// Undoes the automatic save when the user rejects the frame in Review.
    func deleteCapture() {
        if let id = savedPhotoID { gallery.deletePhoto(id) }
        savedPhotoID = nil
        capturedImage = nil
        go(.viewfinder)
    }

    // MARK: - Reset, undo, redo

    /// Everything a reset touches, so it can be put back exactly.
    struct ControlSnapshot: Equatable {
        var filmID: String
        var intensity: Double
        var grain: Bool
        var halation: Bool
        var vignette: Bool
        var shutter: Double
        var iso: Double
        var whiteBalance: Double
        var exposureComp: Double
        /// Aperture was absent from this snapshot, which made it invisible to
        /// everything that travels through one: reset left it where it was,
        /// undo and redo stepped over it, and the "already at the default"
        /// guard could not see it had been moved.
        var aperture: Double
        var focusPeaking: Bool
        var autoExposure: Bool
        var autoFocus: Bool
        var focus: Double
        var metering: String
    }

    static let defaultControls = ControlSnapshot(
        filmID: "neutral", intensity: 0.8,
        grain: false, halation: false, vignette: false,
        shutter: 0.36, iso: 0.50, whiteBalance: 0.64, exposureComp: 0.5,
        // f/2.8 — the third stop, expressed the way every other position here
        // is, as the centre of its slice of the ladder.
        aperture: 2.5 / 8,
        focusPeaking: true, autoExposure: true,
        autoFocus: true, focus: 1.0, metering: "MATRIX"
    )

    private var undoStack: [ControlSnapshot] = []
    private var redoStack: [ControlSnapshot] = []
    @Published private(set) var canUndo = false
    @Published private(set) var canRedo = false

    /// Frames already shot on each stock, printed in the film knob's rebate.
    var frameCounts: [String: Int] {
        Dictionary(grouping: gallery.photos, by: \.filmID).mapValues(\.count)
    }

    var controls: ControlSnapshot {
        ControlSnapshot(
            filmID: selectedFilm.id, intensity: intensity,
            grain: grainOn, halation: halationOn, vignette: vignetteOn,
            shutter: shutter, iso: iso, whiteBalance: whiteBalance,
            exposureComp: exposureComp, aperture: aperture,
            focusPeaking: focusPeaking,
            autoExposure: autoExposure,
            autoFocus: autoFocus, focus: focus, metering: metering
        )
    }

    func apply(_ snapshot: ControlSnapshot) {
        if let film = FilmPreset.all.first(where: { $0.id == snapshot.filmID }) {
            selectedFilm = film
        }
        intensity = snapshot.intensity
        grainOn = snapshot.grain
        halationOn = snapshot.halation
        vignetteOn = snapshot.vignette
        shutter = snapshot.shutter
        iso = snapshot.iso
        whiteBalance = snapshot.whiteBalance
        exposureComp = snapshot.exposureComp
        aperture = snapshot.aperture
        focusPeaking = snapshot.focusPeaking
        autoExposure = snapshot.autoExposure
        autoFocus = snapshot.autoFocus
        focus = snapshot.focus
        metering = snapshot.metering
    }

    /// Back to the shipped settings. Recoverable — the previous state goes on the
    /// undo stack, so a mistaken reset costs one tap.
    func resetControls() {
        guard controls != Self.defaultControls else {
            lastSaveMessage = "Already at the default"
            clearMessageSoon()
            return
        }
        undoStack.append(controls)
        redoStack.removeAll()
        apply(Self.defaultControls)
        refreshHistory()
        lastSaveMessage = "Controls reset"
        clearMessageSoon()
    }

    func undoControls() {
        guard let previous = undoStack.popLast() else { return }
        redoStack.append(controls)
        apply(previous)
        refreshHistory()
    }

    func redoControls() {
        guard let next = redoStack.popLast() else { return }
        undoStack.append(controls)
        apply(next)
        refreshHistory()
    }

    private func refreshHistory() {
        canUndo = !undoStack.isEmpty
        canRedo = !redoStack.isEmpty
    }

    /// Leaving pro mode hands the camera back to itself. A manual shutter left
    /// running behind a control that is no longer on screen is a camera
    /// misbehaving for reasons the user cannot see or undo.
    func returnToAuto() {
        autoExposure = true
        autoFocus = true
        metering = "MATRIX"
        exposureComp = 0.5
        pointOfInterest = CGPoint(x: 0.5, y: 0.5)
    }

    /// Put the look back to the shipped default without touching exposure.
    func resetLook() {
        selectedFilm = FilmPreset.all[0]
        intensity = 0.8
        grainOn = false
        halationOn = false
        vignetteOn = false
        lastSaveMessage = "Look reset"
        clearMessageSoon()
    }

    /// Keeps what the shutter already saved and returns to shooting.
    func keepCapture() {
        savedPhotoID = nil
        capturedImage = nil
        go(.viewfinder)
    }

    /// Used by the Edit screen, which writes a new frame rather than replacing one.
    func saveCapturedPhoto() {
        guard let image = capturedImage else { return }
        keep(image)
        lastSaveMessage = "Saved to Library"
        clearMessageSoon()
    }

    func clearMessageSoon() {
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 2_000_000_000)
            lastSaveMessage = nil
        }
    }

    /// Moves any previously chosen control style onto Top Plate, once.
    ///
    /// Top Plate is the camera now and the Controls picker is hidden, so a
    /// device still holding "Film Label" or "Classic" would open on a style it
    /// can no longer change — the setting that used to change it is gone. This
    /// is not a default: a default only applies where nothing was ever stored,
    /// and these devices stored something.
    ///
    /// Guarded by its own marker rather than by comparing values, so putting
    /// the picker back does not mean fighting a migration that re-pins the
    /// choice on every launch.
    static func pinViewfinderControlsToTopPlate() {
        let defaults = UserDefaults.standard
        guard !defaults.bool(forKey: Pref.viewfinderControlsPinned) else { return }
        defaults.set("Top Plate", forKey: Pref.viewfinderControls)
        defaults.set(true, forKey: Pref.viewfinderControlsPinned)
    }

    init() {
        Self.pinViewfinderControlsToTopPlate()

        // Adopt whatever the camera restored from the last session so the HUD
        // and the pipeline do not disagree on launch.
        // shortcut: if the last session ended in Waist Level this adopts its roll's
        // film/ISO/kelvin into Top Plate; goes away when Top Plate does (roadmap phase 6).
        let restored = cameraManager.currentSettings
        if let film = FilmPreset.all.first(where: { $0.id == restored.filmID }) {
            selectedFilm = film
        }
        if let index = Self.isoStops.firstIndex(of: restored.iso) {
            iso = (Double(index) + 0.5) / Double(Self.isoStops.count)
        }
        if let index = Self.shutterStops.firstIndex(of: restored.shutterDenominator) {
            shutter = (Double(index) + 0.5) / Double(Self.shutterStops.count)
        }
        if let index = Self.whiteBalanceStops.firstIndex(where: {
            abs(Double($0) - restored.kelvin) < 1
        }) {
            whiteBalance = (Double(index) + 0.5) / Double(Self.whiteBalanceStops.count)
        }
        // The wide lens is not at factor 1 on a virtual device, so the camera has
        // to say where it is before the app can start there.
        cameraManager.onLensesReady = { [weak self] wide in
            guard let self, !self.hasAdoptedWideZoom else { return }
            self.hasAdoptedWideZoom = true
            self.zoom = Double(wide)
        }

        // The hardware Camera Control, on the bodies that have one.
        //
        // Pushed across as a value, never left as a callback the camera can
        // pull on. AppState is @MainActor and the session configures on a
        // background queue; letting that queue ask the app what an f-stop is
        // is a cross-actor read, and Swift traps it at runtime — the app died
        // on launch with SIGTRAP the moment the session came up.
        //
        // The ladders are the same arrays the dials index, and the changes come
        // back through the same index setters, so the button and the dial
        // cannot come to different conclusions about what a stop is.
        cameraManager.setCameraControlLadders(hardwareControlLadders())
        cameraManager.onCameraControlChange = { [weak self] dial, index in
            self?.applyHardwareControl(dial, index: index)
        }

        // A persisted manual exposure must not outlive the controls that set it.
        if !proMode { returnToAuto() }
        syncCamera()

        // Initialize defaults for settings that should be on by default
        if UserDefaults.standard.object(forKey: Pref.mirrorToPhotos) == nil {
            UserDefaults.standard.set(true, forKey: Pref.mirrorToPhotos)
        }

        #if DEBUG
        // Lets `simctl launch` open straight onto a screen for visual checks:
        //   SIMCTL_CHILD_LAT_SCREEN=viewfinder xcrun simctl launch <udid> com.latitude.cam
        if let name = ProcessInfo.processInfo.environment["LAT_SCREEN"] {
            let routes: [String: Screen] = [
                "splash": .splash, "onboarding": .onboarding, "login": .login,
                "viewfinder": .viewfinder, "filmsim": .filmSim, "library": .library,
                "edit": .edit, "review": .review, "settings": .settings,
                "waistlevel": .waistLevel
            ]
            if let target = routes[name.lowercased()] { screen = target }
            proSheetOpen = ProcessInfo.processInfo.environment["LAT_SHEET"] == "pro"
            exportSheetOpen = ProcessInfo.processInfo.environment["LAT_SHEET"] == "export"
        }
        if let style = ProcessInfo.processInfo.environment["LAT_STYLE"] {
            UserDefaults.standard.set(style, forKey: Pref.cameraStyle)
        }
        #endif
    }
}
