# Camera designs: a choice of ten camera screens, phase 1

Date: 2026-12-11. Boards: `design/radical-1-5.html`, `design/radical-6-10.html` (published as "Latitude 2 — Radical directions").
Prior art: `2026-11-07-camera-styles-design.md`, ten switchable "Camera styles" for the earlier LatitudeCam app. Its rule carries
over: only the look and kind of control change; the camera mechanics stay the same.

## Intent

The owner wants every one of the ten radical directions in the app, so each person can pick the camera screen they like. This is
a phased build. Phase 1 builds the frame that makes designs switchable, and three of the ten: **10 Pop**, **6 Loaded**, **1 Bare**.
The owner tries them on their phone before any more are built.

> **2026-12-12:** the owner dropped Bare ("remove bare. its not worth pursuing it"). Phase 1 ships Pop and Loaded; a stored
> choice of Bare reads back as Classic. The Bare sections below are kept as the record of what was tried.

## Goals

- A **Camera design** choice in Settings → Controls: Classic (today's screen) plus each built design, with a thumbnail and one line
  each. The choice takes effect when settings closes and is remembered (`Preferences.design`).
- Three new camera screens, each true to its board: Pop (#10), Loaded (#6), Bare (#1).
- Every design shoots, shows the live picture with the roll's film, changes film, sets exposure (auto, and manual when Pro is on),
  changes lens, opens the gallery and settings, and works with the Camera Control button.
- A roll in progress, its film and its frame count are untouched by a switch.

## Non-goals (phase 1)

- Designs 2, 3, 4, 5, 7, 8, 9. Phase 2 spikes 3, 5, 7, 9 (the risky ones); phase 3 builds what survives.
- New designs in landscape and on the Duo's screens: there the app shows Classic, whatever the choice.
- A walkthrough or first-run tour per design: the walkthrough runs only in Classic. Each new design gets a one-time, three-line
  hint card the first time it is shown.
- Any change to the camera, exposure, capture, film or roll logic, except the one below.

## Anti-goals (a failure even if it works)

- A new design that can lose a shot, misreport exposure, or leave the camera running behind a cover.
- Copying the look, names or icons of Halide, Not Boring Camera, Filmborn or any other app.
- Classic changing in any way a user would notice.

## Constraints

- Upright iPhone only for new designs (not wide, no fold, no hinge). Everything else falls back to Classic.
- Real film names from `FilmStock.all` (the boards' names are placeholders).
- VoiceOver, Dynamic Type, Reduce Motion and the haptics setting are honoured in every design; every control has a non-gesture
  path for VoiceOver (buttons or adjustable actions).
- No new dependencies.

## Approaches considered

1. **Phased, three first (chosen by the owner).** Build the switch and three cheap, very different designs; spike the risky four
   next; cut any that fail. Lower risk; the owner sees real designs early.
2. All ten at once. Faster to see everything, but one very large change, and the four risky designs could stall the rest.
3. A rewrite into a separate camera engine first. Not needed: the models already stand apart from the screen.

## How it is built (decided)

- **The seam.** `CameraScreen` keeps everything it does today: lifecycle, the feed, the scene phase, covers (gallery, settings),
  the film sheet, the review prompt, haptics, Camera Control wiring. Only its drawing (`screen(...)`) is chosen by design:
  Classic draws today's `screen(...)`; a new design draws its own view.
- **The context.** New designs receive one value, `CameraDeck`: the live picture (`ViewfinderView` with renderer and tap), the
  models (`ControlsModel`, `CaptureModel`), the loaded film, the screen size and safe insets, and actions: shoot (the same
  `lensRested` / `lensLifted(fired:)` path the lens uses), open gallery, open settings, open the film sheet, step or pick a film,
  step the lens, tap to focus. Designs never talk to AVFoundation themselves.
- **Exposure.** Designs drive the existing `ControlsModel` (light a key, step, drag by degrees, reset to auto). No new exposure
  logic; each design only maps its own gestures onto those calls.
- **Each design** lives in `Latitude2/App/Designs/<Name>/`, with its layout maths as plain functions and unit tests for them
  (targets ≥ 44 pt, inside the safe area, no control over the picture's centre, on 375, 393, 402 and 440 pt wide phones).
- **Pop**: cream body, three chunky keys (shutter, film, auto/Pro), a flap that opens to two thumbwheels for exposure, film as
  cartridge packs, the quick preview as a print sliding out.
- **Loaded**: the camera back; a film-memo window showing the loaded stock; a mechanical frame counter; a wind lever (a thumb
  stroke advances; shooting waits until wound, with a setting to wind automatically); exposure as an amber edge-print line with a
  film-strip ruler for the value being changed.
- **Bare**: no chrome at rest; vertical drag sets exposure (EV in auto, the lit key in Pro), horizontal drag changes film, tap to
  focus, the bottom band is the shutter; glass read-outs appear only under the finger and fade after. Drags start 24 pt in from
  the edges so they don't fight the system's edge swipes.

## Owner decisions (2026-12-11)

- **Exposure compensation in auto**, ±3 EV in 1/3 steps, through the camera's target bias. It is the one camera change in phase 1,
  ships in its own PR first, and is usable from Classic too. Bare's vertical drag, Pop's wheels and Loaded's ruler set it in auto;
  in Pro they set the lit key. It resets with "reset to automatic".
- **Loaded winds by hand by default.** After each shot the shutter refuses with "Wind on first." until a thumb stroke on the
  lever (VoiceOver: a "Wind on" action). A setting, "Wind on automatically", turns that off. Wound state is not kept across a
  relaunch or a design switch: the camera is always wound when it opens.

## Calls made while writing this up (check these)

- **Shooting** works as the Classic lens does: touch down locks the exposure (`lensRested`), lifting inside fires
  (`lensLifted(fired: true)`), dragging off cancels. The Camera Control button keeps its own path, unchanged.
- **Film** in each design is a shortcut over `FilmStock.all` in its order, under Classic's rules (`filmCanChange`, the same
  refusals mid-roll). Stepping stops at the ends. The full film sheet stays available from every design.
- **Lens**: every design offers every lens, the front camera included. **Handedness** mirrors each design.
- **Pro** is toggled from each design: Pop's third key, a switch on Loaded's top plate, a two-finger tap in Bare (with a VoiceOver
  action), and in Settings as now.
- **Grey card and the tilt level** stay in Classic only for phase 1.
- **Persistence**: `Preferences.design` is a string enum; an unknown value means Classic. The landscape and Duo fallback is
  derived, never written. Rotating to wide shows Classic; back upright shows the choice again.
- **Testing**: a PR merges on the simulator plus unit tests; the owner tries each design on the phone before the next phase.

## Left to the builder

Exact sizes, colours, materials, animation curves, the hint-card text, thumbnail art for the picker, and how each design shows
refusals and toasts (its own style, the same words as Classic).

## Phase 1 is done when

- The picker switches between Classic, Pop, Loaded and Bare, and the choice survives a relaunch.
- Each new design shoots, changes film, lens and exposure, and opens gallery and settings, on the 18 Pro Max simulator and the phone.
- The package and app test suites pass, with new layout tests per design.
- Four pull requests: exposure compensation; the seam and picker (Classic only); Pop + Loaded; Bare.

## Phase 2: Sheet, Edge & Island, Strata (2026-12-12)

The owner tried Pop and Loaded on the phone and asked for these three next ("lets do edge island, strata, sheet next"), then
approved this scope ("Yes, build it"). Boards: #4 Sheet, #3 Edge & Island, #5 Strata in `design/radical-1-5.html`. Every rule above
(upright only, real film names, VoiceOver paths, no camera changes except the one named here) still holds.

- **Sheet (#4), built first.** The live picture is the next empty frame at the head of the roll, 2:3, with a strip of the roll's
  last frames under it; the empty frame is the shutter (same touch path as the lens). After a shot the strip advances one frame,
  felt as a four-tick ratchet. The settings are printed under the frame (film, EV or the Pro keys, lens); touching one turns the
  strip into its ruler, and dragging the ruler sets it. Every control sits in the bottom 260 pt. Pulling the strip down opens the
  existing gallery (no new light table). Film stays per roll as now: a change mid-roll is refused or starts a roll by Classic's rules.
- **Edge & Island (#3).** A drawn black island round the cutout, with shoulders: film on the left, frames left on the right. A
  meter needle at the screen's edge beside the Camera Control. Changing a setting opens its reading out of the island. Tapping,
  swiping or dragging on the island works with no button: tap cycles the key, horizontal drag sets it. Pulling the island down
  opens a small menu: roll (film sheet), gallery, settings. **The one camera change:** while Edge & Island is shown, the Camera
  Control offers its own set of pickers (exposure, shutter, ISO, focus, white balance with Pro on; exposure only with Pro off;
  then film and lens), as many as the session allows. Every other design keeps today's single picker.
- **Strata (#5), flat.** Three sheets (Glass, Film, Light), whose edges show at the foot. Tapping or lifting an edge raises that
  sheet with a short depth animation and puts its flat controls at the thumb: Glass = lens and focus, Film = film stock, Light =
  exposure (EV, or the Pro keys). Reduce Motion: plain tabs. **Deferred:** the 3D exploded view and tilt-to-choose film.
- Each design: its own PR, simulator and unit tests, then the owner tries it on the phone.

## Phase 3: no stretched pictures, Edge & Island out, Wellglass in (2026-12-12)

The owner, after trying phase 2: "remove edge and island and replace with wellglass. also the frame seems stretched in some of
the selfie camera. ensure it is original." Drop (#2) was proposed and waits for the owner's word.

- **The picture is never stretched.** `ViewfinderView` stretches each frame to its own bounds; Classic sizes it to the frame's
  shape, but the designs place it in rects of their own shape (Sheet 2:3, Strata and Edge full-bleed, and any rect when the front
  camera's frames differ). Every design's picture shows the whole frame at its own aspect (fit, centred in the design's rect, no
  crop), so what is seen is what is saved. Fixed once at the seam, for every design.
- **Edge & Island is removed**, with the Camera Control set that only it used. A stored choice of Edge reads back as Classic.
  Every design keeps today's single picker.
- **Wellglass (#8)**, the waist-level finder: a hooded ground-glass finder seen from above, the picture mirror-reversed by default
  (one tap to correct; never mirrored under Reduce Motion; the saved photo is never mirrored), a match-needle meter, a ruby window
  with the frame number (tap: the film sheet), a lens turret, prints (tap: the gallery), a quiet shutter, and two edge wheels:
  left focus (Pro) / AF, right exposure (EV in auto, the lit key in Pro). **Not built:** tilt-to-open (posture detection), the
  square crop and twelve-frame rolls (they would change what is saved and the roll logic), equal-exposure pairs, the loupe.

## Drop (2026-12-12)

The owner approved Drop (board #2, "One object") as proposed: one Liquid Glass bead parked under the thumb over a full picture.
The bead, the band and the film sheet are one glass morph (`GlassEffectContainer` + `glassEffectID`).

- **Tap** (lift within 0.35 s, moved under 10 pt): shoots, on the lens path.
- **Hold still 0.35 s**: the bead stretches into a band along the thumb's arc. Sliding along the arc sets the value; sliding
  inward picks the setting (EV in auto; EV, shutter, ISO, focus, WB in Pro). Lift closes it.
- **Flick** (fast, under 0.35 s): up opens the existing film sheet; sideways steps the lens (the multiplier flashes in the
  bead); down opens the gallery.
- **Slow drag**: moves the bead; its place is remembered across launches.
- The ring round the bead fills as the roll goes. Settings and Pro sit in small glass corners.
- Camera Control keeps the single picker. VoiceOver: a Shutter button and one adjustable element per setting. Reduce
  Transparency: a solid dark disc with a white ring. Reduce Motion: no morph, a cross-fade.
- **Not built:** the board's per-stock preview sheet (Drop uses the app's film sheet), a second drop on the Camera Control.
- **Risk:** telling tap, hold, flick and drag apart; the thresholds are named constants, tuned on the device.
