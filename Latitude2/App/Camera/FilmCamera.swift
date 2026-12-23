import AVFoundation
import LatitudeKit

/// A camera that can film: frames in a 16:9 shape at a steady rate, and sound.
@MainActor protocol FilmCamera: AnyObject {
    /// Frames for video at `rate` a second, 4K where the camera has it; nil is back to photographs.
    func film(at rate: Int?)
    /// The microphone may be used; asks the first time.
    func askForSound() async -> Bool
    /// What the camera sets by itself stays as it is; what is set by hand can still be turned.
    func hold(_ on: Bool)
    /// A clip is being filmed: the frames keep their way up, and the camera stays the same one.
    func roll(_ on: Bool)
    /// How the frames must be turned, clockwise, to be level as the phone is held, and whether they come mirrored.
    var levelling: (turn: CGFloat, mirrored: Bool) { get }
    /// Sound as it is heard, with each channel's level in dB (0 is the loudest). Called off the main thread.
    var onSound: (@Sendable (CMSampleBuffer, [Float]) -> Void)? { get set }
}

/// One of a camera's formats, as far as choosing one for video goes.
struct VideoFormat: Equatable {
    var width: Int, height: Int, slowest: Double, fastest: Double, field: Double
    /// 8-bit 4:2:0, full range: what the viewfinder's frames are made from without a detour through HDR.
    var isPlain: Bool

    static let rates = [24, 25, 30, 60]

    /// 4K, else the largest under it; of those the one made for the lowest rates, which reads the most of the sensor; then the widest view.
    static func best(of all: [VideoFormat], rate: Int) -> Int? {
        all.indices.filter { i in
            let f = all[i]
            return f.isPlain && f.width * 9 == f.height * 16 && f.height <= 2160 && f.slowest <= Double(rate) && Double(rate) <= f.fastest
        }
        .max { a, b in (all[a].height, -all[a].fastest, all[a].field) < (all[b].height, -all[b].fastest, all[b].field) }
    }
}

extension ExposureCommand {
    /// The same with what is left to the camera kept as it is now; nil when all of it is.
    var held: ExposureCommand? {
        guard case let .manual(shutter, iso, aperture) = self else { return nil }
        func hold(_ s: ExposureSetting) -> ExposureSetting { s == .automatic ? .held : s }
        return .manual(shutter: hold(shutter), iso: hold(iso), aperture: hold(aperture))
    }
}
