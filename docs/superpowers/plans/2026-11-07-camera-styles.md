# Camera Styles Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Ship the ten prototyped control designs as user-selectable "Camera styles" for the Waist Level screen, with Thumb Arc as the default. Every style works on phone, Duo outer, Duo open (controls on the right panel) and Duo tabletop.

**Architecture:**
- A style is data: materials, control kinds, and two panel arrangements.
- One shared library of SwiftUI controls draws every style and drives the existing `WaistLevelModel`.
- One pure layout resolver picks the screen class and the glass and panel rectangles from the available space and the fold region.

**Tech Stack:** Swift 6, SwiftUI (iOS 27 SDK; `reservedRegions` needs 27.1), Core Haptics through the existing `MechanismHaptics`, XCTest.

**Spec:** `docs/superpowers/specs/2026-11-07-camera-styles-design.md`. The prototype is `design/controls-10.html`: its `DESIGNS` table, theme CSS and `layout()` function are the source for exact values.

## Global Constraints

- Every new `.swift` file needs four `project.pbxproj` entries: PBXBuildFile, PBXFileReference, group children, and target Sources. App ids follow the `A0xx`/`B0xx` pattern, test ids `A2xx`/`B2xx`. Pick unused ids.
- Run tests from `LatitudeCam/`: `xcodebuild test -scheme LatitudeCam -destination "id=9A7E1FBC-82AC-44B1-A123-160B209203FD" -derivedDataPath build -only-testing:LatitudeCamTests/<Suite> > build/test.log 2>&1; tail -25 build/test.log`. Never pipe through grep. If the runner hangs, reboot that simulator.
- Behaviour lives in `WaistLevelModel`. Controls only turn gestures into model calls. Haptics come only from `model.events` → `MechanismHaptics`.
- Style ids, verbatim: `rollei, hood, thumbArc, drums, instrument, signal, leverSlide, lensRings, safelight, filmBox`. The default is `thumbArc`, and an unknown stored id falls back to `thumbArc`.
- Touch targets are at least 44 pt.
- Nothing is drawn over the ground glass except the loupe, the lock indicator, the readout strip and the fire flash.
- No control may cross the fold, and every control stays clear of the Camera Control overlay area.
- Each style uses one light direction, from the upper left. No Metal, no tilt, no sounds.
- Reduce Motion: springs become 0.15 s fades, inertia is off, the hood doesn't animate, and the Safelight pulse is off.
- Physics: detent spring `.spring(response: 0.2, dampingFraction: 0.8)`; drum landing = position + velocity × 0.14 s; rubber-band past an end = 22% of the overshoot.
- Comments: one line, and only to explain a why. A known limit gets `// shortcut: <limit>, <when to upgrade>`.

## Review Focus

1. A style switch while the release is half-pressed or a crank turn is partway must not fire, wind, or leave a lock on. Task 6 test: `testStyleSwitchCancelsGestures`.
2. A capability change, such as the camera reporting its format, while a drum or slide is mid-drag must not land on a stop the camera can't use. Task 2 test: `testSetShutterSnapsToLandable`.
3. A tiny panel (iPhone SE, 375 × 667 pt) must still give every control at least 44 pt. Task 3 test: `testEveryStyleKeeps44ptOnSE`.
4. A fold region that is neither clearly vertical nor horizontal (a square or empty rect) must fall back to the phone layout, not collapse the panel. Task 1 test: `testOddDivisionFallsBackToPhone`.
5. Pulling the lever or strip on a finished roll, or after it's already wound, must not wind and must give the refusal haptic. Task 2 test: `testAbandonWindAfterRefusalIsSilent`.

---

### Task 1: Layout resolver for every screen class

**Files:**
- Modify: `LatitudeCam/Sources/UI/WaistLevelLayout.swift`: replace `open(...)` with `resolve(...)`.
- Modify: `LatitudeCam/Sources/UI/WaistLevelScreen.swift:43-51`: call `resolve`. Log the reserved regions once per change with `Logger(subsystem: "com.latitude.cam", category: "hinge")`.
- Test: `LatitudeCam/Tests/WaistLevelLayoutTests.swift`: rewrite for `resolve`.

**Interfaces:**
- Produces:
  ```swift
  enum ScreenClass: Equatable { case phone, book, tabletop }
  struct ScreenLayout: Equatable { let screen: ScreenClass; let glass: CGRect; let panel: CGRect; let caption: CGRect? }
  static func WaistLevelLayout.resolve(size: CGSize, safe: EdgeInsets, division: CGRect?, occlusions: [CGRect]) -> ScreenLayout
  ```

The `book`/`tabletop` classes and the 16 pt fold gap follow the prototype's `layout()`. `phone` uses `side = min(width − 24, usableHeight × 0.52)`, where usable height is height minus the top and bottom safe insets. The glass sits 6 pt below the top inset and the panel starts 14 pt below the glass. `book` puts a 46 pt caption rect under the glass. Occlusions that intersect the panel push its top down, as `open` does today.

- [ ] **Step 1: Write the failing tests**

```swift
func testPhoneStacksGlassOverPanel() {
    let l = WaistLevelLayout.resolve(size: CGSize(width: 402, height: 874), safe: EdgeInsets(top: 62, leading: 0, bottom: 34, trailing: 0), division: nil, occlusions: [])
    XCTAssertEqual(l.screen, .phone)
    XCTAssertEqual(l.glass.width, l.glass.height)
    XCTAssertEqual(l.glass.width, 378, accuracy: 0.5)
    XCTAssertEqual(l.panel.minY, l.glass.maxY + 14, accuracy: 0.5)
}
func testBookKeepsEverythingOffTheFold() {
    let fold = CGRect(x: 437, y: 0, width: 16, height: 626)
    let l = WaistLevelLayout.resolve(size: CGSize(width: 890, height: 626), safe: EdgeInsets(), division: fold, occlusions: [])
    XCTAssertEqual(l.screen, .book)
    XCTAssertLessThanOrEqual(l.glass.maxX, fold.minX - 16 + 0.5)
    XCTAssertGreaterThanOrEqual(l.panel.minX, fold.maxX + 16 - 0.5)
    XCTAssertNotNil(l.caption)
}
func testTabletopPutsGlassAboveFold() {
    let fold = CGRect(x: 0, y: 437, width: 626, height: 16)
    let l = WaistLevelLayout.resolve(size: CGSize(width: 626, height: 890), safe: EdgeInsets(), division: fold, occlusions: [])
    XCTAssertEqual(l.screen, .tabletop)
    XCTAssertLessThanOrEqual(l.glass.maxY, fold.minY)
    XCTAssertGreaterThanOrEqual(l.panel.minY, fold.maxY)
}
func testOddDivisionFallsBackToPhone() {
    for d in [CGRect(x: 400, y: 300, width: 20, height: 20), .zero] {
        XCTAssertEqual(WaistLevelLayout.resolve(size: CGSize(width: 626, height: 890), safe: EdgeInsets(), division: d, occlusions: []).screen, .phone)
    }
}
func testOcclusionPushesPanelDown() { /* book layout, occlusion rect at top of panel, 0..40 high → panel.minY == 40 */ }
```

A division is vertical when its height ≥ 4 × its width, and horizontal when its width ≥ 4 × its height. Anything else, including `.zero`, counts as no fold.

- [ ] **Step 2: Run `WaistLevelLayoutTests`**: expect a compile failure (`resolve` is undefined).
- [ ] **Step 3: Implement `resolve`, delete `open`, and update the screen.** The screen passes `geo.safeAreaInsets`, the first `.division` frame and the `.occlusion` frames on iOS 27.1, and `nil`/`[]` below that.
- [ ] **Step 4: Run `WaistLevelLayoutTests`**: expect PASS. Then run the whole `LatitudeCamTests` suite: expect PASS.
- [ ] **Step 5: Commit**: `git commit -m "Waist Level: one layout for phone, open and tabletop"`

---

### Task 2: Model entry points for stops, end stops and abandoned winds

**Files:**
- Modify: `LatitudeCam/Sources/WaistLevelModel.swift`
- Modify: `LatitudeCam/Sources/UI/MechanismHaptics.swift`: patterns for the new events.
- Test: `LatitudeCam/Tests/WaistLevelModelTests.swift`, `LatitudeCam/Tests/MechanismHapticsTests.swift`

**Interfaces:**
- Produces:
  ```swift
  enum MechanismEvent { …existing…, endStop, windAbandoned }
  enum FocusStop: CaseIterable, Equatable { case m0_9, m1, m1_5, m2, m3, m5, m10, infinity, auto
      var label: String          // "0.9","1","1.5","2","3","5","10","∞","AF"
      var lensPosition: Double?  // nil for .auto
  }
  var WaistLevelModel.landableShutterIndices: [Int] { get }    // make the existing private func a public get
  var WaistLevelModel.landableApertureIndices: [Int] { get }
  var WaistLevelModel.focusStop: FocusStop { get }             // nearest stop to `focus`
  func WaistLevelModel.setShutter(index: Int)
  func WaistLevelModel.setAperture(index: Int)
  func WaistLevelModel.setFocus(_ stop: FocusStop)
  func WaistLevelModel.abandonWind()
  ```

Values:
- `lensPosition`, marked `// shortcut: guessed table, until lens calibration exists`: 0.9→0.0, 1→0.08, 1.5→0.3, 2→0.45, 3→0.6, 5→0.75, 10→0.88, ∞→1.0.
- `setShutter`/`setAperture` snap to the nearest landable index (ties go to the lower index). They emit what `turnShutter`/`turnAperture` emit when the value changes, and nothing when it doesn't.
- `turnShutter`/`turnAperture` with no next stop in that direction emit `.endStop`; today they return silently.
- `setFocus` emits `.afDetent` into or out of AF, `.focusEndStop` on `m0_9`, and `.focusTexture` otherwise.
- `abandonWind()` zeroes `crankAngle`, emits `.windAbandoned` only if `crankAngle` was greater than 0, and does nothing when cocked or finished.
- Haptic patterns: `.endStop` = `tap(0.8, 0.1)`; `.windAbandoned` = `tap(0.3, 0.4)`.

- [ ] **Step 1: Write the failing tests**

```swift
func testSetShutterSnapsToLandable() {   // FakeCapability(isVariable: false, longestSeconds: 1.0/30)
    m.setShutter(index: 1)               // 1 s is not landable
    XCTAssertEqual(m.shutter, .speed(denominator: 30))
}
func testSetShutterSameIndexIsSilent() { m.setShutter(index: m.shutterIndex); XCTAssertEqual(events, []) }
func testTurnPastEndEmitsEndStop() { m.turnShutter(by: -1); XCTAssertEqual(events, [.endStop]) }   // shutter starts at A (index 0)
func testSetFocusEvents() {
    m.setFocus(.m3); XCTAssertEqual(events, [.afDetent])
    m.setFocus(.m0_9); XCTAssertEqual(events.last, .focusEndStop)
    m.setFocus(.auto); XCTAssertEqual(events.last, .afDetent); XCTAssertEqual(m.focus, .auto)
}
func testFocusStopNearest() { m.setFocus(.m5); XCTAssertEqual(m.focusStop, .m5) }
func testAbandonWindResetsPartialTurn() {
    fire(m); m.turnCrank(byDegrees: 100); m.abandonWind()
    XCTAssertEqual(m.crankAngle, 0); XCTAssertEqual(events.last, .windAbandoned)
    m.turnCrank(byDegrees: 300); XCTAssertFalse(m.roll.cocked)   // progress really was discarded
}
func testAbandonWindAfterRefusalIsSilent() { m.abandonWind(); XCTAssertEqual(events, []) }    // still cocked
```

In `MechanismHapticsTests`, extend the existing every-event-has-a-pattern test. `CaseIterable` covers the new cases.

- [ ] **Step 2: Run `WaistLevelModelTests` and `MechanismHapticsTests`**: expect a compile failure.
- [ ] **Step 3: Implement.** `setFocus` writes `focus` directly (`.manual(lensPosition)` or `.auto`) and resets `afOvershoot`.
- [ ] **Step 4: Run both suites**: expect PASS.
- [ ] **Step 5: Commit**: `git commit -m "Waist Level model: set-to-stop, end stops, abandoned winds"`

---

### Task 3: Styles as data

**Files:**
- Create: `LatitudeCam/Sources/UI/Styles/CameraStyle.swift`: types, `named(_:)`, `all`.
- Create: `LatitudeCam/Sources/UI/Styles/PanelArrangement.swift`: grid and arc placement maths, pure.
- Create: `LatitudeCam/Sources/UI/Styles/CameraStyles.swift`: the ten style values.
- Modify: `LatitudeCam/Sources/UI/Theme.swift`: `Pref.cameraStyle = "settings.cameraStyle"`.
- Test: create `LatitudeCam/Tests/CameraStyleTests.swift`.

**Interfaces:**
- Produces:
  ```swift
  enum CameraStyleID: String, CaseIterable { case rollei, hood, thumbArc, drums, instrument, signal, leverSlide, lensRings, safelight, filmBox }
  enum PanelArea: String, CaseIterable { case meter, roll, focus, shut, ap, wind, rel, rew, loupe, rings }
  enum ValueControl { case knob, fixedDial, wheel, drum, slide, tab }   // rings are a style flag
  enum WindControl { case crank, lever, strip }
  enum MeterKind { case needle, ladder }
  struct PanelArrangement { let areas: [[PanelArea]]; let columns: [CGFloat]; let rows: [CGFloat]
      func frames(in size: CGSize, padding: CGFloat = 12, gap: CGFloat = 8) -> [PanelArea: CGRect] }
  enum ArcPlacement { static func frames(in size: CGSize, padding: CGFloat = 12) -> [PanelArea: CGRect] }
  struct StyleMaterials { /* body, knurl, cap, ink, muted, accent, meterFace, meterTick, needle, release, releaseSide; types are the builder's choice */ }
  struct CameraStyle: Identifiable { let id: CameraStyleID; let name: String; let line: String
      let materials: StyleMaterials; let focus: ValueControl; let shutter: ValueControl; let aperture: ValueControl
      let wind: WindControl; let meter: MeterKind; let tall: PanelArrangement?; let wide: PanelArrangement?
      let rings: Bool; let arc: Bool
      func frames(in panel: CGSize) -> [PanelArea: CGRect]   // arc, else tall when w/h ≤ 1.15, else wide; falls back to tall on SE (see test)
      static let all: [CameraStyle]; static func named(_ raw: String) -> CameraStyle }
  ```

The arrangement strings, column/row weights, names, lines and control kinds are copied from the prototype's `DESIGNS` table. Materials come from each `.tN` theme block. `ArcPlacement` follows the prototype's `des.arc` branch, after its last edit.

- [ ] **Step 1: Write the failing tests**

```swift
func testUnknownIdFallsBack() { XCTAssertEqual(CameraStyle.named("nope").id, .thumbArc); XCTAssertEqual(CameraStyle.named("").id, .thumbArc) }
func testTenStylesInOrder() { XCTAssertEqual(CameraStyle.all.map(\.id), CameraStyleID.allCases) }
func testEveryArrangementHasEachAreaOnce() {
    for s in CameraStyle.all where !s.arc {
        for a in [s.tall!, s.wide!] {
            let names = Set(a.areas.flatMap { $0 })
            let need: Set<PanelArea> = s.rings ? [.meter,.roll,.rings,.wind,.rew,.loupe] : [.meter,.roll,.focus,.shut,.ap,.wind,.rel,.rew,.loupe]
            XCTAssertEqual(names, need, "\(s.id)")
            // each area is one rectangle: its cells form a contiguous block
        }
    }
}
func testFramesStayInsideAndDontOverlap() {
    for s in CameraStyle.all { for size in [CGSize(width: 375, height: 283), CGSize(width: 402, height: 380), CGSize(width: 418, height: 582), CGSize(width: 606, height: 411)] {
        let f = s.frames(in: size)
        f.values.forEach { XCTAssertTrue(CGRect(origin: .zero, size: size).insetBy(dx: -0.5, dy: -0.5).contains($0), "\(s.id) \(size)") }
        // no two frames intersect by more than 0.5 pt
    } }
}
func testEveryStyleKeeps44ptOnSE() {
    for s in CameraStyle.all { for (area, r) in s.frames(in: CGSize(width: 375, height: 283)) where area != .meter && area != .roll {
        XCTAssertGreaterThanOrEqual(min(r.width, r.height), 44, "\(s.id).\(area)") } }
}
```

The SE panel size, 375 × 283, is `resolve` on 375 × 667 with a top inset of 20. If a style fails the 44 pt test on its wide arrangement, `frames(in:)` uses tall instead (spec §5.3). If it still fails, shrink that style's meter and roll weights. Never drop below 44.

- [ ] **Step 2: Run `CameraStyleTests`**: expect a compile failure.
- [ ] **Step 3: Implement the three files and the Pref key.**
- [ ] **Step 4: Run `CameraStyleTests`**: expect PASS.
- [ ] **Step 5: Commit**: `git commit -m "Camera styles: ten styles as data, panel arrangements"`

---

### Task 4: Value controls (knob, fixed dial, rings, wheel, drum, slide, tab)

**Files:**
- Create: `LatitudeCam/Sources/UI/Styles/ControlPhysics.swift`: pure gesture maths.
- Create: `LatitudeCam/Sources/UI/Styles/ValueControls.swift`: the SwiftUI views.
- Test: create `LatitudeCam/Tests/ControlPhysicsTests.swift`.

**Interfaces:**
- Consumes: `StyleMaterials`, `ValueControl` (Task 3); `landableShutterIndices`, `landableApertureIndices`, `setShutter/Aperture(index:)`, `setFocus(_:)`, `focusStop` (Task 2); `KnobMath.angleDelta(from:to:)` in `Sources/UI/ViewfinderControls.swift`.
- Produces:
  ```swift
  enum ControlPhysics {
      static func rubberBand(_ x: Double, lower: Double, upper: Double) -> Double   // 22% past an end
      static func landing(position: Double, velocity: Double) -> Double             // position + velocity × 0.14
      static func nearest(_ position: Double, in allowed: [Int]) -> Int?            // nil when allowed is empty
  }
  struct ValueControlView: View {
      init(kind: ValueControl, stops: [String], index: Int, allowed: [Int], name: String,
           materials: StyleMaterials, onStep: @escaping (Int) -> Void, onSet: @escaping (Int) -> Void)
  }
  struct FocusKnobView: View   // continuous: calls model.turnFocus(byDegrees:), markings at FocusStop.lensPosition × 300°, AF past ∞
  struct LensRingsView: View   // three concentric knobs sharing one index; release in the centre (takes the release view as content)
  ```

Behaviour:
- Rotating knobs and fixed dials call `onStep(±1)` per stop crossed.
- Drums, slides and tabs call `onSet(index)` with the nearest allowed index.
- Fixed dials, slides and tabs show non-allowed stops at 30% opacity. Knobs, wheels and drums hide them.
- Every control is a VoiceOver adjustable element (`accessibilityAdjustableAction`) whose value is the stop label.
- Reduce Motion (`@Environment(\.accessibilityReduceMotion)`): no inertia, and fades instead of springs.
- Sizes are the prototype CSS percentages of the cell.

- [ ] **Step 1: Write the failing tests**

```swift
func testRubberBand() { XCTAssertEqual(ControlPhysics.rubberBand(-10, lower: 0, upper: 8), -2.2, accuracy: 1e-9); XCTAssertEqual(ControlPhysics.rubberBand(4, lower: 0, upper: 8), 4) }
func testLanding() { XCTAssertEqual(ControlPhysics.landing(position: 2, velocity: 10), 3.4, accuracy: 1e-9) }
func testNearestSkipsRefused() { XCTAssertEqual(ControlPhysics.nearest(3.4, in: [0, 1, 6, 7]), 1); XCTAssertNil(ControlPhysics.nearest(2, in: [])) }
```

- [ ] **Step 2: Run `ControlPhysicsTests`**: expect a compile failure.
- [ ] **Step 3: Implement `ControlPhysics` and the views.** The views have no unit tests; they are checked visually in Task 6.
- [ ] **Step 4: Run `ControlPhysicsTests`**: expect PASS. The app target must build.
- [ ] **Step 5: Commit**: `git commit -m "Camera styles: value controls"`

---

### Task 5: Mechanism controls (crank, lever, strip, release, meter, counter, loupe, rewind)

**Files:**
- Create: `LatitudeCam/Sources/UI/Styles/MechanismControls.swift`
- Modify: `LatitudeCam/Sources/UI/WaistLevelScreen.swift`: `GroundGlass` gains the fire flash and an optional desaturation (for Safelight).
- Test: `LatitudeCam/Tests/ControlPhysicsTests.swift`: add the lever maths.

**Interfaces:**
- Consumes: `turnCrank`, `abandonWind`, `turnRewind`, `endRewind`, `pressDown`, `release(capture:)`, `cancelRelease`, `setLoupe`, `halfPressed`, `roll` (model); `ExposureReadout.meterStops` for the meter.
- Produces:
  ```swift
  static func ControlPhysics.leverDegrees(throwFraction: Double) -> Double   // clamp(0…1) × 360
  struct WindControlView: View { init(kind: WindControl, model: WaistLevelModel, materials: StyleMaterials) }
  struct ReleaseView: View { init(model: WaistLevelModel, capture: @escaping () -> Bool, label: String?, materials: StyleMaterials, bar: Bool) }
  struct MeterView: View { init(kind: MeterKind, readout: ExposureReadout, frozen: Bool, materials: StyleMaterials) }
  struct FrameCounterView: View { init(roll: Roll, cocked: Bool, stamp: Bool, materials: StyleMaterials) }
  struct LoupeButtonView: View; struct RewindKnobView: View
  ```

Behaviour:
- **Crank:** sends the delta angle to `turnCrank`. Its progress ring reads `crankAngle / 360`. When the model refuses the turn (cocked or finished), it wiggles ±7°.
- **Lever and strip:** send `leverDegrees(new) − leverDegrees(old)` to `turnCrank` while dragging. On release, if the roll didn't become cocked during the gesture, they call `abandonWind()`. Then they spring home.
- **Release:** a touch down calls `pressDown()`. Lifting inside the bounds (10 pt slop) calls `release(capture:)`. Lifting outside, or a cancelled touch, calls `cancelRelease()`. It shows two-stage travel, shakes on `.shutterLocked`, and its ring is lit when `roll.cocked && !roll.isFinished`.
- **VoiceOver:** the crank and lever get a "Wind on" custom action that calls `turnCrank(byDegrees: 360)`. The release gets "Half press" and "Fire" custom actions. Rewind gets a "Rewind" action that calls `turnRewind(byDegrees: 720)`.
- **Meter:** the needle is damped (stiffness 90, damping 9, as in the prototype loop) and frozen while `halfPressed`. The ladder lights the LED of the rounded stop.
- **Fire flash:** the glass blacks out over 0.3 s on every `.shutterFire` (keyframes 0, 15%, 55%, 100%: opacity 0, 1, 1, 0).

- [ ] **Step 1: Write the failing test**: `XCTAssertEqual(ControlPhysics.leverDegrees(throwFraction: 1.4), 360); XCTAssertEqual(ControlPhysics.leverDegrees(throwFraction: 0.25), 90)`
- [ ] **Step 2: Run it**: expect a compile failure.
- [ ] **Step 3: Implement.**
- [ ] **Step 4: Run `ControlPhysicsTests` and `WaistLevelModelTests`**: expect PASS. The app target must build.
- [ ] **Step 5: Commit**: `git commit -m "Camera styles: crank, lever, strip, release, meter, counter"`

---

### Task 6: Style panel in the Waist Level screen, Thumb Arc first

**Files:**
- Create: `LatitudeCam/Sources/UI/Styles/StylePanel.swift`
- Modify: `LatitudeCam/Sources/UI/WaistLevelScreen.swift`:
  - `WaistLevelDeck` reads `@AppStorage(Pref.cameraStyle)` and draws `StylePanel` in the panel rect.
  - On `.book`, the caption shows stock, ready state and frame count.
  - Delete `ControlPanel` and the old private controls (`MeterWindow`, `MetalDisc`, `RotaryKnob`, `ThumbWheel`, `ReleaseButton`, `HoldButton`). Keep the settings gear in the panel's top-trailing corner.
- Modify: `LatitudeCam/Sources/UI/Theme.swift` (around 1381): the `LAT_STYLE` env var writes `Pref.cameraStyle` at launch, next to `LAT_SCREEN`.
- Modify: `LatitudeCam/Sources/WaistLevelModel.swift`: add `interruptGestures()`.
- Test: `LatitudeCam/Tests/WaistLevelModelTests.swift`

**Interfaces:**
- Consumes: Tasks 1–5.
- Produces:
  - `struct StylePanel: View { init(style: CameraStyle, model: WaistLevelModel, readout: ExposureReadout, size: CGSize, interactive: Bool, capture: @escaping () -> Bool) }`. With `interactive: false` it disables hit testing (for previews).
  - `func WaistLevelModel.interruptGestures()`, which calls `cancelRelease()`, `abandonWind()`, `endRewind()` and `setLoupe(false)`. The scene-phase handler and the style switch both call it.

- [ ] **Step 1: Write the failing test**

```swift
func testStyleSwitchCancelsGestures() {
    let m = model(); fire(m); m.turnCrank(byDegrees: 100); m.pressDown()
    m.interruptGestures()
    XCTAssertFalse(m.halfPressed); XCTAssertEqual(m.crankAngle, 0); XCTAssertFalse(m.loupe)
    XCTAssertEqual(m.roll.shot, 1)            // nothing fired
}
```

- [ ] **Step 2: Run it**: expect a compile failure.
- [ ] **Step 3: Implement**, wiring the controls into `StylePanel` per style. Leave the style-specific extras for Task 7.
- [ ] **Step 4: Run the whole `LatitudeCamTests` suite**: expect PASS.
- [ ] **Step 5: Visual check.** Build for the Duo simulator and launch with `SIMCTL_CHILD_LAT_SCREEN=waistlevel SIMCTL_CHILD_LAT_STYLE=thumbArc`. Screenshot to `design/screens/styles/thumbArc-duo.png`. Compare with the prototype at `http://localhost:8765/controls-10.html?d=3&v=outer`: same arrangement, nothing clipped, nothing over the glass.
- [ ] **Step 6: Commit**: `git commit -m "Waist Level: camera styles drive the control panel; Thumb Arc default"`

---

### Task 7: Style-specific touches

**Files:**
- Modify: `LatitudeCam/Sources/UI/Styles/StylePanel.swift`, `LatitudeCam/Sources/UI/WaistLevelScreen.swift` (glass decorations)
- No new tests: these are visual. Check each one in the simulator with `LAT_STYLE`.

The prototype's CSS for each touch is the reference:
- **Hood:** four trapezoid leaves around the glass, 7% of the glass side deep, unfolding 1.1 s with staggered 0.07 s delays (`.leaf`). Under Reduce Motion they fade in.
- **Signal:**
  - encoder colours: focus `#FF4F12`/`#C43A08`, shutter `#2F5BFF`/`#1C3BB8`, aperture `#12A150`/`#0B6E36`
  - the readout chips in the glass use the same colours
  - the release is the full-width black "SHOOT" bar
- **Safelight:**
  - line-only knobs with a 0.7° tick every 10°
  - LED ladder meter
  - the release pulses (1.8 s) while ready, with no pulse under Reduce Motion
  - the glass is desaturated to 0.2
- **Film Box:**
  - paper focus disc
  - pull tabs
  - pull strip
  - stamp counter: rotated −3°, animating from 1.6× scale on each change
  - the release reads "PRESS"
- **Lens Rings:** three rings at 100%, 74% and 51%, one red index, and the release in the centre at 30%.
- **Rollei Body:** a chrome strip along the panel's top edge, and the chrome release with a red dot.

- [ ] **Step 1: Implement each touch.**
- [ ] **Step 2: Screenshot every style.** Use `LAT_STYLE=<id>` on the Duo simulator and the iPhone 17e simulator `3107EC1C-D521-4E81-AB8A-5C3CD42A9E0A` (390 pt wide, the smallest available). Save to `design/screens/styles/<id>-duo.png` and `<id>-17e.png`. Fix anything clipped or overlapping.
- [ ] **Step 3: Run the whole suite**: expect PASS.
- [ ] **Step 4: Commit**: `git commit -m "Camera styles: hood, signal, safelight, film box, lens rings touches"`

---

### Task 8: Camera style picker in Settings

**Files:**
- Create: `LatitudeCam/Sources/UI/Styles/CameraStylePicker.swift`
- Modify: `LatitudeCam/Sources/UI/ReviewSettingsScreens.swift:311-316`: add a "Camera style" row under Controls in the Viewfinder group. Its detail is the current style name, and it pushes the picker.
- Test: `LatitudeCam/Tests/SettingsTests.swift`

**Interfaces:**
- Consumes: `CameraStyle.all`, `StylePanel(interactive: false)`.
- Produces: `struct CameraStylePicker: View`. It's a list of the ten styles in order. Each row has a 120 × 160 pt live preview, the name, the one-line description, and a checkmark on the current style. Tapping a row writes `Pref.cameraStyle`, plays `Haptics.detent()`, and dismisses.

Previews use one shared `WaistLevelModel(rolls: RollStore(defaults: UserDefaults(suiteName: "style-preview")!))` and a fresh `ExposureReadout()`, so a preview never touches the real roll.

- [ ] **Step 1: Write the failing tests**

```swift
func testCameraStyleDefaultsToThumbArc() {
    let d = UserDefaults(suiteName: "SettingsTests.style")!; d.removePersistentDomain(forName: "SettingsTests.style")
    XCTAssertEqual(CameraStyle.named(d.string(forKey: Pref.cameraStyle) ?? "").id, .thumbArc)
}
func testPreviewModelDoesNotTouchRealRoll() { /* create the picker's preview model and fire it; a RollStore on a separate test suite is unchanged */ }
```

- [ ] **Step 2: Run `SettingsTests`**: expect a compile failure.
- [ ] **Step 3: Implement.**
- [ ] **Step 4: Run `SettingsTests`**: expect PASS. Then run the whole suite.
- [ ] **Step 5: Commit**: `git commit -m "Settings: camera style picker with live previews"`

---

### Task 9: Device check with the owner

**Files:** none, unless the hinge check changes code.

- [ ] **Step 1: Build, install and launch on the Duo.**
  ```bash
  xcodebuild build -scheme LatitudeCam -configuration Debug -destination "id=00008160-00045D1021C00036" -derivedDataPath build/device
  xcrun devicectl device install app --device 00008160-00045D1021C00036 build/device/Build/Products/Debug-iphoneos/LatitudeCam.app
  xcrun devicectl device process launch --console --device 00008160-00045D1021C00036 com.latitude.cam
  ```
- [ ] **Step 2: Hinge check.** Ask the owner to fold the Duo open, then into tabletop, while the console prints the `hinge` log lines from Task 1. Record in the ledger whether a horizontal `.division` was ever reported.
  - If it was never reported, add a one-line comment on the tabletop branch: `// shortcut: Duo reports no horizontal fold as of 27.1; tabletop unreachable until it does`. Tell the owner tabletop falls back to the phone layout.
- [ ] **Step 3: The owner tries every style** folded, open and tabletop, and judges the haptic feel. Record what they say. Tuning is a follow-up, not part of this plan.

---

## Self-review notes

- Spec coverage:
  - §2 goals → Tasks 3, 6, 8
  - §5 layout → Tasks 1 and 3
  - §6 controls → Tasks 4 and 5
  - §6.1 model → Task 2
  - §6.3 haptics → Task 2
  - §7 touches → Task 7
  - §8 settings → Task 8
  - §9 accessibility → Tasks 4 and 5
  - §10 verification → Tasks 7 and 9
- The spec's extra events for "drum tick" and "strip sprocket" aren't needed. Drums call `setShutter`/`setAperture`, which emit `.wheelDetent` per stop, and the strip winds through `turnCrank`, which emits `.ratchet`. Only `.endStop` and `.windAbandoned` are added.
- The spec asked for the hinge check first. It's in Task 9 because it needs the owner and the phone. Task 1 already handles both outcomes, so nothing earlier depends on the result.
