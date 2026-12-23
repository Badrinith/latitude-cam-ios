import XCTest
import QuartzCore
@testable import LatitudeKit
@testable import Latitude2

@MainActor
final class EditorRendererTests: XCTestCase {
    private var store: NegativeStore!, developer: Developer!

    override func setUp() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        store = try NegativeStore(root: root)
        developer = try Developer(gpu: try GPU.shared(), store: store)
    }
    private func add(_ file: URL) async throws -> UUID {
        let n = Negative(id: UUID(), rollID: UUID(), shotAt: Date(), recipe: .neutral, layers: [.processed], processed: true, photosAssetID: nil)
        try await store.add(n, files: [.processed: file]); return n.id
    }
    private func grey() async throws -> UUID {
        try await add(try ProcessedHEIF.grey(119, w: 640, h: 480, in: FileManager.default.temporaryDirectory))
    }
    private func renderer() throws -> EditorRenderer { EditorRenderer(developer: developer, gpu: try GPU.shared()) }
    private func exposure(_ e: Double) -> Recipe { var r = Recipe.neutral; r.exposure = e; return r }

    func testFiftyQuickChangesDrawTheLastAndFew() async throws {
        let id = try await grey(), r = try renderer()
        await r.open(id, source: .processed, longEdge: 512)
        await r.idle()
        let before = r.renders
        for i in 1...50 { r.show(exposure(Double(i) / 100)) }
        await r.idle()
        XCTAssertEqual(r.lastDrawn?.exposure, 0.50)
        XCTAssertLessThanOrEqual(r.renders - before, 3)
    }

    func testAChangeBeforeOpenIsDrawnAfter() async throws {
        let id = try await grey(), r = try renderer()
        r.show(exposure(1))
        XCTAssertEqual(r.renders, 0)
        await r.open(id, source: .processed, longEdge: 256)
        await r.idle()
        XCTAssertEqual(r.lastDrawn?.exposure, 1)
        XCTAssertEqual(r.renders, 1)
    }

    func testAnUnreadableNegativeFails() async throws {
        let junk = FileManager.default.temporaryDirectory.appendingPathComponent("junk-\(UUID()).heic")
        try Data("not an image".utf8).write(to: junk)
        let id = try await add(junk), r = try renderer()
        r.show(.neutral)
        await r.open(id, source: .processed, longEdge: 256)
        await r.idle()
        XCTAssertEqual(r.state, .failed)
        XCTAssertNil(r.lastDrawn)
    }

    func testLumaIsMadeOncePerOpenAndNilBeforeOne() async throws {
        let id = try await grey(), r = try renderer()
        let none = await r.luma()
        XCTAssertNil(none)
        await r.open(id, source: .processed, longEdge: 256)
        let a0 = await r.luma(), b0 = await r.luma()
        let a = try XCTUnwrap(a0), b = try XCTUnwrap(b0)
        XCTAssertEqual(a.values.count, a.width * a.height)
        XCTAssertEqual(a.values.withUnsafeBufferPointer { $0.baseAddress }, b.values.withUnsafeBufferPointer { $0.baseAddress })   // the cached one
        await r.open(id, source: .processed, longEdge: 256)
        let c0 = await r.luma()
        let c = try XCTUnwrap(c0)
        XCTAssertNotEqual(a.values.withUnsafeBufferPointer { $0.baseAddress }, c.values.withUnsafeBufferPointer { $0.baseAddress })   // a fresh one
        XCTAssertEqual(a.values, c.values)
    }

    func testOpenGivesTheAsShotWhite() async throws {
        let id = try await grey(), r = try renderer()
        XCTAssertEqual(r.state, .opening)
        await r.open(id, source: .processed, longEdge: 256)
        XCTAssertEqual(r.state, .ready(asShot: .d65))
    }

    private func layer(_ w: Int, _ h: Int) throws -> CAMetalLayer {
        let l = CAMetalLayer()
        l.device = try GPU.shared().device
        l.pixelFormat = .rgba16Float
        l.framebufferOnly = false
        l.drawableSize = CGSize(width: w, height: h)
        return l
    }

    func testAttachDuringARenderEndsOnTheNewest() async throws {
        let id = try await grey(), r = try renderer()
        await r.open(id, source: .processed, longEdge: 256)
        r.show(exposure(0.1)); await r.idle()
        r.show(exposure(0.2))                       // on the GPU now
        r.attach(try layer(64, 48))
        await r.idle()
        XCTAssertEqual(r.lastDrawn?.exposure, 0.2)
    }

    func testALayerWithASizeIsDrawn() async throws {
        let id = try await grey(), r = try renderer()
        await r.open(id, source: .processed, longEdge: 256)
        r.attach(try layer(64, 48))
        r.show(exposure(0.3)); await r.idle()
        XCTAssertEqual(r.renders, 1)
        XCTAssertEqual(r.lastDrawn?.exposure, 0.3)
    }

    func testAZeroSizeLayerWaitsThenDrawsOnceSized() async throws {
        let id = try await grey(), r = try renderer(), l = try layer(0, 0)
        await r.open(id, source: .processed, longEdge: 256)
        r.attach(l)
        r.show(exposure(0.4))
        XCTAssertEqual(r.renders, 0)
        l.drawableSize = CGSize(width: 64, height: 48)    // no attach: the renderer must retry by itself
        await r.idle()
        XCTAssertEqual(r.renders, 1)
        XCTAssertEqual(r.lastDrawn?.exposure, 0.4)
    }

    func testASecondOpenIgnoresTheFirstsLateResult() async throws {
        let good = try await grey(), r = try renderer()
        let junk = FileManager.default.temporaryDirectory.appendingPathComponent("junk-\(UUID()).heic")
        try Data("not an image".utf8).write(to: junk)
        let bad = try await add(junk)
        let first = Task { await r.open(good, source: .processed, longEdge: 512) }
        await Task.yield()                                 // the first open is decoding
        await r.open(bad, source: .processed, longEdge: 256)
        await first.value
        await r.idle()
        XCTAssertEqual(r.state, .failed)
        XCTAssertNil(r.lastDrawn)
    }

    func testLensCorrectionChangeReopens() async throws {
        let id = try await grey(), r = try renderer()
        await r.open(id, source: .processed, longEdge: 256)
        r.show(.neutral); await r.idle()
        XCTAssertEqual(r.opens, [true])
        r.show(exposure(0.2)); await r.idle()
        XCTAssertEqual(r.opens, [true])                       // not a lens change: no second open
        var off = exposure(0.2); off.optics.lensCorrection = false
        r.show(off)
        await r.reopening?.value
        await r.idle()
        XCTAssertEqual(r.opens, [true, false])
        XCTAssertEqual(r.state, .ready(asShot: .d65))
        XCTAssertEqual(r.sizeRequests, [false])               // the size is asked for again with the new flag
        XCTAssertNotNil(r.reopenedSize)
        XCTAssertEqual(r.lastDrawn, off)                      // the recipe shown is drawn on the new open
    }

    func testHoldingCompareWithLensCorrectionOffStartsNoSecondOpen() async throws {
        let id = try await grey(), r = try renderer()
        var off = Recipe.neutral; off.optics.lensCorrection = false
        let n = Negative(id: id, rollID: UUID(), shotAt: Date(), recipe: off, layers: [.processed], processed: true, photosAssetID: nil)
        let darkroom = try Darkroom(root: FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString), library: MemoryPhotoLibrary())
        let m = EditorModel(negative: n, darkroom: darkroom)
        m.change { $0.exposure = 0.5 }
        r.show(m.shown)
        await r.open(id, source: .processed, longEdge: 256, lensCorrection: false)
        m.comparing = true
        r.show(m.shown); await r.idle()
        m.comparing = false
        r.show(m.shown); await r.idle()
        XCTAssertNil(r.reopening)
        XCTAssertEqual(r.opens, [false])
    }

    func testALateResultFromTheOldLensOpenIsDropped() async throws {
        let id = try await grey(), r = try renderer()
        let first = Task { await r.open(id, source: .processed, longEdge: 512) }
        await Task.yield()
        var off = Recipe.neutral; off.optics.lensCorrection = false
        r.show(off)
        await r.reopening?.value
        await first.value
        await r.idle()
        XCTAssertEqual(r.opens, [true, false])
        XCTAssertEqual(r.lastDrawn, off)
    }

    /// Builder's call 12: a render with 45 spots completes (and logs its time once); the wall time is printed for the owner's check.
    func testFortyFiveSpotsRenderInTheEditor() async throws {
        let id = try await grey(), r = try renderer()
        await r.open(id, source: .processed, longEdge: 1024)
        var recipe = exposure(0.2)
        recipe.spots = (0..<45).map { i in
            RetouchSpot(kind: i % 2 == 0 ? .heal : .clone, x: 0.1 + 0.018 * Double(i), y: 0.2 + 0.01 * Double(i % 30), sx: 0.5, sy: 0.8, radius: 0.02)
        }
        let t = ContinuousClock.now
        r.show(recipe); await r.idle()
        let took = t.duration(to: .now)
        print("RETOUCH40 45 spots, 1024 px editor render: \(took)")
        XCTAssertEqual(r.lastDrawn, recipe)
        XCTAssertLessThan(took, .seconds(5))
    }

    func testExposureChangesTheOffscreenPicture() async throws {
        let id = try await grey(), r = try renderer(), gpu = try GPU.shared()
        await r.open(id, source: .processed, longEdge: 64)
        func centre() throws -> Float {
            let t = try XCTUnwrap(r.offscreen), px = gpu.read(t)
            return px[((t.height / 2) * t.width + t.width / 2) * 4]
        }
        r.show(exposure(0)); await r.idle()
        let flat = try centre()
        r.show(exposure(1)); await r.idle()
        XCTAssertGreaterThan(try centre(), flat + 0.05)
    }

    func testThumbnailsComeFromTheOpenNegativeInOneDecode() async throws {
        let id = try await grey(), r = try renderer()
        await r.open(id, source: .processed, longEdge: 256)
        try FileManager.default.removeItem(at: try await store.url(for: .processed, of: id))   // a second decode would fail
        let opened = RawDecoder.filesOpened.withLock { $0 }
        let recipes = FilmStock.all.map { s -> Recipe in var x = Recipe.neutral; x.film = .picking(s); x.film.grain = 0; return x }
        let thumbs = await r.thumbnails(recipes, longEdge: 96)
        XCTAssertEqual(RawDecoder.filesOpened.withLock { $0 } - opened, 0)
        XCTAssertEqual(thumbs.count, FilmStock.all.count)
        XCTAssertTrue(thumbs.allSatisfy { $0 != nil })
        XCTAssertEqual(thumbs.compactMap { $0.map { max($0.width, $0.height) } }, Array(repeating: 96, count: FilmStock.all.count))
    }

    func testThumbnailsBeforeOpenAreNil() async throws {
        let r = try renderer()
        let thumbs = await r.thumbnails([.neutral, .neutral], longEdge: 64)
        XCTAssertEqual(thumbs.count, 2)
        XCTAssertTrue(thumbs.allSatisfy { $0 == nil })
    }

    private func centre(_ image: CGImage?) throws -> [UInt8] {
        let img = try XCTUnwrap(image)
        var px = [UInt8](repeating: 0, count: 4)
        let ctx = try XCTUnwrap(CGContext(data: &px, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4,
                                          space: CGColorSpace(name: CGColorSpace.displayP3)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue))
        ctx.draw(img, in: CGRect(x: -img.width / 2, y: -img.height / 2, width: img.width, height: img.height))
        return Array(px[0..<3])
    }

    func testTwoStocksGiveDifferentThumbnails() async throws {
        let id = try await grey(), r = try renderer()
        await r.open(id, source: .processed, longEdge: 256)
        let recipes = ["neutral-200", "umber-100"].map { s -> Recipe in var x = Recipe.neutral; x.film = .picking(.stock(id: s)); x.film.grain = 0; return x }
        let thumbs = await r.thumbnails(recipes, longEdge: 64)
        let neutral = try centre(thumbs[0]), sepia = try centre(thumbs[1])
        XCTAssertNotEqual(neutral, sepia)
        XCTAssertGreaterThan(sepia[0], sepia[2])            // sepia is warm on a grey frame
    }

    func testThumbnailsAreNilWhenAnotherFrameOpensFirst() async throws {
        let first = try await grey(), second = try await grey(), r = try renderer()
        await r.open(first, source: .processed, longEdge: 256)
        let recipes = FilmStock.all.map { s -> Recipe in var x = Recipe.neutral; x.film = .picking(s); x.film.grain = 0; return x }
        // The second frame opens after the thumbnails are rendered and before they are handed back: the race, made certain.
        r.thumbnailsRendered = { await r.open(second, source: .processed, longEdge: 256) }
        let thumbs = await r.thumbnails(recipes, longEdge: 96)
        XCTAssertEqual(thumbs.count, FilmStock.all.count)
        XCTAssertTrue(thumbs.allSatisfy { $0 == nil })
    }
}

extension EditorRendererTests {
    /// The offscreen and thumbnail targets take the canvas's shape: an odd quarter turn swaps it rather than stretching.
    @MainActor func testTheCanvasSizeFollowsAQuarterTurn() {
        let full = CGSize(width: 4000, height: 3000)
        XCTAssertTrue(EditorRenderer.canvasSize(Crop(), fullSize: full, longEdge: 400) == (400, 300))
        XCTAssertTrue(EditorRenderer.canvasSize(Crop(quarterTurns: 1), fullSize: full, longEdge: 400) == (300, 400))
        // The crop's window does not change the canvas: it shows the whole box.
        XCTAssertTrue(EditorRenderer.canvasSize(Crop(aspect: .square, rect: CGRect(x: 0.2, y: 0, width: 0.6, height: 1)), fullSize: full, longEdge: 400) == (400, 300))
    }

    func testTheOverlayRedraws() async throws {
        let id = try await grey(), r = try renderer(), gpu = try GPU.shared()
        await r.open(id, source: .processed, longEdge: 64)
        var mask = Mask(kind: .brightness); mask.low = 0; mask.high = 1    // selects every pixel
        var recipe = Recipe.neutral; recipe.masks = [mask]
        r.show(recipe); await r.idle()
        let plain = gpu.read(try XCTUnwrap(r.offscreen)), renders = r.renders
        r.show(recipe, mask: mask.id); await r.idle()
        XCTAssertEqual(r.renders, renders + 1)
        XCTAssertNotEqual(gpu.read(try XCTUnwrap(r.offscreen)), plain)
    }

    // After an undo or a delete the screen can pass a mask id the recipe no longer holds: no overlay, the picture as plain.
    func testAStaleOverlayIdDrawsThePlainPicture() async throws {
        let id = try await grey(), r = try renderer(), gpu = try GPU.shared()
        await r.open(id, source: .processed, longEdge: 64)
        var mask = Mask(kind: .brightness); mask.low = 0; mask.high = 1
        var recipe = Recipe.neutral; recipe.masks = [mask]
        r.show(recipe); await r.idle()
        let plain = gpu.read(try XCTUnwrap(r.offscreen))
        r.show(recipe, mask: UUID()); await r.idle()
        XCTAssertEqual(gpu.read(try XCTUnwrap(r.offscreen)), plain)
        recipe.masks = []
        r.show(recipe, mask: mask.id); await r.idle()
        XCTAssertEqual(r.lastDrawn, recipe)
    }
}

/// Plan 7B, Task 4: the editor makes the frame's mattes once, after its first picture, and redraws with them.
final class SubjectFinderFake: SubjectFinder, @unchecked Sendable {     // test-only; guarded by the lock
    private let lock = NSLock(); private var count = 0
    var calls: Int { lock.withLock { count } }
    func matte(of image: CGImage) async throws -> CGImage? {
        lock.withLock { count += 1 }
        let ctx = CGContext(data: nil, width: image.width, height: image.height, bitsPerComponent: 8, bytesPerRow: image.width,
                            space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue)!
        ctx.setFillColor(gray: 1, alpha: 1); ctx.fill(CGRect(x: 0, y: 0, width: image.width, height: image.height))
        return ctx.makeImage()
    }
}

extension EditorRendererTests {
    func testTheSubjectIsFoundOnceAndRedraws() async throws {
        let id = try await grey(), r = try renderer(), gpu = try GPU.shared(), finder = SubjectFinderFake()
        let maker = MatteMaker(gpu: gpu, store: store, developer: developer, finder: finder)
        var mask = Mask(kind: .subject); mask.local.exposure = 1
        var recipe = Recipe.neutral; recipe.masks = [mask]
        XCTAssertEqual(r.subject, .notAsked)
        r.show(recipe)
        await r.open(id, source: .processed, longEdge: 64); await r.idle()
        let before = gpu.read(try XCTUnwrap(r.offscreen)), renders = r.renders
        XCTAssertEqual(r.lastDrawn, recipe, "drawn before the subject is found")
        let negative = try await store.negative(id)
        await r.findMattes(for: negative, recipe: recipe, with: maker); await r.idle()
        XCTAssertEqual(r.subject, .ready); XCTAssertFalse(r.hasDepth)
        XCTAssertNotNil(r.mattes.subject); XCTAssertNil(r.mattes.depth)
        XCTAssertGreaterThan(r.renders, renders)
        XCTAssertNotEqual(gpu.read(try XCTUnwrap(r.offscreen)), before, "the Subject mask now selects the picture")
        await r.findMattes(for: negative, recipe: recipe, with: maker)
        XCTAssertEqual(finder.calls, 1, "once per editor session")
    }

    /// Vision runs only once a Subject mask asks for it: opening a frame without one never calls the finder.
    func testTheSubjectWaitsForASubjectMask() async throws {
        let id = try await grey(), r = try renderer(), gpu = try GPU.shared(), finder = SubjectFinderFake()
        let maker = MatteMaker(gpu: gpu, store: store, developer: developer, finder: finder), negative = try await store.negative(id)
        var recipe = Recipe.neutral; recipe.masks = [Mask(kind: .brightness), Mask(kind: .depth)]
        await r.open(id, source: .processed, longEdge: 64)
        await r.findMattes(for: negative, recipe: recipe, with: maker); await r.idle()
        XCTAssertEqual(finder.calls, 0)
        XCTAssertEqual(r.subject, .notAsked, "not finding: nothing asked for it")
        XCTAssertNil(r.mattes.subject)
        recipe.masks.append(Mask(kind: .subject))
        await r.findMattes(for: negative, recipe: recipe, with: maker); await r.idle()
        XCTAssertEqual(finder.calls, 1)
        XCTAssertEqual(r.subject, .ready)
    }
}

/// HDR on screen (8B): `hdr` draws `.screen`, its highlights past 1; off draws as today.
extension EditorRendererTests {
    func testEditorShowsHDR() async throws {
        let gpu = try GPU.shared()
        let id = try await add(try ProcessedHEIF.grey(250, w: 640, h: 480, in: FileManager.default.temporaryDirectory))
        let today = try renderer(), r = try renderer()
        await today.open(id, source: .processed, longEdge: 64); today.show(.neutral); await today.idle()
        await r.open(id, source: .processed, longEdge: 64); r.show(.neutral); await r.idle()
        let sdr = gpu.read(try XCTUnwrap(today.offscreen))
        r.hdr = true; await r.idle()
        XCTAssertGreaterThan(gpu.read(try XCTUnwrap(r.offscreen)).max() ?? 0, 1, "setting hdr redraws, brighter than SDR white")
        r.hdr = false; await r.idle()
        XCTAssertEqual(gpu.read(try XCTUnwrap(r.offscreen)), sdr, "off draws exactly as today")
    }
}
