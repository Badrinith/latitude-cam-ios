# Latitude 2 Phase 3B: Film Library Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** The 21 stage-A film stocks of spec §9: in the render graph, chosen per frame in the editor and per roll at the camera, shown live in the viewfinder, and tuned with the owner on their own photographs.

**Architecture:** A stock grows from three numbers (contrast, shoulder, gains) to the full stage-A parameter set of the editor mockup. The develop kernel gains the film's colour stage in linear light (saturation, mono) and a print stage on display values (shadow and highlight tint, fade). The recipe gains two film fields, fade and push. The editor's Film group gets a strip of stock cards drawn from the frame it already has open; the camera's film pill opens a film sheet; a roll can change film in one step.

**Tech Stack:** Swift 6, SwiftUI (iOS 26), Metal compute (Develop.metal), LatitudeKit package, XCTest.

**Spec:** `docs/superpowers/specs/2026-11-29-latitude-2-design.md` §9 (film), §8 (stage order), §11 (Film tools). Mockup with the stock table: `design/latitude-2-editor.html` (the `STOCKS` array). Builds on plan 3A: `docs/superpowers/plans/2026-12-03-latitude-2-phase-3a-editor-tools.md`.

## Global Constraints

- iOS 26, Swift 6 strict concurrency, SwiftUI with Liquid Glass; LatitudeKit holds everything that is not UI.
- "21 stocks in five families: colour negative (8), cinema (2), slide (4), black-and-white (5), instant (2)."
- "The app describes these as 'in the style of', never as a match." The real films in the mockup's right-hand column never appear in the app, in code comments or in tests (§9.4).
- "Picking a stock sets its own grain and halation, which the user can then change. Strength blends from none to full. Push and pull shift exposure, contrast and grain together."
- "A family is accepted when the owner has judged it on their own photographs on the Duo, including skin, foliage, sky and night scenes."
- A recipe round-trips exactly, an older recipe opens in a newer app, and an unknown field is kept (§7). `RecipeFormat.version` becomes 3.
- Viewfinder under 8 ms a frame; develop for screen under 100 ms; 48 MP export under 5 s (§8).
- The owner's photographs and the fixture `Packages/LatitudeKit/Tests/Fixtures/sensor.dng` are never committed, copied out or described. No screenshots of the physical phone.
- Commits: "Latitude 2: …" style, files added by path, no attribution lines, never push, amend or rebase. Do not touch `design/ten-decks.html` or `.serena/`.
- Tests: `swift test --package-path Packages/LatitudeKit`; app: `xcodegen generate --spec Latitude2/project.yml >/dev/null && xcodebuild test -project Latitude2/Latitude2.xcodeproj -scheme Latitude2 -destination "id=9A7E1FBC-82AC-44B1-A123-160B209203FD" -derivedDataPath Latitude2/build`.

## Builder's calls (made in this plan; the owner can overturn them)

1. **Halation and bloom wait.** They need a blur in linear light, which crosses tile edges in a tiled export. Each stock stores its halation value now (`halation`), unused by the kernel; the effect comes in a later plan with the Effects group.
2. **No baked lookup table yet.** Stage A is the parameter set; a table is baked only if tuning finds a look the parameters cannot reach.
3. **Names** are the mockup's invented names. The mockup's reference column stays in the mockup.
4. **Picking a film at the camera** changes the current roll's film when it has no frames yet, and otherwise starts a new roll with that film. Frames already taken keep their film.
5. **The film pill** opens the film sheet. The 12 / 48 MP switch moves into that sheet.
6. **The viewfinder shows the roll's film live**, with no grain (grain shimmers when scaled down, as today).
7. **Thumbnails on the stock cards** are rendered from the negative the editor already has open, so 21 cards cost one decode.

## Review Focus

1. A recipe written by 3A (format 2, no `fade` or `push`) opens with fade 0 and push 0 and renders exactly as before. Test in Task 2.
2. Strength 0 on any stock renders exactly what Neutral 200 renders. Test in Task 3.
3. A black-and-white stock with the Colour group's saturation or vibrance turned up stays grey (mono comes after them). Test in Task 3.
4. Changing a roll's film while one of its frames is still developing gives one photo per frame in Photos, carrying the newest recipe. Test in Task 6.
5. Extreme inputs (blown highlights, black, NaN) through every stock with push ±2 stay finite and in 0…1. Test in Task 3.

---

### Task 1: The stock library

**Files:**
- Modify: `Packages/LatitudeKit/Sources/LatitudeKit/Film.swift`
- Test: `Packages/LatitudeKit/Tests/LatitudeKitTests/FilmStockTests.swift` (create)

**Interfaces:**
- Produces:
  ```swift
  public enum FilmFamily: String, CaseIterable, Sendable { case negative = "Colour negative", cinema = "Cinema", slide = "Slide", blackAndWhite = "Black & white", instant = "Instant" }
  public struct FilmStock: Sendable, Equatable, Identifiable {
      public let id: String, name: String, family: FilmFamily, character: String
      public let gains: SIMD3<Double>, contrast: Double, saturation: Double
      public let shadowTint: SIMD3<Double>, highlightTint: SIMD3<Double>, fade: Double
      public let mono: SIMD3<Double>?          // nil for colour; black-and-white mixes to luminance times this
      public let grain: Double, halation: Double   // 0...1 (mockup value / 100)
      public let shoulder: Double              // 8 for every stock in stage A
      public static let all: [FilmStock]       // the 21, in mockup order
      public static let neutral200: FilmStock
      public static func stock(id: String) -> FilmStock   // unknown id: neutral200, as now
  }
  extension FilmSetting { public static func picking(_ stock: FilmStock) -> FilmSetting }  // strength 1, the stock's grain, grainSize 0.4 (fade 0, push 0 from Task 2)
  ```

- [ ] **Step 1: Write the failing tests:**
  - `testThereAre21StocksInFiveFamilies`: the counts are 8, 2, 4, 5, 2 in `FilmFamily.allCases` order; ids and names are unique; each id is the lowercase kebab form of its name, for example `"portrait-160"`.
  - `testNeutralIsTheIdentityStock`: gains 1,1,1, contrast 1, saturation 1, tints 0, fade 0, mono nil, grain 0.18.
  - `testBlackAndWhiteStocksAreMonoAndOnlyThey`.
  - `testUnknownIdGivesNeutral`.
  - `testPickingSetsTheStocksGrainAndFullStrength`: `FilmSetting.picking(stock(id: "trio-400"))` gives strength 1, grain 0.40, grainSize 0.4.
- [ ] **Step 2: Run them, see them fail.**
- [ ] **Step 3: Implement.**
  - The values are the mockup's `STOCKS` array, read in its order: name, family, gains, contrast, saturation, shadow tint, highlight tint, fade, mono tint, grain/100, halation/100, character.
  - Every caller of `contrast`, `shoulder` and `gains` keeps working (RenderGraph, FrameLineariser).
- [ ] **Step 4: Run the package tests, all pass.**
- [ ] **Step 5: Commit** `Latitude 2: the 21 film stocks, as parameter sets`.

### Task 2: Recipe format 3 (fade and push)

**Files:**
- Modify: `Packages/LatitudeKit/Sources/LatitudeKit/Recipe.swift`, `RecipeFormat.swift`
- Modify: `Latitude2/Tests/SmokeTests.swift`, `Packages/LatitudeKit/Tests/LatitudeKitTests/PackageTests.swift` (format number)
- Test: `Packages/LatitudeKit/Tests/LatitudeKitTests/RecipeTests.swift`

**Interfaces:**
- Produces: `FilmSetting.fade: Double` (0…1, added to the stock's own fade), `FilmSetting.push: Double` (−2…2 stops, in thirds); `RecipeFormat.version == 3`; `FilmSetting.picking` sets `fade: 0, push: 0`.

- [ ] **Step 1: Failing tests:**
  - `testAFormat2FilmOpensWithNoFadeAndNoPush`: decode the 3A neutral recipe JSON written at version 2. Fade and push are 0. Re-encoding writes version 3 and both keys.
  - `testFadeAndPushRoundTrip`.
  - `testUnknownFilmKeysSurviveBesideFadeAndPush`.
- [ ] **Step 2: See them fail.**
- [ ] **Step 3: Implement.** In `FilmSetting.init?(json:)`, `fade` and `push` are optional and default to 0; a mistyped one is still a failure, as for the other keys. `Recipe.encode` writes `max(version, 3)`.
- [ ] **Step 4: Package and app tests pass** (`SmokeTests` asserts 3).
- [ ] **Step 5: Commit** `Latitude 2: recipe format 3, with film fade and push`.

### Task 3: The film stage in the kernel

**Files:**
- Modify: `Packages/LatitudeKit/Sources/LatitudeKit/Shaders/Develop.metal`, `RenderGraph.swift`
- Test: `Packages/LatitudeKit/Tests/LatitudeKitTests/RenderGraphFilmTests.swift` (create)

**Interfaces:**
- Consumes: Task 1's `FilmStock`, Task 2's `fade`, `push`.
- Produces: no new API. `DevelopParams` gains `filmSaturation`, `mono` (float4, w = 1 when on), `shadowTint`, `highlightTint` (float4), `fade`; the Swift and Metal structs stay in step.

Where each piece goes, with `k` = strength (§8 stage 4, then the print stage):
- Stage 4a: exposure × 2^push.
- Stage 4b, linear: gains and contrast as now, contrast also × (1 + push × 0.08); then film saturation around luminance, `1 + (saturation − 1)·k`.
- After the Colour tools (stage 5) and before stage 6: mono, `rgb += (y·mono − rgb)·k`. Mono goes after the Colour tools so a black-and-white stock stays grey when they are turned up.
- After the S-curve, on display values `d`, before blacks: with `l = dot(d, luma)`, `d += shadowTint·k·0.4·(1−l)² + highlightTint·k·0.4·l²`; then fade, `fd = clamp(stock.fade·k + recipe.fade, 0, 1)`, `d = d·(1 − 0.16·fd) + 0.08·fd`. The constants are the mockup's.
- Grain amount × (1 + max(0, push) × 0.3).

- [ ] **Step 1: Failing tests** (all on synthetic `LinearImage`s, no fixture):
  - `testStrengthZeroMatchesNeutralExactlyForEveryStock`: every stock with strength 0, fade 0, push 0, grain off gives the same bytes as Neutral 200.
  - `testNeutralRendersExactlyAsBefore`: a fixed ramp gives the bytes 3A gave. Record them before changing the kernel.
  - `testBlackAndWhiteStaysGreyWithSaturationAndVibranceUp`: R = G = B within 1/1024 for `trio-400`, with saturation 1 and vibrance 1.
  - `testTintedMonoIsWarmForSepia`: R > G > B on mid grey for `sepia-100`.
  - `testFadeLiftsBlack`: black with recipe fade 1 shows 0.08 in display, before sRGB encode, within 0.005.
  - `testPushOneStopBrightensMidGreyLikeExposure`: push 1 gives the same mid-grey luminance as exposure 1 to within 2%.
  - `testEveryStockStaysFiniteAndInRange`: inputs 0, 1e-7, 0.18, 1, 64, 65504, inf, NaN, each through every stock at push −2 and +2; every output is finite and in 0…1.
- [ ] **Step 2: See them fail.**
- [ ] **Step 3: Implement** in the kernel and `RenderGraph.encode`.
- [ ] **Step 4: Package tests pass**, `SpeedTests` included, and the app's viewfinder renderer tests still pass. Note the Mac's screen-size develop time in the report.
- [ ] **Step 5: Commit** `Latitude 2: the film stage — colour, mono, tints, fade and push`.

### Task 4: Picking a stock in the editor

**Files:**
- Modify: `Latitude2/App/Editor/EditorModel.swift`, `EditorControls.swift`, `EditorRenderer.swift`, `EditorScreen.swift`
- Create: `Latitude2/App/Editor/StockStrip.swift`
- Test: `Latitude2/Tests/EditorModelTests.swift`, `Latitude2/Tests/EditorRendererTests.swift`

**Interfaces:**
- Consumes: `FilmStock.all`, `FilmSetting.picking`.
- Produces:
  - `EditorModel.pick(_ stock: FilmStock)` is one undo step. It keeps the film's unknown fields and its user fade and push, and sets the stock id, strength 1, and the stock's grain.
  - `EditorRenderer.thumbnails(_ recipes: [Recipe], longEdge: Int) async -> [CGImage?]` renders from the open negative into small targets, on the develop queue, in one command buffer. It returns nils before the negative is open. An open of another frame meanwhile (a new generation) also makes it return nils.

- [ ] **Step 1: Failing tests:**
  - `testPickingAStockIsOneUndoStepAndKeepsUnknownFilmFields`.
  - `testPickingKeepsFadeAndPush`.
  - `testThumbnailsComeFromTheOpenNegativeInOneDecode`: `RawDecoder.filesOpened` grows by 0 across 21 thumbnails.
  - `testThumbnailsBeforeOpenAreNil`.
- [ ] **Step 2: See them fail.**
- [ ] **Step 3: Implement.**
  - The Film group shows a horizontal strip above its sliders. Each family has a small label, then its cards: a 64 pt thumbnail, the name under it, and a ring on the chosen card.
  - The sliders are Strength, Grain, Grain size, Fade (0…1, step 0.01), and Push (−2…2, step 1/3, read as "+⅓", "−1⅔", "0").
  - A card's VoiceOver label is "Name, family, character". Its value is "chosen" when it is chosen.
  - Thumbnails render with the frame's current recipe, the stock swapped in as `picking` would set it, and grain off. They render again only when the frame's recipe changes outside the Film group.
  - The film name above the picture already follows the recipe.
- [ ] **Step 4: App tests pass.** Take simulator screenshots with `LAT2_SCREEN=editor LAT2_EDITOR=film`, folded and open, and save them in `design/screens/latitude-2/phase-3b/`.
- [ ] **Step 5: Commit** `Latitude 2: the editor picks a film`.

### Task 5: Film at the camera

**Files:**
- Modify: `Packages/LatitudeKit/Sources/LatitudeKit/RollBook.swift` (`setStock(_:for:)`)
- Modify: `Latitude2/App/Capture/CaptureModel.swift`, `Latitude2/App/Screen/CameraScreen.swift`, `Latitude2/App/Latitude2App.swift`
- Create: `Latitude2/App/Screen/FilmSheet.swift`
- Test: `Packages/LatitudeKit/Tests/LatitudeKitTests/RollBookTests.swift`, `Latitude2/Tests/CaptureModelTests.swift`, `Latitude2/Tests/CameraScreenTests.swift`

**Interfaces:**
- Produces:
  - `RollBook.setStock(_ stockID: String, for roll: UUID) throws -> Roll`.
  - `CaptureModel.load(_ stock: FilmStock) async throws`, following builder's call 4. It updates `roll`, and the next shot's recipe is `Recipe.neutral` with `film = .picking(stock)`.
  - `CaptureModel.liveRecipe: Recipe`: the roll's film, grain 0. The camera screen sets `renderer.recipe` from it at start and whenever `roll` changes. This replaces the fixed neutral look set in `Latitude2App.makeRenderer`.
- The film sheet lists stocks by family, each with its name and character line, and a tick on the roll's film. A "12 MP / 48 MP" segmented control sits at the bottom; it disables 48 MP with `ScreenText.needsProRAWSentence` when the camera has no ProRAW. The sheet uses the glass and type of the settings screen.
- The pill's button and accessibility action open the sheet. Its hint becomes "Double-tap to choose the film." The pill's two lines are unchanged.

- [ ] **Step 1: Failing tests:**
  - `testLoadingFilmOnAnEmptyRollChangesThatRoll`.
  - `testLoadingFilmAfterShotsStartsANewRollAndOldFramesKeepTheirFilm`.
  - `testTheNextShotCarriesTheLoadedFilmsGrain`.
  - `testLiveRecipeIsTheRollsFilmWithoutGrain`.
  - `RollBookTests.testSetStockIsWrittenAndReadBack`.
- [ ] **Step 2: See them fail.**
- [ ] **Step 3: Implement.**
- [ ] **Step 4: App tests pass.** Save screenshots of the film sheet, folded and open, and of the viewfinder on a black-and-white roll (the synthetic feed), in `phase-3b/`.
- [ ] **Step 5: Commit** `Latitude 2: load film at the camera, and see it live`.

### Task 6: Change a roll's film

**Files:**
- Modify: `Latitude2/App/Editor/EditSaving.swift`, `Latitude2/App/Library/RollView.swift`, `GalleryModel.swift`
- Test: `Latitude2/Tests/EditSavingTests.swift`, `Latitude2/Tests/GalleryScreenTests.swift`

**Interfaces:**
- Consumes: `Darkroom.updatePhotos(_:)` and `photos` (3A final fix), `FrameImages.forget`, `RollBook.setStock`.
- Produces: `Darkroom.changeFilm(of roll: UUID, to stock: FilmStock) async throws -> Int`.
  - It writes, for every frame of the roll, its recipe with `film.stockID` and grain set as `picking` would. Every other field is kept, including the film's strength, fade, push and unknown fields.
  - It sets the roll's stock and forgets each frame's cached pictures.
  - It starts `updatePhotos` for each frame that has a Photos link.
  - It returns the number of frames changed. A store write that fails stops the run and throws. Frames already written stay changed. Frames not yet linked to Photos are sent by the shot queue, which re-reads the recipe.
- RollView gets a "Film" button in the bar. It opens the film sheet from Task 5 in a mode that confirms: "Change all 12 frames to Gold 200? Your other edits stay." When the change is done, the subtitle and the thumbnails update.

- [ ] **Step 1: Failing tests:**
  - `testChangingARollsFilmKeepsEveryOtherEdit`.
  - `testChangingFilmSendsEachLinkedFrameToPhotosOnce`.
  - `testChangingFilmWhileAFrameDevelopsGivesOnePhotoWithTheNewFilm` (Review Focus 4; use `holdNextSave`).
  - `testAFailedWriteStopsAndThrows`.
- [ ] **Step 2: See them fail.**
- [ ] **Step 3: Implement.**
- [ ] **Step 4: App tests pass.** Save a screenshot of the confirm step in `phase-3b/`.
- [ ] **Step 5: Commit** `Latitude 2: a roll can change film in one step`.

### Task 7: Install, then tune with the owner

This is not a subagent task. The controller runs it with the owner.

- [ ] **Step 1:** Build Release for the Duo and install it:
  ```bash
  xcodegen generate --spec Latitude2/project.yml >/dev/null && xcodebuild build -project Latitude2/Latitude2.xcodeproj -scheme Latitude2 -configuration Release -destination "id=00008160-00045D1021C00036" -derivedDataPath Latitude2/build/device -allowProvisioningUpdates
  ```
  ```bash
  xcrun devicectl device install app --device 00008160-00045D1021C00036 Latitude2/build/device/Build/Products/Release-iphoneos/Latitude2.app
  ```
- [ ] **Step 2:** Tune one family at a time, in the order negative, black & white, slide, cinema, instant.
  - The owner looks at their own frames through each stock in the editor: skin, foliage, sky and night.
  - The owner says what is wrong in plain words, for example "Gold 200 is too orange in skin".
  - The controller changes only that stock's numbers in `Film.swift`, runs the package tests, commits as `Latitude 2: tune <stock>`, and installs again.
- [ ] **Step 3:** When the owner accepts a family, record it in the ledger: `Family accepted: <family> (owner, <date>)`. The plan is done when all five families are accepted.

---

## Self-review notes

- §9.1 is covered by Task 1. §9.2: colour balance, contrast, saturation, tints, fade and grain are in Tasks 1–3. Halation is stored and parked (call 1). "Contrast curve per layer" is approximated in stage A by one contrast plus tints. §9.3 stage A acceptance is Task 7. §9.4 is in the Global Constraints. §9.5: the film is a default (Task 5), and a whole roll is re-developed in one step (Task 6).
- §11 Film tools: stock, strength, grain, grain size, fade, push and pull are here. Halation and bloom are parked with call 1.
- Type names are checked across tasks: `FilmStock.all`, `FilmSetting.picking`, `EditorModel.pick`, `CaptureModel.load`, `CaptureModel.liveRecipe`, `RollBook.setStock`, `Darkroom.changeFilm`.
