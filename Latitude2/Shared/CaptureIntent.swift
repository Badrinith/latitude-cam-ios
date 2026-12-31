import AppIntents
import Foundation

/// Opens Film-Prograph's camera from the Lock Screen, Control Center or the Action button: the app itself, or on a locked phone the
/// locked camera. In the app and in both extensions, as iOS asks.
struct CaptureIntent: CameraCaptureIntent {
    /// What the locked camera cannot read for itself: iOS keeps it from the app's settings and files.
    struct AppContext: Codable, Sendable {
        var film: String, places: Bool
        var controls: [String]?         // the Camera Control's, by `LockedControl` name; nil from an app before 2.1.1
    }
    static let title: LocalizedStringResource = "Open Film-Prograph"
    static let description = IntentDescription("Take photographs with Film-Prograph.")
    /// Sent each time iOS runs this. With the locked camera already up, it is a press of the Camera Control that iOS took for "open".
    static let asked = Notification.Name("com.latitude.cam.two.asked")
    @MainActor func perform() async throws -> some IntentResult {
        NotificationCenter.default.post(name: Self.asked, object: nil)
        return .result()
    }
}

/// What a slide on the Camera Control can change on a locked phone, by the names Settings keeps (ButtonControl). Not the one used last:
/// the locked camera does not know it.
enum LockedControl: String, CaseIterable {
    case zoom, exposure, film, shutter, aperture, iso, focus, white, tint

    static func chosen(_ names: [String]?) -> [LockedControl] { names?.compactMap(LockedControl.init) ?? [.zoom, .exposure, .film] }
    /// Set by hand, which iOS allows on a single lens only, not on a set of them.
    var isManual: Bool { ![.zoom, .exposure, .film].contains(self) }
}

/// The name of a photograph taken on a locked phone: its time in milliseconds, and the film if one was chosen there.
enum LockedShot {
    static func name(at: Date, film: String?) -> String { "\(Int(at.timeIntervalSince1970 * 1000))" + (film.map { "_" + $0 } ?? "") + ".heic" }
    static func read(_ file: URL) -> (at: Date?, film: String?) {
        let parts = file.deletingPathExtension().lastPathComponent.split(separator: "_", maxSplits: 1)
        return (parts.first.flatMap { Double($0) }.map { Date(timeIntervalSince1970: $0 / 1000) }, parts.count > 1 ? String(parts[1]) : nil)
    }
}
