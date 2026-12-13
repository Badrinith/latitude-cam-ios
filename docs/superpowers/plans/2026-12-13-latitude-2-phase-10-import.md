# Latitude 2 — Phase 10: Opening photos not shot in Latitude Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** The photographer picks photos from their Apple Photos library and Latitude imports them as negatives in a new roll. Each one opens in the editor like a frame shot in Latitude: RAW from any camera iOS can decode, ProRAW, HEIF and JPEG.

**Architecture:**
- **The renderer already has both input paths.** `RawDecoder` develops a RAW through `CIRAWFilter`. A non-RAW file goes through `processed(_:)`, which undoes the display curve to linear light. This is the spec's "second input path"; phase 10 reuses it unchanged. The work is getting files into the store and keeping imported frames honest everywhere else.
- **`Importer`** is a new LatitudeKit type. It classifies one file (`.sensorRAW`, `.proRAW` or `.processed`), reads its shot date, and adds it to the store as a `Negative` marked imported, in an import roll.
- **Import rolls** are rolls marked `imported`. The camera never shoots into one, they are never IN CAMERA, and camera rolls keep their own numbering.
- **The import screen** is the system photo picker (`PHPickerViewController` on `PHPhotoLibrary.shared()`, images only, no limit), opened from the rolls list. A progress line runs while files are copied, and a result line follows.

**Tech Stack:** Swift 6, SwiftUI, PhotosUI, Core Image, ImageIO, XCTest.

**Spec:** `docs/superpowers/specs/2026-11-29-latitude-2-design.md`:
- §16 item 10: "Opening photos not shot in Latitude: an import screen and a second input path into the renderer";
- §19 decision 8: "Photos not shot in Latitude. The editor opens them, in a later phase";
- §7.3 processed negatives: "marked 'processed negative' … can still be re-developed, with less latitude";
- §7.4: Latitude's store is the truth for negatives.

## Decisions

**Owner, 2026-12-13:**
- **One roll per import.** Each import makes a roll titled "Imported · <date>", beside the camera rolls.
- **Photos library only.** The source is the system photo picker. Importing from the Files app is out of scope.
- **Saving writes a new photo.** A saved edit of an imported frame is written to Photos as a new photo, the way camera frames are, and the original is never touched.
- **Anything Apple can decode.** RAW from any camera iOS supports, ProRAW, HEIF and JPEG. A RAW with no Latitude camera profile develops with Apple's colour.

## Builder's calls

Each call says what it costs if it is wrong.

1. **The file is copied in.** The store is the truth (§7.4), so the negative never depends on the photo staying in Photos. Cost if wrong: storage, which is shown per roll as today.
2. **Which file of a picked photo.** The picker item's registered types are checked in order. A RAW type (`UTType.rawImage`) wins, so a RAW+JPEG pair imports its RAW. Otherwise the first image type is used. Live Photo video, depth and gain maps are not imported. Cost if wrong: one wrong layer, visible on the negative sheet.
3. **The layer.**
   - A non-RAW image (by `RawDecoder.isProcessed` on its extension) becomes `.processed` and the negative `processed: true`.
   - A RAW opened with `CIRAWFilter` becomes `.proRAW` if `CameraProfiles.guessedKind` says ProRAW, else `.sensorRAW`.
   - A file neither path opens is refused as unreadable, and nothing is written.
4. **The store keeps the original extension for imported layer files** (`sensorRAW.cr3`, `processed.jpg`). `CIRAWFilter` and `isProcessed` both read the extension, so a Canon RAW stored as `.dng` might not decode. Lookups use the default name first, then the one file in the folder named `<layer>.*`. Camera frames keep today's names, and their store bytes are unchanged.
5. **The shot date** is the file's EXIF `DateTimeOriginal`, with its offset when present. Otherwise it is the picker asset's creation date, and otherwise the import time. Frames sort by it inside the roll. The roll's `startedAt` is the import time, so the roll sorts where it was imported.
6. **The record.** `Negative` gains `imported: ImportedFrom?` with `{ assetID: String?, at: Date }`. It is written as the known field `"imported"`, and older records read it as nil. `photosAssetID` stays nil until the frame is saved (call 9).
7. **A second import of the same photo is skipped.** If a negative already has `imported.assetID` equal to the picked asset's identifier, that item is skipped and counted. Items with no identifier are always imported.
8. **The recipe and the roll's stock.** An imported frame starts with `Recipe` for `neutral-200` at its defaults, so it opens looking like itself. Its roll's `stockID` is `neutral-200`. Changing the film works as for any roll.
9. **Photos.**
   - The camera's "send what is not in Photos" retry (`CaptureModel`, the loop over `photosAssetID == nil`) skips imported frames. Nothing is written to Photos at import.
   - A saved edit of an imported frame with no `photosAssetID` is written with `save(photo:raw: nil, shotAt:)`, with no RAW attached, into the Latitude album. Its id is then stored as `photosAssetID`, and later saves replace that photo as for camera frames.
   - The delete messages say the original stays: for an imported frame not in Photos, "The original stays in your Photos library." replaces "gone for good".
10. **Copy is exact:**
    - The rolls list's import button: label "Import", symbol `square.and.arrow.down`, hint "Open photos from your library."
    - Roll title: "Imported · <d MMM>", e.g. "Imported · 13 Dec". The year is added when it is not the current year: "Imported · 13 Dec 2025".
    - Progress: "Importing <i> of <n>…".
    - Result, joined with " · " and leaving out zero parts: "<n> imported", "<k> already here", "<m> could not be read".
    - The negative sheet's source line for an imported frame: "Imported from Photos". It is followed by the existing processed-negative line when `processed`.
    - Empty rolls list: a second action, "Import photos", beside "Open camera".

## Global Constraints

- iOS 26 minimum, Swift 6, strict concurrency. No new dependencies. PhotosUI and ImageIO are system frameworks.
- **Camera frames are unchanged.** Their records, store file names, rolls, numbering, IN CAMERA badge and Photos behaviour stay bit for bit. Every existing test passes untouched.
- **One renderer.** Imported frames develop through the existing `Developer` and `RawDecoder` paths. There is no import-only render code.
- **The original is never changed.** Import reads from Photos only. Writes to Photos are new assets, at save, never edits of the picked asset.
- **All or nothing per file.** A file that fails classification, copying or decoding leaves no folder, record or roll entry behind. An import where every file fails leaves no empty roll.
- **No photo-library permission prompt to import.** The picker runs out of process. The existing prompt is still used when a save writes to Photos.
- **Commits:**
  - Use plain "Latitude 2: …" subjects with no attribution lines.
  - Add files by path, and never amend.
  - Never touch `design/ten-decks.html` or `.serena/`.
- **Files that stay out of git:** never open, copy or describe `Packages/LatitudeKit/Tests/Fixtures/sensor.dng`. Test fixtures for import are generated in the test (a small JPEG, a HEIF and a TIFF rendered by Core Image), and any DNG test reuses existing committed fixtures only.
- App tests run only on the Duo 2 simulator (`id=C0CA58BA-3800-4CD0-A185-7C9E60BA77A7`), one xcodebuild at a time. Never shut down simulators.

## Review Focus

1. **An import roll never captures the camera.** After an import, the next shot lands in the camera's roll, the camera roll keeps the IN CAMERA badge, and camera roll numbers do not shift. Test: Task 1's `testImportRollIsNeverCurrent` and Task 3's `testImportRollIsNotNumberedOrInCamera`.
2. **Imported frames are not sent to Photos behind the photographer's back.** The retry loop leaves them alone, and launching the app with imported frames writes nothing. Test: Task 3's `testRetrySkipsImportedFrames`.
3. **A non-DNG RAW decodes after import.** A RAW with another extension is stored under that extension and opens with `CIRAWFilter`. Test: Task 1's `testImportedFileKeepsItsExtension`, using a generated TIFF stored as `processed.tiff` and checking the lookup round trip, since no non-DNG RAW may be committed.
4. **Half-failed imports leave nothing broken.** One unreadable file among good ones is counted, the good ones land, and no partial folder remains. An import where all fail leaves no roll. Test: Task 1's `testAFailedFileLeavesNothing` and `testAllFailedLeavesNoRoll`.
5. **Deleting an imported frame tells the truth.** The message says the original stays in Photos. Test: Task 3's `testDeleteMessageForImportedFrames`.

---

### Task 1: Importing a file into the store

**Files:**
- Create: `Packages/LatitudeKit/Sources/LatitudeKit/Importer.swift`
- Modify:
  - `Negative.swift`: `ImportedFrom`, `imported`, known key `"imported"`;
  - `NegativeStore.swift`: call 4's extension rule, an `add` variant that takes per-layer extensions;
  - `RollBook.swift`: `Roll.imported: Bool` (default false, decoded if present), `current(startingWith:at:)` skips imported rolls, `startImport(at:) -> Roll`, and `remove(_ id:)` if no such method exists, for call "all failed".
- Test: `Packages/LatitudeKit/Tests/LatitudeKitTests/ImporterTests.swift`

**Interfaces:**
- Produces:
  - `public struct ImportedFrom: Codable, Equatable, Sendable { public var assetID: String?; public var at: Date }`
  - `public struct ImportItem: Sendable { public let file: URL; public let assetID: String?; public let created: Date? }`
  - `public struct ImportResult: Equatable, Sendable { public var imported: [UUID]; public var alreadyHere: Int; public var unreadable: Int; public var rollID: UUID? }`
  - `public struct Importer { public init(store: NegativeStore, rolls: RollBook, decoder: RawDecoder); public func run(_ items: [ImportItem], now: Date, progress: @Sendable (Int, Int) -> Void) async -> ImportResult }`. It opens one import roll lazily on the first success, and removes nothing it did not make.
  - `static func layer(for url: URL, decoder: RawDecoder) throws -> Layer` (internal, tested): call 3.
  - `static func shotDate(_ url: URL, created: Date?, now: Date) -> Date` (internal, tested): call 5.

- [ ] **Step 1: Write the failing tests**
  - `testAJPEGImportsAsProcessed`: a generated JPEG gives one negative with layers `[.processed]`, `processed: true`, `imported.assetID` set, `photosAssetID` nil, recipe stock `neutral-200`, in a roll with `imported: true`. `Developer` opens it.
  - `testShotDateComesFromTheFile`: EXIF `DateTimeOriginal` with an offset wins. Without it the `created` date is used, and without both, `now`.
  - `testSecondImportIsSkipped`: the same `assetID` twice gives `alreadyHere: 1` and one negative. A nil `assetID` imports twice.
  - `testAFailedFileLeavesNothing`: a text file named `.jpg` among two good files gives `unreadable: 1`, two negatives, and no staging or empty folder.
  - `testAllFailedLeavesNoRoll`: only unreadable files gives `rollID: nil` and an unchanged roll book.
  - `testImportRollIsNeverCurrent`: after an import, `current(startingWith:at:)` returns the camera roll. With only import rolls it starts a new camera roll.
  - `testImportedFileKeepsItsExtension`: a generated TIFF imports as `processed.tiff`, reads back through the store's lookup, and decodes. A camera frame's file names are unchanged.
  - `testOldRecordsReadImportedAsNil`: a record JSON without `"imported"` decodes with `imported == nil` and re-encodes to the same bytes. A roll JSON without `"imported"` reads `false`.
- [ ] **Step 2: Run** `cd Packages/LatitudeKit && swift test --filter ImporterTests`. Expected: FAIL.
- [ ] **Step 3: Implement** calls 1, 3–8. Read the file's metadata with `CGImageSourceCopyPropertiesAtIndex`, and use the store's all-or-nothing `add` for each file.
- [ ] **Step 4: Run** the filter, then `swift test`. Expected: PASS, with every older test unchanged.
- [ ] **Step 5: Commit** "Latitude 2: importing a photo into the store as a negative".

### Task 2: The import screen

**Files:**
- Create: `Latitude2/App/Library/ImportModel.swift`, `Latitude2/App/Library/PhotoPicker.swift`
- Modify:
  - `RollsList.swift`: the Import `BarGlyph` in the rail, left of Select, and the empty state's second action;
  - the side strip on the Duo (`SideStrip.swift`), which takes the rail's buttons there;
  - `Darkroom.swift` if it is where the store, rolls and decoder are reached.
- Test: `Latitude2/Tests/ImportModelTests.swift`

**Interfaces:**
- Consumes: Task 1's `Importer`, `ImportItem`, `ImportResult`.
- Produces:
  - `@MainActor @Observable final class ImportModel { var progress: (done: Int, of: Int)?; var result: String?; func run(_ items: [ImportItem]) async }`
  - `static func resultLine(_ r: ImportResult) -> String` (call 10).
  - `PhotoPicker`: a `UIViewControllerRepresentable` over `PHPickerViewController`, configured with `PHPhotoLibrary.shared()`, `filter: .images`, `selectionLimit: 0` and `preferredAssetRepresentationMode: .current`. It hands back each item's file (call 2) copied to a temporary folder, with `itemIdentifier` as `assetID`. Temporary files are removed after the run, whether it succeeds or not.

- [ ] **Step 1: Write the failing tests**
  - `testResultLine`: `(3, 0, 0)` gives "3 imported", `(3, 1, 2)` gives "3 imported · 1 already here · 2 could not be read", and `(0, 2, 0)` gives "2 already here".
  - `testProgressCounts`: a run over three generated files reports "Importing 1 of 3…" through "Importing 3 of 3…", then clears `progress` and sets `result`.
  - `testPreferredTypePicksRAW`: given registered types `[public.jpeg, com.adobe.raw-image]`, the RAW is chosen. Given `[public.heic]`, the HEIC.
  - `testImportButtonIsLabelled`: the rail's import glyph has the label "Import" and hint "Open photos from your library."
- [ ] **Step 2: Run** the app tests filtered to `ImportModelTests`. Expected: FAIL.
- [ ] **Step 3: Implement.** The progress line and result line sit under the rail, in the rolls list's existing caption style. The result clears on the next scroll or after 6 s.
- [ ] **Step 4: Run** the full app suite. Expected: PASS.
- [ ] **Step 5: Commit** "Latitude 2: an import screen in the rolls list".

### Task 3: Imported frames in the rest of the app

**Files:**
- Modify:
  - `GalleryModel.swift`: camera rolls numbered without import rolls, import rolls titled per call 10, `inCamera` the newest camera roll;
  - `CaptureModel.swift`: the retry skips `imported` frames;
  - `EditSaving.swift`: call 9's first save of an imported frame;
  - `SettingsScreen.swift`, `FrameViewer.swift`: delete messages (call 9);
  - `NegativeSheet.swift`: "Imported from Photos";
  - `AppInfo.swift`: one help line under the gallery topic: "Import opens photos from your library. Latitude keeps its own copy, and your originals are never changed."
- Test: additions to `GalleryModelTests.swift`, `CaptureModelTests.swift`, `EditSavingTests.swift`, `SettingsScreenTests.swift`, `FrameViewerTests.swift`, `NegativeSheetTests.swift`.

**Interfaces:**
- Consumes: `Negative.imported`, `Roll.imported`.

- [ ] **Step 1: Write the failing tests**
  - `testImportRollIsNotNumberedOrInCamera`: camera rolls 1 and 2 plus an import roll between them in time give titles "Roll 01", "Roll 02" and "Imported · <date>". `inCamera` is roll 2.
  - `testRetrySkipsImportedFrames`: with one camera frame and one imported frame not in Photos, the retry queues only the camera frame.
  - `testFirstSaveOfAnImportedFrameWritesANewPhoto`: the fake library gets `save` with `raw: nil`. Then `photosAssetID` is set, and a second save calls `replace`.
  - `testDeleteMessageForImportedFrames`: the frame viewer and roll delete messages say "The original stays in your Photos library." for imported frames not in Photos. Camera frames keep today's text.
  - `testNegativeSheetSaysImported`: an imported processed frame shows "Imported from Photos" and the processed-negative line.
- [ ] **Step 2: Run** the app tests for those classes. Expected: FAIL.
- [ ] **Step 3: Implement** call 9 and the titles in call 10.
- [ ] **Step 4: Run** the full app suite and `swift test`. Then make a Release build. Expected: PASS and build succeeded.
- [ ] **Step 5: Commit** "Latitude 2: imported frames in the gallery, saving and delete".

## Not in this phase

- Importing from the Files app (owner, 2026-12-13).
- Editing the original in Photos in place (owner, 2026-12-13).
- Depth, Live Photo video and HDR gain maps from imported files.
- Camera profiles for cameras other than the iPhones measured in phase 5.
