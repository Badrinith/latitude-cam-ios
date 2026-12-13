# Latitude 2 — Phase 8B: HDR on the screen Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** On a phone with an HDR screen, the editor and the viewfinder show the HDR picture: the same picture as the HDR export (8A), with highlights brighter. A new Settings page, Display and HDR, holds one switch, "HDR on screen", on by default.

**Architecture:**
- **Built on 8A, merged at 0aea7d0.** The develop kernel already computes the per-pixel HDR gain `g`, from 1 to 2^`HDRGain.headroomStops`. In `Display.hdr` it writes `g` into alpha.
- **A third display mode, `.screen`.** The kernel computes `g` as in `.hdr` and writes the finished pixel in linear light, multiplied by `g`. The result is extended linear Display P3, ready for an HDR layer. It is still one renderer: `.screen` is the `.sdr` pixel, decoded and lifted.
- **The system fits it to the screen.** With the switch on, the editor's and viewfinder's Metal layers are set up as follows (iOS 26):
  - pixel format rgba16Float;
  - colour space extended linear Display P3;
  - `preferredDynamicRange = .high`;
  - `contentsHeadroom = 4`.

  Core Animation tone-maps the drawable to the headroom the screen has at that moment, and to SDR on a screen without HDR. The app does not track headroom.
- **With the switch off, everything is exactly as today:** the same layer formats, colour spaces and pixels.

**Tech Stack:** Swift 6, Metal compute, Core Animation (CAMetalLayer), SwiftUI, XCTest.

**Spec:** `docs/superpowers/specs/2026-11-29-latitude-2-design.md`:
- §2: "the HDR screen";
- §8 stage 6: one display transform to SDR or HDR;
- §13: Settings' categories, "display and HDR" among them;
- §16 item 8: the 8A/8B split.

## Decisions

**Owner, 2026-12-12:**
- **One switch, on.** Display and HDR holds one switch, "HDR on screen", on by default. The editor and the viewfinder both follow it. Off shows the normal picture everywhere.
- **Editor and viewfinder only.** The gallery, the frame viewer, thumbnails and the loupe stay SDR for now.

## Builder's calls

Each call says what it costs if it is wrong.

1. **`Display.screen`.**
   - In `.screen`, the kernel computes `g` exactly as in `.hdr`. It writes `float4(srgbDecode(saturate(encoded)) * gain, 1.0)`. Here `srgbDecode` is the exact inverse of the existing `srgbEncode`, added beside it in Develop.metal.
   - `DevelopParams` gets `uint screen`, which is 1 in `.screen`. It is appended after `hdrStops` in both the Swift and Metal structs. `hdrStops` is `HDRGain.headroomStops` in both `.hdr` and `.screen`.
   - `.sdr` and `.hdr` output are unchanged bit for bit.
   - Cost if wrong: the screen and the file disagree. Both come from the same `gain`, so they can differ only by the decode.
2. **The layer, in one helper.** `ScreenRange.apply(to layer: CAMetalLayer, hdr: Bool, sdrFormat: MTLPixelFormat)` lives in a new app file, `Latitude2/App/Screen/ScreenRange.swift`.
   - **On:** `pixelFormat = .rgba16Float`, `colorspace = extendedLinearDisplayP3`, `preferredDynamicRange = .high`, `contentsHeadroom = exp2(HDRGain.headroomStops)`.
   - **Off:** `pixelFormat = sdrFormat`, `colorspace = displayP3`, `preferredDynamicRange = .standard`, `contentsHeadroom = 0`.
   - `toneMapMode` keeps its default, automatic.
   - Each layer passes its own SDR format: the viewfinder `.bgra8Unorm`, the editor `.rgba16Float`, the front mirror `.bgra8Unorm`.
   - Cost if wrong: a layer stays HDR (battery) or stays SDR (no glow). The tests pin both states.
3. **The setting.**
   - `Preferences.hdrOnScreen: Bool`, stored under the key `"latitude2.hdrOnScreen"`. A missing key reads true.
   - Settings gets a category `.display`, titled "Display and HDR", with the SF Symbol "sun.max", placed right after `.frontScreen`. Its summary reads "HDR on" or "HDR off".
   - Its page has one Toggle, "HDR on screen", with this footnote under it: "Bright highlights in the editor and viewfinder shine brighter, as they will in an HDR export. Off uses less battery."
4. **Live switching.**
   - The camera and editor screens read `Preferences.hdrOnScreen` when they appear, the same way `frontScreen` is read (CameraScreen.swift, around line 260). They pass `hdr: Bool` to `EditorCanvas`, `ViewfinderView` and `FrontMirrorView`.
   - `updateUIView` applies `ScreenRange` again and tells the renderer:
     - `EditorRenderer.hdr`: setting it redraws.
     - `ViewfinderRenderer.setHDR(_:)`: kept in its locked state and read per frame in the claim.
   - A frame claimed under the old value may draw once into the new format. Compute writes accept both formats, so that is harmless.
5. **Zebras.**
   - When `hdr` is on, the viewfinder still develops `.sdr` into `developed`. The zebra pass gets a `linear` flag and writes `srgbDecode(c)`, unlifted, so zebras mark highlights on the normal picture.
   - Without zebras, the viewfinder develops `.screen` straight into the drawable.
   - Cost if wrong: zebra frames look dimmer in the highlights than other frames. That is intended.
6. **The front mirror.**
   - `FrontMirrorView` applies `ScreenRange` with the same `hdr`.
   - `FrontMirror.copy` already skips a frame whose size differs from its target's. It now also skips one whose pixel format differs, which covers the frame or two after a switch.
7. **Untouched, and SDR:**
   - the loupe (`LensView`) and viewfinder snapshots;
   - `EditorRenderer`'s offscreen picture (around line 189);
   - the gallery, the frame viewer and thumbnails.

## Global Constraints

- iOS 26 minimum, Swift 6, strict concurrency. No new dependencies.
- **With "HDR on screen" off, the app is exactly as today:** the same layer setup and the same pixels. Every existing test passes untouched.
- **`.sdr` and `.hdr` renders are unchanged bit for bit,** including every digest test and 8A's HDR export tests.
- **One renderer.** `.screen` is the `.sdr` pixel, decoded and multiplied by the same `gain` as `.hdr`.
- **Every control** is 44 pt or larger and labelled for VoiceOver.
- **Copy is exact:**
  - "Display and HDR";
  - "HDR on" / "HDR off";
  - "HDR on screen";
  - the footnote in call 3.
- **Commits:**
  - Use plain "Latitude 2: …" subjects, with no attribution lines.
  - Add files by path, and never amend.
  - Never touch `design/ten-decks.html` or `.serena/`.
- Never open, copy or describe `Packages/LatitudeKit/Tests/Fixtures/sensor.dng`.
- App tests run only on the Duo 2 simulator (`id=C0CA58BA-3800-4CD0-A185-7C9E60BA77A7`), one xcodebuild at a time.
- New app source files need `xcodegen generate --spec Latitude2/project.yml`.

## Review Focus

1. **Off is today.** With the switch off, each layer's pixel format, colour space, dynamic range and headroom match today's, and the viewfinder's pixels are unchanged. Tests: Task 3's `testOffIsTodaysLayer` and `testViewfinderOffIsSDR`.
2. **Midtones match on screen.** Where `g` is 1, a `.screen` pixel equals the `.sdr` pixel decoded, within 1e-3. Only highlights go above 1. Test: Task 1's `testScreenMidtonesAreTheNormalPicture`.
3. **Switching while the camera runs.** Flipping the switch while frames arrive never crashes and never blits between mismatched formats; the next frames follow the new setting. Tests: Task 3's `testViewfinderFollowsTheSwitch` and `testMirrorSkipsAMismatchedFrame`.
4. **The front screen keeps working in HDR.** The mirror's layer takes the same format as the viewfinder's, so frames still copy. Test: Task 3's `testMirrorMatchesTheViewfinder`.
5. **A screen without HDR.** With the switch on, the system tone-maps to SDR, and nothing in the app needs the screen's headroom. The simulator cannot show this, so the owner checks it on the phone at low and high brightness and in Low Power Mode.

---

### Task 1: The screen rendition

**Files:**
- Modify:
  - `Packages/LatitudeKit/Sources/LatitudeKit/RenderGraph.swift`: `Display.screen` and `DevelopParams.screen`;
  - `Packages/LatitudeKit/Sources/LatitudeKit/Shaders/Develop.metal`: `srgbDecode` and the `.screen` write.
- Test: `Packages/LatitudeKit/Tests/LatitudeKitTests/HDRScreenTests.swift`

**Interfaces:**
- Consumes, all from 8A: `HDRGain`, `Display`, and `display:` on `RenderGraph.encode/render` and `Developer.encode`.
- Produces: `Display.screen`.

- [ ] **Step 1: Write the failing tests**
  - `testScreenMidtonesAreTheNormalPicture`: on a mid-grey patch, `.screen` RGB equals the sRGB-decoded `.sdr` RGB within 1e-3, and alpha is 1.
  - `testScreenHighlightsAreLifted`: on a patch at Y ≥ 2 × the recipe's white, `.screen` RGB equals the decoded `.sdr` RGB × 4 within 1e-2, and is above 1.
  - `testScreenIsTheHDRRendition`: on a ramp, `.screen` RGB equals the decoded `.sdr` RGB × the `.hdr` alpha, within 1e-3 everywhere.
  - `testScreenBorderDoesNotGlow`: with the white border on, the border pixels are within 1e-3 of the decoded `.sdr` value.
  - `testSDRAndHDRAreUnchanged`: the existing `.sdr` digest tests and 8A's `.hdr` alpha tests still pass with their stored expected values. Do not compare a re-render through the new code with itself.
- [ ] **Step 2: Run** `cd Packages/LatitudeKit && swift test --filter HDRScreenTests`. Expected: FAIL, because `.screen` doesn't exist.
- [ ] **Step 3: Implement** call 1.
- [ ] **Step 4: Run** the filter, then `swift test`. Expected: PASS, with every older test unchanged.
- [ ] **Step 5: Commit** "Latitude 2: a screen rendition, the picture in linear light with its highlights lifted".

### Task 2: Display and HDR in Settings

**Files:**
- Modify:
  - `Latitude2/App/Library/Preferences.swift`: `hdrOnScreen`;
  - `Latitude2/App/Library/SettingsScreen.swift`: the `.display` category, with its summary, icon and page.
- Test: `Latitude2/Tests/PreferencesTests.swift` and `Latitude2/Tests/SettingsScreenTests.swift`, following their existing patterns.

**Interfaces:**
- Produces: `Preferences.hdrOnScreen: Bool`, which Task 3's screens read.

- [ ] **Step 1: Write the failing tests**
  - `testHDROnScreenIsOnByDefault`: with fresh defaults, `Preferences.hdrOnScreen == true`.
  - `testHDROnScreenIsKept`: set it false and it reads false; set it true and it reads true.
  - `testDisplayAndHDRIsACategory`: the categories include `.display`, right after `.frontScreen`, titled "Display and HDR". Its summary is "HDR on" by default and "HDR off" when off.
  - `testHDROnScreenSwitch`:
    - the page shows a toggle labelled "HDR on screen", at least 44 pt tall and reachable by VoiceOver;
    - the footnote's exact text is shown;
    - toggling it writes `Preferences.hdrOnScreen`.
- [ ] **Step 2: Run** the app tests (Duo 2). Expected: FAIL, because `hdrOnScreen` and `.display` don't exist.
- [ ] **Step 3: Implement** call 3, built the way the front screen's category and toggle are.
- [ ] **Step 4: Run** the app tests. Expected: PASS.
- [ ] **Step 5: Commit** "Latitude 2: Settings' Display and HDR, with HDR on screen".

### Task 3: The editor and viewfinder show HDR

**Files:**
- Create: `Latitude2/App/Screen/ScreenRange.swift`
- Modify:
  - `Latitude2/App/Editor/EditorCanvas.swift` and `EditorRenderer.swift`;
  - `Latitude2/App/Viewfinder/ViewfinderView.swift`, `ViewfinderRenderer.swift`, `Zebra.swift` and `FrontMirror.swift`;
  - the screens that host them, which pass `hdr` from `Preferences.hdrOnScreen`: `CameraScreen.swift` and the editor's screen.
- Test: `Latitude2/Tests/HDRScreenLayerTests.swift`, plus additions to the existing viewfinder and editor renderer tests where their helpers fit.

**Interfaces:**
- Consumes: `Display.screen` (Task 1) and `Preferences.hdrOnScreen` (Task 2).
- Produces:
  - `ScreenRange.apply(to:hdr:sdrFormat:)`;
  - `EditorRenderer.hdr`;
  - `ViewfinderRenderer.setHDR(_:)`;
  - `hdr:` on `EditorCanvas`, `ViewfinderView` and `FrontMirrorView`.

- [ ] **Step 1: Write the failing tests**
  - `testOnIsAnHDRLayer`: after `apply(hdr: true)`, the layer has:
    - `pixelFormat == .rgba16Float`;
    - colour space name `extendedLinearDisplayP3`;
    - `preferredDynamicRange == .high`;
    - `contentsHeadroom == 4`.
  - `testOffIsTodaysLayer`:
    - after `apply(hdr: false, sdrFormat: .bgra8Unorm)`, the layer is `.bgra8Unorm`, `displayP3`, `.standard`, headroom 0;
    - switching on and then off again ends in the same state.
  - `testViewfinderShowsHDR`: with `setHDR(true)`, a bright synthetic frame drawn into an rgba16Float target has values above 1 in its highlights. Mid-grey stays within 1e-2 of the decoded SDR draw.
  - `testViewfinderOffIsSDR`: with `setHDR(false)`, a draw into a `.bgra8Unorm` target matches today's draw exactly.
  - `testViewfinderFollowsTheSwitch`: draw with HDR on, switch it off, and draw again. The second draw is SDR, with no crash and no Metal validation error.
  - `testZebrasStayUnlifted`: with zebras and HDR on, the drawn highlights are at most 1, and the zebra stripes are still present.
  - `testEditorShowsHDR`: with `hdr = true`, `EditorRenderer` draws a bright negative's highlights above 1. With `hdr = false` it draws exactly as today.
  - `testMirrorMatchesTheViewfinder`: for each value of `hdr`, `FrontMirrorView`'s layer gets the same format as the viewfinder's.
  - `testMirrorSkipsAMismatchedFrame`: `FrontMirror.copy` with a source whose format differs from the target's presents nothing and does not crash.
- [ ] **Step 2: Run** the app tests (Duo 2). Expected: FAIL, because `ScreenRange` doesn't exist.
- [ ] **Step 3: Implement** calls 2 and 4–7.
- [ ] **Step 4: Run** the app tests, then the Release build (`generic/platform=iOS`). Expected: PASS, and exit 0.
- [ ] **Step 5: Commit** "Latitude 2: the editor and viewfinder show HDR".
