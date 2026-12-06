# Latitude 2 Phase 2D: Exposure Extras Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** The camera's four deferred extras: shutter speeds past 1/30 up to the lens's own limit, white balance tint and a grey-card reading saved with the negative, metering against the sensor's real limit learned from each RAW, and the match figure between the viewfinder and the developed still.

**Architecture:** Pure maths goes in LatitudeKit with unit tests (the long shutter ladder, grey-card gains, clipped-highlight share, ΔE 2000 and the match figure); the camera, controls and capture wire it in the app. Three optional fields join `Negative` (`white`, `lost`, `match`), kept by its hand-written, unknown-preserving coding. No change to the recipe format.

**Tech Stack:** Swift 6, SwiftUI (iOS 26), AVFoundation, Metal, LatitudeKit, XCTest.

**Spec:** `docs/superpowers/specs/2026-11-29-latitude-2-design.md` §8 (the match figure, line ~121), §10 (white balance is real Kelvin and tint with a grey-card reading, saved with the negative), §12.2 (control table), §13 (the roll's red dot for lost highlights). Deferrals named in plan 2C (`docs/superpowers/plans/2026-12-03-latitude-2-phase-2c-capture.md`, lines 13 and 694) and plan 2B (line 34).

## Global Constraints

- iOS 26, Swift 6 strict concurrency, SwiftUI; LatitudeKit holds everything that is not UI or AVFoundation.
- No multi-frame merging (spec §18 call 2): a long exposure is one frame, as long as the lens's `maxExposureDuration` allows, never stacked.
- All haptics come from model events through the existing `FeelPlayer` / `ControlFeel` path.
- Design is not polished in this phase (owner, 2026-12-04: build all functionality first, revisit every control's design after). New UI reuses the existing keys, notices and reading block; every new control has an accessibility name and value; layout tests keep passing.
- `Negative` records written before this phase load unchanged; an unknown field is kept (spec §7.5 rule, applied to the record).
- The fixture `Packages/LatitudeKit/Tests/Fixtures/sensor.dng` and the owner's photographs are never committed, copied out or described. No screenshots of the physical phone.
- Commits: "Latitude 2: …" style, files added by path, no attribution lines, never push, amend or rebase. Do not touch `design/ten-decks.html` or `.serena/`. The Latitude2 project is generated: run `cd Latitude2 && xcodegen generate` after adding files.
- Tests: `cd Packages/LatitudeKit && swift test`; app: `xcodebuild test -project Latitude2/Latitude2.xcodeproj -scheme Latitude2 -destination "platform=iOS Simulator,name=iPhone Duo" -only-testing:Latitude2Tests/<Class>` (slow: run only the classes a task touches, plus SmokeTests).

## Review Focus

1. A long shutter with ISO on AUTO: the camera must not quietly shorten the shutter; ISO follows within its range or the shutter key is refused as today.
2. Leaving a long shutter (back to 1/60 or AUTO) must bring the live feed back to 30 frames a second.
3. A grey-card hold on a dark, clipped or strongly coloured centre is refused with the lens's red "says why", and changes nothing.
4. A lens rest shorter than the hold delay with WB lit still shoots as before; a rest that took a reading never shoots.
5. Old `Negative` records (no `white`, `lost`, `match`) load and write back equal apart from the new fields left nil.

---

### Task 1: Shutter ladder past 1/30

**Files:**
- Modify: `Packages/LatitudeKit/Sources/LatitudeKit/Controls/Ladder.swift`
- Test: `Packages/LatitudeKit/Tests/LatitudeKitTests/LadderTests.swift`

**Interfaces:**
- Produces: `Ladder.shutter(fastest:slowest:)` now honours `slowest` up to 1 s (no 1/30 cap). Same signature.

- [ ] **Step 1: Failing tests**

```swift
func testShutterGoesPastAThirtiethToTheSlowestTheLensAllows() {
    let l = Ladder.shutter(fastest: 1.0 / 8000, slowest: 1.0)
    let labels = l.stops.map(\.label)
    XCTAssertEqual(Array(labels.suffix(16)).first, "1/30")   // 1/30 then the fifteen long third stops
    XCTAssertTrue(labels.contains("0.4\"") && labels.contains("1\""))
    XCTAssertEqual(l.stops.last?.value, 1.0)
    XCTAssertTrue(l.stops.first { $0.label == "1/15" }!.isWhole)
    XCTAssertTrue(l.stops.first { $0.label == "1/2" }!.isWhole)
}
func testShutterStopsAtTheLensLimit() {
    let l = Ladder.shutter(fastest: 1.0 / 8000, slowest: 1.0 / 4)
    XCTAssertEqual(l.stops.last?.label, "1/4")
}
```

- [ ] **Step 2:** Run `swift test --filter LadderTests`; expect FAIL (stops end at 1/30).
- [ ] **Step 3: Implement.** Remove `min(slowest, 1.0 / 30)`. The long third stops after 1/30, in this order (bold = whole stop), as label → seconds: 1/25, 1/20, **1/15**, 1/13, 1/10, **1/8**, 1/6, 1/5, **1/4**, 1/3, 0.4" → 0.4, **1/2**, 0.6" → 0.6, 0.8" → 0.8, **1"** → 1. The existing `within` filter applies. Note the ladder's order today runs slowest-last or fastest-last: keep whichever order it already uses and write the test to match it (the test above assumes the slowest is last; flip `suffix`/`last` if the existing order is the reverse).
- [ ] **Step 4:** Run LadderTests and the whole package suite (DialModel and ExposurePlan tests use this ladder); expect PASS.
- [ ] **Step 5:** Commit `Latitude 2: the shutter ladder runs past 1/30 to the lens's limit`.

### Task 2: Long exposures on the camera

**Files:**
- Modify: `Latitude2/App/Camera/CameraFeed.swift` (`readLimits` ~584-616, `setExposure` ~487-530, `lockThirtyFramesASecond` ~381-394), `Latitude2/App/Camera/SyntheticFeed.swift` (~50), `Latitude2/App/Controls/ControlsModel.swift`, `Latitude2/App/Screen/CameraScreen.swift` (`ScreenText`)
- Test: `Latitude2/Tests/ControlsModelTests.swift`, `Latitude2/Tests/CameraControlTests.swift`

**Interfaces:**
- Consumes: Task 1's ladder.
- Produces: `CameraLimits.shutterSlowest` is the format's `maxExposureDuration` (capped at 1 s); `ControlsModel.exposingSeconds: Double?` — set while a still longer than 1/4 s is being taken, nil otherwise.

- [ ] **Step 1: Failing tests.** In ControlsModelTests with the existing `Spy` (give it `limits.shutterSlowest = 1`): turning the shutter to the slowest stop sends `ExposureCommand.manual` with shutter 1.0 (not clamped); firing with a 1 s shutter sets `exposingSeconds == 1` until `onFire` returns, then nil; with 1/60 it stays nil. SyntheticFeed: `limits.shutterSlowest == 1`.
- [ ] **Step 2:** Run; expect FAIL.
- [ ] **Step 3: Implement.**
  - `readLimits`: `shutterSlowest = min(format.maxExposureDuration.seconds, 1)`.
  - `setExposure`: clamp to `format.maxExposureDuration` only. When the set duration is longer than 1/30, set `activeVideoMinFrameDuration` and `activeVideoMaxFrameDuration` to that duration before `setExposureModeCustom`; when it is 1/30 or shorter, or automatic, restore both to 1/30 (fold `lockThirtyFramesASecond` into one helper `frameDuration(for shutter: Double?)`). Update the doc comment that promised 1/30.
  - Automatic shutter keeps today's behaviour (within the 1/30 frame).
  - SyntheticFeed: `shutterSlowest: 1`.
  - ControlsModel: around the existing fire path (`lensLifted` → `onFire`), set `exposingSeconds` to the shutter in use when it is longer than 0.25 s, clear it when `onFire` returns. CameraScreen shows the notice word "EXPOSING" saying `ScreenText.exposing(seconds:)` = `"Hold still: exposing for <s> seconds."` (s as 0.4, 0.6, 0.8 or 1) while it is set, through the existing `controls.show(_:saying:)`.
- [ ] **Step 4:** Run ControlsModelTests, CameraControlTests, SmokeTests; expect PASS.
- [ ] **Step 5:** Commit `Latitude 2: long exposures up to the lens's limit, the viewfinder slowing to match`.

### Task 3: Tint and the grey-card reading in the camera

**Files:**
- Create: `Packages/LatitudeKit/Sources/LatitudeKit/GreyCard.swift`, test `Packages/LatitudeKit/Tests/LatitudeKitTests/GreyCardTests.swift`
- Modify: `Packages/LatitudeKit/Sources/LatitudeKit/Meter.swift` (the reading gains `centre`), `Latitude2/App/Camera/CameraControl.swift`, `Latitude2/App/Camera/CameraFeed.swift` (`setWhiteBalance` ~568-582, readback ~660), `Latitude2/App/Camera/SyntheticFeed.swift`, `Latitude2/Tests/ControlsModelTests.swift` (`Spy`), `Latitude2/Tests/CameraControlTests.swift`

**Interfaces:**
- Produces:
  - `GreyCard.gains(current: SIMD3<Double>, centre: SIMD3<Double>, maxGain: Double) -> SIMD3<Double>?` — the device gains that make `centre` neutral: `r = current.r * centre.g / centre.r`, `g = current.g`, `b = current.b * centre.g / centre.b`, then all three divided by the smallest so it is 1; nil when `centre.g < 0.02` (too dark), any channel ≥ 0.95 (clipped), either ratio `centre.g/centre.r`, `centre.g/centre.b` outside 0.25…4 (not grey), or any resulting gain above `maxGain`.
  - The meter's reading gains `centre: SIMD3<Double>?`: the mean linear RGB of the central square whose side is 1/6 of the picture's short edge (nil when no frame).
  - `CameraReadback.tint: Double` (device tint units, 0 when automatic).
  - `CameraControl.setWhiteBalance(kelvin: Double?, tint: Double)` replaces `setWhiteBalance(kelvin:)`; nil kelvin is automatic and ignores tint.
  - `CameraControl.measureWhite(centre: SIMD3<Double>) -> (kelvin: Double, tint: Double)?` — on `CameraFeed`: `GreyCard.gains(current: device.deviceWhiteBalanceGains, centre:, maxGain: device.maxWhiteBalanceGain)`, then `setWhiteBalanceModeLocked(with:)` and `temperatureAndTintValues(for:)`; nil changes nothing.

- [ ] **Step 1: Failing Kit tests** (GreyCardTests): centre (0.2, 0.4, 0.3) under gains (2, 1, 1.5) → (4, 1, 2); a neutral centre returns the current gains (normalised); centre (0.01, 0.01, 0.01) → nil; (0.96, 0.5, 0.5) → nil; (0.05, 0.4, 0.4) → nil (ratio 8); a result above `maxGain: 3` → nil. MeterTests: a texture with a red central square reads `centre` ≈ that red.
- [ ] **Step 2:** Run; expect FAIL.
- [ ] **Step 3: Implement** the Kit parts, then the app parts. ControlsModel keeps the reading's tint while the WB dial turns (`setWhiteBalance(kelvin: k, tint: lastTint)`); choosing AUTO clears it. Update every caller of the old `setWhiteBalance(kelvin:)` (grep) and the test spies.
- [ ] **Step 4:** Run package suite, ControlsModelTests, CameraControlTests; expect PASS.
- [ ] **Step 5:** Commit `Latitude 2: white balance tint, and a grey-card reading from the picture's centre`.

### Task 4: The grey-card hold, and the white saved with the negative

**Files:**
- Modify: `Latitude2/App/Controls/ControlsModel.swift` (`lensRested` ~183-190, `lensLifted` ~192-208), `Latitude2/App/Screen/CameraScreen.swift` (pass the meter's centre to the controls), `Latitude2/App/Controls/KeyView.swift` (mark text only), `Packages/LatitudeKit/Sources/LatitudeKit/Negative.swift`, `Latitude2/App/Capture/CaptureModel.swift` (`fire` ~127-136)
- Test: `Latitude2/Tests/ControlsModelTests.swift`, the Negative record tests (grep `currentSchema` in Packages/LatitudeKit/Tests), `Latitude2/Tests/CaptureModelTests.swift`

**Interfaces:**
- Consumes: Task 3's `measureWhite(centre:)`, the meter's `centre`.
- Produces:
  - `ControlsModel.greyCardSample: (() -> SIMD3<Double>?)` set by the screen; `ControlsModel.holdDelay: Duration = .milliseconds(800)` (tests set it short).
  - `public struct CapturedWhite: Codable, Equatable, Sendable { public var kelvin: Double; public var tint: Double; public var greyCard: Bool }` and `Negative.white: CapturedWhite?` (key `"white"`), nil for automatic white and old records.
- Behaviour:
  - With the WB key lit, a lens rest still locks exposure and focus at once. If the finger stays `holdDelay`, the model takes `greyCardSample()` and calls `measureWhite`. On success: the WB stop moves to the measured Kelvin, the key's mark reads "CARD", feel `.lockBump`, notice word "GREY CARD" saying `"White set from the grey card: <K> K, tint <±n>."`. On nil: feel `.refused` and the lens's red refusal says `"No grey card in the centre: fill it with something neutral, not too dark or bright."`. Either way the touch that held does not fire when lifted.
  - A rest shorter than `holdDelay`, or with another key lit, behaves exactly as today.
  - Choosing a Kelvin stop or AUTO on the dial clears the "CARD" mark.
  - `CaptureModel.fire` writes `white` from the readback: nil when white is automatic, else `CapturedWhite(kelvin:, tint:, greyCard: <the CARD mark is on>)`.

- [ ] **Step 1: Failing tests.** ControlsModelTests: WB lit + rest + wait past `holdDelay` → spy got `measureWhite`, and lifting does not call `onFire`; rest + lift before the delay → `onFire` called once, no `measureWhite`; ISO lit + long rest → no `measureWhite`; spy returning nil → feel `.refused`, no fire. Negative: a record with `white` round-trips; record JSON without it decodes with `white == nil` and encodes with no `"white"` key; an unknown key is still kept. CaptureModelTests: a fire after a card reading stores `white.greyCard == true`.
- [ ] **Step 2:** Run; expect FAIL.
- [ ] **Step 3: Implement.** The hold timer is a cancellable `Task` started in `lensRested` and cancelled in `lensLifted` and on slide-off; no polling.
- [ ] **Step 4:** Run the touched test classes and the package suite; expect PASS.
- [ ] **Step 5:** Commit `Latitude 2: hold the lens on a grey card to set white, saved with the negative`.

### Task 5: Metering against the sensor's limit

**Files:**
- Create: `Packages/LatitudeKit/Sources/LatitudeKit/Highlights.swift`, test `Packages/LatitudeKit/Tests/LatitudeKitTests/HighlightsTests.swift`
- Modify: `Negative.swift` (`lost`), `Latitude2/App/Capture/CaptureModel.swift` (develop path ~240-260), `Latitude2/App/Screen/MeterView.swift` (`LiveMeter.limit`), `Latitude2/App/Library/Preferences.swift`, the roll's contact-sheet cell in `Latitude2/App/Library/` (grep it)
- Test: HighlightsTests, the Negative record tests, CaptureModelTests, `Latitude2/Tests/PreferencesTests.swift`

**Interfaces:**
- Produces:
  - `Highlights.lost(red: [Float], green: [Float], blue: [Float]) -> Double` — per channel, `m` = the channel's maximum; pixels at or above `0.995 * m` are that channel's clipped pixels; a channel counts as clipped only if those pixels are at least 0.05 % of the image; the result is the share of pixels with any counted channel clipped (0 when none).
  - `Highlights.limit(bins: [Double], lowestStop: Double, binWidth: Double, lost: Double) -> Double?` — the stop at which the share of the histogram at or above it equals `lost`, walking down from the top bin (the lower edge of the bin where the running share first reaches `lost`); nil when `lost < 0.001`; clamped to 1…4 stops.
  - `Negative.lost: Double?` (key `"lost"`), nil for processed negatives and old records.
  - `Preferences.meterLimit: Double?`; `LiveMeter.limit` reads it, falling back to 2.4.
- Behaviour:
  - After a RAW frame develops, decode its sensor RAW linear at a long edge of 1024 (the existing `RawDecoder` path), read back to CPU, compute `lost`, store it on the negative.
  - At fire, keep the live meter's bins; when the frame's `lost` arrives, `limit(...)` gives a measured limit; `Preferences.meterLimit = 0.7 * old + 0.3 * measured` (old = 2.4 when unset).
  - The roll's contact sheet draws a small red dot on a frame whose `lost >= 0.005`, with accessibility value "highlights lost" (spec §13).

- [ ] **Step 1: Failing tests.** Highlights: an image with no repeated maximum → 0; 2 % of pixels at the red maximum → 0.02; a channel whose maximum is held by 0.01 % only → not counted; two channels clipped on overlapping pixels count once. `limit`: 56 quarter-stop bins from −8 with 3 % in the top two bins and `lost 0.03` → the lower edge of the second-from-top bin; `lost 0` → nil; a solve above 4 → 4. Negative round-trip with `lost`. Preferences: `meterLimit` persists.
- [ ] **Step 2:** Run; expect FAIL.
- [ ] **Step 3: Implement.** Remove the MeterView comment promising this for 2C.
- [ ] **Step 4:** Run touched test classes and the package suite (the RAW fixture test skips where the file is absent); expect PASS.
- [ ] **Step 5:** Commit `Latitude 2: each RAW measures its lost highlights, and the live meter learns the sensor's limit`.

### Task 6: The match figure

**Files:**
- Create: `Packages/LatitudeKit/Sources/LatitudeKit/MatchFigure.swift`, test `Packages/LatitudeKit/Tests/LatitudeKitTests/MatchFigureTests.swift`
- Modify: `Latitude2/App/Viewfinder/ViewfinderRenderer.swift`, `Latitude2/App/Capture/CaptureModel.swift`, `Latitude2/App/Screen/CameraScreen.swift` (`ReadingBlock`), `Negative.swift` (`match`)
- Test: MatchFigureTests, ViewfinderRendererTests, CaptureModelTests, CameraScreenTests

**Interfaces:**
- Produces:
  - `MatchFigure.deltaE2000(_ a: SIMD3<Double>, _ b: SIMD3<Double>) -> Double` on CIE L\*a\*b\* (D65); `MatchFigure.lab(sRGB: SIMD3<Double>) -> SIMD3<Double>` (sRGB 0…1 encoded in, D65 Lab out).
  - `MatchFigure.figure(live: CGImage, still: CGImage) -> Double?` — both drawn into 32×24 sRGB 8-bit contexts (high-quality interpolation), mean ΔE 2000 over the pixels; nil when the two aspect ratios differ by more than 2 %.
  - `ViewfinderRenderer.snapshot() -> CGImage?` — the last linear frame rendered through `RenderGraph.encode` with the current live recipe into a 32×24 offscreen texture and read back; nil before the first frame.
  - `Negative.match: Double?` (key `"match"`); `CaptureModel.lastMatch: Double?` (observable).
- Behaviour:
  - At fire the screen takes `renderer.snapshot()` and hands it to the capture; after the still develops, the same frame is developed through `FrameImages` at a long edge of 32, `figure` is computed, stored on the negative and in `lastMatch`. Failure anywhere leaves both nil; it never blocks or fails a shot.
  - `ReadingBlock` (Pro) adds a line `"MATCH ΔE <one decimal>"` when `lastMatch` is set; accessibility: "Viewfinder matched the photo within delta E <n>".

- [ ] **Step 1: Failing tests.** ΔE 2000 against Sharma, Wu & Dalal's test data, within 1e-4: (50, 2.6772, −79.7751) vs (50, 0, −82.7485) → 2.0425; (50, 0, 0) vs (50, −1, 2) → 2.3669; (50, 2.5, 0) vs (73, 25, −18) → 27.1492. Identical images → 0; an image against itself with +10 % red → a figure above 1; different aspect → nil; `lab(sRGB: (1,1,1))` ≈ (100, 0, 0) within 0.01. Renderer: `snapshot()` nil before a frame, 32×24 after one synthetic frame. CaptureModel: a fire with a snapshot stores `match` on the negative.
- [ ] **Step 2:** Run; expect FAIL.
- [ ] **Step 3: Implement.**
- [ ] **Step 4:** Run touched test classes, SmokeTests and the package suite; expect PASS.
- [ ] **Step 5:** Commit `Latitude 2: the match figure — how close the viewfinder was to the developed still`.
