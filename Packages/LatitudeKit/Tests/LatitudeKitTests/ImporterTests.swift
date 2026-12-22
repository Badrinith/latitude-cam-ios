import XCTest
import CoreImage
import ImageIO
import UniformTypeIdentifiers
@testable import LatitudeKit

final class ImporterTests: XCTestCase {
    private let ci = CIContext()

    /// A small flat picture rendered by Core Image, written as `type`; `exif` goes in as the EXIF dictionary.
    private func picture(_ name: String, _ type: UTType, in dir: URL, exif: [CFString: Any]? = nil, gps: [CFString: Any]? = nil, grey: CGFloat = 0.5) throws -> URL {
        let img = CIImage(color: CIColor(red: grey, green: grey, blue: grey)).cropped(to: CGRect(x: 0, y: 0, width: 64, height: 48))
        let cg = ci.createCGImage(img, from: img.extent)!
        let url = dir.appendingPathComponent(name)
        let dest = CGImageDestinationCreateWithURL(url as CFURL, type.identifier as CFString, 1, nil)!
        var tags: [CFString: Any] = [:]; tags[kCGImagePropertyExifDictionary] = exif; tags[kCGImagePropertyGPSDictionary] = gps
        CGImageDestinationAddImage(dest, cg, tags as CFDictionary)
        XCTAssertTrue(CGImageDestinationFinalize(dest))
        return url
    }

    private func rig() throws -> (store: NegativeStore, rolls: RollBook, importer: Importer, dir: URL, root: URL) {
        let root = try temporaryDirectory()
        let store = try NegativeStore(root: root), rolls = try RollBook(root: root)
        return (store, rolls, Importer(store: store, rolls: rolls, decoder: RawDecoder(gpu: try .shared())), try temporaryDirectory(), root)
    }

    func testAJPEGImportsAsProcessed() async throws {
        let r = try rig(), url = try picture("a.jpg", .jpeg, in: r.dir)
        let res = await r.importer.run([ImportItem(file: url, assetID: "A1", created: nil)], now: Date(), progress: { _, _ in })
        XCTAssertEqual(res.imported.count, 1)
        let n = try await r.store.negative(res.imported[0])
        XCTAssertEqual(n.layers, [.processed]); XCTAssertTrue(n.processed)
        XCTAssertEqual(n.imported?.assetID, "A1"); XCTAssertNil(n.photosAssetID)
        XCTAssertEqual(n.recipe.film.stockID, "neutral-200")
        let roll = try await r.rolls.all().first { $0.id == n.rollID }
        XCTAssertEqual(roll?.imported, true)
        XCTAssertEqual(res.rollID, n.rollID)
        let dev = try Developer(gpu: try .shared(), store: r.store)
        _ = try await dev.preview(n.id, source: .processed, longEdge: 32)
    }

    func testAnImportKeepsThePlaceItCameWith() async throws {
        let r = try rig(), at = Date(timeIntervalSince1970: 1_709_629_200)
        for (type, name) in [(UTType.jpeg, "a.jpg"), (.heic, "a.heic")] {
            for (lat, long, up) in [(-33.8568, 151.2153, -4.0), (51.4779, -0.0015, 46.0)] {
                let place = try XCTUnwrap(Place(latitude: lat, longitude: long, altitude: up, accuracy: 8, at: at))
                let res = await r.importer.run([ImportItem(file: try picture(name, type, in: r.dir, gps: place.gps), assetID: nil, created: at)], now: Date(), progress: { _, _ in })
                let kept = try await r.store.negative(XCTUnwrap(res.imported.first)), found = try XCTUnwrap(kept.place)
                XCTAssertEqual(found.latitude, lat, accuracy: 1e-4); XCTAssertEqual(found.longitude, long, accuracy: 1e-4)
                XCTAssertEqual(try XCTUnwrap(found.altitude), up, accuracy: 0.01); XCTAssertEqual(found.at, at)
            }
        }
        let none = await r.importer.run([ImportItem(file: try picture("n.jpg", .jpeg, in: r.dir), assetID: nil, created: nil)], now: Date(), progress: { _, _ in })
        let plain = try await r.store.negative(XCTUnwrap(none.imported.first)); XCTAssertNil(plain.place)
    }

    func testShotDateComesFromTheFile() throws {
        let dir = try temporaryDirectory(), now = Date(timeIntervalSince1970: 5_000_000_000), made = Date(timeIntervalSince1970: 1_000)
        let withExif = try picture("e.jpg", .jpeg, in: dir, exif: [kCGImagePropertyExifDateTimeOriginal: "2024:03:05 14:30:00",
                                                                   kCGImagePropertyExifOffsetTimeOriginal: "+05:30"])
        // 2024-03-05 14:30 at +05:30 is 09:00 UTC.
        XCTAssertEqual(Importer.shotDate(withExif, created: made, now: now), Date(timeIntervalSince1970: 1_709_629_200))
        let plain = try picture("p.jpg", .jpeg, in: dir)
        XCTAssertEqual(Importer.shotDate(plain, created: made, now: now), made)
        XCTAssertEqual(Importer.shotDate(plain, created: nil, now: now), now)
    }

    func testSecondImportIsSkipped() async throws {
        let r = try rig(), url = try picture("a.jpg", .jpeg, in: r.dir)
        let same = ImportItem(file: url, assetID: "A1", created: nil)
        let res = await r.importer.run([same, same], now: Date(), progress: { _, _ in })
        XCTAssertEqual(res.alreadyHere, 1); XCTAssertEqual(res.imported.count, 1)
        let again = await r.importer.run([same], now: Date(), progress: { _, _ in })
        XCTAssertEqual(again.alreadyHere, 1); XCTAssertNil(again.rollID)
        let none = ImportItem(file: url, assetID: nil, created: nil)
        let twice = await r.importer.run([none, none], now: Date(), progress: { _, _ in })
        XCTAssertEqual(twice.imported.count, 2)
        let all = await r.store.allNegatives(); XCTAssertEqual(all.count, 3)
    }

    func testAFailedFileLeavesNothing() async throws {
        let r = try rig()
        let bad = r.dir.appendingPathComponent("bad.jpg"); try "not a picture".write(to: bad, atomically: true, encoding: .utf8)
        let items = [try picture("a.jpg", .jpeg, in: r.dir), bad, try picture("b.jpg", .jpeg, in: r.dir)]
            .map { ImportItem(file: $0, assetID: nil, created: nil) }
        let res = await r.importer.run(items, now: Date(), progress: { _, _ in })
        XCTAssertEqual(res.unreadable, 1); XCTAssertEqual(res.imported.count, 2)
        let all = await r.store.allNegatives(); XCTAssertEqual(all.count, 2)
        let names = try FileManager.default.contentsOfDirectory(atPath: r.root.path)
        XCTAssertEqual(names.filter { $0.hasPrefix(".") }, [])
        XCTAssertEqual(names.filter { UUID(uuidString: $0) != nil }.count, 2)
    }

    func testAllFailedLeavesNoRoll() async throws {
        let r = try rig()
        let bad = r.dir.appendingPathComponent("bad.jpg"); try "x".write(to: bad, atomically: true, encoding: .utf8)
        let before = await r.rolls.all()
        let res = await r.importer.run([ImportItem(file: bad, assetID: nil, created: nil)], now: Date(), progress: { _, _ in })
        XCTAssertNil(res.rollID); XCTAssertEqual(res.unreadable, 1)
        let after = await r.rolls.all(); XCTAssertEqual(after, before)
    }

    func testImportRollIsNeverCurrent() async throws {
        let r = try rig(), now = Date(timeIntervalSince1970: 1_000_000)
        let camera = try await r.rolls.current(startingWith: "neutral-200", at: now)
        let url = try picture("a.jpg", .jpeg, in: r.dir)
        _ = await r.importer.run([ImportItem(file: url, assetID: nil, created: nil)], now: now.addingTimeInterval(60), progress: { _, _ in })
        let cur = try await r.rolls.current(startingWith: "neutral-200", at: now)
        XCTAssertEqual(cur.id, camera.id)
        let r2 = try rig()
        let res = await r2.importer.run([ImportItem(file: url, assetID: nil, created: nil)], now: now, progress: { _, _ in })
        let started = try await r2.rolls.current(startingWith: "neutral-200", at: now)
        XCTAssertNotEqual(started.id, res.rollID); XCTAssertFalse(started.imported)
    }

    func testImportedFileKeepsItsExtension() async throws {
        let r = try rig(), url = try picture("a.tiff", .tiff, in: r.dir)
        let res = await r.importer.run([ImportItem(file: url, assetID: nil, created: nil)], now: Date(), progress: { _, _ in })
        let id = try XCTUnwrap(res.imported.first)
        let stored = try await r.store.url(for: .processed, of: id)
        XCTAssertEqual(stored.lastPathComponent, "processed.tiff")
        let missing = try await r.store.missingLayers(of: id); XCTAssertTrue(missing.isEmpty)
        let bytes = try await r.store.bytes(of: id); XCTAssertGreaterThan(bytes[.processed] ?? 0, 0)
        _ = try RawDecoder(gpu: try .shared()).decode(stored, .init(longEdge: 32))
        // A camera frame keeps its fixed name.
        let cam = Negative(id: UUID(), rollID: UUID(), shotAt: Date(), recipe: .neutral, layers: [.processed], processed: true, photosAssetID: nil)
        try await r.store.add(cam, files: [.processed: url])
        let camURL = try await r.store.url(for: .processed, of: cam.id)
        XCTAssertEqual(camURL.lastPathComponent, "processed.heic")
    }

    func testOldRecordsReadImportedAsNil() throws {
        let n = Negative(id: UUID(), rollID: UUID(), shotAt: Date(timeIntervalSince1970: 100), recipe: .neutral, layers: [.processed],
                         processed: true, photosAssetID: nil)
        let e = JSONEncoder(); e.outputFormatting = [.sortedKeys]
        let bytes = try e.encode(n)
        XCTAssertFalse(String(decoding: bytes, as: UTF8.self).contains("imported"))
        let back = try JSONDecoder().decode(Negative.self, from: bytes)
        XCTAssertNil(back.imported)
        XCTAssertEqual(try e.encode(back), bytes)
        let roll = #"{"id":"\#(UUID().uuidString)","stockID":"neutral-200","startedAt":10}"#
        XCTAssertFalse(try JSONDecoder().decode(Roll.self, from: Data(roll.utf8)).imported)
        let camera = Roll(stockID: "neutral-200", startedAt: Date(timeIntervalSince1970: 10), length: 36)
        XCTAssertFalse(String(decoding: try e.encode(camera), as: UTF8.self).contains("imported"))
        var imp = camera; imp.imported = true
        XCTAssertTrue(String(decoding: try e.encode(imp), as: UTF8.self).contains(#""imported":true"#))
    }

    func testASessionStreamsIntoOneRoll() async throws {
        let r = try rig(), now = Date(timeIntervalSince1970: 2_000_000)
        let session = r.importer.session(now: now)
        await session.add(ImportItem(file: try picture("a.jpg", .jpeg, in: r.dir), assetID: "A", created: nil))
        // The first frame is in the store, in its roll, before the next file has even arrived.
        let first = await session.result
        XCTAssertEqual(first.imported.count, 1); XCTAssertNotNil(first.rollID)
        let stored = await r.store.allNegatives(); XCTAssertEqual(stored.map(\.id), first.imported)
        await session.add(nil)                                                  // a pick that could not be copied
        await session.add(ImportItem(file: try picture("b.jpg", .jpeg, in: r.dir, grey: 0.3), assetID: "B", created: nil))
        await session.add(ImportItem(file: try picture("a2.jpg", .jpeg, in: r.dir), assetID: "A", created: nil))
        let res = await session.result
        XCTAssertEqual(res.imported.count, 2); XCTAssertEqual(res.unreadable, 1); XCTAssertEqual(res.alreadyHere, 1)
        XCTAssertEqual(res.rollID, first.rollID)
        let all = await r.store.allNegatives(); XCTAssertEqual(Set(all.map(\.rollID)), [try XCTUnwrap(res.rollID)])
        let rolls = await r.rolls.all(); XCTAssertEqual(rolls.filter(\.imported).count, 1)
    }

    func testASessionOfFailuresLeavesNoRoll() async throws {
        let r = try rig()
        let session = r.importer.session(now: Date())
        await session.add(nil); await session.add(nil)
        let res = await session.result
        XCTAssertNil(res.rollID); XCTAssertEqual(res.unreadable, 2)
        let rolls = await r.rolls.all(); XCTAssertTrue(rolls.isEmpty)
    }
}
