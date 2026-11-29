# Latitude 2, Phase 1: Render Core and the Negative — Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Develop a sensor RAW file through one renderer to an on-screen-sized image and to a full-size exported file, with the frame stored as a negative plus a recipe.

**Two places this plan narrows the spec.** Spec §16 says phase 1 develops "to screen": here that means a screen-sized image the app will show, because the app target and its first screen are phase 2. Spec §15 kept the RAW test files in the repository: they are 14 to 75 MB each and the repository has no large-file storage, so they stay out of git. The spec has been updated to say both.

**Architecture:** A local Swift package, `LatitudeKit`, holds everything in this phase: the recipe, the negative store, the RAW decoder, the Metal render graph and the exporter. It has no interface. The Latitude 2 app target (phase 2) and the tests are its only callers. A small command-line tool in the package develops a file on the Mac so the result can be looked at.

**Tech Stack:** Swift 6.4 in Swift 6 language mode, Metal (shaders compiled at run time from source text), Core Image (`CIRAWFilter` only), ImageIO, XCTest. No third-party packages.

**Spec:** `docs/superpowers/specs/2026-11-29-latitude-2-design.md` — sections 7, 8, 9.2, 9.5, 15 and 16 apply to this phase.

## Global Constraints

- Package path `Packages/LatitudeKit`. Platforms: iOS 26, macOS 26.
- Swift 6 language mode with complete concurrency checking. No `@unchecked Sendable` without a one-line reason beside it.
- No third-party dependencies.
- Working space for every texture between decode and display: extended linear Display P3, `MTLPixelFormat.rgba16Float`.
- Shaders live as `.metal` text files in the package's resources and are compiled with `MTLDevice.makeLibrary(source:options:)`. `swift test` does not build `.metal` files, so build-time compilation cannot be used.
- Order of stages is fixed by spec §8: decode, camera colour, white balance, exposure, film, tools, display transform, grain, output. This phase implements decode, exposure, film (Neutral only), display transform (SDR) and grain. The other slots exist and pass the image through.
- Grain is sized against the frame's long edge, never in pixels (spec §8 stage 7).
- Nothing in this phase touches the current app's sources or `LatitudeCam.xcodeproj`.
- Test command, run from the repository root:
  ```bash
  swift test --package-path Packages/LatitudeKit 2>&1 | tail -25
  ```
- RAW test files are not in git. They live in `Packages/LatitudeKit/Tests/Fixtures/` (ignored). A test that needs one calls `try fixture("name.dng")`, which throws `XCTSkip` when the file is missing.
- Commits: one per task, message in the repository's existing style (`Area: what changed`), no attribution lines.
- Do not touch the untracked `design/ten-decks.html` or `.serena/`.

## Review Focus

Inputs the spec implies and that are most likely to bite. Each has a test in the task named.

1. **A truncated or non-RAW file handed to the decoder.** It must throw `RawError.unreadable`, not crash or return a blank image. (Task 4)
2. **A recipe written by a newer version, with a tool this version does not know.** It must load, ignore the unknown tool when rendering, and write the unknown tool back unchanged. (Task 2)
3. **A negative whose layer file has been deleted from disk.** It must load with that layer reported missing, and developing it must throw `StoreError.layerMissing`, not crash. (Task 3)
4. **A 48 MP image on a phone with little memory.** Export must never hold more than one tile of working texture plus the output. (Task 7)
5. **A RAW shot with the phone turned.** The developed image must come out upright, with width and height swapped where the file says so. (Task 4)

---

### Task 0: Before starting

**Files:** none created.

- [ ] **Step 1: Confirm the earlier work is committed**

Run: `git status --short`
Expected: only `?? .serena/` and `?? design/ten-decks.html`. If `LatitudeCam/Sources/CameraManager.swift`, `DeviceApertureCapability.swift`, `WaistLevelModel.swift` or `UI/WaistLevelScreen.swift` show as modified, stop and ask the owner to have them committed. Phase 2 reuses the auto-ISO fallback in them.

- [ ] **Step 2: Branch**

Run: `git switch -c latitude-2/phase-1`

- [ ] **Step 3: Ignore the fixtures folder**

Append to `.gitignore`:
```
# RAW test files shot on the owner's Duo: too large for git.
Packages/LatitudeKit/Tests/Fixtures/
```

- [ ] **Step 4: Ask the owner for two files**

The owner shoots one frame on the Duo with the current app set to save RAW, once as Sensor RAW and once as ProRAW, holding the phone upright, and one more Sensor RAW with the phone turned on its side. They AirDrop the three DNG files to the Mac. Save them as `Packages/LatitudeKit/Tests/Fixtures/sensor.dng`, `proraw.dng` and `sensor-turned.dng`. Tasks 1 to 3 and 5 do not need them, so work continues while waiting.

- [ ] **Step 5: Commit**

```bash
git add .gitignore && git commit -m "Latitude 2: ignore RAW test fixtures"
```

---

### Task 1: The package

**Files:**
- Create: `Packages/LatitudeKit/Package.swift`
- Create: `Packages/LatitudeKit/Sources/LatitudeKit/LatitudeKit.swift`
- Create: `Packages/LatitudeKit/Tests/LatitudeKitTests/Support.swift`
- Test: `Packages/LatitudeKit/Tests/LatitudeKitTests/PackageTests.swift`

**Interfaces:**
- Produces: library product `LatitudeKit`; `enum LatitudeKit { static let recipeFormatVersion = 1 }`; test helpers `func fixture(_ name: String) throws -> URL` (throws `XCTSkip("Fixture <name> is not on this machine")` when absent) and `func temporaryDirectory() throws -> URL` (unique, created, removed in `addTeardownBlock`).

- [ ] **Step 1: Write the failing test**

```swift
import XCTest
@testable import LatitudeKit

final class PackageTests: XCTestCase {
    func testRecipeFormatVersionIsOne() {
        XCTAssertEqual(LatitudeKit.recipeFormatVersion, 1)
    }
    func testMissingFixtureSkips() {
        XCTAssertThrowsError(try fixture("no-such-file.dng")) { XCTAssertTrue($0 is XCTSkip) }
    }
}
```

- [ ] **Step 2: Run it to see it fail**

Run the test command. Expected: the package does not exist, so the command fails.

- [ ] **Step 3: Write `Package.swift` and the two source files**

`Package.swift`: tools version 6.0; `platforms: [.iOS(.v26), .macOS(.v26)]`; one library target `LatitudeKit` with `resources: [.process("Shaders")]`; one test target `LatitudeKitTests` depending on it; `swiftLanguageModes: [.v6]`. Create an empty `Sources/LatitudeKit/Shaders/` folder with a `.gitkeep` so the resource rule resolves.

- [ ] **Step 4: Run the tests**

Expected: 2 tests pass.

- [ ] **Step 5: Commit**

```bash
git add Packages/LatitudeKit && git commit -m "LatitudeKit: package scaffold"
```

---

### Task 2: The recipe

**Files:**
- Create: `Packages/LatitudeKit/Sources/LatitudeKit/Recipe.swift`
- Test: `Packages/LatitudeKit/Tests/LatitudeKitTests/RecipeTests.swift`

**Interfaces:**
- Produces:
  ```swift
  public struct Recipe: Codable, Equatable, Sendable {
      public var version: Int                 // LatitudeKit.recipeFormatVersion when written here
      public var film: FilmSetting
      public var exposure: Double             // stops, -3...3
      public var unknown: [String: JSONValue] // tools this version does not know, kept verbatim
      public static let neutral: Recipe       // Neutral 200 at full strength, exposure 0
      public func encoded() throws -> Data    // sorted keys, so equal recipes give equal bytes
      public init(data: Data) throws
  }
  public struct FilmSetting: Codable, Equatable, Sendable {
      public var stockID: String      // "neutral-200"
      public var strength: Double     // 0...1
      public var grain: Double        // 0...1
      public var grainSize: Double    // 0...1
  }
  public indirect enum JSONValue: Codable, Equatable, Sendable { case null, bool(Bool), number(Double), string(String), array([JSONValue]), object([String: JSONValue]) }
  public enum RecipeError: Error, Equatable { case notARecipe, fromTheFuture(version: Int) }
  ```
- Rule for versions: a recipe whose `version` is greater than this build's still loads if its known fields decode. `fromTheFuture` is thrown only when a known field is missing or has the wrong type.

- [ ] **Step 1: Write the failing tests**

```swift
final class RecipeTests: XCTestCase {
    func testRoundTripIsExact() throws {
        var r = Recipe.neutral; r.exposure = 0.35; r.film.grain = 0.4
        XCTAssertEqual(try Recipe(data: r.encoded()), r)
        XCTAssertEqual(try r.encoded(), try Recipe(data: r.encoded()).encoded())
    }
    func testUnknownToolIsKeptAndWrittenBack() throws {
        let json = #"{"version":3,"film":{"stockID":"neutral-200","strength":1,"grain":0.18,"grainSize":0.4},"exposure":0,"dehaze":{"amount":0.5,"note":"new"}}"#
        let r = try Recipe(data: Data(json.utf8))
        XCTAssertEqual(r.unknown["dehaze"], .object(["amount": .number(0.5), "note": .string("new")]))
        let again = try Recipe(data: r.encoded())
        XCTAssertEqual(again.unknown["dehaze"], r.unknown["dehaze"])
        XCTAssertEqual(again.version, 3)
    }
    func testNeutralIsNeutral() {
        XCTAssertEqual(Recipe.neutral.film.stockID, "neutral-200")
        XCTAssertEqual(Recipe.neutral.film.strength, 1)
        XCTAssertEqual(Recipe.neutral.exposure, 0)
    }
    func testGarbageIsRejected() {
        XCTAssertThrowsError(try Recipe(data: Data("not json".utf8))) { XCTAssertEqual($0 as? RecipeError, .notARecipe) }
    }
    func testFutureRecipeMissingAKnownFieldSaysSo() {
        let json = #"{"version":9,"exposure":0}"#
        XCTAssertThrowsError(try Recipe(data: Data(json.utf8))) { XCTAssertEqual($0 as? RecipeError, .fromTheFuture(version: 9)) }
    }
}
```

- [ ] **Step 2: Run them to see them fail** — expected: `Recipe` is not defined.
- [ ] **Step 3: Implement `Recipe.swift`.** Decode through a `[String: JSONValue]` first, lift the known keys out, keep the rest in `unknown`; encode by merging `unknown` back. `JSONEncoder.outputFormatting = [.sortedKeys]`.
- [ ] **Step 4: Run the tests** — expected: 5 pass.
- [ ] **Step 5: Commit** — `git commit -m "LatitudeKit: versioned recipe that keeps what it does not know"`

---

### Task 3: The negative store

**Files:**
- Create: `Packages/LatitudeKit/Sources/LatitudeKit/Negative.swift`
- Create: `Packages/LatitudeKit/Sources/LatitudeKit/NegativeStore.swift`
- Test: `Packages/LatitudeKit/Tests/LatitudeKitTests/NegativeStoreTests.swift`

**Interfaces:**
- Consumes: `Recipe` (Task 2).
- Produces:
  ```swift
  public enum Layer: String, Codable, CaseIterable, Sendable { case sensorRAW, proRAW, depth, gainMap }
  public struct Negative: Codable, Equatable, Identifiable, Sendable {
      public let id: UUID
      public let rollID: UUID
      public let shotAt: Date
      public var recipe: Recipe
      public var layers: Set<Layer>        // what was saved, whether or not the file is still there
      public var processed: Bool           // true when no RAW layer exists: a "processed negative" (spec §7.3)
      public var photosAssetID: String?    // nil until written to Photos
  }
  public enum StoreError: Error, Equatable { case unknownNegative(UUID), layerMissing(Layer), cannotWrite }
  public actor NegativeStore {
      public init(root: URL) throws
      public func add(_ negative: Negative, files: [Layer: URL]) throws      // copies the files in
      public func negative(_ id: UUID) throws -> Negative
      public func negatives(inRoll rollID: UUID) -> [Negative]               // oldest first
      public func url(for layer: Layer, of id: UUID) throws -> URL           // throws .layerMissing if not on disk
      public func missingLayers(of id: UUID) throws -> Set<Layer>
      public func setRecipe(_ recipe: Recipe, for id: UUID) throws
      public func setPhotosAssetID(_ assetID: String?, for id: UUID) throws
      public func delete(_ id: UUID) throws
      public func delete(layer: Layer, of id: UUID) throws
      public func bytes(inRoll rollID: UUID) -> Int64
      /// Frames whose Photos copy is gone: clears their photosAssetID and returns their ids. Never deletes a negative. (spec §7.4)
      public func reconcile(assetsStillInPhotos: Set<String>) throws -> [UUID]
  }
  ```
- The layout on disk is the builder's choice (spec §17). It must survive a relaunch: a second `NegativeStore(root:)` on the same folder sees the same negatives.

- [ ] **Step 1: Write the failing tests**

```swift
final class NegativeStoreTests: XCTestCase {
    private func file(_ bytes: Int, in dir: URL, _ name: String) throws -> URL {
        let u = dir.appendingPathComponent(name); try Data(count: bytes).write(to: u); return u
    }
    private func make(roll: UUID = UUID(), layers: Set<Layer> = [.sensorRAW]) -> Negative {
        Negative(id: UUID(), rollID: roll, shotAt: Date(timeIntervalSince1970: 1_800_000_000), recipe: .neutral,
                 layers: layers, processed: false, photosAssetID: nil)
    }
    func testAddThenReopenSeesTheSameNegative() async throws {
        let root = try temporaryDirectory(), src = try temporaryDirectory()
        let n = make()
        try await NegativeStore(root: root).add(n, files: [.sensorRAW: try file(1000, in: src, "a.dng")])
        let reopened = try NegativeStore(root: root)
        let back = try await reopened.negative(n.id)
        XCTAssertEqual(back, n)
        let size = await reopened.bytes(inRoll: n.rollID)
        XCTAssertEqual(size, 1000)
    }
    func testDeletedLayerFileIsReportedNotCrashed() async throws {
        let root = try temporaryDirectory(), src = try temporaryDirectory()
        let n = make(layers: [.sensorRAW, .proRAW]), store = try NegativeStore(root: root)
        try await store.add(n, files: [.sensorRAW: try file(10, in: src, "a.dng"), .proRAW: try file(20, in: src, "b.dng")])
        try FileManager.default.removeItem(at: try await store.url(for: .proRAW, of: n.id))
        let missing = try await store.missingLayers(of: n.id)
        XCTAssertEqual(missing, [.proRAW])
        do { _ = try await store.url(for: .proRAW, of: n.id); XCTFail("expected layerMissing") }
        catch { XCTAssertEqual(error as? StoreError, .layerMissing(.proRAW)) }
    }
    func testReconcileNeverDeletesANegative() async throws {
        let root = try temporaryDirectory(), src = try temporaryDirectory(), store = try NegativeStore(root: root)
        let kept = make(), gone = make()
        for n in [kept, gone] { try await store.add(n, files: [.sensorRAW: try file(5, in: src, "\(n.id).dng")]) }
        try await store.setPhotosAssetID("A", for: kept.id); try await store.setPhotosAssetID("B", for: gone.id)
        let lost = try await store.reconcile(assetsStillInPhotos: ["A"])
        XCTAssertEqual(lost, [gone.id])
        let after = try await store.negative(gone.id)
        XCTAssertNil(after.photosAssetID)
        let stillThere = try await store.missingLayers(of: gone.id)
        XCTAssertTrue(stillThere.isEmpty)
    }
    func testDeletingOneLayerKeepsTheOthers() async throws {
        let root = try temporaryDirectory(), src = try temporaryDirectory(), store = try NegativeStore(root: root)
        let n = make(layers: [.sensorRAW, .proRAW])
        try await store.add(n, files: [.sensorRAW: try file(10, in: src, "a.dng"), .proRAW: try file(20, in: src, "b.dng")])
        try await store.delete(layer: .proRAW, of: n.id)
        let size = await store.bytes(inRoll: n.rollID)
        XCTAssertEqual(size, 10)
        let layers = try await store.negative(n.id).layers
        XCTAssertEqual(layers, [.sensorRAW])
    }
    func testRollListsOldestFirstAndUnknownIDThrows() async throws {
        let root = try temporaryDirectory(), src = try temporaryDirectory(), store = try NegativeStore(root: root), roll = UUID()
        var a = make(roll: roll), b = make(roll: roll)
        a = Negative(id: a.id, rollID: roll, shotAt: Date(timeIntervalSince1970: 200), recipe: .neutral, layers: [.sensorRAW], processed: false, photosAssetID: nil)
        b = Negative(id: b.id, rollID: roll, shotAt: Date(timeIntervalSince1970: 100), recipe: .neutral, layers: [.sensorRAW], processed: false, photosAssetID: nil)
        for n in [a, b] { try await store.add(n, files: [.sensorRAW: try file(1, in: src, "\(n.id).dng")]) }
        let ids = await store.negatives(inRoll: roll).map(\.id)
        XCTAssertEqual(ids, [b.id, a.id])
        do { _ = try await store.negative(UUID()); XCTFail("expected unknownNegative") } catch { XCTAssertTrue(error is StoreError) }
    }
}
```

- [ ] **Step 2: Run them to see them fail** — expected: `NegativeStore` is not defined.
- [ ] **Step 3: Implement `Negative.swift` and `NegativeStore.swift`.** Each negative's record is written atomically, so a crash mid-write leaves the old record.
- [ ] **Step 4: Run the tests** — expected: 5 pass.
- [ ] **Step 5: Commit** — `git commit -m "LatitudeKit: negative store that survives relaunch and missing files"`

---

### Task 4: Decoding a RAW file to linear light

**Files:**
- Create: `Packages/LatitudeKit/Sources/LatitudeKit/Metal/GPU.swift`
- Create: `Packages/LatitudeKit/Sources/LatitudeKit/LinearImage.swift`
- Create: `Packages/LatitudeKit/Sources/LatitudeKit/RawDecoder.swift`
- Test: `Packages/LatitudeKit/Tests/LatitudeKitTests/RawDecoderTests.swift`

**Interfaces:**
- Produces:
  ```swift
  public final class GPU: Sendable {                      // one per process
      public static func shared() throws -> GPU           // throws GPUError.noMetal where there is no device
      public let device: MTLDevice
      public let queue: MTLCommandQueue
      public func texture(width: Int, height: Int) throws -> MTLTexture   // rgba16Float, shader read and write, render target
      public var largestEdgeRequested: Int { get }                       // longest side of any texture asked for since the last reset
      public func resetLargestEdge()
      public func read(_ texture: MTLTexture) -> [Float]                 // RGBA, row-major, for tests and export
  }
  public enum GPUError: Error { case noMetal, outOfMemory }
  public struct LinearImage: @unchecked Sendable {        // MTLTexture is not Sendable; the texture is never written after creation
      public let texture: MTLTexture                      // rgba16Float, extended linear Display P3, upright
      public var width: Int { texture.width }
      public var height: Int { texture.height }
      public let fullSize: CGSize                         // the file's full upright size, even when decoded smaller
      public init(texture: MTLTexture, fullSize: CGSize)
  }
  public enum RawError: Error, Equatable { case unreadable }
  public struct RawDecoder: Sendable {
      public struct Options: Sendable { public var classicDecoder = false; public var longEdge: Int? = nil  // nil = full size
          public init(classicDecoder: Bool = false, longEdge: Int? = nil) }
      public init(gpu: GPU)
      public func decode(_ url: URL, _ options: Options = .init()) throws -> LinearImage
      /// One tile of the full-size image, in full-size pixel coordinates with the origin top-left.
      public func decode(_ url: URL, region: CGRect, _ options: Options = .init()) throws -> LinearImage
  }
  ```
- `CIRAWFilter` is created with its look switched off so the result is linear and scene-referred: `baselineExposure = 0`, `shadowBias = 0`, `boostAmount = 0`, `localToneMapAmount = 0`, `isGamutMappingEnabled = false`, `extendedDynamicRangeAmount = 1`. Sharpening and noise reduction stay at the decoder's defaults in this phase. `classicDecoder` picks the newest decoder version that is not the machine-learning one. Render with a `CIContext` whose `workingColorSpace` and output space are extended linear Display P3 and whose `workingFormat` is `.RGBAh`, with `cacheIntermediates = false`.
- The image is turned upright from the file's orientation before it is returned.

- [ ] **Step 1: Write the failing tests**

```swift
final class RawDecoderTests: XCTestCase {
    func testNonRawFileIsUnreadableNotACrash() throws {
        let dir = try temporaryDirectory(), u = dir.appendingPathComponent("fake.dng")
        try Data("this is not a raw file".utf8).write(to: u)
        XCTAssertThrowsError(try RawDecoder(gpu: .shared()).decode(u)) { XCTAssertEqual($0 as? RawError, .unreadable) }
    }
    func testTruncatedRawIsUnreadable() throws {
        let real = try fixture("sensor.dng"), dir = try temporaryDirectory(), u = dir.appendingPathComponent("cut.dng")
        try Data(contentsOf: real).prefix(4096).write(to: u)
        XCTAssertThrowsError(try RawDecoder(gpu: .shared()).decode(u)) { XCTAssertEqual($0 as? RawError, .unreadable) }
    }
    func testDecodeGivesARealPictureAtTheAskedSize() throws {
        let gpu = try GPU.shared(), img = try RawDecoder(gpu: gpu).decode(try fixture("sensor.dng"), .init(longEdge: 512))
        XCTAssertEqual(max(img.width, img.height), 512)
        let px = gpu.read(img.texture)
        XCTAssertFalse(px.contains { $0.isNaN })
        XCTAssertGreaterThan(px.max() ?? 0, 0.05)          // not a blank frame
        XCTAssertEqual(img.fullSize.width / img.fullSize.height, CGFloat(img.width) / CGFloat(img.height), accuracy: 0.01)
    }
    func testTurnedPhoneComesOutUpright() throws {
        let d = RawDecoder(gpu: try .shared())
        let upright = try d.decode(try fixture("sensor.dng"), .init(longEdge: 256))
        let turned = try d.decode(try fixture("sensor-turned.dng"), .init(longEdge: 256))
        XCTAssertGreaterThan(upright.height, upright.width)   // shot upright: taller than wide
        XCTAssertGreaterThan(turned.width, turned.height)     // shot on its side: wider than tall
    }
    func testRegionMatchesTheSamePartOfTheWholeImage() throws {
        let gpu = try GPU.shared(), d = RawDecoder(gpu: gpu), u = try fixture("sensor.dng")
        let whole = try d.decode(u)
        let tile = try d.decode(u, region: CGRect(x: 256, y: 512, width: 64, height: 64))
        let a = gpu.read(whole.texture), b = gpu.read(tile.texture)
        for y in 0..<64 { for x in 0..<64 { for c in 0..<3 {
            XCTAssertEqual(a[((512 + y) * whole.width + 256 + x) * 4 + c], b[(y * 64 + x) * 4 + c], accuracy: 0.002)
        } } }
    }
    func testProRawDecodesThroughTheSamePath() throws {
        let img = try RawDecoder(gpu: try .shared()).decode(try fixture("proraw.dng"), .init(longEdge: 512))
        XCTAssertEqual(max(img.width, img.height), 512)
    }
}
```

- [ ] **Step 2: Run them to see them fail** — expected: `RawDecoder` is not defined.
- [ ] **Step 3: Implement `GPU.swift`, `LinearImage.swift` and `RawDecoder.swift`.**
- [ ] **Step 4: Run the tests** — expected: `testNonRawFileIsUnreadableNotACrash` passes on any machine; the other five pass when the fixtures are present and skip when they are not. If they skip, say so in the report.
- [ ] **Step 5: Commit** — `git commit -m "LatitudeKit: decode RAW to upright linear half-float"`

---

### Task 5: The render graph

**Files:**
- Create: `Packages/LatitudeKit/Sources/LatitudeKit/Shaders/Develop.metal`
- Create: `Packages/LatitudeKit/Sources/LatitudeKit/Film.swift`
- Create: `Packages/LatitudeKit/Sources/LatitudeKit/RenderGraph.swift`
- Test: `Packages/LatitudeKit/Tests/LatitudeKitTests/RenderGraphTests.swift`

**Interfaces:**
- Consumes: `GPU`, `LinearImage` (Task 4); `Recipe` (Task 2).
- Produces:
  ```swift
  public struct FilmStock: Sendable, Equatable {
      public let id: String, name: String
      public let contrast: Double          // slope at mid grey, 1 = neutral
      public let shoulder: Double          // white point in multiples of mid grey; larger keeps more highlight
      public let gains: SIMD3<Double>      // colour balance, 1,1,1 = neutral
      public static let neutral200: FilmStock          // id "neutral-200", contrast 1, shoulder 16.7, gains 1,1,1
      public static func stock(id: String) -> FilmStock // unknown id gives neutral200
  }
  public enum Display: Sendable { case sdr }             // HDR is phase 8
  public struct RenderGraph: Sendable {
      public init(gpu: GPU) throws                       // compiles Develop.metal once
      /// `frame` says where this image sits in the full frame, so a tile gets the same grain as the whole.
      public func render(_ image: LinearImage, recipe: Recipe, display: Display = .sdr,
                         frame: CGRect? = nil, grain: Bool = true) throws -> MTLTexture
  }
  ```
- Output texture: `rgba16Float`, holding display-encoded Display P3 values in 0...1 (the sRGB transfer curve applied).
- The maths, per pixel, in this order:
  1. Exposure: `rgb *= pow(2, recipe.exposure)`.
  2. Film: `rgb *= mix(1, stock.gains, strength)`; then per channel `y = 0.18 * pow(x / 0.18, contrast)` with `contrast = mix(1, stock.contrast, strength)`.
  3. Display transform (SDR): `d = y * (1 + y / (w * w)) / (1 + y)` with `w = stock.shoulder * 0.18`; then scale so that scene mid grey 0.18 lands on display linear 0.18: `d *= 0.18 / (0.18 * (1 + 0.18 / (w * w)) / 1.18)`; clamp to 0...1; apply the sRGB transfer curve.
  4. Grain: a value-noise field sampled at `uv * (48 + 400 * (1 - grainSize))` where `uv` is the pixel's position in the full frame divided by the frame's long edge, so the count is cells across the long edge and an upright and a sideways shot get the same grain; amplitude `grain * 0.08`, weighted by `1 - abs(2 * luma - 1) * 0.6`; added equally to all three channels after the transfer curve.
- Unknown tools in `recipe.unknown` are ignored.

- [ ] **Step 1: Write the failing tests**

```swift
final class RenderGraphTests: XCTestCase {
    private func flat(_ v: Float, _ w: Int = 32, _ h: Int = 32) throws -> LinearImage {   // helper: a uniform linear image
        let gpu = try GPU.shared(), t = try gpu.texture(width: w, height: h)
        var px = [Float16](repeating: 0, count: w * h * 4)
        for i in 0..<(w * h) { px[i*4] = Float16(v); px[i*4+1] = Float16(v); px[i*4+2] = Float16(v); px[i*4+3] = 1 }
        px.withUnsafeBytes { t.replace(region: MTLRegionMake2D(0, 0, w, h), mipmapLevel: 0, withBytes: $0.baseAddress!, bytesPerRow: w * 8) }
        return LinearImage(texture: t, fullSize: CGSize(width: w, height: h))
    }
    private func srgb(_ linear: Double) -> Float { Float(linear <= 0.0031308 ? 12.92 * linear : 1.055 * pow(linear, 1 / 2.4) - 0.055) }
    private func noGrain() -> Recipe { var r = Recipe.neutral; r.film.grain = 0; return r }

    func testMidGreyStaysMidGrey() throws {
        let gpu = try GPU.shared(), out = try RenderGraph(gpu: gpu).render(try flat(0.18), recipe: noGrain())
        XCTAssertEqual(gpu.read(out)[0], srgb(0.18), accuracy: 0.004)
    }
    func testOneStopUpEqualsDoubleTheLight() throws {
        let gpu = try GPU.shared(), g = try RenderGraph(gpu: gpu)
        var up = noGrain(); up.exposure = 1
        let a = gpu.read(try g.render(try flat(0.09), recipe: up))[0]
        let b = gpu.read(try g.render(try flat(0.18), recipe: noGrain()))[0]
        XCTAssertEqual(a, b, accuracy: 0.002)
    }
    func testHighlightsRollOffAndNeverExceedOne() throws {
        let gpu = try GPU.shared(), g = try RenderGraph(gpu: gpu)
        let v4 = gpu.read(try g.render(try flat(0.18 * 16), recipe: noGrain()))[0]    // four stops over
        let v6 = gpu.read(try g.render(try flat(0.18 * 64), recipe: noGrain()))[0]    // six stops over
        XCTAssertLessThan(v4, v6 + 0.0001); XCTAssertLessThanOrEqual(v6, 1); XCTAssertGreaterThan(v4, 0.9)
    }
    func testNeutralFilmAddsNoColour() throws {
        let gpu = try GPU.shared(), px = gpu.read(try RenderGraph(gpu: gpu).render(try flat(0.3), recipe: noGrain()))
        XCTAssertEqual(px[0], px[1], accuracy: 0.001); XCTAssertEqual(px[1], px[2], accuracy: 0.001)
    }
    func testSameInputGivesSameOutput() throws {
        let gpu = try GPU.shared(), g = try RenderGraph(gpu: gpu), img = try flat(0.18, 64, 64)
        XCTAssertEqual(gpu.read(try g.render(img, recipe: .neutral)), gpu.read(try g.render(img, recipe: .neutral)))
    }
    func testGrainIsThereAndCentredOnTheTone() throws {
        let gpu = try GPU.shared(), g = try RenderGraph(gpu: gpu), img = try flat(0.18, 128, 128)
        var r = Recipe.neutral; r.film.grain = 1
        let px = gpu.read(try g.render(img, recipe: r)), red = stride(from: 0, to: px.count, by: 4).map { px[$0] }
        let mean = red.reduce(0, +) / Float(red.count)
        XCTAssertEqual(mean, srgb(0.18), accuracy: 0.01)
        XCTAssertGreaterThan((red.max() ?? 0) - (red.min() ?? 0), 0.03)
    }
    func testGrainKeepsItsSizeAgainstTheFrame() throws {
        // The same picture at two resolutions: grain must cover the same fraction of the frame, so the big one
        // averaged down 4x must match the small one.
        let gpu = try GPU.shared(), g = try RenderGraph(gpu: gpu)
        var r = Recipe.neutral; r.film.grain = 1; r.film.grainSize = 1
        let small = gpu.read(try g.render(try flat(0.18, 64, 64), recipe: r))
        let big = gpu.read(try g.render(try flat(0.18, 256, 256), recipe: r))
        var worst: Float = 0
        for y in 0..<64 { for x in 0..<64 {
            var sum: Float = 0
            for dy in 0..<4 { for dx in 0..<4 { sum += big[((y*4+dy) * 256 + x*4+dx) * 4] } }
            worst = max(worst, abs(sum / 16 - small[(y * 64 + x) * 4]))
        } }
        XCTAssertLessThan(worst, 0.02)
    }
    func testATileGetsTheSameGrainAsTheWhole() throws {
        let gpu = try GPU.shared(), g = try RenderGraph(gpu: gpu)
        var r = Recipe.neutral; r.film.grain = 1
        let whole = gpu.read(try g.render(try flat(0.18, 128, 128), recipe: r))
        let tile = LinearImage(texture: try flat(0.18, 32, 32).texture, fullSize: CGSize(width: 128, height: 128))
        let part = gpu.read(try g.render(tile, recipe: r, frame: CGRect(x: 64, y: 32, width: 32, height: 32)))
        for y in 0..<32 { for x in 0..<32 { XCTAssertEqual(part[(y * 32 + x) * 4], whole[((32 + y) * 128 + 64 + x) * 4], accuracy: 0.001) } }
    }
    func testUnknownToolIsIgnored() throws {
        let gpu = try GPU.shared(), g = try RenderGraph(gpu: gpu), img = try flat(0.18)
        var r = noGrain(); r.unknown["dehaze"] = .object(["amount": .number(1)])
        XCTAssertEqual(gpu.read(try g.render(img, recipe: r)), gpu.read(try g.render(img, recipe: noGrain())))
    }
}
```

- [ ] **Step 2: Run them to see them fail** — expected: `RenderGraph` is not defined.
- [ ] **Step 3: Implement `Develop.metal`, `Film.swift` and `RenderGraph.swift`.** One compute kernel does stages 1 to 4. Load the shader text from `Bundle.module`. When `frame` is nil the image is the whole frame.
- [ ] **Step 4: Run the tests** — expected: 9 pass, with no fixture needed.
- [ ] **Step 5: Commit** — `git commit -m "LatitudeKit: one render graph, frame-sized grain"`

---

### Task 6: Developing a negative

**Files:**
- Create: `Packages/LatitudeKit/Sources/LatitudeKit/Developer.swift`
- Test: `Packages/LatitudeKit/Tests/LatitudeKitTests/DeveloperTests.swift`

**Interfaces:**
- Consumes: `NegativeStore`, `Layer`, `StoreError` (Task 3); `RawDecoder` (Task 4); `RenderGraph` (Task 5).
- Produces:
  ```swift
  public enum Source: Sendable { case sensorRAW, proRAW }
  public struct Developer: Sendable {
      public init(gpu: GPU, store: NegativeStore) throws
      /// For the screen: the long edge is at most `longEdge` points times the screen's scale.
      public func preview(_ id: UUID, recipe: Recipe? = nil, source: Source = .sensorRAW, longEdge: Int) async throws -> MTLTexture
      /// One tile of the full-size picture. `region` is in full-size pixels, origin top-left.
      public func tile(_ id: UUID, recipe: Recipe? = nil, source: Source = .sensorRAW, region: CGRect) async throws -> MTLTexture
      public func fullSize(_ id: UUID, source: Source = .sensorRAW) async throws -> CGSize
  }
  ```
- `recipe: nil` means the negative's own saved recipe.
- A missing layer file surfaces as `StoreError.layerMissing`. An unreadable file surfaces as `RawError.unreadable`.
- `classicDecoder` is not exposed yet. It is a setting, wired in phase 4.

- [ ] **Step 1: Write the failing tests**

```swift
final class DeveloperTests: XCTestCase {
    private func stored(_ layer: Layer = .sensorRAW, _ name: String = "sensor.dng") async throws -> (Developer, NegativeStore, UUID, GPU) {
        let gpu = try GPU.shared(), store = try NegativeStore(root: try temporaryDirectory())
        let n = Negative(id: UUID(), rollID: UUID(), shotAt: Date(), recipe: .neutral, layers: [layer], processed: false, photosAssetID: nil)
        try await store.add(n, files: [layer: try fixture(name)])
        return (try Developer(gpu: gpu, store: store), store, n.id, gpu)
    }
    func testPreviewIsTheAskedSize() async throws {
        let (dev, _, id, _) = try await stored()
        let t = try await dev.preview(id, longEdge: 400)
        XCTAssertEqual(max(t.width, t.height), 400)
    }
    func testEditorPathAndExportPathAgree() async throws {
        // Spec §15: one renderer. A full-size tile averaged down must match the same part of the preview.
        let (dev, _, id, gpu) = try await stored()
        var r = Recipe.neutral; r.film.grain = 0; r.exposure = 0.5
        let full = try await dev.fullSize(id), scale = 8
        let preview = gpu.read(try await dev.preview(id, recipe: r, longEdge: Int(max(full.width, full.height)) / scale))
        let pw = Int(full.width) / scale
        let region = CGRect(x: 1024, y: 1024, width: 512, height: 512)
        let tile = gpu.read(try await dev.tile(id, recipe: r, region: region))
        var worst: Float = 0
        for y in 0..<(512 / scale) { for x in 0..<(512 / scale) {
            var sum: Float = 0
            for dy in 0..<scale { for dx in 0..<scale { sum += tile[((y*scale+dy) * 512 + x*scale+dx) * 4 + 1] } }
            let p = preview[((1024 / scale + y) * pw + 1024 / scale + x) * 4 + 1]
            worst = max(worst, abs(sum / Float(scale * scale) - p))
        } }
        XCTAssertLessThan(worst, 0.03)
    }
    func testRecipeChangesThePictureAndTheSavedRecipeIsTheDefault() async throws {
        let (dev, store, id, gpu) = try await stored()
        let plain = gpu.read(try await dev.preview(id, longEdge: 128))
        var bright = Recipe.neutral; bright.exposure = 1
        try await store.setRecipe(bright, for: id)
        let saved = gpu.read(try await dev.preview(id, longEdge: 128))
        XCTAssertGreaterThan(saved.reduce(0, +), plain.reduce(0, +))
    }
    func testMissingLayerFileThrowsLayerMissing() async throws {
        let (dev, store, id, _) = try await stored()
        try FileManager.default.removeItem(at: try await store.url(for: .sensorRAW, of: id))
        do { _ = try await dev.preview(id, longEdge: 128); XCTFail("expected layerMissing") }
        catch { XCTAssertEqual(error as? StoreError, .layerMissing(.sensorRAW)) }
    }
    func testAskingForALayerThatWasNeverSavedThrowsLayerMissing() async throws {
        let (dev, _, id, _) = try await stored()
        do { _ = try await dev.preview(id, source: .proRAW, longEdge: 128); XCTFail("expected layerMissing") }
        catch { XCTAssertEqual(error as? StoreError, .layerMissing(.proRAW)) }
    }
}
```

- [ ] **Step 2: Run them to see them fail** — expected: `Developer` is not defined.
- [ ] **Step 3: Implement `Developer.swift`.** `preview` decodes at `longEdge` and renders the whole frame. `tile` decodes the region and passes it as `frame`.
- [ ] **Step 4: Run the tests** — expected: 5 pass with fixtures present, 5 skip without.
- [ ] **Step 5: Commit** — `git commit -m "LatitudeKit: develop a negative for screen or by tile"`

---

### Task 7: Exporting a full-size file

**Files:**
- Create: `Packages/LatitudeKit/Sources/LatitudeKit/Exporter.swift`
- Test: `Packages/LatitudeKit/Tests/LatitudeKitTests/ExporterTests.swift`

**Interfaces:**
- Consumes: `Developer` (Task 6).
- Produces:
  ```swift
  public enum ExportFormat: Sendable { case heif10, jpeg }
  public struct Exporter: Sendable {
      public init(developer: Developer, gpu: GPU)
      public static let tileEdge = 1024
      /// Writes a Display P3 file with its colour profile embedded. Returns the file's pixel size.
      @discardableResult
      public func export(_ id: UUID, recipe: Recipe? = nil, source: Source = .sensorRAW, format: ExportFormat = .heif10,
                         to url: URL, onTile: (@Sendable (Int, Int) -> Void)? = nil) async throws -> CGSize   // onTile(done, total)
  }
  ```
- Memory rule (Review Focus 4): at most one tile's working textures are alive at a time. Tiles are developed one after another and their 8-bit or 10-bit rows copied into the output buffer; no full-size half-float texture is ever made. The test holds this to account through `GPU.largestEdgeRequested`. That the tiles are released one by one is for the reviewer to confirm by reading the loop.
- `heif10` writes 10 bits a channel; `jpeg` writes 8 bits at quality 0.95.

- [ ] **Step 1: Write the failing tests**

```swift
import ImageIO

final class ExporterTests: XCTestCase {
    private func setUp(_ name: String = "sensor.dng", _ layer: Layer = .sensorRAW) async throws -> (Exporter, Developer, UUID, GPU) {
        let gpu = try GPU.shared(), store = try NegativeStore(root: try temporaryDirectory())
        let n = Negative(id: UUID(), rollID: UUID(), shotAt: Date(), recipe: .neutral, layers: [layer], processed: false, photosAssetID: nil)
        try await store.add(n, files: [layer: try fixture(name)])
        let dev = try Developer(gpu: gpu, store: store)
        return (Exporter(developer: dev, gpu: gpu), dev, n.id, gpu)
    }
    func testExportIsFullSizeP3AndTenBit() async throws {
        let (ex, dev, id, _) = try await setUp(), out = try temporaryDirectory().appendingPathComponent("a.heic")
        let size = try await ex.export(id, to: out)
        let full = try await dev.fullSize(id)
        XCTAssertEqual(size, full)
        let src = try XCTUnwrap(CGImageSourceCreateWithURL(out as CFURL, nil)), img = try XCTUnwrap(CGImageSourceCreateImageAtIndex(src, 0, nil))
        XCTAssertEqual(CGSize(width: img.width, height: img.height), full)
        XCTAssertEqual(img.colorSpace?.name, CGColorSpace.displayP3)
        XCTAssertGreaterThanOrEqual(img.bitsPerComponent, 10)
    }
    func testTilesMeetWithNoSeam() async throws {
        // A column either side of the first tile boundary must differ no more than neighbours elsewhere do.
        let (ex, _, id, _) = try await setUp(), out = try temporaryDirectory().appendingPathComponent("a.jpg")
        var r = Recipe.neutral; r.film.grain = 1
        try await ex.export(id, recipe: r, format: .jpeg, to: out)
        let img = try XCTUnwrap(CGImageSourceCreateImageAtIndex(try XCTUnwrap(CGImageSourceCreateWithURL(out as CFURL, nil)), 0, nil))
        let data = try XCTUnwrap(img.dataProvider?.data as Data?), bpr = img.bytesPerRow, bpp = img.bitsPerPixel / 8
        func step(_ x: Int) -> Double { var s = 0.0; for y in stride(from: 0, to: img.height, by: 7) {
            s += abs(Double(data[y * bpr + x * bpp]) - Double(data[y * bpr + (x - 1) * bpp])) }; return s }
        let seam = step(Exporter.tileEdge), usual = (step(Exporter.tileEdge - 40) + step(Exporter.tileEdge + 40)) / 2
        XCTAssertLessThan(seam, usual * 1.5 + 50)
    }
    func testProgressCountsEveryTileOnce() async throws {
        let (ex, dev, id, _) = try await setUp(), out = try temporaryDirectory().appendingPathComponent("a.jpg")
        let full = try await dev.fullSize(id), e = CGFloat(Exporter.tileEdge)
        let expected = Int((full.width / e).rounded(.up)) * Int((full.height / e).rounded(.up))
        let seen = Counter()
        try await ex.export(id, format: .jpeg, to: out) { done, total in seen.add(done, total) }
        XCTAssertEqual(seen.calls, expected); XCTAssertEqual(seen.lastTotal, expected); XCTAssertEqual(seen.lastDone, expected)
    }
    func testProRaw48MegapixelsExportsWithoutAFullSizeFloatTexture() async throws {
        let (ex, _, id, gpu) = try await setUp("proraw.dng", .proRAW), out = try temporaryDirectory().appendingPathComponent("big.heic")
        gpu.resetLargestEdge()
        let size = try await ex.export(id, source: .proRAW, to: out)
        XCTAssertGreaterThan(size.width * size.height, 40_000_000)
        XCTAssertLessThanOrEqual(gpu.largestEdgeRequested, Exporter.tileEdge)   // no working texture was ever bigger than one tile
    }
}
final class Counter: @unchecked Sendable {   // test-only; guarded by the lock
    private let lock = NSLock(); private(set) var calls = 0, lastDone = 0, lastTotal = 0
    func add(_ d: Int, _ t: Int) { lock.lock(); calls += 1; lastDone = d; lastTotal = t; lock.unlock() }
}
```

- [ ] **Step 2: Run them to see them fail** — expected: `Exporter` is not defined.
- [ ] **Step 3: Implement `Exporter.swift`.**
- [ ] **Step 4: Run the tests** — expected: 4 pass with fixtures present, 4 skip without.
- [ ] **Step 5: Commit** — `git commit -m "LatitudeKit: tiled full-size export in Display P3"`

---

### Task 8: A tool to look at the result, and the speed check

**Files:**
- Create: `Packages/LatitudeKit/Sources/latitude-develop/main.swift`
- Modify: `Packages/LatitudeKit/Package.swift` (add the executable target; macOS only)
- Create: `Packages/LatitudeKit/README.md`
- Test: `Packages/LatitudeKit/Tests/LatitudeKitTests/SpeedTests.swift`

**Interfaces:**
- Consumes: everything above.
- Produces: `swift run --package-path Packages/LatitudeKit latitude-develop <in.dng> <out.heic|out.jpg> [--exposure <stops>] [--grain <0-1>] [--proraw]`. It makes a temporary store, adds the file as a negative, exports it, prints the output size and the seconds taken, and exits non-zero with a one-line message on any error.

- [ ] **Step 1: Write the speed test**

```swift
final class SpeedTests: XCTestCase {
    func testPreviewDevelopTime() async throws {
        let gpu = try GPU.shared(), store = try NegativeStore(root: try temporaryDirectory())
        let n = Negative(id: UUID(), rollID: UUID(), shotAt: Date(), recipe: .neutral, layers: [.sensorRAW], processed: false, photosAssetID: nil)
        try await store.add(n, files: [.sensorRAW: try fixture("sensor.dng")])
        let dev = try Developer(gpu: gpu, store: store)
        _ = try await dev.preview(n.id, longEdge: 1200)            // warm up: shader compile, decoder
        let t0 = Date(); for _ in 0..<5 { _ = try await dev.preview(n.id, longEdge: 1200) }
        let each = Date().timeIntervalSince(t0) / 5
        print("PREVIEW_SECONDS \(each)")
        XCTAssertLessThan(each, 1.0)   // a loose guard on the Mac; the 100 ms target is checked on the phone in phase 2
    }
}
```

- [ ] **Step 2: Run it to see it pass or skip**, and note the printed `PREVIEW_SECONDS`.
- [ ] **Step 3: Write `main.swift`, add the target, write `README.md`.** The README says what the package is, how to run the tests, where the fixtures go and how to get them, and how to run the tool. Keep it under 40 lines.
- [ ] **Step 4: Run the tool on the fixture**

Run: `swift run --package-path Packages/LatitudeKit latitude-develop Packages/LatitudeKit/Tests/Fixtures/sensor.dng /tmp/latitude-sensor.heic`
Expected: a line with the pixel size and the seconds, exit code 0, and a file that opens in Preview as an upright picture with natural colour. Then run it with a text file as input. Expected: one line saying the file is not readable, exit code 1.

- [ ] **Step 5: Run the whole suite** with the test command. Expected: every test passes or skips, none fails.
- [ ] **Step 6: Commit** — `git commit -m "LatitudeKit: develop tool, README, speed check"`

---

### Task 9: Owner's check

**Files:** none.

- [ ] **Step 1:** Develop the owner's three fixture files with the tool, at exposure 0 and at +1, to `design/screens/latitude-2/phase-1/`.
- [ ] **Step 2:** Show the owner each developed picture beside the same shot as Apple's own app renders it. Ask whether colour and brightness look natural and whether the turned shot is upright.
- [ ] **Step 3:** Record what the owner says in the phase's ledger. A complaint about the look is not a phase 1 failure unless the picture is wrong (turned, clipped, colour-shifted): the film looks are phase 3.

## What this phase leaves out, on purpose

| Left out | Where it comes |
|---|---|
| The app target, any screen, the viewfinder's live path | Phase 2 |
| Capturing layers, writing to Apple Photos, `PHAdjustmentData` | Phase 2 |
| The other 20 films, halation, every editor tool | Phases 3 and 6 |
| Measured camera profiles and real white balance | Phase 5 |
| HDR output and gain maps | Phase 8 |
| The classic-decoder setting | Phase 4 |
| Speed on a phone | Phase 2 |

---

## Outcome (2026-11-30)

Tasks 0 to 8 are built, each reviewed, and the whole branch reviewed on the most capable model with one fix round after it. 86 tests: 83 pass, 3 are skipped for lack of RAW files, 0 fail. Task 9, the owner's check, is not done.

### Proven on a real RAW file

One stand-in file was used with the owner's permission: an iPhone 15 Pro Max DNG, 2268 x 4032, a compressed linear DNG and not from the Duo.

- Decode, develop for the screen and tiled export all run on it.
- The screen path and the full-size tile path agree to within 0.01 (limit 0.03).
- Exported HEIF and JPEG pixels match the developed picture, patch by patch.
- By eye, beside Apple's own rendering: upright, no tile seams, natural colour, a little flatter than Apple's.
- Release build on the Mac: about 0.02 s for a 1200-pixel preview, about 0.25 s for the full-size export.

### Not proven, and why

| What | Why not |
|---|---|
| A file shot with the phone turned comes out upright | No turned fixture. Test skipped. |
| ProRAW decodes and exports; 48 MP stays within the memory rule | No ProRAW fixture. Tests skipped. |
| A true Bayer sensor RAW from the Duo | The stand-in is a linear DNG. |
| Any speed or memory figure on a phone | Phase 2. |
| A disk that really fills during an export; power loss during a save | Not reproducible in a test here. |
| The classic-decoder choice | It rests on a guess about which decoder version uses machine learning. |

### Changes to this plan made while building

These are the controller's rulings. Each was made to keep work moving and each can be undone.

1. `swift-tools-version` 6.2, not 6.0: the iOS 26 platform value does not exist before 6.2.
2. Shaders are copied as resources (`.copy`), not processed.
3. Textures use shared storage, so tests can fill them from the processor.
4. Grain is sized against the frame's long edge, so an upright and a sideways shot match. The plan's text and the first instruction disagreed.
5. Grain amplitude 0.08 is peak to peak.
6. Each negative gets its own grain, seeded from its id.
7. `FilmSetting` keeps unknown fields too, not only `Recipe`.
8. `StoreError` gained `alreadyExists`, `mismatchedLayers`, `lastLayer` and `damagedRecord`; the store gained `damagedNegatives()`, `allNegatives()` and `rollIDs()`.
9. The store refuses to delete a negative's last layer, and never sets the `processed` flag: that is the caller's.
10. The negative's record carries a schema number, tolerates missing fields, and keeps unknown layer names and keys.
11. A whole-frame decode that is exactly zero everywhere is treated as unreadable. Tiles are never checked this way.
12. `RawError` gained `outOfBounds`. A preview with a long edge of zero or less throws it.
13. The exporter does one small whole-frame develop before any tile, writes its raster into a memory-mapped temporary file with the space reserved first, and writes the result to a temporary file before moving it into place.
14. One develop session per export: the RAW is opened and the recipe read once.
15. The enum `LatitudeKit` was renamed `RecipeFormat`, because it shadowed the module's name.
16. Test hooks on `GPU` and the classic-decoder option are internal.
17. The unused stage slots are comments in the shader, not pass-through code.

### Carries into phase 2, in this order

1. **Autorelease pools.** Each RAW opened in async code leaves about 27 MB until a pool drains. Wrap the synchronous Core Image work: in `Developer.session` around the open, the whole-frame check and `upright`; in `Developer.preview` around `render(decode(...))`; and the body of `DevelopSession.tile`. Pools go after the `await`. Add a memory-footprint test.
2. **Live frames.** The render graph needs a form that renders into a given texture and one that does not block the caller; camera frames need a convert-and-linearise pass; `LinearImage` must be able to keep a camera texture alive.
3. **The store at launch.** Sweep leftover `.staging-` and `.trash-` folders, but promote a staging folder that holds a record: after a crash it may be the only copy of a shot.
4. **Export metadata.** Capture date, EXIF and location cannot be passed into the exported file yet.
5. **Change notification** for the roll screen, and a way to set `processed` and to move a negative between rolls.
6. **Durability.** Nothing is flushed to disk explicitly.

### Carries into phase 3

- Film strength does not blend the shoulder. Decide first whether the shoulder belongs to the film or to the display stage.
- The single per-pixel pass cannot do halation or any tool that looks at neighbouring pixels. Those need more passes and tile margins.

### Small things left as they are

`GPU.read` returns an empty array on failure. `folderIDs` lists a plain file named like a UUID. `reconcile` is marked as throwing but cannot throw. The tool's fallback error line can be long. A recipe value that is not a number is not specially handled. With no recipe passed, a one-off `Developer.tile` reads the record twice.
