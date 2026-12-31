import Foundation
import LatitudeKit

/// The resolution asked for: 12 MP, or the sensor's largest (48 MP on most recent iPhones).
enum StillSize: Sendable, Equatable { case twelve, full }
/// What the camera can keep. `fullMegapixels` is the largest the photo output offers. `depth`: the camera running now delivers depth;
/// `depthCamera`: this phone has a camera that can open the 1× lens with depth. `flash` and `torch`: this lens has the flash (the front camera's is the screen), and a steady light.
struct StillAbilities: Sendable, Equatable { var sensorRAW: Bool; var proRAW: Bool; var fullMegapixels = 12; var depth = false; var depthCamera = false; var flash = false; var torch = false }

/// The files a shot is kept as.
enum StillFormat: String, CaseIterable, Sendable {
    case heif, jpeg, raw, rawJPEG
    var title: String {
        switch self { case .heif: "HEIF"; case .jpeg: "JPEG"; case .raw: "RAW"; case .rawJPEG: "RAW + JPEG" }
    }
}

/// What one shot asks the camera for, worked out from the setting and what this camera has: never a refusal, only a fallback.
struct StillPlan: Equatable, Sendable {
    enum Raw: Equatable, Sendable { case bayer, proRAW }
    enum Codec: Equatable, Sendable { case hevc, jpeg }
    var raw: Raw?
    var processed: Codec?     // nil: the RAW alone
    var full: Bool            // the largest dimensions; never for Bayer RAW, which is always the sensor's 12 MP
    var depth = false         // depth beside the processed photo: never with a RAW, which Apple delivers no depth with, and only at 12 MP

    /// Bayer RAW is 12 MP and only at the sensor's own field (a zoomed Bayer request raises an exception Swift cannot catch);
    /// full resolution RAW is ProRAW. Where the kind asked for is missing the other is taken, and with neither the processed photo.
    static func plan(_ format: StillFormat, _ size: StillSize, abilities a: StillAbilities, hevc: Bool = true, zoomed: Bool = false,
                     depthWanted: Bool = false) -> StillPlan {
        let bayer = a.sensorRAW && !zoomed
        var raw: Raw?
        if format == .raw || format == .rawJPEG {
            raw = size == .full ? (a.proRAW ? .proRAW : bayer ? .bayer : nil) : (bayer ? .bayer : a.proRAW ? .proRAW : nil)
        }
        let processed: Codec? = switch format {
        case .heif: hevc ? .hevc : .jpeg
        case .jpeg, .rawJPEG: .jpeg
        case .raw: raw == nil ? (hevc ? .hevc : .jpeg) : nil
        }
        let full = size == .full && raw != .bayer
        // Depth only at 12 MP: a full-size request with depth can raise an exception Swift cannot catch.
        return StillPlan(raw: raw, processed: processed, full: full, depth: processed != nil && raw == nil && !full && depthWanted && a.depth)
    }

    /// The format this plan really keeps, for the pill and the settings' summary.
    var format: StillFormat {
        switch (raw, processed) {
        case (_?, .jpeg?): .rawJPEG
        case (_?, _): .raw
        case (nil, .jpeg?): .jpeg
        case (nil, _): .heif
        }
    }

    /// The layers the shot's negative keeps.
    var layers: [Layer] {
        [raw.map { $0 == .bayer ? Layer.sensorRAW : .proRAW }, processed.map { _ in Layer.processed }, depth ? .depth : nil].compactMap { $0 }
    }

    /// The setting's footnote where this camera cannot keep what was asked; nil where it can.
    static func note(_ format: StillFormat, _ size: StillSize, abilities a: StillAbilities) -> String? {
        let p = plan(format, size, abilities: a)
        if (format == .raw || format == .rawJPEG) && p.raw == nil {
            return format == .raw ? "This camera has no RAW: the processed HEIF is kept instead."
                                  : "This camera has no RAW: the JPEG alone is kept."
        }
        if p.raw == .bayer && size == .full { return "Full resolution RAW needs ProRAW: RAW is kept at 12 MP." }
        if size == .full && a.fullMegapixels <= 12 { return "This camera's largest is 12 MP." }
        return nil
    }
}

/// What one shot produced: one file per layer (a RAW, the processed photo, or both). The files are temporary and owned by the caller.
struct CapturedStill: Sendable {
    var files: [Layer: URL]           // .sensorRAW or .proRAW, and/or .processed; .depth only when its file was written
    var metadata: CaptureMetadata
}

/// Messages are plain sentences: the status pill shows them as "NOT SAVED · <message>".
enum StillError: Error, Equatable { case notReady, interrupted(String), failed(String) }

@MainActor protocol StillCamera: AnyObject {
    var stillAbilities: StillAbilities { get }
    /// What the format asks for where the camera has it, otherwise its processed photograph. A second call waits for the first.
    func capture(_ size: StillSize, _ format: StillFormat) async throws -> CapturedStill
    /// Whether the next shots want depth (HEIF or JPEG, Settings → Depth on); the camera opens the 1× lens with depth where it can.
    func wantDepth(_ on: Bool)
}

extension StillCamera {
    func wantDepth(_ on: Bool) {}   // a camera without depth has nothing to open
}

extension CameraFeed: StillCamera {}
extension SyntheticFeed: StillCamera {}

enum StillFiles {
    /// A new, unique file in the temporary Captures folder.
    static func make(_ pathExtension: String) throws -> URL {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("Captures", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        return folder.appendingPathComponent(UUID().uuidString).appendingPathExtension(pathExtension)
    }
}
