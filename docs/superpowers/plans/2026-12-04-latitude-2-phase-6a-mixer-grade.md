# Latitude 2 — Phase 6A: Mixer and Grade Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Add the editor's Mixer group (eight colours, each with hue, saturation and brightness, edited in OKLCH) and Grade group (shadow, midtone and highlight wheels and a balance), saved in the recipe and rendered by the one render graph.

**Architecture:**
- The recipe gains two nested values, `mixer` and `grade`. They follow the `ToneCurves` pattern: unknown fields are kept, and a missing key reads as neutral.
- The render graph gains two per-pixel steps in stage 5, after Colour, with the black-and-white mix moved between them: Mixer, then mono, then Grade.
  - Both steps work in OKLab. The OKLab matrices are computed in Swift and handed to the shader, so the CPU and the GPU share one definition.
  - Each step is skipped when neutral, so every existing picture stays bit-identical.
- The editor gains two groups. The group row becomes a horizontal scroll.

**Tech Stack:** Swift 6, SwiftUI, Metal, XCTest. LatitudeKit holds the render work and the app holds the editor UI.

**Spec:** `docs/superpowers/specs/2026-11-29-latitude-2-design.md`:
- §7.5, the recipe;
- §8, stage 5;
- §11, the Mixer and Grade rows and the OKLCH call;
- §14, the visual language;
- §16, phase 6.

Phase 6 is split by the builder, recorded in §16:

| Plan | Groups |
|---|---|
| 6A | Mixer and Grade (this plan) |
| 6B | Detail and Optics |
| 6C | Crop |
| 6D | Effects |

Each later plan finishes whole groups. 6B and 6C need neighbourhood and geometry work that 6A does not.

The mockup is `design/latitude-2-editor.html`. Its band list, slider ranges and panel order are used here.

## Global Constraints

- iOS 26 minimum; Swift 6 language mode; no new package dependencies.
- The recipe keeps unknown fields at every level. A known field that is missing reads as its neutral value. A known field that is mistyped makes the whole recipe `RecipeError.notARecipe` (or `.fromTheFuture` for a newer version), as today.
- `RecipeFormat.version` becomes **4**.
- Neutral is bit-exact. A recipe whose mixer and grade are neutral renders exactly as before. The shader skips each new step at its identity, as it does for the curve.
- Stage order (spec §8, stage 5): Light, then Colour, then **Mixer**, then black-and-white mono, then **Grade**, then the display transform. Mixer comes before mono, so it works as a black-and-white filter mixer. Grade comes after mono, so it tones black and white.
- Every control:
  - uses Liquid Glass, as the existing editor keys do;
  - has a touch target of at least 44 pt;
  - has an accessibility label and value;
  - uses amber only for the selected item;
  - resets to neutral on a double tap.
- Copy is plain, short English. Where this plan gives exact copy, use it verbatim.
- Visual polish is out of scope. The owner redesigns the controls after main development. Build working, accessible controls in the existing editor style.
- Never read, open, copy or describe `Packages/LatitudeKit/Tests/Fixtures/sensor.dng`.
- Git:
  - Add files by path. No attribution lines.
  - Never push, amend or rebase.
  - Never touch `design/ten-decks.html` or `.serena/`.
- Package tests: `cd Packages/LatitudeKit && swift test --filter <Class>`.
- App tests: `xcodegen generate --spec Latitude2/project.yml >/dev/null && xcodebuild test -project Latitude2/Latitude2.xcodeproj -scheme Latitude2 -destination 'platform=iOS Simulator,id=9A7E1FBC-82AC-44B1-A123-160B209203FD' -derivedDataPath Latitude2/build -only-testing:Latitude2Tests/<Class> 2>&1 | grep -E "Executed|error:|TEST (SUCCEEDED|FAILED)"`. Run one xcodebuild at a time. Never `simctl shutdown all`.

## Review Focus

1. **A recipe from an older build (format 3), with no `mixer` or `grade`.** It opens with both neutral, renders exactly as before, and is written back as format 4 with its unknown fields kept. Tests: Task 1, plus the bit-exact test in Task 2.
2. **A grey or nearly grey pixel under a strong Mixer edit.** Greys have no reliable hue, so they must not shift colour or brightness. Test in Task 2 (`testMixerLeavesGreysAlone`).
3. **Extreme and blown pixels (65504, zero, negative after white balance).** These must come out finite, with no NaN from the cube root or `atan2`. Test in Task 2.
4. **A hue edit wrapping past 0° and 360° (Magenta to Red).** The bands next to the 0° seam must blend smoothly. Test in Task 2 (`testBandsBlendAcrossTheSeam`).
5. **Dragging a wheel's puck past the rim.** The amount must clamp to 1 and the hue must keep following the finger. Test in Task 3.

---

### Task 1: The recipe's mixer and grade (format 4)

**Files:**
- Create: `Packages/LatitudeKit/Sources/LatitudeKit/MixerGrade.swift`.
- Modify: `Recipe.swift` and `RecipeFormat.swift`.
- Test: `Packages/LatitudeKit/Tests/LatitudeKitTests/RecipeTests.swift`.

**Interfaces:**
- Produces:
  - `public enum MixerBand: String, CaseIterable, Sendable`, with cases `red, orange, yellow, green, aqua, blue, purple, magenta` in that order. The raw value is the JSON key.
    - `var title: String`: "Red", "Orange", "Yellow", "Green", "Aqua", "Blue", "Purple", "Magenta".
    - `var hue: Double`: the band's centre in OKLCH degrees. The values are `29, 60, 110, 142, 195, 264, 300, 328`.
  - `public struct MixerShift: Codable, Equatable, Sendable { public var hue = 0.0, saturation = 0.0, brightness = 0.0 }`. Each value is -1...1. A missing key reads as 0. Unknown keys are kept in `unknown`.
  - `public struct Mixer: Codable, Equatable, Sendable`:
    - `public subscript(_ band: MixerBand) -> MixerShift { get set }`;
    - `public var isNeutral: Bool`;
    - `public static let neutral`;
    - `unknown: [String: JSONValue]`.
    - In JSON it is an object keyed by band raw value. A missing band reads as neutral.
  - `public struct GradeWheel: Codable, Equatable, Sendable { public var hue = 0.0; public var amount = 0.0 }`:
    - `hue` is in OKLCH degrees, 0..<360.
    - `amount` is 0...1.
    - It has `unknown`.
  - `public struct Grade: Codable, Equatable, Sendable { public var shadows, midtones, highlights: GradeWheel; public var balance = 0.0 }`:
    - `balance` is -1...1.
    - It has `isNeutral` (all amounts 0 and balance 0), `static let neutral` and `unknown`.
  - `Recipe.mixer: Mixer = .neutral` and `Recipe.grade: Grade = .neutral`, under the JSON keys `"mixer"` and `"grade"`. Both are always written.

- [ ] **Step 1: Write the failing tests in `RecipeTests`:**
  - `testFormat4RoundTripsMixerAndGrade`:
    - Set `r.mixer[.red].hue = 0.4`, `r.mixer[.blue].saturation = -1`, `r.grade.shadows = GradeWheel(hue: 264, amount: 0.5)` and `r.grade.balance = -0.3`.
    - Then `XCTAssertEqual(try Recipe(data: r.encoded()), r)`.
    - The JSON object has `"mixer"` and `"grade"`, and its `"version"` is 4.
  - `testAFormat3RecipeOpensWithNeutralMixerAndGrade`:
    - Decode a format-3 JSON with no `mixer` or `grade`.
    - Assert `r.mixer.isNeutral && r.grade.isNeutral`.
    - Re-encoded, the version is 4.
  - `testUnknownMixerAndGradeFieldsAreKept`:
    - Use `"mixer": {"red": {"hue": 0.1, "glow": 2}, "teal": {"hue": 1}}` and `"grade": {"shadows": {"hue": 10, "amount": 0.2, "luma": 1}, "split": true}`.
    - Encode, then decode again.
    - Assert that `glow`, `teal`, `luma` and `split` are all still present, with their values.
  - `testAMistypedMixerIsNotARecipe`: with `"mixer": {"red": {"hue": "lots"}}`, decoding throws `RecipeError.notARecipe`. The same holds for `"grade": 3`.
  - `testAMissingBandOrFieldReadsNeutral`: with `"mixer": {"red": {"saturation": 0.5}}`, `mixer[.red].hue == 0` and `mixer[.green].isNeutral`.
- [ ] **Step 2:** Run `swift test --filter RecipeTests`. The new tests fail to compile.
- [ ] **Step 3:** Implement `MixerGrade.swift`, add the two `Recipe` fields, and bump `RecipeFormat.version` to 4.
  - Use the `fileprivate init?(json:)` / `unknown` pattern from `ToneCurves`.
  - `Recipe.init(from:)` lifts `"mixer"` and `"grade"` the way it lifts `"curve"`.
  - Give `MixerShift` an `isNeutral`.
- [ ] **Step 4:** Run `swift test --filter RecipeTests`. Every test passes, old and new.
- [ ] **Step 5:** Commit: `git add` the three source files and the test file, then commit `"Latitude 2: the recipe gains a mixer and a grade (format 4)"`.

### Task 2: Mixer and Grade in the render graph

**Files:**
- Create: `Packages/LatitudeKit/Sources/LatitudeKit/OKLab.swift`.
- Modify: `RenderGraph.swift` and `Shaders/Develop.metal`.
- Test: `Packages/LatitudeKit/Tests/LatitudeKitTests/RenderGraphMixerGradeTests.swift` (new). Use the `image` / `develop` helper pattern of `RenderGraphToolsTests`, with grain off.

**Interfaces:**
- Consumes: Task 1's `Mixer`, `Grade` and `MixerBand.hue`.
- Produces:
  - `public enum OKLab`:
    - `static let fromLinearP3: simd_float3x3`: linear Display P3 to LMS. It is computed as the OKLab M1 matrix times `GamutFit.p3ToSRGB`.
    - `static let toLab: simd_float3x3`: the OKLab M2 matrix, applied to cube-rooted LMS.
    - `static func lab(_ p3: SIMD3<Float>) -> SIMD3<Float>`, giving L, a and b.
    - `static func p3(_ lab: SIMD3<Float>) -> SIMD3<Float>`, its inverse, using `simd_inverse` of both matrices.
    - `static func lch(_ p3: SIMD3<Float>) -> SIMD3<Float>`, giving L, C and h in degrees 0..<360.
    - The cube root keeps the sign: `copysign(pow(abs(x), 1/3), x)`.
  - These are the constants, with sRGB-linear M1 rows:
    ```
    M1: 0.4122214708 0.5363325363 0.0514459929 / 0.2119034982 0.6806995451 0.1073969566 / 0.0883024619 0.2817188376 0.6299787005
    M2: 0.2104542553 0.7936177850 -0.0040720468 / 1.9779984951 -2.4285922050 0.4505937099 / 0.0259040371 0.7827717662 -0.8086757660
    ```
  - `DevelopParams` gains:
    - `toLMS`, `toLab`, `fromLab` and `fromLMS`, each a `simd_float3x3`;
    - `mixerOn: UInt32`;
    - `gradeOn: UInt32`;
    - `gradeBalance: Float`;
    - `gradeShadows`, `gradeMidtones` and `gradeHighlights`, each `SIMD4<Float>` holding the OKLab a/b offset in `.xy` (`.zw` unused).
  - The eight bands go in buffer index 2 as `[SIMD4<Float>]`. `.x` is the band centre in radians, and `.y`, `.z` and `.w` are the hue, saturation and brightness shifts.

**The algorithm.** This is shader stage 5, after the Colour block and the 65504 cap:

1. **Mixer,** run only when `mixerOn`. Convert to OKLCH.
   - Band weights. For hue `h`, find the two neighbouring band centres `c_i` and `c_{i+1}`, going round the circle so Magenta (328°) neighbours Red (29° + 360°). Take `t = (h − c_i) / (c_{i+1} − c_i)`. Then `w_{i+1} = smoothstep(0, 1, t)` and `w_i = 1 − w_{i+1}`. Every other weight is 0.
   - Grey guard: `g = smoothstep(0.0, 0.04, C)`.
   - `h += g · Σ w·hueShift · 30°`.
   - `C *= max(0, 1 + g · Σ w·satShift)`.
   - `L *= exp2(g · Σ w·brightShift · 0.5)`.
   - Convert back, then `max(rgb, 0)` and cap at 65504.
2. **Mono,** the existing line, moved here.
3. **Grade,** run only when `gradeOn`.
   - `s = log2(max(Y, 1e-6) / 0.18) − 2·balance`.
   - `wS = 1 − smoothstep(−4, 0, s)`, `wH = smoothstep(0, 3, s)` and `wM = max(0, 1 − wS − wH)`.
   - In OKLab: `ab += wS·shadows.xy + wM·midtones.xy + wH·highlights.xy`.
   - Each wheel's offset is `amount · 0.06 · (cos hue, sin hue)`, computed on the CPU.
   - Then convert back, `max(rgb, 0)`, and cap at 65504.

- [ ] **Step 1: Write the failing tests:**
  - `testNeutralMixerAndGradeAreBitExact`: `develop` a row of 16 seeded random linear colours, `0...4` per channel, with `Recipe.neutral`. Do the same with a recipe whose mixer and grade were set then set back to neutral. The two must be equal, with `XCTAssertEqual` on the floats.
  - `testOKLabRoundTrips`: for P3 primaries, white, mid grey and `(0.3, 0.1, 0.02)`, `OKLab.p3(OKLab.lab(x))` stays within 1e-5 of `x`. P3 white `(1,1,1)` has `L` within 1e-3 of 1 and `a` and `b` within 1e-3 of 0.
  - `testRedSaturationDownTurnsRedGreyAndLeavesBlue`:
    - With `mixer[.red].saturation = -1`, a saturated red `(0.5, 0.05, 0.04)` comes out with `max − min < 0.01` of its display RGB.
    - A blue `(0.03, 0.06, 0.5)` comes out within 1/255 of the neutral render.
  - `testMixerHueKeepsBrightness`:
    - With `mixer[.red].hue = 1`, a red patch's display RGB differs from neutral by more than 0.05 in some channel.
    - Its OKLab `L`, computed through `OKLab.lab` on the sRGB-decoded display values, stays within 0.02 of the neutral render's.
  - `testMixerLeavesGreysAlone`: with every band at `hue 1, saturation 1, brightness 1`, greys from 0.01 to 2.0 stay within 1/255 of neutral.
  - `testBandsBlendAcrossTheSeam`: with `mixer[.magenta].brightness = 1`, take OKLCH hues 320°, 340°, 355°, 5° and 20°, built as P3 colours of `L 0.6` and `C 0.12` through `OKLab.p3`. Their display brightness gain over neutral falls steadily from 320° to 20°, never going up.
  - `testMixerWorksBeforeMono`:
    - Use the internal `render(_:recipe:stock:…)` with a test stock whose `mono` is `[1,1,1]`.
    - With `mixer[.red].brightness = 1`, a red patch comes out brighter than with a neutral mixer.
    - Both renders stay grey: `max − min < 1/255`.
  - `testShadowWheelTintsShadowsNotHighlights`:
    - With `grade.shadows = GradeWheel(hue: 264, amount: 1)`, a grey at −4 stops comes out with `b − r > 0.02`.
    - A grey at +2 stops stays within 2/255 of neutral.
  - `testBalanceMovesTheSplit`: with only the highlight wheel set (hue 60, amount 1), a mid grey's tint grows as `balance` goes −1, then 0, then 1. The tint is `r − b`.
  - `testGradeTonesBlackAndWhite`: on the mono test stock, `grade.highlights = GradeWheel(hue: 60, amount: 1)` makes a +1 stop grey come out with `r > b`.
  - `testExtremesStayFinite`: inputs `65504`, `0`, `(-0.01, 0.2, 0.3)` and `(1e-6, 0, 0)` all come out finite, with every band and wheel at full.
- [ ] **Step 2:** Run `swift test --filter RenderGraphMixerGradeTests`. The tests fail.
- [ ] **Step 3:** Implement `OKLab.swift`, the `DevelopParams` fields, the band buffer and the shader steps above.
  - Keep the Swift and Metal `DevelopParams` in the same field order.
  - `mixerOn` is `!recipe.mixer.isNeutral` and `gradeOn` is `!recipe.grade.isNeutral`.
  - Clamp every shift to its range on the CPU.
  - When the mixer is off, bind one unread band entry, as the curve table does.
- [ ] **Step 4:** Run `swift test --filter RenderGraphMixerGradeTests`, then the full `swift test`. Everything passes, including `RenderGraphTests`, `RenderGraphToolsTests`, `RenderGraphFilmTests` and `SpeedTests`.
- [ ] **Step 5:** Commit: `git add` the files above, then commit `"Latitude 2: Mixer in OKLCH and Grade wheels in the render graph"`.

### Task 3: The Mixer and Grade groups in the editor

**Files:**
- Create: `Latitude2/App/Editor/GradeWheelView.swift`.
- Modify: `Latitude2/App/Editor/EditorControls.swift` and `Latitude2/App/Editor/EditorScreen.swift`.
- Test: `Latitude2/Tests/EditorScreenTests.swift` and a new `Latitude2/Tests/GradeWheelTests.swift`.

**Interfaces:**
- Consumes: Task 1's `MixerBand`, `Mixer`, `GradeWheel`, `Grade` and the `Recipe` fields; Task 2's `OKLab`, for the swatch and rim colours.
- Produces:
  - `EditorGroup` gains `.mixer` ("Mixer") and `.grade` ("Grade"). The order is now Film, Light, Curve, Colour, Mixer, Grade.
  - `Tool.mixer(_ band: MixerBand) -> [Tool]` returns three signed tools labelled "Hue", "Saturation" and "Brightness", on `\.mixer[band].hue`, `\.mixer[band].saturation` and `\.mixer[band].brightness`. Each has range -1...1 and step 0.01, and reads like the other signed tools ("+12").
  - `Tool.tools(.grade)` is `[signed("Balance", \.grade.balance)]`. `Tool.tools(.mixer)` is `[]`, because the panel builds the band's tools itself.
  - `enum GradeWheelMath`:
    - `static func point(hue: Double, amount: Double, radius: CGFloat) -> CGPoint`. The offset is from the centre. 0° is at +x and angles run counter-clockwise on screen, so y is negated.
    - `static func value(at offset: CGPoint, radius: CGFloat, previousHue: Double) -> (hue: Double, amount: Double)`. Amount is `min(1, distance / radius)` and hue is in 0..<360. At the centre it returns `previousHue`, so the hue doesn't jump.

**The panels:**
- **Mixer:**
  - A row of eight round swatches, one per band. Each is filled with its band colour: `OKLab.p3` at `L 0.7`, `C 0.15` and the band hue, drawn in Display P3.
  - The selected swatch has an amber ring. Each swatch has accessibility label = band title and value "Selected" when selected.
  - Under the row are the selected band's three sliders.
  - The selection is `@State`, starting at Red. It is not saved in the recipe.
- **Grade:**
  - Three wheels side by side, titled "Shadows", "Midtones" and "Highlights". Under them is the "Balance" slider.
  - Each wheel is a hue ring with a puck. Dragging the puck sets hue and amount. A double tap sets the amount to 0.
  - A drag is one undo step: begin and end it the way the sliders do.
  - The wheel is one accessibility element:
    - Label: the wheel title. Value: `"Hue 264°, 50%"`, or `"None"` at amount 0.
    - Adjustable: increment and decrement move the amount by 0.05.
    - Two custom actions, "Turn hue left" and "Turn hue right", move the hue by 15°.
- The group row: wrap the existing `HStack` of `GlassKey`s in a horizontal `ScrollView` with no indicators, so all six groups fit at the panel's width. The layout rect is unchanged.

- [ ] **Step 1: Write the failing tests:**
  - In `EditorScreenTests`:
    - Update `testGroupsInTheMockupsOrder` to `["Film", "Light", "Curve", "Colour", "Mixer", "Grade"]`.
    - `testMixerToolsFollowTheBand`:
      - `Tool.mixer(.blue).map(\.label) == ["Hue", "Saturation", "Brightness"]`.
      - Writing 0.5 through the second tool's key path sets `recipe.mixer[.blue].saturation`.
    - `testGradeHasBalance`: `Tool.tools(.grade).map(\.label) == ["Balance"]`.
    - Extend `testEveryRangeHoldsTheNeutralValue` over the new tools.
  - `GradeWheelTests`:
    - `testPointAndValueRoundTrip`: for hues 0, 90, 200 and 359, and amounts 0.25 and 1, `value(at: point(...))` gives back the hue within 0.01° and the amount within 1e-6.
    - `testUpIsNinetyDegrees`: `point(hue: 90, amount: 1, radius: 50)` is `(0, -50)` within 1e-9.
    - `testPastTheRimClampsAmount`: `value(at: CGPoint(x: 0, y: -500), radius: 50, previousHue: 0)` is `(90, 1)`.
    - `testCentreKeepsThePreviousHue`: `value(at: .zero, radius: 50, previousHue: 200)` is `(200, 0)`.
- [ ] **Step 2:** Run `EditorScreenTests` and `GradeWheelTests`. They fail.
- [ ] **Step 3:** Implement the groups, the `Tool` additions, `GradeWheelMath`, `GradeWheelView`, both panels and the scrolling group row.
- [ ] **Step 4:** Run `EditorScreenTests`, `GradeWheelTests`, `EditorModelTests` and `SmokeTests`. All pass.
  - Then check once in the simulator: open the editor on a frame (the existing editor demo entry), go to Mixer and to Grade, and take a simulator screenshot.
  - Say what was seen. The six groups scroll, the swatches and wheels draw, and moving a slider changes the picture.
- [ ] **Step 5:** Commit: `git add` the files above, then commit `"Latitude 2: the editor's Mixer and Grade"`.

**After Task 3:** the controller runs the whole-branch review, then builds Release and installs on the Duo for the owner's check:
- Mixer: turn Blue's saturation down on a sky, and move Red's hue on skin. Brightness should hold.
- Mixer on a black-and-white stock: Red brightness lightens red things.
- Grade: cool shadows with warm highlights, then move Balance.
- Copy and paste a recipe with Mixer and Grade into another frame. Undo and redo.
- Open a photo edited before this build. It looks the same as before.
