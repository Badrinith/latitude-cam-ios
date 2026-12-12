# Drop Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development. Steps use checkbox (`- [ ]`) syntax.

**Goal:** Add the Drop camera design: one glass bead that shoots, sets exposure, changes film and lens, and opens the gallery.

**Architecture:** Same seam as the other designs (`CameraDeck`, `Latitude2/App/Designs/Drop/`, layout and gesture maths as tested
plain functions, the screen using `Leaf { }`).

**Tech Stack:** Swift 6, SwiftUI (iOS 26 Liquid Glass), XcodeGen, XCTest.

**Spec:** `docs/superpowers/specs/2026-12-11-camera-designs-design.md`, section "Drop". Board: section `id="a2"` in
`.superpowers/sdd/2026-12-12-camera-design-drop/radical-1-5.html` (a picture of the look; the spec decides).

## Global Constraints

- Upright only. Film through `deck.stepFilm`/`deck.openFilmSheet`; lens through `deck.stepLens`; shooting through
  `DesignShutter`'s lens path; exposure only through `ControlsModel`. No changes to capture, exposure, film or roll logic.
- `deck.picture` is already fitted to the frame's shape; place it full-bleed, never stretch it.
- Targets ≥ 44 pt inside the safe area; tested at 375/393/402/440 pt, both hands. VoiceOver paths; Dynamic Type; Reduce
  Motion; Reduce Transparency; the haptics setting. `Leaf { }` for readings. No repeating timers.
- A tap on the picture away from the bead still focuses.

## Review Focus

1. A slow press that drifts must not shoot; a quick tap must always shoot (the gesture classifier, tested as a pure function).
2. The bead dragged near an edge or the home indicator: it clamps inside the safe area, and a remembered place from another
   screen size is clamped on launch.
3. Band open while Pro is toggled or the lens changes: no crash, the band follows the model.
4. A flick up while the shutter lock holds: the film sheet still opens; a tap during the lock gets the refused haptic.
5. Left hand: the bead's default place and the band's arc mirror.

---

### Task 1: Drop

**Files:** create `Latitude2/App/Designs/Drop/DropLayout.swift`, `DropGesture.swift`, `DropScreen.swift`,
`Latitude2/Tests/DropLayoutTests.swift`, `Latitude2/Tests/DropGestureTests.swift`; register in `CameraDesign` (`.drop`, title
"Drop", line "One glass drop under your thumb.", hint gesture sentence naming "hold", e.g. " Tap it to shoot, hold it to set the
light, flick up for film, sideways for lenses, down for the gallery."), `offered` after `.wellglass`, `CameraDeck.view(for:)`,
the Settings thumbnail, `SettingsScreenTests`, `CameraDeckTests`; the bead's place in `Preferences`.

- [ ] Gesture classifier first (TDD): `DropGesture.classify(duration:translation:velocity:) -> Kind` with `.tap`, `.hold`,
  `.flick(Direction)`, `.move`. Constants: tap ≤ 0.35 s and < 10 pt; hold = still (< 10 pt) at 0.35 s; flick = lift within
  0.35 s, ≥ 30 pt, speed ≥ 600 pt/s, direction by the larger axis; anything else is `.move`. Test the boundaries.
- [ ] Layout (TDD): the bead (≥ 64 pt) default place under the thumb by hand, clamped in the safe area; the band's arc stops and
  the inner setting beads all on screen and ≥ 44 pt; settings and Pro corners; none over the picture's centre.
- [ ] Screen: full-bleed picture; the bead with its roll ring and lens flash; the band as a glass morph; Reduce Transparency and
  Reduce Motion fallbacks; VoiceOver Shutter button and adjustable settings.
- [ ] Full suite on the Air; screenshots at rest, band open (auto and Pro), left hand; the stretch log silent; commit
  `Drop: one glass bead`.
