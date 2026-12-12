# Latitude 2 — Phase 7A: Masks by Brightness, Colour and Brush Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** The editor's Masks group. A mask selects part of the picture by brightness, by colour or by brush strokes, and the local tools change only that part. Masks are saved in the recipe and rendered by the one render graph, the same on screen as in a tiled full-size export.

**Architecture:**
- **Nothing is built yet.** At ec25c85 there is no mask in the recipe, the shaders or the editor.
- **The recipe** gains one list, `masks`, of at most 8 that render. Each mask holds its selection, an invert flag, an amount, and `local`: deltas on top of the base recipe's local tools. The format becomes 8.
- **One kernel pass, two or more developments per pixel.** `develop`'s stages from white balance to the Curve move into one function, `developCore`. The kernel runs it once with the base settings, measures each mask on that result, runs it again with base + mask settings wherever the mask's weight is above 0, and adds the weighted differences. The date stamp, grain and the border then run once, after the blend.
- **Detail inside a mask** (clarity, texture, dehaze, sharpen) needs neighbours. Each such mask gets its own run of the existing `SpatialPass.encode`, with the base recipe plus the mask's deltas, into its own texture. The kernel reads that texture for that mask's development.
- **Brush strokes** are kept in normalised upright-source coordinates, before the crop. Each render rasterises them on the GPU into a fixed 2048-texel mask texture. The kernel maps each output pixel back through the crop's homography to read it. So the screen-size editor and a tiled 48 MP export read the same mask at the same place.

**Tech Stack:** Swift 6, SwiftUI, Metal (the existing `develop` and `SpatialPass` kernels, plus one small render pipeline for the brush), XCTest.

**Spec:** `docs/superpowers/specs/2026-11-29-latitude-2-design.md`:
- §11 table: the Masks row ("By brightness, colour, depth, subject, brush. Any tool can be applied inside a mask"), read with the owner's 2026-12-12 local set (builder's call 1);
- §11 "Always present" and "Double-tap a control to reset it";
- §8: stage order, grain sized against the frame, all full-size work tiled, develop for screen under 100 ms;
- §7.5: the recipe rules;
- §14: VoiceOver, every control has a name and a value;
- §15: one renderer; layout (touch targets at least 44 pt, nothing in the home-bar area);
- §16: phase 7 (7A).

## Builder's calls

Each call says what it costs if it is wrong.

1. **The local set (owner, 2026-12-12).** Inside a mask these work: Light (exposure, contrast, highlights, shadows, whites, blacks), Colour (temperature, tint, vibrance, saturation), Curve, and Detail's clarity, texture, dehaze and sharpen. Film, Crop, Effects, Optics, Mixer, Grade, noise reduction and grain stay whole-picture. This narrows the spec's "any tool", and the spec now says so.
2. **Phase 7 is three plans.** 7A, this plan: masks by brightness, colour and brush. 7B: subject and depth masks with Apple's on-device recognition, labelled in the app, plus saving depth at the shutter (today `CameraFeed.swift` saves none). 7C: Retouch (heal, clone, dust removal, brush size), nothing generative. 7B adds mask kinds, so it bumps the format again.
3. **A mask measures what the user sees of the base picture.** That is the base development's display-encoded value after the Curve, before the date stamp, grain and border.
   - Brightness is the P3 luminance of the encoded values, 0…1.
   - Colour is the OKLCH hue of the decoded values, with the Mixer's grey guard (`smoothstep(0, 0.04, C)`), so greys are never picked.
   - Every mask measures the base, never another mask's result, so the order of masks does not matter.
   - Cost if wrong: one line per kind in the kernel.
4. **Masks add.** `encoded = saturate(base + Σ wᵢ · (variantᵢ − base))`. One mask is a plain mix; where two overlap, their changes add. Cost if wrong: one line.
5. **Grain, the date stamp and the border run once, after the blend.** The light leak, dust, vignette, Mixer and Grade sit inside `developCore`, so every variant carries them identically. Glow sits in the pre-pass, so a Detail variant computes its own glow.
6. **Brush coordinates.**
   - A stroke point is `CropGeometry.source(ofOutput:)` of the touched canvas point, divided by the upright full size. That is before the crop, turns, flip, straighten and perspective, so a stroke stays on the same part of the picture through all of them.
   - The radius is a fraction of the source's long edge, so a dab stays round.
   - The kernel finds a pixel's mask by `q = H · framePos` (identity without a crop), `uv = q / sourceSize`. Outside 0…1 the brush reads 0.
   - It does not follow the Distortion slider (`q = radial(H p)`), which moves the picture under a stroke by at most a few percent at the corners. Editor and export agree either way, since both use H alone. Cost if wrong: one radial step in the kernel.
7. **The brush raster** is `r8Unorm`, 2048 texels on the source's long edge, drawn every render by instanced dabs. There is no cache.
   - Paint: `dst + a(1 − dst)`. Erase: `dst(1 − a)`. Here `a = flow × falloff`, and falloff is `1 − smoothstep(r(1 − feather), r, d)` with at least one texel of edge.
   - Dabs fall every `max(0.25 r, 1 texel)` along each segment, at most 65,536 a mask.
   - shortcut: 2048 texels makes a feather-0 edge about 12 px soft at 48 MP. Upgrade by rasterising per tile when someone needs hard brush edges.
8. **At most 8 masks render.** The kernel binds two fixed arrays of 8 textures (variants at 2…9, brushes at 10…17, with source and target 0 and 1). That stays well under Metal's 31 per stage. Each mask can cost one more `developCore` per pixel. A recipe file may hold more: all of them round-trip, and the renderer uses the first 8. The editor's Add keys stop at 8. Cost if wrong: two array sizes.
9. **Selections, with the fewest controls that work:**
   - Brightness: `low`, `high` and `feather`. The weight is `smoothstep(low − f, low, Y) · (1 − smoothstep(high, high + f, Y))` with `f = max(0.5 · feather, 0.001)`. `low > high` swaps them.
   - Colour: `hue` 0…360°, `range` 1…90° (half-width) and `feather`. The weight is `1 − smoothstep(range · (1 − max(feather, 0.01)), range, Δh)` times the grey guard.
   - There is no chroma or luminance limit on Colour and no eyedropper.
10. **Local deltas:**
    - Values add to the base and the render graph's own clamps apply.
    - Temperature is −1…1 in mireds from the base white (the recipe's Kelvin, else as shot): `mired = clamp(1e6 / T − 40 · t, 40, 667)`. So +1 warms by 40 mireds.
    - The mask's curve applies after the base curve: `ToneCurve.composed(base, then: local)`.
    - Sharpen is 0…1. Clarity, texture and dehaze are −1…1.
11. **Masks and copy, paste and named recipes.** A pasted or named look brings its brightness and colour masks, which replace the frame's. The frame keeps its own brush masks, because strokes belong to one photo's content. Reset in the Masks group resets the look, masks included, as every group but Crop does. Compare shows no masks. Cost if wrong: one line in `paste` and `apply`.
12. **The overlay.** In the editor the chosen mask can be tinted red at 50%. It is on when a mask is added, toggled by "Show mask", and never saved or exported. It is a `showMask` index into the kernel. A mask with zero adjustments is still passed when it is shown, flagged `apply = 0`, so a new mask's selection is visible before it changes anything.
13. **The viewfinder never shows masks.** `CaptureModel.liveRecipe` has none, and `spatial: false` reads every variant from the source.
14. **Speed budget.** Masks get 30 ms of the 100 ms screen develop on the phone with 3 masks of Light, Colour and Curve. A mask's core runs only where its weight is above 0. Detail inside a mask costs one more pre-pass per such mask; it is measured, not budgeted, here. On the Mac: Task 3 `MaskSpeedTests`.

## Global Constraints

- **Platform:** iOS 26 minimum; Swift 6 language mode. No new package dependencies.
- **Recipe rules:**
  - The recipe round-trips exactly and keeps unknown fields at every level: each mask, its `local`, its `local.curve` and each stroke.
  - A known field that is missing reads as its default.
  - A known field that is mistyped makes the whole recipe `RecipeError.notARecipe`, or `.fromTheFuture` for a newer version. That includes a mask `kind` this build does not know, an `id` that is not a UUID string, and a `points` list of odd length.
  - Older recipes open. `RecipeFormat.version` becomes **8**.
- **Neutral is bit-exact.** A recipe whose masks are all neutral renders exactly as a recipe with none, and exactly as ec25c85 rendered it:
  - the same path (`SpatialPass.needed` unchanged);
  - the same output size;
  - the same bytes, whole and in tiles;
  - the same digest.
- **Clamping** happens on the CPU before any value reaches a shader or a texture size. A recipe file or the code may hold any Double, including NaN and ±infinity. A non-finite value reads as the field's default. No mask value ever reaches `Int()`, a texture size or the halo, except through `clamped()`.
- **Nothing generative.** Masks in 7A use no machine learning at all.
- **Every control:**
  - uses the existing editor style (`ToolSlider`, `GlassKey`, `LabelledGlyph`, and the `Toggle` used for lens correction);
  - has a touch target of at least 44 pt, and none sits in the home-bar area (`EditorLayout` already keeps the panel out of it);
  - has an accessibility label, value and, where the label cannot say it, a hint;
  - resets on a double tap. Keys and toggles are their own reset.
- **Copy:** plain and short. Use exact copy where this plan gives it.
- **Visual polish is out of scope.** The owner redesigns the controls after main development.
- **The fixture photo:** never read, open, copy or describe `Packages/LatitudeKit/Tests/Fixtures/sensor.dng`. Tests may load it through the existing `fixture("sensor.dng")` helper.
- **Git:**
  - Add files by path. No attribution lines.
  - Never push, amend, rebase or switch branches.
  - Never touch `design/ten-decks.html` or `.serena/`.
- **Package tests:** `cd Packages/LatitudeKit && swift test` (add `--filter <Class>` while iterating).
- **App tests**, only on the iPhone Duo 2 simulator: `xcodegen generate --spec Latitude2/project.yml >/dev/null && timeout 3000 xcodebuild test -project Latitude2/Latitude2.xcodeproj -scheme Latitude2 -destination 'platform=iOS Simulator,id=C0CA58BA-3800-4CD0-A185-7C9E60BA77A7' -derivedDataPath Latitude2/build` (add `-only-testing:Latitude2Tests/<Class>` while iterating).
  - Run one xcodebuild at a time. Never shut down a simulator.
  - After the format bump, run the **full** app suite once.

## Review Focus

1. **A brush stroke at the frame's edge under a crop, a quarter turn and a straighten.** The stroke must land on the same part of the picture in the editor canvas, the whole-frame export and every export tile, including the partial bottom-right tile. Tests: Task 3 `testMaskTilesEqualTheWholeFrame` (bit-equal) and `testEditorMatchesTheExportWithMasks` (mean ≤ 0.4/255), each with a stroke at (0.98, 0.5).
2. **An old photo after the format bump.** A format-7 look, and the same look with only neutral masks, must hash to the exact bytes ec25c85 wrote. Otherwise `CaptureModel.resume()` re-sends it to Photos. Test: Task 1 `testFormatSevenLookKeepsItsDigest`, against the literal below.
3. **A mask with all-zero adjustments, or amount 0, renders exactly as no mask.** Whole, in tiles, and through `DevelopSession.tile`. The kernel refactor must not move one bit either. Test: Task 3 `testNeutralMasksAreBitExact`, against a hash captured before the kernel changes.
4. **An empty mask.** A brush mask with no strokes changes nothing. Inverted, it covers the whole picture and must equal the same edit made globally, with grain, the stamp and the border drawn once. Tests: Task 2 `testNoStrokesIsAnEmptyMask`, Task 3 `testAFullMaskEqualsTheSameGlobalEdit`.
5. **The mask count at the cap.** A ninth mask in a file round-trips but does not render. At 8 the editor's Add keys are disabled and say why. Deleting the chosen mask in the middle of a drag must not trap. Tests: Task 1 `testNineMasksRoundTrip`, Task 3 `testOnlyTheFirstEightRender`, Task 5 `testAddStopsAtEight` and `testDeletingTheChosenMaskMidDragIsSafe`.

---

### Task 1: The recipe's masks (format 8), the deltas, and the digest

**Files:**
- Create:
  - `Packages/LatitudeKit/Sources/LatitudeKit/Masks.swift`
  - `Packages/LatitudeKit/Tests/LatitudeKitTests/MaskTests.swift`
- Modify:
  - `Recipe.swift`: `masks`, decoded after `effects`, encoded after `effects`. `ToneCurves.init?(json:)` goes from `fileprivate` to internal.
  - `RecipeFormat.swift`: 8.
  - `ToneCurve.swift`: `composed`.
  - `Latitude2/App/Library/FrameImages.swift`: `digest`, `oldest`.
- Test:
  - `RecipeTests.swift`, `PackageTests.swift`, `CropTests.swift`, `EffectsTests.swift`, `DeveloperTests.swift`, `MatchFigureTests.swift`: the version-7 literals become 8 where they test the current format.
  - `Latitude2/Tests/FrameImagesTests.swift`, `CaptureModelTests.swift`, `SmokeTests.swift`, `EditorModelTests.swift`: the same.

**Interfaces:**
- Produces:
  - `public enum MaskKind: String, CaseIterable, Sendable { case brightness, colour, brush }`, with `var title: String`: "Brightness", "Colour", "Brush".
  - `public struct BrushStroke: Codable, Equatable, Sendable`, with these fields and defaults:
    - `points: [Double] = []` (x, y pairs, each normalised to the upright source's width and height)
    - `radius = 0.05` (a fraction of the long edge, clamped 0.002…0.25)
    - `feather = 0.5` (0…1)
    - `flow = 1.0` (0…1)
    - `erase = false`
    - `unknown`
    - and `func clamped() -> BrushStroke`, which also drops any pair with a non-finite value.
  - `public struct LocalAdjustments: Codable, Equatable, Sendable`. Its fields, all default 0, are:
    - `exposure` (−3…3)
    - `contrast`, `highlights`, `shadows`, `whites`, `blacks` (−1…1)
    - `temperature`, `tint`, `vibrance`, `saturation` (−1…1)
    - `curve = ToneCurves.neutral`
    - `sharpen` (0…1)
    - `clarity`, `texture`, `dehaze` (−1…1)
    - `unknown`

    It also has `isNeutral`, `hasDetail` (sharpen, clarity, texture or dehaze non-zero after clamping) and `clamped()`.
  - `public struct Mask: Codable, Equatable, Sendable, Identifiable`, with these fields:
    - `id: UUID`, `kind: MaskKind`, `invert = false`, `amount = 1.0`
    - `low = 0.6`, `high = 1.0`, `feather = 0.3`
    - `hue = 220.0`, `range = 30.0`
    - `strokes: [BrushStroke] = []`
    - `local = LocalAdjustments()`
    - `unknown`

    And these members:
    - `init(id: UUID = UUID(), kind: MaskKind)`
    - `static let limit = 8`
    - `func clamped() -> Mask`. It gives:
      - amount, low, high and feather in 0…1, with low ≤ high;
      - hue mod 360;
      - range in 1…90;
      - strokes and local clamped.
    - `var isNeutral: Bool`: `clamped().amount == 0 || clamped().local.isNeutral`.
  - JSON keys are the field names. `id` is a UUID string, `kind` the raw value, `strokes` a list of objects, and `local` an object with `curve` nested. Every field is written, whatever the kind.
  - `Recipe.masks: [Mask] = []`, under JSON key `"masks"`.
  - `extension Recipe`:
    - `subscript(mask id: UUID) -> Mask`. Get returns the first mask with `id`, else `Mask(id: id, kind: .brush)`. Set replaces that mask and does nothing when there is none, so `\Recipe.[mask: id].local.exposure` is a safe `WritableKeyPath<Recipe, Double>` and `Recipe.neutral[keyPath:]` reads its neutral value.
    - `func applying(_ m: Mask, asShot: WhitePoint = .d65) -> Recipe`. The base plus `m.clamped().local`'s deltas (builder's call 10), with `masks = []`. The curve is left as the base's.
    - `var renderedMasks: [(index: Int, mask: Mask)]`: of the first `Mask.limit` masks by position, the clamped ones that are not neutral, with their index in `masks`.
  - `ToneCurve.composed(_ base: ToneCurves, then local: ToneCurves) -> [SIMD4<Float>]`: each row of `combined(base)` read through `combined(local)` per channel, with linear interpolation as the shader reads it.

- [ ] **Step 1: Write the failing tests** in `MaskTests.swift`.
  - `testNoMasksRoundTrip`:
    - `Recipe.neutral.masks.isEmpty`.
    - A format-7 recipe with no `"masks"` key reads as `[]`.
    - `RecipeFormat.version == 8` and `Recipe.neutral.version == 8`.
  - `testMasksRoundTrip`:
    - One mask of each kind with every field set: invert true, amount 0.4, low 0.2, high 0.7, feather 0.1, hue 30, range 12, two strokes (one erasing), and every local field non-zero including a curve. It encodes and decodes equal.
    - Re-encoding the decoded bytes gives the same bytes.
  - `testUnknownMaskFieldsSurvive`: `"later":[1]` at the mask, its `local`, `local.curve` and one stroke all encode back.
  - `testMistypedMasksAreNotARecipe`. Each throws `.notARecipe`:
    - `"masks":{}`;
    - `"kind":"subject"`;
    - `"id":5` and `"id":"x"`;
    - `"invert":"yes"`;
    - `"points":[0.1]`;
    - `"strokes":[1]`;
    - `"local":{"exposure":"x"}`;
    - a mask with no `"id"`, and one with no `"kind"`.

    The same mask in a version-9 file throws `.fromTheFuture(version: 9)`.
  - `testAbsurdMasksClamp`:
    - Decoded `amount` 1e300 clamps to 1, `low` −1e9 to 0, `range` 1e300 to 90, `radius` 1e300 to 0.25, and `local.exposure` 1e300 to 3.
    - `Mask` with `amount: .nan`, `hue: .infinity`, and a stroke with points `[.nan, 0.5, 0.2, 0.2]`, clamped, gives amount 1, hue 220 and points `[0.2, 0.2]`.
    - `low: 0.8, high: 0.2` clamps to 0.2, 0.8.
  - `testMaskNeutrality`:
    - A new mask of each kind is neutral.
    - Exposure 0.1 is not.
    - Exposure 0.1 at amount 0 is.
    - A curve of `[0, 0.3, 0.5, 0.75, 1]` alone is not.
  - `testApplyingAddsTheDeltas`. Base exposure 0.5, contrast 0.8, `temperature` nil, tint 0.9, clarity 0.2; a mask with exposure 1, contrast 0.5, temperature 1, tint 0.5, clarity −0.5, sharpen 0.3. With `asShot` `WhitePoint(xy: WhitePoint.locus(5000), kelvin: 5000)`, the result has:
    - exposure 1.5;
    - contrast 1;
    - temperature `1e6 / 160` = 6250;
    - tint 1;
    - clarity −0.3;
    - sharpen 0.3;
    - `masks` empty.

    A base temperature of 2000 K with a mask temperature of −1 gives `1e6 / 540`. A mask temperature of 0 leaves a nil temperature nil, so the white-balance matrix stays the exact identity.
  - `testComposedCurve`:
    - `ToneCurve.composed(.neutral, then: c) == ToneCurve.combined(c)`, and `composed(c, then: .neutral) == combined(c)` within 1e-6, for `c.all = [0, 0.3, 0.5, 0.7, 1]` and `c.red = [0, 0.2, 0.5, 0.8, 1]`.
  - `testNineMasksRoundTrip`: nine masks, each with exposure 0.1, encode and decode equal. `renderedMasks` holds indices 0…7. With mask 2 neutral it holds 0, 1, 3…7, and never 8.
  - `testTheMaskSubscriptIsSafe`:
    - Writing `\.[mask: UUID()].local.exposure` on a recipe without that mask leaves it equal.
    - Reading gives 0.
  - App, `FrameImagesTests.testFormatSevenLookKeepsItsDigest`:
    - `var r = Recipe.neutral`, with `r.crop = Crop(aspect: .square, rect: CGRect(x: 0.125, y: 0, width: 0.75, height: 1))` and `r.effects.leak = 0.2`.
    - `FrameImages.digest(r)` equals `CaptureModelTests.fnv(CaptureModelTests.formatSevenLeak)`.
    - It still does after `r.masks = [Mask(kind: .brush), Mask(kind: .colour)]`.
    - It differs once `r.masks[0].local.exposure = 0.3`.
    - `testFormatSixLookKeepsItsDigest` and the older golden digests pass unchanged.
  - Add the literal to `CaptureModelTests`. It was captured by encoding that recipe at ec25c85. Do not regenerate it:

    ```swift
    nonisolated static let formatSevenLeak = #"{"blacks":0,"contrast":0,"crop":{"aspect":"square","flipped":false,"horizontal":0,"quarterTurns":0,"rect":[0.125,0,0.75,1],"straighten":0,"turned":false,"vertical":0},"curve":{"all":[0,0.25,0.5,0.75,1],"blue":[0,0.25,0.5,0.75,1],"green":[0,0.25,0.5,0.75,1],"red":[0,0.25,0.5,0.75,1]},"detail":{"clarity":0,"colourNoise":0,"dehaze":0,"noise":0,"sharpen":0,"texture":0},"effects":{"border":"none","dateStamp":false,"dust":0,"glow":0,"leak":0.2},"exposure":0,"film":{"fade":0,"grain":0.18,"grainSize":0.4,"push":0,"stockID":"neutral-200","strength":1},"grade":{"balance":0,"highlights":{"amount":0,"hue":0},"midtones":{"amount":0,"hue":0},"shadows":{"amount":0,"hue":0}},"highlights":0,"mixer":{"aqua":{"brightness":0,"hue":0,"saturation":0},"blue":{"brightness":0,"hue":0,"saturation":0},"green":{"brightness":0,"hue":0,"saturation":0},"magenta":{"brightness":0,"hue":0,"saturation":0},"orange":{"brightness":0,"hue":0,"saturation":0},"purple":{"brightness":0,"hue":0,"saturation":0},"red":{"brightness":0,"hue":0,"saturation":0},"yellow":{"brightness":0,"hue":0,"saturation":0}},"optics":{"distortion":0,"fringe":0,"lensCorrection":true,"midpoint":0.5,"vignette":0},"saturation":0,"shadows":0,"tint":0,"version":7,"vibrance":0,"whites":0}"#
    ```

- [ ] **Step 2:** Run `swift test --filter MaskTests` and `FrameImagesTests`, and see the new tests fail.
- [ ] **Step 3: Implement.**
  - **Decoding:** each type decodes in the `Effects` pattern (`init?(json:)`, `take`, `decodeObject`, unknown kept). Decoding keeps raw values; `clamped()` is applied only where rendering or reading out.
  - **Digest:**
    - `noMasks = r.masks.allSatisfy(\.isNeutral)`.
    - Only when `noMasks`, `oldest` drops `"masks"` and maps version 8 to 7.
    - Then, only with `dropEffects: noEffects`, it continues to 6C's chain (7 to 6, and on down) as today.
    - With any non-neutral mask the bytes are hashed as they are.
- [ ] **Step 4:** Run the package suite, then the full app suite. Expect only the version literals listed above to need the bump.
- [ ] **Step 5:** Commit: "Latitude 2: the recipe's masks (format 8)".

---

### Task 2: The brush raster

**Files:**
- Create:
  - `Packages/LatitudeKit/Sources/LatitudeKit/MaskRaster.swift`
  - `Packages/LatitudeKit/Sources/LatitudeKit/Shaders/Mask.metal`: `brushDabVertex` and `brushDabFragment`.
  - `Packages/LatitudeKit/Tests/LatitudeKitTests/MaskRasterTests.swift`
- Modify: `Packages/LatitudeKit/Package.swift` only if `Shaders/` is not already copied as a resource directory. It is for `Develop.metal`, so expect no change.

**Interfaces:**
- Consumes: Task 1's `BrushStroke`.
- Produces:
  - `struct MaskRaster: Sendable`, with:
    - `init(gpu: GPU) throws`, which compiles `Mask.metal` as `RenderGraph` compiles `Develop.metal` and makes two pipelines, paint and erase, on `r8Unorm`.
    - `static let longEdge = 2048`.
    - `static func size(for fullSize: CGSize) -> (width: Int, height: Int)`: the long edge 2048, the short edge `max(1, round(2048 · short / long))`, and (2048, 2048) for a non-finite or empty size.
    - `static func dabs(_ strokes: [BrushStroke], size: (width: Int, height: Int)) -> [Dab]`, where `struct Dab { var centre: SIMD2<Float>; var radius, hardness, flow: Float; var erase: Bool }` is in texels. Strokes are clamped first. A one-point stroke is one dab. There are at most 65,536 dabs.
    - `func encode(_ strokes: [BrushStroke], fullSize: CGSize, on cb: MTLCommandBuffer) throws -> MTLTexture`: cleared to 0, then the dabs drawn in order, switching pipeline at each change of `erase`.

- [ ] **Step 1: Write the failing tests.**
  - `testSizeFollowsTheSourceAspect`:
    - (4000, 3000) gives (2048, 1536).
    - (3000, 4000) gives (1536, 2048).
    - (0, 0) and (.nan, 1) give (2048, 2048).
  - `testOneDab`: a stroke `points: [0.5, 0.5]`, radius 0.1, feather 0, flow 1 on (4000, 3000):
    - the texel at the centre reads 1;
    - texels 0.12 × 2048 texels away read 0;
    - the texel 0.09 × 2048 away reads 1.
  - `testFlowAndErase`:
    - A single dab at flow 0.5 reads 0.5 ± 1/255 at its centre.
    - The same stroke then an erasing stroke over it at flow 1 reads 0.
  - `testDabsAreSpacedAndCapped`:
    - On (4000, 3000), a stroke from (0, 0.5) to (1, 0.5) at radius 0.05 gives `ceil(2048 / (0.25 · 0.05 · 2048)) + 1` = 81 dabs.
    - A stroke of 100,000 points gives 65,536.
  - `testNoStrokesIsAnEmptyMask`: `[]` gives a texture of the right size that reads 0 everywhere.
  - `testAbsurdStrokesDrawAsClamped`: a stroke with radius 1e300, feather −5, flow .nan and points `[.infinity, 0.5, 0.5, 0.5]` draws exactly as its `clamped()` stroke and does not trap.
- [ ] **Step 2:** Run `swift test --filter MaskRasterTests` and see it fail.
- [ ] **Step 3: Implement.**
  - **Drawing:** instanced quads, one per dab. The dabs go in a shared `MTLBuffer` (65,536 × 32 bytes at most), not `setBytes`.
  - **Fragment:** `a = flow * (1 - smoothstep(r * hardness, r, d))`, with `r * hardness <= r - 1` texel, where `hardness = 1 - feather`.
  - **Blending:**
    - Paint is `sourceRGB = .oneMinusDestinationColor, destinationRGB = .one`.
    - Erase is `sourceRGB = .zero, destinationRGB = .oneMinusSourceColor`, with the fragment writing `a`.
- [ ] **Step 4:** Run the package suite.
- [ ] **Step 5:** Commit: "Latitude 2: the brush mask raster".

---

### Task 3: Masks in `develop`

**Files:**
- Modify:
  - `Packages/LatitudeKit/Sources/LatitudeKit/Shaders/Develop.metal`: `developCore`, `LocalTone`, `MaskParams`, the blend and the overlay.
  - `RenderGraph.swift`: a `developParams(...)` builder used for the base and for every variant; the mask buffers and textures; `showMask` on `render`, `encode` and `renderInTiles`.
  - `Developer.swift`: `encode(..., showMask: UUID? = nil)`.
- Test:
  - `Packages/LatitudeKit/Tests/LatitudeKitTests/RenderGraphMaskTests.swift`
  - `SpeedTests.swift`: `MaskSpeedTests`.

**Interfaces:**
- Consumes:
  - Task 1's `Mask`, `renderedMasks`, `applying(_:asShot:)` and `ToneCurve.composed`;
  - Task 2's `MaskRaster`.
- Produces:
  - `RenderGraph.render(..., showMask: Int? = nil)`, and the same argument on `encode` and `renderInTiles`. It is an index into `recipe.masks`; nil shows none.
  - `Developer.encode(_:recipe:into:on:crop:showMask: UUID? = nil)`.
  - New `DevelopParams` fields, appended after `stamp`:
    - `float3x3 toSource`: `CropGeometry.homography` when cropping, else the identity;
    - `float2 sourceSize`;
    - `uint maskCount`;
    - `int showMask` (−1 for none).
  - Kernel arguments:
    - `constant MaskParams* masks [[buffer(3)]]`
    - `constant float4* maskCurves [[buffer(4)]]` (256 rows per mask)
    - `array<texture2d<float, access::sample>, 8> variants [[texture(2)]]`
    - `array<texture2d<float, access::sample>, 8> brushes [[texture(10)]]`

    Unused slots bind the source and a 1×1 zero texture. With `maskCount` 0, one unread entry is bound for each buffer, as the curve does today.
  - `struct LocalTone { float3x3 whiteBalance; float exposure, white, toneContrast, highlights, shadows, blacks, saturation, vibrance; uint curveOn; }`.
  - `struct MaskParams { LocalTone tone; uint kind, invert, apply; float amount, low, high, feather, hue, range; }`, with hue and range in radians. Swift mirrors both.

- [ ] **Step 1: Capture the old bytes, then write the failing tests.** Use the 6D test pattern: the 300×200 `pattern` image, `seed: 3`, and tiles of 128, which leave a partial 44×72 bottom-right tile.
  - **Before any kernel change,** on the unchanged code, render `pattern` with `everyPixelTool`:
    - exposure 0.5, contrast 0.3, highlights −0.4, shadows 0.4, whites 0.2, blacks 0.1;
    - temperature 5000, tint 0.1, vibrance 0.3, saturation 0.2;
    - curve all `[0, 0.3, 0.5, 0.7, 1]`;
    - mixer red hue 0.2, grade midtones amount 0.5 hue 40;
    - vignette −0.3;
    - leak 0.3, dust 0.3, a black border, the stamp on with `day`;
    - grain 0.5.

    Record the FNV-1a 64 of its float bytes as the literal `everyToolHash` in the test file, with a comment naming ec25c85.
  - `testNeutralMasksAreBitExact`:
    - The everyToolHash render still hashes to `everyToolHash`.
    - The same recipe with masks `[Mask(kind: .brightness)]`, `[colour mask with exposure 1 at amount 0]` and `[brush mask, no strokes, zero local, invert]` has `SpatialPass.needed` false.
    - Each has whole-frame bytes and `renderInTiles` bytes equal to the no-mask render.
    - A `Developer.session(...).tile` on the partial bottom-right region equals the plain tile, as `testNeutralEffectsAreBitExact` does.
  - `testBrightnessMaskSelectsHighlights`. The image's left half is 0.02, its right half 2.0, and grain is 0. A mask with low 0.5, high 1, feather 0.1 and local exposure −1:
    - darkens every right-half pixel by more than 20/255;
    - leaves the left half bit-equal to the no-mask render.

    With `invert`, the sides swap. At amount 0.5, each right-half pixel is within 1/255 of the mean of the amount-1 and no-mask renders.
  - `testColourMaskSelectsHue`. Three 100×200 columns: red (1, 0.1, 0.1), blue (0.1, 0.2, 1) and grey (0.5, 0.5, 0.5), grain 0. The mask's `hue` is `OKLab.lch` of the blue column's no-mask render, decoded. With range 20, feather 0.5 and local saturation −1:
    - the blue column's OKLCH chroma falls below half;
    - the red and grey columns are bit-equal to the no-mask render.
  - `testBrushMaskFollowsTheCrop`. One stroke `[0.25, 0.25]`, radius 0.05, feather 0, local exposure 1, grain 0, rendered with `geometry` one quarter turn (no rect change):
    - the changed pixels' centroid is within 2 px of output (150, 75), which is source (75, 50) turned;
    - with no crop it is within 2 px of (75, 50).
  - `testMaskTilesEqualTheWholeFrame`. The masks are:
    - a brightness mask, low 0.4;
    - a colour mask on the blue hue;
    - a brush with one stroke at (0.98, 0.5), radius 0.05;
    - each with exposure 0.7.

    Grain is 0.5, the crop is 4:5 with one quarter turn and straighten 3, and the white border and stamp are on. `renderInTiles` (tile 128) is bit-equal to `render`.
  - `testEditorMatchesTheExportWithMasks`: `testEditorMatchesTheExportOnATurnedStraightenedCrop`'s setup, with the three masks above. The mean difference is ≤ 0.4/255.
  - `testAFullMaskEqualsTheSameGlobalEdit`. With grain 0.5, a white border and the stamp on:
    - an inverted brush mask with no strokes, local exposure 0.6, contrast 0.3 and temperature 0.5, renders within 1/255 of the recipe with exposure +0.6, contrast +0.3 and `temperature = 1e6 / (1e6 / 6504 − 20)` and no mask;
    - so does a brightness mask with low 0 and high 1.
  - `testMasksAreOrderFree`: two overlapping brightness masks in either order render within 1/255.
  - `testOnlyTheFirstEightRender`: nine masks, the first eight brightness masks with exposure 0.2 each, the ninth an inverted empty brush with exposure 3. The render is bit-equal to the first eight's.
  - `testAbsurdMasksRenderAsClamped`:
    - Masks with `local.exposure` 1e300, `contrast` .nan, `range` −5, `feather` .nan and a stroke radius of 1e9 render bit-equal to their `clamped()` recipe.
    - Every output value is finite.
  - `testOverlayShowsTheChosenMask`:
    - Through `Developer.encode(crop: false, showMask: id)`, a neutral brush mask with a stroke at (0.5, 0.5) turns that area redder (r − g > 0.2), and leaves pixels 0.2 of the long edge away bit-equal.
    - Without `showMask`, the canvas is bit-equal to the no-mask canvas.
  - `MaskSpeedTests`:
    - `testEightMasksAddLittleToTheGraph`: `RenderGraph.render` of a 1600×1200 smooth image with 8 inverted empty-brush masks, each with exposure, contrast, saturation and a curve, and no Detail. The mean of 10 renders after one warm-up is under 0.1 s. Print `MASK_GRAPH_SECONDS` and the no-mask time.
    - `testPreviewDevelopTimeWithMasks`: `Developer.preview` of the fixture at long edge 1200 with 3 brightness, 3 colour and 2 brush masks (a 200-point stroke each). It is under 1.0 s. Print `PREVIEW_MASK_SECONDS`.
- [ ] **Step 2:** Run `swift test --filter RenderGraphMaskTests` and see it fail; `testNeutralMasksAreBitExact`'s hash check passes.
- [ ] **Step 3: Implement.**
  - **`developCore(px, p, tone, curve, bands, framePos) -> float3`** is today's kernel body from stage 3 to the end of the Curve block, unchanged. That covers white balance, exposure, vignette, film, Light, Colour, Mixer, mono, Grade, the display transform, print tints, fade, Blacks, leak, dust, the encode and the Curve. It reads `tone.*` where it read the matching `p.*`. The base `LocalTone` is filled from `p`'s fields.
  - **Kernel:**

    ```metal
    float3 base = developCore(px, p, baseTone, curve, bands, framePos), acc = 0.0;
    float shown = 0.0;
    for (uint i = 0; i < p.maskCount; i++) {
        float w = maskWeight(masks[i], base, brushes[i], p, framePos);   // kind, then invert, then * amount
        if (int(i) == p.showMask) shown = w;
        if (masks[i].apply == 0 || w <= 0.0) continue;
        float4 vpx = /* variants[i] at gid, read or sampled as `px` is */;
        acc += w * (developCore(vpx, p, masks[i].tone, maskCurves + 256 * i, bands, framePos) - base);
    }
    float3 encoded = saturate(base + acc);
    // ... stamp, grain, border as today, then:
    if (p.showMask >= 0) encoded = mix(encoded, float3(1.0, 0.15, 0.1), 0.5 * shown);
    ```

    - Brightness uses `dot(base, luma)`.
    - Colour uses `toOKLab` of `base` decoded with the sRGB inverse of `srgbEncode`.
    - Brush samples `brushes[i]` linearly at `(toSource · (framePos, 1)).xy / z / sourceSize`, with `address::clamp_to_zero`.
  - **CPU side,** in `encode`:
    - `active` is `recipe.renderedMasks`, plus the shown mask flagged `apply = 0` when it is neutral, with at most 8.
    - Each `MaskParams.tone` comes from `developParams(recipe.applying(m, asShot:))`.
    - The curve rows are `ToneCurve.composed(recipe.curve, then: m.local.curve)`, or the base table when the local curve is the identity. They go in a shared `MTLBuffer`, since 8 × 4 KB is over `setBytes`'s limit.
    - Brushes come from `MaskRaster.encode(m.strokes, fullSize: sourceSize, on: commandBuffer)` for brush masks only.
    - `variants[i]` is the base's source texture (Task 4 replaces it for Detail masks).
    - `showMask` maps the recipe index to the active index.
  - **Developer:** `Developer.encode` passes `showMask` as the index of that id in `recipe.masks`. `render`, `preview` and `DevelopSession` never pass one.
- [ ] **Step 4:** Run the package suite. Every older RenderGraph test must pass unchanged.
- [ ] **Step 5:** Commit: "Latitude 2: masks by brightness, colour and brush in the render graph".

---

### Task 4: Detail inside a mask

**Files:**
- Modify:
  - `Packages/LatitudeKit/Sources/LatitudeKit/SpatialPass.swift`: `needed` and `halo`.
  - `RenderGraph.swift`: a pre-pass per Detail mask, into `variants[i]`.
- Test: `Packages/LatitudeKit/Tests/LatitudeKitTests/RenderGraphMaskTests.swift` (Detail cases) and `SpeedTests.swift`.

**Interfaces:**
- Consumes: Task 1's `LocalAdjustments.hasDetail` and `applying`; Task 3's `variants` slots.
- Produces:
  - `SpatialPass.needed(r, geometry:)` is also true when any of `r.renderedMasks` has `mask.local.hasDetail`.
  - `SpatialPass.halo(r, fullSize:)` is the largest of its value today and `halo(r.applying(m), fullSize:)` for each such mask.

- [ ] **Step 1: Write the failing tests.**
  - `testDetailMaskSharpensOnlyInside`:
    - The image is the 300×200 `pattern`, grain 0.
    - A brush stroke covers the left third (points from (0.1, 0.1) to (0.1, 0.9), radius 0.2, feather 0), with local clarity 1 and texture 1.
    - The left sixth differs from the no-mask render by more than 2/255 somewhere.
    - The right half is within 1/255 of it, which allows for the pre-pass path, since `needed` is now true.
  - `testDetailMaskHaloIsBounded`:
    - `halo` with a mask whose clarity is 1e300 equals `halo` with clarity 1.
    - Clarity `.nan` gives the base's halo.
    - Both are at most `ceil(0.03 * edge) + 4 + 7`.
  - `testDetailMaskTilesMatchTheWholeFrame`: the Task 3 tile setup plus local clarity 0.5 on the brush mask. `renderInTiles` (tile 128) is within 2/255 of `render`, with the same size, including the partial tile. `DevelopSession.tile` on the partial bottom-right region matches within 2/255.
  - `testAMaskWithoutDetailNeedsNoPrePass`: `needed` is false for a recipe whose only mask has exposure 1.
  - `DetailSpeedTests.testPreviewDevelopTimeWithDetailMasks`: two brush masks with clarity 1. The preview at 1200 is under 1.0 s. Print `PREVIEW_DETAIL_MASK_SECONDS`.
- [ ] **Step 2:** Run the tests and see them fail.
- [ ] **Step 3: Implement.**
  - **Pre-pass per Detail mask:** in `RenderGraph.encode`, for each active mask that `hasDetail`, make a texture of the pre-pass's output size. Run `spatialPass.encode` into it with `recipe.applying(m, asShot:)` and the same `sourceFrame`, `frame`, `geometry` and `edge` as the base, and bind it as `variants[i]`.
  - **The base:** it keeps its own path. Its pre-pass runs only when its own recipe needs one; otherwise `variants` without Detail and the base read the source.
- [ ] **Step 4:** Run the package suite.
- [ ] **Step 5:** Commit: "Latitude 2: Detail inside a mask".

---

### Task 5: The Masks group in the editor

**Files:**
- Create: `Latitude2/App/Editor/MaskPanel.swift`: the list, add keys, selection controls, local tools and the mask key helpers.
- Modify:
  - `Latitude2/App/Editor/EditorControls.swift`:
    - `EditorGroup.masks` between `.crop` and `.effects`, titled "Masks";
    - `Tool.tools(.masks)` returns `[]`;
    - `Tool` gains `var reads: Readout? = nil`, with `enum Readout { case stops, percent, degrees }`, used by `readout` before its key checks.
  - `EditorModel.swift`: `addMask`, `deleteMask`; `paste` and `apply` per builder's call 11.
  - `EditorScreen.swift`: the panel (`if group == .masks { MaskPanel(...) }`), the chosen-mask state, and the overlay passed to the renderer.
  - `EditorRenderer.swift`: `show(_ recipe: Recipe, mask: UUID? = nil)`, passed to `developer.encode(..., showMask:)`.
- Test: `Latitude2/Tests/EditorScreenTests.swift`, `EditorModelTests.swift`, `EditorRendererTests.swift`

**Interfaces:**
- Consumes:
  - `Mask`, `MaskKind`, `LocalAdjustments`, `Recipe.subscript(mask:)`;
  - `model.change`, `model.resetTool`, `ToolSlider`, `GlassKey`, `LabelledGlyph`, `CurvePlate`.
- Produces:
  - `EditorModel.addMask(_ kind: MaskKind) -> UUID?`: one undo step, and nil once `recipe.masks.count >= Mask.limit`.
  - `EditorModel.deleteMask(_ id: UUID)`: ends any gesture first, then one undo step.
  - `enum LocalSection: CaseIterable { case light, colour, curve, detail }`, titled "Light", "Colour", "Curve", "Detail".
  - `Tool.selection(_ id: UUID, _ kind: MaskKind) -> [Tool]` and `Tool.local(_ id: UUID, _ s: LocalSection) -> [Tool]`.
  - `MaskPanel.title(_ recipe: Recipe, _ id: UUID) -> String`, for example "Brush 2": the kind's title and its place in `recipe.masks`, counted from 1.
  - `MaskPanel.addHint(count: Int) -> String`: "" below the cap, else the copy in `testAddStopsAtEight`.
  - Task 6 uses the `chosen: UUID?` state in `EditorScreen`.

- [ ] **Step 1: Write the failing tests.**
  - `testGroupsInTheMockupsOrder` gains "Masks" between "Crop" and "Effects".
  - `testMaskTools`:
    - `Tool.selection(id, .brightness)` reads "Darkest" (`\.[mask: id].low`), "Brightest" (`\.[mask: id].high`), "Feather" and "Amount". Each runs 0…1 with a step of 0.01. Amount reads in percent ("100%"); the rest read out of 100.
    - `.colour` reads "Hue" (0…360, step 1, "220°"), "Range" (1…90, step 1, "30°"), "Feather" and "Amount".
    - `.brush` reads only "Amount".
    - `Tool.local(id, .light)` is "Exposure" (−3…3, step 0.05, stops, "+0.35"), "Contrast", "Highlights", "Shadows", "Whites" and "Blacks".
    - `.colour` is "Temperature", "Tint", "Vibrance" and "Saturation", each −1…1.
    - `.detail` is "Clarity", "Texture", "Dehaze" (−1…1) and "Sharpen" (0…1).
    - `.curve` is `[]`, since the panel shows `CurvePlate` on `\.[mask: id].local.curve.all` and the channel keys.
    - Every range holds its neutral value.
  - `testHugeMaskValuesReadOut`: local exposure 1e300 reads "+3.00", hue −1e9 reads "0°", and amount .nan reads "0%" without trapping.
  - `testAddDeleteAndUndo`:
    - `addMask(.colour)` gives a colour mask with the defaults, as one undo step.
    - `deleteMask` removes it, as one undo step.
    - Undo brings it back with the same id.
  - `testAddStopsAtEight`:
    - After eight `addMask(.brush)`, a ninth returns nil and the recipe is unchanged.
    - `MaskPanel.addHint(count: 8)` is "Eight masks is the most. Delete one to add another."
  - `testDeletingTheChosenMaskMidDragIsSafe`:
    - `beginGesture()`, then a change through `\.[mask: id].local.exposure`, then `deleteMask(id)`, then a further write through the same key path, then `endGesture()`.
    - Nothing traps. One undo restores the mask with exposure 0.
  - `testResetToolOnAMaskSliderIsZero`: `resetTool(\.[mask: id].local.contrast)` sets 0 and keeps the mask.
  - `testPasteCarriesToneMasksButNotBrushes`:
    - Copy a frame with a brightness mask and a brush mask.
    - Paste onto a frame with its own brush mask and its own colour mask.
    - The result has the pasted brightness mask and the target's brush mask, not the target's colour mask, and keeps the target's crop.
    - A named recipe does the same.
  - `testResetInMasksResetsTheLook`: Reset in the Masks group returns `unedited`, with masks `[]`.
  - `testCompareShowsNoMasks`: `model.shown.masks.isEmpty` while comparing.
  - `EditorRendererTests.testTheOverlayRedraws`: `show(r, mask: id)` after `show(r)` starts a new render, and its result differs from the plain one.
- [ ] **Step 2:** Run the three test classes and see them fail.
- [ ] **Step 3: Implement the panel, top to bottom.**
  - **The masks row:** a horizontal `GlassKey` row, one per mask, titled by `MaskPanel.title` and lit when chosen. A tap chooses the mask, and a second tap unchooses it. With no masks, the text "Add a mask to change part of the picture."
  - **The add row:** three `LabelledGlyph`s.
    - "Brightness" (`sun.max`), "Colour" (`paintpalette`) and "Brush" (`paintbrush.pointed`).
    - Each adds a mask, chooses it and turns the overlay on.
    - At the cap they are disabled, with the hint from `addHint`.
  - **For the chosen mask:**
    - A row of `LabelledGlyph`s: "Invert" (on when inverted), "Show mask" (`eye`, on with the overlay) and "Delete" (`trash`).
    - The selection sliders. The Hue slider uses `.gradient` of OKLCH hues at 0°, 60° … 360°.
    - The `LocalSection` keys (`GlassKey`s, as the Mixer's bands).
    - The chosen section's sliders, or `CurvePlate` for Curve.
    - The panel is `.id(chosen)`, so a drag held across a change of mask ends there.
  - **Readouts:** `Tool.readout` reads a non-finite value as 0, so `Int()` never sees NaN.
  - **Sliders:** all go through the existing `slider(_:)`, so begin, end, reset and the VoiceOver adjust come free. Its reset calls `model.resetTool(t.key)`, which reads `Recipe.neutral[keyPath:]` through the safe subscript.
  - **Accessibility:**
    - The masks row is one element labelled "Masks". Its value is the chosen title or "None". An adjustable action steps through the masks.
    - Invert, Show mask and Delete are buttons with the selected trait where on.
    - Delete's hint is "Undo brings it back."
  - **The overlay:** `EditorScreen` keeps `@State chosen: UUID?` and `@State overlay = true`. It calls `renderer.show(model.shown, mask: overlay && !model.comparing ? chosen : nil)` on any change of the three. Leaving the Masks group shows no overlay.
- [ ] **Step 4:** Run the full app suite. Check in the simulator, on the outer and inner Duo screens:
  - add one mask of each kind, with the overlay on;
  - change each local section;
  - invert, delete, undo and redo;
  - VoiceOver across the group.
- [ ] **Step 5:** Commit: "Latitude 2: the editor's Masks group".

---

### Task 6: Brush painting on the picture

**Files:**
- Modify:
  - `Latitude2/App/Editor/MaskPanel.swift`: `BrushSettings` and its sliders, plus a "Clear" key.
  - `EditorScreen.swift`: a `BrushPad` over the canvas.
- Create: `Latitude2/App/Editor/BrushPad.swift`
- Test: `Latitude2/Tests/EditorModelTests.swift`, `EditorScreenTests.swift`

**Interfaces:**
- Consumes: Task 5's `chosen`; `CropGeometry.uncropped()`, `source(ofOutput:)`; `model.beginGesture`, `change`, `endGesture`.
- Produces:
  - `struct BrushSettings: Equatable`:
    - `size = 0.3`, `feather = 0.5`, `flow = 1.0`, `erase = false`. These are editor state, not saved, as `perspective` is.
    - `var radius: Double { 0.01 + 0.24 * size }`.
  - `enum BrushMath`:
    - `static func point(_ canvas: CGPoint, in picture: CGSize, crop: Crop, fullSize: CGSize) -> SIMD2<Double>?`. The canvas point is scaled to `uncropped().outputSize` pixels, mapped by `source(ofOutput:)`, and divided by `fullSize`. It is nil for an empty size or a non-finite result.
    - `static func adding(_ p: SIMD2<Double>, to s: BrushStroke) -> BrushStroke?`. It returns nil when `p` is closer than `s.radius / 4` (in long-edge units) to the last point, or the stroke already has 4,096 points.

- [ ] **Step 1: Write the failing tests.**
  - `testCanvasPointsMapToTheSource`, on `fullSize` (4000, 3000):
    - With no crop, the canvas centre of a 400×300 picture maps to (0.5, 0.5), and (0, 0) maps to (0, 0) within 1e-6.
    - With one quarter turn on a 300×400 canvas, canvas (300, 0), the top-right, maps to (0, 0) within 1e-3.
    - With a flip, canvas (0, 0) maps to (1, 0).
    - With straighten 10, the canvas corner maps outside 0…1 and is still returned. The raster clips it.
  - `testStrokesAreSpacedAndCapped`:
    - `adding` a point 0.001 away from the last, at radius 0.05, returns nil.
    - One 0.02 away appends.
    - At 4,096 points it returns nil.
  - `testOneStrokeIsOneUndoStep`:
    - `beginGesture`, then a new `BrushStroke` with the brush settings, then 20 points, then `endGesture`.
    - One undo removes the whole stroke and leaves the mask.
  - `testClearRemovesEveryStroke`: Clear empties `strokes` in one undo step and keeps the mask, its invert and its local settings.
  - `testBrushSettingsReadOut`: "Size", "Feather" and "Flow" read out of 100. "Erase" is a `LabelledGlyph` that toggles.
- [ ] **Step 2:** Run the tests and see them fail.
- [ ] **Step 3: Implement.**
  - **`BrushPad`:** a clear view placed over the picture only while the Masks group is open, the chosen mask is a brush, `!model.comparing`, and VoiceOver is off (`@Environment(\.accessibilityVoiceOverEnabled)`).
    - `DragGesture(minimumDistance: 0)`.
    - **First change:** `beginGesture()`, then append `BrushStroke(points: [p], radius:, feather:, flow:, erase:)`.
    - **Each change:** `adding` the new point, written through `model.change { $0[mask: id].strokes[last] = s }`.
    - **End, or disappear mid-stroke:** `endGesture()`.
    - It must not cover the key row, groups or panel: it is the picture's frame only.
  - **The panel, for a chosen brush mask:**
    - "Paint" / "Erase" as one `LabelledGlyph` ("Erase", on while erasing).
    - The three sliders, bound to `@State brush`, each a `ToolSlider` with double-tap back to the defaults.
    - "Clear" (`LabelledGlyph`, `xmark.circle`), disabled when there are no strokes.
  - **VoiceOver.** Painting needs a finger on the picture, so it is not offered.
    - The canvas's hint, while a brush mask is chosen, is "Brush masks are painted by touch. Brightness and colour masks work with VoiceOver."
    - The brush mask's key reads its stroke count as its value ("3 strokes").
    - Invert, amount, Clear, Delete and every local tool stay fully usable, and Brightness and Colour masks are complete without touch painting.
- [ ] **Step 4:** Run the full app suite. Check in the simulator, on both Duo screens:
  - paint and erase with each setting;
  - paint along the edge of a turned, straightened, 4:5-cropped photo, then save, and check the gallery copy and an export;
  - undo one stroke.
- [ ] **Step 5:** Commit: "Latitude 2: brush painting for masks".

---

## Owner checks on the Duo

These come after the final review and a Release install.

1. **A sky.** Add a Brightness mask on a landscape and pull its exposure down. Only the bright sky should darken. The gallery, the viewer, the Photos copy and a 48 MP export should all match the editor.
2. **A colour.** Add a Colour mask on blue, set Saturation to −100, and move Hue and Range. Only the chosen colour should change, and greys never.
3. **A brush.** Paint a brush mask along the edge of a turned, straightened, cropped photo, warm it and add clarity, then export at 48 MP. There should be no seam at the tiles, and the painted area should be where it was painted.
4. **Speed.** With three masks, a slider drag should feel as quick as without. With eight, the picture should keep up.
5. **Copy and paste.** Copy a look with a Brightness mask and a brush mask onto another photo. The Brightness mask should come across and the brush strokes should not.
6. **An old photo.** Open an old edited photo. It should look unchanged and must not be re-sent to Photos.
7. **VoiceOver.** Walk the Masks group with VoiceOver. Every control should say its name and value, and a brush mask should say it is painted by touch.
