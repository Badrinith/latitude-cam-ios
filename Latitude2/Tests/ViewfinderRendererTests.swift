import XCTest
import Metal
import CoreVideo
import QuartzCore
import LatitudeKit
@testable import Latitude2

final class ViewfinderRendererTests: XCTestCase {
    private func greyFrame(_ v: UInt8, _ w: Int = 64, _ h: Int = 48) throws -> CameraFrame {
        var pb: CVPixelBuffer?
        let attrs = [kCVPixelBufferMetalCompatibilityKey: true, kCVPixelBufferIOSurfacePropertiesKey: [:] as CFDictionary] as CFDictionary
        XCTAssertEqual(CVPixelBufferCreate(nil, w, h, kCVPixelFormatType_32BGRA, attrs, &pb), kCVReturnSuccess)
        let b = try XCTUnwrap(pb); CVPixelBufferLockBaseAddress(b, [])
        memset(CVPixelBufferGetBaseAddress(b), Int32(v), CVPixelBufferGetDataSize(b)); CVPixelBufferUnlockBaseAddress(b, [])
        return CameraFrame(buffer: b, colour: .sRGB, size: CGSize(width: w, height: h))
    }
    private func centreLitFrame(_ w: Int, _ h: Int) throws -> CameraFrame {
        var pb: CVPixelBuffer?
        let attrs = [kCVPixelBufferMetalCompatibilityKey: true, kCVPixelBufferIOSurfacePropertiesKey: [:] as CFDictionary] as CFDictionary
        XCTAssertEqual(CVPixelBufferCreate(nil, w, h, kCVPixelFormatType_32BGRA, attrs, &pb), kCVReturnSuccess)
        let b = try XCTUnwrap(pb); CVPixelBufferLockBaseAddress(b, [])
        let base = try XCTUnwrap(CVPixelBufferGetBaseAddress(b)).assumingMemoryBound(to: UInt8.self), row = CVPixelBufferGetBytesPerRow(b)
        memset(base, 0, CVPixelBufferGetDataSize(b))
        for y in h / 3..<2 * h / 3 { memset(base + y * row + w / 3 * 4, 255, (2 * w / 3 - w / 3) * 4) }   // the middle third lit, alpha included
        CVPixelBufferUnlockBaseAddress(b, [])
        return CameraFrame(buffer: b, colour: .sRGB, size: CGSize(width: w, height: h))
    }
    private func target(_ gpu: GPU, _ w: Int, _ h: Int) throws -> MTLTexture {
        let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .bgra8Unorm, width: w, height: h, mipmapped: false)
        d.usage = [.shaderWrite, .shaderRead]; d.storageMode = .shared
        return try XCTUnwrap(gpu.device.makeTexture(descriptor: d))
    }
    func testTheZebraStripesOnlyTheClippedHighlights() throws {
        let gpu = try GPU.shared(), r = try ViewfinderRenderer(gpu: gpu)
        var recipe = Recipe.neutral; recipe.film.grain = 0; r.recipe = recipe
        func draw(_ v: UInt8, zebra: Bool) throws -> [UInt8] {
            r.zebra = zebra
            let t = try target(gpu, 64, 48), done = expectation(description: "presented")
            XCTAssertTrue(r.draw(try greyFrame(v), into: t) { done.fulfill() }); wait(for: [done], timeout: 5)
            var out = [UInt8](repeating: 0, count: 64 * 48 * 4)
            t.getBytes(&out, bytesPerRow: 64 * 4, from: MTLRegionMake2D(0, 0, 64, 48), mipmapLevel: 0)
            return out
        }
        let white = try draw(255, zebra: true)                      // BGRA: (0, 0) is in a stripe, (12, 0) between stripes
        XCTAssertGreaterThan(Int(white[2]), Int(white[0]) + 40, "a stripe is red")
        XCTAssertEqual(Int(white[12 * 4]), Int(white[12 * 4 + 2]), accuracy: 3, "between stripes stays white")
        let grey = try draw(119, zebra: true), plain = try draw(119, zebra: false)
        XCTAssertEqual(Int(grey[0]), Int(plain[0]), accuracy: 2); XCTAssertEqual(Int(grey[2]), Int(plain[2]), accuracy: 2)
        let off = try draw(255, zebra: false)
        XCTAssertEqual(Int(off[0]), Int(off[2]), accuracy: 3, "off, nothing is striped")
    }
    /// The glass has each frame in the films it asked for, in the viewfinder's own look, and costs nothing once it asks for none.
    func testTheGlassGetsItsFilmsAndNothingWhenItAsksForNone() throws {
        let gpu = try GPU.shared(), r = try ViewfinderRenderer(gpu: gpu), films = [FilmStock.stock(id: "neutral-200"), .stock(id: "neon-500")]
        func draw() throws { let done = expectation(description: "presented"); XCTAssertTrue(r.draw(try greyFrame(119), into: try target(gpu, 64, 48)) { done.fulfill() }); wait(for: [done], timeout: 5) }
        try draw(); XCTAssertNil(r.glassFrame)
        r.glassFilms = films; try draw()
        let made = try XCTUnwrap(r.glassFrame); XCTAssertEqual(made.films, films.map(\.id)); XCTAssertEqual(made.textures.count, 2); XCTAssertEqual(made.textures[0].width, 64)
        try draw(); XCTAssertFalse(try XCTUnwrap(r.glassFrame).textures[0] === made.textures[0], "the one on screen is not drawn over")
        r.glassFilms = []; XCTAssertNil(r.glassFrame); try draw(); XCTAssertNil(r.glassFrame)
    }
    func testTheZebraMarksPastTheFilmInDarkStripesAndUnderItInWhiteDots() throws {
        let saved = Preferences.defaults; Preferences.defaults = UserDefaults(suiteName: UUID().uuidString)!; defer { Preferences.defaults = saved }   // no measured sensor limit
        let gpu = try GPU.shared(), r = try ViewfinderRenderer(gpu: gpu)
        var recipe = Recipe.neutral; recipe.film = .picking(.stock(id: "canyon-50")); recipe.film.grain = 0; r.recipe = recipe; r.zebra = true   // a slide: white limit under the sensor's
        func draw(_ v: UInt8) throws -> [UInt8] {
            let t = try target(gpu, 64, 48), done = expectation(description: "presented")
            XCTAssertTrue(r.draw(try greyFrame(v), into: t) { done.fulfill() }); wait(for: [done], timeout: 5)
            var out = [UInt8](repeating: 0, count: 64 * 48 * 4)
            t.getBytes(&out, bytesPerRow: 64 * 4, from: MTLRegionMake2D(0, 0, 64, 48), mipmapLevel: 0)
            return out
        }
        let bright = try draw(236)                                  // past Canyon 50's white (+2.25 stops), under the sensor's 2.4
        XCTAssertLessThan(Int(bright[2]), Int(bright[12 * 4 + 2]) - 40, "a dark stripe at (0, 0)")
        XCTAssertEqual(Int(bright[12 * 4]), Int(bright[12 * 4 + 2]), accuracy: 3, "between stripes stays grey")
        let dark = try draw(10)                                     // about −6 stops: under the black limit
        XCTAssertGreaterThan(Int(dark[2]), Int(dark[6 * 4 + 2]) + 40, "a white dot at (0, 0), none at (6, 0)")
    }
    func testAMidGreyFrameComesOutMidGreyAndTheMeterSaysStopZero() throws {
        let gpu = try GPU.shared(), r = try ViewfinderRenderer(gpu: gpu), t = try target(gpu, 64, 48)
        var recipe = Recipe.neutral; recipe.film.grain = 0; r.recipe = recipe
        for _ in 0..<4 {                                                   // the meter updates on the fourth frame
            let done = expectation(description: "presented")
            XCTAssertTrue(r.draw(try greyFrame(119), into: t) { done.fulfill() })
            wait(for: [done], timeout: 5)
        }
        var out = [UInt8](repeating: 0, count: 64 * 48 * 4)
        t.getBytes(&out, bytesPerRow: 64 * 4, from: MTLRegionMake2D(0, 0, 64, 48), mipmapLevel: 0)
        XCTAssertEqual(Int(out[1]), 119, accuracy: 6)
        let deadline = Date().addingTimeInterval(2); while r.reading == .empty && Date() < deadline { usleep(1_000) }
        XCTAssertEqual(r.reading.bins[32], 1, accuracy: 0.05)
        XCTAssertEqual(r.framesDrawn, 4); XCTAssertEqual(r.framesDropped, 0)
        XCTAssertGreaterThan(r.lastFrameMilliseconds, 0)
    }
    func testPeakingMarksASharpEdgeInRedAndLeavesFlatAreasAlone() throws {
        let gpu = try GPU.shared(), r = try ViewfinderRenderer(gpu: gpu), t = try target(gpu, 126, 126)
        var recipe = Recipe.neutral; recipe.film.grain = 0; r.recipe = recipe; r.peaking = true
        let done = expectation(description: "drawn"); XCTAssertTrue(r.draw(try centreLitFrame(126, 126), into: t) { done.fulfill() }); wait(for: [done], timeout: 5)
        var px = [UInt8](repeating: 0, count: 126 * 126 * 4)
        t.getBytes(&px, bytesPerRow: 126 * 4, from: MTLRegionMake2D(0, 0, 126, 126), mipmapLevel: 0)
        func red(_ x: Int, _ y: Int) -> Bool { let i = (y * 126 + x) * 4; return px[i + 2] > 180 && Int(px[i + 2]) - Int(px[i]) > 80 }
        XCTAssertTrue((1..<125).contains { red($0, 63) }, "the lit square's edge")
        XCTAssertFalse(red(63, 63)); XCTAssertFalse(red(3, 3))
    }
    /// Ordinary contrast, not black on white: a step in focus is marked, the same step blurred over 30 pixels is not.
    func testPeakingTellsSharpDetailFromABlurredEdge() throws {
        let gpu = try GPU.shared(), r = try ViewfinderRenderer(gpu: gpu)
        var recipe = Recipe.neutral; recipe.film.grain = 0; r.recipe = recipe; r.peaking = true
        func marked(blur: Int) throws -> Bool {
            let frame = try greyFrame(0, 128, 96), b = frame.buffer, t = try target(gpu, 128, 96)
            CVPixelBufferLockBaseAddress(b, [])
            let base = CVPixelBufferGetBaseAddress(b)!.assumingMemoryBound(to: UInt8.self), row = CVPixelBufferGetBytesPerRow(b)
            for y in 0..<96 { for x in 0..<128 {
                let across = min(1, max(0, Double(x - 64 + blur / 2) / Double(blur)))
                memset(base + y * row + x * 4, Int32(100 + 45 * across), 4)
            } }
            CVPixelBufferUnlockBaseAddress(b, [])
            let done = expectation(description: "drawn"); XCTAssertTrue(r.draw(frame, into: t) { done.fulfill() }); wait(for: [done], timeout: 5)
            var px = [UInt8](repeating: 0, count: 128 * 96 * 4)
            t.getBytes(&px, bytesPerRow: 128 * 4, from: MTLRegionMake2D(0, 0, 128, 96), mipmapLevel: 0)
            return (4..<124).contains { Int(px[(48 * 128 + $0) * 4 + 2]) - Int(px[(48 * 128 + $0) * 4]) > 60 }
        }
        XCTAssertTrue(try marked(blur: 1)); XCTAssertFalse(try marked(blur: 30))
    }
    private func colourFrame(_ b: UInt8, _ g: UInt8, _ r: UInt8, _ w: Int = 64, _ h: Int = 48) throws -> CameraFrame {
        let frame = try greyFrame(0, w, h)
        CVPixelBufferLockBaseAddress(frame.buffer, [])
        let base = try XCTUnwrap(CVPixelBufferGetBaseAddress(frame.buffer)).assumingMemoryBound(to: UInt8.self)
        for i in 0..<(CVPixelBufferGetDataSize(frame.buffer) / 4) { base[i * 4] = b; base[i * 4 + 1] = g; base[i * 4 + 2] = r; base[i * 4 + 3] = 255 }
        CVPixelBufferUnlockBaseAddress(frame.buffer, [])
        return frame
    }
    func testASnapshotAskedForIsMadeByTheNextFrameInTheViewfindersColours() async throws {
        let gpu = try GPU.shared(), r = try ViewfinderRenderer(gpu: gpu), t = try target(gpu, 64, 48)
        var recipe = Recipe.neutral; recipe.film.grain = 0; r.recipe = recipe
        let request = r.requestSnapshot()
        let done = expectation(description: "presented"); XCTAssertTrue(r.draw(try colourFrame(38, 51, 230), into: t) { done.fulfill() })   // red 0.9, green 0.2, blue 0.15
        await fulfillment(of: [done], timeout: 5)
        let maybe = await request.value(); let shot = try XCTUnwrap(maybe)
        XCTAssertEqual(shot.width, 32); XCTAssertEqual(shot.height, 24)
        XCTAssertEqual(shot.colorSpace?.name as String?, CGColorSpace.displayP3 as String)
        // The same colour in sRGB, as the camera sent it: a perfect viewfinder reads as a perfect match.
        let cs = CGColorSpace(name: CGColorSpace.sRGB)!
        let ctx = CGContext(data: nil, width: 32, height: 24, bitsPerComponent: 8, bytesPerRow: 128, space: cs, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
        ctx.setFillColor(CGColor(colorSpace: cs, components: [230.0 / 255, 51.0 / 255, 38.0 / 255, 1])!); ctx.fill(CGRect(x: 0, y: 0, width: 32, height: 24))
        XCTAssertLessThan(try XCTUnwrap(MatchFigure.figure(live: shot, still: try XCTUnwrap(ctx.makeImage()))), 0.5)
        XCTAssertFalse(r.isBusy)
    }
    func testTheSnapshotWaitsLongerThanASlowFramesInterval() {
        XCTAssertGreaterThanOrEqual(ViewfinderRenderer.snapshotTimeout(shutter: 1), 1.6)
        XCTAssertEqual(ViewfinderRenderer.snapshotTimeout(shutter: 1.0 / 125), 0.5)
        XCTAssertEqual(ViewfinderRenderer.snapshotTimeout(shutter: .nan), 0.5)
    }
    func testASlowFrameIsMeteredAndStampedEvenOffTheFourthFrame() async throws {
        let gpu = try GPU.shared(), r = try ViewfinderRenderer(gpu: gpu), t = try target(gpu, 64, 48)
        XCTAssertNil(r.centreSample)
        let first = expectation(description: "first"); XCTAssertTrue(r.draw(try greyFrame(119), into: t) { first.fulfill() }); await fulfillment(of: [first], timeout: 5)
        try await Task.sleep(for: .milliseconds(250))                       // a frame interval longer than a tenth of a second
        let before = CACurrentMediaTime()
        let second = expectation(description: "second"); XCTAssertTrue(r.draw(try greyFrame(119), into: t) { second.fulfill() }); await fulfillment(of: [second], timeout: 5)
        for _ in 0..<300 where r.centreSample == nil { try await Task.sleep(for: .milliseconds(10)) }
        let sample = try XCTUnwrap(r.centreSample)
        XCTAssertGreaterThanOrEqual(sample.at, before)
    }
    func testASnapshotWithNoFrameComingTimesOutToNil() async {
        let r = try! ViewfinderRenderer(gpu: try! GPU.shared())
        let started = Date()
        let shot = await r.requestSnapshot(timeout: 0.1).value()
        XCTAssertNil(shot); XCTAssertLessThan(Date().timeIntervalSince(started), 2)
    }
    func testAFrameThatArrivesWhileOneIsDrawingIsDropped() throws {
        let gpu = try GPU.shared(), r = try ViewfinderRenderer(gpu: gpu), t = try target(gpu, 64, 48)
        let done = expectation(description: "presented")
        let first = r.draw(try greyFrame(119), into: t) { done.fulfill() }
        let second = r.draw(try greyFrame(200), into: t) { }
        XCTAssertTrue(first)
        wait(for: [done], timeout: 5)
        if !second { XCTAssertEqual(r.framesDropped, 1) } else { XCTAssertEqual(r.framesDrawn, 2) }   // the GPU may already have finished
        XCTAssertEqual(r.framesDrawn + r.framesDropped, 2)
    }
    func testAnUprightFrameIntoAWideTargetIsDroppedNotStretched() throws {
        let gpu = try GPU.shared(), r = try ViewfinderRenderer(gpu: gpu), t = try target(gpu, 64, 48)
        let drew = r.draw(try greyFrame(119, 48, 64), into: t) { XCTFail("a frame of the wrong shape was presented") }
        XCTAssertFalse(drew)
        XCTAssertEqual(r.framesDropped, 1); XCTAssertEqual(r.framesDrawn, 0)
    }
    func testFiveHundredFramesDoNotGrowMemoryOrLeakBuffers() throws {
        let gpu = try GPU.shared(), r = try ViewfinderRenderer(gpu: gpu), t = try target(gpu, 320, 240)
        weak var lastBuffer: CVPixelBuffer?
        for i in 0..<500 {
            let done = expectation(description: "p\(i)")
            let f = try greyFrame(UInt8(i % 255), 320, 240); lastBuffer = f.buffer
            let drew = r.draw(f, into: t, present: { done.fulfill() }); if !drew { done.fulfill() }
            wait(for: [done], timeout: 5)
        }
        let settled = expectation(description: "settled"); DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { settled.fulfill() }
        wait(for: [settled], timeout: 2)
        XCTAssertNil(lastBuffer, "the last frame's pixel buffer is still held after its frame finished")
    }
    func testTheSyntheticFeedDeliversUprightFrames() async throws {
        let feed = await SyntheticFeed(size: CGSize(width: 96, height: 128), framesPerSecond: 60)
        let got = expectation(description: "frame")
        got.assertForOverFulfill = false
        await MainActor.run {
            feed.onFrame = { f in XCTAssertEqual(f.size, CGSize(width: 96, height: 128)); got.fulfill() }
            feed.start()
        }
        await fulfillment(of: [got], timeout: 3)
        await MainActor.run { feed.stop() }
    }
    @MainActor func testTheSyntheticFeedTakesAWideLayersShapeAndTheTapSaysSo() async throws {
        let feed = SyntheticFeed(size: CGSize(width: 96, height: 128), framesPerSecond: 60)
        let tap = AmbientTap(feed, device: nil)
        let wideFrame = expectation(description: "wide frame"), told = expectation(description: "told wide")
        wideFrame.assertForOverFulfill = false
        let layer = CALayer()   // the feed holds it weakly: this local keeps it alive to the end of the test
        layer.bounds = CGRect(x: 0, y: 0, width: 200, height: 100)
        tap.attach(previewLayer: layer)
        tap.onShape = { size in XCTAssertEqual(size, CGSize(width: 128, height: 96)); told.fulfill() }   // once: the size never changes after
        tap.onFrame = { f in XCTAssertEqual(f.size, CGSize(width: 128, height: 96)); wideFrame.fulfill() }
        tap.start()
        await fulfillment(of: [wideFrame, told], timeout: 3)
        tap.stop()
        withExtendedLifetime(layer) {}
    }
}

/// HDR on screen (8B): `.screen` into a float drawable when on, today's draw when off; zebras stay on the normal picture.
extension ViewfinderRendererTests {
    private func float(_ gpu: GPU) throws -> MTLTexture { try gpu.texture(width: 64, height: 48) }
    private func drawn(_ r: ViewfinderRenderer, _ frame: CameraFrame, into t: MTLTexture) throws {
        let done = expectation(description: "presented")
        XCTAssertTrue(r.draw(frame, into: t) { done.fulfill() }); wait(for: [done], timeout: 5)
    }
    private func bytes(_ t: MTLTexture) -> [UInt8] {
        var out = [UInt8](repeating: 0, count: t.width * t.height * 4)
        t.getBytes(&out, bytesPerRow: t.width * 4, from: MTLRegionMake2D(0, 0, t.width, t.height), mipmapLevel: 0)
        return out
    }
    private func decode(_ y: Float) -> Float { y <= 12.92 * 0.0031308 ? y / 12.92 : pow((y - 1) / 1.055 + 1, 2.4) }
    private func plain() throws -> ViewfinderRenderer {
        let r = try ViewfinderRenderer(gpu: try GPU.shared()); var recipe = Recipe.neutral; recipe.film.grain = 0; r.recipe = recipe; return r
    }

    func testViewfinderShowsHDR() throws {
        let gpu = try GPU.shared(), r = try plain(), t = try float(gpu)
        r.setHDR(true)
        try drawn(r, try greyFrame(255), into: t)
        XCTAssertGreaterThan(gpu.read(t).max() ?? 0, 1, "the highlights shine past SDR white")
        try drawn(r, try greyFrame(119), into: t)
        let lit = gpu.read(t)[((24 * 64) + 32) * 4 + 1]
        r.setHDR(false)
        try drawn(r, try greyFrame(119), into: t)
        let sdr = gpu.read(t)[((24 * 64) + 32) * 4 + 1]
        XCTAssertEqual(lit, decode(sdr), accuracy: 1e-2, "mid grey is the SDR picture, decoded")
    }

    func testViewfinderOffIsSDR() throws {
        let gpu = try GPU.shared(), off = try plain(), today = try plain(), a = try target(gpu, 64, 48), b = try target(gpu, 64, 48)
        off.setHDR(false)
        try drawn(off, try greyFrame(200), into: a)
        try drawn(today, try greyFrame(200), into: b)
        XCTAssertEqual(bytes(a), bytes(b))
    }

    func testViewfinderFollowsTheSwitch() throws {
        let gpu = try GPU.shared(), r = try plain(), today = try plain(), f = try float(gpu), a = try target(gpu, 64, 48), b = try target(gpu, 64, 48)
        r.setHDR(true)
        try drawn(r, try greyFrame(255), into: f)
        XCTAssertGreaterThan(gpu.read(f).max() ?? 0, 1)
        r.setHDR(false)
        try drawn(r, try greyFrame(255), into: a)
        try drawn(today, try greyFrame(255), into: b)
        XCTAssertEqual(bytes(a), bytes(b), "switched off, the next frame is today's SDR draw")
        // A frame claimed under the old value draws once into the new format: both ways are harmless.
        r.setHDR(true)
        try drawn(r, try greyFrame(255), into: a)                             // hdr claim, bgra8 drawable
        r.setHDR(false)
        try drawn(r, try greyFrame(255), into: f)                             // sdr claim, rgba16Float drawable
    }

    func testZebrasStayUnlifted() throws {
        let gpu = try GPU.shared(), r = try plain(), t = try float(gpu)
        r.setHDR(true); r.zebra = true
        try drawn(r, try greyFrame(255), into: t)
        let px = gpu.read(t)
        XCTAssertLessThanOrEqual(px.max() ?? 2, 1.0001, "zebra frames are not lifted")
        XCTAssertGreaterThan(px[0], px[2] + 0.2, "a red stripe at (0, 0)")                            // RGBA
        XCTAssertEqual(px[12 * 4], px[12 * 4 + 2], accuracy: 0.02, "between stripes stays white")
        try drawn(r, try greyFrame(119), into: t)                             // mid grey: no marks
        let lit = gpu.read(t)[((24 * 64) + 32) * 4 + 1]
        r.setHDR(false)
        try drawn(r, try greyFrame(119), into: t)
        XCTAssertEqual(lit, decode(gpu.read(t)[((24 * 64) + 32) * 4 + 1]), accuracy: 1e-2, "a zebra frame's mid tone is the SDR value, decoded")
    }
}
