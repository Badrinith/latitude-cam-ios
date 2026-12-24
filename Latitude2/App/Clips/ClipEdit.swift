import AVFoundation
import CoreImage

/// What is done to a clip, over what was filmed. Kept in Photos with the clip, so any of it can be changed or taken back later.
struct ClipEdit: Codable, Equatable, Sendable {
    static let version = "1"

    /// Seconds of the clip as filmed; no end is its own.
    var start = 0.0, end: Double?
    var speed = 1.0
    /// 0 silent, 1 as recorded; the fades in seconds of the finished clip.
    var volume = 1.0, fadeIn = 0.0, fadeOut = 0.0
    /// In stops; the rest −1...1.
    var exposure = 0.0, contrast = 0.0, highlights = 0.0, shadows = 0.0
    var warmth = 0.0, tint = 0.0, saturation = 0.0
    /// Quarter turns clockwise.
    var turns = 0, mirrored = false
    var shape = Shape.whole
    /// How far in, and where to: −1...1 of what is left to go, right and up.
    var zoom = 1.0, across = 0.0, up = 0.0

    enum Shape: String, Codable, CaseIterable, Sendable {
        case whole, cinema, wide, square, portrait, tall
        /// Width over height; nil is the clip's own.
        var ratio: Double? {
            switch self { case .whole: nil; case .cinema: 2.39; case .wide: 16.0 / 9; case .square: 1; case .portrait: 0.8; case .tall: 9.0 / 16 }
        }
        var name: String {
            switch self { case .whole: "Whole"; case .cinema: "2.39:1"; case .wide: "16:9"; case .square: "1:1"; case .portrait: "4:5"; case .tall: "9:16" }
        }
    }
    static let speeds = [0.25, 0.5, 1, 2, 4], least = 0.3

    /// What is kept of a clip `length` seconds long: never less than `least`, never past an end.
    func kept(of length: Double) -> ClosedRange<Double> {
        let low = min(max(start, 0), max(0, length - Self.least)), high = min(max(end ?? length, low + Self.least), max(length, low))
        return low...max(low, high)
    }
    /// Seconds of the finished clip.
    func seconds(of length: Double) -> Double { let k = kept(of: length); return (k.upperBound - k.lowerBound) / speed }

    /// The picture is as filmed.
    var keepsPicture: Bool { keepsColour && turns % 4 == 0 && !mirrored && shape == .whole && zoom == 1 }
    private var keepsColour: Bool { [exposure, contrast, highlights, shadows, warmth, tint, saturation].allSatisfy { $0 == 0 } }
    var keepsSound: Bool { volume == 1 && fadeIn == 0 && fadeOut == 0 }
    /// The same framing with the colours as filmed, for a look at before.
    var framing: ClipEdit { var e = ClipEdit(); e.turns = turns; e.mirrored = mirrored; e.shape = shape; e.zoom = zoom; e.across = across; e.up = up; return e }

    // MARK: The picture

    /// The finished picture's size: even, as the encoder wants.
    func size(of filmed: CGSize) -> CGSize {
        let c = window(in: filmed, zoom: 1).size
        return CGSize(width: max(2, (c.width / 2).rounded() * 2), height: max(2, (c.height / 2).rounded() * 2))
    }
    private func turned(_ s: CGSize) -> CGSize { turns % 2 == 0 ? s : CGSize(width: s.height, height: s.width) }
    /// The part of the turned picture that is kept, y up.
    private func window(in filmed: CGSize, zoom: Double) -> CGRect {
        let s = turned(filmed), r = shape.ratio ?? s.width / s.height
        let w = min(s.width, s.height * r) / zoom, h = w / r
        return CGRect(x: (s.width - w) / 2 * (1 + across), y: (s.height - h) / 2 * (1 + up), width: w, height: h)
    }

    /// Left to right as it is on screen: the picture is mirrored before it is turned, so the turn and the window go the other way.
    mutating func mirror() { mirrored.toggle(); turns = (4 - turns % 4) % 4; across = -across }

    func apply(to image: CIImage) -> CIImage {
        let filmed = image.extent.size
        var out = keepsColour ? image : colour(image)
        guard !keepsPicture else { return out }
        // About the middle: mirrored, then turned; then the window brought to the corner at the finished size.
        var t = CGAffineTransform(translationX: -image.extent.midX, y: -image.extent.midY)
        if mirrored { t = t.concatenating(CGAffineTransform(scaleX: -1, y: 1)) }
        t = t.concatenating(CGAffineTransform(rotationAngle: -.pi / 2 * CGFloat(turns % 4)))
        let s = turned(filmed), w = window(in: filmed, zoom: max(1, zoom)), size = size(of: filmed)
        t = t.concatenating(CGAffineTransform(translationX: s.width / 2 - w.minX, y: s.height / 2 - w.minY))
        t = t.concatenating(CGAffineTransform(scaleX: size.width / w.width, y: size.height / w.height))
        out = out.clampedToExtent().transformed(by: t, highQualityDownsample: false)
        return out.cropped(to: CGRect(origin: .zero, size: size))
    }

    private func colour(_ image: CIImage) -> CIImage {
        var out = image
        if exposure != 0 { out = out.applyingFilter("CIExposureAdjust", parameters: [kCIInputEVKey: exposure]) }
        if warmth != 0 || tint != 0 {
            // The light it is taken to have been in: bluer light than it was makes a warmer picture.
            out = out.applyingFilter("CITemperatureAndTint", parameters: ["inputNeutral": CIVector(x: 6500 + 2500 * warmth, y: 60 * tint), "inputTargetNeutral": CIVector(x: 6500, y: 0)])
        }
        if contrast != 0 || highlights != 0 || shadows != 0 {
            let low = 0.25 - 0.09 * contrast + 0.1 * shadows, high = 0.75 + 0.09 * contrast + 0.1 * highlights
            // The filter works on tones as the eye sees them by itself: converting first would move the middle.
            out = out.applyingFilter("CIToneCurve", parameters: ["inputPoint0": CIVector(x: 0, y: 0), "inputPoint1": CIVector(x: 0.25, y: low), "inputPoint2": CIVector(x: 0.5, y: 0.5),
                                                            "inputPoint3": CIVector(x: 0.75, y: high), "inputPoint4": CIVector(x: 1, y: 1)])
        }
        if saturation != 0 { out = out.applyingFilter("CIColorControls", parameters: [kCIInputSaturationKey: 1 + saturation]) }
        return out.cropped(to: image.extent)
    }

    // MARK: The sound

    /// The volume and its fades, over `range` of the timeline it plays on; nil leaves the sound as it is.
    func mix(_ track: AVAssetTrack?, over range: ClosedRange<Double>, rate: Double) -> AVAudioMix? {
        guard let track, !keepsSound else { return nil }
        let p = AVMutableAudioMixInputParameters(track: track), v = Float(volume), long = range.upperBound - range.lowerBound
        func at(_ s: Double) -> CMTime { CMTime(seconds: s, preferredTimescale: 600) }
        // The fades never cross: each has at most half the clip.
        let rise = min(fadeIn * rate, long / 2), fall = min(fadeOut * rate, long / 2)
        p.setVolume(v, at: .zero)
        if rise > 0 { p.setVolumeRamp(fromStartVolume: 0, toEndVolume: v, timeRange: CMTimeRange(start: at(range.lowerBound), end: at(range.lowerBound + rise))) }
        if fall > 0 { p.setVolumeRamp(fromStartVolume: v, toEndVolume: 0, timeRange: CMTimeRange(start: at(range.upperBound - fall), end: at(range.upperBound))) }
        let mix = AVMutableAudioMix()
        mix.inputParameters = [p]
        return mix
    }
}

/// A clip as filmed, opened for editing, and the making of the finished one.
struct ClipSource: @unchecked Sendable {       // an asset is only read, which AVFoundation allows from any thread
    let asset: AVAsset, seconds: Double, size: CGSize, rate: Double
    /// How the track's frames stand in the finished picture.
    let stands: CGImagePropertyOrientation
    let kind: ClipKind

    @MainActor init(_ asset: AVAsset) async throws {
        guard let track = try await asset.loadTracks(withMediaType: .video).first else { throw CocoaError(.fileReadCorruptFile) }
        let (natural, turn, rate, formats) = try await track.load(.naturalSize, .preferredTransform, .nominalFrameRate, .formatDescriptions)
        kind = formats.first.map(ClipKind.init) ?? .hevc
        self.asset = asset; seconds = try await asset.load(.duration).seconds
        size = CGRect(origin: .zero, size: natural).applying(turn).size
        stands = turn.b > 0.5 ? .right : turn.b < -0.5 ? .left : turn.a < 0 ? .down : .up
        self.rate = max(1, Double(rate).rounded())
    }

    /// `asset`'s frames drawn through the edit, for writing.
    private func pictures(of asset: AVAsset, through edit: ClipEdit) async throws -> AVVideoComposition {
        let c = try await AVVideoComposition(applyingFiltersTo: asset) { AVCIImageFilteringResult(resultImage: edit.apply(to: $0.sourceImage)) }
        // Coloured as it was filmed (FilmRecorder). No track gives the timing, so the frame rate stays whatever the speed.
        return AVVideoComposition(configuration: .init(colorPrimaries: AVVideoColorPrimaries_P3_D65, colorTransferFunction: AVVideoTransferFunction_IEC_sRGB, colorYCbCrMatrix: AVVideoYCbCrMatrix_ITU_R_709_2,
                                                       customVideoCompositorClass: c.customVideoCompositorClass, frameDuration: CMTime(value: 1, timescale: CMTimeScale(rate)), instructions: c.instructions,
                                                       renderSize: edit.size(of: size), sourceTrackIDForFrameTiming: kCMPersistentTrackID_Invalid))
    }

    /// Writes the finished clip to `file`; `progress` runs 0...1.
    func write(_ edit: ClipEdit, to file: URL, progress: @escaping @MainActor (Double) -> Void) async throws {
        let kept = edit.kept(of: seconds), made = AVMutableComposition()
        func at(_ s: Double) -> CMTime { CMTime(seconds: s, preferredTimescale: 60_000) }
        let range = CMTimeRange(start: at(kept.lowerBound), end: at(kept.upperBound))
        for kind in [AVMediaType.video, .audio] {
            guard let from = try await asset.loadTracks(withMediaType: kind).first else { continue }
            guard let to = made.addMutableTrack(withMediaType: kind, preferredTrackID: kCMPersistentTrackID_Invalid) else { throw CocoaError(.fileWriteUnknown) }
            // A sound track may stop a moment before the picture.
            try to.insertTimeRange(range.intersection(try await from.load(.timeRange)), of: from, at: .zero)
            if kind == .video { to.preferredTransform = try await from.load(.preferredTransform) }
        }
        let long = edit.seconds(of: seconds)
        if edit.speed != 1 { made.scaleTimeRange(CMTimeRange(start: .zero, duration: range.duration), toDuration: at(long)) }

        // Only shortened: the frames are copied as they are, with nothing lost.
        let plain = edit.keepsPicture && edit.keepsSound && edit.speed == 1
        guard let session = AVAssetExportSession(asset: made, presetName: plain ? AVAssetExportPresetPassthrough : kind.isProRes ? AVAssetExportPresetAppleProRes422LPCM : AVAssetExportPresetHEVCHighestQuality) else { throw CocoaError(.fileWriteUnknown) }
        if !edit.keepsPicture || edit.speed != 1 { session.videoComposition = try await pictures(of: made, through: edit) }
        session.audioMix = edit.mix(try await made.loadTracks(withMediaType: .audio).first, over: 0...long, rate: 1)
        session.audioTimePitchAlgorithm = .spectral
        if edit.speed != 1 { session.timeRange = CMTimeRange(start: .zero, duration: at(long)) }      // stretched sound runs on past the last picture
        session.metadata = try await asset.load(.metadata)
        nonisolated(unsafe) let writing = session          // its states are made to be read while it exports
        let watch = Task { for await case .exporting(let p) in writing.states(updateInterval: 0.1) { await progress(p.fractionCompleted) } }
        defer { watch.cancel() }
        try? FileManager.default.removeItem(at: file)
        try await session.export(to: file, as: .mov)
    }
}
