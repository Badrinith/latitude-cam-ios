# Aperture in Every Design Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development.

**Goal:** In Pro, every camera design offers the variable aperture of the iPhone 18 Pro / Pro Max lenses.

**Spec:** owner 2026-12-12, "include aperture control for the latest iPhone 18 Pro and Pro Max. it has variable aperture". Camera support already exists; this is the designs only.

## Global Constraints

- No changes to capture, CameraFeed, ControlsModel exposure logic or LatitudeKit. Values step only through ControlsModel.
- Targets ≥ 44 pt inside the safe area; VoiceOver; Dynamic Type; Reduce Motion; haptics setting; `Leaf { }`; no repeating timers.
- A lens with a fixed aperture (one stop) shows no aperture key in designs that hide keys; Classic is unchanged.
### Task 1: Aperture in every design (owner 2026-12-12: "include aperture control for the latest iPhone 18 Pro and Pro Max. it has variable aperture")

The camera already drives the variable aperture (`CameraFeed` iOS 27 path, `DeviceApertureCapability`, `CameraLimits.apertureStops`,
`ExposureAbilities.hasVariableAperture`), and Classic and Loaded already offer the aperture key. Pop, Sheet, Strata, Wellglass and
Drop do not (Strata shows the EV ruler when aperture is lit).

**Files:** the five designs' screens/layouts and their tests; no camera or `ControlsModel` logic changes.

- [ ] Audit each design: where does it list Pro keys? Record in the report which ones lack aperture.
- [ ] In Pro, every design offers aperture when the lens has more than one aperture stop (variable), and hides it when the lens is
  fixed (no dead key). Values step through `ControlsModel` like the other keys; the readout shows ƒ-numbers; VoiceOver says "Aperture
  ƒ1.8". Strata's Light sheet shows an aperture ruler when aperture is lit.
- [ ] Test the show/hide rule as a pure function per design (variable vs fixed stops). Simulate a variable lens in tests via
  `CameraLimits` with several `apertureStops`; check the SyntheticFeed can be given several stops for screenshots.
- [ ] Full suite; screenshots of each design in Pro with aperture lit (synthetic variable lens); commit `Aperture in every design`.
