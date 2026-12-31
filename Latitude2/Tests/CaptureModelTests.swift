import CoreLocation
import XCTest
import os
import CoreGraphics
import ImageIO
import UniformTypeIdentifiers
import LatitudeKit
@testable import Latitude2

/// A flat sRGB HEIF of one grey, written to a new file in `dir`: a processed negative's layer.
enum ProcessedHEIF {
    static func grey(_ v: UInt8, w: Int = 64, h: Int = 48, in dir: URL, properties: [CFString: Any]? = nil) throws -> URL {
        let cs = CGColorSpace(name: CGColorSpace.sRGB)!
        let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4, space: cs,
                            bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
        ctx.setFillColor(CGColor(colorSpace: cs, components: [CGFloat(v) / 255, CGFloat(v) / 255, CGFloat(v) / 255, 1])!)
        ctx.fill(CGRect(x: 0, y: 0, width: w, height: h))
        let url = dir.appendingPathComponent("grey-\(v)-\(UUID().uuidString).heic")
        let dest = try XCTUnwrap(CGImageDestinationCreateWithURL(url as CFURL, UTType.heic.identifier as CFString, 1, nil))
        CGImageDestinationAddImage(dest, try XCTUnwrap(ctx.makeImage()), properties as CFDictionary?)
        XCTAssertTrue(CGImageDestinationFinalize(dest))
        return url
    }
}

@MainActor final class CaptureModelTests: XCTestCase {
    private func make(library: MemoryPhotoLibrary = MemoryPhotoLibrary(), space: Int64 = 10_000_000_000,
                      freeSpace: (@Sendable () -> Int64)? = nil, now: @escaping @Sendable () -> Date = Date.init) async throws
        -> (CaptureModel, SyntheticFeed, NegativeStore, MemoryPhotoLibrary) {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let darkroom = try Darkroom(root: root, library: library)
        let feed = SyntheticFeed(); feed.start(); try await Task.sleep(for: .milliseconds(300))
        let m = CaptureModel(camera: feed, darkroom: darkroom, freeSpace: freeSpace ?? { space }, now: now)
        await m.start()
        return (m, feed, darkroom.store, library)
    }
    private func drain(_ m: CaptureModel) async throws {
        // Up to 30 s: five develops on the simulator's GPU took 7–12 s between runs; a lost shot still fails the assertion below.
        for _ in 0..<300 where m.developing > 0 { try await Task.sleep(for: .milliseconds(100)) }
        XCTAssertEqual(m.developing, 0)
    }
    func testOneShotIsKeptCountedAndReachesPhotos() async throws {
        let (m, feed, store, lib) = try await make(); defer { feed.stop() }
        let r = await m.fire()
        XCTAssertEqual(r, .saved(frame: 1)); XCTAssertEqual(m.frame, 1)
        let rollID = try XCTUnwrap(m.roll).id; let kept = await store.negatives(inRoll: rollID)
        XCTAssertEqual(kept.count, 1); XCTAssertTrue(kept[0].processed); XCTAssertEqual(kept[0].layers, [.processed])
        try await drain(m)
        XCTAssertEqual(lib.saved.count, 1)
        let back = try await store.negative(kept[0].id); XCTAssertEqual(back.photosAssetID, lib.saved[0].id)
    }
    func testAFireStoresTheWhiteItWasTakenWith() async throws {
        let (m, feed, store, _) = try await make(); defer { feed.stop() }
        _ = await m.fire()
        m.white = { CapturedWhite(kelvin: 5200, tint: 18, greyCard: true) }
        _ = await m.fire()
        let kept = await store.negatives(inRoll: try XCTUnwrap(m.roll).id)
        XCTAssertEqual(kept.map(\.white), [nil, CapturedWhite(kelvin: 5200, tint: 18, greyCard: true)])
        try await drain(m)
    }
    /// A camera that hands back a RAW-named file whose contents the injected measure never reads.
    @MainActor private final class RawStub: StillCamera {
        let stillAbilities = StillAbilities(sensorRAW: true, proRAW: false)
        var flashes = false
        func capture(_ size: StillSize, _ format: StillFormat) async throws -> CapturedStill {
            let f = FileManager.default.temporaryDirectory.appendingPathComponent("raw-\(UUID().uuidString).dng")
            try Data([0]).write(to: f)
            var said = CaptureMetadata(shotAt: Date(), model: "Stub"); if flashes { said.numbers["Flash"] = 25 }
            return CapturedStill(files: [.sensorRAW: f], metadata: said)
        }
    }
    /// HEIF with depth: the photo and its depth file, as the camera feed hands them over; remembers what depth it was asked for.
    @MainActor private final class DepthStub: StillCamera {
        let stillAbilities = StillAbilities(sensorRAW: true, proRAW: false, depth: true, depthCamera: true)
        private(set) var wanted: [Bool] = []
        func wantDepth(_ on: Bool) { wanted.append(on) }
        func capture(_ size: StillSize, _ format: StillFormat) async throws -> CapturedStill {
            let dir = FileManager.default.temporaryDirectory
            let depth = dir.appendingPathComponent("depth-\(UUID().uuidString).tiff")
            try Data([0]).write(to: depth)
            return CapturedStill(files: [.processed: try ProcessedHEIF.grey(120, in: dir), .depth: depth], metadata: CaptureMetadata(shotAt: Date(), model: "Stub"))
        }
    }
    /// RAW + JPEG: both files of one shot, as the camera feed hands them over.
    @MainActor private final class PairStub: StillCamera {
        let stillAbilities = StillAbilities(sensorRAW: true, proRAW: false)
        private(set) var asked: [StillFormat] = []
        func capture(_ size: StillSize, _ format: StillFormat) async throws -> CapturedStill {
            asked.append(format)
            let dir = FileManager.default.temporaryDirectory
            let raw = dir.appendingPathComponent("raw-\(UUID().uuidString).dng")
            try Data([0]).write(to: raw)
            return CapturedStill(files: [.sensorRAW: raw, .processed: try ProcessedHEIF.grey(120, in: dir)], metadata: CaptureMetadata(shotAt: Date(), model: "Stub"))
        }
    }
    /// A selfie is kept as others see it, and mirrored only when Settings says so; the back camera's photos never are.
    func testSelfiesAreMirroredOnlyWhenAsked() async throws {
        let saved = Preferences.defaults; defer { Preferences.defaults = saved }
        Preferences.defaults = UserDefaults(suiteName: UUID().uuidString)!
        let m = CaptureModel(camera: DepthStub(), darkroom: try Darkroom(root: FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString),
                                                                         library: MemoryPhotoLibrary(access: .refused)),
                             freeSpace: { 10_000_000_000 }, measureLost: { _ in nil })
        var front = true; m.isSelfie = { front }
        await m.start()
        _ = await m.fire(); Preferences.mirrorSelfies = true; _ = await m.fire(); front = false; _ = await m.fire()
        let kept = await m.darkroom.store.negatives(inRoll: try XCTUnwrap(m.roll).id)
        XCTAssertEqual(kept.map(\.recipe.crop.flipped), [false, true, false])
    }
    /// The camera is told whether depth is wanted: HEIF or JPEG with the switch on. A shot with depth is still a processed negative.
    func testAShotWithDepthKeepsItBesideTheProcessedPhoto() async throws {
        let saved = Preferences.defaults; defer { Preferences.defaults = saved }
        Preferences.defaults = UserDefaults(suiteName: UUID().uuidString)!
        let camera = DepthStub()
        let m = CaptureModel(camera: camera, darkroom: try Darkroom(root: FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString),
                                                                    library: MemoryPhotoLibrary(access: .refused)),
                             freeSpace: { 10_000_000_000 }, measureLost: { _ in nil })
        XCTAssertFalse(m.keepDepth)                  // off until turned on
        m.format = .heif
        m.keepDepth = true
        XCTAssertTrue(Preferences.keepDepth)
        m.size = .full
        m.size = .twelve
        m.keepDepth = false
        XCTAssertEqual(camera.wanted, [false, false, true, false, true, false])
        await m.start()
        _ = await m.fire()
        let kept = await m.darkroom.store.negatives(inRoll: try XCTUnwrap(m.roll).id)
        XCTAssertEqual(kept.map(\.layers), [[.processed, .depth]])
        XCTAssertEqual(kept.map(\.processed), [true])
        let depth = try await m.darkroom.store.url(for: .depth, of: kept[0].id)
        XCTAssertEqual(depth.pathExtension, "tiff")
    }

    /// Shots from the locked phone join the current roll in the order taken, with its film.
    func testShotsFromTheLockedCameraJoinTheRoll() async throws {
        let saved = Preferences.defaults; defer { Preferences.defaults = saved }
        Preferences.defaults = UserDefaults(suiteName: UUID().uuidString)!
        let fm = FileManager.default, dir = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try fm.createDirectory(at: dir, withIntermediateDirectories: true)
        for ms in ["1700000002000", "1700000001000"] {
            try fm.moveItem(at: ProcessedHEIF.grey(120, in: dir), to: dir.appendingPathComponent(ms + ".heic"))
        }
        let place = try XCTUnwrap(Place(latitude: -33.8568, longitude: 151.2153, at: Date()))
        try fm.removeItem(at: dir.appendingPathComponent("1700000002000.heic"))
        try fm.moveItem(at: ProcessedHEIF.grey(120, in: dir, properties: [kCGImagePropertyGPSDictionary: place.gps]), to: dir.appendingPathComponent("1700000002000.heic"))
        let m = CaptureModel(camera: PairStub(), darkroom: try Darkroom(root: fm.temporaryDirectory.appendingPathComponent(UUID().uuidString),
                                                                        library: MemoryPhotoLibrary(access: .refused)),
                             freeSpace: { 10_000_000_000 }, measureLost: { _ in nil })
        await m.start()
        let all = await m.takeIn(dir)
        XCTAssertTrue(all); XCTAssertEqual(m.frame, 2); XCTAssertEqual(m.takenIn, 2)
        let roll = try XCTUnwrap(m.roll), kept = await m.darkroom.store.negatives(inRoll: roll.id)
        XCTAssertEqual(kept.map(\.shotAt.timeIntervalSince1970), [1_700_000_001, 1_700_000_002])
        XCTAssertEqual(kept.map(\.recipe.film.stockID), [roll.stockID, roll.stockID])
        XCTAssertNil(kept[0].place); XCTAssertEqual(try XCTUnwrap(kept[1].place).latitude, -33.8568, accuracy: 1e-4)      // only what the file says
        XCTAssertEqual(try fm.contentsOfDirectory(atPath: dir.path), [])
        // One taken on a film chosen on the locked phone keeps that film.
        let other = try XCTUnwrap(FilmStock.all.last { $0.id != roll.stockID })
        try fm.moveItem(at: ProcessedHEIF.grey(120, in: dir), to: dir.appendingPathComponent(LockedShot.name(at: Date(timeIntervalSince1970: 1_700_000_003), film: other.id)))
        let more = await m.takeIn(dir), last = await m.darkroom.store.negatives(inRoll: roll.id).last
        XCTAssertTrue(more); XCTAssertEqual(last?.recipe.film.stockID, other.id); XCTAssertEqual(last?.shotAt.timeIntervalSince1970, 1_700_000_003)
        let again = await m.takeIn(dir)
        XCTAssertTrue(again); XCTAssertEqual(m.frame, 3)
        // A folder that cannot be read is not reported empty.
        let missing = await m.takeIn(dir.appendingPathComponent("gone"))
        XCTAssertFalse(missing)
    }

    func testARawAndJPEGShotKeepsBothLayersOnOneNegative() async throws {
        let saved = Preferences.defaults; defer { Preferences.defaults = saved }
        Preferences.defaults = UserDefaults(suiteName: UUID().uuidString)!
        let camera = PairStub()
        let m = CaptureModel(camera: camera, darkroom: try Darkroom(root: FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString),
                                                                    library: MemoryPhotoLibrary(access: .refused)),
                             freeSpace: { 10_000_000_000 }, measureLost: { _ in nil })
        m.format = .rawJPEG
        XCTAssertEqual(Preferences.format, .rawJPEG)
        await m.start()
        _ = await m.fire()
        XCTAssertEqual(camera.asked, [.rawJPEG])
        let kept = await m.darkroom.store.negatives(inRoll: try XCTUnwrap(m.roll).id)
        XCTAssertEqual(kept.map(\.layers), [[.sensorRAW, .processed]])
        XCTAssertEqual(kept.map(\.processed), [false])
        XCTAssertEqual(Source.chosen(for: kept[0]), .sensorRAW)   // develops from the RAW; the JPEG stays beside it
        for layer in [Layer.sensorRAW, .processed] {
            let url = try await m.darkroom.store.url(for: layer, of: kept[0].id)
            XCTAssertTrue(FileManager.default.fileExists(atPath: url.path))
        }
    }
    private func waitFor(_ what: String, _ ok: @MainActor () async -> Bool) async throws {
        for _ in 0..<200 { if await ok() { return }; try await Task.sleep(for: .milliseconds(50)) }
        XCTFail("timed out waiting for \(what)")
    }
    func testARawShotKeepsItsLostHighlightsAndTheMeterLimitLearnsFromThem() async throws {
        let saved = Preferences.defaults; defer { Preferences.defaults = saved }
        Preferences.defaults = UserDefaults(suiteName: UUID().uuidString)!
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let m = CaptureModel(camera: RawStub(), darkroom: try Darkroom(root: root, library: MemoryPhotoLibrary()),
                             freeSpace: { 10_000_000_000 }, measureLost: { _ in 0.03 })
        var bins = [Float](repeating: 0, count: 56); bins[55] = 0.015; bins[54] = 0.015; bins[20] = 0.97
        m.bins = { bins }
        await m.start()
        _ = await m.fire()
        let id = try XCTUnwrap(m.roll).id, store = m.darkroom.store
        try await waitFor("lost") { await store.negatives(inRoll: id).first?.lost != nil }
        let kept = await store.negatives(inRoll: id)
        XCTAssertEqual(kept[0].lost, 0.03)
        // bins centred on their stops: the second-from-top bin's lower edge is -8 + 54/4 - 1/8 = 5.375, clamped to 4; 0.7 * 2.4 + 0.3 * 4
        XCTAssertEqual(try XCTUnwrap(Preferences.meterLimit), 0.7 * 2.4 + 0.3 * 4, accuracy: 1e-9)
        try await drain(m)
    }
    private func grey(_ v: UInt8) -> CGImage {
        let cs = CGColorSpace(name: CGColorSpace.sRGB)!
        let ctx = CGContext(data: nil, width: 32, height: 24, bitsPerComponent: 8, bytesPerRow: 128, space: cs, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
        ctx.setFillColor(CGColor(colorSpace: cs, components: [CGFloat(v) / 255, CGFloat(v) / 255, CGFloat(v) / 255, 1])!)
        ctx.fill(CGRect(x: 0, y: 0, width: 32, height: 24))
        return ctx.makeImage()!
    }
    /// Selfies came out up to a stop darker than the viewfinder: the RAW's light is measured against it, before anything is developed.
    func testARawShotTakesTheViewfindersLightBeforeItIsDeveloped() async throws {
        let darkroom = try Darkroom(root: FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString), library: MemoryPhotoLibrary())
        let live = grey(100), store = darkroom.store, atDevelop = OSAllocatedUnfairLock<Light?>(initialState: nil)
        let m = CaptureModel(camera: RawStub(), darkroom: darkroom, freeSpace: { 10_000_000_000 }, measureLost: { _ in 0 }, measureLight: { _, _, _ in Light(stops: 3, contrast: 1.4) },
                             develop: { id, _ in let light = try? await store.negative(id).light; atDevelop.withLock { $0 = light }; return live })
        var stale: [UUID] = []
        m.snapshot = { { live } }; m.lightSnapshot = { { live } }; m.onLight = { stale.append($0) }
        await m.start()
        _ = await m.fire()
        await m.matchesSettled()
        let kept = await store.negatives(inRoll: try XCTUnwrap(m.roll).id)
        XCTAssertEqual(kept[0].light, Light(stops: 3, contrast: 1.4))
        XCTAssertEqual(atDevelop.withLock { $0 }, Light(stops: 3, contrast: 1.4))
        XCTAssertEqual(stale, [kept[0].id])
        try await drain(m)
    }
    /// The viewfinder was dark when the flash fired: the photograph is not made as dark, and the meter learns nothing from it.
    func testAFlashShotIsNotMatchedToTheDarkViewfinder() async throws {
        let saved = Preferences.defaults; defer { Preferences.defaults = saved }
        Preferences.defaults = UserDefaults(suiteName: UUID().uuidString)!
        let camera = RawStub(), live = grey(8); camera.flashes = true
        let m = CaptureModel(camera: camera, darkroom: try Darkroom(root: FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString), library: MemoryPhotoLibrary()),
                             freeSpace: { 10_000_000_000 }, measureLost: { _ in 0.03 }, measureLight: { _, _, _ in Light(stops: -4, contrast: 1) }, develop: { _, _ in live })
        var bins = [Float](repeating: 0, count: 56); bins[55] = 0.015; bins[54] = 0.015; bins[20] = 0.97
        m.bins = { bins }; m.snapshot = { { live } }; m.lightSnapshot = { { live } }
        await m.start(); _ = await m.fire()
        let id = try XCTUnwrap(m.roll).id, store = m.darkroom.store
        try await waitFor("lost") { await store.negatives(inRoll: id).first?.lost != nil }
        try await waitFor("the quick picture") { m.quick != nil }
        await m.matchesSettled()
        let kept = await store.negatives(inRoll: id)
        XCTAssertNil(kept[0].light); XCTAssertNil(m.lastMatch); XCTAssertNil(Preferences.meterLimit)
        try await drain(m)
    }
    func testAFireWithASnapshotKeepsTheMatchOnTheNegative() async throws {
        let darkroom = try Darkroom(root: FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString), library: MemoryPhotoLibrary())
        let live = grey(100), still = grey(140)
        let m = CaptureModel(camera: RawStub(), darkroom: darkroom, freeSpace: { 10_000_000_000 }, measureLost: { _ in 0 }, develop: { _, _ in still })
        m.snapshot = { { live } }
        await m.start()
        _ = await m.fire()
        let id = try XCTUnwrap(m.roll).id, store = darkroom.store
        try await waitFor("match") { await store.negatives(inRoll: id).first?.match != nil }
        let expected = try XCTUnwrap(MatchFigure.figure(live: live, still: still))
        let kept = await store.negatives(inRoll: id)
        XCTAssertEqual(try XCTUnwrap(kept[0].match), expected, accuracy: 1e-9)
        XCTAssertGreaterThan(expected, 1)
        try await waitFor("last match") { m.lastMatch != nil }
        XCTAssertEqual(m.lastMatch, expected)
        try await drain(m)
    }
    func testAFireWithASnapshotOffersItAsTheQuickPreviewAtOnceAndWithoutOneOffersNothing() async throws {
        let darkroom = try Darkroom(root: FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString), library: MemoryPhotoLibrary())
        let m = CaptureModel(camera: RawStub(), darkroom: darkroom, freeSpace: { 10_000_000_000 }, measureLost: { _ in 0 }, develop: { _, _ in nil })
        await m.start()
        _ = await m.fire()
        XCTAssertNil(m.quick)                                 // no snapshot hook: nothing to show
        let live = grey(100); m.snapshot = { { live } }
        _ = await m.fire()
        try await waitFor("the quick preview") { m.quick != nil }
        let roll = try XCTUnwrap(m.roll).id
        XCTAssertEqual(m.quick?.roll, roll)
        let ids = await darkroom.store.negatives(inRoll: roll).map(\.id)
        XCTAssertTrue(ids.contains(try XCTUnwrap(m.quick).id))
        m.snapshot = { { nil } }
        _ = await m.fire()                                    // the next shot clears it, and its own snapshot never comes
        XCTAssertNil(m.quick)
        try await drain(m)
    }
    func testAFireWithoutASnapshotOrDevelopLeavesNoMatch() async throws {
        let darkroom = try Darkroom(root: FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString), library: MemoryPhotoLibrary())
        let m = CaptureModel(camera: RawStub(), darkroom: darkroom, freeSpace: { 10_000_000_000 }, measureLost: { _ in 0.01 }, develop: { _, _ in nil })
        await m.start()
        _ = await m.fire()                                  // no snapshot hook
        let live = grey(100); m.snapshot = { { live } }
        _ = await m.fire()                                  // a snapshot, but nothing developed
        let id = try XCTUnwrap(m.roll).id, store = darkroom.store
        try await waitFor("both measured") { let all = await store.negatives(inRoll: id); return all.count == 2 && all.allSatisfy { $0.lost != nil } }
        await m.matchesSettled()
        let kept = await store.negatives(inRoll: id)
        XCTAssertEqual(kept.count, 2); XCTAssertTrue(kept.allSatisfy { $0.match == nil }); XCTAssertNil(m.lastMatch)
        try await drain(m)
    }
    func testAShutterNeverWaitsForASnapshotThatDoesNotArrive() async throws {
        let darkroom = try Darkroom(root: FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString), library: MemoryPhotoLibrary())
        let m = CaptureModel(camera: RawStub(), darkroom: darkroom, freeSpace: { 10_000_000_000 }, measureLost: { _ in 0 }, develop: { _, _ in nil })
        m.snapshot = { { try? await Task.sleep(for: .seconds(2)); return nil } }
        await m.start()
        let started = Date()
        let r = await m.fire()
        XCTAssertEqual(r, .saved(frame: 1)); XCTAssertLessThan(Date().timeIntervalSince(started), 1)
        let id = try XCTUnwrap(m.roll).id
        let kept = await darkroom.store.negatives(inRoll: id)
        XCTAssertEqual(kept.count, 1); XCTAssertNil(kept[0].match); XCTAssertNil(m.lastMatch)
    }
    func testTheMatchResetsAtEachFireAndAnOlderShotNeverShowsAsTheNewest() async throws {
        let darkroom = try Darkroom(root: FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString), library: MemoryPhotoLibrary())
        let live = grey(100), first = grey(140), second = grey(200)
        let calls = OSAllocatedUnfairLock(initialState: 0), gates = OSAllocatedUnfairLock(initialState: [false, false])
        let m = CaptureModel(camera: RawStub(), darkroom: darkroom, freeSpace: { 10_000_000_000 }, measureLost: { _ in 0 }, develop: { _, _ in
            let call = calls.withLock { $0 += 1; return $0 - 1 }
            while !gates.withLock({ $0[call] }) { try? await Task.sleep(for: .milliseconds(10)) }   // each develop waits for its own gate
            return call == 0 ? first : second
        })
        m.snapshot = { { live } }
        await m.start()
        _ = await m.fire()                                     // A: its develop is held
        _ = await m.fire()                                     // B fires while A is still developing
        XCTAssertNil(m.lastMatch)
        gates.withLock { $0[0] = true }                        // A finishes after B has fired: its figure must not show
        try await waitFor("B's develop to start") { calls.withLock { $0 } == 2 }
        for _ in 0..<10 { XCTAssertNil(m.lastMatch); try await Task.sleep(for: .milliseconds(30)) }
        gates.withLock { $0[1] = true }
        try await waitFor("B's match") { m.lastMatch != nil }
        XCTAssertEqual(m.lastMatch, MatchFigure.figure(live: live, still: second))
    }
    func testTheFirstShotWithPhotosRefusedIsStillMeasured() async throws {
        let lib = MemoryPhotoLibrary(access: .refused)
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let m = CaptureModel(camera: RawStub(), darkroom: try Darkroom(root: root, library: lib),
                             freeSpace: { 10_000_000_000 }, measureLost: { _ in 0.02 })
        await m.start()
        let r = await m.fire()
        XCTAssertEqual(r, .savedNotInPhotos(frame: 1, why: CaptureModel.photosOff))
        let id = try XCTUnwrap(m.roll).id, store = m.darkroom.store
        try await waitFor("lost") { await store.negatives(inRoll: id).first?.lost != nil }
        let kept = await store.negatives(inRoll: id); XCTAssertEqual(kept[0].lost, 0.02)
    }
    func testAnEmptyMeterReadingLeavesTheLimitAlone() async throws {
        let saved = Preferences.defaults; defer { Preferences.defaults = saved }
        Preferences.defaults = UserDefaults(suiteName: UUID().uuidString)!
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let m = CaptureModel(camera: RawStub(), darkroom: try Darkroom(root: root, library: MemoryPhotoLibrary()),
                             freeSpace: { 10_000_000_000 }, measureLost: { _ in 0.03 })
        m.bins = { MeterReading.empty.bins }
        await m.start(); _ = await m.fire()
        let id = try XCTUnwrap(m.roll).id, store = m.darkroom.store
        try await waitFor("lost") { await store.negatives(inRoll: id).first?.lost != nil }
        try await Task.sleep(for: .milliseconds(200))
        XCTAssertNil(Preferences.meterLimit)
        try await drain(m)
    }
    func testAProcessedShotIsNotMeasured() async throws {
        let (m, feed, store, _) = try await make(); defer { feed.stop() }
        _ = await m.fire(); try await drain(m)
        let kept = await store.negatives(inRoll: try XCTUnwrap(m.roll).id)
        XCTAssertNil(kept[0].lost)
    }
    func testLoadingFilmOnAnEmptyRollChangesThatRoll() async throws {
        let (m, feed, _, _) = try await make(); defer { feed.stop() }
        try await m.load(FilmStock.stock(id: "grit-400"))
        let first = try XCTUnwrap(m.roll)
        XCTAssertEqual(first.stockID, "grit-400")
        try await m.load(FilmStock.stock(id: "silk-100"))
        let second = try XCTUnwrap(m.roll)
        XCTAssertEqual(second.id, first.id); XCTAssertEqual(second.stockID, "silk-100")
        let all = await m.darkroom.rolls.all(); XCTAssertEqual(all.count, 1)
    }
    func testLoadingFilmAfterShotsStartsANewRollAndOldFramesKeepTheirFilm() async throws {
        let (m, feed, store, _) = try await make(); defer { feed.stop() }
        _ = await m.fire()
        let old = try XCTUnwrap(m.roll)
        try await m.load(FilmStock.stock(id: "grit-400"))
        let new = try XCTUnwrap(m.roll)
        XCTAssertNotEqual(new.id, old.id); XCTAssertEqual(new.stockID, "grit-400"); XCTAssertEqual(m.frame, 0)
        let kept = await store.negatives(inRoll: old.id)
        XCTAssertEqual(kept.map(\.recipe.film.stockID), ["neutral-200"])
        let all = await m.darkroom.rolls.all(); XCTAssertEqual(all.map(\.id), [old.id, new.id])
        try await drain(m)
    }
    func testTheNextShotCarriesTheLoadedFilmsGrain() async throws {
        let (m, feed, store, _) = try await make(); defer { feed.stop() }
        let stock = FilmStock.stock(id: "grit-400")
        try await m.load(stock)
        _ = await m.fire()
        let kept = await store.negatives(inRoll: try XCTUnwrap(m.roll).id)
        XCTAssertEqual(kept.first?.recipe.film.stockID, "grit-400")
        XCTAssertEqual(kept.first?.recipe.film.grain, stock.grain)
        XCTAssertEqual(kept.first?.recipe.film, FilmSetting.picking(stock))
        try await drain(m)
    }
    func testLiveRecipeIsTheRollsFilmWithoutGrain() async throws {
        let (m, feed, _, _) = try await make(); defer { feed.stop() }
        var expected = Recipe.neutral; expected.film = .picking(FilmStock.neutral200); expected.film.grain = 0
        XCTAssertEqual(m.liveRecipe, expected)      // before any roll: the first stock
        try await m.load(FilmStock.stock(id: "grit-400"))
        XCTAssertEqual(m.liveRecipe.film.stockID, "grit-400"); XCTAssertEqual(m.liveRecipe.film.grain, 0)
        XCTAssertEqual(m.liveRecipe.film.strength, 1)
    }
    func testFiveQuickShotsAreAllKeptInOrder() async throws {
        let (m, feed, store, lib) = try await make(); defer { feed.stop() }
        var results: [CaptureResult] = []
        for _ in 0..<5 { results.append(await m.fire()) }
        XCTAssertEqual(results, (1...5).map { .saved(frame: $0) })
        try await drain(m)
        XCTAssertEqual(lib.saved.count, 5)
        let rollID = try XCTUnwrap(m.roll).id; let kept = await store.negatives(inRoll: rollID).sorted { $0.shotAt < $1.shotAt }
        XCTAssertEqual(kept.map(\.photosAssetID), lib.saved.map { Optional($0.id) })
    }
    func testRefusedPhotosStillKeepsTheShot() async throws {
        let (m, feed, store, _) = try await make(library: MemoryPhotoLibrary(access: .refused)); defer { feed.stop() }
        let r = await m.fire(); XCTAssertEqual(r, .savedNotInPhotos(frame: 1, why: "Photos access is off."))
        try await drain(m)
        XCTAssertEqual(m.lastResult, .savedNotInPhotos(frame: 1, why: "Photos access is off."))
        let rollID = try XCTUnwrap(m.roll).id; let kept = await store.negatives(inRoll: rollID); XCTAssertEqual(kept.count, 1); XCTAssertNil(kept[0].photosAssetID)
    }
    func testAFullDiskRefusesBeforeTheCameraFires() async throws {
        let (m, feed, store, _) = try await make(space: 100_000_000); defer { feed.stop() }
        XCTAssertFalse(m.canShoot); XCTAssertEqual(m.refusal, "Storage is full.")
        let r = await m.fire(); XCTAssertEqual(r, .notSaved("Storage is full."))
        let all = await store.allNegatives(); XCTAssertTrue(all.isEmpty); XCTAssertEqual(m.frame, 0)
    }
    func testAnInterruptedShotIsNotCountedAndTheNextOneWorks() async throws {
        let (m, feed, _, _) = try await make(); defer { feed.stop() }
        feed.failNextCapture = .interrupted("A call is using the camera.")
        let first = await m.fire(); XCTAssertEqual(first, .notSaved("A call is using the camera."))
        XCTAssertEqual(m.frame, 0)
        let second = await m.fire(); XCTAssertEqual(second, .saved(frame: 1))
    }
    func testAShotKeptButNotDevelopedIsFinishedAtTheNextStart() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let lib = MemoryPhotoLibrary(), darkroom = try Darkroom(root: root, library: lib), store = darkroom.store, rolls = darkroom.rolls
        let roll = try await rolls.current(startingWith: "neutral-200", at: Date())
        let src = FileManager.default.temporaryDirectory
        let n = Negative(id: UUID(), rollID: roll.id, shotAt: Date(), recipe: .neutral, layers: [.processed], processed: true, photosAssetID: nil)
        try await store.add(n, files: [.processed: try ProcessedHEIF.grey(119, in: src)])
        let feed = SyntheticFeed()
        let m = CaptureModel(camera: feed, darkroom: darkroom, freeSpace: { 10_000_000_000 })
        await m.start()
        try await drain(m)
        XCTAssertEqual(lib.saved.count, 1); XCTAssertEqual(m.frame, 1)
    }

    // Fix round 1

    func testAFullDiskRefusalClearsWhenSpaceIsFreedWithoutFiring() async throws {
        let space = OSAllocatedUnfairLock<Int64>(initialState: 100_000_000)
        let clock = OSAllocatedUnfairLock(initialState: Date())
        let (m, feed, _, _) = try await make(freeSpace: { space.withLock { $0 } }, now: { clock.withLock { $0 } }); defer { feed.stop() }
        let controls = ControlsModel(camera: feed, feel: ControlsModelTests.Feels(), reduceMotion: { false })
        controls.shootingRefusal = { m.checkSpace() }
        try await Task.sleep(for: .milliseconds(300))
        XCTAssertEqual(controls.lensIsRefusing, "Storage is full."); XCTAssertFalse(m.canShoot)
        space.withLock { $0 = 10_000_000_000 }
        XCTAssertEqual(controls.lensIsRefusing, "Storage is full.")                // the figure is read again only after 3 s
        clock.withLock { $0 += CaptureModel.spaceInterval }
        _ = controls.lensIsRefusing                                               // asks, and does not wait for the disk
        for _ in 0..<100 where m.refusal != nil { try await Task.sleep(for: .milliseconds(10)) }
        XCTAssertNil(controls.lensIsRefusing); XCTAssertTrue(m.canShoot); XCTAssertNil(m.refusal); XCTAssertEqual(m.frame, 0)
    }
    func testADevelopThatFailsIsTriedAgainOnResume() async throws {
        let (m, feed, store, lib) = try await make(); defer { feed.stop() }
        m.failNextDevelop = true
        let r = await m.fire(); XCTAssertEqual(r, .saved(frame: 1))
        try await drain(m)
        XCTAssertTrue(lib.saved.isEmpty)
        await m.resume(); try await drain(m)
        XCTAssertEqual(lib.saved.count, 1)
        let all = await store.allNegatives(); XCTAssertEqual(all.first?.photosAssetID, lib.saved.first?.id)
        await m.resume(); XCTAssertEqual(m.developing, 0)                          // nothing left to queue
    }
    func testABackgroundRefusalReachesOnResultAndAShotsOwnResultDoesNot() async throws {
        let lib = MemoryPhotoLibrary(); lib.failNextSave = .couldNotSave("test")
        let (m, feed, _, _) = try await make(library: lib); defer { feed.stop() }
        var seen: [CaptureResult] = []
        m.onResult = { seen.append($0) }
        let r = await m.fire(); try await drain(m)
        XCTAssertEqual(r, .saved(frame: 1))
        XCTAssertEqual(seen, [.savedNotInPhotos(frame: 1, why: "Photos could not take the photograph.")])
    }

    // Final review fixes

    func testTheFreeSpaceIsReadAtMostOnceInThreeSeconds() async throws {
        let reads = OSAllocatedUnfairLock(initialState: 0)
        let (m, feed, _, _) = try await make(freeSpace: { reads.withLock { $0 += 1 }; return 10_000_000_000 }); defer { feed.stop() }
        reads.withLock { $0 = 0 }
        for _ in 0..<100 { _ = m.checkSpace() }
        XCTAssertLessThanOrEqual(reads.withLock { $0 }, 1)
    }
    /// The query can take 400 ms: the shutter and the screen must not wait for it.
    func testASlowDiskNeverHoldsTheShutter() async throws {
        let clock = OSAllocatedUnfairLock(initialState: Date()), slow = OSAllocatedUnfairLock(initialState: false)
        let (m, feed, _, _) = try await make(freeSpace: { if slow.withLock({ $0 }) { Thread.sleep(forTimeInterval: 0.4) }; return 10_000_000_000 },
                                             now: { clock.withLock { $0 } }); defer { feed.stop() }
        slow.withLock { $0 = true }
        clock.withLock { $0 += CaptureModel.spaceInterval }
        let start = ContinuousClock.now
        XCTAssertNil(m.checkSpace())
        XCTAssertLessThan(ContinuousClock.now - start, .milliseconds(200))
    }
    func testRefusedPhotosSaysSoOnceCountsNothingAndResumeSendsAllOnceAllowed() async throws {
        let lib = MemoryPhotoLibrary(access: .refused)
        let (m, feed, _, _) = try await make(library: lib); defer { feed.stop() }
        var later: [CaptureResult] = []
        m.onResult = { later.append($0) }
        var results: [CaptureResult] = []
        for _ in 0..<3 { results.append(await m.fire()); XCTAssertEqual(m.developing, 0) }
        XCTAssertEqual(results, [.savedNotInPhotos(frame: 1, why: "Photos access is off."), .saved(frame: 2), .saved(frame: 3)])
        XCTAssertTrue(later.isEmpty)                                                  // one notice in all
        lib.access = .full
        await m.resume(); try await drain(m)
        XCTAssertEqual(lib.saved.count, 3)
    }
    func testADevelopThatFailsTwiceSaysSoAndIsTriedAfreshOnTheNextResume() async throws {
        let (m, feed, _, lib) = try await make(); defer { feed.stop() }
        var seen: [CaptureResult] = []
        m.onResult = { seen.append($0) }
        m.failNextDevelop = true
        _ = await m.fire(); try await drain(m)
        XCTAssertTrue(seen.isEmpty)                                                   // the first failure is tried again
        m.failNextDevelop = true
        await m.resume(); try await drain(m)
        XCTAssertEqual(seen, [.savedNotInPhotos(frame: 1, why: "The photograph could not be developed.")])
        XCTAssertTrue(lib.saved.isEmpty)
        await m.resume(); try await drain(m)                                         // back in the app: tried afresh
        XCTAssertEqual(lib.saved.count, 1)
    }
    func testLeftoverTemporaryFilesAreCleared() throws {
        let fm = FileManager.default, tmp = fm.temporaryDirectory, id = UUID().uuidString
        let captures = tmp.appendingPathComponent("Captures", isDirectory: true)
        try fm.createDirectory(at: captures, withIntermediateDirectories: true)
        let gone = [captures.appendingPathComponent("\(id).heic"), tmp.appendingPathComponent("latitude-develop-\(id).heic"),
                    tmp.appendingPathComponent(".export-\(id).heic")]
        let kept = tmp.appendingPathComponent("grey-\(id).heic")
        for url in gone + [kept] { try Data([1]).write(to: url) }
        CaptureModel.clearTemporaryFiles()
        for url in gone { XCTAssertFalse(fm.fileExists(atPath: url.path), url.lastPathComponent) }
        XCTAssertTrue(fm.fileExists(atPath: kept.path)); try fm.removeItem(at: kept)
    }
    func testAPlaceIsKeptOnlyWithLocationOnAndOnlyWhileItIsFresh() async throws {
        let now = Date(), here = CLLocation(coordinate: .init(latitude: 12.9716, longitude: 77.5946), altitude: 900, horizontalAccuracy: 5, verticalAccuracy: 3, timestamp: now)
        XCTAssertEqual(Place(here, now: now)?.latitude, 12.9716)
        XCTAssertNil(Place(here, now: now.addingTimeInterval(121))); XCTAssertNil(Place(nil, now: now))
        let was = Preferences.defaults; defer { Preferences.defaults = was }
        Preferences.defaults = UserDefaults(suiteName: UUID().uuidString)!
        XCTAssertFalse(Preferences.location); XCTAssertNil(Whereabouts.shared.place)

        let lib = MemoryPhotoLibrary(), darkroom = try Darkroom(root: FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString), library: lib)
        let feed = SyntheticFeed(); feed.start(); defer { feed.stop() }; try await Task.sleep(for: .milliseconds(300))
        let m = CaptureModel(camera: feed, darkroom: darkroom, freeSpace: { 10_000_000_000 })
        await m.start()
        m.whereabouts = { Place(here, now: now) }
        _ = await m.fire(); try await drain(m)
        let kept = await darkroom.store.allNegatives()
        XCTAssertEqual(kept.first?.place?.longitude, 77.5946)
        let props = CGImageSourceCopyPropertiesAtIndex(try XCTUnwrap(CGImageSourceCreateWithData(try XCTUnwrap(lib.saved.first?.photo) as CFData, nil)), 0, nil) as? [CFString: Any]
        let gps = try XCTUnwrap(props?[kCGImagePropertyGPSDictionary] as? [CFString: Any])
        XCTAssertEqual(gps[kCGImagePropertyGPSLatitude] as? Double ?? 0, 12.9716, accuracy: 0.0001)
    }

    func testAShotQueuedAgainCarriesTheMetadataOfItsFile() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let lib = MemoryPhotoLibrary(), darkroom = try Darkroom(root: root, library: lib), store = darkroom.store, rolls = darkroom.rolls
        let roll = try await rolls.current(startingWith: "neutral-200", at: Date())
        let file = try ProcessedHEIF.grey(119, in: FileManager.default.temporaryDirectory, properties: [
            kCGImagePropertyExifDictionary: [kCGImagePropertyExifDateTimeOriginal: "2026:12:01 09:30:00", kCGImagePropertyExifOffsetTimeOriginal: "+05:30",
                                             kCGImagePropertyExifISOSpeedRatings: [400], kCGImagePropertyExifFNumber: 1.8,
                                             kCGImagePropertyExifExposureTime: 1.0 / 125] as [CFString: Any],
            kCGImagePropertyTIFFDictionary: [kCGImagePropertyTIFFMake: "Apple", kCGImagePropertyTIFFModel: "iPhone Duo"] as [CFString: Any]])
        let n = Negative(id: UUID(), rollID: roll.id, shotAt: Date(), recipe: .neutral, layers: [.processed], processed: true, photosAssetID: nil)
        try await store.add(n, files: [.processed: file])

        let kept = try await store.url(for: .processed, of: n.id)
        let read = try XCTUnwrap(CaptureModel.metadata(of: kept, for: n))
        XCTAssertEqual(read.timeZone.secondsFromGMT(), 19_800); XCTAssertEqual(read.shotAt, Date(timeIntervalSince1970: 1_796_097_600))
        XCTAssertEqual(read.iso, 400); XCTAssertEqual(read.fNumber, 1.8); XCTAssertEqual(read.exposureSeconds ?? 0, 1.0 / 125, accuracy: 1e-9)
        XCTAssertEqual(read.model, "iPhone Duo"); XCTAssertNil(read.lensModel); XCTAssertNil(read.focalLengthMM)

        let feed = SyntheticFeed()
        let m = CaptureModel(camera: feed, darkroom: darkroom, freeSpace: { 10_000_000_000 })
        await m.start(); try await drain(m)
        let photo = try XCTUnwrap(lib.saved.first?.photo)
        let props = try XCTUnwrap(CGImageSourceCopyPropertiesAtIndex(try XCTUnwrap(CGImageSourceCreateWithData(photo as CFData, nil)), 0, nil) as? [CFString: Any])
        let exif = try XCTUnwrap(props[kCGImagePropertyExifDictionary] as? [CFString: Any])
        let tiff = try XCTUnwrap(props[kCGImagePropertyTIFFDictionary] as? [CFString: Any])
        XCTAssertEqual(exif[kCGImagePropertyExifDateTimeOriginal] as? String, "2026:12:01 09:30:00")
        XCTAssertEqual(exif[kCGImagePropertyExifOffsetTimeOriginal] as? String, "+05:30")
        XCTAssertEqual(exif[kCGImagePropertyExifISOSpeedRatings] as? [Int], [400])
        XCTAssertNil(exif[kCGImagePropertyExifLensModel])
        XCTAssertEqual(tiff[kCGImagePropertyTIFFModel] as? String, "iPhone Duo")
    }
    func testAnEditDuringTheFirstDevelopGivesOnePhotoWithTheEdit() async throws {
        let lib = MemoryPhotoLibrary(); lib.holdNextSave = .milliseconds(800)    // the develop's save waits while the edit is saved
        let (m, feed, store, _) = try await make(library: lib); defer { feed.stop() }
        let fired = await m.fire(); XCTAssertEqual(fired, .saved(frame: 1))
        let kept = await store.negatives(inRoll: try XCTUnwrap(m.roll).id), n = try XCTUnwrap(kept.first)
        var recipe = n.recipe; recipe.exposure = 0.5; recipe.saturation = -0.4; recipe.version = max(recipe.version, 2)
        let saved = try await m.darkroom.saveEdit(n.id, recipe: recipe).value
        try await drain(m)
        XCTAssertEqual(saved, .inPhotos)
        XCTAssertEqual(lib.saved.count, 1)
        let back = try await store.negative(n.id), asset = try XCTUnwrap(back.photosAssetID)
        XCTAssertEqual(asset, lib.saved[0].id)
        XCTAssertEqual(lib.edits[asset]?.adjustment, try recipe.encoded())
    }

    func testAnEditThatDidNotReachPhotosIsSentAgainOnResume() async throws {
        let (m, feed, store, lib) = try await make(); defer { feed.stop() }
        _ = await m.fire(); try await drain(m)
        let all = await store.allNegatives()
        let shot = try XCTUnwrap(all.first), asset = try XCTUnwrap(shot.photosAssetID)
        XCTAssertEqual(shot.photosRecipeDigest, FrameImages.digest(shot.recipe), "the develop records what it sent")
        var recipe = shot.recipe; recipe.exposure = 0.6; recipe.version = max(recipe.version, 2)
        lib.access = .refused                                      // the update does not reach Photos
        let missed = try await m.darkroom.saveEdit(shot.id, recipe: recipe).value
        XCTAssertNotEqual(missed, .inPhotos)
        XCTAssertNil(lib.edits[asset])
        lib.access = .full
        await m.resume()
        for _ in 0..<100 where lib.edits[asset] == nil { try await Task.sleep(for: .milliseconds(100)) }
        XCTAssertEqual(lib.edits[asset]?.adjustment, try recipe.encoded())
        XCTAssertEqual(lib.saved.count, 1)
        try await waitFor("the link") { (try? await store.negative(shot.id))?.photosRecipeDigest == FrameImages.digest(recipe) }   // written just after Photos has it
    }

    /// The bytes a format-2 build wrote for Recipe.neutral, and the digest it stored for a frame sent to Photos.
    nonisolated static let formatTwoNeutral = #"{"blacks":0,"contrast":0,"curve":{"all":[0,0.25,0.5,0.75,1],"blue":[0,0.25,0.5,0.75,1],"green":[0,0.25,0.5,0.75,1],"red":[0,0.25,0.5,0.75,1]},"exposure":0,"film":{"grain":0.18,"grainSize":0.4,"stockID":"neutral-200","strength":1},"highlights":0,"saturation":0,"shadows":0,"tint":0,"version":2,"vibrance":0,"whites":0}"#
    /// A fade-0.2 look as the format-3 build wrote it (captured from commit d490904).
    nonisolated static let formatThreeFaded = #"{"blacks":0,"contrast":0,"curve":{"all":[0,0.25,0.5,0.75,1],"blue":[0,0.25,0.5,0.75,1],"green":[0,0.25,0.5,0.75,1],"red":[0,0.25,0.5,0.75,1]},"exposure":0,"film":{"fade":0.2,"grain":0.18,"grainSize":0.4,"push":0,"stockID":"neutral-200","strength":1},"highlights":0,"saturation":0,"shadows":0,"tint":0,"version":3,"vibrance":0,"whites":0}"#
    /// A red-hue-0.1 mixer look as the format-4 build wrote it (captured from commit 664b021).
    nonisolated static let formatFourRedHue = #"{"blacks":0,"contrast":0,"curve":{"all":[0,0.25,0.5,0.75,1],"blue":[0,0.25,0.5,0.75,1],"green":[0,0.25,0.5,0.75,1],"red":[0,0.25,0.5,0.75,1]},"exposure":0,"film":{"fade":0,"grain":0.18,"grainSize":0.4,"push":0,"stockID":"neutral-200","strength":1},"grade":{"balance":0,"highlights":{"amount":0,"hue":0},"midtones":{"amount":0,"hue":0},"shadows":{"amount":0,"hue":0}},"highlights":0,"mixer":{"aqua":{"brightness":0,"hue":0,"saturation":0},"blue":{"brightness":0,"hue":0,"saturation":0},"green":{"brightness":0,"hue":0,"saturation":0},"magenta":{"brightness":0,"hue":0,"saturation":0},"orange":{"brightness":0,"hue":0,"saturation":0},"purple":{"brightness":0,"hue":0,"saturation":0},"red":{"brightness":0,"hue":0.1,"saturation":0},"yellow":{"brightness":0,"hue":0,"saturation":0}},"saturation":0,"shadows":0,"tint":0,"version":4,"vibrance":0,"whites":0}"#
    /// A vignette −0.3 look, everything else default, as the format-5 build hashed it (captured from commit 4061fd3).
    nonisolated static let formatFiveDefault = #"{"blacks":0,"contrast":0,"curve":{"all":[0,0.25,0.5,0.75,1],"blue":[0,0.25,0.5,0.75,1],"green":[0,0.25,0.5,0.75,1],"red":[0,0.25,0.5,0.75,1]},"detail":{"clarity":0,"colourNoise":0,"dehaze":0,"noise":0,"sharpen":0,"texture":0},"exposure":0,"film":{"fade":0,"grain":0.18,"grainSize":0.4,"push":0,"stockID":"neutral-200","strength":1},"grade":{"balance":0,"highlights":{"amount":0,"hue":0},"midtones":{"amount":0,"hue":0},"shadows":{"amount":0,"hue":0}},"highlights":0,"mixer":{"aqua":{"brightness":0,"hue":0,"saturation":0},"blue":{"brightness":0,"hue":0,"saturation":0},"green":{"brightness":0,"hue":0,"saturation":0},"magenta":{"brightness":0,"hue":0,"saturation":0},"orange":{"brightness":0,"hue":0,"saturation":0},"purple":{"brightness":0,"hue":0,"saturation":0},"red":{"brightness":0,"hue":0,"saturation":0},"yellow":{"brightness":0,"hue":0,"saturation":0}},"optics":{"distortion":0,"fringe":0,"lensCorrection":true,"midpoint":0.5,"vignette":-0.3},"saturation":0,"shadows":0,"tint":0,"version":5,"vibrance":0,"whites":0}"#
    nonisolated static let formatSixSquare = #"{"blacks":0,"contrast":0,"crop":{"aspect":"square","flipped":false,"horizontal":0,"quarterTurns":0,"rect":[0.125,0,0.75,1],"straighten":0,"turned":false,"vertical":0},"curve":{"all":[0,0.25,0.5,0.75,1],"blue":[0,0.25,0.5,0.75,1],"green":[0,0.25,0.5,0.75,1],"red":[0,0.25,0.5,0.75,1]},"detail":{"clarity":0,"colourNoise":0,"dehaze":0,"noise":0,"sharpen":0,"texture":0},"exposure":0,"film":{"fade":0,"grain":0.18,"grainSize":0.4,"push":0,"stockID":"neutral-200","strength":1},"grade":{"balance":0,"highlights":{"amount":0,"hue":0},"midtones":{"amount":0,"hue":0},"shadows":{"amount":0,"hue":0}},"highlights":0,"mixer":{"aqua":{"brightness":0,"hue":0,"saturation":0},"blue":{"brightness":0,"hue":0,"saturation":0},"green":{"brightness":0,"hue":0,"saturation":0},"magenta":{"brightness":0,"hue":0,"saturation":0},"orange":{"brightness":0,"hue":0,"saturation":0},"purple":{"brightness":0,"hue":0,"saturation":0},"red":{"brightness":0,"hue":0,"saturation":0},"yellow":{"brightness":0,"hue":0,"saturation":0}},"optics":{"distortion":0,"fringe":0,"lensCorrection":true,"midpoint":0.5,"vignette":0},"saturation":0,"shadows":0,"tint":0,"version":6,"vibrance":0,"whites":0}"#
    /// A square crop with a 0.2 light leak as the format-7 build wrote it (captured from commit ec25c85).
    nonisolated static let formatSevenLeak = #"{"blacks":0,"contrast":0,"crop":{"aspect":"square","flipped":false,"horizontal":0,"quarterTurns":0,"rect":[0.125,0,0.75,1],"straighten":0,"turned":false,"vertical":0},"curve":{"all":[0,0.25,0.5,0.75,1],"blue":[0,0.25,0.5,0.75,1],"green":[0,0.25,0.5,0.75,1],"red":[0,0.25,0.5,0.75,1]},"detail":{"clarity":0,"colourNoise":0,"dehaze":0,"noise":0,"sharpen":0,"texture":0},"effects":{"border":"none","dateStamp":false,"dust":0,"glow":0,"leak":0.2},"exposure":0,"film":{"fade":0,"grain":0.18,"grainSize":0.4,"push":0,"stockID":"neutral-200","strength":1},"grade":{"balance":0,"highlights":{"amount":0,"hue":0},"midtones":{"amount":0,"hue":0},"shadows":{"amount":0,"hue":0}},"highlights":0,"mixer":{"aqua":{"brightness":0,"hue":0,"saturation":0},"blue":{"brightness":0,"hue":0,"saturation":0},"green":{"brightness":0,"hue":0,"saturation":0},"magenta":{"brightness":0,"hue":0,"saturation":0},"orange":{"brightness":0,"hue":0,"saturation":0},"purple":{"brightness":0,"hue":0,"saturation":0},"red":{"brightness":0,"hue":0,"saturation":0},"yellow":{"brightness":0,"hue":0,"saturation":0}},"optics":{"distortion":0,"fringe":0,"lensCorrection":true,"midpoint":0.5,"vignette":0},"saturation":0,"shadows":0,"tint":0,"version":7,"vibrance":0,"whites":0}"#
    nonisolated static func fnv(_ text: String) -> String {
        var h: UInt64 = 0xcbf2_9ce4_8422_2325
        for byte in Data(text.utf8) { h = (h ^ UInt64(byte)) &* 0x100_0000_01b3 }
        return String(format: "%016llx", h)
    }
    func testAFrameSentByAFormat2BuildIsNotSentAgainOnResume() async throws {
        let (m, feed, store, lib) = try await make(); defer { feed.stop() }
        _ = await m.fire(); try await drain(m)
        let all = await store.allNegatives()
        let shot = try XCTUnwrap(all.first), asset = try XCTUnwrap(shot.photosAssetID)
        XCTAssertEqual(shot.recipe, .neutral)
        try await store.setPhotosRecipeDigest(Self.fnv(Self.formatTwoNeutral), for: shot.id)   // as the format-2 build left it
        await m.resume()
        try await Task.sleep(for: .milliseconds(300))
        try await m.darkroom.photos.run {}                          // any update queued by resume() has finished
        XCTAssertNil(lib.edits[asset], "an unedited frame must not be developed and replaced in Photos again")
        XCTAssertEqual(lib.saved.count, 1)
    }
    func testAFrameSentFromAnotherLayerIsSentAgainOnResume() async throws {
        let (m, feed, store, lib) = try await make(); defer { feed.stop() }
        _ = await m.fire(); try await drain(m)
        let all = await store.allNegatives()
        let shot = try XCTUnwrap(all.first), asset = try XCTUnwrap(shot.photosAssetID)
        let plain = try XCTUnwrap(FrameImages.digest(shot.recipe))
        try await store.setPhotosRecipeDigest(plain + "+proRAW", for: shot.id)    // Photos holds a render of a layer no longer chosen
        await m.resume()
        // The record is written just after Photos takes the edit.
        var back = try await store.negative(shot.id)
        for _ in 0..<100 where back.photosRecipeDigest != plain { try await Task.sleep(for: .milliseconds(100)); back = try await store.negative(shot.id) }
        XCTAssertNotNil(lib.edits[asset])
        XCTAssertEqual(back.photosRecipeDigest, plain)
    }
    func testChangingFilmWhileAShotWaitsToDevelopGivesOnePhotoWithTheNewFilm() async throws {
        let lib = MemoryPhotoLibrary(); lib.holdNextSave = .milliseconds(800)   // the first develop holds the queue
        let (m, feed, store, _) = try await make(library: lib); defer { feed.stop() }
        _ = await m.fire(); _ = await m.fire()                    // the second shot waits in the capture's own list
        XCTAssertEqual(m.developing, 2)
        let roll = try XCTUnwrap(m.roll)
        _ = try await m.darkroom.changeFilm(of: roll.id, to: FilmStock.stock(id: "harvest-200"))
        try await drain(m)
        try await m.darkroom.photos.run {}
        XCTAssertEqual(lib.saved.count, 2, "one photo per frame")
        for n in await store.negatives(inRoll: roll.id) {
            XCTAssertEqual(n.recipe.film.stockID, "harvest-200")
            XCTAssertNotNil(n.photosAssetID)
            XCTAssertEqual(n.photosRecipeDigest, FrameImages.digest(n.recipe), "Photos holds the new film")
        }
    }
    func testRefreshRollFollowsAFilmChangeMadeInTheGallery() async throws {
        let (m, feed, store, _) = try await make(); defer { feed.stop() }
        _ = await m.fire(); try await drain(m)
        let roll = try XCTUnwrap(m.roll)
        _ = try await m.darkroom.changeFilm(of: roll.id, to: FilmStock.stock(id: "grit-400"))
        await m.refreshRoll()
        XCTAssertEqual(m.roll?.id, roll.id); XCTAssertEqual(m.roll?.stockID, "grit-400")
        XCTAssertEqual(m.liveRecipe.film.stockID, "grit-400")
        _ = await m.fire(); try await drain(m)
        let kept = await store.negatives(inRoll: roll.id).sorted { $0.shotAt < $1.shotAt }
        XCTAssertEqual(kept.last?.recipe.film, FilmSetting.picking(FilmStock.stock(id: "grit-400")))
        XCTAssertEqual(m.frame, 2)
    }
    func testLoadIsRefusedBeforeStartAndWhileAShotIsInFlight() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let feed = SyntheticFeed(); feed.start(); defer { feed.stop() }; try await Task.sleep(for: .milliseconds(300))
        try await Task.sleep(for: .milliseconds(300))
        let m = CaptureModel(camera: feed, darkroom: try Darkroom(root: root, library: MemoryPhotoLibrary()), freeSpace: { 10_000_000_000 })
        try await m.load(FilmStock.stock(id: "grit-400"))       // start() has not counted the frames
        XCTAssertNil(m.roll)
        await m.start()
        let shot = Task { await m.fire() }
        for _ in 0..<100 where !m.firing { await Task.yield() }
        XCTAssertTrue(m.firing)
        try await m.load(FilmStock.stock(id: "grit-400"))       // a shot is in flight
        XCTAssertEqual(m.roll?.stockID, "neutral-200")
        _ = await shot.value; try await drain(m)
        try await m.load(FilmStock.stock(id: "grit-400"))
        XCTAssertNotEqual(m.roll?.stockID, "neutral-200")
    }
    func testRetrySkipsImportedFrames() async throws {
        let lib = MemoryPhotoLibrary(access: .refused)
        let (m, feed, store, _) = try await make(library: lib); defer { feed.stop() }
        let dir = FileManager.default.temporaryDirectory
        let roll = UUID()
        var imported = Negative(id: UUID(), rollID: roll, shotAt: Date(), recipe: .neutral, layers: [.processed], processed: true, photosAssetID: nil)
        imported.imported = ImportedFrom(assetID: nil, at: Date())
        let camera = Negative(id: UUID(), rollID: roll, shotAt: Date().addingTimeInterval(1), recipe: .neutral, layers: [.processed], processed: true, photosAssetID: nil)
        try await store.add(imported, files: [.processed: try ProcessedHEIF.grey(90, in: dir)])
        try await store.add(camera, files: [.processed: try ProcessedHEIF.grey(110, in: dir)])
        lib.access = .full
        await m.resume(); try await drain(m)
        XCTAssertEqual(lib.saved.count, 1)
        let a = try await store.negative(imported.id), b = try await store.negative(camera.id)
        XCTAssertNil(a.photosAssetID); XCTAssertNotNil(b.photosAssetID)
    }
}
