import AVFoundation
import LatitudeKit
import XCTest
@testable import Latitude2

/// Filming: what is in the file, what becomes of it, and what a clip keeps still.
@MainActor final class FilmClipTests: XCTestCase {
    private var saved: UserDefaults!, folder: URL!
    override func setUp() async throws {
        saved = Preferences.defaults; Preferences.defaults = UserDefaults(suiteName: UUID().uuidString)!
        folder = URL.temporaryDirectory.appendingPathComponent("clips-" + UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    }
    override func tearDown() async throws { Preferences.defaults = saved; try? FileManager.default.removeItem(at: folder) }

    private func grey(_ v: UInt8, _ w: Int, _ h: Int, at time: CMTime) throws -> CameraFrame {
        var made: CVPixelBuffer?
        CVPixelBufferCreate(nil, w, h, kCVPixelFormatType_32BGRA, [kCVPixelBufferMetalCompatibilityKey: true, kCVPixelBufferIOSurfacePropertiesKey: [:] as CFDictionary] as CFDictionary, &made)
        let b = try XCTUnwrap(made); CVPixelBufferLockBaseAddress(b, [])
        memset(CVPixelBufferGetBaseAddress(b), Int32(v), CVPixelBufferGetDataSize(b)); CVPixelBufferUnlockBaseAddress(b, [])
        return CameraFrame(buffer: b, colour: .sRGB, size: CGSize(width: w, height: h), time: time)
    }

    /// Every frame drawn is in the file, in the film's colour as the viewfinder shows it, with its sound, even with nothing on screen.
    func testAClipHoldsEveryFrameInTheFilmsColourAndTheSound() async throws {
        let gpu = try GPU.shared(), r = try ViewfinderRenderer(gpu: gpu), w = 360, h = 640, rate = 30
        r.recipe = CaptureModel.liveRecipe(.stock(id: "ember-400"))
        let file = folder.appendingPathComponent("a.mov")
        let recorder = try FilmRecorder(to: file, size: CGSize(width: w, height: h), rate: rate, turn: 90, hasSound: true, place: "+13.08270+080.27070/")
        r.recorder = recorder
        let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .bgra8Unorm, width: w, height: h, mipmapped: false)
        d.usage = [.shaderWrite, .shaderRead]; d.storageMode = .shared
        let screen = try XCTUnwrap(gpu.device.makeTexture(descriptor: d)), start = CMTime(value: 1000, timescale: 1)
        for i in 0..<43 where !(20..<23).contains(i) {         // three that never come: they are counted
            let at = start + CMTime(value: CMTimeValue(i), timescale: CMTimeScale(rate))
            if i % 3 == 0, let tone = SyntheticFeed.tone(from: i * 1600, frames: 4800, loud: 0.5, at: at) { recorder.add(sound: tone) }
            r.waitUntilFree(seconds: 5)
            XCTAssertTrue(r.draw(try grey(140, w, h, at: at), into: i % 5 == 4 ? nil : screen) {})
            try await Task.sleep(for: .milliseconds(80))       // slower than the clip's own rate: a busy Mac encodes slowly, and what it cannot take is lost
        }
        r.waitUntilFree(seconds: 5); r.recorder = nil
        let clip = try await recorder.finish()
        XCTAssertEqual(clip.lost, 3); XCTAssertEqual(clip.seconds, 43.0 / 30, accuracy: 0.01)

        let asset = AVURLAsset(url: file), pictures = try await asset.loadTracks(withMediaType: .video), sounds = try await asset.loadTracks(withMediaType: .audio)
        let track = try XCTUnwrap(pictures.first), sound = try XCTUnwrap(sounds.first)
        let (size, turn, formats) = try await track.load(.naturalSize, .preferredTransform, .formatDescriptions)
        XCTAssertEqual(size, CGSize(width: w, height: h)); XCTAssertEqual(CGRect(origin: .zero, size: size).applying(turn), CGRect(x: 0, y: 0, width: h, height: w))
        XCTAssertEqual(formats.first.map(CMFormatDescriptionGetMediaSubType), kCMVideoCodecType_HEVC)
        XCTAssertEqual(formats.first.flatMap { CMFormatDescriptionGetExtension($0, extensionKey: kCMFormatDescriptionExtension_ColorPrimaries) } as? String, kCMFormatDescriptionColorPrimaries_P3_D65 as String)
        let channels = try await sound.load(.formatDescriptions).first?.audioStreamBasicDescription?.mChannelsPerFrame
        XCTAssertEqual(channels, 2)
        let long = try await sound.load(.timeRange).duration.seconds
        XCTAssertEqual(long, clip.seconds, accuracy: 0.15)

        let reader = try AVAssetReader(asset: asset), out = AVAssetReaderTrackOutput(track: track, outputSettings: [kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA])
        reader.add(out); reader.startReading()
        var frames = 0, middle: [Int] = []
        while let s = out.copyNextSampleBuffer() {
            frames += 1
            guard frames == 20, let b = CMSampleBufferGetImageBuffer(s) else { continue }
            CVPixelBufferLockBaseAddress(b, .readOnly); defer { CVPixelBufferUnlockBaseAddress(b, .readOnly) }
            let p = try XCTUnwrap(CVPixelBufferGetBaseAddress(b)).assumingMemoryBound(to: UInt8.self) + h / 2 * CVPixelBufferGetBytesPerRow(b) + w / 2 * 4
            middle = (0..<3).map { Int(p[$0]) }
        }
        XCTAssertEqual(frames, 40)
        guard middle.count == 3 else { return XCTFail("no frame 20") }
        var shown = [UInt8](repeating: 0, count: 4)
        screen.getBytes(&shown, bytesPerRow: w * 4, from: MTLRegionMake2D(w / 2, h / 2, 1, 1), mipmapLevel: 0)
        for i in 0..<3 { XCTAssertEqual(middle[i], Int(shown[i]), accuracy: 6, "channel \(i): the file \(middle), the screen \(shown)") }
    }

    private func filming(_ library: MemoryPhotoLibrary) async throws -> (clips: ClipModel, deck: FilmDeck, model: ControlsModel, feed: SyntheticFeed, words: () -> [String]) {
        let feed = SyntheticFeed(), r = try ViewfinderRenderer(gpu: GPU.shared())
        r.recipe = CaptureModel.liveRecipe(.stock(id: "ember-400"))
        feed.onFrame = { frame in r.waitUntilFree(seconds: 0.02); if !r.isBusy { r.draw(frame, into: nil) {} } }
        let m = ControlsModel(camera: feed, feel: FilmDeckTests.Quiet(), reduceMotion: { false }), d = FilmDeck(controls: m)
        d.feel = { _ in }; d.camera = feed; d.readLens()
        let c = ClipModel(camera: feed, renderer: r, library: library, folder: folder, freeSpace: { 40_000_000_000 })
        final class Said { var words: [String] = [] }
        let said = Said()
        c.say = { word, _ in said.words.append(word) }; c.refuse = { said.words.append($0) }
        m.clips = c
        feed.start()
        d.flip(.video)
        try await until("a 16:9 frame") { r.frameSize.map { max($0.width, $0.height) / min($0.width, $0.height) > 1.7 } == true && m.lensIsRefusing == nil }
        return (c, d, m, feed, { said.words })
    }
    private func until(_ what: String, _ done: () -> Bool) async throws {
        for _ in 0..<400 { if done() { return }; try await Task.sleep(for: .milliseconds(50)) }
        XCTFail("never: \(what)")
    }
    private var files: [String] { (try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? [] }

    func testTheButtonFilmsAndTheClipGoesToPhotos() async throws {
        let library = MemoryPhotoLibrary(), (clips, deck, model, feed, words) = try await filming(library); defer { feed.stop() }
        XCTAssertTrue(deck.items.contains(.rate)); XCTAssertFalse(deck.items.contains(.format)); XCTAssertFalse(deck.items.contains(.bracket)); XCTAssertTrue(deck.isSet(.video))
        model.lensRested(); model.lensLifted(fired: true)
        XCTAssertTrue(clips.isRolling, "\(words())"); XCTAssertFalse(model.isLocked)

        // What a clip keeps: its film, its rate, its camera. The light still turns, and the zoom only goes in.
        deck.unfold(.film); XCTAssertNil(deck.open); deck.flip(.video); XCTAssertTrue(clips.isOn); deck.choose(.rate, 0); XCTAssertEqual(clips.rate, 30)
        deck.turnAround(); XCTAssertNotEqual(deck.lens?.front, true); deck.settle(wind: 1); XCTAssertEqual(deck.wind, 0)
        deck.zoom(to: 0.5, settled: true); XCTAssertEqual(deck.zoom, 1)
        deck.unfold(.exposure); XCTAssertEqual(deck.open, .exposure); deck.fold()
        try await until("a second") { clips.seconds >= 1 }
        XCTAssertFalse(clips.levels.isEmpty)
        await clips.send(); XCTAssertEqual(files.count, 1, "the clip being filmed is left alone"); XCTAssertEqual(library.clips, 0)

        model.lensRested(); model.lensLifted(fired: false); XCTAssertTrue(clips.isRolling, "slid off")
        model.lensRested(); model.lensLifted(fired: true); XCTAssertFalse(clips.isRolling)
        try await until("in Photos") { library.clips == 1 && self.files.isEmpty }
        XCTAssertTrue(words().last?.hasPrefix("Clip saved") == true || words().last?.hasPrefix("Saved") == true, "\(words())")
        deck.flip(.video); XCTAssertFalse(clips.isOn); XCTAssertTrue(deck.items.contains(.format))
    }

    func testAClipPhotosRefusesIsKeptAndTriedAgain() async throws {
        let library = MemoryPhotoLibrary(access: .refused), (clips, _, model, feed, words) = try await filming(library); defer { feed.stop() }
        try Data("cut short".utf8).write(to: folder.appendingPathComponent("0.mov"))      // a crash in a clip's first moment
        model.lensRested(); model.lensLifted(fired: true)
        try await until("a second") { clips.seconds >= 1 }
        clips.stop(why: "Storage is full.")
        try await until("refused") { words().last == "Photos access is off" }
        XCTAssertEqual(files.count, 1); XCTAssertTrue(words().contains("Not saved"))
        library.access = .full
        await clips.send()
        XCTAssertEqual(library.clips, 1); XCTAssertEqual(files, [])
    }

    func testLevelTurnsTheFramesTheRightWay() {
        let s = CGSize(width: 90, height: 160)
        for (turn, corner) in [(0, CGPoint(x: 0, y: 0)), (90, CGPoint(x: 160, y: 0)), (-90, CGPoint(x: 0, y: 90)), (180, CGPoint(x: 90, y: 160))] {
            let t = FilmRecorder.level(s, turn: CGFloat(turn), mirrored: false)
            XCTAssertEqual(CGPoint.zero.applying(t), corner, "\(turn)")                       // where the top left goes, turned clockwise
        }
        XCTAssertEqual(CGPoint.zero.applying(FilmRecorder.level(s, turn: 0, mirrored: true)), CGPoint(x: 90, y: 0))
    }

    func testTheFormatIsTheLargestTo4KAtTheRate() {
        func f(_ w: Int, _ h: Int, to fast: Double, field: Double = 70, plain: Bool = true) -> VideoFormat { VideoFormat(width: w, height: h, slowest: 1, fastest: fast, field: field, isPlain: plain) }
        let all = [f(1920, 1080, to: 240), f(3840, 2160, to: 30), f(3840, 2160, to: 60), f(3840, 2160, to: 30, plain: false), f(4032, 3024, to: 30), f(7680, 4320, to: 30)]
        XCTAssertEqual(VideoFormat.best(of: all, rate: 24), 1); XCTAssertEqual(VideoFormat.best(of: all, rate: 60), 2)
        XCTAssertEqual(VideoFormat.best(of: Array(all.prefix(2)), rate: 60), 0, "no 4K at 60: the most there is")
        XCTAssertNil(VideoFormat.best(of: [f(4032, 3024, to: 60)], rate: 30))
    }

    func testWhatIsLeftToTheCameraIsHeldAndTheRestStays() {
        XCTAssertNil(ExposureCommand.automatic.held)
        XCTAssertEqual(ExposureCommand.manual(shutter: .value(0.02), iso: .automatic, aperture: .automatic).held, .manual(shutter: .value(0.02), iso: .held, aperture: .held))
    }

    func testTimeAndRoom() {
        XCTAssertEqual([7, 760, 3723].map(ClipModel.time), ["0:07", "12:40", "1:02:03"])
        let uhd = CGSize(width: 3840, height: 2160)
        XCTAssertEqual(ClipModel.minutes(free: 400_000_000, size: uhd, rate: 30), 0); XCTAssertEqual(ClipModel.minutes(free: 410_000_000, size: uhd, rate: 30), 1)
        XCTAssertEqual(ClipModel.minutes(free: 38_000_000_000, size: uhd, rate: 30), 100, accuracy: 3)
        XCTAssertEqual(SoundMeter.share(-.infinity), 0); XCTAssertEqual(SoundMeter.share(-30), 0.5); XCTAssertEqual(SoundMeter.share(4), 1)
    }
}
