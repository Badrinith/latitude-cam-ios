# Camera designs, phase 1 Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Let the user choose the camera screen (Classic, Pop, Loaded, Bare), with exposure compensation in auto, without changing how the camera works.

**Architecture:** `CameraScreen` keeps its lifecycle, covers, sheets and Camera Control wiring; only its drawing is chosen by `CameraDesign`. New designs get one `CameraDeck` value (the live picture, the models, actions) and live in `Latitude2/App/Designs/<Name>/`, each with pure layout/gesture functions under unit test. Exposure compensation is the one camera change: `CameraControl.setBias`, owned by `ControlsModel`.

**Tech Stack:** Swift 6, SwiftUI (iOS 26), AVFoundation, XCTest. No new dependencies.

**Spec:** `docs/superpowers/specs/2026-12-11-camera-designs-design.md` (prior art for the older app: `docs/superpowers/plans/2026-11-07-camera-styles.md`).

## Global Constraints

- New designs only upright on an iPhone: not wide, no fold, hinge `.none`. Otherwise Classic is drawn; that fallback is derived, never written.
- `Preferences.design` is a string enum; an unknown value means Classic.
- Real film names from `FilmStock.all`; film stepping follows Classic's `filmCanChange()` and stops at the ends.
- Shooting is the lens path: touch down `lensRested()`, lift inside `lensLifted(fired: true)`, drag off or disappear `lensLifted(fired: false)`.
- Exposure compensation: ±3 EV in 1/3 steps; reset by `resetToAutomatic()`.
- Loaded winds by hand by default; refusal text exactly `Wind on first.`; setting `Wind on automatically` (off by default); wound state not persisted, the camera opens wound.
- Every target ≥ 44 pt, inside the safe area, on 375, 393, 402 and 440 pt wide phones; VoiceOver, Dynamic Type, Reduce Motion and `Preferences.clicks` honoured; a non-gesture path for every control.
- Classic must not change visibly, except the EV item in its readout becoming adjustable in auto.
- Grey card and the tilt level stay Classic-only. Walkthrough runs only in Classic; each new design shows a three-line hint card once.
- No copying of other apps' looks, names or icons.

## Review Focus

1. The Camera Control button pressed in Loaded while not wound must refuse like the screen shutter (Task 6 test).
2. Rotating to wide (or the Duo opening) with a finger on a new design's shutter: no shot fires and the lock is released (Task 4 test: disappearance calls `lensLifted(fired: false)`).
3. Bare with VoiceOver: no chrome, yet shutter, exposure, film, lens, Pro, gallery and settings must each be reachable (Task 7 test on the actions list).
4. Exposure compensation survives a design switch and a Pro toggle; only `resetToAutomatic()` clears it (Task 1 test).
5. A film step at the first or last stock, or mid-roll where Classic refuses, gives Classic's refusal, not a silent no-op (Task 4 test on `CameraDeck.stepFilm`).

---

## PR A: exposure compensation

### Task 1: Bias in the camera and the model

**Files:**
- Modify: `Latitude2/App/Camera/CameraControl.swift` (protocol), `Latitude2/App/Camera/CameraFeed.swift` (apply), `Latitude2/App/Camera/SyntheticFeed.swift` (simulate), `Latitude2/App/Controls/ControlsModel.swift`
- Test: `Latitude2/Tests/ControlsModelTests.swift` (extend `Spy` with `biases: [Double]`)

**Interfaces:**
- Produces: `CameraControl.setBias(_ stops: Double)`; `ControlsModel.bias: Double` (read-only, stops, a multiple of 1/3); `ControlsModel.nudgeBias(_ thirds: Int)`; `ControlsModel.biasLabel: String` (`"0 EV"`, `"+⅓ EV"`, `"−1⅔ EV"`, `"+3 EV"`).

- [ ] **Step 1: Write the failing tests** `testBiasStepsInThirdsAndStopsAtThree` (nudge +1 → 1/3 and Spy got ≈0.333; nudge +20 → 3.0 with the end-stop feel played; nudge −30 → −3.0), `testBiasLabel` (0 → "0 EV", 2/3 → "+⅔ EV", −5/3 → "−1⅔ EV"), `testBiasSurvivesProToggleAndResetClearsIt` (nudge +3, `isPro` off then on → 1.0; `resetToAutomatic()` → 0 and the Spy's last value 0).
- [ ] **Step 2: Run** `xcodebuild test -project Latitude2/Latitude2.xcodeproj -scheme Latitude2 -destination "id=<test simulator>" -only-testing:Latitude2Tests/ControlsModelTests`. Expected: build fails, `setBias` missing.
- [ ] **Step 3: Implement.** CameraFeed: a `.bias` pipeline order that calls `device.setExposureTargetBias` clamped to `minExposureTargetBias...maxExposureTargetBias`. SyntheticFeed adds the bias to its metered brightness. ControlsModel plays `.tick` per third and the existing end-stop feel at ±3, and sends on change.
- [ ] **Step 4: Run** the same command, then the full app suite. Expected: all pass.
- [ ] **Step 5: Commit** `Exposure compensation: ±3 EV in thirds, held by the model, cleared by reset`

### Task 2: Classic's readout EV item adjusts in auto

**Files:**
- Modify: `Latitude2/App/Screen/CameraScreen.swift` (`Readout`)
- Test: `Latitude2/Tests/CameraScreenTests.swift`

**Interfaces:**
- Consumes: `nudgeBias`, `biasLabel` (Task 1).
- Produces: `static func Readout.thirds(forDrag dy: CGFloat) -> Int` (up is brighter, 24 pt per third, rounded toward zero).

- [ ] **Step 1: Failing test** `testReadoutDragMapsToThirds`: dy −24 → +1, −71 → +2, 30 → −1, 10 → 0.
- [ ] **Step 2: Run** `-only-testing:Latitude2Tests/CameraScreenTests`. Expected: fail.
- [ ] **Step 3: Implement.** With Pro off, the EV item shows `biasLabel` when the bias is not 0, takes a vertical drag (one step per 24 pt passed) and an `accessibilityAdjustableAction`. With Pro on it is unchanged.
- [ ] **Step 4: Run** the suite. Expected: pass. On the 18 Pro Max simulator, dragging the EV item brightens the picture.
- [ ] **Step 5: Commit**, open PR A.

## PR B: the seam and the picker (Classic only)

### Task 3: The choice and its settings

**Files:**
- Create: `Latitude2/App/Designs/CameraDesign.swift`
- Modify: `Latitude2/App/Library/Preferences.swift`, `Latitude2/App/Library/SettingsScreen.swift` (`controls` page)
- Test: `Latitude2/Tests/PreferencesTests.swift`, `Latitude2/Tests/SettingsScreenTests.swift`

**Interfaces:**
- Produces: `enum CameraDesign: String, CaseIterable { case classic, pop, loaded, bare }` with `title` ("Classic", "Pop", "Loaded", "Bare"), `line` (one sentence each, from the boards), `static var offered: [CameraDesign]` (the built ones; in this PR `[.classic]`); `Preferences.design: CameraDesign` (key `latitude2.design`, default `.classic`, unknown → `.classic`); `Preferences.autoWind: Bool` (key `latitude2.autoWind`, default false); `Preferences.hintSeen(_ d: CameraDesign) -> Bool` and `Preferences.sawHint(_ d: CameraDesign)` (key `latitude2.hints`, a string array).

- [ ] **Step 1: Failing tests** `testDesignDefaultsToClassicAndRoundTrips`, `testUnknownDesignIsClassic` (store "zebra" → `.classic`), `testAutoWindOffByDefault`, `testHintSeenOncePerDesign`; in SettingsScreenTests `testDesignPickerShowsOnlyWhenMoreThanOneIsOffered`.
- [ ] **Step 2: Run** those classes. Expected: fail.
- [ ] **Step 3: Implement.** Settings → Controls gets a "CAMERA DESIGN" section above "DIAL SIDE": one row per offered design (title, line, a check mark), and the "Wind on automatically" toggle, shown when `.loaded` is offered.
- [ ] **Step 4: Run.** Expected: pass.
- [ ] **Step 5: Commit** `Camera design choice in settings (Classic only for now)`

### Task 4: CameraDeck and the seam

**Files:**
- Create: `Latitude2/App/Designs/CameraDeck.swift`, `Latitude2/App/Designs/DesignHint.swift`, `Latitude2/App/Designs/DesignShutter.swift`
- Modify: `Latitude2/App/Screen/CameraScreen.swift` (body chooses the drawing; `reopen()` reads `Preferences.design`)
- Test: `Latitude2/Tests/CameraDeckTests.swift` (new)

**Interfaces:**
- Consumes: Task 3 types; CameraScreen's existing `open(_:)`, `openFilm()`, `stepFilm(_:)`.
- Produces:
  - `static func CameraDesign.shown(chosen: CameraDesign, wide: Bool, fold: CGRect?, hinge: Hinge) -> CameraDesign` (`.classic` unless upright, no fold and hinge `.none`).
  - `struct CameraDeck` (MainActor): `picture: AnyView` (the `ViewfinderView` with its `FocusTap`), `controls: ControlsModel`, `capture: CaptureModel?`, `film: FilmStock`, `size: CGSize`, `safe: Insets`, `hand: Hand`, and the actions `openGallery()`, `openSettings()`, `openFilmSheet()`, `stepFilm(_ by: Int)`, `stepLens(_ by: Int)`, `setPro(_ on: Bool)`; `@ViewBuilder static func view(for design: CameraDesign, deck: CameraDeck) -> some View`.
  - `func designShutter(_ controls: ControlsModel) -> some View` (a View extension): a press maps to the lens path, cancelling on drag-off and on disappear.
  - `DesignHint(design:)`: a three-line card shown once per design, dismissed by a tap.

- [ ] **Step 1: Failing tests** `testShownFallsBackToClassicWhenWideFoldedOrHinged`, `testDesignShutterFiresOnLiftAndCancelsOnDisappear` (with the Spy camera: rested then lifted(true) takes one shot; rested then disappear → lifted(false), no shot), `testStepFilmAtTheEndsRefusesLikeClassic` (stepping past the last stock shows Classic's refusal through `controls.notice`).
- [ ] **Step 2: Run** `-only-testing:Latitude2Tests/CameraDeckTests`. Expected: fail.
- [ ] **Step 3: Implement.** In `CameraScreen.body`, after the layout is resolved: if `CameraDesign.shown(...)` is `.classic`, call today's `screen(...)` unchanged; otherwise draw `CameraDeck.view(for:deck:)` plus `CameraControlButton` and the quick preview card. The walkthrough starts only when Classic is shown. In this PR `view(for:)` has only the Classic case.
- [ ] **Step 4: Run** the full app suite (all pass); launch on the simulator, Classic looks unchanged.
- [ ] **Step 5: Commit**, open PR B.

## PR C: Pop and Loaded

### Task 5: Pop

**Files:**
- Create: `Latitude2/App/Designs/Pop/PopLayout.swift`, `Latitude2/App/Designs/Pop/PopScreen.swift`
- Modify: `CameraDesign.offered`, `CameraDeck.view(for:deck:)`
- Test: `Latitude2/Tests/PopLayoutTests.swift`

**Interfaces:**
- Produces: `struct PopLayout { picture, shutter, film, pro, flap, wheelLeft, wheelRight, lens, gallery, settings: CGRect; static func resolve(size: CGSize, safe: Insets, hand: Hand, flapOpen: Bool) -> PopLayout }`.

- [ ] **Step 1: Failing test** `testPopFitsEveryPhone`: for 375×667, 393×852, 402×874 and 440×956 (safe insets as in `CameraLayoutTests.screens`), both hands, flap open and shut: every target at least 44×44, inside the safe area, none overlapping another, none over the picture's centre third; the left hand mirrors x.
- [ ] **Step 2: Run.** Expected: fail.
- [ ] **Step 3: Implement** the layout, then `PopScreen`: cream body; three chunky keys (shutter via `designShutter`; film opens cartridge packs over `FilmStock.all`, with "All films" opening the sheet; auto/Pro via `setPro`); a flap with two thumbwheels (auto: left wheel `nudgeBias`; Pro: left steps the lit key, right chooses which key is lit); lens and gallery keys; the quick preview as a print sliding out. VoiceOver: each key a button, the wheels adjustable.
- [ ] **Step 4: Run** the suite (pass). Simulator: shoot, change film, set exposure on the flap, open gallery and settings.
- [ ] **Step 5: Commit** `Pop camera design`

### Task 6: Loaded

**Files:**
- Create: `Latitude2/App/Designs/Loaded/Winder.swift`, `Latitude2/App/Designs/Loaded/LoadedLayout.swift`, `Latitude2/App/Designs/Loaded/LoadedScreen.swift`
- Modify: `CameraDesign.offered`, `CameraDeck.view(for:deck:)`, `CameraScreen` (while Loaded is shown, compose the winder's refusal into `controls.shootingRefusal`; `onChange(of: controls.shots)` → `winder.fired()`)
- Test: `Latitude2/Tests/WinderTests.swift`, `Latitude2/Tests/LoadedLayoutTests.swift`

**Interfaces:**
- Produces: `@Observable final class Winder { var wound: Bool; var refusal: String? /* "Wind on first." while not wound */; init(auto: Bool); func fired(); func wind(progress: Double) -> Bool /* true once the stroke reaches 0.8 */ }`; `struct LoadedLayout` (picture, memo, counter, lever, shutter, edgeLine, ruler, lens, gallery, settings, proSwitch) with `static func resolve(size: CGSize, safe: Insets, hand: Hand) -> LoadedLayout`.

- [ ] **Step 1: Failing tests** `testOpensWound`, `testFiringUnwindsAndRefuses` (refusal == "Wind on first."), `testAStrokeWinds` (0.5 → false, 0.85 → true), `testAutoWindNeverRefuses`, `testCameraControlPressRefusedWhileUnwound` (a ControlsModel with the composed `shootingRefusal`: `lensRested` then `lensLifted(fired: true)` takes no shot and shows the refusal), `testLoadedFitsEveryPhone` (as Pop's).
- [ ] **Step 2: Run.** Expected: fail.
- [ ] **Step 3: Implement** the camera back: a film-memo window (the loaded stock's name and ISO from `FilmStock`), a mechanical counter from the roll's frame count, the lever (a thumb stroke along its arc, a ratchet tick each 0.2 of the stroke, VoiceOver action "Wind on"), the amber edge-print line (auto: `biasLabel`; Pro: the keys' values); tapping a value pulls up the film-strip ruler, whose drag steps that value (bias in auto). A Pro switch on the top plate.
- [ ] **Step 4: Run** the suite (pass). Simulator: shoot, see the refusal, wind, shoot again; try the auto-wind setting.
- [ ] **Step 5: Commit**, open PR C.

## PR D: Bare

### Task 7: Bare

**Files:**
- Create: `Latitude2/App/Designs/Bare/BareGesture.swift`, `Latitude2/App/Designs/Bare/BareScreen.swift`
- Modify: `CameraDesign.offered`, `CameraDeck.view(for:deck:)`
- Test: `Latitude2/Tests/BareGestureTests.swift`

**Interfaces:**
- Produces: `enum BareGesture: Equatable { case none, exposure(thirds: Int), film(steps: Int), shutter, focus(CGPoint) }` with `static func classify(start: CGPoint, translation: CGSize, size: CGSize, safe: Insets) -> BareGesture`. Rules: a start within 24 pt of a screen edge → `.none`; a start in the bottom band (the lowest 22% above the bottom safe inset) moving under 10 pt → `.shutter`; vertical-dominant → `.exposure`, 24 pt per third, up brighter; horizontal-dominant → `.film`, 60 pt per stock, leftward = next; under 10 pt elsewhere → `.focus(start)`. `static let BareScreen.actionNames: [String]` = ["Take photo", "Brighter", "Darker", "Next film", "Previous film", "Next lens", "Pro", "Gallery", "Settings"].

- [ ] **Step 1: Failing tests** `testEdgeStartsAreIgnored`, `testBottomBandTapIsShutter`, `testVerticalDragIsExposureInThirds`, `testHorizontalDragStepsFilm`, `testTapElsewhereFocuses`, `testVoiceOverReachesEverything` (`actionNames` covers each job in the spec's goals).
- [ ] **Step 2: Run.** Expected: fail.
- [ ] **Step 3: Implement** `BareScreen`: the picture full-bleed; glass read-outs (value, film name) only under the finger, fading 1 s after (an instant fade under Reduce Motion); a two-finger tap toggles Pro; a long press then sideways changes lens; a swipe up from the bottom band opens the gallery and a two-finger swipe down opens settings; the bottom band shoots via `designShutter`. One accessibility element over the screen carries the named actions.
- [ ] **Step 4: Run** the suite (pass). Simulator: walk through every job.
- [ ] **Step 5: Commit**, open PR D.

### Task 8: Picker thumbnails and the phone check

**Files:**
- Modify: `Latitude2/App/Library/SettingsScreen.swift` (a thumbnail per design: a small static drawing of each screen), `Latitude2/App/Designs/DesignHint.swift` (final hint text)

- [ ] **Step 1:** Add the thumbnails; the picker lists Classic, Pop, Loaded and Bare.
- [ ] **Step 2:** The package and app suites pass.
- [ ] **Step 3:** Install on the owner's phone; switch through all four, shoot one frame in each, relaunch and check the choice is kept.
- [ ] **Step 4: Commit** to PR D.
