# Latitude 2 — Phase 5: Colour measurement and the first calibrated phones Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** A RAW from a measured iPhone lens is corrected by that lens's own camera profile, fitted from photos of a ColorChecker Classic. The app shows the profile's measured colour error (CIEDE2000, mean and worst), or "Not calibrated" when no profile exists. A repeatable Mac script makes the profiles and the figures.

**Architecture:**
- **Built on 8B, merged at 01c023a.** `RawDecoder` decodes with `CIRAWFilter` into extended linear Display P3. `MatchFigure.deltaE2000` already exists.
- **A profile is a 3×3 matrix.** It is applied to Apple's linear decode, before anything else in the graph, in `RawDecoder` as a `CIColorMatrix` in the linear P3 working space. It is keyed by phone model, lens and RAW kind. Each RAW file names these in its own EXIF/TIFF metadata, so negatives need no schema change.
- **Profiles ship in the app,** as `CameraProfiles.json` inside LatitudeKit. A RAW with no matching profile decodes exactly as today and is "Not calibrated".
- **The chart tool** is a new executable target in LatitudeKit, `latitude-chart`, beside `latitude-develop`. For each chart DNG it:
  - decodes the file through the same `RawDecoder`, so the fit sees what the app sees;
  - finds the chart and samples the 24 patches;
  - fits the matrix;
  - prints the per-patch report;
  - writes or replaces the lens's entry in `CameraProfiles.json`.
- **Phase 9 (film stage B) will reuse** the same chart sampling and the same ΔE figure.

**Tech Stack:** Swift 6, Core Image (CIRAWFilter, CIColorMatrix), Vision (rectangle detection, Mac tool only), SwiftUI, XCTest.

**Spec:** `docs/superpowers/specs/2026-11-29-latitude-2-design.md`:
- §10 Colour: camera profiles, the CIEDE2000 figure, "not calibrated", the Duo first;
- §15: "The chart measurement is a repeatable script whose output is the figure the app shows";
- §16 item 5;
- §9.3: stage B's chart check comes later and reuses this.

## Decisions

**Owner, 2026-12-12:**
- **Phase 5 before phase 9.** Stage B's film check needs this measurement.
- **The chart is a ColorChecker Classic.** The owner has one and can also shoot it on real film for phase 9.
- **A profile is a 3×3 matrix per lens.** It is fitted to minimise colour error on the 24 patches. There is no 3D table.
- **A Mac script makes the profiles.** The owner shoots the chart in Latitude in RAW and copies the DNGs to the Mac. The script fits them, and the profiles ship inside the app. There is no calibration in the app.

## Builder's calls

Each call says what it costs if it is wrong.

1. **The reference colours.** These are ColorChecker Classic CIELAB D50 values (X-Rite/Calibrite, charts made after November 2014), patches 1–24 in reading order:
   - Row 1:
     - (37.54, 14.37, 14.92)
     - (64.66, 19.27, 17.50)
     - (49.32, −3.82, −22.54)
     - (43.46, −12.74, 22.72)
     - (54.94, 9.61, −24.79)
     - (70.48, −32.26, −0.37)
   - Row 2:
     - (62.73, 35.83, 56.50)
     - (39.43, 10.75, −45.17)
     - (50.57, 48.64, 16.67)
     - (30.10, 22.54, −20.87)
     - (71.77, −24.13, 58.19)
     - (71.51, 18.24, 67.37)
   - Row 3:
     - (28.37, 15.42, −49.80)
     - (54.38, −39.72, 32.27)
     - (42.43, 51.05, 28.62)
     - (81.80, 2.67, 80.41)
     - (50.63, 51.28, −14.12)
     - (49.57, −29.71, −28.32)
   - Row 4:
     - (95.19, −1.03, 2.93)
     - (81.29, −0.57, 0.44)
     - (66.89, −0.75, −0.06)
     - (50.76, −0.13, 0.14)
     - (35.63, −0.46, −0.48)
     - (20.64, 0.07, −0.46)

   They are adapted to D65 with Bradford and compared in linear Display P3.
   Cost if wrong: every figure is off by a constant. The owner checks the edition printed on the back of the chart.
2. **The fit.**
   - Each shot is first neutralised by a diagonal (per-channel) gain that makes patches 20–23 grey. This gain is per shot and not stored, because the app's white balance stays the user's.
   - An exposure scale per shot puts patch 22's L* at 50.76.
   - The matrix `M` is shared across all the lens's shots, with each row summing to 1, so neutral stays neutral.
   - `M` minimises the mean CIEDE2000 over all patches of all shots. Start from linear least squares, then refine with Nelder–Mead on the six free entries until the mean improves by less than 1e-4.
   - The figure stored and shown is the mean and the worst ΔE2000 after the fit, over every patch of every shot.
   - Cost if wrong: a looser fit, measured honestly.
3. **The profile key.**
   - `model` is TIFF `Model`, for example "iPhone Duo".
   - `lens` is EXIF `LensModel`, for example "iPhone Duo back camera 6.86mm f/1.78".
   - `kind` is `bayer` or `proraw`; CIRAWFilter tells them apart.
   - The match is exact on all three. Anything else is "Not calibrated".
   - Processed HEIF/JPEG negatives and the live viewfinder are never profiled. They are Apple's rendered colour, not the RAW decode the profile was fitted to.
4. **`CameraProfiles.json`** is an array of `{ model, lens, kind, matrix: [9 numbers, row-major], meanDeltaE, worstDeltaE, shots, fitted: "YYYY-MM-DD" }`. It ships empty (`[]`). It is a LatitudeKit resource, loaded once.
5. **Finding the chart** (the Mac tool only):
   - Vision's rectangle detection finds the chart's outer black frame, the largest rectangle with aspect 1.4–1.6.
   - The 6×4 patch centres come from the Classic's geometry inside that rectangle.
   - Each patch is sampled as the mean over the central 40% of its cell.
   - `--corners x1,y1,x2,y2,x3,y3,x4,y4` (the four outer corners, clockwise from top-left, in pixels of the decoded image) overrides detection.
   - Every run writes `<dng>.chart.png`, the decoded picture with each sampled square outlined and numbered, so a wrong find is plain to see.
   - A patch whose sample is clipped (any channel ≥ 0.98 of its maximum) fails the run, naming the patch.
6. **Where the figure shows:**
   - **The negative sheet.** A line under the layers, "Colour profile · ΔE 1.8 average, 4.2 worst" (one decimal place), or "Colour profile · Not calibrated".
   - **Settings › About.** A "Colour accuracy" group, one row per profile for this phone's model, "<lens short name> · ΔE x.x average, y.y worst". When this model has none, one row reads "This iPhone is not calibrated yet".
   - The lens short name is the focal length from `lens`, for example "6.86 mm".
7. **The first calibrated phones** are a final step with the owner, after the build:
   - The owner shoots the chart on the Duo in RAW, on each back lens, three shots per lens under daylight.
   - I run `latitude-chart` on the Mac, review the overlay PNGs, and commit the resulting `CameraProfiles.json`. The photos themselves are never committed.
   - Then the same for the current Pro iPhone.

## Global Constraints

- iOS 26 minimum, Swift 6, strict concurrency. No new dependencies.
- **No profile, no change.** With an empty `CameraProfiles.json`, every decode, render, export and digest is unchanged bit for bit. Every existing test passes untouched.
- **One renderer.** The profile is applied in `RawDecoder`, so the editor, export, thumbnails and Photos all see the same correction.
- **Honest figures.** A figure appears only from a fitted profile. A RAW with no profile shows "Not calibrated", never a number.
- **Copy is exact:**
  - "Colour profile · ΔE 1.8 average, 4.2 worst";
  - "Colour profile · Not calibrated";
  - "Colour accuracy";
  - "This iPhone is not calibrated yet".
- **Every control** is 44 pt or larger and labelled for VoiceOver. VoiceOver reads "ΔE" as "Delta E".
- **Commits:**
  - Use plain "Latitude 2: …" subjects with no attribution lines.
  - Add files by path, and never amend.
  - Never touch `design/ten-decks.html` or `.serena/`.
- **Files that stay out of git:**
  - Never open, copy or describe `Packages/LatitudeKit/Tests/Fixtures/sensor.dng`.
  - The owner's chart photos stay on the Mac, out of git.
- App tests run only on the Duo 2 simulator (`id=C0CA58BA-3800-4CD0-A185-7C9E60BA77A7`), one xcodebuild at a time.

## Review Focus

1. **Uncalibrated is untouched.** A RAW with no profile decodes bit for bit as before, and the negative sheet says "Not calibrated". Tests: Task 2's `testNoProfileChangesNothing` and Task 4's sheet test.
2. **The fit recovers a known matrix.** A synthetic chart made by pushing the reference colours through the inverse of a known white-preserving matrix, with a different white balance and exposure per shot, fits back to that matrix within 1e-3 per entry. Its mean ΔE is under 0.1. Test: Task 1's `testFitRecoversAKnownMatrix`.
3. **Neutral stays neutral.** After any fitted profile, patches 19–24 stay grey: a* and b* within 1 of the reference. Test: Task 1's `testNeutralsStayNeutral`.
4. **A bad shot fails loudly.** A clipped patch, a chart that isn't found, or a lens mismatch across shots in one run each stop the tool with a message naming the problem. Nothing is written. Test: Task 3's `testABadShotWritesNothing`.
5. **The wrong lens is never used.** A RAW from a different lens or kind of the same phone gets no profile. Test: Task 2's `testProfileMatchesExactly`.

---

### Task 1: Chart reference, sampling and fit

**Files:**
- Create: `Packages/LatitudeKit/Sources/LatitudeKit/ColourChart.swift`, holding the reference values (call 1), the patch geometry, `sample(_:corners:)` and the fit (call 2).
- Test: `Packages/LatitudeKit/Tests/LatitudeKitTests/ColourChartTests.swift`

**Interfaces:**
- Produces:
  - `public enum ColourChart { public static let reference: [SIMD3<Double>] }`: Lab D50, 24 entries.
  - `public static func patchCentres(corners: [CGPoint]) -> [CGPoint]`
  - `public static func sample(_ image: CIImage, corners: [CGPoint]) throws -> [SIMD3<Double>]`: linear P3, 24 entries. It throws `ChartError.clipped(patch:)`.
  - `public struct ChartFit { public let matrix: simd_double3x3; public let meanDeltaE: Double; public let worstDeltaE: Double; public let perPatch: [[Double]] }`
  - `public static func fit(_ shots: [[SIMD3<Double>]]) -> ChartFit`
  - `public static func lab(linearP3: SIMD3<Double>) -> SIMD3<Double>`: D65 to D50 Bradford, for ΔE.

- [ ] **Step 1: Write the failing tests**
  - `testReferenceHas24Patches`: 24 entries. Spot-check patch 1 = (37.54, 14.37, 14.92) and patch 24 = (20.64, 0.07, −0.46).
  - `testPerfectShotFitsIdentity`: shots made from the reference colours themselves fit to the identity within 1e-4, with mean ΔE < 0.05.
  - `testFitRecoversAKnownMatrix`: three synthetic shots, each with a different diagonal white gain and exposure, made through the inverse of a known row-normalised matrix. The fit returns the matrix within 1e-3 per entry, with mean ΔE < 0.1.
  - `testNeutralsStayNeutral`: on a noisy synthetic chart, the fitted rows sum to 1 within 1e-9, and patches 19–24 have |a*|, |b*| < 1.
  - `testPatchCentresFollowTheCorners`: an axis-aligned chart gives a 6×4 grid at the Classic's spacing, and a rotated chart rotates the grid.
  - `testClippedPatchThrows`: a synthetic image with patch 19 at full scale throws `.clipped(patch: 19)`.
- [ ] **Step 2: Run** `cd Packages/LatitudeKit && swift test --filter ColourChartTests`. Expected: FAIL, because `ColourChart` doesn't exist.
- [ ] **Step 3: Implement** calls 1 and 2. Reuse `MatchFigure.deltaE2000`.
- [ ] **Step 4: Run** the filter, then `swift test`. Expected: PASS.
- [ ] **Step 5: Commit** "Latitude 2: the colour chart, sampled and fitted".

### Task 2: Camera profiles in the decode

**Files:**
- Create:
  - `Packages/LatitudeKit/Sources/LatitudeKit/CameraProfile.swift`
  - `Packages/LatitudeKit/Sources/LatitudeKit/CameraProfiles.json`, containing `[]`
- Modify:
  - `Packages/LatitudeKit/Package.swift`: the resource;
  - `RawDecoder.swift`: look up and apply the profile, and report which one was used;
  - the open-negative type that carries the decode's facts (for example `OpenNegative`), so it says which profile was used.
- Test: `Packages/LatitudeKit/Tests/LatitudeKitTests/CameraProfileTests.swift`

**Interfaces:**
- Consumes: `ColourChart`'s types, for the fields' meaning only.
- Produces:
  - `public struct CameraProfile: Codable, Equatable, Sendable { model, lens, kind, matrix: [Double], meanDeltaE, worstDeltaE, shots, fitted }`
  - `public enum CameraProfiles { public static func profile(model: String, lens: String, kind: RawKind, in list: [CameraProfile] = shipped) -> CameraProfile?; public static let shipped: [CameraProfile] }`
  - `RawDecoder` takes an injectable profile list, defaulting to `shipped`, for tests.
  - The decode result exposes `profile: CameraProfile?`.
  - `public static func profile(for url: URL) -> CameraProfile?` gives the sheet a cheap lookup from the file's metadata, without decoding.

- [ ] **Step 1: Write the failing tests**
  - `testShippedProfilesLoad`: the bundled JSON decodes, and is empty.
  - `testNoProfileChangesNothing`: decoding a test RAW with an empty list is bit for bit today's decode. Use a fixture RAW that is already in the tests and not sensor.dng; if none exists, use the processed path's synthetic input and say so.
  - `testProfileIsApplied`: with a profile whose matrix is a channel swap, the decoded linear pixel equals the matrix times the unprofiled pixel, within 1e-4.
  - `testProfileMatchesExactly`: a different lens string, kind or model returns nil.
  - `testProcessedFilesAreNeverProfiled`: a HEIF/JPEG negative gets no profile even when the model matches.
- [ ] **Step 2: Run** `swift test --filter CameraProfileTests`. Expected: FAIL.
- [ ] **Step 3: Implement** calls 3 and 4.
- [ ] **Step 4: Run** the filter, then `swift test`. Expected: PASS, with every older test unchanged.
- [ ] **Step 5: Commit** "Latitude 2: camera profiles, applied in the decode".

### Task 3: The chart tool

**Files:**
- Create:
  - `Packages/LatitudeKit/Sources/latitude-chart/main.swift`
  - the testable core, `Packages/LatitudeKit/Sources/LatitudeKit/ChartTool.swift`: finding, sampling, the overlay and the JSON merge.
- Modify: `Packages/LatitudeKit/Package.swift`, adding the executable target.
- Test: `Packages/LatitudeKit/Tests/LatitudeKitTests/ChartToolTests.swift`

**Interfaces:**
- Consumes: `ColourChart` (Task 1), `CameraProfile`/`CameraProfiles` and `RawDecoder` (Task 2).
- Produces the command line: `swift run latitude-chart <dng>… [--corners …] [--profiles <path to CameraProfiles.json>] [--dry-run]`.
  - It prints a 24-row table: patch, reference Lab, measured Lab, ΔE. Then the mean and the worst.
  - It writes `<dng>.chart.png` beside each DNG.
  - Unless `--dry-run`, it replaces or adds the entry for `(model, lens, kind)`, sorted by model, then lens, then kind.

- [ ] **Step 1: Write the failing tests**
  - `testFindsASyntheticChart`: a rendered chart, a dark frame with 24 coloured cells on grey and turned 5°, is found, and its patch samples are within 1e-3 of the colours drawn.
  - `testCornersOverrideDetection`: given corners, the tool doesn't call detection.
  - `testOverlayIsWritten`: a run writes the overlay PNG at the image's size.
  - `testMergeReplacesOneEntry`: merging into a list with two other lenses replaces only the matching entry, and keeps the order.
  - `testABadShotWritesNothing`: a clipped patch, a missing chart, or two shots from different lenses each throw with a message naming the problem. The profiles file is unchanged.
- [ ] **Step 2: Run** `swift test --filter ChartToolTests`. Expected: FAIL.
- [ ] **Step 3: Implement** call 5 and the tool.
- [ ] **Step 4: Run** the filter, `swift test`, and `swift build --product latitude-chart`. Expected: PASS, and the build succeeds.
- [ ] **Step 5: Commit** "Latitude 2: latitude-chart, the repeatable chart measurement".

### Task 4: The figure in the app

**Files:**
- Modify:
  - `Latitude2/App/Library/NegativeSheet.swift`: the profile line;
  - `Latitude2/App/Library/SettingsScreen.swift`: About's "Colour accuracy" group.
- Test: `Latitude2/Tests/` (NegativeSheet and SettingsScreen tests, following their patterns).

**Interfaces:**
- Consumes: `CameraProfiles.profile(for:)` and `CameraProfiles.shipped` (Task 2).

- [ ] **Step 1: Write the failing tests**
  - `testSheetSaysNotCalibrated`: a negative whose RAW has no profile shows "Colour profile · Not calibrated".
  - `testSheetShowsTheFigure`: with an injected profile of mean 1.84 and worst 4.21, the sheet shows "Colour profile · ΔE 1.8 average, 4.2 worst", and VoiceOver reads "Delta E".
  - `testAboutListsThisPhone`: with injected profiles for this model's two lenses, About shows "Colour accuracy" with two rows, each labelled with the focal length.
  - `testAboutWhenUncalibrated`: with none, About shows "This iPhone is not calibrated yet".
- [ ] **Step 2: Run** the app tests (Duo 2). Expected: FAIL.
- [ ] **Step 3: Implement** call 6. The phone's model string comes from the same source a RAW's TIFF Model would carry; use the model name from a recent RAW in the store, or the device's marketing name, whichever the code can get reliably, and say which in the report.
- [ ] **Step 4: Run** the app tests, then the Release build. Expected: PASS, and exit 0.
- [ ] **Step 5: Commit** "Latitude 2: the measured colour error, or not calibrated".

### After the build: the first calibrated phones (with the owner)

- [ ] The owner shoots the ColorChecker Classic in Latitude, in RAW (Bayer and ProRAW if both are used), on each back lens of the Duo. That is three shots per lens, in daylight, with the chart filling about a third of the frame, square to the camera and evenly lit. Then the owner copies the DNGs to the Mac.
- [ ] Run `latitude-chart` per lens and check each overlay PNG.
- [ ] Commit `CameraProfiles.json` as "Latitude 2: the Duo's camera profiles". The photos are not committed.
- [ ] Then do the same for the current Pro iPhone.
