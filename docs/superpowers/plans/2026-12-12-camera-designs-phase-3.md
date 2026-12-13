# Camera designs phase 3 (no stretch, Edge out, Wellglass in) Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development. Steps use checkbox (`- [ ]`) syntax.

**Goal:** No design ever stretches the live picture; Edge & Island and its Camera Control set are removed; Wellglass is added.

**Architecture:** Same seam as phases 1–2 (`CameraDeck`, `Latitude2/App/Designs/<Name>/`, layout maths as tested plain functions).

**Tech Stack:** Swift 6, SwiftUI, iOS 26, XcodeGen (`xcodegen generate` in `Latitude2/` after adding or removing files), XCTest.

**Spec:** `docs/superpowers/specs/2026-12-11-camera-designs-design.md`, section "Phase 3". Wellglass board: section "Wellglass" in
`.superpowers/sdd/2026-12-12-camera-designs-phase-2/radical-6-10.html`.

## Global Constraints

- Phase-2 Global Constraints all still hold (upright only; film through `deck.stepFilm`/`openFilmSheet`; lens-path shooting;
  exposure only through `ControlsModel`; ≥ 44 pt targets inside the safe area, none over the picture's centre, tested at 375/393/
  402/440 pt both hands; VoiceOver paths; Dynamic Type, Reduce Motion, haptics setting; `Leaf { }`; no repeating timers).
- The live picture is shown at the frame's own aspect, never stretched and never cropped, in every design and on every lens
  (front included). Classic is unchanged.
- No changes to capture, exposure, film or roll logic. The saved photo is never mirrored.

## Review Focus

1. Front camera in every design: no stretch (the DEBUG log "viewfinder stretched" never fires).
2. Switching lens front↔back and rotating while a design is up: the picture re-fits, no stretch frame flashes for long.
3. A stored design of "edge" after the update: reads back as Classic; no crash.
4. Wellglass mirror: the picture mirrors, focus taps land where the finger is on the mirrored picture, the saved photo doesn't.
5. Wellglass edge wheels against the system's edge gestures: drags start inside the safe area.

---

### Task 1: The picture is never stretched

**Files:** `Latitude2/App/Screen/CameraScreen.swift` (`deckScreen`, where `CameraDeck.picture` is built), `Latitude2/App/Viewfinder/`
as needed; test in `Latitude2/Tests/`.

- [ ] Reproduce first: in the simulator, for each design (Pop, Loaded, Sheet, Edge, Strata) on the back and the front camera, read
  the DEBUG "viewfinder stretched" log and screenshot. Record which stretch and why (the frame's real size vs the view's size).
- [ ] Write a failing test for a pure function giving the picture's rect inside a design's rect for a frame size (aspect fit,
  centred), including a 3:4 frame in a 2:3 rect, a full-screen rect, and a 4:3 (wide) frame.
- [ ] Make `deck.picture` fit the frame's real aspect inside whatever rect a design places it in, once, at the seam, so every
  design gets it. The focus overlay must map to the fitted picture, not the outer rect.
- [ ] Verify: full suite; the stretch log silent for every design on both cameras; screenshots.
- [ ] Commit `Designs show the picture at its own shape`.

### Task 2: Remove Edge & Island

**Files:** delete `Latitude2/App/Designs/Edge/`, `Latitude2/Tests/EdgeLayoutTests.swift`; remove the Camera Control set
(`buttonSet`, the `set:` parameter, `FilmSettle`, the set path in `CameraFeed`, `CameraControlSetTests`, `FilmSettleTests`); update
`CameraDesign`, `CameraDeck`, `SettingsScreen` thumbnail, `SettingsScreenTests`, `CameraDeckTests`, the camera screen call site.

- [ ] Remove; keep `ControlsModel.meterStops` only if Wellglass will use it (it will: the needle), and move Edge's pure
  `needle(...)` function and its test somewhere shared (e.g. `Designs/DesignNeedle.swift`) for Wellglass.
- [ ] Test: a stored "edge" reads back as Classic (extend the existing Bare read-back test).
- [ ] The single-picker Camera Control path is byte-for-byte as before phase 2 (diff `CameraFeed.swift` against `78e8265`).
- [ ] Full suite; commit `Remove Edge & Island and its Camera Control set`.

### Task 3: Wellglass

**Files:** create `Latitude2/App/Designs/Wellglass/WellglassLayout.swift`, `WellglassScreen.swift`,
`Latitude2/Tests/WellglassLayoutTests.swift`; register in `CameraDesign` (`.wellglass`, title "Wellglass", line "A waist-level
finder: look down into the hood.", hint gesture sentence names "wheel", e.g. " Roll the wheels at the edges to focus and set the
light; tap MIRROR to turn the picture round."), `CameraDeck`, `SettingsScreen` thumbnail, `SettingsScreenTests`, `CameraDeckTests`.

- [ ] Layout tests first (four widths × two hands): hood rect holds the picture at the frame's aspect (Task 1's fit); two edge
  wheels ≥ 44 pt wide, inside the safe area, vertically centred on the hood, the left one on the left edge for both hands (focus is
  left on a real finder; mirroring hands swaps only the shutter/turret row); ruby window, prints, turret, shutter, mirror toggle,
  settings all ≥ 44 pt, none over the picture's centre.
- [ ] Screen: dark body, hood around the picture (top flaps drawn as a bevel; no 3D), the picture horizontally mirrored when
  mirror is on (`Preferences`-stored, default on, always off under Reduce Motion) with focus taps mapped through the mirror;
  match-needle meter (the shared needle function); ruby window with the frame number (tap → `openFilmSheet`); lens turret (tap
  steps lens, VoiceOver adjustable); prints stack (tap → gallery); shutter on the lens path; Pro toggle; left wheel: focus in Pro
  (`light(.focus)` + step), "AF" label and no-op in auto; right wheel: EV bias in auto, the lit key in Pro (a key picker above it in
  Pro). Wheels: vertical drag, one stop per ~16 pt, measured in a stable coordinate space, soft haptics through the model's feels;
  VoiceOver adjustable.
- [ ] Full suite; screenshots at rest, mirror off, Pro with a key on the right wheel; commit `Wellglass: a waist-level finder`.
