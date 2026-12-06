# Latitude 2, Phase 2C: Taking Photographs — Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Lifting from the lens (or pressing the Camera Control) takes a real photograph on the owner's Duo: the RAW is kept as a negative in Latitude's own store, a developed 10-bit HEIF with the RAW attached lands in Photos within seconds, the frame is counted on the current roll, and nothing is lost if the app is killed, the disk is full or Photos access is refused.

**Architecture:** The package grows what the store and the developer still lack for capture: a crash-safe launch sweep, explicit flushing, the `processed` and roll-move calls, change notification, a layer and develop path for a processed (non-RAW) negative, capture metadata in exports, and a roll book with lengthless rolls. The app adds a photo output to the camera feed (with a synthetic twin that writes a processed negative, so the simulator and the tests can shoot), a Photos library behind a protocol (with an in-memory fake), and a main-actor capture model that runs the pipeline: shoot → store → develop → Photos, one develop at a time, never blocking the next shot.

**Tech Stack:** Swift 6.4 in Swift 6 language mode, AVFoundation (`AVCapturePhotoOutput`), Photos (`PHPhotoLibrary`), ImageIO, Core Image, Metal, XCTest. No third-party packages.

**Spec:** `docs/superpowers/specs/2026-11-29-latitude-2-design.md` — §7.1 to §7.5 (the negative, developing, at the shutter, storage, recipe), §9.5 (rolls), §12.1 and §12.2 (status pill, lens release, Camera Control), §16, §19 item 3 (12 MP default, 48 MP one tap away). Carry-forward items 3 to 6 of the phase 1 plan's outcome.

**Phase 2C is split in two (builder's call).** 2C is the capture pipeline itself. **2D** follows with the exposure extras that need the pipeline first: exposures longer than 1/30, white balance tint and the grey-card reading (both need a white-balance field in the recipe), metering on the RAW against the sensor's own limit, and the match figure. Each ends on the owner's Duo.

## Decisions this plan makes (builder's calls; the owner may overrule)

| Question the spec leaves open | Decision |
|---|---|
| Both RAW layers in one shot | Not possible in one capture (one RAW pixel format per shot). Each shot saves ONE RAW: the sensor RAW (12 MP) by default, the ProRAW (48 MP) when "48" is on (§19 item 3). Both at once waits for a later phase. |
| Where "48" is switched | Tapping the status pill switches between 12 and 48; the pill shows `RAW 12` or `RAW 48`. Greyed with a reason where the camera cannot do ProRAW. |
| What goes to Photos | A 10-bit HEIF in Display P3 developed with the roll's film, with the RAW attached as the asset's alternate photo, in an album named "Latitude". If Photos refuses the pair, the HEIF and the DNG go in as two assets (as the current app learned). |
| Photos access | Read-write (the current app learned that add-only lets the app save frames it can never show again). If refused, photographs are still kept in Latitude's store and the pill says "SAVED · NOT IN PHOTOS". |
| The recipe in `PHAdjustmentData` | Waits for the editor phase: Latitude's store holds the recipe, which is the truth (§7.4). |
| When the develop runs | Straight after the shot (§7.3), one at a time on a background task, after the negative is safe in the store. A shot is never refused because developing is behind; the pill counts what is still being saved. |
| What the photo carries | Capture date, exposure time, ISO, f-number, focal length, lens, make and model, software "Latitude". No location in this plan (it needs its own permission and a setting). |
| The roll | One current roll, lengthless by default (§9.5), with the film it was started with. The pill shows the frame number on it: `07`, or `07/36` for a roll with a length. Starting a new roll and the roll screens are phase 4; 2C starts the first roll on the first shot. |
| A camera with no RAW | The shot is kept as a "processed negative": the camera's own HEIF as a `processed` layer, developed through the same graph (§7.3: "capture is never blocked"). |
| Shutter sound | The system's; iOS gives no public way to change it. |

## Global Constraints

- Branch `latitude-2/phase-2c`, cut from `latitude-2/phase-2b`. Same workspace rules, test commands, commit style and personal-photo rule as before (constraints copied forward). Never amend or rebase; add files by path; no attribution lines; never push.
- **Never lose a shot:** the negative is written to the store (flushed) before anything else happens to it; every later step may fail without losing it.
- **Honest readouts:** the status pill never says SAVED before the negative is in the store, and never says IN PHOTOS before Photos has the asset.
- Package tasks work only under `Packages/LatitudeKit`; app tasks only under `Latitude2/`, plus `Latitude2/project.yml` for the Photos usage string. Never touch `LatitudeCam/`, `design/ten-decks.html`, `.serena/`.
- The viewfinder keeps 30 frames a second and the controls keep working while photographs are being developed.
- AVFoundation and Photos calls that raise (not throw) must be guarded exactly as the current app learned (see the notes in Task 6).

## Review Focus

1. **The app is killed (or crashes) half way through saving a shot.** On the next launch the shot is either complete in the store or gone without trace — never a half folder; a staging folder that holds a complete negative is promoted, because it may be the only copy. (Task 1)
2. **Five shots in two seconds.** Every one is kept, counted and reaches Photos in order; the viewfinder keeps its frame rate; memory comes back down. (Task 8)
3. **Photos access refused, or limited.** Shots are still kept in the store and counted; the pill says so; nothing crashes; granting access later does not need a reinstall. (Tasks 7, 8)
4. **The disk is full.** The shot is refused before the camera fires, with the lens red and the reason, and nothing half-written is left. (Task 8)
5. **The camera is interrupted (a call) while a photo is being captured.** The frame is not counted, the pill says NOT SAVED with the reason, and the next shot works. (Tasks 6, 8)

---

### Task 0: Before starting

- [ ] **Step 1:** `git status --short` shows only `?? .serena/` and `?? design/ten-decks.html`.
- [ ] **Step 2:** `git switch -c latitude-2/phase-2c` from `latitude-2/phase-2b`.

---

### Task 1: The store survives a crash, flushes, and says what changed

**Files:**
- Modify: `Packages/LatitudeKit/Sources/LatitudeKit/NegativeStore.swift`
- Test: `Packages/LatitudeKit/Tests/LatitudeKitTests/NegativeStoreCaptureTests.swift`

**Interfaces:**
- Produces:
  ```swift
  public struct SweepResult: Sendable, Equatable { public let promoted: [UUID]; public let removed: Int }
  public enum StoreChange: Sendable, Equatable { case added(UUID), changed(UUID), removed(UUID) }
  extension NegativeStore {
      /// Run once at launch. A `.staging-` folder holding a decodable record whose layer files are all present is moved into place
      /// (it may be the only copy of a shot); any other `.staging-` or `.trash-` folder is removed. Folders already in place are untouched.
      public func sweep() throws -> SweepResult
      /// As `add(_:files:)`, but moves the files in instead of copying them when `moving` is true (the camera's temporary files).
      public func add(_ negative: Negative, files: [Layer: URL], moving: Bool) throws
      public func setProcessed(_ processed: Bool, of id: UUID) throws
      public func move(_ id: UUID, toRoll roll: UUID) throws
      /// A new stream per call; every add, record change and delete after the call is delivered to every open stream.
      public func changes() -> AsyncStream<StoreChange>
  }
  ```
- Durability: after writing each layer file and the record in the staging folder, and after the final rename, the files and the containing folder are flushed (`fcntl(F_FULLFSYNC)`; on failure fall back to `fsync`). The same for record rewrites.
- `add(_:files:)` keeps its behaviour and becomes `add(_:files:moving: false)`.

- [ ] **Step 1: Write the failing tests**

```swift
import XCTest
@testable import LatitudeKit

final class NegativeStoreCaptureTests: XCTestCase {
    private func negative(_ roll: UUID = UUID()) -> Negative {
        Negative(id: UUID(), rollID: roll, shotAt: Date(timeIntervalSince1970: 1_800_000_000), recipe: .neutral,
                 layers: [.sensorRAW], processed: false, photosAssetID: nil)
    }
    private func file(_ dir: URL, _ name: String, bytes: Int = 64) throws -> URL {
        let u = dir.appendingPathComponent(name); try Data(repeating: 7, count: bytes).write(to: u); return u
    }
    private func stage(_ n: Negative, in root: URL, withRecord: Bool, withLayer: Bool) throws -> URL {
        let s = root.appendingPathComponent(".staging-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: s, withIntermediateDirectories: true)
        if withLayer { _ = try file(s, "sensorRAW.dng") }
        if withRecord { try JSONEncoder().encode(n).write(to: s.appendingPathComponent("record.json")) }
        return s
    }

    func testSweepPromotesACompleteStagingFolderAndRemovesTheRest() async throws {
        let root = try temporaryDirectory(), store = try NegativeStore(root: root)
        let whole = negative(), half = negative(), noLayer = negative()
        _ = try stage(whole, in: root, withRecord: true, withLayer: true)
        _ = try stage(half, in: root, withRecord: false, withLayer: true)
        _ = try stage(noLayer, in: root, withRecord: true, withLayer: false)
        let trash = root.appendingPathComponent(".trash-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: trash, withIntermediateDirectories: true)

        let r = try await store.sweep()
        XCTAssertEqual(r.promoted, [whole.id]); XCTAssertEqual(r.removed, 3)
        let back = try await store.negative(whole.id); XCTAssertEqual(back, whole)
        let left = try FileManager.default.contentsOfDirectory(atPath: root.path).filter { $0.hasPrefix(".") }
        XCTAssertEqual(left, [])
        let none = try await store.missingLayers(of: whole.id); XCTAssertEqual(none, [])
    }
    func testSweepNeverOverwritesAFolderAlreadyInPlace() async throws {
        let root = try temporaryDirectory(), store = try NegativeStore(root: root), n = negative(), src = try temporaryDirectory()
        try await store.add(n, files: [.sensorRAW: try file(src, "a.dng", bytes: 10)])
        _ = try stage(n, in: root, withRecord: true, withLayer: true)          // a stale copy of the same id
        let r = try await store.sweep()
        XCTAssertEqual(r.promoted, []); XCTAssertEqual(r.removed, 1)
        let size = try FileManager.default.attributesOfItem(atPath: try await store.url(for: .sensorRAW, of: n.id).path)[.size] as? Int
        XCTAssertEqual(size, 10)
    }
    func testAddingByMovingLeavesNoCopyBehind() async throws {
        let root = try temporaryDirectory(), store = try NegativeStore(root: root), n = negative(), src = try temporaryDirectory()
        let f = try file(src, "capture.dng")
        try await store.add(n, files: [.sensorRAW: f], moving: true)
        XCTAssertFalse(FileManager.default.fileExists(atPath: f.path))
        let back = try await store.negative(n.id); XCTAssertEqual(back, n)
    }
    func testAFailedMoveLeavesTheSourceFiles() async throws {
        let root = try temporaryDirectory(), store = try NegativeStore(root: root), n = negative(), src = try temporaryDirectory()
        let f = try file(src, "capture.dng")
        do { try await store.add(n, files: [.sensorRAW: f, .depth: f], moving: true); XCTFail("mismatched layers must throw") }
        catch { XCTAssertEqual(error as? StoreError, .mismatchedLayers) }
        XCTAssertTrue(FileManager.default.fileExists(atPath: f.path))
    }
    func testProcessedAndRollMoveAreSavedAndAnnounced() async throws {
        let root = try temporaryDirectory(), store = try NegativeStore(root: root), n = negative(), src = try temporaryDirectory()
        let stream = await store.changes(); var it = stream.makeAsyncIterator()
        try await store.add(n, files: [.sensorRAW: try file(src, "a.dng")])
        let other = UUID()
        try await store.setProcessed(true, of: n.id)
        try await store.move(n.id, toRoll: other)
        try await store.delete(n.id)
        var seen: [StoreChange] = []
        for _ in 0..<4 { if let c = await it.next() { seen.append(c) } }
        XCTAssertEqual(seen, [.added(n.id), .changed(n.id), .changed(n.id), .removed(n.id)])
    }
    func testProcessedAndRollMoveRoundTrip() async throws {
        let root = try temporaryDirectory(), store = try NegativeStore(root: root), n = negative(), src = try temporaryDirectory()
        try await store.add(n, files: [.sensorRAW: try file(src, "a.dng")])
        let other = UUID()
        try await store.setProcessed(true, of: n.id); try await store.move(n.id, toRoll: other)
        let back = try await store.negative(n.id)
        XCTAssertTrue(back.processed); XCTAssertEqual(back.rollID, other)
        let inRoll = await store.negatives(inRoll: other); XCTAssertEqual(inRoll.map(\.id), [n.id])
    }
    func testUnknownNegativesThrow() async throws {
        let store = try NegativeStore(root: try temporaryDirectory()), id = UUID()
        do { try await store.setProcessed(true, of: id); XCTFail() } catch { XCTAssertEqual(error as? StoreError, .unknownNegative(id)) }
        do { try await store.move(id, toRoll: UUID()); XCTFail() } catch { XCTAssertEqual(error as? StoreError, .unknownNegative(id)) }
    }
}
```
  (`rollID` becomes `var` in `Negative` for the move; read `Negative.swift` and keep its tolerant decoding. If `negatives(inRoll:)` returns `[Negative]` the `.map(\.id)` stands; adapt only that accessor if it returns IDs.)

- [ ] **Step 2:** Run them and see them fail.
- [ ] **Step 3:** Implement. One continuation registry inside the actor; finished streams are dropped.
- [ ] **Step 4:** Full package suite. Expected: 7 new tests pass, nothing else changes.
- [ ] **Step 5:** Commit — `LatitudeKit: the store survives a crash, flushes, and says what changed`

---

### Task 2: A processed negative develops like a RAW one

**Files:**
- Modify: `Packages/LatitudeKit/Sources/LatitudeKit/Negative.swift` (add `case processed` to `Layer`, after the existing cases so old records still decode)
- Modify: `Packages/LatitudeKit/Sources/LatitudeKit/NegativeStore.swift` (file name `processed.heic`)
- Modify: `Packages/LatitudeKit/Sources/LatitudeKit/RawDecoder.swift`, `Developer.swift` (`Source.processed`)
- Test: `Packages/LatitudeKit/Tests/LatitudeKitTests/ProcessedNegativeTests.swift`

**Interfaces:**
- `Layer.processed` — the camera's own HEIF or JPEG. `Source.processed` develops it.
- `RawDecoder` opens a file that is not a RAW (no `CIRAWFilter` for it) with `CIImage(contentsOf:)` with `.applyOrientationProperty: true`, linearised into the working space (extended linear Display P3), and returns the same `LinearImage` as a RAW would; `fullSize` works for it too. A RAW file keeps its exact current path.
- `Developer.preview/tile/fullSize(…, source: .processed)` read the `processed` layer.

- [ ] **Step 1: Write the failing tests**

```swift
import XCTest
import CoreGraphics
import ImageIO
import UniformTypeIdentifiers
@testable import LatitudeKit

final class ProcessedNegativeTests: XCTestCase {
    /// A flat sRGB HEIF of the given grey, `w`×`h`, written to a temporary file.
    static func greyHEIF(_ v: UInt8, w: Int = 64, h: Int = 48, in dir: URL) throws -> URL {
        let cs = CGColorSpace(name: CGColorSpace.sRGB)!
        let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4, space: cs,
                            bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
        ctx.setFillColor(CGColor(colorSpace: cs, components: [CGFloat(v) / 255, CGFloat(v) / 255, CGFloat(v) / 255, 1])!)
        ctx.fill(CGRect(x: 0, y: 0, width: w, height: h))
        let url = dir.appendingPathComponent("grey-\(v).heic")
        let dest = CGImageDestinationCreateWithURL(url as CFURL, UTType.heic.identifier as CFString, 1, nil)!
        CGImageDestinationAddImage(dest, ctx.makeImage()!, nil)
        XCTAssertTrue(CGImageDestinationFinalize(dest))
        return url
    }
    func testAProcessedFileDecodesToLinearLight() throws {
        let dir = try temporaryDirectory(), url = try Self.greyHEIF(119, in: dir)
        let img = try RawDecoder(gpu: try .shared()).decode(url, .init(longEdge: 64))
        let px = try GPU.shared().read(img.texture)
        XCTAssertEqual(px[1], 0.18, accuracy: 0.02)                          // sRGB 119 is linear 0.18
        XCTAssertEqual(px[0], px[2], accuracy: 0.01)                         // neutral stays neutral
        XCTAssertEqual(img.fullSize, CGSize(width: 64, height: 48))
    }
    func testAProcessedNegativeDevelopsThroughTheStore() async throws {
        let root = try temporaryDirectory(), src = try temporaryDirectory(), gpu = try GPU.shared()
        let store = try NegativeStore(root: root)
        let n = Negative(id: UUID(), rollID: UUID(), shotAt: Date(), recipe: .neutral, layers: [.processed], processed: true, photosAssetID: nil)
        try await store.add(n, files: [.processed: try Self.greyHEIF(119, in: src)])
        let dev = try Developer(gpu: gpu, store: store)
        let size = try await dev.fullSize(n.id, source: .processed); XCTAssertEqual(size, CGSize(width: 64, height: 48))
        var noGrain = Recipe.neutral; noGrain.film.grain = 0
        let mid = gpu.read(try await dev.preview(n.id, recipe: noGrain, source: .processed, longEdge: 64))
        XCTAssertGreaterThan(mid[1], 0.2); XCTAssertEqual(mid[0], mid[2], accuracy: 0.02)
    }
    func testOldRecordsWithoutTheProcessedLayerStillLoad() throws {
        let json = #"{"id":"6B0B9E6A-4F0B-4C64-9B39-6C8E4D1D6A10","rollID":"6B0B9E6A-4F0B-4C64-9B39-6C8E4D1D6A11","shotAt":0,"layers":["sensorRAW"]}"#
        let n = try JSONDecoder().decode(Negative.self, from: Data(json.utf8))
        XCTAssertEqual(n.layers, [.sensorRAW])
    }
}
```

- [ ] **Step 2:** Run them and see them fail.
- [ ] **Step 3:** Implement.
- [ ] **Step 4:** Full package suite. Expected: 3 new tests pass; every RAW test unchanged.
- [ ] **Step 5:** Commit — `LatitudeKit: a processed negative develops like a RAW one`

---

### Task 3: The exported photo carries the capture's metadata

**Files:**
- Modify: `Packages/LatitudeKit/Sources/LatitudeKit/Exporter.swift`
- Test: `Packages/LatitudeKit/Tests/LatitudeKitTests/ExportMetadataTests.swift`

**Interfaces:**
- Produces:
  ```swift
  public struct CaptureMetadata: Sendable, Equatable {
      public var shotAt: Date
      public var timeZone: TimeZone
      public var exposureSeconds: Double?
      public var iso: Double?
      public var fNumber: Double?
      public var focalLengthMM: Double?
      public var lensModel: String?
      public var make: String          // "Apple"
      public var model: String         // e.g. "iPhone Duo"
      public init(shotAt: Date, timeZone: TimeZone = .current, exposureSeconds: Double? = nil, iso: Double? = nil, fNumber: Double? = nil,
                  focalLengthMM: Double? = nil, lensModel: String? = nil, make: String = "Apple", model: String)
  }
  // Exporter.export gains `metadata: CaptureMetadata? = nil` (last parameter before onTile).
  ```
- Written as EXIF `DateTimeOriginal`, `OffsetTimeOriginal`, `ExposureTime`, `ISOSpeedRatings`, `FNumber`, `FocalLength`, `LensModel`; TIFF `Make`, `Model`, `Software` = "Latitude", `DateTime`; orientation 1 (the pixels are already upright). Absent values are left out, never written as 0.

- [ ] **Step 1: Write the failing test**

```swift
import XCTest
import ImageIO
@testable import LatitudeKit

final class ExportMetadataTests: XCTestCase {
    func testTheExportedHEIFCarriesTheCapture() async throws {
        let root = try temporaryDirectory(), src = try temporaryDirectory(), out = try temporaryDirectory(), gpu = try GPU.shared()
        let store = try NegativeStore(root: root)
        let n = Negative(id: UUID(), rollID: UUID(), shotAt: Date(), recipe: .neutral, layers: [.processed], processed: true, photosAssetID: nil)
        try await store.add(n, files: [.processed: try ProcessedNegativeTests.greyHEIF(119, in: src)])
        let shot = ISO8601DateFormatter().date(from: "2026-12-03T10:20:30Z")!
        let meta = CaptureMetadata(shotAt: shot, timeZone: TimeZone(secondsFromGMT: 0)!, exposureSeconds: 1.0 / 125, iso: 400,
                                   fNumber: 1.78, focalLengthMM: 6.86, lensModel: "iPhone Duo back camera", model: "iPhone Duo")
        let url = out.appendingPathComponent("a.heic")
        _ = try await Exporter(developer: try Developer(gpu: gpu, store: store), gpu: gpu)
            .export(n.id, source: .processed, format: .heif10, to: url, metadata: meta)
        let props = try XCTUnwrap(CGImageSourceCopyPropertiesAtIndex(CGImageSourceCreateWithURL(url as CFURL, nil)!, 0, nil) as? [CFString: Any])
        let exif = try XCTUnwrap(props[kCGImagePropertyExifDictionary] as? [CFString: Any])
        let tiff = try XCTUnwrap(props[kCGImagePropertyTIFFDictionary] as? [CFString: Any])
        XCTAssertEqual(exif[kCGImagePropertyExifDateTimeOriginal] as? String, "2026:12:03 10:20:30")
        XCTAssertEqual(exif[kCGImagePropertyExifExposureTime] as? Double ?? 0, 0.008, accuracy: 1e-6)
        XCTAssertEqual((exif[kCGImagePropertyExifISOSpeedRatings] as? [Int])?.first, 400)
        XCTAssertEqual(exif[kCGImagePropertyExifFNumber] as? Double ?? 0, 1.78, accuracy: 0.001)
        XCTAssertEqual(tiff[kCGImagePropertyTIFFSoftware] as? String, "Latitude")
        XCTAssertEqual(tiff[kCGImagePropertyTIFFModel] as? String, "iPhone Duo")
        XCTAssertEqual((props[kCGImagePropertyOrientation] as? Int) ?? 1, 1)
    }
    func testNoMetadataMeansNoMadeUpValues() async throws {
        let root = try temporaryDirectory(), src = try temporaryDirectory(), out = try temporaryDirectory(), gpu = try GPU.shared()
        let store = try NegativeStore(root: root)
        let n = Negative(id: UUID(), rollID: UUID(), shotAt: Date(), recipe: .neutral, layers: [.processed], processed: true, photosAssetID: nil)
        try await store.add(n, files: [.processed: try ProcessedNegativeTests.greyHEIF(119, in: src)])
        let url = out.appendingPathComponent("b.heic")
        _ = try await Exporter(developer: try Developer(gpu: gpu, store: store), gpu: gpu).export(n.id, source: .processed, to: url)
        let props = CGImageSourceCopyPropertiesAtIndex(CGImageSourceCreateWithURL(url as CFURL, nil)!, 0, nil) as? [CFString: Any] ?? [:]
        let exif = props[kCGImagePropertyExifDictionary] as? [CFString: Any] ?? [:]
        XCTAssertNil(exif[kCGImagePropertyExifISOSpeedRatings]); XCTAssertNil(exif[kCGImagePropertyExifExposureTime])
    }
}
```

- [ ] **Step 2:** Run and see it fail. **Step 3:** Implement. **Step 4:** Full package suite; 2 new tests pass. **Step 5:** Commit — `LatitudeKit: exported photos carry the capture's metadata`

---

### Task 4: The roll book

**Files:**
- Create: `Packages/LatitudeKit/Sources/LatitudeKit/RollBook.swift`
- Test: `Packages/LatitudeKit/Tests/LatitudeKitTests/RollBookTests.swift`

**Interfaces:**
- Produces:
  ```swift
  public struct Roll: Codable, Sendable, Equatable, Identifiable {
      public let id: UUID
      public var stockID: String
      public let startedAt: Date
      public var length: Int?                      // nil: no length (the default, §9.5)
      public init(id: UUID = UUID(), stockID: String, startedAt: Date, length: Int? = nil)
      /// "07", or "07/36" with a length; two digits at least.
      public func frameLabel(_ frame: Int) -> String
  }
  /// The rolls, kept in `rolls.json` beside the store's folders (written atomically and flushed).
  public actor RollBook {
      public init(root: URL) throws
      /// The current roll, starting one with `stockID` if there is none.
      public func current(startingWith stockID: String, at now: Date) throws -> Roll
      public func startNew(stockID: String, length: Int?, at now: Date) throws -> Roll
      public func all() -> [Roll]                  // oldest first
  }
  ```
- A damaged or unreadable `rolls.json` is kept aside as `rolls.json.damaged-<date>` and a fresh book started; it never crashes and never deletes a negative.

- [ ] **Step 1: Write the failing tests**

```swift
import XCTest
@testable import LatitudeKit

final class RollBookTests: XCTestCase {
    func testFrameLabels() {
        let r = Roll(stockID: "neutral-200", startedAt: Date())
        XCTAssertEqual(r.frameLabel(7), "07"); XCTAssertEqual(r.frameLabel(123), "123")
        XCTAssertEqual(Roll(stockID: "neutral-200", startedAt: Date(), length: 36).frameLabel(7), "07/36")
    }
    func testTheFirstCallStartsARollAndLaterCallsKeepIt() async throws {
        let root = try temporaryDirectory(), t = Date(timeIntervalSince1970: 1_800_000_000)
        let book = try RollBook(root: root)
        let a = try await book.current(startingWith: "neutral-200", at: t)
        let b = try await book.current(startingWith: "something-else", at: t.addingTimeInterval(60))
        XCTAssertEqual(a, b); XCTAssertNil(a.length); XCTAssertEqual(a.stockID, "neutral-200")
        let reopened = try await RollBook(root: root).current(startingWith: "x", at: t)
        XCTAssertEqual(reopened, a)
    }
    func testStartingANewRollKeepsTheOldOne() async throws {
        let book = try RollBook(root: try temporaryDirectory()), t = Date()
        let a = try await book.current(startingWith: "neutral-200", at: t)
        let b = try await book.startNew(stockID: "neutral-200", length: 36, at: t.addingTimeInterval(1))
        XCTAssertNotEqual(a.id, b.id)
        let cur = try await book.current(startingWith: "x", at: t); XCTAssertEqual(cur, b)
        let all = await book.all(); XCTAssertEqual(all.map(\.id), [a.id, b.id])
    }
    func testADamagedBookIsSetAsideNotFatal() async throws {
        let root = try temporaryDirectory()
        try Data("not json".utf8).write(to: root.appendingPathComponent("rolls.json"))
        let book = try RollBook(root: root)
        let r = try await book.current(startingWith: "neutral-200", at: Date()); XCTAssertEqual(r.stockID, "neutral-200")
        let names = try FileManager.default.contentsOfDirectory(atPath: root.path)
        XCTAssertTrue(names.contains { $0.hasPrefix("rolls.json.damaged-") })
    }
}
```

- [ ] **Step 2:** Run and see them fail. **Step 3:** Implement. **Step 4:** Full package suite; 4 new tests pass. **Step 5:** Commit — `LatitudeKit: a roll book with lengthless rolls`

---

### Task 5: The Photos library, behind a protocol

**Files:**
- Create: `Latitude2/App/Capture/PhotoLibrary.swift`
- Modify: `Latitude2/project.yml` (add `INFOPLIST_KEY_NSPhotoLibraryUsageDescription: "Latitude saves your photographs to your library and shows the ones it took."`)
- Test: `Latitude2/Tests/PhotoLibraryTests.swift`

**Interfaces:**
- Produces:
  ```swift
  enum LibraryAccess: Sendable, Equatable { case full, limited, refused, notAsked }
  enum LibraryError: Error, Equatable { case refused, couldNotSave(String) }
  @MainActor protocol PhotoLibrary: AnyObject {
      var access: LibraryAccess { get }
      func requestAccess() async -> LibraryAccess
      /// Adds one asset: the developed HEIF as the photo and the RAW, when given, as its alternate; into the "Latitude" album.
      /// If the pair is refused, adds the two as separate assets and returns the photo's identifier.
      func save(photo: URL, raw: URL?, shotAt: Date) async throws -> String
  }
  @MainActor final class SystemPhotoLibrary: PhotoLibrary { init() }
  @MainActor final class MemoryPhotoLibrary: PhotoLibrary {            // for tests and the DEBUG synthetic feed
      init(access: LibraryAccess = .full)
      private(set) var saved: [(id: String, photo: Data, raw: Data?)]
      var failNextSave: LibraryError?
  }
  ```
- `SystemPhotoLibrary` follows the current app's working code (`LatitudeCam/Sources/PhotoExporter.swift`, read it): read-write authorisation; the RAW written to a temporary `.dng` file and added with `.alternatePhoto` and `shouldMoveFile = false`; the album found or created in the same change; the two-asset fallback when the paired change fails; the creation date set to `shotAt`. Files are read, never moved or deleted, by the library: the caller owns them.
- `.limited` saves normally (the asset is added and readable by the app).

- [ ] **Step 1: Write the failing tests** (against `MemoryPhotoLibrary`; the system one is exercised on the phone)

```swift
import XCTest
@testable import Latitude2

@MainActor final class PhotoLibraryTests: XCTestCase {
    func testTheMemoryLibrarySavesThePairAndReturnsAnID() async throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let p = dir.appendingPathComponent("p.heic"), r = dir.appendingPathComponent("r.dng")
        try Data([1, 2]).write(to: p); try Data([3]).write(to: r)
        let lib = MemoryPhotoLibrary()
        let id = try await lib.save(photo: p, raw: r, shotAt: Date())
        XCTAssertFalse(id.isEmpty); XCTAssertEqual(lib.saved.count, 1); XCTAssertEqual(lib.saved[0].raw, Data([3]))
        XCTAssertTrue(FileManager.default.fileExists(atPath: p.path))            // the caller owns the files
    }
    func testRefusedAccessThrows() async {
        let lib = MemoryPhotoLibrary(access: .refused)
        do { _ = try await lib.save(photo: URL(fileURLWithPath: "/nope"), raw: nil, shotAt: Date()); XCTFail() }
        catch { XCTAssertEqual(error as? LibraryError, .refused) }
    }
    func testAFailureCanBeInjected() async throws {
        let dir = FileManager.default.temporaryDirectory; let p = dir.appendingPathComponent(UUID().uuidString + ".heic")
        try Data([1]).write(to: p)
        let lib = MemoryPhotoLibrary(); lib.failNextSave = .couldNotSave("disk")
        do { _ = try await lib.save(photo: p, raw: nil, shotAt: Date()); XCTFail() } catch { XCTAssertEqual(error as? LibraryError, .couldNotSave("disk")) }
        _ = try await lib.save(photo: p, raw: nil, shotAt: Date()); XCTAssertEqual(lib.saved.count, 1)
    }
}
```

- [ ] **Step 2:** Run and see them fail. **Step 3:** Implement both. **Step 4:** App test command; 3 new tests pass. **Step 5:** Commit — `Latitude 2: the Photos library behind a protocol`

---

### Task 6: The camera takes a still

**Files:**
- Create: `Latitude2/App/Capture/StillCamera.swift`
- Modify: `Latitude2/App/Camera/CameraFeed.swift`, `Latitude2/App/Camera/SyntheticFeed.swift`
- Test: `Latitude2/Tests/StillCameraTests.swift`

**Interfaces:**
- Produces:
  ```swift
  enum StillSize: Sendable, Equatable { case sensor12, proRAW48 }
  struct StillAbilities: Sendable, Equatable { var sensorRAW: Bool; var proRAW: Bool }
  /// What one shot produced. The files are temporary and owned by the caller from now on.
  struct CapturedStill: Sendable {
      var layer: Layer                  // .sensorRAW, .proRAW or .processed
      var file: URL
      var metadata: CaptureMetadata
  }
  enum StillError: Error, Equatable { case notReady, interrupted(String), failed(String) }
  @MainActor protocol StillCamera: AnyObject {
      var stillAbilities: StillAbilities { get }
      func capture(_ size: StillSize) async throws -> CapturedStill
  }
  extension CameraFeed: StillCamera {}
  extension SyntheticFeed: StillCamera {}
  ```
- `CameraFeed` (follow the current app's hard-won rules — read `LatitudeCam/Sources/CameraManager.swift` `configurePhotoOutput`, `rawPixelFormat(for:in:)`, `configureCaptureRotation`, `captureStill`, `StillCaptureDelegate`):
  - An `AVCapturePhotoOutput` is added in `configure()` on the session queue; `maxPhotoQualityPrioritization = .quality` set BEFORE anything that depends on it; ProRAW enabled where supported; `maxPhotoDimensions` the largest supported; zero-shutter-lag, responsive and fast capture off; no depth in this plan. Its configuration is refreshed after the session is running (ProRAW support depends on the connection).
  - `stillAbilities`: sensor RAW when a Bayer RAW format is offered, ProRAW when `isAppleProRAWSupported`.
  - `capture(.sensor12)`: Bayer RAW format (`!isAppleProRAWPixelFormat`), no quality prioritization for RAW, no `maxPhotoDimensions`; `.proRAW48`: the ProRAW format with the largest dimensions. Without the asked RAW, the processed HEIF the camera offers (`layer: .processed`) — never a refusal for lack of RAW.
  - The photo connection's rotation from the rotation coordinator's `videoRotationAngleForHorizonLevelCapture` at the moment of the shot; the DNG keeps the camera's own orientation tag.
  - The delegate writes `fileDataRepresentation()` to a temporary file in the app's caches folder and is retained until it finishes; an error (including an interruption) finishes the call with `StillError`.
  - Metadata from the photo's own metadata dictionary and the device (exposure, ISO, f-number, focal length, lens, model).
  - While a capture is in flight a second `capture` waits for it; it is never issued on top.
- `SyntheticFeed` writes its current painted frame as a HEIF (`layer: .processed`) with metadata from its simulated readback; `stillAbilities` `(false, false)`. A DEBUG switch `LAT2_FAIL_CAPTURE=1` makes the next capture throw `.interrupted("A call is using the camera.")`.

- [ ] **Step 1: Write the failing tests**

```swift
import XCTest
import ImageIO
import LatitudeKit
@testable import Latitude2

@MainActor final class StillCameraTests: XCTestCase {
    func testTheSyntheticCameraShootsAProcessedHEIF() async throws {
        let feed = SyntheticFeed(); feed.start(); defer { feed.stop() }
        try await Task.sleep(for: .milliseconds(300))
        let still = try await feed.capture(.sensor12)
        XCTAssertEqual(still.layer, .processed)
        let src = try XCTUnwrap(CGImageSourceCreateWithURL(still.file as CFURL, nil))
        XCTAssertEqual(CGImageSourceGetCount(src), 1)
        XCTAssertEqual(still.metadata.iso ?? 0, feed.readback.iso, accuracy: 0.5)
        XCTAssertEqual(feed.stillAbilities, StillAbilities(sensorRAW: false, proRAW: false))
    }
    func testTwoCapturesAtOnceBothFinishOneAfterTheOther() async throws {
        let feed = SyntheticFeed(); feed.start(); defer { feed.stop() }
        try await Task.sleep(for: .milliseconds(300))
        async let a = feed.capture(.sensor12); async let b = feed.capture(.sensor12)
        let (x, y) = try await (a, b)
        XCTAssertNotEqual(x.file, y.file)
    }
    func testACaptureBeforeTheCameraRunsIsNotReady() async {
        let feed = SyntheticFeed()
        do { _ = try await feed.capture(.sensor12); XCTFail() } catch { XCTAssertEqual(error as? StillError, .notReady) }
    }
}
```

- [ ] **Step 2:** Run and see them fail. **Step 3:** Implement (synthetic first, then the real camera). **Step 4:** App test command; 3 new tests pass. **Step 5:** Commit — `Latitude 2: the camera takes a still, RAW where it can`

---

### Task 7: The capture model: shoot, keep, develop, Photos

**Files:**
- Create: `Latitude2/App/Capture/CaptureModel.swift`
- Modify: `Latitude2/App/Controls/ControlsModel.swift` (a fired lift calls the capture model instead of showing "NOT SAVED · CAPTURE COMES NEXT")
- Test: `Latitude2/Tests/CaptureModelTests.swift`

**Interfaces:**
- Consumes: `NegativeStore` (Task 1), `Developer`/`Exporter` with `.processed` and metadata (Tasks 2, 3), `RollBook` (Task 4), `PhotoLibrary` (Task 5), `StillCamera` (Task 6).
- Produces:
  ```swift
  @MainActor @Observable final class CaptureModel {
      init(camera: StillCamera, store: NegativeStore, rolls: RollBook, library: PhotoLibrary, exporter: Exporter,
           freeSpace: @escaping @Sendable () -> Int64, now: @escaping @Sendable () -> Date = Date.init)
      var size: StillSize                          // the 12 / 48 switch; persisted under "latitude2.size"
      private(set) var roll: Roll?
      private(set) var frame: Int                  // frames on the current roll
      private(set) var developing: Int             // shots kept but not yet in Photos
      private(set) var lastResult: CaptureResult?
      var canShoot: Bool { get }                   // false while storage is short; `refusal` then says why
      private(set) var refusal: String?            // "Storage is full."
      func fire() async -> CaptureResult
      func start() async                           // at launch: store.sweep(), the current roll and its frame count, and any kept-but-undeveloped shot queued again
  }
  enum CaptureResult: Equatable { case saved(frame: Int), savedNotInPhotos(frame: Int, why: String), notSaved(String) }
  ```
- The order for one shot, never changed:
  1. `freeSpace()` below 300 MB (enough for a 48 MP develop's scratch plus the RAW): `.notSaved("Storage is full.")`, the camera is never fired.
  2. `camera.capture(size)` — an error gives `.notSaved(reason)` and the frame is not counted.
  3. `store.add(negative, files: [still.layer: still.file], moving: true)` with `rollID` = the current roll, `recipe` = the roll's film at neutral strength, `processed` = (layer is `.processed`). A failure gives `.notSaved("The photograph could not be kept.")`.
  4. The frame is counted and the result returned: `.saved(frame:)`. The pill can now say SAVED.
  5. In the background, one at a time in shot order: export (12 MP from sensor RAW; 48 MP from ProRAW; processed from processed) as HEIF with the still's metadata to a temporary file; `library.save(photo:raw:shotAt:)` with the RAW file from the store (`store.url(for:of:)`); `store.setPhotosAssetID`; delete the temporary HEIF. `developing` counts down. A library refusal or failure leaves the negative kept and sets `lastResult` to `.savedNotInPhotos`; a develop failure is logged and the shot stays queued for the next launch.
- `ControlsModel.lensLifted(fired: true)` calls a new `onFire: (@MainActor () async -> CaptureResult)?` and shows its result as the notice: `"SAVED · 07"`, `"SAVED · NOT IN PHOTOS"`, `"NOT SAVED · <reason>"`. While `capture.canShoot` is false the lens is refusing with `refusal` as its sentence (the existing red state).

- [ ] **Step 1: Write the failing tests** (synthetic camera, temporary store, memory library)

```swift
import XCTest
import LatitudeKit
@testable import Latitude2

@MainActor final class CaptureModelTests: XCTestCase {
    private func make(library: MemoryPhotoLibrary = MemoryPhotoLibrary(), space: Int64 = 10_000_000_000) async throws
        -> (CaptureModel, SyntheticFeed, NegativeStore, MemoryPhotoLibrary) {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let store = try NegativeStore(root: root), gpu = try GPU.shared()
        let feed = SyntheticFeed(); feed.start(); try await Task.sleep(for: .milliseconds(300))
        let m = CaptureModel(camera: feed, store: store, rolls: try RollBook(root: root), library: library,
                             exporter: Exporter(developer: try Developer(gpu: gpu, store: store), gpu: gpu), freeSpace: { space })
        await m.start()
        return (m, feed, store, library)
    }
    private func drain(_ m: CaptureModel) async throws {
        for _ in 0..<100 where m.developing > 0 { try await Task.sleep(for: .milliseconds(100)) }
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
        let r = await m.fire(); XCTAssertEqual(r, .saved(frame: 1))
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
        let store = try NegativeStore(root: root), gpu = try GPU.shared(), rolls = try RollBook(root: root)
        let roll = try await rolls.current(startingWith: "neutral-200", at: Date())
        let src = FileManager.default.temporaryDirectory
        let n = Negative(id: UUID(), rollID: roll.id, shotAt: Date(), recipe: .neutral, layers: [.processed], processed: true, photosAssetID: nil)
        try await store.add(n, files: [.processed: try ProcessedHEIF.grey(119, in: src)])
        let lib = MemoryPhotoLibrary(), feed = SyntheticFeed()
        let m = CaptureModel(camera: feed, store: store, rolls: rolls, library: lib,
                             exporter: Exporter(developer: try Developer(gpu: gpu, store: store), gpu: gpu), freeSpace: { 10_000_000_000 })
        await m.start()
        try await drain(m)
        XCTAssertEqual(lib.saved.count, 1); XCTAssertEqual(m.frame, 1)
    }
}
```
  (`ProcessedHEIF.grey(_:in:)` is a small test helper in this file writing a flat sRGB HEIF, like the package test's; `SyntheticFeed.failNextCapture` is the internal hook behind `LAT2_FAIL_CAPTURE`.)

- [ ] **Step 2:** Run and see them fail. **Step 3:** Implement; then wire `ControlsModel.onFire`. Update the ControlsModel tests that expected "NOT SAVED · CAPTURE COMES NEXT" to the new notices (say which). **Step 4:** App test command (3 runs); 6 new tests pass. **Step 5:** Commit — `Latitude 2: shoot, keep, develop, Photos`

---

### Task 8: The app takes photographs

**Files:**
- Modify: `Latitude2/App/Latitude2App.swift`, `Latitude2/App/Screen/CameraScreen.swift`
- Test: `Latitude2/Tests/CameraScreenTests.swift` (add)

**Interfaces / behaviour:**
- The store lives in `Application Support/Negatives` (backed up, §7.4; never cleaned automatically). At launch: `CaptureModel.start()` (sweep, roll, frame count, unfinished develops). Photos access is asked the first time a shot reaches the library step, not at launch.
- Free space from `URLResourceValues.volumeAvailableCapacityForImportantUsage` of the store's folder, read before each shot.
- The status pill: `NEUTRAL 200 · 07 · RAW 12` (film from the roll, frame label, size); while shots are developing it adds ` · SAVING 2`; notices replace it for two seconds as today. Tapping the pill switches 12 / 48 (only where ProRAW is available; otherwise it says `RAW 48 NEEDS PRORAW` as a notice and stays on 12; on the synthetic camera it reads `PROCESSED`). The pill stays at least 44 pt tall; its text must fit (cap or scale as the pill does today).
- `ScreenText.look(live:)` is replaced by a pure `ScreenText.pill(stock:frame:size:developing:live:)`; test it.
- DEBUG: the synthetic feed uses `MemoryPhotoLibrary` so the simulator never touches the Mac's library.

- [ ] **Step 1: Write the failing tests**

```swift
    func testThePillSaysFilmFrameSizeAndSaving() {
        let roll = Roll(stockID: "neutral-200", startedAt: Date())
        XCTAssertEqual(ScreenText.pill(roll: roll, frame: 7, size: .sensor12, developing: 0, live: true), "NEUTRAL 200 · 07 · RAW 12")
        XCTAssertEqual(ScreenText.pill(roll: roll, frame: 7, size: .proRAW48, developing: 2, live: true), "NEUTRAL 200 · 07 · RAW 48 · SAVING 2")
        XCTAssertEqual(ScreenText.pill(roll: nil, frame: 0, size: .sensor12, developing: 0, live: false), "NEUTRAL 200")
        XCTAssertEqual(ScreenText.pill(roll: Roll(stockID: "neutral-200", startedAt: Date(), length: 36), frame: 7, size: .sensor12, developing: 0, live: true),
                       "NEUTRAL 200 · 07/36 · RAW 12")
    }
```

- [ ] **Step 2:** Run and see it fail. **Step 3:** Implement. **Step 4:** App test command; screenshots of the pill (Duo folded, 18 Pro) after one shot and while saving, into `design/screens/latitude-2/phase-2c/`; look at them. **Step 5:** Commit — `Latitude 2: the app takes photographs`

---

### Task 9: Final review, then on the Duo

- [ ] **Step 1:** A whole-branch review (most capable model) against the Review Focus and the order in Task 7.
- [ ] **Step 2:** Build, install, launch on the owner's Duo with the console attached. Shoot ten frames at 12 MP and five at 48 MP; record for each the time from lift to SAVED and from lift to IN PHOTOS, the viewfinder's frame rate meanwhile, and memory before and after.
- [ ] **Step 3:** Ask the owner to check: the photographs are in Photos in the "Latitude" album, upright in every way the phone was held, with the RAW attached (Photos shows RAW); colour looks right next to Apple's camera; the frame count goes up; a call during a shot; refusing Photos access, then allowing it in Settings; force-quitting the app straight after a shot and opening it again (the shot must be there and reach Photos).
- [ ] **Step 4:** Note anything for 2D.

## What this plan leaves out, on purpose

| Left out | Where it comes |
|---|---|
| Exposures longer than 1/30; white balance tint and the grey-card reading; metering on the RAW against the sensor's own limit; the match figure | Plan 2D |
| Both RAW layers in one shot; depth; bracketing; HDR gain maps | Later phases (gain maps: phase 8) |
| The recipe in `PHAdjustmentData`; "not in Photos" handling and re-export; the roll and negative screens; starting a new roll; storage screen | Phase 4 (and the editor phase for `PHAdjustmentData`) |
| Location in photos | Needs its own permission and a setting (phase 4) |
| Lens choice and zoom | Needs a design round with the owner |
