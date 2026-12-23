import AVFoundation
import Synchronization
import VideoToolbox

/// One clip being written: with the film in it, or in Log the camera's own frames as they came; and its sound. The file is closed off every few seconds as it grows, so a clip cut
/// short by a crash still plays up to there.
// @unchecked: the writer and its inputs are touched only on `queue` after `init`; the pool is thread-safe; the rest is in a Mutex.
final class FilmRecorder: @unchecked Sendable {
    /// `lost`: frames the clip's time has room for that are not in it, wherever they went missing: the camera, the phone or the encoder.
    struct Clip: Sendable, Equatable { var file: URL, seconds: Double, lost: Int }
    enum Failure: Error { case couldNotStart(String), empty, stopped(String) }

    /// Generous for HEVC, as grain is detail that a tighter rate would smear: about 50 Mb a second for 4K at 30. Log gets twice that, as
    /// colouring brings out what was squeezed. ProRes 422 HQ sets its own: Apple's figure is 884 Mb a second for 4K at 30.
    static func bitsPerSecond(_ size: CGSize, rate: Int, kind: ClipKind = .hevc) -> Double {
        size.width * size.height * Double(rate) * (kind.isProRes ? 3.56 : kind.isLog ? 0.4 : 0.2)
    }

    let file: URL
    let kind: ClipKind
    let grain: Double                        // the film's own, which the viewfinder leaves out
    private let writer: AVAssetWriter, picture: AVAssetWriterInput, sound: AVAssetWriterInput?
    private let adaptor: AVAssetWriterInputPixelBufferAdaptor, pool: CVPixelBufferPool?
    private let frame: CMTime
    private let queue = DispatchQueue(label: "Latitude2.recorder", qos: .userInitiated)
    private var first: CMTime?, last = CMTime.invalid, written = 0, over = false
    private var waiting: [(buffer: CVPixelBuffer, time: CMTime)] = []     // drawn while the encoder paused; never more than `most`
    private var early: [CMSampleBuffer] = []     // sound comes ahead of its picture: kept until the first frame says where the clip starts
    private let failed = Mutex(false)

    private static let most = 8

    /// `turn`: degrees clockwise the frames must be turned to be level; `mirrored`: they come mirrored, as the front camera's do.
    init(to file: URL, size: CGSize, rate: Int, kind: ClipKind = .hevc, turn: CGFloat = 0, mirrored: Bool = false, hasSound: Bool, grain: Double = 0, place: String? = nil) throws {
        self.file = file; self.kind = kind; self.grain = grain
        frame = CMTime(value: 1, timescale: CMTimeScale(rate))
        writer = try AVAssetWriter(outputURL: file, fileType: .mov)
        writer.movieFragmentInterval = CMTime(value: 5, timescale: 1)
        if let place {
            let item = AVMutableMetadataItem()
            item.identifier = .quickTimeMetadataLocationISO6709; item.value = place as NSString
            item.dataType = kCMMetadataDataType_QuickTimeMetadataLocation_ISO6709 as String
            writer.metadata = [item]
        }
        let w = Int(size.width), h = Int(size.height)
        var settings: [String: Any] = [AVVideoCodecKey: kind.isProRes ? AVVideoCodecType.proRes422HQ : .hevc, AVVideoWidthKey: w, AVVideoHeightKey: h]
        // The develop pass writes Display P3 with the sRGB curve, and the file says so. Log frames bring their own labels, which go into the file.
        if !kind.isLog {
            settings[AVVideoColorPropertiesKey] = [AVVideoColorPrimariesKey: AVVideoColorPrimaries_P3_D65, AVVideoTransferFunctionKey: AVVideoTransferFunction_IEC_sRGB,
                                                   AVVideoYCbCrMatrixKey: AVVideoYCbCrMatrix_ITU_R_709_2]
        }
        if !kind.isProRes {
            var squeeze: [String: Any] = [AVVideoAverageBitRateKey: Self.bitsPerSecond(size, rate: rate, kind: kind), AVVideoExpectedSourceFrameRateKey: rate, AVVideoMaxKeyFrameIntervalDurationKey: 1]
            if kind.isLog { squeeze[AVVideoProfileLevelKey] = kVTProfileLevel_HEVC_Main10_AutoLevel }
            settings[AVVideoCompressionPropertiesKey] = squeeze
        }
        picture = AVAssetWriterInput(mediaType: .video, outputSettings: settings)
        picture.expectsMediaDataInRealTime = true
        picture.transform = Self.level(size, turn: turn, mirrored: mirrored)
        adaptor = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: picture, sourcePixelBufferAttributes: kind.isLog ? nil : [
            // ProRes keeps ten bits, so it is drawn in ten.
            kCVPixelBufferPixelFormatTypeKey as String: kind.isProRes ? kCVPixelFormatType_ARGB2101010LEPacked : kCVPixelFormatType_32BGRA, kCVPixelBufferWidthKey as String: w, kCVPixelBufferHeightKey as String: h,
            kCVPixelBufferMetalCompatibilityKey as String: true, kCVPixelBufferIOSurfacePropertiesKey as String: [:] as [String: Any],
        ])
        sound = hasSound ? AVAssetWriterInput(mediaType: .audio, outputSettings: kind.isProRes ? [
            AVFormatIDKey: kAudioFormatLinearPCM, AVNumberOfChannelsKey: 2, AVSampleRateKey: 48_000, AVLinearPCMBitDepthKey: 24,
            AVLinearPCMIsFloatKey: false, AVLinearPCMIsBigEndianKey: false, AVLinearPCMIsNonInterleaved: false,
        ] : [
            AVFormatIDKey: kAudioFormatMPEG4AAC, AVNumberOfChannelsKey: 2, AVSampleRateKey: 48_000, AVEncoderBitRateKey: 192_000,
        ]) : nil
        sound?.expectsMediaDataInRealTime = true
        guard writer.canAdd(picture) else { throw Failure.couldNotStart("no picture") }
        writer.add(picture)
        if let sound { guard writer.canAdd(sound) else { throw Failure.couldNotStart("no sound") }; writer.add(sound) }
        let started = writer.startWriting()
        pool = kind.isLog ? nil : adaptor.pixelBufferPool
        guard started, kind.isLog || pool != nil else { throw writer.error ?? Failure.couldNotStart("the writer did not start") }
    }

    /// The transform that shows the frames level and the right way round, with the result's corner at zero.
    static func level(_ size: CGSize, turn: CGFloat, mirrored: Bool) -> CGAffineTransform {
        let quarter = (Int((turn / 90).rounded()) % 4 + 4) % 4
        var t = mirrored ? CGAffineTransform(scaleX: -1, y: 1) : .identity
        t = t.concatenating([CGAffineTransform.identity, .init(0, 1, -1, 0, 0, 0), .init(-1, 0, 0, -1, 0, 0), .init(0, -1, 1, 0, 0, 0)][quarter])
        let shown = CGRect(origin: .zero, size: size).applying(t)
        return t.concatenating(.init(translationX: -shown.minX, y: -shown.minY))
    }

    var hasFailed: Bool { failed.withLock { $0 } }

    /// An empty frame to draw into; nil when the encoder is that far behind.
    func empty() -> CVPixelBuffer? {
        var made: CVPixelBuffer?
        guard let pool else { return nil }
        CVPixelBufferPoolCreatePixelBufferWithAuxAttributes(nil, pool, [kCVPixelBufferPoolAllocationThresholdKey: Self.most] as CFDictionary, &made)
        guard let made else { return nil }
        CVBufferSetAttachment(made, kCVImageBufferColorPrimariesKey, kCVImageBufferColorPrimaries_P3_D65, .shouldPropagate)
        CVBufferSetAttachment(made, kCVImageBufferTransferFunctionKey, kCVImageBufferTransferFunction_sRGB, .shouldPropagate)
        CVBufferSetAttachment(made, kCVImageBufferYCbCrMatrixKey, kCVImageBufferYCbCrMatrix_ITU_R_709_2, .shouldPropagate)
        return made
    }

    func add(_ buffer: CVPixelBuffer, at time: CMTime) {
        nonisolated(unsafe) let buffer = buffer      // drawn or filmed, and never written again
        queue.async { [self] in
            guard !over, writer.status == .writing, time.isNumeric, time > (waiting.last?.time ?? (last.isNumeric ? last : .negativeInfinity)) else { return check() }
            if first == nil {
                first = time
                writer.startSession(atSourceTime: time)
                early.forEach(write); early = []
            }
            guard waiting.count < Self.most else { return drain() }      // the camera's own frames are few: held any longer, it would run out
            waiting.append((buffer, time)); drain()
        }
    }
    private func drain() {
        while picture.isReadyForMoreMediaData, !waiting.isEmpty {
            let next = waiting.removeFirst()
            if adaptor.append(next.buffer, withPresentationTime: next.time) { last = next.time; written += 1 } else { check() }
        }
    }

    func add(sound buffer: CMSampleBuffer) {
        nonisolated(unsafe) let buffer = buffer
        queue.async { [self] in
            guard sound != nil, !over, writer.status == .writing else { return }
            guard first != nil else { early.append(buffer); if early.count > 100 { early.removeFirst() }; return }
            write(buffer)
        }
    }
    /// What lies before the first frame is trimmed by the writer; a buffer wholly before it is left out.
    private func write(_ s: CMSampleBuffer) {
        guard let sound, let first, sound.isReadyForMoreMediaData, CMSampleBufferGetPresentationTimeStamp(s) + CMSampleBufferGetDuration(s) > first else { return }
        sound.append(s)
    }
    private func check() { if writer.status == .failed { failed.withLock { $0 = true } } }

    /// Ends the clip on its last frame and closes the file.
    func finish() async throws -> Clip {
        try await withCheckedThrowingContinuation { (done: CheckedContinuation<Clip, Error>) in
            queue.async { [self] in
                over = true
                for _ in 0..<500 where writer.status == .writing && !waiting.isEmpty { drain(); if !waiting.isEmpty { usleep(2_000) } }    // a second at most
                waiting = []
                guard let first, last.isNumeric else { writer.cancelWriting(); return done.resume(throwing: Failure.empty) }
                guard writer.status == .writing else { return done.resume(throwing: writer.error ?? Failure.stopped("status \(writer.status.rawValue)")) }
                let end = last + frame, seconds = CMTimeGetSeconds(end - first), lost = max(0, Int((seconds / CMTimeGetSeconds(frame)).rounded()) - written)
                picture.markAsFinished(); sound?.markAsFinished()
                writer.endSession(atSourceTime: end)
                writer.finishWriting { [self] in
                    if writer.status == .completed { done.resume(returning: Clip(file: writer.outputURL, seconds: seconds, lost: lost)) }
                    else { done.resume(throwing: writer.error ?? Failure.stopped("status \(writer.status.rawValue)")) }
                }
            }
        }
    }
}
