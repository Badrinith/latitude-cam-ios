import Foundation
import LatitudeKit

enum StillSize: Sendable, Equatable { case sensor12, proRAW48 }
struct StillAbilities: Sendable, Equatable { var sensorRAW: Bool; var proRAW: Bool }

/// What one shot produced. The files are temporary and owned by the caller from now on.
struct CapturedStill: Sendable {
    var layer: Layer                  // .sensorRAW, .proRAW or .processed
    var file: URL
    var metadata: CaptureMetadata
}

/// Messages are plain sentences: the status pill shows them as "NOT SAVED · <message>".
enum StillError: Error, Equatable { case notReady, interrupted(String), failed(String) }

@MainActor protocol StillCamera: AnyObject {
    var stillAbilities: StillAbilities { get }
    /// The RAW asked for where the camera has it, otherwise its processed photograph. A second call waits for the first.
    func capture(_ size: StillSize) async throws -> CapturedStill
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

/// Runs captures one at a time, in call order: each waits for the one before it, whether that one succeeded or not.
@MainActor final class OneShotAtATime {
    private var last: Task<Void, Never>?

    func run<T: Sendable>(_ work: @escaping @MainActor () async throws -> T) async throws -> T {
        let previous = last
        let task = Task { @MainActor in
            await previous?.value
            return try await work()
        }
        last = Task { _ = try? await task.value }
        return try await task.value
    }
}
