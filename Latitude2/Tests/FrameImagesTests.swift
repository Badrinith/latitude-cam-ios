import XCTest
import UniformTypeIdentifiers
import ImageIO
import CoreGraphics
import LatitudeKit
@testable import Latitude2

final class FrameImagesTests: XCTestCase {
    private var root: URL!, cache: URL!
    private var store: NegativeStore!, developer: Developer!, roll: UUID!

    override func setUp() async throws {
        root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        cache = root.appendingPathComponent("cache")
        store = try NegativeStore(root: root.appendingPathComponent("store"))
        developer = try Developer(gpu: try GPU.shared(), store: store)
        roll = UUID()
    }
    private func add(_ file: URL) async throws -> UUID {
        let n = Negative(id: UUID(), rollID: roll, shotAt: Date(), recipe: .neutral, layers: [.processed], processed: true, photosAssetID: nil)
        try await store.add(n, files: [.processed: file]); return n.id
    }
    private func grey(_ v: UInt8) throws -> URL { try ProcessedHEIF.grey(v, w: 640, h: 480, in: FileManager.default.temporaryDirectory) }
    private func images() -> FrameImages { FrameImages(developer: developer, store: store, cacheFolder: cache) }

    /// A newly shipped profile changes the decode, so it must change the key; an empty list leaves the key as it was.
    func testTheCacheKeyFollowsTheShippedProfiles() async {
        let id = UUID()
        let plain = FrameImages(developer: developer, store: store, cacheFolder: cache, profiles: [])
        let a = await plain.key(id, 256, .neutral, .sensorRAW), none = try? XCTUnwrap(a)
        XCTAssertEqual(none, "\(id.uuidString)-256-\(FrameImages.digest(.neutral)!)-d\(FrameImages.developVersion)-sensorRAW")
        let p = CameraProfile(model: "M", lens: "L", kind: .sensorRAW, matrix: [1, 0, 0, 0, 1, 0, 0, 0, 1], meanDeltaE: 1, worstDeltaE: 2, shots: 3, fitted: "2026-01-02")
        var q = p; q.matrix[0] = 0.9
        let with = FrameImages(developer: developer, store: store, cacheFolder: cache, profiles: [p])
        let again = FrameImages(developer: developer, store: store, cacheFolder: cache, profiles: [p])
        let other = FrameImages(developer: developer, store: store, cacheFolder: cache, profiles: [q])
        let k1 = await with.key(id, 256, .neutral, .sensorRAW), k2 = await again.key(id, 256, .neutral, .sensorRAW), k3 = await other.key(id, 256, .neutral, .sensorRAW)
        XCTAssertNotEqual(k1, a)
        XCTAssertEqual(k1, k2)
        XCTAssertNotEqual(k1, k3)
    }

    /// A newly shipped film model changes a stock's render, so it must change the key; an empty list leaves the key as it was.
    func testTheCacheKeyFollowsTheShippedFilmModels() async {
        let id = UUID()
        let none = FrameImages(developer: developer, store: store, cacheFolder: cache, profiles: [], models: [])
        let a = await none.key(id, 256, .neutral, .sensorRAW)
        XCTAssertEqual(a, "\(id.uuidString)-256-\(FrameImages.digest(.neutral)!)-d\(FrameImages.developVersion)-sensorRAW")
        let line = (0..<4).map { [Double($0) - 2, 0.3 * Double($0)] }
        let m = FilmModel(stockID: "petal-160", realName: "Real 160", cleared: false, dataSheet: "Sheet", curves: .init(r: line, g: line, b: line),
                          sensitivity: [1, 0, 0, 0, 1, 0, 0, 0, 1], dye: [1, 0, 0, 0, 1, 0, 0, 0, 1], meanDeltaE: 1, worstDeltaE: 2, shots: 3,
                          passed: true, fitted: "2026-01-02")
        let with = FrameImages(developer: developer, store: store, cacheFolder: cache, profiles: [], models: [m])
        let b = await with.key(id, 256, .neutral, .sensorRAW)
        XCTAssertNotEqual(b, a)
        XCTAssertEqual(b, a.map { $0 + FrameImages.fingerprint([m], tag: "-m") })
    }

    func testDevelopsToDisplayP3AtTheLongEdgeAndKeepsTheBrightness() async throws {
        let id = try await add(try grey(119)), fi = images()
        let got = await fi.image(id, recipe: .neutral, longEdge: 256); let img = try XCTUnwrap(got)
        XCTAssertEqual(max(img.width, img.height), 256)
        XCTAssertEqual(img.colorSpace?.name as String?, CGColorSpace.displayP3 as String)
        var px = [UInt8](repeating: 0, count: 4)
        let ctx = CGContext(data: &px, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4, space: CGColorSpace(name: CGColorSpace.displayP3)!,
                            bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
        ctx.draw(img, in: CGRect(x: -img.width / 2, y: -img.height / 2, width: img.width, height: img.height))
        for c in 0..<3 { XCTAssertEqual(Double(px[c]), 119, accuracy: 6, "channel \(c)") }   // a gamma error would make this foggy or dark
    }
    /// Top half white, bottom half black: the picture must not come back upside down.
    func testThePictureComesBackTheRightWayUp() async throws {
        let cs = CGColorSpace(name: CGColorSpace.sRGB)!, w = 64, h = 48
        let ctx = try XCTUnwrap(CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4, space: cs,
                                          bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue))
        ctx.setFillColor(gray: 0, alpha: 1); ctx.fill(CGRect(x: 0, y: 0, width: w, height: h))
        ctx.setFillColor(gray: 1, alpha: 1); ctx.fill(CGRect(x: 0, y: h / 2, width: w, height: h / 2))   // CG's origin is bottom-left
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("halves-\(UUID().uuidString).heic")
        let dest = try XCTUnwrap(CGImageDestinationCreateWithURL(url as CFURL, UTType.heic.identifier as CFString, 1, nil))
        CGImageDestinationAddImage(dest, try XCTUnwrap(ctx.makeImage()), nil); XCTAssertTrue(CGImageDestinationFinalize(dest))
        let id = try await add(url)
        let got = await images().image(id, recipe: .neutral, longEdge: 64)
        let img = try XCTUnwrap(got)
        let out = try XCTUnwrap(CGContext(data: nil, width: img.width, height: img.height, bitsPerComponent: 8,
                                          bytesPerRow: img.width * 4, space: cs, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue))
        out.draw(img, in: CGRect(x: 0, y: 0, width: img.width, height: img.height))
        let px = try XCTUnwrap(out.data).assumingMemoryBound(to: UInt8.self)   // rows top first in memory
        XCTAssertGreaterThan(px[(2 * img.width + img.width / 2) * 4], 200, "top row should be white")
        XCTAssertLessThan(px[((img.height - 3) * img.width + img.width / 2) * 4], 40, "bottom row should be black")
    }
    func testACancelledWaitSkipsItsDevelop() async throws {
        let fi = images(), a = try await add(try grey(60)), b = try await add(try grey(180))
        let first = Task { await fi.image(a, recipe: .neutral, longEdge: 512) }
        let second = Task { await fi.image(b, recipe: .neutral, longEdge: 512) }
        second.cancel()
        _ = await first.value; _ = await second.value
        let runs = await fi.developsRun
        XCTAssertEqual(runs, 1)                                // the cancelled one never developed
        let later = await fi.image(b, recipe: .neutral, longEdge: 512)
        XCTAssertNotNil(later)                                 // asked again later, it develops
    }
    func testAnotherSourceIsAnotherPictureInMemoryAndOnDisk() async throws {
        let n = Negative(id: UUID(), rollID: roll, shotAt: Date(), recipe: .neutral, layers: [.processed, .proRAW], processed: false, photosAssetID: nil)
        try await store.add(n, files: [.processed: try grey(80), .proRAW: try grey(80)])
        let fi = images()
        _ = await fi.image(n.id, recipe: .neutral, source: .processed, longEdge: 128)
        _ = await fi.image(n.id, recipe: .neutral, source: .processed, longEdge: 128)
        var runs = await fi.developsRun; XCTAssertEqual(runs, 1)
        _ = await fi.image(n.id, recipe: .neutral, source: .proRAW, longEdge: 128)     // same recipe, other source: a fresh develop
        runs = await fi.developsRun; XCTAssertEqual(runs, 2)
        let fresh = images()                                        // the disk holds one entry per source
        _ = await fresh.image(n.id, recipe: .neutral, source: .sensorRAW, longEdge: 128)
        let freshRuns = await fresh.developsRun; XCTAssertEqual(freshRuns, 1, "a source never developed is not on disk")
        let files = try FileManager.default.contentsOfDirectory(atPath: cache.path).filter { $0.hasSuffix(".heic") }
        XCTAssertTrue(files.allSatisfy { $0.contains("-processed.") || $0.contains("-proRAW.") || $0.contains("-sensorRAW.") })
    }
    func testSecondCallIsCachedAndANewInstanceReadsTheDisk() async throws {
        let id = try await add(try grey(80)), fi = images()
        let first = await fi.image(id, recipe: .neutral, longEdge: 128); XCTAssertNotNil(first); _ = await fi.image(id, recipe: .neutral, longEdge: 128)
        let runs = await fi.developsRun; XCTAssertEqual(runs, 1)
        let fresh = images(); let again = await fresh.image(id, recipe: .neutral, longEdge: 128)
        XCTAssertNotNil(again); let freshRuns = await fresh.developsRun; XCTAssertEqual(freshRuns, 0)
    }
    func testUnknownAndGarbageGiveNilAndTheNextGoodOneLoads() async throws {
        let junk = FileManager.default.temporaryDirectory.appendingPathComponent("junk-\(UUID()).heic")
        try Data("not an image".utf8).write(to: junk)
        let bad = try await add(junk), good = try await add(try grey(90)), fi = images()
        let a = await fi.image(UUID(), recipe: .neutral, longEdge: 128), b = await fi.image(bad, recipe: .neutral, longEdge: 128), c = await fi.image(good, recipe: .neutral, longEdge: 128)
        XCTAssertNil(a); XCTAssertNil(b); XCTAssertNotNil(c)
    }
    /// A page opens on the largest picture in memory, and only one of the same frame and look.
    func testThePictureInHandIsTheLargestOfItsLook() async throws {
        let id = try await add(try grey(119)), fi = images()
        let none = await fi.inHand(id, recipe: .neutral, source: .processed); XCTAssertNil(none)
        _ = await fi.image(id, recipe: .neutral, source: .processed, longEdge: 64)
        _ = await fi.image(id, recipe: .neutral, source: .processed, longEdge: 128)
        let hand = await fi.inHand(id, recipe: .neutral, source: .processed); XCTAssertEqual(hand?.width, 128)
        var other = Recipe.neutral; other.film.fade = 20
        let edited = await fi.inHand(id, recipe: other, source: .processed); XCTAssertNil(edited)
        let another = await fi.inHand(UUID(), recipe: .neutral, source: .processed); XCTAssertNil(another)
    }

    /// Every place shows a photo at its own size: a smaller one is made from the larger, not developed again.
    func testASmallerPictureIsMadeFromALargerOneOfItsLook() async throws {
        let id = try await add(try grey(119)), first = images()
        _ = await first.image(id, recipe: .neutral, longEdge: 512)
        let fi = images()                                                       // as after a relaunch: only the disk has it
        let hand = await fi.inHand(id, recipe: .neutral, source: .processed); XCTAssertEqual(hand?.width, 512)
        let got = await fi.image(id, recipe: .neutral, longEdge: 128), small = try XCTUnwrap(got)
        XCTAssertEqual(max(small.width, small.height), 128)
        XCTAssertEqual(small.colorSpace?.name as String?, CGColorSpace.displayP3 as String)
        var runs = await fi.developsRun; XCTAssertEqual(runs, 0)
        _ = await fi.image(id, recipe: .neutral, longEdge: 640)                 // a larger one is not made from a smaller
        runs = await fi.developsRun; XCTAssertEqual(runs, 1)
        var other = Recipe.neutral; other.film.fade = 20
        _ = await fi.image(id, recipe: other, longEdge: 64)                     // nor one look from another
        runs = await fi.developsRun; XCTAssertEqual(runs, 2)
    }
    /// A ProRAW is slow at any size: its small picture leaves the page behind for the next one.
    func testAProRAWIsDevelopedOnceForEverySize() async throws {
        let n = Negative(id: UUID(), rollID: roll, shotAt: Date(), recipe: .neutral, layers: [.proRAW], processed: false, photosAssetID: nil)
        try await store.add(n, files: [.proRAW: try grey(80)])
        let fi = images()
        let small = await fi.image(n.id, recipe: .neutral, longEdge: 128); XCTAssertEqual(small.map { max($0.width, $0.height) }, 128)
        let other = await fi.image(n.id, recipe: .neutral, longEdge: 448); XCTAssertEqual(other.map { max($0.width, $0.height) }, 448)
        let page = await fi.image(n.id, recipe: .neutral, longEdge: 2112); XCTAssertNotNil(page)
        let runs = await fi.developsRun; XCTAssertEqual(runs, 1)
    }
    /// What was just shot is ready before the gallery is opened, and is made ready only once.
    func testAPreparedPhotoOpensWithoutADevelop() async throws {
        let id = try await add(try grey(119)), fi = images()
        await fi.prepare(id); await fi.prepare(id)
        _ = await fi.image(id, recipe: .neutral, longEdge: 448); _ = await fi.image(id, recipe: .neutral, longEdge: 2112)
        let runs = await fi.developsRun; XCTAssertEqual(runs, 1)
        let held = await fi.memoryCount; XCTAssertEqual(held, 2)
    }
    /// The photo just opened does not wait for the small ones asked for before it.
    func testTheLargestPictureGoesFirst() async throws {
        let fi = images(), page = try await add(try grey(200))
        var small: [Task<Void, Never>] = []
        for i in 0..<12 {
            let id = try await add(try grey(UInt8(40 + i * 10)))
            small.append(Task { _ = await fi.image(id, recipe: .neutral, longEdge: 128) })
        }
        _ = await fi.image(page, recipe: .neutral, longEdge: 640)
        let runs = await fi.developsRun
        for t in small { await t.value }
        let all = await fi.developsRun; XCTAssertEqual(all, 13)
        XCTAssertLessThan(runs, 13)
    }

    func testForgetRemovesTheDiskFile() async throws {
        let id = try await add(try grey(60)), fi = images()
        _ = await fi.image(id, recipe: .neutral, longEdge: 128)
        XCTAssertFalse(try FileManager.default.contentsOfDirectory(atPath: cache.path).isEmpty)
        await fi.forget(id)
        XCTAssertTrue(try FileManager.default.contentsOfDirectory(atPath: cache.path).isEmpty)
    }
    func testMemoryIsBoundedByBytesAndDropsTheOldest() async throws {
        let id = try await add(try grey(100)), limit = 2 << 20
        let fi = FrameImages(developer: developer, store: store, cacheFolder: cache, memoryLimit: limit)
        for edge in stride(from: 256, through: 640, by: 64) { _ = await fi.image(id, recipe: .neutral, longEdge: edge) }   // about 4.5 MB in all; the 640 alone is 1.2 MB
        let bytes = await fi.memoryBytes, count = await fi.memoryCount
        XCTAssertLessThanOrEqual(bytes, limit); XCTAssertGreaterThan(count, 0); XCTAssertLessThan(count, 7)
        let runs = await fi.developsRun
        _ = await fi.image(id, recipe: .neutral, longEdge: 640)                  // the newest is still held
        let after = await fi.developsRun; XCTAssertEqual(after, runs)
    }
    func testAZoomDevelopStaysOutOfMemoryAndTheFullEdgeIsRead() async throws {
        let id = try await add(try grey(100)), fi = images()
        let big = await fi.image(id, recipe: .neutral, longEdge: 1024, inMemory: false)
        XCTAssertNotNil(big)
        let held = await fi.memoryCount; XCTAssertEqual(held, 0)
        let full = await fi.fullLongEdge(id); XCTAssertEqual(full, 640)
        let none = await fi.fullLongEdge(UUID()); XCTAssertNil(none)
    }
    func testFullLongEdgeIsTheCroppedSize() async throws {
        let id = try await add(try ProcessedHEIF.grey(100, w: 4032, h: 3024, in: FileManager.default.temporaryDirectory))
        var r = Recipe.neutral; r.crop.aspect = .square
        r.crop.rect = CropGeometry.centredRect(aspect: .square, turned: false, transformedSize: CGSize(width: 4032, height: 3024))
        try await store.setRecipe(r, for: id)
        let edge = await images().fullLongEdge(id); XCTAssertEqual(edge, 3024)
    }
    private func warm() -> Recipe { var r = Recipe.neutral; r.exposure = 1; return r }

    func testEachRecipeHasItsOwnPictureAndTheFirstIsReadBackFromDisk() async throws {
        let id = try await add(try grey(100)), fi = images()
        _ = await fi.image(id, recipe: .neutral, longEdge: 128)
        _ = await fi.image(id, recipe: warm(), longEdge: 128)
        let runs = await fi.developsRun; XCTAssertEqual(runs, 2)
        let fresh = images()
        let again = await fresh.image(id, recipe: .neutral, longEdge: 128)
        XCTAssertNotNil(again); let freshRuns = await fresh.developsRun; XCTAssertEqual(freshRuns, 0)
    }
    func testTheDevelopFollowsTheRecipe() async throws {
        let id = try await add(try grey(100)), fi = images()
        let plain = await fi.image(id, recipe: .neutral, longEdge: 64), bright = await fi.image(id, recipe: warm(), longEdge: 64)
        XCTAssertGreaterThan(centre(try XCTUnwrap(bright)), centre(try XCTUnwrap(plain)) + 20)
    }
    /// Plan 7B: the gallery and the viewer draw a Subject mask with its matte; a look without Subject or Depth masks never asks the finder.
    func testASubjectMaskIsDrawnWithItsMatteAndOtherLooksNeverFindTheSubject() async throws {
        let id = try await add(try grey(100)), finder = SubjectFinderFake()
        let maker = MatteMaker(gpu: try GPU.shared(), store: store, developer: developer, finder: finder)
        let fi = FrameImages(developer: developer, store: store, cacheFolder: cache, matteMaker: maker)
        var plain = Recipe.neutral; var b = Mask(kind: .brightness); b.local.exposure = 1; plain.masks = [b]
        _ = await fi.image(id, recipe: plain, longEdge: 64)
        XCTAssertEqual(finder.calls, 0, "no Subject mask, no Vision")
        var look = Recipe.neutral; var s = Mask(kind: .subject); s.local.exposure = 1; look.masks = [s]
        let found = await fi.image(id, recipe: look, longEdge: 64)
        XCTAssertEqual(finder.calls, 1)
        let empty = await FrameImages(developer: developer, store: store, cacheFolder: root.appendingPathComponent("empty")).image(id, recipe: look, longEdge: 64)
        XCTAssertGreaterThan(centre(try XCTUnwrap(found)), centre(try XCTUnwrap(empty)) + 20, "the matte lifts the picture")
        _ = await FrameImages(developer: developer, store: store, cacheFolder: cache, matteMaker: maker).image(id, recipe: look, longEdge: 64)
        XCTAssertEqual(finder.calls, 1, "read back from disk, Vision does not run again")
    }
    /// A subject search cancelled by a scrolled-away cell leaves nothing in the cache; the next load finds the subject.
    func testACancelledSubjectSearchIsNotKept() async throws {
        let id = try await add(try grey(100)), finder = CancelledOnceFinder()
        let maker = MatteMaker(gpu: try GPU.shared(), store: store, developer: developer, finder: finder)
        let fi = FrameImages(developer: developer, store: store, cacheFolder: cache, matteMaker: maker)
        var look = Recipe.neutral; var s = Mask(kind: .subject); s.local.exposure = 1; look.masks = [s]
        let cell = Task { await fi.image(id, recipe: look, longEdge: 64) }
        while finder.calls == 0 { try await Task.sleep(for: .milliseconds(5)) }
        cell.cancel()
        _ = await cell.value
        XCTAssertTrue(try FileManager.default.contentsOfDirectory(atPath: cache.path).isEmpty, "nothing on disk")
        let held = await fi.memoryCount; XCTAssertEqual(held, 0, "nothing in memory")
        let found = await fi.image(id, recipe: look, longEdge: 64)
        XCTAssertEqual(finder.calls, 2, "the next load searches again")
        let empty = await FrameImages(developer: developer, store: store, cacheFolder: root.appendingPathComponent("empty")).image(id, recipe: look, longEdge: 64)
        XCTAssertGreaterThan(centre(try XCTUnwrap(found)), centre(try XCTUnwrap(empty)) + 20, "the kept picture has the subject")
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: cache.path).count, 1)
    }
    private func centre(_ img: CGImage) -> Double {
        var px = [UInt8](repeating: 0, count: 4)
        let ctx = CGContext(data: &px, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4, space: CGColorSpace(name: CGColorSpace.displayP3)!,
                            bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
        ctx.draw(img, in: CGRect(x: -img.width / 2, y: -img.height / 2, width: img.width, height: img.height))
        return Double(px[1])
    }
    func testRecipesDifferingOnlyInTheRedCurveHaveDifferentDigests() throws {
        var red = Recipe.neutral; red.curve.red = [0, 0.3, 0.5, 0.75, 1]
        let a = try XCTUnwrap(FrameImages.digest(.neutral)), b = FrameImages.digest(red)
        XCTAssertNotEqual(a, b)
        XCTAssertEqual(a.count, 16); XCTAssertTrue(a.allSatisfy(\.isHexDigit))
        XCTAssertEqual(a, FrameImages.digest(.neutral))
    }
    func testForgetRemovesEveryRecipesCopy() async throws {
        let id = try await add(try grey(60)), fi = images()
        _ = await fi.image(id, recipe: .neutral, longEdge: 128); _ = await fi.image(id, recipe: warm(), longEdge: 128)
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: cache.path).count, 2)
        await fi.forget(id)
        XCTAssertTrue(try FileManager.default.contentsOfDirectory(atPath: cache.path).isEmpty)
        let held = await fi.memoryCount; XCTAssertEqual(held, 0)
    }
    func testARecipeThatCannotBeEncodedIsDevelopedEveryTimeAndNeverCached() async throws {
        var odd = Recipe.neutral; odd.unknown["later"] = .number(.nan)    // JSON has no NaN, so encoding throws
        XCTAssertNil(FrameImages.digest(odd))
        let id = try await add(try grey(100)), fi = images()
        let first = await fi.image(id, recipe: odd, longEdge: 64), second = await fi.image(id, recipe: odd, longEdge: 64)
        XCTAssertNotNil(first); XCTAssertNotNil(second)
        let runs = await fi.developsRun; XCTAssertEqual(runs, 2)
        let held = await fi.memoryCount; XCTAssertEqual(held, 0)
        XCTAssertTrue(try FileManager.default.contentsOfDirectory(atPath: cache.path).isEmpty)
    }

    func testANeutralLookHasTheDigestFormat2Stored() {
        XCTAssertEqual(FrameImages.digest(.neutral), CaptureModelTests.fnv(CaptureModelTests.formatTwoNeutral))
        var older = Recipe.neutral; older.version = 2                  // opened from a format-2 file
        XCTAssertEqual(FrameImages.digest(older), FrameImages.digest(.neutral))
    }
    func testAFadedLookDigestsAsFormatThreeBytes() throws {
        var r = Recipe.neutral; r.film.fade = 0.2
        XCTAssertEqual(FrameImages.digest(r), CaptureModelTests.fnv(CaptureModelTests.formatThreeFaded))
    }
    func testAMixerLookDigestsAsFormatFourBytes() {
        var r = Recipe.neutral; r.mixer[.red].hue = 0.1
        XCTAssertEqual(FrameImages.digest(r), CaptureModelTests.fnv(CaptureModelTests.formatFourRedHue))
    }
    func testNeutralCropRoundTripsAndIsOmittedFromTheDigest() throws {
        XCTAssertTrue(Recipe.neutral.crop.isNeutral)
        XCTAssertEqual(try Recipe(data: Recipe.neutral.encoded()), .neutral)
        XCTAssertEqual(FrameImages.digest(.neutral), CaptureModelTests.fnv(CaptureModelTests.formatTwoNeutral))  // what 4061fd3 hashed
        var r = Recipe.neutral; r.optics.vignette = -0.3
        XCTAssertEqual(FrameImages.digest(r), CaptureModelTests.fnv(CaptureModelTests.formatFiveDefault))
    }
    func testFormatSixLookKeepsItsDigest() {
        var r = Recipe.neutral
        r.crop = Crop(aspect: .square, rect: CGRect(x: 0.125, y: 0, width: 0.75, height: 1))
        XCTAssertEqual(FrameImages.digest(r), CaptureModelTests.fnv(CaptureModelTests.formatSixSquare))
        r.effects.leak = 0.2
        XCTAssertNotEqual(FrameImages.digest(r), CaptureModelTests.fnv(CaptureModelTests.formatSixSquare))
    }
    func testFormatSevenLookKeepsItsDigest() {
        var r = Recipe.neutral
        r.crop = Crop(aspect: .square, rect: CGRect(x: 0.125, y: 0, width: 0.75, height: 1))
        r.effects.leak = 0.2
        XCTAssertEqual(FrameImages.digest(r), CaptureModelTests.fnv(CaptureModelTests.formatSevenLeak))
        r.masks = [Mask(kind: .brush), Mask(kind: .colour)]
        XCTAssertEqual(FrameImages.digest(r), CaptureModelTests.fnv(CaptureModelTests.formatSevenLeak))
        r.masks[0].local.exposure = 0.3
        XCTAssertNotEqual(FrameImages.digest(r), CaptureModelTests.fnv(CaptureModelTests.formatSevenLeak))
    }
    /// One brightness, one colour and one brush mask, each with local values; 4177998 hashed this look as c5fa4e89e8d3b1d9.
    private func formatEightLook() -> Recipe {
        var r = Recipe.neutral
        var a = Mask(id: UUID(uuidString: "00000000-0000-0000-0000-000000000001")!, kind: .brightness); a.low = 0.4; a.local.exposure = 0.3
        var b = Mask(id: UUID(uuidString: "00000000-0000-0000-0000-000000000002")!, kind: .colour); b.hue = 120; b.local.saturation = 0.2
        var c = Mask(id: UUID(uuidString: "00000000-0000-0000-0000-000000000003")!, kind: .brush)
        c.strokes = [BrushStroke(points: [0.2, 0.3, 0.5, 0.6])]; c.local.exposure = -0.2
        r.masks = [a, b, c]
        return r
    }
    func testFormatEightLookKeepsItsDigest() {
        var r = formatEightLook()
        XCTAssertEqual(FrameImages.digest(r), "c5fa4e89e8d3b1d9")
        var s = Mask(kind: .subject); s.local.exposure = 0.2
        r.masks.append(s)
        XCTAssertNotEqual(FrameImages.digest(r), "c5fa4e89e8d3b1d9")
        var n = Recipe.neutral; n.masks = [Mask(kind: .subject), .newDepth()]
        XCTAssertEqual(FrameImages.digest(n), FrameImages.digest(.neutral), "neutral Subject and Depth masks change nothing")
    }
    func testFormatNineLookKeepsItsDigest() {
        var r = formatEightLook()
        XCTAssertEqual(r.version, 11)
        XCTAssertEqual(FrameImages.digest(r), "c5fa4e89e8d3b1d9", "no new tools or spots: 11 lowers to 10, 9, then 8")
        r.spots = [RetouchSpot()]
        XCTAssertNotEqual(FrameImages.digest(r), "c5fa4e89e8d3b1d9")
    }
    func testACropChangesTheDigest() {
        for change in [{ (c: inout Crop) in c.quarterTurns = 1 }, { $0.flipped = true }, { $0.straighten = 2 }, { $0.aspect = .square }] {
            var r = Recipe.neutral; change(&r.crop)
            XCTAssertNotEqual(FrameImages.digest(r), FrameImages.digest(.neutral))
            r.optics.vignette = -0.3
            XCTAssertNotEqual(FrameImages.digest(r), CaptureModelTests.fnv(CaptureModelTests.formatFiveDefault))
        }
    }
    func testAVignetteChangesTheDigest() {
        var r = Recipe.neutral; r.optics.vignette = -0.3
        XCTAssertNotEqual(FrameImages.digest(r), FrameImages.digest(.neutral))
    }
    func testMidpointAloneKeepsTheDigest() {
        var r = Recipe.neutral; r.optics.midpoint = 0.8
        XCTAssertEqual(FrameImages.digest(r), FrameImages.digest(.neutral))
    }
    func testAMixerShiftChangesTheDigest() {
        var r = Recipe.neutral; r.mixer[.red].hue = 0.1
        XCTAssertNotEqual(FrameImages.digest(r), FrameImages.digest(.neutral))
    }

    func testBalanceAloneKeepsTheNeutralDigest() {
        var r = Recipe.neutral; r.grade.balance = 0.6                  // the renderer skips the grade: the picture is unchanged
        XCTAssertEqual(FrameImages.digest(r), FrameImages.digest(.neutral))
        r.grade.highlights.amount = 0.3
        XCTAssertNotEqual(FrameImages.digest(r), FrameImages.digest(.neutral))
    }
    func testAnEditTakenBackToNeutralGivesTheNeutralDigestAgain() {
        var r = Recipe.neutral; r.grade.shadows = GradeWheel(hue: 200, amount: 0.4)
        let edited = FrameImages.digest(r)
        r.grade.shadows.amount = 0                                     // the hue stays at 200
        XCTAssertNotEqual(edited, FrameImages.digest(.neutral))
        XCTAssertEqual(FrameImages.digest(r), FrameImages.digest(.neutral))
    }

    func testFadeOrPushGivesAnotherDigest() {
        var faded = Recipe.neutral; faded.film.fade = 0.2
        var pushed = Recipe.neutral; pushed.film.push = 1
        let plain = FrameImages.digest(.neutral)
        XCTAssertNotEqual(FrameImages.digest(faded), plain); XCTAssertNotEqual(FrameImages.digest(pushed), plain)
        XCTAssertNotEqual(FrameImages.digest(faded), FrameImages.digest(pushed))
    }

    func testWhatPhotosWasSentNamesTheLayerOnlyWhenItIsNotTheBest() {
        var n = Negative(id: UUID(), rollID: UUID(), shotAt: Date(), recipe: .neutral, layers: [.processed, .proRAW], processed: false, photosAssetID: nil)
        let plain = FrameImages.digest(.neutral)
        XCTAssertEqual(FrameImages.sentDigest(n), plain, "the best layer keeps the digest older builds stored")
        n.source = .processed
        XCTAssertEqual(FrameImages.sentDigest(n), plain.map { $0 + "+processed" })
        n.source = .sensorRAW                                       // not a layer it has: the best one is used
        XCTAssertEqual(FrameImages.sentDigest(n), plain)
    }
}

/// The first search waits until its task is cancelled and throws, as a cancellable finder would; later ones find the whole picture.
final class CancelledOnceFinder: SubjectFinder, @unchecked Sendable {     // test-only; guarded by the lock
    private let lock = NSLock(), found = SubjectFinderFake(); private var count = 0
    var calls: Int { lock.withLock { count } }
    func matte(of image: CGImage) async throws -> CGImage? {
        let n = lock.withLock { count += 1; return count }
        if n == 1 {
            while !Task.isCancelled { try? await Task.sleep(for: .milliseconds(5)) }
            throw CancellationError()
        }
        return try await found.matte(of: image)
    }
}
