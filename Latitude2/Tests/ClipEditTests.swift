import AVFoundation
import CoreImage
import LatitudeKit
import XCTest
@testable import Latitude2

/// Clips after they are filmed: the switch to them, their list, and what an edit makes of one.
@MainActor final class ClipEditTests: XCTestCase {
    private let size = CGSize(width: 320, height: 180)
    private var made: [URL] = []
    private static var filmed: URL?          // one for the whole run
    override func tearDown() async throws { made.forEach { try? FileManager.default.removeItem(at: $0) }; made = [] }
    private func file() -> URL { let u = URL.temporaryDirectory.appendingPathComponent("clip-\(UUID().uuidString).mov"); made.append(u); return u }

    /// Two seconds at 30 a second, as FilmRecorder colours them: warm red at the left, blue at the right, with a tone.
    private func film() async throws -> URL {
        if let made = Self.filmed { return made }
        let url = URL.temporaryDirectory.appendingPathComponent("filmed-\(UUID().uuidString).mov"), w = try AVAssetWriter(outputURL: url, fileType: .mov)
        let colour = [AVVideoColorPrimariesKey: AVVideoColorPrimaries_P3_D65, AVVideoTransferFunctionKey: AVVideoTransferFunction_IEC_sRGB, AVVideoYCbCrMatrixKey: AVVideoYCbCrMatrix_ITU_R_709_2]
        let v = AVAssetWriterInput(mediaType: .video, outputSettings: [AVVideoCodecKey: AVVideoCodecType.hevc, AVVideoWidthKey: size.width, AVVideoHeightKey: size.height, AVVideoColorPropertiesKey: colour])
        let a = AVAssetWriterInput(mediaType: .audio, outputSettings: [AVFormatIDKey: kAudioFormatMPEG4AAC, AVSampleRateKey: 48_000, AVNumberOfChannelsKey: 1])
        let to = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: v, sourcePixelBufferAttributes: [kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA, kCVPixelBufferIOSurfacePropertiesKey as String: [:]])
        v.expectsMediaDataInRealTime = true; a.expectsMediaDataInRealTime = true        // no waiting for the other track
        w.add(v); w.add(a); w.startWriting(); w.startSession(atSourceTime: .zero)
        let format = try XCTUnwrap(AVAudioFormat(commonFormat: .pcmFormatInt16, sampleRate: 48_000, channels: 1, interleaved: true))
        for i in 0..<60 {
            var b: CVPixelBuffer?; CVPixelBufferCreate(nil, Int(size.width), Int(size.height), kCVPixelFormatType_32BGRA, [kCVPixelBufferIOSurfacePropertiesKey: [:]] as CFDictionary, &b)
            let p = try XCTUnwrap(b); CVPixelBufferLockBaseAddress(p, [])
            let base = try XCTUnwrap(CVPixelBufferGetBaseAddress(p)).assumingMemoryBound(to: UInt8.self), row = CVPixelBufferGetBytesPerRow(p)
            for y in 0..<Int(size.height) { for x in 0..<Int(size.width) { let q = base + y * row + x * 4, left = x < 160; q[0] = left ? 60 : 180; q[1] = left ? 90 : 90; q[2] = left ? 180 : 60; q[3] = 255 } }
            CVPixelBufferUnlockBaseAddress(p, [])
            CVBufferSetAttachment(p, kCVImageBufferColorPrimariesKey, kCVImageBufferColorPrimaries_P3_D65, .shouldPropagate); CVBufferSetAttachment(p, kCVImageBufferTransferFunctionKey, kCVImageBufferTransferFunction_sRGB, .shouldPropagate)
            try await ready(v, w)
            to.append(p, withPresentationTime: CMTime(value: CMTimeValue(i), timescale: 30))
            let pcm = try XCTUnwrap(AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 1600)); pcm.frameLength = 1600
            for s in 0..<1600 { pcm.int16ChannelData![0][s] = Int16(8000 * sin(Double(i * 1600 + s) * 2 * .pi * 440 / 48_000)) }
            var timing = CMSampleTimingInfo(duration: CMTime(value: 1, timescale: 48_000), presentationTimeStamp: CMTime(value: CMTimeValue(i * 1600), timescale: 48_000), decodeTimeStamp: .invalid), sound: CMSampleBuffer?
            CMSampleBufferCreate(allocator: nil, dataBuffer: nil, dataReady: false, makeDataReadyCallback: nil, refcon: nil, formatDescription: format.formatDescription, sampleCount: 1600, sampleTimingEntryCount: 1, sampleTimingArray: &timing, sampleSizeEntryCount: 0, sampleSizeArray: nil, sampleBufferOut: &sound)
            let s = try XCTUnwrap(sound); CMSampleBufferSetDataBufferFromAudioBufferList(s, blockBufferAllocator: nil, blockBufferMemoryAllocator: nil, flags: 0, bufferList: pcm.audioBufferList)
            try await ready(a, w)
            a.append(s)
        }
        v.markAsFinished(); a.markAsFinished(); await w.finishWriting()
        XCTAssertEqual(w.status, .completed, "\(String(describing: w.error))")
        Self.filmed = url
        return url
    }
    /// A writer that has failed is never ready: say so, and do not wait for ever.
    private func ready(_ i: AVAssetWriterInput, _ w: AVAssetWriter) async throws {
        for _ in 0..<4000 where !i.isReadyForMoreMediaData {
            if w.status == .failed { throw w.error ?? CocoaError(.fileWriteUnknown) }
            try await Task.sleep(for: .milliseconds(5))
        }
        guard i.isReadyForMoreMediaData else { throw CocoaError(.fileWriteUnknown, userInfo: [NSDebugDescriptionErrorKey: "the test's writer stalled"]) }
    }
    /// The colour at a place across the middle, 0 left to 1 right, of a moment.
    private func colour(_ url: URL, at x: Double, seconds: Double = 0.4) async throws -> [Int] {
        let g = AVAssetImageGenerator(asset: AVURLAsset(url: url)); g.appliesPreferredTrackTransform = true
        let i = try await g.image(at: CMTime(seconds: seconds, preferredTimescale: 600)).image
        var px = [UInt8](repeating: 0, count: 4)
        let c = try XCTUnwrap(CGContext(data: &px, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4, space: CGColorSpace(name: CGColorSpace.displayP3)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue))
        c.draw(i, in: CGRect(x: -Double(i.width) * x, y: -Double(i.height) / 2, width: Double(i.width), height: Double(i.height)))
        return px.prefix(3).map(Int.init)
    }
    private func write(_ e: ClipEdit, _ url: URL) async throws -> (url: URL, seconds: Double, size: CGSize, rate: Double) {
        let to = file(); try await ClipSource(AVURLAsset(url: url)).write(e, to: to) { _ in }
        let s = try await ClipSource(AVURLAsset(url: to)); return (to, s.seconds, s.size, s.rate)
    }

    /// Cutting a Log clip leaves it Log; an edited ProRes clip is ProRes still.
    func testProResAndLogStayWhatTheyAre() async throws {
        var all = [(ClipKind.log, false)]
        #if !targetEnvironment(simulator)      // which has no ProRes encoder
        all += [(.proResLog, false), (.proRes, true)]
        #endif
        for (kind, change) in all {
            let from = file(), r = try FilmRecorder(to: from, size: CGSize(width: 640, height: 360), rate: 30, kind: kind, hasSound: false)
            for i in 0..<30 {
                let frame = kind.isLog ? SyntheticFeed.logFrame(640, 360, luma: 491) : r.empty()
                r.add(try XCTUnwrap(frame), at: CMTime(value: CMTimeValue(i), timescale: 30)); try await Task.sleep(for: .milliseconds(30))
            }
            _ = try await r.finish()
            var e = ClipEdit(); e.start = 0.2; e.end = 0.7; if change { e.exposure = 0.5 }
            let to = file(); try await ClipSource(AVURLAsset(url: from)).write(e, to: to) { _ in }
            let made = try await ClipSource(AVURLAsset(url: to)); XCTAssertEqual(made.kind, kind); XCTAssertEqual(made.seconds, 0.5, accuracy: 0.1)
        }
        XCTAssertEqual(ClipViewer.facts(size: CGSize(width: 3840, height: 2160), rate: 24, kind: .proResLog, bytes: nil), "3840 × 2160, 24 frames a second, ProRes Log")
    }

    func testAnEditWritesWhatItSays() async throws {
        let clip = try await film(), before = (try await colour(clip, at: 0.2), try await colour(clip, at: 0.8))
        XCTAssertGreaterThan(before.0[0], before.0[2] + 60); XCTAssertGreaterThan(before.1[2], before.1[0] + 60)

        // Cut alone: the frames are copied.
        var e = ClipEdit(); e.start = 0.5; e.end = 1.5
        let cut = try await write(e, clip); XCTAssertEqual(cut.seconds, 1, accuracy: 0.08); XCTAssertEqual(cut.size, size)
        // Slower, and turned: the colour is the clip's own.
        e.speed = 0.5; e.turns = 1
        let slow = try await write(e, clip); XCTAssertEqual(slow.seconds, 2, accuracy: 0.1); XCTAssertEqual(slow.size, CGSize(width: 180, height: 320)); XCTAssertEqual(slow.rate, 30, accuracy: 1)
        e = ClipEdit(); e.mirrored = true
        let mirror = try await write(e, clip), left = try await colour(mirror.url, at: 0.2)
        for i in 0..<3 { XCTAssertEqual(left[i], before.1[i], accuracy: 7, "\(left) is the right side's \(before.1), unchanged") }
        // Square, lighter, warmer.
        e = ClipEdit(); e.shape = .square; e.exposure = 1
        let light = try await write(e, clip), lit = try await colour(light.url, at: 0.2); XCTAssertEqual(light.size, CGSize(width: 180, height: 180)); XCTAssertGreaterThan(lit.reduce(0, +), before.0.reduce(0, +) + 60)
        e = ClipEdit(); e.warmth = 1
        let warm = try await colour(try await write(e, clip).url, at: 0.8); XCTAssertGreaterThan(warm[0] - warm[2], before.1[0] - before.1[2] + 15, "\(warm) from \(before.1)")
        for (key, up) in [(\ClipEdit.highlights, true), (\.shadows, true), (\.saturation, false)] as [(WritableKeyPath<ClipEdit, Double>, Bool)] {
            e = ClipEdit(); e[keyPath: key] = 1
            let c = try await colour(try await write(e, clip).url, at: 0.2)
            if up { XCTAssertGreaterThan(c.reduce(0, +), before.0.reduce(0, +) + 8, "\(key)") } else { XCTAssertGreaterThan(c[0] - c[2], before.0[0] - before.0[2] + 20, "\(key)") }
        }
        // Silent.
        e = ClipEdit(); e.volume = 0
        let loud = try await level(clip), quiet = try await level(try await write(e, clip).url); XCTAssertGreaterThan(loud, 2000); XCTAssertLessThan(quiet, 20)
    }
    private func level(_ url: URL) async throws -> Int {
        let asset = AVURLAsset(url: url), r = try AVAssetReader(asset: asset), found = try await asset.loadTracks(withMediaType: .audio).first
        let out = AVAssetReaderTrackOutput(track: try XCTUnwrap(found), outputSettings: [AVFormatIDKey: kAudioFormatLinearPCM, AVLinearPCMBitDepthKey: 16, AVLinearPCMIsFloatKey: false, AVLinearPCMIsBigEndianKey: false, AVLinearPCMIsNonInterleaved: false])
        r.add(out); r.startReading(); var most = 0
        while let s = out.copyNextSampleBuffer(), let b = try s.dataBuffer?.dataBytes() { b.withUnsafeBytes { for v in $0.bindMemory(to: Int16.self) { most = max(most, abs(Int(v))) } } }
        return most
    }

    /// The editor's own picture: the frame it is paused on, through the edit, and drawn again when the edit changes.
    func testTheEditorShowsTheEditOnAPausedFrame() async throws {
        let source = try await ClipSource(AVURLAsset(url: try await film())), out = EditedPicture.output(), item = AVPlayerItem(asset: source.asset), player = AVPlayer()
        item.add(out); player.replaceCurrentItem(with: item)
        let view = EditedPicture.Screen(output: out, stands: source.stands, edit: ClipEdit())
        view.frame = CGRect(x: 0, y: 0, width: 160, height: 90); view.layoutIfNeeded()
        for _ in 0..<200 where view.film == nil { view.tick(); try await Task.sleep(for: .milliseconds(20)) }
        XCTAssertNotNil(view.film, "\(String(describing: item.error))"); XCTAssertEqual(view.film?.extent.size, size)
        XCTAssertFalse(view.stale, "it was drawn"); view.edit.mirrored = true; view.stale = true; view.tick(); XCTAssertFalse(view.stale, "and drawn again")
    }

    func testTheEndsNeverCrossAndOldEditsAreRead() throws {
        var e = ClipEdit(); XCTAssertEqual(e.kept(of: 10), 0...10)
        e.start = 9.99; XCTAssertEqual(e.kept(of: 10).lowerBound, 9.7, accuracy: 1e-9); XCTAssertEqual(e.kept(of: 10).upperBound, 10)
        e.start = 4; e.end = 2; XCTAssertEqual(e.kept(of: 10).upperBound, 4.3, accuracy: 1e-9)
        e.start = 0; e.end = 50; XCTAssertEqual(e.kept(of: 0.1), 0...0.1)        // shorter than the least there is
        e.end = 8; e.speed = 4; XCTAssertEqual(e.seconds(of: 10), 2)
        e.shape = .cinema; e.zoom = 2.5; e.across = 1
        XCTAssertEqual(try JSONDecoder().decode(ClipEdit.self, from: JSONEncoder().encode(e)), e)
        for shape in ClipEdit.Shape.allCases { for turns in 0..<4 {
            e.shape = shape; e.turns = turns; e.up = -1
            let out = e.apply(to: CIImage(color: .white).cropped(to: CGRect(x: 0, y: 0, width: 3840, height: 2160))).extent
            XCTAssertEqual(out, CGRect(origin: .zero, size: e.size(of: CGSize(width: 3840, height: 2160))), "\(shape) \(turns)")
            XCTAssertEqual(Int(out.width) % 2 + Int(out.height) % 2, 0)
        } }
        XCTAssertEqual(ClipEditor.written(67.254), "1:07.25"); XCTAssertEqual(ClipEditor.written(59.999), "1:00.00")
        XCTAssertEqual(ClipViewer.facts(size: CGSize(width: 3840, height: 2160), rate: 30, bytes: nil), "3840 × 2160, 30 frames a second")
    }

    func testOneTurnIsOneStepBack() {
        let m = ClipEditModel(); var kept = ClipEdit(); kept.speed = 2; m.open(kept); XCTAssertFalse(m.changed)
        m.begin(); for v in [0.1, 0.2, 0.3] { m.change { $0.exposure = v } }; m.end()
        m.change { $0.mirrored = true }
        m.begin(); m.end()                                                       // a touch that changed nothing is no step
        m.undo(); XCTAssertFalse(m.edit.mirrored); XCTAssertEqual(m.edit.exposure, 0.3)
        m.undo(); XCTAssertEqual(m.edit, kept); XCTAssertFalse(m.changed); XCTAssertFalse(m.canUndo)
        m.redo(); XCTAssertEqual(m.edit.exposure, 0.3); m.change { $0.tint = 1 }; XCTAssertFalse(m.canRedo)
    }

    func testTheLibraryListsKeepsAndTakesBackAnEdit() async throws {
        let library = MemoryPhotoLibrary(), clip = try await film()
        try await library.save(video: clip)
        let all = await library.movies(), c = try XCTUnwrap(all.first); XCTAssertEqual(c.seconds, 2, accuracy: 0.1); XCTAssertEqual(c.size, size)
        var e = ClipEdit(); e.end = 1
        try await library.replace(clip: c.id, movie: try await write(e, clip).url, edit: JSONEncoder().encode(e))
        let now = try await ClipSource(library.movie(c.id)).seconds; XCTAssertEqual(now, 1, accuracy: 0.1)
        let (original, kept) = try await library.original(c.id), whole = try await ClipSource(original).seconds
        XCTAssertEqual(whole, 2, accuracy: 0.1); XCTAssertEqual(try JSONDecoder().decode(ClipEdit.self, from: XCTUnwrap(kept)), e)
        try await library.revert(clip: c.id); let back = try await ClipSource(library.movie(c.id)).seconds; XCTAssertEqual(back, 2, accuracy: 0.1)
        let gone = try await library.delete(clip: c.id), left = await library.movies(); XCTAssertTrue(gone); XCTAssertTrue(left.isEmpty)
        library.access = .refused; do { try await library.save(video: clip); XCTFail("saved without access") } catch { XCTAssertEqual(error as? LibraryError, .refused) }
    }

    func testTheSwitchGoesAcrossAtATapAndWhereASlideWasGoing() {
        func lands(_ at: CGFloat, _ moved: CGFloat, _ heading: CGFloat) -> Bool { ModeSwitch.lands(from: at, moved: moved, heading: heading, travel: 56) }
        XCTAssertTrue(lands(0, 0, 0)); XCTAssertFalse(lands(1, 2, 3))
        XCTAssertTrue(lands(0, 20, 50)); XCTAssertFalse(lands(0, 12, 20)); XCTAssertFalse(lands(1, -30, -60)); XCTAssertTrue(lands(1, -10, -14))
        XCTAssertFalse(lands(0, -30, -40)); XCTAssertTrue(lands(1, 30, 40))       // away from the other end stays
    }

    /// Mirror is left to right as seen, however the clip was turned, and twice is as it was.
    func testMirrorIsAcrossTheScreen() {
        var e = ClipEdit(); e.turns = 1; e.across = 0.4
        let was = e
        let image = CIImage(color: .red).cropped(to: CGRect(x: 0, y: 0, width: 40, height: 20)).composited(over: CIImage(color: .blue).cropped(to: CGRect(x: 0, y: 0, width: 80, height: 20)))
        func left(_ e: ClipEdit) -> [UInt8] {      // the pixel near the top left, then the one at the top right
            let out = e.apply(to: image), c = CIContext(); var p = [UInt8](repeating: 0, count: 8)
            for (i, x) in [out.extent.minX + 2, out.extent.maxX - 3].enumerated() {
                p.withUnsafeMutableBytes { c.render(out, toBitmap: $0.baseAddress! + 4 * i, rowBytes: 4, bounds: CGRect(x: x, y: out.extent.maxY - 3, width: 1, height: 1), format: .RGBA8, colorSpace: nil) }
            }
            return p
        }
        e.across = 0; let before = left(e); e.mirror(); XCTAssertEqual(left(e), before, "top stays top")
        e = was; e.mirror(); XCTAssertEqual(e.across, -0.4); e.mirror(); XCTAssertEqual(e, was)
    }

    /// Turned a quarter, a picture starts out as large as it was: the swing neither jumps nor leaves its room.
    func testASwingFitsItsRoom() {
        let room = CGSize(width: 900, height: 600)
        XCTAssertEqual(Swung.fit(16.0 / 9, turned: 0, in: room), 1, accuracy: 1e-9)
        // Upright now, wide before: at the start its height lies along the room's width.
        XCTAssertEqual(Swung.fit(9.0 / 16, turned: .pi / 2, in: room) * 600, 900, accuracy: 1e-6)
        XCTAssertEqual(Swing.quarters(from: 3, to: 0), 1); XCTAssertEqual(Swing.quarters(from: 0, to: 3), -1)
    }
}
