# Camera designs phase 2 (Sheet, Edge & Island, Strata) Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Add three more camera designs the owner can pick in Settings: Sheet, Edge & Island (with its own Camera Control set) and a flat Strata.

**Architecture:** Each design is a SwiftUI view in `Latitude2/App/Designs/<Name>/` drawn from the one `CameraDeck` value, exactly as Pop and Loaded are (read `Pop/PopScreen.swift`, `Pop/PopLayout.swift`, `Latitude2/Tests/PopLayoutTests.swift` first: they are the pattern). Layout maths are plain functions with unit tests; the screen only maps gestures onto `ControlsModel` / `CameraDeck` calls. The only camera change is a multi-picker Camera Control set used while Edge & Island is shown.

**Tech Stack:** Swift 6, SwiftUI, iOS 26, AVFoundation (`AVCaptureIndexPicker`, `AVCaptureSlider`), XcodeGen (run `xcodegen generate` in `Latitude2/` after adding files), XCTest.

**Spec:** `docs/superpowers/specs/2026-12-11-camera-designs-design.md`, section "Phase 2". Boards: `.superpowers/sdd/2026-12-12-camera-designs-phase-2/radical-1-5.html`, sections `id="a3"` (Edge & Island), `id="a4"` (Sheet), `id="a5"` (Strata).

## Global Constraints

- New designs show only upright (`CameraDesign.shown`): wide, fold or hinge shows Classic. Do not change that function.
- Film names come from `FilmStock.all`; film steps go through `deck.stepFilm` / `deck.openFilmSheet` (Classic's refusals apply).
- Shooting uses the lens path: touch down `controls.lensRested()`, lift inside `controls.lensLifted(fired: true)`, drag off `lensLifted(fired: false)`. Reuse `DesignShutter` if it fits.
- Exposure only through `ControlsModel` (`nudgeBias`, `light`, `step`, `select(index:)`, `resetToAutomatic`). In auto the design's exposure control sets EV bias (±3 EV, 1/3 steps); in Pro it sets the lit key.
- Every control ≥ 44 pt, inside the safe area, none over the picture's centre; tested on 375, 393, 402 and 440 pt wide phones, both hands (left mirrors right).
- VoiceOver: every gesture has a button or adjustable action. Honour Dynamic Type, Reduce Motion and the haptics setting (all feels go through the controls model / `ControlHaptics`).
- Each design wraps parts that read the exposure readings in `Leaf { }` so a reading redraws only that part; no repeating timers.
- Registering a design: add the case to `CameraDesign` (title, `line`, `hint` = line + one gesture sentence, `offered`), `CameraDeck.view(for:)`, and the picker thumbnail in `SettingsScreen.swift` (see `case .pop: pop` near line 704). `SettingsScreenTests` checks each hint starts with its line and names the design's gesture word: extend that test's table.
- No new dependencies. No changes to capture, exposure, film or roll logic except Task 2's Camera Control set.
- Commits: short imperative subject, no attribution lines.

## Review Focus

1. A shot fired from the design's shutter while the camera refuses (not ready, mid-capture): the refusal word shows, no shot is lost or doubled.
2. Changing film mid-roll from the design: Classic's refusal or new-roll rule applies, never a silent mid-roll stock change.
3. Pro toggled off while a design's ruler/reading for a Pro key is open: the design falls back to EV without a stale key.
4. Left hand: every control mirrors and stays reachable; nothing lands under the Dynamic Island cutout except Edge & Island's own island.
5. Switching design while the Camera Control set (Task 2) is installed: leaving Edge & Island restores the single picker; nothing stays behind.

---

### Task 1: Sheet

**Files:**
- Create: `Latitude2/App/Designs/Sheet/SheetLayout.swift`, `Latitude2/App/Designs/Sheet/SheetScreen.swift`
- Modify: `Latitude2/App/Designs/CameraDesign.swift`, `Latitude2/App/Designs/CameraDeck.swift`, `Latitude2/App/Library/SettingsScreen.swift` (thumbnail), `Latitude2/Tests/SettingsScreenTests.swift` (hint table)
- Test: `Latitude2/Tests/SheetLayoutTests.swift`

**Interfaces:**
- Produces: `CameraDesign.sheet` (title "Sheet", line "The roll is the camera: the next empty frame is the shutter.", hint gesture sentence names "ruler", e.g. " Touch a setting under the frame to turn the strip into its ruler."); `SheetLayout.resolve(size:safe:hand:rulerOpen:) -> SheetLayout` with rects `picture` (2:3), `strip`, `shutter` (the empty frame in the strip), `readout` (the printed settings line), `ruler`, `lens`, `gallery`, `settings`, `header` (roll/film line).

- [ ] **Step 1: Write the failing layout tests** in `SheetLayoutTests.swift`, for widths 375/393/402/440 × both hands × ruler open/closed: every control rect ≥ 44×44 and inside the safe area; `picture.width / picture.height == 2/3` (±0.5 pt); every interactive rect (strip, shutter, readout, ruler, lens, gallery) has `minY >= size.height - safe.bottom - 260`; `picture.maxY <= strip.minY`; no control contains the picture's centre; the left hand is the right hand mirrored.
- [ ] **Step 2: Run** `xcodebuild test -project Latitude2/Latitude2.xcodeproj -scheme Latitude2 -destination 'id=<free simulator>' -only-testing:Latitude2Tests/SheetLayoutTests` — expect a build failure (no `SheetLayout`).
- [ ] **Step 3: Implement `SheetLayout`** (plain struct, mirrored like `PopLayout`), then **`SheetScreen(deck:)`**:
  - Header line: `ROLL · <film name>` and the frame number (`deck.capture?.frame`, `roll?.length`).
  - Picture: `deck.picture` in the 2:3 rect.
  - Strip: the current roll's most recent frames (up to 3) then the empty frame. Frames shot this session show their preview image (keep the last 3 `deck.preview` shots in view state); older frames show a numbered blank. The empty frame is the shutter (lens path). After a shot the strip slides one frame with four `controls.detent()` ticks spaced ~40 ms (none with haptics off — `detent` already honours it; animation off with Reduce Motion).
  - Readout: printed values (shutter, ISO, EV or bias, lens) as buttons. Touching one opens the ruler over the strip: in auto every entry opens the EV ruler (`nudgeBias`); with Pro on, shutter/ISO/WB/focus open that key (`controls.light(key)` then `step`). Drag ±1 stop per ~24 pt; the shutter shrinks into the ruler's end but stays. "TAP FOR AUTO" on the ruler calls `resetToAutomatic`. Tapping outside closes it.
  - Lens button (`deck.stepLens(1)`), Pro toggle, film (tap header → `deck.openFilmSheet()`), gallery button and a downward pull on the strip (> 60 pt) → `deck.openGallery()`, settings button.
  - VoiceOver: strip frames are buttons ("Frame 13"); the empty frame "Shutter"; readout entries are adjustable (increment/decrement step them).
- [ ] **Step 4: Register** the design (CameraDesign, CameraDeck, thumbnail, hint test row). `xcodegen generate`.
- [ ] **Step 5: Run** the whole app suite on a free simulator: all pass (≥ 447 + new).
- [ ] **Step 6: Screenshot** Sheet on the 18 Pro Max simulator (choose it in Settings), at rest and with the ruler open; save to the report folder and look at them.
- [ ] **Step 7: Commit** `Sheet: the roll is the camera`.

### Task 2: A Camera Control set for one design

**Files:**
- Modify: `Latitude2/App/Camera/CameraFeed.swift` (around `showOnButton`, lines ~395–425), `Latitude2/App/Controls/CameraControlButton.swift`, the place in `CameraScreen` that builds `CameraControlButton` (pass whether the set is wanted)
- Test: `Latitude2/Tests/CameraControlSetTests.swift`

**Interfaces:**
- Consumes: `ButtonLadder`, `ControlsModel.dial`, `FilmStock.all`, the feed's lenses.
- Produces: `ControlsModel.buttonSet(film:lenses:lens:) -> [ButtonLadder]` (pure, testable): Pro on → EV bias, Shutter, ISO, Focus, White Balance, Film, Lens; Pro off → EV bias, Film, Lens. Keys without a ladder or with one stop are left out. EV bias ladder: 19 stops "−3"…"+3" in thirds, selected = `biasThirds + 9`. `CameraFeed.showOnButton(set: [(ButtonLadder, onSelect)])` installs up to `session.maxControlsCount` pickers in that order and removes them all when given a single ladder again (today's path). `CameraControlButton(… , set: Bool)`: with `set == true` it offers `buttonSet`, otherwise exactly today's behaviour.

- [ ] **Step 1: Write failing tests** for `buttonSet`: Pro on gives the seven titles in order; Pro off gives `["Exposure", "Film", "Lens"]`; the EV ladder has 19 labels with `selected == 9` at 0 bias and `12` at +1 EV; Film ladder labels are `FilmStock.all` names with the loaded film selected.
- [ ] **Step 2: Run** them — fail.
- [ ] **Step 3: Implement** `buttonSet` and selection handlers: EV picker → `nudgeBias(index - 9 - biasThirds)`; key pickers → `select(index:)` on that key (light it first); Film → `deck`'s film step by the difference (refusals and the wall apply); Lens → choose that lens (as today's zoom handler does, bump `lensTurns`).
- [ ] **Step 4: Implement the feed side**: keep a list of installed pickers; a set differing only in `selected` updates indices in place (same echo rules as today, per picker); a changed set rebuilds in one `beginConfiguration`/`commitConfiguration`. Leaving the set (design switch) restores exactly today's single picker.
- [ ] **Step 5: Run** the whole app suite: all pass. Classic, Pop and Loaded still get the single picker (existing tests).
- [ ] **Step 6: Commit** `The Camera Control can offer a set of pickers`.

### Task 3: Edge & Island

**Files:**
- Create: `Latitude2/App/Designs/Edge/EdgeLayout.swift`, `Latitude2/App/Designs/Edge/EdgeScreen.swift`
- Modify: `CameraDesign.swift`, `CameraDeck.swift`, `SettingsScreen.swift` (thumbnail), `SettingsScreenTests.swift`, the `CameraScreen` call site of `CameraControlButton` (`set: designShown == .edge`)
- Test: `Latitude2/Tests/EdgeLayoutTests.swift`

**Interfaces:**
- Consumes: Task 2's `CameraControlButton(set:)`.
- Produces: `CameraDesign.edge` (title "Edge & Island", line "Hands on the Camera Control, eyes on the island.", hint gesture sentence names "island", e.g. " Tap the island to change what it sets, drag across it to set it, pull it down for the roll."); `EdgeLayout.resolve(size:safe:hand:open:) -> EdgeLayout` with `island` (centred on the cutout: `safe.top` band, at least 126×37 at rest), `filmShoulder`, `framesShoulder`, `reading` (the opened island), `needle` (a thin strip at the trailing edge, at the Camera Control's height: about 62% down the screen on 6.3"/6.9" phones), `shutter` (quiet fallback at the foot), `lens`, `picture` (full bleed).

- [ ] **Step 1: Failing layout tests**: island centred horizontally and its top ≤ `safe.top`; shoulders sit either side of the island, ≥ 44 pt tall touch areas; the needle is on the right edge for the right hand and the left edge for the left hand; shutter and lens ≥ 44 pt inside the safe area; nothing but the island over the top 60 pt; four widths × two hands.
- [ ] **Step 2: Run** — fail.
- [ ] **Step 3: Implement `EdgeLayout` and `EdgeScreen(deck:)`**: true-black island shape round the cutout with shoulders (film name left, "N left" right). The needle shows the meter (EV bias in auto, the lit key's offset from auto in Pro). The island opens (spring, or none with Reduce Motion) to show the current key's value large in white on black whenever a reading changes, closing ~1.5 s after the last change (a single delayed task, no repeating timer). On the island: tap cycles the key (auto: EV only; Pro: EV → shutter → ISO → focus → WB), horizontal drag sets it (one stop per ~20 pt), pull down (> 50 pt) opens a small menu: Roll (film sheet), Gallery, Settings. Quiet shutter at the foot (lens path) and a lens button. VoiceOver: the island is adjustable and announces the value; the menu items are buttons; Pro toggle in the menu.
- [ ] **Step 4: Register** the design; pass `set: designShown == .edge` to `CameraControlButton`. `xcodegen generate`.
- [ ] **Step 5: Run** the full suite: all pass.
- [ ] **Step 6: Screenshots** at rest, island open, menu open (18 Pro Max simulator).
- [ ] **Step 7: Commit** `Edge & Island: the island reads, the edge sets`.

### Task 4: Strata (flat)

**Files:**
- Create: `Latitude2/App/Designs/Strata/StrataLayout.swift`, `Latitude2/App/Designs/Strata/StrataScreen.swift`
- Modify: `CameraDesign.swift`, `CameraDeck.swift`, `SettingsScreen.swift`, `SettingsScreenTests.swift`
- Test: `Latitude2/Tests/StrataLayoutTests.swift`

**Interfaces:**
- Produces: `CameraDesign.strata` (title "Strata", line "Light, through glass, onto film: three sheets to lift.", hint gesture sentence names "edge", e.g. " Lift a sheet's edge at the foot to reach its controls."); `enum StrataSheet { case glass, film, light }`; `StrataLayout.resolve(size:safe:hand:lifted: StrataSheet?) -> StrataLayout` with `picture` (full bleed), `edges` (three tabs at the foot, ≥ 44 pt), `panel` (the lifted sheet's controls, at the thumb), `shutter`, `gallery`, `settings`.

- [ ] **Step 1: Failing layout tests**: three edges in order Glass, Film, Light from the hand's side, each ≥ 44 pt, inside the safe area; the panel lies above the edges and below the picture's centre; shutter never covered by the panel; four widths × two hands × each lifted state.
- [ ] **Step 2: Run** — fail.
- [ ] **Step 3: Implement**: three translucent sheet edges stacked at the foot (Glass cool clear, Film amber, Light warm white). Tap or drag up on an edge lifts that sheet (scale + offset + shadow, ~0.3 s; with Reduce Motion a plain cross-fade like tabs); tapping it again or the picture lowers it. Glass panel: lens buttons and a focus row (Pro: focus ladder via `light(.focus)` + step; auto: "Auto focus" label); Film panel: horizontal film row (`deck.stepFilm`, plus "All films" → `openFilmSheet`); Light panel: EV ruler in auto, the Pro keys in Pro, a Pro toggle and "Auto" reset. Shutter (lens path), gallery and settings always visible. VoiceOver: edges are buttons with "selected" trait; panel controls adjustable.
- [ ] **Step 4: Register** the design. `xcodegen generate`.
- [ ] **Step 5: Run** the full suite: all pass.
- [ ] **Step 6: Screenshots** at rest and with each sheet lifted.
- [ ] **Step 7: Commit** `Strata: three sheets to lift`.
