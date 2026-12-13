# Latitude 2 — Phase 9: Film stage B Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** A film stock can be *modelled* on a real film:
- per-layer characteristic curves taken from the film's published data sheet;
- a 3×3 spectral-sensitivity matrix and a 3×3 dye matrix, fitted to ColorChecker frames shot on that real film;
- a check of the result against those frames.

A stock that passes (mean ΔE2000 ≤ 3, worst ≤ 6) renders through the model. Only a passed stock whose name the owner has cleared shows the real film's name.

**Architecture:**
- **Built on phase 5,** merged in main at 6ed807b. It provides `ColourChart` (the reference, sampling and `lab(linearP3:)`) and `ChartTool` (finding, orientation by the grey ramp, overlays and the refusals).
- **`FilmModel`** is a new LatitudeKit type, stored per stock id in a shipped `FilmModels.json` that starts empty (`[]`). A `FilmStock` whose id has a *passed* model renders through it. Every other stock keeps stage A exactly as today.
- **In the develop kernel,** the model replaces stage 4b for that stock. The steps are:
  1. Linear scene light goes through the sensitivity matrix `S`, giving each layer's exposure.
  2. Each layer's characteristic curve turns that exposure into density. The curves are a 3×256 table over log₁₀ exposure.
  3. The dye matrix `C` is applied to the density above base.
  4. A fixed inversion gives positive linear light, normalised so mid grey stays 0.18 and neutral.

  Strength blends from the scene to the model. Push shifts exposure first. Grain, halation, the display curve and everything later are unchanged. A Swift copy is the reference, and the latitude wedge uses it.
- **`latitude-film`** is a new Mac-only executable beside `latitude-chart`. Its inputs are:
  - the flat 16-bit TIFF scans of a stock's chart negatives;
  - a base (film rebate) rectangle;
  - the stock's data-sheet curves.

  It inverts the scans to positive, finds and samples the chart with `ChartTool`, fits `S` and `C`, checks the fit leave-one-out against the pass mark, and writes the stock's entry with the figures and `passed`.

**Tech Stack:** Swift 6, Metal, Core Image, Vision (Mac tool only), SwiftUI, XCTest.

**Spec:** `docs/superpowers/specs/2026-11-29-latitude-2-design.md`:
- §9.3 Stage B: "fitted to published sensitometric curves and checked against a colour chart shot through the real film. Only a stock that has passed is described as modelled on a named film";
- §9.4 Names: invented names; a real name only after passing stage B and being cleared; spektrafilm is reference only;
- §15 Colour: a repeatable script whose output is the figure shown;
- §16 item 9.

## Decisions

**Owner, 2026-12-12:**
- **The first round is 1–2 colour negatives.** They prove the pipeline, and other stocks follow later.
- **Scans are flat lab TIFFs:** 16-bit, with no colour correction. The tool applies one fixed inversion, so the lab's look stays out of the check.
- **The model is curves plus a dye matrix:** per-layer characteristic curves from the published data sheet, and a 3×3 dye (crosstalk) matrix fitted to the film chart. It is a new film path for passed stocks, and stage A stays for the rest.
- **The pass mark is mean ΔE2000 ≤ 3 and worst ≤ 6,** over the 24 patches, after matching exposure and white on the greys.

## Builder's calls

Each call says what it costs if it is wrong.

1. **The model** (CPU and GPU identical):
   - Exposure: `E = S · rgb` (linear P3, after white balance, exposure and push). `S` rows sum to 1.
   - Log exposure: `L = log10(max(E, 1e-6) / 0.18)`.
   - Density: `D_i = curve_i(L_i)`, where `curve_i` is the data sheet's density above base for layer i (R, G, B). It is resampled to 256 entries over L ∈ [−3, 2] with linear interpolation and clamped at the ends.
   - Dye: `D' = C · D`, with `C` rows summing to 1.
   - Positive: `out_i = 0.18 · 10^(+(D'_i − G_i) / γ)`, where `G = C · curve(0)` is mid grey's own density and γ is the green curve's slope at L = 0. Negative density rises with exposure, so this prints a positive; dividing by γ gives contrast 1 at mid grey (a neutral print). Mid grey prints 0.18 and neutral. A model whose γ < 0.1 is invalid. (Corrected during the build: the first version printed a negative.)
   - Strength blends linearly: `mix(rgb, out, strength)`.
   - Cost if wrong: a looser model, measured honestly by the check.
2. **`FilmModels.json`** is an array of `{ stockID, realName, cleared, dataSheet, curves: { r, g, b: [[logH, D], …] }, sensitivity: [9], dye: [9], meanDeltaE, worstDeltaE, shots, passed, fitted }`.
   - `dataSheet` names the publication: title, number and date.
   - `curves` are as read off the data sheet, with logH relative to the sheet's own mid-grey speed point. The loader shifts them so L = 0 is mid grey.
   - The file ships empty, and is loaded once.
   - An entry is used only when `passed` is true, its stock id exists, every number is finite, and each curve has at least 4 points with logH strictly increasing. Otherwise it is dropped.
3. **Names.**
   - The stock's shown name is `realName` only when `passed && cleared`. Its character line then reads "Modelled on <realName>".
   - Otherwise the invented name and character stay.
   - The film sheet's count line becomes "<n> stocks · <m> modelled on their film, the rest in the style of" when m > 0. When m = 0 it stays "<n> stocks · in the style of, not a match".
   - AppInfo's help sentence is unchanged until a stock is cleared.
   - The owner sets `cleared` by hand after their own name check. The tool never sets it.
4. **Inverting a scan** (the Mac tool only):
   - The TIFF is decoded through its embedded colour profile to linear light. An untagged TIFF is refused unless `--assume-linear` is given.
   - The base is the mean of `--base x,y,w,h` (the rebate, unexposed film), per channel.
   - Density above base: `D = −log10(max(scan / base, 1e-6))`.
   - The positive for sampling and the overlay is `10^(+D / γ)`, with γ from call 1. It is normalised on patch 22 to 0.18 per channel. This is the same grey-matched comparison as call 5.
   - Chart finding, orientation, refusals and overlays reuse `ChartTool` on that positive.
5. **The fit and the check.**
   - Inputs per stock: 3 or more frames of the chart, bracketed (−1, 0 and +1 stops as shot), and the data-sheet curves.
   - Fitted: `S` and `C` (six free entries each), plus one exposure offset per frame. The fit minimises the mean ΔE2000 between `model(reference chart)` and the scanned positive. Both sides are grey-matched on patches 20–23 as in phase 5.
   - The check is leave-one-out. Each frame is predicted by a fit on the others. The figures are the mean and the worst over every held-out patch.
   - `passed` is true when mean ≤ 3 and worst ≤ 6.
   - The tool always writes the entry, passed or not, so a failure is on record. The app uses only passed entries.
   - Cost if wrong: honest but harsh figures.
6. **What the first round needs from the owner** (after the build, not a task):
   - Buy 1–2 colour negatives.
   - Shoot the chart on each in daylight: three frames at −1, 0 and +1 stops, the chart square to the camera.
   - Get flat 16-bit TIFF scans from the lab, with the rebate visible.
   - Give each film's official data-sheet PDF.
   - I read the characteristic curves off the sheet into the stock's entry, run `latitude-film`, review the overlays, and commit `FilmModels.json`.
   - The owner then decides `cleared` for each name.

## Global Constraints

- iOS 26 minimum, Swift 6, strict concurrency. No new dependencies.
- **No model, no change.** With `FilmModels.json` empty, or with no passed entry, every render, export, latitude figure and digest is unchanged bit for bit. Every existing test passes untouched.
- **One renderer.** The model runs in the develop kernel. The editor, viewfinder, export, thumbnails and Photos all use it. The Swift copy matches the GPU within 1e-3.
- **Honest names.** A real film name appears only for a stock that is `passed && cleared`. The tool never sets `cleared`. Nothing from spektrafilm (code, profiles or data) is used.
- **Copy is exact:**
  - "Modelled on <realName>";
  - "<n> stocks · <m> modelled on their film, the rest in the style of";
  - "<n> stocks · in the style of, not a match".
- **Commits:**
  - Use plain "Latitude 2: …" subjects with no attribution lines.
  - Add files by path, and never amend.
  - Never touch `design/ten-decks.html` or `.serena/`.
- **Files that stay out of git:**
  - Never open, copy or describe `Packages/LatitudeKit/Tests/Fixtures/sensor.dng`.
  - Scans and data-sheet PDFs stay on the Mac, out of git.
- App tests run only on the Duo 2 simulator (`id=C0CA58BA-3800-4CD0-A185-7C9E60BA77A7`), one xcodebuild at a time. Never shut down simulators.

## Review Focus

1. **Stage A is untouched.** With no passed model, render digests and `latitude()` are bit-identical for all 21 stocks. Test: Task 2's `testNoModelChangesNothing`.
2. **The model keeps grey.** Mid grey prints 0.18 and neutral at strength 1 for any valid `S`, `C` and curves, and strength 0 returns the scene. Test: Task 1's `testMidGreyStaysGrey`.
3. **The fit recovers a known model.** Synthetic negatives made from a known `S`, `C` and curves, with three exposures, fit back within 1e-2 per entry and pass. A deliberately mismatched curve set fails and is written with `passed: false`. Test: Task 3's `testFitRecoversAKnownFilm` and `testAMismatchFailsAndIsRecorded`.
4. **A bad scan fails loudly.** An untagged TIFF without `--assume-linear`, a base rectangle off the image or brighter than nothing (base ≤ 0), fewer than 3 frames, or frames of different stocks each stop the tool with a message, and nothing is written. Test: Task 3's `testABadScanWritesNothing`.
5. **Names never leak.** A passed but uncleared stock, and a cleared but not passed one, both show the invented name. Only passed and cleared shows "Modelled on …". Test: Task 4's `testNamesFollowPassedAndCleared`.

---

### Task 1: The film model and its file

**Files:**
- Create:
  - `Packages/LatitudeKit/Sources/LatitudeKit/FilmModel.swift`
  - `Packages/LatitudeKit/Sources/LatitudeKit/FilmModels.json`, containing `[]`
- Modify:
  - `Package.swift`: the resource;
  - `Film.swift`: `FilmStock.model: FilmModel?`, filled from the shipped passed entries by stock id.
- Test: `Packages/LatitudeKit/Tests/LatitudeKitTests/FilmModelTests.swift`

**Interfaces:**
- Produces:
  - `public struct FilmModel: Codable, Equatable, Sendable`, with call 2's fields. `S` is `sensitivity` and `C` is `dye`, both row-major.
  - `public func table() -> [Float]`: 3×256 densities over L ∈ [−3, 2], shifted so L = 0 is mid grey.
  - `public func apply(_ rgb: SIMD3<Double>, strength: Double) -> SIMD3<Double>`: call 1, the CPU reference.
  - `public enum FilmModels { public static let shipped: [FilmModel]; public static func isValid(_:) -> Bool }`, with `shipped` holding valid entries only.
  - `FilmStock.model`, which is nil unless a passed, valid entry exists.

- [ ] **Step 1: Write the failing tests**
  - `testShippedModelsLoadEmpty`: the bundled JSON decodes to `[]`, and every stock's `model` is nil.
  - `testMidGreyStaysGrey`: for random valid `S`/`C` (rows summing to 1) and monotone curves, `apply(0.18·(1,1,1), strength: 1)` is within 1e-6 of 0.18 on each channel. `strength: 0` returns the input exactly.
  - `testCurvesAreInterpolatedAndClamped`: a known 4-point curve gives the right table values at the points, between them, and beyond the ends.
  - `testInvalidEntriesAreDropped`: dropped cases are fewer than 4 points, logH not increasing, a non-finite number, an unknown stock id, and `passed: false` (excluded from use, still decodable).
  - `testModelReplacesOnlyItsStock`: an injected passed model attaches to its stock id only.
- [ ] **Step 2: Run** `cd Packages/LatitudeKit && swift test --filter FilmModelTests`. Expected: FAIL.
- [ ] **Step 3: Implement** calls 1 and 2. `FilmStock.all` stays a static list. The model lookup takes an injectable list for tests.
- [ ] **Step 4: Run** the filter, then `swift test`. Expected: PASS, with every older test unchanged.
- [ ] **Step 5: Commit** "Latitude 2: a film model, data-sheet curves and two matrices".

### Task 2: The model in the develop kernel

**Files:**
- Modify:
  - `Packages/LatitudeKit/Sources/LatitudeKit/Shaders/Develop.metal`: stage 4b's model branch;
  - `RenderGraph.swift`: params and the curve table buffer;
  - `Latitude.swift`: the latitude wedge runs the model for a modelled stock.
- Test: `Packages/LatitudeKit/Tests/LatitudeKitTests/FilmModelRenderTests.swift`

**Interfaces:**
- Consumes: Task 1's `FilmModel.table()`, `apply`, `sensitivity`, `dye` and `FilmStock.model`.
- Produces:
  - `DevelopParams` gains `modelOn: uint` plus `S` and `C` as `float3x3`, appended at the end.
  - The curve table is bound as a buffer. With `modelOn == 0` the kernel takes today's stage 4b, unchanged.

- [ ] **Step 1: Write the failing tests**
  - `testNoModelChangesNothing`: the render digest of every stock on a synthetic ramp-and-colours image equals the value with no model. Compare against the stage A path from before the change, using a stored digest or the same graph with the model forced off. `latitude()` is identical for all 21 stocks.
  - `testGPUMatchesTheSwiftModel`: a test stock with an injected model renders a 64-colour synthetic image. Each pixel's pre-display linear output (use the existing linear test hook or `.screen` decode, whichever exists) matches `apply` within 1e-3.
  - `testStrengthBlends`: strength 0.5 gives the midpoint of strength 0 and 1 within 1e-3.
  - `testLatitudeFollowsTheModel`: a model with a short-toe curve gives a narrower black limit than the same stock without it.
- [ ] **Step 2: Run** `swift test --filter FilmModelRenderTests`. Expected: FAIL.
- [ ] **Step 3: Implement** the branch per call 1, in linear light where stage 4b's gains and power curve run today. The film-saturation step is skipped for modelled stocks, because the dye matrix carries it. Grain, halation, fade, tints and later stages are unchanged.
- [ ] **Step 4: Run** the filter, then `swift test`, then the app build. Expected: PASS, and the build succeeds.
  ```bash
  cd Latitude2 && xcodegen generate >/dev/null && xcodebuild -project Latitude2.xcodeproj -scheme Latitude2 -destination 'platform=iOS Simulator,id=C0CA58BA-3800-4CD0-A185-7C9E60BA77A7' -derivedDataPath build build -quiet
  ```
- [ ] **Step 5: Commit** "Latitude 2: modelled films develop through their curves".

### Task 3: `latitude-film`, the fit and the check

**Files:**
- Create:
  - `Packages/LatitudeKit/Sources/latitude-film/main.swift`, Mac-only (`#if os(macOS)`);
  - `Packages/LatitudeKit/Sources/LatitudeKit/FilmFit.swift`, the testable core: inversion, the fit, leave-one-out, and the merge. Mac-only parts sit inside `#if os(macOS)`.
- Modify: `Package.swift`, adding the executable target.
- Test: `Packages/LatitudeKit/Tests/LatitudeKitTests/FilmFitTests.swift`

**Interfaces:**
- Consumes:
  - `ColourChart` and `ChartTool` (phase 5): reuse the finding, orientation, overlay and sampling rather than copying them;
  - Task 1's `FilmModel`.
- Produces the command line: `swift run latitude-film --stock <id> --curves <entry.json> --base x,y,w,h <tiff>… [--corners …] [--models <path>] [--assume-linear] [--dry-run]`.
  - `--curves` holds the stock's `realName`, `dataSheet` and `curves`, as read off the sheet.
  - The output is a per-patch table for each held-out frame, the mean and the worst, and PASS or FAIL against the mark.
  - It writes overlays beside each TIFF and prints their paths with the phase 5 check line.
  - It merges the entry into `FilmModels.json` (default: the package resource) atomically, sorted by stock id, preserving `cleared` from any existing entry.

- [ ] **Step 1: Write the failing tests**
  - `testInversionRecoversDensity`: a synthetic transmittance image with a known base gives densities within 1e-4.
  - `testFitRecoversAKnownFilm`: three synthetic negatives (−1, 0 and +1 stops) rendered from a known `S`, `C` and curves fit back within 1e-2 per entry. The leave-one-out mean ΔE is < 1, and `passed` is true.
  - `testAMismatchFailsAndIsRecorded`: fitting with the wrong curves gives `passed: false`, and the entry is still written.
  - `testABadScanWritesNothing`: each of these throws a message naming the problem and leaves the models file byte-identical:
    - untagged without `--assume-linear`;
    - a base off the image;
    - a base ≤ 0;
    - fewer than 3 frames;
    - a duplicate file;
    - an unknown stock id.
  - `testClearedSurvivesARefit`: an existing entry's `cleared: true` is kept when the stock is refitted.
- [ ] **Step 2: Run** `swift test --filter FilmFitTests`. Expected: FAIL.
- [ ] **Step 3: Implement** calls 4 and 5. The fit starts at identity `S` and `C`, then runs Nelder–Mead on 12 entries plus the per-frame exposures. Reuse phase 5's minimiser if it can be shared without copying.
- [ ] **Step 4: Run** the filter, `swift test`, `swift build --product latitude-film`, and the app build. Expected: PASS, and both builds succeed.
- [ ] **Step 5: Commit** "Latitude 2: latitude-film, fitting a film to its chart".

### Task 4: Modelled names in the app

**Files:**
- Modify:
  - the film name and character display (`Latitude2/App/Screen/FilmSheet.swift` and wherever `FilmStock.name` and `.character` are shown);
  - the count line at `FilmSheet.swift:~94`.
- Test: `Latitude2/Tests/` (FilmSheet tests, following their patterns).

**Interfaces:**
- Consumes: `FilmStock.model` (Task 1).
- Produces: `FilmStock.shownName` and `FilmStock.shownCharacter` (LatitudeKit) following call 3, used everywhere the app shows a stock's name or character. Recipes and storage keep using `id`.

- [ ] **Step 1: Write the failing tests**
  - `testNamesFollowPassedAndCleared`: four cases (passed and cleared, passed only, cleared only, neither). Only the first shows `realName` and "Modelled on <realName>".
  - `testCountLine`: with no modelled stock it is "21 stocks · in the style of, not a match". With one passed stock it is "21 stocks · 1 modelled on their film, the rest in the style of".
  - `testRecipesKeepTheID`: a recipe saved with a modelled stock round-trips by id, and the name shown changes nothing stored.
- [ ] **Step 2: Run** the app tests (Duo 2). Expected: FAIL.
- [ ] **Step 3: Implement** call 3. VoiceOver labels use the shown name.
- [ ] **Step 4: Run** the full app tests, then the Release build. Expected: PASS, and exit 0.
  ```bash
  cd Latitude2 && xcodebuild -project Latitude2.xcodeproj -scheme Latitude2 -configuration Release -destination 'generic/platform=iOS' -derivedDataPath /private/tmp/claude-501/s/537832797605/scratchpad/dd build -quiet; echo exit $?
  ```
- [ ] **Step 5: Commit** "Latitude 2: a modelled film shows its real name once cleared".

### After the build: the first modelled films (with the owner)

- [ ] The owner shoots the chart on 1–2 colour negatives: three frames at −1, 0 and +1 stops, in daylight. The owner gets flat 16-bit TIFF scans with the rebate visible, and the data-sheet PDFs.
- [ ] I read each film's characteristic curves off its data sheet into a curves entry, then run `latitude-film` and check the overlays.
- [ ] Commit `FilmModels.json` as "Latitude 2: <stock> fitted to its film" with `cleared: false`. The scans are not committed.
- [ ] The owner clears each name, or doesn't. Setting `cleared: true` is a one-line commit.
