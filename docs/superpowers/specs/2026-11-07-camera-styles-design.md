# Camera Styles — Design

**Date:** 7 Nov 2026 · **Status:** draft for owner approval
**Builds on:** `2026-11-07-waist-level-design.md` (approved) and the Duo open-state controls already on `design/waist-level`.
**Prototype:** `design/controls-10.html` (interactive, all ten styles on six screens). Where this document and the prototype disagree, this document wins.
**Research:** `docs/research/2026-11-07-camera-app-ui-landscape.md`, `…-tactile-controls-craft.md`, `…-device-layouts.md`.

## 1. Intent

The owner found the current Waist Level controls hard to use, unclear, and silent: no feedback and no sense of physical movement. Ten ground-up control designs were prototyped. The owner does not want to pick only one. **All ten ship as "Camera styles" the user chooses in Settings.** The camera mechanics stay the same; only the look, the kind of control and the placement change.

Success: on the owner's Duo, every style feels like a physical mechanism. Every control moves with spring physics, clicks at each stop with a haptic, resists at its end stops, and clearly shows its state. Every style is usable on every iPhone size up to the Duo, and on the open Duo its controls sit on the right panel.

## 2. Goals

1. A **Camera style** picker in Settings → Viewfinder with ten styles: Rollei Body, Hood, **Thumb Arc (default)**, Drums, Instrument, Signal, Lever & Slide, Lens Rings, Safelight, Film Box. Each option shows a small live preview and its one-line description, copied from the prototype.
2. Switching style takes effect immediately and changes nothing else: roll, frame count, cocked state, shutter, aperture and focus all carry over.
3. Every style works on six screen classes (section 5).
4. Every control gives physical feedback (section 6).
5. VoiceOver can operate every control, and Reduce Motion is respected.

## 3. Non-goals for this project (second pass)

- Metal shaders and tilt-driven light. Lighting is a fixed light from the upper left, drawn with gradients, as in the prototype. Tilt is the next project.
- Mechanism sounds. Haptics only for now; the existing `MechanismEvent` stream is where sounds will attach later.
- Left-handed mirroring of Thumb Arc.
- Any change to capture, film simulation, rolls, Photos filing or the exposure resolver.

## 4. Anti-goals

- **Ten separate screens.** Styles must be data over one shared set of controls. A new style should be a file of a few dozen lines, not a screen.
- **Controls over the ground glass.** The glass stays clean apart from the existing transient overlays (loupe, lock indicator, small readout strip).
- **Controls on the fold, or in the Camera Control overlay area.**
- **Fake 3D with mixed light directions.** One light direction for every control in a style.
- **Haptics without matching motion.** Every haptic fires on a visible state change.

## 5. Layout

### 5.1 Screen classes

The layout is chosen from the space actually available, never from the device model, using the safe-area size and the Duo's `reservedRegions`.

| Class | When | Glass | Control panel |
|---|---|---|---|
| Phone | portrait, no fold | square at the top, width minus 24 pt margins, capped at 52% of usable height | everything below the glass |
| Duo outer | folded Duo (about 466 × 678 pt), treated as a phone | as Phone | as Phone |
| Duo open (book) | a vertical `.division` region | square, centred in the left half and clear of the fold, with stock and frame count under it | the whole right half, clear of the fold |
| Duo tabletop | a horizontal `.division` region | square, centred in the top half | the whole bottom half |

The prototype's `layout()` function is the reference for margins: a 16 pt gap each side of the fold, and a 12 pt panel padding.

**Tabletop is unverified.** Commit `e086956` ignores a horizontal division only because it collapsed the old panel. Nobody has yet seen whether the Duo reports a horizontal `.division` region. The first build task logs the regions on the owner's Duo in each posture. If no horizontal region is ever reported, the Duo tabletop class is dropped and that posture uses the Phone class. The owner is told either way.

Open Duo held portrait with no fold region (stacked) uses the Phone class. That replaces today's `WaistLevelLayout.open`, which leaves most of the height empty in portrait.

### 5.2 Panel shape

Each style has two arrangements:
- **tall**, used when panel width ÷ height ≤ 1.15
- **wide**, used otherwise

Each arrangement is a named-area grid: areas `meter, roll, focus, shut, ap, wind, rel, rew, loupe` (Lens Rings replaces `focus/shut/ap` with `rings`), plus column and row weights. Copy them from `DESIGNS[n].tall` / `.wide` in the prototype.

Thumb Arc does not use a grid. It uses the prototype's arc placement: release in the bottom-right corner; focus, aperture, shutter and wind on an ellipse at 180°, 210°, 240° and 270° around it; meter and frame counter in the top-left band; loupe and rewind inside the arc.

Each control sizes itself to its cell: a knob is 90% of the cell's shorter side, and so on, as in the prototype CSS.

### 5.3 Minimum sizes

No touch target is smaller than 44 pt. If a style's wide arrangement can't meet that on iPhone SE, that style switches to its tall arrangement and the glass shrinks until it fits. This is the builder's call, but must be tested on the SE simulator.

## 6. Controls

One shared library of controls. Each takes a value binding, its stops, and a style's materials.

| Control | Used by | Gesture | Feedback |
|---|---|---|---|
| Rotary knob, rotating face | 1, 3, 5, 6, 9, 10 | circular drag; Digital Crown-like scroll on trackpad | spring settle to the nearest stop; haptic and index highlight per stop; rubber-band at end stops |
| Fixed-scale dial (pointer turns, scale is still) | 2 | circular drag | as above, with a glowing pointer |
| Thumbwheel (ridges scroll, value in a window) | 1, 5 | drag along its axis | tick per stop |
| Drum (odometer column) | 4 | vertical drag with flick inertia | tick per value passed, settle spring |
| Slide / pull tab (notched track) | 7, 10 | drag along it, or tap a notch to jump there | snap per notch |
| Crank | 1, 2, 3, 5, 6, 8, 9 | circular drag, clockwise only | ratchet every 30°, progress ring, clunk at one turn; refuses (wiggles ±7°) when already wound |
| Advance lever | 4, 7 | throw with the thumb | ratchet along the throw, clunk at full throw, springs home |
| Film pull-strip | 10 | drag down | sprocket ticks, clunk at full pull, springs back |
| Lens rings (three concentric rings with one shared index; release in the centre) | 8 | circular drag on a ring | per-ring stop pitch |
| Release | all | press and hold = half-press; lift inside = fire; lift outside = cancel | visible two-stage travel; shake and a "locked" haptic when it can't fire; ring lit when ready |
| Loupe | all | hold | existing loupe |
| Rewind | all | two clockwise turns (existing model) | drag ticks |
| Meter | all (needle; Safelight uses an LED ladder) | read only | damped needle; freezes on half-press |
| Frame counter | all | read only | flips (or stamps, in Film Box) when the frame changes |

The **ground glass shows a black flash on fire**, in every style.

### 6.1 Behaviour stays in `WaistLevelModel`

Controls only translate a gesture into the model's existing calls: `turnShutter(by:)`, `turnAperture(by:)`, `turnFocus(byDegrees:)`, `turnCrank`, `turnRewind`, `pressDown`, `release`, `cancelRelease`, `setLoupe`. Haptics come from the model's existing `MechanismEvent` stream via `MechanismHaptics`.

Focus is continuous in the model, but most styles show distance stops. The builder adds one model entry point that sets focus to a stop: the distances `0.9, 1, 1.5, 2, 3, 5, 10, ∞` plus `AF`. It must send the same events as turning: focus texture, end stop, and the AF detent when it reaches AF. The mapping from distance to the model's 0…1 lens position is a lookup table marked `shortcut:` until real lens calibration exists.

**Continuous or stepped focus.**
- Rotary knobs and the lens rings keep today's continuous focus: they call `turnFocus(byDegrees:)`, the distance stops are printed markings, and the existing focus-texture haptic and the AF detent past ∞ stay.
- Drums, slides and tabs snap to the stops through the new stop entry point.

**Stops the camera can't use.**
- Shutter and aperture controls take their stops from the model: the stops the resolver can land on for the current capability, roll ISO and aperture.
- Rotating-face knobs, wheels and drums show only those stops.
- Fixed printed scales (Hood) and notched tracks (slides, tabs) show the full scale and grey out the stops that can't be used. A tap or drag on a greyed stop lands on the nearest usable one.
- When the camera reports its format (the `capability` changes), every scale redraws.
- To make tap-to-jump and drum flicks possible, the model gains `setShutter(index:)` and `setAperture(index:)`. These go through the same validation as `turnShutter` and `turnAperture`.

**Real aperture stops.** The aperture control shows the real stops on an iPhone 18 Pro, or the simulated stops with the SIM label elsewhere, as today.

**Lever and pull-strip wind on.**
- A full throw or pull equals one full crank turn, so it calls `turnCrank` with the throw's share of 360°.
- Letting go early springs the lever home and discards the partial progress. The model gains `abandonWind()`, which sets the crank angle back to 0 the way `endRewind()` does.
- Ratchet clicks come from the model's existing 30° ratchet events, so a full throw clicks 12 times.

### 6.2 Physics defaults

- Detent spring: response 0.2 s, damping fraction 0.8.
- Drum inertia: projected landing = position + velocity × 0.14 s, then a settle spring.
- Rubber-band past an end stop: 22% of the overshoot.

These are starting points, tuned on the owner's Duo.

### 6.3 Haptics

Reuse `MechanismHaptics`. The prototype's sound kinds (tick, detent, ratchet, clunk, soft, locked, drag, return, paper) become haptic patterns on the existing events. Add events only where a new control needs one: lever return, strip sprocket, drum tick, and an end-stop event for shutter and aperture. Today the model sends nothing at their ends, and the rubber-band needs a haptic to read as resistance. Each new event needs a pattern in the table and a test, as the existing ones have.

## 7. Styles

A style is a value: name, one-line description, materials (colours and gradients for body, knurl, cap, ink, accent, meter face, release), the control kind for focus, shutter, aperture and wind, the meter kind, and its tall and wide arrangements. Values come from the prototype's theme CSS and `DESIGNS` table.

Style-specific touches that are part of the design, not optional:
- Hood: the four hood leaves unfold around the glass when the screen appears; replaced by a fade under Reduce Motion.
- Signal: each encoder has its own colour, and the glass readout uses the same colours.
- Safelight: line-only controls, an LED ladder meter, a release that pulses when ready, and a desaturated glass.
- Film Box: paper focus disc, pull tabs, pull-strip winding, and a stamp-style counter.
- Lens Rings: the release sits in the centre of the rings.

## 8. Settings and persistence

- `Pref.cameraStyle` in UserDefaults holds the style's stable string id (`rollei, hood, thumbArc, drums, instrument, signal, leverSlide, lensRings, safelight, filmBox`). It defaults to `thumbArc`. An unknown stored value falls back to `thumbArc`.
- Settings → Viewfinder gets a "Camera style" row that opens a picker. The picker lists the ten styles, each with a live, non-interactive preview of its panel at small size and its one-line description. The checkmark is on the current style.
- The existing "Controls" row (Top Plate / Strip / Waist Level) stays. The camera style applies when Controls is Waist Level. Merging the two is Phase 6 cleanup in the roadmap.

## 9. Accessibility

- Every value control is a VoiceOver adjustable element (`accessibilityAdjustableAction`) whose value is the stop label.
- Crank and lever get a custom action "Wind on". This is allowed because it still requires a deliberate user action; the spec's rule is that winding is never automatic.
- Rewind gets a custom action "Rewind".
- The release is a button with half-press and fire as two custom actions.
- Reduce Motion: springs become short fades, inertia is off, the hood doesn't animate, and the Safelight pulse is off.

## 10. Verification

- Unit tests:
  - the layout chooser: every screen class, plus a check that controls never cross the fold
  - each style's arrangement contains every required area exactly once
  - the focus-stop entry point emits the right events
  - an unknown style id falls back to the default
- Snapshot of each style on the Phone and Duo-open classes in the Duo simulator, saved to `design/screens/styles/` for the owner.
- The owner tries every style on the physical Duo, folded, open and tabletop. Haptic feel is judged there; nothing else can verify it.

## 11. Left to the builder

- File and type names, as long as styles are data over shared controls.
- Exact gradient values for materials, matched to the prototype by eye.
- Whether the picker preview is a scaled live view or a pre-rendered image, provided it updates if a style changes.
- The order of work. Suggested: layout chooser and shared controls first, with Thumb Arc as the first style so the default is real early, then the other nine in batches.

## 12. Calls I made (please check)

1. All ten share one model and one set of controls; a style is data.
2. The Camera style applies inside the Waist Level screen; the old "Controls" picker stays until Phase 6 cleanup.
3. Tilt lighting, Metal shaders, sounds and left-handed mirroring are deferred to a second pass.
4. Focus gets a stop-based entry point with a placeholder distance-to-lens-position table.
5. A "Wind on" VoiceOver action is allowed because it is still a deliberate action.
6. On SE, a style falls back to its tall arrangement if the wide one can't keep 44 pt targets.
7. Focus stays continuous on knobs and rings, and snaps to stops on drums, slides and tabs.
8. Stops the camera can't use are hidden on moving scales and greyed out on fixed ones. Shutter and aperture get "set to stop" entry points.
9. Letting go of a lever or pull-strip early springs it back and discards the partial wind.
10. Shutter and aperture get an end-stop haptic.
11. Tabletop ships only if the Duo actually reports a horizontal fold; this is checked on your phone first.
