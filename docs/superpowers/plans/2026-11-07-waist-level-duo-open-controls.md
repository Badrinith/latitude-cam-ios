# Waist Level — iPhone Duo Unfolded: Right-Panel Controls

**Owner request (7 Nov 2026):** "Build the controls for iPhone Duo in unfolded state. Follow the right
panel strategy for having controls."

**Spec:** `docs/superpowers/specs/2026-11-07-waist-level-design.md`, sections 6.2, 6.3, 6.5 ("Duo, open
flat") and 7. **Builds on:** Phase 1, committed on `design/waist-level`:

- `Roll` and `RollStore`
- `FilmPreset.boxISO` and `.balance`
- `ShutterStop`, `ApertureCapability`, `ApertureWheel`, `ExposureRequest` and `ExposureResolver`
- `DeviceApertureCapability`
- `RenderSettings.exposureRequest` and `.lockDaylightWhiteBalance`
- `CameraManager.readout` (`ExposureReadout`, `MatchMeter`)

This pulls the Duo-open part of roadmap phases 2 and 3 forward. The Shelf, the other postures and
the Metal relief (phase 4) are **not** in scope.

## What the owner sees

- **Left:** the square ground glass, filling the full height of the inner screen. It is mirrored left
  to right, with a faint 3×3 grid and a soft corner falloff.
- **Right:** every control, in one panel that sits entirely to the right of the crease.

From top to bottom, the panel holds:

1. **The meter window.**
   - The stock name and frame counter, for example `HARBOUR 400 · 07/12`.
   - The actual shutter speed and aperture. A simulated aperture shows as a hollow `ƒ` plus `SIM`.
   - A match needle running from −3 to +3 stops, from `readout.meterStops`.
2. **Two thumbwheels side by side:** SHUTTER (with an **A** stop) and APERTURE. Both are dragged
   vertically.
3. **The focus knob and the wind crank**, side by side. Both are rotary.
4. **The release**, large and centred.
   - LOUPE (hold) sits beside it.
   - REWIND, a small rotary knob, sits below.

The controls get real depth from SwiftUI alone:

- gradients, an inner bevel and a drop shadow
- knurling drawn as lines
- engraved numerals with white fill, and red for **A** and ∞

The palette is the existing `Ink` / `Tone` / `Accent.amber` tokens, with amber for indexes only.
Phase 4 replaces this rendering with Metal relief, so don't build shaders here.

## Files

| File | Responsibility |
|---|---|
| Create `Sources/UI/WaistLevelLayout.swift` | Pure geometry for the open layout. No SwiftUI views. |
| Create `Sources/WaistLevelModel.swift` | `@MainActor` state machine: roll, wheels, focus, crank, rewind, release, loupe. Emits `MechanismEvent`s and builds `RenderSettings`. |
| Create `Sources/UI/MechanismHaptics.swift` | Core Haptics player: one pattern per `MechanismEvent`, scaled by the existing `Haptics.Strength` preference. |
| Create `Sources/UI/WaistLevelScreen.swift` | The views: `GroundGlass`, `MeterWindow`, `ThumbWheel`, `RotaryKnob`, `ReleaseButton`, and the screen that lays them out with `WaistLevelLayout`. |
| Modify `Sources/ExposureReadout.swift` | Add `@Published private(set) var capability: DeviceApertureCapability?`, set by `CameraManager.attachReadout` on main. That way the UI learns the active format without touching `videoDevice` off its queue. |
| Modify `Sources/CameraManager.swift` | In `attachReadout(to:)`, publish `DeviceApertureCapability(format: device.activeFormat)` to the readout on main. |
| Modify `Sources/UI/Theme.swift` | Add `Screen.waistLevel`, the `LAT_SCREEN` route `"waistlevel"`, and `AppState.waistLevel: WaistLevelModel?`. In `syncCamera()`, after `s` is built: `if let w = waistLevel { s = w.renderSettings(base: s) }`. |
| Modify `Sources/LatitudeCamApp.swift` | Add `case .waistLevel: WaistLevelScreen()`. In `.viewfinder`, show `WaistLevelScreen()` when `Pref.viewfinderControls == "Waist Level"`. |
| Modify the Settings controls picker (`ReviewSettingsScreens.swift`) | Add a **"Waist Level"** option to Settings → Viewfinder → Controls. This is the temporary way in for testing on the owner's Duo, until phase 6 replaces the launch flow. |
| Tests | `WaistLevelLayoutTests`, `WaistLevelModelTests` and `MechanismHapticsTests`. Each new file needs its four pbxproj entries. |

## Decisions (exact)

**Layout: `WaistLevelLayout.open(size:creaseX:occlusions:) -> (frame: CGRect, panel: CGRect, panelContentTop: CGFloat)`**

- `minPanelWidth = 240`.
- `frame`:
  - It is a square with side `min(size.height, size.width - minPanelWidth)`.
  - Its x is 0 and it is centred vertically.
  - It may cross the crease.
- `panel`:
  - It starts at `max(frame.maxX, creaseX)`, where `creaseX` defaults to `size.width / 2`, and runs to
    `size.width`, at full height.
  - It must never cross the crease.
  - If `size.width - creaseX < minPanelWidth`, the frame shrinks so the panel still gets
    `minPanelWidth` past the crease.
- `panelContentTop` is the largest `maxY` among `occlusions` that intersect `panel`, or 0. This is
  the inner front camera, which sits under the display.
- The screen feeds in:
  - `creaseX` from `reservedRegions(kind: .division)`, when present. When flat it may be absent, so
    the default applies.
  - `occlusions` from `reservedRegions(kind: .occlusion)`.
  - Both are verified in the iOS 27.2 SDK. Gate them with `#available(iOS 27.0, *)`.

**Model: `WaistLevelModel`**

- **Roll.**
  - It owns a `RollStore`. With no roll loaded, it loads `Roll(stock: neutral)`, with this comment:
    `// shortcut: auto-loads Neutral×12 until the Shelf exists (roadmap phase 2)`.
- **Shutter wheel.**
  - It is an index into `ShutterStop.ladder`, defaulting to 0 (**A**).
  - Every move lands only on `ExposureResolver.landableShutterStops(...)`.
- **Aperture wheel.**
  - It uses `ExposureResolver.wheel(for: capability)`, and moves only through
    `landableApertureIndices`.
  - The default is index 0 when the wheel is real, and f/16 (no blur) when it is simulated.
  - The `capability` comes from `readout.capability`. Until the first camera report it is a fixed fake
    with no stops, which gives the SIM wheel.
- **Focus.**
  - `enum FocusSetting { case auto; case manual(Double) }`, where 0 is the near limit and 1 is ∞.
  - The default is `.auto`.
  - Knob travel is 300° from near to ∞. Turning 20° past ∞ snaps to `.auto`, with an `afDetent`
    event. Turning back out of AF goes to `.manual(1)`.
- **Crank.**
  - Only clockwise movement counts.
  - It sends a `ratchet` every 30°.
  - At 360° it calls `Roll.wind()`, which sends `crankStop` on success.
  - It is inert when cocked or when the roll is finished.
- **Rewind.**
  - It takes 720° of rotation to call `RollStore.rewind()`, then sends `rewindDone`.
  - It sends `rewindDrag` every 45°.
  - After a rewind, a new Neutral roll is loaded, with the same `shortcut:` comment as above.
- **Release.**
  - Touch-down is a half-press: `halfPress` event. It locks AF (when the knob is on AF) and AE (when
    the shutter wheel is on A).
  - Lifting the finger inside the button is the full press:
    - When cocked, it sends `shutterFire`, then calls `Roll.fire()`. The screen then calls
      `app.capture()`.
    - When not cocked, it sends `shutterLocked` and does nothing else.
  - Lifting the finger outside the button cancels and unlocks.
  - The AE lock is a request with the current `readout`-reported duration made explicit. The lock is
    never the legacy `metering = "LOCK"`.
- **`renderSettings(base:) -> RenderSettings`** sets:
  - `filmID = roll.stockID` and `iso = roll.iso`
  - `exposureRequest = ExposureResolver.request(...)`. Leave the previous request in place when this
    returns nil.
  - `lockDaylightWhiteBalance = true`
  - `kelvin = Double(roll.stock.balance.renderKelvin)`
  - `autoFocus` and `lensPosition` from `FocusSetting`
  - For the SIM wheel: `aperture = stop` and `portrait = stop < 16`
- **Events.**
  - `enum MechanismEvent: CaseIterable { case ratchet, crankStop, focusTexture, focusEndStop, afDetent, wheelDetent, wheelAutoDetent, halfPress, shutterFire, shutterLocked, loupeOn, loupeOff, rewindDrag, rewindDone }`
  - They are published through `let events = PassthroughSubject<MechanismEvent, Never>()`.
  - An event fires **only when a value actually changes**. This is the rule from
    `HapticsAndDetentTests`.

**Haptics: `MechanismHaptics`**

- One `CHHapticEngine`, started lazily, and a no-op when `!CHHapticEngine.capabilitiesForHardware().supportsHaptics`.
- Every intensity is multiplied by `Haptics.Strength.level`.

| Event | Pattern (intensity / sharpness) |
|---|---|
| `ratchet` | one transient, 0.55 / 0.85 |
| `crankStop` | a transient at 1.0 / 0.3, plus a continuous at 0.4 / 0.1 lasting 60 ms |
| `focusTexture` | a transient at 0.18 / 0.15, sent every 6° of focus travel |
| `focusEndStop` | a transient at 0.7 / 0.2 |
| `afDetent` | a transient at 0.9 / 0.6 |
| `wheelDetent` | a transient at 0.7 / 0.95 |
| `wheelAutoDetent` | two transients at 0.5 / 0.7, 40 ms apart |
| `halfPress` | a transient at 0.4 / 0.3 |
| `shutterFire` | a transient at 0.9 / 1.0, then a transient at 0.6 / 0.8 at +55 ms (the "tick-tock") |
| `shutterLocked` | a transient at 1.0 / 0.0 (a dull thud) |
| `loupeOn` / `loupeOff` | a transient at 0.25 / 0.6 |
| `rewindDrag` | a transient at 0.2 / 0.1 |
| `rewindDone` | a transient at 0.8 / 0.7 |

**Screen: `WaistLevelScreen`**

- On appear:
  - Create `AppState.waistLevel`.
  - Set `Pref.aspect` to `"1:1"`, so saved photos are square. Restore the previous value on disappear,
    with the comment `// shortcut: borrows the aspect pref until capture takes a per-screen aspect (roadmap phase 6)`.
- On disappear: set `waistLevel` back to nil.
- Call `syncCamera()` after every model change.
- **The ground glass** is the existing `CameraPreview`, with `.scaleEffect(x: -1)` applied **only to
  the preview** (mirroring honours a `Pref` key, `"settings.mirrorGroundGlass"`, default `true`).
  - Saved photos are never mirrored, because capture doesn't go through the view.
- **The loupe** shows the centre of the preview at 2.5×, in a 140 pt circle, while LOUPE is held.
- **Observation (constraint 1 in `HANDOVER.md`).** Only `CameraPreview` and `MeterWindow` observe fast
  publishers:
  - `CameraPreview` observes `frames`.
  - `MeterWindow` observes `readout`.
  - Control views observe only the model.
- **Rotary gestures** use `KnobMath.angleDelta(from:to:)`, from the existing
  `ViewfinderControls.swift`. Don't re-implement it.

## Tests (pure; simulator)

**`WaistLevelLayoutTests`**

- `testFrameFillsHeightAndPanelStaysPastCrease`:
  - Size 890×626 gives a frame side of 626 at x = 0.
  - `panel.minX >= 445`, `panel.width >= 240`, and `frame.maxX <= panel.minX`.
- `testNarrowScreenShrinksFrameNotPanel`:
  - Size 700×626 gives a panel width of at least 240 starting at x ≥ 350.
  - The frame side is ≤ 460.
- `testOcclusionInPanelPushesContentDown`:
  - An occlusion at (800, 0, 40, 40) gives `panelContentTop == 40`.
  - An occlusion inside the frame gives 0.

**`WaistLevelModelTests`** (with a fake `ApertureCapability`)

- `testReleaseIsDeadUntilWound`: fire, then press again. The second press gives
  `[.halfPress, .shutterLocked]`, and `shot` stays 1.
- `testCrankWindsOnlyAfterAFullClockwiseTurn`:
  - 330° gives 11 `ratchet` events and not cocked.
  - +30° gives `crankStop` and cocked.
  - −90° first gives nothing.
- `testWheelOnAutoMeansAperturePriority`: the request has `duration == nil` and the chosen aperture.
- `testSimulatedApertureNeverReachesDevice`:
  - A fixed capability gives `lensAperture == nil`.
  - At f/2.8, `renderSettings` has `portrait == true` and `aperture == 2.8`.
  - At f/16, `portrait == false`.
- `testFocusPastInfinitySnapsToAF`: from `.manual(1)`, +20° gives `.auto` plus an `afDetent`. A
  further turn emits nothing.
- `testRenderSettingsCarryTheRoll`:
  - A Ledger push 0 roll gives `iso == 500`, `kelvin == 3200`, `lockDaylightWhiteBalance` and
    `filmID == "ledger"`.
- `testNoRollLoadsNeutral`.
- `testRewindNeedsTwoTurns`:
  - 700° does not rewind.
  - 720° gives `rewindDone`, the roll in history, and a new roll loaded.

**`MechanismHapticsTests`**

- `testEveryEventHasAPattern`: for every `MechanismEvent.allCases`, building the `CHHapticPattern`
  doesn't throw.

## Verify

1. Run the tests above and the full suite on the iPhone Duo simulator
   (`9A7E1FBC-82AC-44B1-A123-160B209203FD`).
2. Check the simulator's open state.
   - Set Settings → Controls to Waist Level, or launch with `SIMCTL_CHILD_LAT_SCREEN=waistlevel`.
   - Put the simulator in the unfolded posture: `xcrun simctl help` or Device Hub, whichever the
     installed tools offer.
   - Take a screenshot (`xcrun simctl io <udid> screenshot <path>`) and save it as
     `design/screens/duo-open-waist-level.png`.
   - The camera is black in the simulator. The controls must be visible, unclipped, and right of the
     crease.
3. Build, install and launch on the owner's physical Duo (`00008160-00045D1021C00036`), using the
   `HANDOVER.md` Quick Start device commands. The feel and the look are judged by the owner.
4. Commit in coherent steps: layout, model and haptics, then screen and wiring.
