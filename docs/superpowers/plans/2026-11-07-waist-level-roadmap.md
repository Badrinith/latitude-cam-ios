# Waist Level — Roadmap

**Spec:** `docs/superpowers/specs/2026-11-07-waist-level-design.md` (approved 7 Nov 2026)

The spec covers six subsystems. Each one gets its own plan, and each plan ends with an app that
builds and tests green. A plan is written only once the previous phase has landed, so it is
written against the code as it actually is, not as predicted.

| Phase | Plan | Delivers | Spec sections |
|---|---|---|---|
| **1** | `2026-11-07-waist-level-phase1-roll-exposure-core.md` (**written**) | Rolls, film speeds and colour balance, the exposure resolver (real / SIM aperture, validation), daylight-locked white balance, and `CameraManager` support for physical aperture. No visible UI change yet. | 6.1 (model), 6.9 (WB), 7 |
| 2 | *to write* | The Waist Level camera screen on a regular iPhone, with flat-drawn controls fully wired: crank, focus knob with AF, shutter and aperture wheels, two-stage release, loupe, rewind, meter window, and a square mirrored ground glass. Also the Shelf, the new launch flow, and `MechanismHaptics` (Core Haptics patterns). The camera screen is the first to set three things: `RenderSettings.exposureRequest`, `lockDaylightWhiteBalance = true`, and `kelvin = roll.stock.balance.renderKelvin`. | 6.1 (Shelf, launch), 6.2, 6.3, 6.9 |
| 3 | *to write* | Duo layouts: half-folded, open and outer screen, driven by `onHingeChange` and `reservedRegions`. Verified on the Duo simulator and the owner's Duo. | 6.5, 6.6 |
| 4 | *to write* | The relief and material rendering (Metal `layerEffect` shading, a light that follows the phone's tilt) and the mechanism sounds. | 6.3 (sound), 6.4 |
| 5 | *to write* | The gallery as rolls: the "Latitude Rolls" folder, a per-roll album, contact sheets, and "Before rolls". | 6.1 (Photos), 6.7 |
| 6 | *to write* | Camera Control press and slide, deleting the old UI and dead code, the Settings cleanup, and a `HANDOVER.md` rewrite. | 5 (removed), 6.8, 6.9 |

Phases 3–5 can be built in any order once phase 2 lands. Phase 6 comes last.

**Inserted 7 Nov 2026:** Camera styles, with all ten control designs selectable in Settings and Thumb Arc as the default. Spec `2026-11-07-camera-styles-design.md`, plan `2026-11-07-camera-styles.md`. This takes in phase 2's iPhone camera screen and phase 3's Duo layouts for the Waist Level screen.
