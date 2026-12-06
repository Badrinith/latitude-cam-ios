# Latitude 2 — Phase 6B: Detail and Optics Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Add the editor's Detail group (sharpen, clarity, texture, dehaze, noise reduction, colour noise) and Optics group (lens correction, fringe removal, distortion, vignette, vignette midpoint). Both are saved in the recipe and rendered by the one render graph, the same on screen as in a tiled full-size export.

**Architecture:**
- The recipe gains two nested values, `detail` and `optics`, in the `Mixer`/`Grade` pattern: unknown fields are kept, and a missing key reads as neutral. The format becomes 5, and the digest keeps old photos' digests stable.
- Per-pixel work goes in the existing `develop` kernel. That is the vignette, placed by frame position.
- Neighbourhood and geometry work goes in a new **spatial pre-pass**. It runs on the linear source before `develop`: distortion and fringe removal, then noise reduction, sharpen, texture, clarity, colour noise and dehaze. It is skipped entirely when those tools are neutral, so every existing picture stays bit-identical and costs nothing extra.
- Lens correction is Core Image's own, `CIRAWFilter.isLensCorrectionEnabled`. It is switched only when the recipe turns it off.
- Export tiles grow a halo: a tile decodes a larger region, renders it, and is cropped back. A tiled export therefore matches the whole frame.

**Tech Stack:** Swift 6, SwiftUI, Metal, MetalPerformanceShaders (`MPSImageGaussianBlur`, part of the OS), Core Image, XCTest.

**Spec:** `docs/superpowers/specs/2026-11-29-latitude-2-design.md`:
- §7.5, the recipe;
- §8, the stage order, grain sized against the frame, tiled full-size work, and the speed targets;
- §11, the Detail and Optics rows;
- §16, phase 6 (6B).

## Builder's calls

The spec leaves these open; each is recorded here with what it costs if wrong.

1. **Detail and the Optics warps run before `develop`, not in stage 5.** They need neighbouring pixels, and the kernel works one pixel at a time.
   - Detail works on log luminance and rescales each pixel's RGB by the luminance ratio, so it does not shift colour.
   - Cost if wrong: Detail sees the picture before white balance and exposure, so a slider bites differently on a very dark or very bright negative.
2. **Radii.**
   - Clarity and texture are a fraction of the frame's long edge, so they look the same on the preview and the export.
   - Sharpen, noise and fringe radii are in full-size pixels, converted to the texture's scale. They have a floor of 0.5 texture pixel, so a slider on the small preview still visibly does something.
3. **The viewfinder skips the pre-pass,** through a `spatial: false` flag like `grain: false`. The vignette is per pixel, so it does show in the viewfinder.
4. **Lens correction is a switch, on by default,** using the filter's own default.
   - Off sets `isLensCorrectionEnabled = false`.
   - It changes RAW pictures only. A processed HEIF or JPEG already has Apple's correction baked in.
5. **The vignette is lens-like.** It is a gain in scene-linear light, right after exposure and before the film, over the full frame. Crop (6C) does not exist yet, so the vignette is not post-crop; 6C may revisit this.
6. **Distortion keeps the frame filled.** Correcting pincushion scales the picture up, so no empty corner shows.
7. **Fringe removal is defringe only.** It lowers purple and green chroma at strong luminance edges. Lateral colour shift is left to lens correction.

## Global Constraints

- **Platform:** iOS 26 minimum; Swift 6 language mode. No new package dependencies; MetalPerformanceShaders is an OS framework.
- **Recipe rules:**
  - The recipe keeps unknown fields at every level.
  - A known field that is missing reads as its neutral value.
  - A known field that is mistyped makes the whole recipe `RecipeError.notARecipe`, or `.fromTheFuture` for a newer version.
  - `RecipeFormat.version` becomes **5**.
- **Neutral is bit-exact.** A recipe whose detail and optics are neutral renders exactly as before, with no pre-pass, no extra texture and no halo.
- **Clamping:** every value read from a recipe is clamped to its range on the CPU before it reaches a shader. A recipe file may hold any finite number.
- **Every control:**
  - uses the existing editor style (`ToolSlider`, `GlassKey`);
  - has a touch target of at least 44 pt;
  - has an accessibility label and value;
  - resets to neutral on a double tap.
- **Copy** is plain, short English. Where this plan gives exact copy, use it word for word.
- **Visual polish is out of scope.** The owner redesigns the controls after main development.
- **The fixture photo:** never read, open, copy or describe `Packages/LatitudeKit/Tests/Fixtures/sensor.dng`. Tests may load it through the existing `fixture("sensor.dng")` helper, as the current tests do.
- **Git:**
  - Add files by path. No attribution lines.
  - Never push, amend, rebase or switch branches.
  - Never touch `design/ten-decks.html` or `.serena/`.
- **Package tests:** `cd Packages/LatitudeKit && swift test --filter <Class>`.
- **App tests:** `xcodegen generate --spec Latitude2/project.yml >/dev/null && xcodebuild test -project Latitude2/Latitude2.xcodeproj -scheme Latitude2 -destination 'platform=iOS Simulator,id=9A7E1FBC-82AC-44B1-A123-160B209203FD' -derivedDataPath Latitude2/build -only-testing:Latitude2Tests/<Class> 2>&1 | grep -E "Executed|error:|TEST (SUCCEEDED|FAILED)"`.
  - Run one xcodebuild at a time. Never `simctl shutdown all`.
  - After any task that changes the recipe format, run the **full** app suite once. In 6A, a format bump left two app tests expecting the old version.

## Review Focus

1. **A tiled export against the whole frame, with spatial tools on.** A tile's edge must not show a seam, a halo or a different blur. Tests: Task 3's `testTilesMatchTheWholeFrame`, extended in Task 4 with distortion and fringe.
2. **An old photo after the format bump.** A format-4 look must hash to the exact bytes 664b021 wrote; otherwise `CaptureModel.resume()` re-sends every photo to Photos. Test: Task 1, against a literal captured from 664b021.
3. **A RAW opened with lens correction left on.** The decoder must not touch `isLensCorrectionEnabled`, so every existing picture decodes exactly as before. Test: Task 2.
4. **Pixels at the frame's edge under clarity, dehaze and distortion.** There must be no dark or black border, and nothing non-finite. Tests: Task 3's `testFrameEdgesStayClean` and Task 4's `testDistortionKeepsTheFrameFilled`.
5. **A recipe file with absurd values (1e9, −1e9) in every new field.** The render must be finite and equal the render of the clamped values. Tests: Task 3's `testOutOfRangeValuesClamp`, and the editor readouts in Task 5.

---

### Task 1: The recipe's detail and optics (format 5)

**Files:**
- Create: `Packages/LatitudeKit/Sources/LatitudeKit/DetailOptics.swift`.
- Modify: `Recipe.swift`, `RecipeFormat.swift`, `Latitude2/App/Library/FrameImages.swift`.
- Test:
  - `Packages/LatitudeKit/Tests/LatitudeKitTests/RecipeTests.swift`;
  - `PackageTests.swift`, for the version assert;
  - `Latitude2/Tests/FrameImagesTests.swift`;
  - `Latitude2/Tests/CaptureModelTests.swift`, for the golden constant;
  - any app test that asserts the format number.

**Interfaces:**
- Produces:
  - `public struct Detail: Codable, Equatable, Sendable`:
    - Fields `sharpen`, `clarity`, `texture`, `dehaze`, `noise`, `colourNoise: Double`, all defaulting to 0, plus `unknown: [String: JSONValue]`.
    - JSON keys are the field names.
    - Ranges: `sharpen`, `noise` and `colourNoise` are 0...1. `clarity`, `texture` and `dehaze` are -1...1.
    - `static let neutral`; `var isNeutral: Bool` (every field is 0); internal `init?(json: JSONValue)`.
  - `public struct Optics: Codable, Equatable, Sendable`:
    - Fields `lensCorrection: Bool = true`, `fringe = 0.0` (0...1), `distortion = 0.0` (-1...1), `vignette = 0.0` (-1...1), `midpoint = 0.5` (0...1), plus `unknown`.
    - JSON keys: `lensCorrection`, `fringe`, `distortion`, `vignette`, `midpoint`. A missing key reads as its default above, so a missing `midpoint` is 0.5 and a missing `lensCorrection` is true.
    - `var isNeutral: Bool` is `lensCorrection && fringe == 0 && distortion == 0 && vignette == 0`. The midpoint is ignored: with no vignette, it changes nothing.
    - `var warps: Bool` is `fringe != 0 || distortion != 0`.
  - `Recipe.detail` and `Recipe.optics`, always written with every key, as `mixer` is.
  - `RecipeFormat.version == 5`.
  - `FrameImages.digest(_:)`: a look whose detail and optics are neutral hashes the bytes format 4 wrote, with no `detail` or `optics` keys and version 4. The existing reductions (to 3, then 2) then apply on top when their own conditions hold.

- [ ] **Step 1: Write the failing tests:**
  - In `RecipeTests`:
    - `testDetailAndOpticsRoundTrip`: set every field to a non-default value. `encoded()` then decode gives an equal recipe.
    - `testAFormatFourRecipeOpensNeutral`: a format-4 JSON with no `detail` or `optics` decodes with `detail == .neutral` and `optics == Optics()`. It is written back with `"version":5`.
    - `testDetailAndOpticsKeepUnknownFields`: an extra key inside `detail` and inside `optics` survives decode then encode.
    - `testMistypedDetailIsNotARecipe`: `"detail":{"sharpen":"high"}` throws `.notARecipe`.
    - `testMissingMidpointIsHalf`: `"optics":{"vignette":0.4}` decodes with `midpoint == 0.5` and `lensCorrection == true`.
  - In `PackageTests`, the version assert becomes 5.
  - In `FrameImagesTests`:
    - `testAMixerLookDigestsAsFormatFourBytes`: a recipe with `mixer[.red].hue = 0.1` and neutral detail and optics gives `FrameImages.digest(r) == CaptureModelTests.fnv(CaptureModelTests.formatFourRedHue)`.
    - `testAVignetteChangesTheDigest`: `optics.vignette = -0.3` gives a different digest from neutral.
    - `testMidpointAloneKeepsTheDigest`: `optics.midpoint = 0.8` with no vignette gives the neutral digest.
    - The existing format-2 and format-3 golden tests still pass unchanged.
  - In `CaptureModelTests`, add `formatFourRedHue` next to `formatThreeFaded`. It holds the exact bytes that the 664b021 build's `Recipe.encoded()` writes for that look.
    - Capture them by running the old code in a temporary detached worktree of 664b021 under the scratchpad (`git worktree add --detach <path> 664b021`), then remove the worktree.
    - Never derive them from the new code.
- [ ] **Step 2:** Run `swift test --filter RecipeTests` and the two app test classes. The new tests fail.
- [ ] **Step 3:** Implement `DetailOptics.swift`, the `Recipe` fields and decode, the version, and the digest:
  - Follow the `take(_:from:)` pattern in `MixerGrade.swift`. For `lensCorrection`, a missing key is `true` and a non-bool is `nil` (mistyped).
  - Rework `FrameImages.oldest` into a chain. Each step applies only when every step before it did:
    1. When detail and optics are both neutral, drop `detail` and `optics` and go from 5 to 4.
    2. When mixer and grade are neutral too, drop `mixer` and `grade` and go from 4 to 3.
    3. When the film extras hold too, drop them and go from 3 to 2.
  - `EditorModel`'s Reset already carries unknown fields generically through JSON (the 6A fix). Check that it covers `detail` and `optics`, and extend its test if it picks fields by name.
- [ ] **Step 4:** Run `swift test` (full) and the full app suite once. Everything passes.
- [ ] **Step 5:** Commit: `"Latitude 2: the recipe gains detail and optics (format 5)"`.

### Task 2: Vignette in the render graph, lens correction in the decoder

**Files:**
- Modify: `RenderGraph.swift`, `Shaders/Develop.metal`, `RawDecoder.swift`, `Developer.swift`.
- Test: new `Packages/LatitudeKit/Tests/LatitudeKitTests/RenderGraphOpticsTests.swift`, and `RawDecoderTests.swift`.

**Interfaces:**
- Consumes: Task 1's `Recipe.optics`.
- Produces:
  - `DevelopParams` gains three fields at the end, in the same order in Swift and Metal:
    - `float2 fullSize`: the frame's width and height in full-size pixels;
    - `float vignette`: -1...1, clamped;
    - `float vignetteMid`: 0...1, clamped.
  - `RawDecoder.Options.lensCorrection: Bool = true`, with an initializer `init(longEdge:lensCorrection:)`.
  - `Developer.open(_:source:longEdge:lensCorrection:)`, with `lensCorrection: Bool = true`. `Developer.preview` and `Developer.session` take the flag from the recipe they render.

**The vignette:** in `develop`, immediately after the exposure multiply and before `scene` is taken. Run it only when `vignette != 0`:
```
float2 pos = p.origin + (float2(gid) + 0.5) * p.step;          // full-frame pixels
float r = length(pos - 0.5 * p.fullSize) / (0.5 * length(p.fullSize));   // 0 at the centre, 1 at a corner
float w = smoothstep(0.9 * p.vignetteMid, 1.0, r);
rgb *= exp2(1.5 * p.vignette * w);                                       // -1 darkens corners by 1.5 stops
```

**Lens correction:** in `RawDecoder.open`, write `if !options.lensCorrection { f.isLensCorrectionEnabled = false }`. Never assign the property when the option is true. Processed (non-RAW) files ignore the option.

- [ ] **Step 1: Write the failing tests:**
  - In `RenderGraphOpticsTests`, on a flat 0.18 grey `LinearImage` of 300 × 200, built as the other render-graph tests build their inputs:
    - `testVignetteDarkensCornersNotCentre`: with `vignette = -1`, the corner pixel is darker than neutral by more than 0.1 in display value. The centre pixel is within 1/255 of neutral.
    - `testPositiveVignetteLightensCorners`: with `vignette = 1`, the corner is brighter than neutral.
    - `testMidpointMovesTheFalloff`: with `vignette = -1`, a pixel at `r = 0.6` is darker at `midpoint = 0.2` than at `midpoint = 0.8`.
    - `testVignetteIsTheSameInATile`: rendering only the bottom-right 100 × 80 region, with `frame` set to that region, gives the same pixels as that region of the whole-frame render, within 1/255.
    - `testNoVignetteIsBitExact`: `midpoint = 0.9` with `vignette = 0` renders bit-identical to neutral.
  - In `RawDecoderTests`:
    - `testLensCorrectionLeftAloneByDefault`: `open(url, .init())` leaves `isLensCorrectionEnabled` equal to the value a fresh `CIRAWFilter(imageURL:)` has for the same fixture.
    - `testLensCorrectionOff`: `open(url, .init(lensCorrection: false)).isLensCorrectionEnabled == false`.
- [ ] **Step 2:** Run `swift test --filter RenderGraphOpticsTests` and `--filter RawDecoderTests`. The new tests fail.
- [ ] **Step 3:** Implement the params, the shader step, the decoder option and the `Developer` pass-through. Every place that opens a RAW for a recipe passes `recipe.optics.lensCorrection`.
- [ ] **Step 4:** Run the full `swift test`. Everything passes, including `RenderGraphFilmTests`, `RenderGraphMixerGradeTests` and `SpeedTests`.
- [ ] **Step 5:** Commit: `"Latitude 2: vignette in the render graph and a lens correction switch"`.

### Task 3: The spatial pre-pass: Detail, with tiled export halos

**Files:**
- Create: `Packages/LatitudeKit/Sources/LatitudeKit/SpatialPass.swift`, `Packages/LatitudeKit/Sources/LatitudeKit/Shaders/Spatial.metal`.
- Modify:
  - `RenderGraph.swift`;
  - `Developer.swift` (`DevelopSession.tile`);
  - `Latitude2/App/Viewfinder/ViewfinderRenderer.swift`: its three `graph.encode` calls pass `spatial: false`.
- Test: new `Packages/LatitudeKit/Tests/LatitudeKitTests/RenderGraphDetailTests.swift`, `DeveloperTests.swift`, `SpeedTests.swift`.

**Interfaces:**
- Consumes: Task 1's `Detail` and `Optics.warps`.
- Produces:
  - `struct SpatialPass: Sendable`:
    - `init(gpu: GPU) throws`.
    - `static func needed(_ r: Recipe) -> Bool`: `!r.detail.isNeutral || r.optics.warps`.
    - `static func halo(_ r: Recipe, fullSize: CGSize) -> Int`: 0 when the pass is not needed. Otherwise `Int(ceil(3 * σmax)) + 4` full-size pixels, where `σmax` is the largest full-size sigma in use (see the maths below).
    - `func encode(_ source: MTLTexture, sourceFrame: CGRect, into target: MTLTexture, frame: CGRect, fullSize: CGSize, recipe: Recipe, on cb: MTLCommandBuffer) throws`. In this task, `sourceFrame == frame` is a precondition; Task 4 lifts it.
  - `RenderGraph.encode` and `render` gain `spatial: Bool = true` and `sourceFrame: CGRect? = nil`, where nil means `frame`.
    - When `spatial && SpatialPass.needed(recipe)`, the pass writes an intermediate texture the size of the source texture, and `develop` reads that instead of the source.
    - Otherwise nothing changes.
  - `DevelopSession.tile(region)`, with `pad = SpatialPass.halo(recipe, fullSize)`:
    - decode `outer = region.insetBy(dx: -pad, dy: -pad) ∩ frame`;
    - render it with `frame: outer`;
    - blit the `region` part into a texture of `region`'s size.
    - When `pad == 0`, the path is exactly today's, with no blit.

**The Detail maths.** All of it runs in the pass, on the linear source. Notation:
- `luma` is the constants in `Develop.metal`.
- `k` is source texture pixels per full-size pixel: `source.width / sourceFrame.width`.
- `E` is the frame's long edge in full-size pixels.

Steps:
- **Sigmas, in texture pixels:**
  - sharpen: `σs = max(1.0·k, 0.5)`;
  - texture: `σt = max(0.002·E·k, 0.5)`;
  - clarity and dehaze: `σc = max(0.01·E·k, 0.5)`;
  - colour noise: `σn = max(3·k, 0.5)`.
  - For the halo, use the same sigmas in full-size pixels: divide by `k`, with no floor.
  - A blur whose tool is 0 is not run.
- **Blurs:** `MPSImageGaussianBlur` with `edgeMode = .clamp`.
  - The first is on one packed rgba16Float texture of `(L, minRGB, Y, 0)`, where `Y = dot(rgb, luma)`, `L = log2(max(Y, 1e-6))` and `minRGB = min(r, g, b)`.
  - Colour noise blurs a second texture, of `rgb / max(Y, 1e-6)`.
- **Noise reduction**, when `noise > 0`:
  - A bilateral filter on `L`, in its own kernel.
  - Radius `clamp(ceil(2·k), 1, 6)` texture pixels; spatial sigma = radius / 2; range sigma `0.15 + 0.35·noise` stops.
  - `L1 = mix(L, Lbilateral, noise)`. Otherwise `L1 = L`.
- **Sharpen, texture and clarity:**
  - `L2 = L1 + 1.5·sharpen·clamp(L − Gs(L), −0.5, 0.5) + 1.0·texture·clamp(L − Gt(L), −1, 1) + 0.6·clarity·clamp(Gt(L) − Gc(L), −1, 1)·m`.
  - Here `m = 1 − smoothstep(2, 6, |L − log2(0.18)|)`, which keeps clarity off the deep shadows and blown highlights.
- **Apply:** `rgb1 = rgb · exp2(L2 − L)`, `Y1 = Y · exp2(L2 − L)`.
- **Colour noise**, when `colourNoise > 0`:
  - `ratio = rgb / max(Y, 1e-6)`.
  - `rgb2 = mix(ratio, Gn(ratio), colourNoise) · Y1`.
  - Otherwise `rgb2 = rgb1`.
- **Dehaze**, with `v = Gc(minRGB)` and `mY = Gc(Y)`:
  - `dehaze > 0`: `h = 0.8·dehaze·v`; `rgb3 = max(rgb2 − h, 0) · mY / max(mY − h, 0.2·mY)`.
  - `dehaze < 0`: `rgb3 = rgb2 + 0.5·|dehaze|·(mY − rgb2)`.
  - Otherwise `rgb3 = rgb2`.
- **Output:** `clamp(rgb3, 0, 65504)`, alpha 1.

- [ ] **Step 1: Write the failing tests.** In `RenderGraphDetailTests`, use synthetic `LinearImage`s of about 256 × 256 unless a test says otherwise. "Display" means the rendered output.
  - `testNeutralSkipsThePass`: `SpatialPass.needed(.neutral) == false` and `halo(.neutral, …) == 0`.
  - `testSharpenRaisesEdgeContrast`: a vertical step edge, 0.1 on the left and 0.4 on the right.
    - With `sharpen = 1`, the pixel just left of the edge is darker than neutral and the pixel just right is brighter, each by more than 1/255.
    - A pixel 40 px from the edge is within 1/255 of neutral.
  - `testClarityRaisesLocalContrast`: a soft gradient with a mid-size blob. Measure the blob's contrast against its surround as the max minus min of display luminance in a window.
    - With `clarity = 1`, it rises by more than 10%.
    - With `clarity = -1`, it falls.
  - `testNoiseReductionLowersNoise`: 0.18 grey with seeded luminance noise of ±20%.
    - With `noise = 1`, the standard deviation of display luminance is less than 0.6× neutral's.
    - The mean stays within 2/255.
  - `testColourNoiseRemovesSpeckle`: 0.18 grey with seeded chroma noise.
    - With `colourNoise = 1`, the standard deviation of `r − b` falls below half of neutral's.
    - Mean luminance stays within 2/255.
  - `testDehazeRaisesContrastOfAHazyPatch`: a pattern under a veil, `0.3·pattern + 0.4`.
    - `dehaze = 1` raises the display standard deviation and lowers the minimum channel.
    - `dehaze = -1` lowers the standard deviation.
  - `testFrameEdgesStayClean`: on flat 0.18 grey, with clarity, texture, dehaze and sharpen all at 1, every pixel is within 1/255 of neutral, edges and corners included.
  - `testOutOfRangeValuesClamp`:
    - Every detail field at `1e9` renders finite, and identical to every field at its upper bound.
    - Every field at `-1e9` renders identical to every field at its lower bound.
  - `testExtremesStayFinite`: inputs `65504`, `0` and `1e-6`, with every tool at full, stay finite.
  - In `DeveloperTests`, `testTilesMatchTheWholeFrame`:
    - Use the `sensor.dng` fixture and a recipe with sharpen 1, clarity 1, texture -0.5, dehaze 0.6, noise 1 and colourNoise 1.
    - Render the whole frame at full size, and two `Developer.tile` regions: one interior 512 × 512, and one touching the bottom-right corner.
    - The two agree within 2/255 at every pixel of each region.
  - In `SpeedTests`, two timings. They guard against a gross slowdown; the phone targets are checked on the Duo.
    - `testPreviewDevelopTimeWithDetail`: the existing preview timing with every Detail tool on. Print it as `PREVIEW_DETAIL_SECONDS` and `XCTAssertLessThan(each, 1.0)`.
    - The export timing with Detail on, printed as `EXPORT_DETAIL_SECONDS`, with a loose ceiling of 4 s on the Mac.
- [ ] **Step 2:** Run `swift test --filter RenderGraphDetailTests`. The tests fail.
- [ ] **Step 3:** Implement the pass, the `RenderGraph` wiring, the tile halo and the viewfinder flag.
  - Keep `develop` unchanged.
  - Make intermediate textures through `GPU.texture`, or through a single-channel equivalent you add beside it. Release them after the command buffer.
- [ ] **Step 4:** Run the full `swift test`, then build the app and run `ViewfinderRendererTests`. Everything passes. Paste the printed timings into the report.
- [ ] **Step 5:** Commit: `"Latitude 2: Detail in a spatial pre-pass, with halos for tiled export"`.

### Task 4: Distortion and fringe removal in the pre-pass

**Files:**
- Modify: `SpatialPass.swift`, `Shaders/Spatial.metal`, `Developer.swift`.
- Test: new `Packages/LatitudeKit/Tests/LatitudeKitTests/RenderGraphWarpTests.swift`, and `DeveloperTests.swift`.

**Interfaces:**
- Consumes: Task 3's `SpatialPass`, and `Optics.warps`.
- Produces:
  - `SpatialPass.encode` accepts a `sourceFrame` larger than `frame`, so the source can cover more of the picture than the output.
  - `static func sourceRect(for outer: CGRect, recipe: Recipe, fullSize: CGSize) -> CGRect`: the full-size region whose pixels the warp reads for `outer`. It is `outer` when `distortion == 0`.
  - `DevelopSession.tile` decodes `sourceRect(for: outer, …)` and passes it as `sourceFrame`.
  - When `fringe > 0`, `halo` adds `3·max(2, …)` full-size pixels.

**The warp.** It runs per output pixel, at full-frame position `p`, with `c = fullSize / 2` and `R = 0.5·length(fullSize)`:
```
float2 u = (p - c) / R;  float r2 = dot(u, u);
float kd = -0.15 * distortion;                 // +1 corrects barrel: corners pull outward
float s = 1.0 / (1.0 + max(kd, 0.0));          // correcting pincushion scales up, so the frame stays filled
float2 q = c + R * u * s * (1.0 + kd * r2);    // where to read, in full-frame pixels
```
- Read the source bilinearly at `q`, mapped into `sourceFrame`'s texture and clamped to the texture's edge.
- The warp runs first, into its own intermediate texture. The Detail steps then work on the warped picture.

**`sourceRect`:**
1. Map points along `outer`'s perimeter, every 8 px, through the warp.
2. Take their bounding box and outset it by 4 px.
3. Round outwards to whole pixels, and intersect with the frame.

**Fringe removal**, when `fringe > 0`. It runs after the warp and before noise reduction:
- `σf = max(2·k, 0.5)` texture pixels; `e = smoothstep(0.1, 0.5, |L − Gf(L)|)`.
- Work in the pixel's OKLab, using `OKLab`'s matrices, passed as in 6A. `hue` is in degrees.
  - `wPurple = smoothstep(270, 285, hue) · (1 − smoothstep(330, 345, hue))`.
  - `wGreen = smoothstep(110, 125, hue) · (1 − smoothstep(165, 180, hue))`.
- `C' = C · (1 − fringe · e · max(wPurple, wGreen))`, then convert back to RGB.

- [ ] **Step 1: Write the failing tests:**
  - `testDistortionLeavesTheCentre`: with `distortion = ±1`, the centre pixel of a checker image is within 1/255 of neutral.
  - `testPositiveDistortionPushesCornersOut`: a small bright dot two-thirds of the way to a corner. With `distortion = 1` its centroid moves away from the centre. With `-1` it moves towards the centre.
  - `testDistortionKeepsTheFrameFilled`: on a flat 0.18 grey, `distortion = -1` and `+1` give no output pixel below 0.9× neutral's value, so there are no black corners.
  - `testSourceRectCoversEveryRead`: a 256 × 256 tile at the bottom-right corner of a 4000 × 3000 frame, with `distortion = 1` and `-1`. Every pixel's `q` lies inside `sourceRect`.
  - `testFringeRemovesPurpleAtAnEdge`, at `fringe = 1`:
    - A 2 px purple line beside a bright-to-dark edge loses more than half its OKLab chroma.
    - A broad purple area away from any edge stays within 1/255.
    - A broad red area beside the same edge stays within 2/255.
  - In `DeveloperTests`, extend `testTilesMatchTheWholeFrame` with a second recipe that adds `distortion = 0.7` and `fringe = 1`. The bound is the same 2/255.
- [ ] **Step 2:** Run `swift test --filter RenderGraphWarpTests`. The tests fail.
- [ ] **Step 3:** Implement the warp, `sourceRect`, the fringe step and the tile change.
- [ ] **Step 4:** Run the full `swift test`. Everything passes.
- [ ] **Step 5:** Commit: `"Latitude 2: distortion and fringe removal in the spatial pre-pass"`.

### Task 5: The Detail and Optics groups in the editor

**Files:**
- Modify: `Latitude2/App/Editor/EditorControls.swift`, `EditorScreen.swift`, and `EditorRenderer.swift` (to reopen on a lens-correction change).
- Test: `Latitude2/Tests/EditorScreenTests.swift`, `EditorRendererTests.swift`.

**Interfaces:**
- Consumes: Task 1's fields, and Task 2's `Developer.open(…, lensCorrection:)`.
- Produces:
  - `EditorGroup` gains `.detail` ("Detail") and `.optics` ("Optics"). The order is now Film, Light, Curve, Colour, Mixer, Grade, Detail, Optics.
  - `Tool.tools(.detail)`:
    - `Tool("Sharpen", \.detail.sharpen, 0...1, 0.01)`
    - `signed("Clarity", \.detail.clarity)`
    - `signed("Texture", \.detail.texture)`
    - `signed("Dehaze", \.detail.dehaze)`
    - `Tool("Noise reduction", \.detail.noise, 0...1, 0.01)`
    - `Tool("Colour noise", \.detail.colourNoise, 0...1, 0.01)`
  - `Tool.tools(.optics)`:
    - `Tool("Fringe removal", \.optics.fringe, 0...1, 0.01)`
    - `signed("Distortion", \.optics.distortion)`
    - `signed("Vignette", \.optics.vignette)`
    - `Tool("Midpoint", \.optics.midpoint, 0...1, 0.01)`
  - Readouts are out of 100, as for the other tools; the default midpoint reads "50".
  - The Optics panel shows a `Toggle("Lens correction", …)` above its sliders. It is bound through `model.change`, so it is one undo step. Accessibility hint: "Changes RAW pictures only."
  - Turning lens correction on or off reopens the negative with the new flag, the same way a change of source reopens it (4B). A late result from the old open is dropped, as today.

- [ ] **Step 1: Write the failing tests:**
  - In `EditorScreenTests`:
    - Update `testGroupsInTheMockupsOrder` to `["Film", "Light", "Curve", "Colour", "Mixer", "Grade", "Detail", "Optics"]`.
    - `testDetailTools`: the labels are `["Sharpen", "Clarity", "Texture", "Dehaze", "Noise reduction", "Colour noise"]`. Writing 0.4 through the fourth tool's key sets `recipe.detail.dehaze`.
    - `testOpticsTools`: the labels are `["Fringe removal", "Distortion", "Vignette", "Midpoint"]`.
    - `testMidpointResetsToHalf`: after setting `optics.midpoint = 0.9`, `model.resetTool(\.optics.midpoint)` leaves it at 0.5.
    - Extend `testEveryRangeHoldsTheNeutralValue` over the new tools.
    - `testHugeValuesReadOut`: on every new tool, readouts for `1e19` and `-1e19` do not trap and show the ends of the range.
    - `testDetailAndOpticsCopyPasteAndUndo`: copy a look with detail and optics set, paste it on another frame, then undo and redo, as 6A's mixer test does.
  - In `EditorRendererTests`, `testLensCorrectionChangeReopens`: once the renderer is ready, changing `optics.lensCorrection` to false starts a second open with `lensCorrection: false`. Use the test seams the existing source-change test uses.
- [ ] **Step 2:** Run `EditorScreenTests` and `EditorRendererTests`. The new tests fail.
- [ ] **Step 3:** Implement the groups, the tools, the toggle and the reopen.
- [ ] **Step 4:** Run the full app suite once. Everything passes. Then open the editor in the simulator on the demo frame, take a screenshot of each new panel, and move one slider in each to see the picture change. Report what you saw.
- [ ] **Step 5:** Commit: `"Latitude 2: the editor's Detail and Optics"`.

---

## Owner checks on the Duo

These come after the final review and a Release install.

1. Sharpen and Texture on a detailed scene, such as foliage or fabric. Look at 100% after export.
2. Clarity and Dehaze on a hazy or flat landscape.
3. Noise reduction and Colour noise on a night shot at high ISO.
4. Optics on suitable RAWs:
   - Lens correction off and on, with a wide-lens RAW.
   - Distortion on a building.
   - Fringe removal on branches against a bright sky.
5. Vignette and Midpoint. The vignette also shows in the viewfinder when the camera's look has one.
6. Export a full-size photo with every Detail tool on. Check for seams, and note how long it takes.
7. An old edited photo looks unchanged and is not sent to Photos again.
