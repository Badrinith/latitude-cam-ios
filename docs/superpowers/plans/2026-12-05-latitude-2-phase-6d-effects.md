# Latitude 2 — Phase 6D: Effects Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** The editor's Effects group: light leak, dust and scratches, film border, date stamp and glow. They are saved in the recipe and rendered by the one render graph, the same on screen as in a tiled full-size export.

**Architecture:**
- **Nothing is built yet.** At 22e9e0b no effect exists in the recipe, the shaders or the editor. Glow has no relative either: Film's `halation` is stored but never drawn, and Film's bloom has no field. So all five effects are new. Owner's call (2026-12-06): glow and bloom are one tool, Glow, in Effects; Film gets no bloom field and the spec's Film row drops bloom. Halation stays with Film and is not part of 6D. The border is drawn inside the picture.
- **The recipe** gains one nested value, `effects`, in the `Detail`/`Optics`/`Crop` pattern. The format becomes 7.
- **Four effects are per pixel** and go at the end of the `develop` kernel: light leak, dust and scratches, the date stamp and the border. Each is a pure function of the pixel's position in the output picture and the photo's seed. So tiles match the whole frame with no halo, and each stage is skipped at neutral.
- **Glow needs neighbours.** It goes in the 6B spatial pre-pass as its last step, on output pixels, using the pass's existing `blur`. Its radius is a fixed fraction of the output's long edge, so the tile halo grows by a bounded amount.
- **Placement uses the output picture.** That is the post-crop frame, as 6C builder's call 5 set for vignette and grain. A new `picture` rect tells the kernel where the output picture sits in the frame. It is the whole frame everywhere except the editor canvas, where it is the crop window. So a border or a date drawn in the editor lands where the export puts it.
- **The date** comes from the negative's `shotAt`. It reaches the graph as a `StampDate` beside the seed, never through the recipe. A pasted look stamps each photo with its own day.

**Tech Stack:** Swift 6, SwiftUI, Metal (the existing `develop` and `SpatialPass` kernels), XCTest.

**Spec:** `docs/superpowers/specs/2026-11-29-latitude-2-design.md`:
- §11 table: the Effects row ("Light leak, dust and scratches, film border, date stamp, glow");
- §11 "Always present" (copy, paste, named recipes, reset) and "Double-tap a control to reset it";
- §8: stage order, grain sized against the frame, all full-size work tiled;
- §7.5: the recipe rules;
- §14: VoiceOver, every control has a name and a value;
- §16: phase 6 (6D).

## Builder's calls

The spec names the five effects and nothing more. Each call below says what it costs if it is wrong.

1. **Where each effect sits.** §8 has no stage for effects.
   - Glow is light, so it goes in scene-linear light, at the end of the pre-pass, before `develop`.
   - The light leak and the dust and scratches act on display values, after Blacks and before the sRGB encode.
   - The date stamp comes after the Curve and before grain, so grain lies over it as it would over a stamp on film.
   - The border comes last, after grain, and is flat.
   - Cost if wrong: moving a block of the kernel.
2. **Each effect gets the fewest controls that work.**
   - Light leak, dust and scratches, and glow are each one 0…1 amount.
   - The border is a choice of None, Black or White.
   - The date stamp is on or off.
   - There is no leak side, colour or shape choice, and no border width, glow radius or stamp format.
   - Cost if wrong: one recipe field and one control each.
3. **The light leak** is warm (display `(1.0, 0.45, 0.15)`). It is screened in from the output picture's right edge. Its strength along the edge varies with the photo's seed, so each photo gets its own leak and every tile of it the same.
4. **Dust and scratches lighten the picture,** as dust on a negative prints white. This holds whatever the stock, slide included.
   - Specks fall on a seeded grid.
   - Up to four scratches run parallel to the long edge.
   - Both are sized against the output picture's long edge and anti-aliased over the pixel footprint. A thumbnail and a 48 MP export therefore show the same marks.
5. **The border is drawn inside the picture, over its edges.** It is not added around the picture, so the output size never changes.
   - Black is a filed-out negative carrier: a slightly rough edge with rounded inner corners.
   - White is a clean print margin.
   - The width is 3.5% of the short edge on every side.
   - Cost if wrong: adding a border around the picture changes `outputSize`, the exporter grid and the editor canvas.
6. **The date stamp** is the 1990s compact-camera stamp.
   - It uses orange seven-segment digits reading `DD MM 'YY` (`05 12 '26`), the owner's order, in the output picture's bottom-right corner, upright, with a soft glow.
   - The day comes from `Negative.shotAt` in the phone's current time zone, because the negative stores no time zone.
   - A date outside 1905…2254 shows no stamp.
   - Cost if wrong: the order of three numbers, or a time zone field on the negative.
7. **Effects travel with a pasted look and with named recipes, unlike crop.** They are part of the look. The date digits always come from the target photo. Reset in the Effects group resets the whole look, as in every group but Crop.
8. **The editor places effects on the crop window.** In the editor, `picture` is the crop rectangle, not the whole uncropped canvas. The 6B vignette moves to `picture` as well, so the editor's vignette matches the export's. Grain stays as 6C left it.
   - With no crop, `picture` is the whole frame, so nothing changes outside the editor.
   - Cost if wrong: one argument in `Developer.encode`.
9. **The viewfinder never shows effects.** Its recipe is `CaptureModel.liveRecipe`, which is always neutral beyond the film, and it passes no date. No viewfinder code changes.
10. **Glow:**
    - It keys on brightness after exposure. Its weight is `smoothstep(0.6, 1.6, Y × 2^(exposure + push))`, with Y the P3 luminance.
    - It adds `amount × 0.6` times the blurred bright part.
    - Its sigma is `0.015 ×` the output's long edge, at the texture's scale, with the pass's 0.5 px floor.
    - The amount scales only the strength, never the radius, so no recipe value can grow a texture or the halo.

## Global Constraints

- **Platform:** iOS 26 minimum; Swift 6 language mode. No new package dependencies.
- **Recipe rules:**
  - The recipe keeps unknown fields at every level.
  - A known field that is missing reads as neutral.
  - A known field that is mistyped makes the whole recipe `RecipeError.notARecipe`, or `.fromTheFuture` for a newer version. That includes a border name this build does not know.
  - `RecipeFormat.version` becomes **7**.
- **Neutral is bit-exact.** A recipe whose effects are neutral renders exactly as before:
  - the same path (`SpatialPass.needed` unchanged);
  - the same output size;
  - the same bytes, whole and in tiles;
  - the same digest.

  A date passed with the stamp off changes nothing.
- **Clamping** happens on the CPU before any value reaches a shader. A recipe file or the code may hold any Double, including NaN and ±infinity:
  - `leak`, `dust` and `glow` go to 0…1, and a non-finite value reads as 0.
  - No effect value ever reaches `Int()`, a texture size or the halo.
- **Every control:**
  - uses the existing editor style (`ToolSlider`, `GlassKey`, and the `Toggle` used for lens correction);
  - has a touch target of at least 44 pt;
  - has an accessibility label and value;
  - resets on a double tap. The keys and the toggle are their own reset.
- **Copy:** plain and short. Use exact copy where this plan gives it.
- **Visual polish is out of scope.** The owner redesigns the controls after main development.
- **The fixture photo:** never read, open, copy or describe `Packages/LatitudeKit/Tests/Fixtures/sensor.dng`. Tests may load it through the existing `fixture("sensor.dng")` helper.
- **Git:**
  - Add files by path. No attribution lines.
  - Never push, amend, rebase or switch branches.
  - Never touch `design/ten-decks.html` or `.serena/`.
- **Package tests:** `cd Packages/LatitudeKit && swift test` (add `--filter <Class>` while iterating).
- **App tests:** `xcodegen generate --spec Latitude2/project.yml >/dev/null && xcodebuild test -project Latitude2/Latitude2.xcodeproj -scheme Latitude2 -destination 'platform=iOS Simulator,id=C0CA58BA-3800-4CD0-A185-7C9E60BA77A7' -derivedDataPath Latitude2/build` (add `-only-testing:Latitude2Tests/<Class>` while iterating).
  - Run one xcodebuild at a time. Never `simctl shutdown all`.
  - After the format bump, run the **full** app suite once.

## Review Focus

1. **A tiled export with every effect on, cropped and rotated.** There must be no seam in the glow and no shifted border, stamp, speck or leak at tile edges, including the partial bottom-right tile. Tests: Task 2 `testEffectTilesEqualTheWholeFrame` (bit-equal) and Task 3 `testGlowTilesMatchTheWholeFrame` (within 2/255).
2. **An old photo after the format bump.** A format-6 look must hash to the exact bytes 22e9e0b wrote. Otherwise `CaptureModel.resume()` re-sends it to Photos. Test: Task 1 `testFormatSixLookKeepsItsDigest`, against the literal below, captured from a 22e9e0b build.
3. **The editor against the export on a cropped photo.** The border and stamp must sit on the crop window in the editor and on the output's edges in the export. Test: Task 2 `testEditorPlacesEffectsOnTheCropWindow`.
4. **A recipe or code path with absurd effect values:** 1e300, −1e9, NaN, infinity. Nothing may trap, the halo must stay bounded, and the render must equal the clamped one. Tests: Task 1 `testAbsurdEffectsDecodeAndClamp`, Task 2 `testAbsurdEffectsRenderAsClamped`, Task 3 `testGlowHaloIsBounded`, Task 4 `testHugeEffectValuesReadOut`.
5. **A date stamp on a rotated crop, and at thumbnail size.** The stamp must sit upright in the output's bottom-right corner, at the same place relative to the picture at every scale. A date out of range must show nothing. Tests: Task 1 `testStampDate`, Task 2 `testStampSitsBottomRightAtEveryScale`.

---

### Task 1: The recipe's effects (format 7), `StampDate`, and the digest

**Files:**
- Create:
  - `Packages/LatitudeKit/Sources/LatitudeKit/Effects.swift`
  - `Packages/LatitudeKit/Tests/LatitudeKitTests/EffectsTests.swift`
- Modify:
  - `Packages/LatitudeKit/Sources/LatitudeKit/Recipe.swift`
  - `RecipeFormat.swift` (7)
  - `Latitude2/App/Library/FrameImages.swift` (`digest`, `oldest`)
- Test:
  - `Packages/LatitudeKit/Tests/LatitudeKitTests/RecipeTests.swift`, `PackageTests.swift`, `CropTests.swift` (the version-6 literals become 7 where they test the current format)
  - `Latitude2/Tests/FrameImagesTests.swift`, `CaptureModelTests.swift`, `SmokeTests.swift`

**Interfaces:**
- Produces:
  - `public enum FilmBorder: String, CaseIterable, Sendable { case none, black, white }`, with `var title: String`: "None", "Black", "White".
  - `public struct Effects: Codable, Equatable, Sendable`, with these fields and neutral defaults:
    - `leak = 0.0`, `dust = 0.0`, `glow = 0.0`, each 0…1
    - `border = FilmBorder.none`
    - `dateStamp = false`
    - `unknown: [String: JSONValue] = [:]`
  - `Effects` also has:
    - `isNeutral`: all exactly zero, none or false;
    - `init?(json:)`, using `take` and `decodeObject` as `Optics` does (border a string, dateStamp a bool);
    - `func clamped() -> Effects`, with non-finite values reading as 0.
  - JSON keys: `leak`, `dust`, `border`, `dateStamp`, `glow`.
  - `Recipe.effects: Effects`, under JSON key `"effects"`.
  - `public struct StampDate: Equatable, Sendable`, with:
    - `year: Int` (two digits), `month: Int`, `day: Int`;
    - `init?(_ date: Date, calendar: Calendar = .current)`: nil unless `date.timeIntervalSinceReferenceDate` is in −3.0e9…8.0e9;
    - `var text: String`, for example `"05 12 '26"`.

- [ ] **Step 1: Write the failing tests.**
  - `testNeutralEffectsRoundTrip`:
    - `Recipe.neutral.effects.isNeutral`.
    - A recipe with every effect set encodes and decodes equal.
    - A recipe with no `"effects"` key reads as neutral.
  - `testUnknownEffectFieldsSurvive`: `{"effects":{"leak":0.3,"later":[1]}}` encodes back with `later` kept.
  - `testMistypedEffectsAreNotARecipe`. Each of these throws `.notARecipe`:
    - `"dateStamp":"yes"`;
    - `"glow":"x"`;
    - `"border":"polaroid"`.
  - `testAbsurdEffectsDecodeAndClamp`:
    - The decoded `leak` 1e300, `dust` −1e9 and `glow` 1e300 clamp to 1, 0 and 1.
    - `Effects(leak: .nan, dust: .infinity, glow: -.infinity).clamped()` is (0, 0, 0).
  - `testStampDate`:
    - 2026-12-05 12:00 in UTC reads `"05 12 '26"`.
    - 2009-01-31 reads `"'09 01 31"`.
    - `Date(timeIntervalSinceReferenceDate: 1e300)` and `.distantPast` give nil.
  - Package version checks: `RecipeFormat.version == 7` and `Recipe.neutral.version == 7`.
  - App, `testFormatSixLookKeepsItsDigest`:
    - `var r = Recipe.neutral`, with `r.crop = Crop(aspect: .square, rect: CGRect(x: 0.125, y: 0, width: 0.75, height: 1))`.
    - `FrameImages.digest(r)` equals `CaptureModelTests.fnv(CaptureModelTests.formatSixSquare)`.
    - Setting `r.effects.leak = 0.2` makes the two differ.
  - Add the literal to `CaptureModelTests`. It was captured by encoding that recipe in a 22e9e0b build (`git archive 22e9e0b`, `swift test`). Do not regenerate it:

    ```swift
    nonisolated static let formatSixSquare = #"{"blacks":0,"contrast":0,"crop":{"aspect":"square","flipped":false,"horizontal":0,"quarterTurns":0,"rect":[0.125,0,0.75,1],"straighten":0,"turned":false,"vertical":0},"curve":{"all":[0,0.25,0.5,0.75,1],"blue":[0,0.25,0.5,0.75,1],"green":[0,0.25,0.5,0.75,1],"red":[0,0.25,0.5,0.75,1]},"detail":{"clarity":0,"colourNoise":0,"dehaze":0,"noise":0,"sharpen":0,"texture":0},"exposure":0,"film":{"fade":0,"grain":0.18,"grainSize":0.4,"push":0,"stockID":"neutral-200","strength":1},"grade":{"balance":0,"highlights":{"amount":0,"hue":0},"midtones":{"amount":0,"hue":0},"shadows":{"amount":0,"hue":0}},"highlights":0,"mixer":{"aqua":{"brightness":0,"hue":0,"saturation":0},"blue":{"brightness":0,"hue":0,"saturation":0},"green":{"brightness":0,"hue":0,"saturation":0},"magenta":{"brightness":0,"hue":0,"saturation":0},"orange":{"brightness":0,"hue":0,"saturation":0},"purple":{"brightness":0,"hue":0,"saturation":0},"red":{"brightness":0,"hue":0,"saturation":0},"yellow":{"brightness":0,"hue":0,"saturation":0}},"optics":{"distortion":0,"fringe":0,"lensCorrection":true,"midpoint":0.5,"vignette":0},"saturation":0,"shadows":0,"tint":0,"version":6,"vibrance":0,"whites":0}"#
    ```

  - The existing golden digests (`formatFiveDefault`, `formatFourRedHue` and the older ones) still pass unchanged.
- [ ] **Step 2:** Run the package tests and `FrameImagesTests`, and see the new ones fail.
- [ ] **Step 3: Implement.**
  - Decode `effects` as `crop` is decoded, and encode it after `crop`.
  - `digest`: when `effects.isNeutral`, drop `"effects"` and map version 7 to 6. Only then apply 6C's existing chain.
    - `noCrop` now also requires no effects.
    - `oldest` gains a `dropCrop:` flag, so a format-7 look with a crop but no effects stops at version 6.
- [ ] **Step 4:** Run the package suite, then the full app suite. Expect only the version literals listed above to need the bump.
- [ ] **Step 5:** Commit: "Latitude 2: the recipe's effects (format 7)".

---

### Task 2: Light leak, dust and scratches, date stamp and border in `develop`

**Files:**
- Modify:
  - `Packages/LatitudeKit/Sources/LatitudeKit/Shaders/Develop.metal`: new `DevelopParams` fields, appended; the vignette reads `picture`.
  - `RenderGraph.swift`: the params, plus `stamp` and `picture` on `render`, `encode` and `renderInTiles`.
  - `Developer.swift`: `OpenNegative.stamp`, `open`, `render`, `encode` (`picture` from the crop window when `crop: false`), and `session`/`DevelopSession` (`stamp`).
- Test: `Packages/LatitudeKit/Tests/LatitudeKitTests/RenderGraphEffectsTests.swift`

**Interfaces:**
- Consumes: Task 1's `Effects`, `FilmBorder` and `StampDate`.
- Produces:
  - `RenderGraph.render(..., stamp: StampDate? = nil, picture: CGRect? = nil)`, and the same two arguments on `encode` and `renderInTiles`.
    - `picture` is in the same pixels as `frame`, that is, output pixels. Nil means `(0, 0, outputSize)`.
    - Tiles always pass the whole output.
  - `OpenNegative.stamp: StampDate?`. `Developer.open` and `Developer.session` read it from `store.negative(id).shotAt`.
  - `Developer.encode(..., crop: false)` passes `picture`. This is `crop.clamped().rect` scaled by `g.uncropped().outputSize`.
  - New `DevelopParams` fields, appended after `vignetteMid`. Each effect is skipped at 0, none or off:
    - `float4 picture` (origin xy, size zw)
    - `float leak`
    - `float dust`
    - `uint border` (0 none, 1 black, 2 white)
    - `int4 stamp` (dd, mm, yy, on), drawn in that order; `on` = `dateStamp && stamp != nil`

- [ ] **Step 1: Write the failing tests.** Use the 6C test pattern: the 300×200 `pattern` image, `seed: 3`, and tiles of 128, which leave a partial 44×72 bottom-right tile.
  - `testNeutralEffectsAreBitExact`:
    - The recipe has neutral effects, `effects.unknown = ["later": 1]`, and is rendered with `stamp: StampDate(...)`.
    - `SpatialPass.needed` is false.
    - The size is equal, and the whole-frame bytes and tile bytes equal the render with `stamp: nil, picture: nil`.
    - Repeat through `Developer.session(...).tile` on the partial bottom-right region, as `testNeutralCropIsBitExact` does.
  - `testEachEffectChangesOnlyWhereItShould`:
    - A leak of 1 changes the right tenth of the picture and leaves the left tenth bit-equal.
    - A white border makes every pixel within 3% of the short edge read ≥ 0.9, and leaves the centre bit-equal.
    - A black border makes those pixels ≤ 0.02.
    - A dust of 1 changes some pixels and only ever lightens one (each channel ≥ the neutral render − 1/255).
    - A date stamp of `05 12 '26` changes pixels only inside the bottom-right 40% × 15% of the picture, and turns them orange (r > g > b).
  - `testEffectTilesEqualTheWholeFrame`: every per-pixel effect on, plus grain 0.5 and a 4:5 crop with one quarter turn. `renderInTiles` (tile 128) is bit-equal to `render`.
  - `testEditorPlacesEffectsOnTheCropWindow`:
    - The setup:
      - the crop is `rect (0.25, 0, 0.5, 1)` on 300×200, an integer window;
      - grain is 0, the border is white, the stamp is on, and the leak is 0.5.
    - Through `Developer.encode(crop: false)`, columns 75..<225 of the canvas equal the cropped `render` within 1/255.
    - The canvas outside the window is unchanged by the effects.
  - `testStampSitsBottomRightAtEveryScale`:
    - With a quarter turn and a 4:5 crop, the orange pixels' bounding box, in normalized output coordinates, sits in the bottom-right corner.
    - It agrees within 0.01 between a full render and a render opened at a quarter of the long edge.
  - `testAbsurdEffectsRenderAsClamped`:
    - `Effects(leak: 1e300, dust: -1e9)`, and separately `leak: .nan`, render bit-equal to their `clamped()` recipes.
    - Every output value is finite.
- [ ] **Step 2:** Run `swift test --filter RenderGraphEffectsTests` and see it fail.
- [ ] **Step 3: Implement.**
  - **Position:** in the kernel, `u = (framePos - picture.xy) / picture.zw`. A pixel with `u` outside 0…1 gets no effect; that is the dimmed canvas in the editor.
  - **Measures:** sizes are fractions of the picture's long edge L or short edge S, in frame pixels. Anti-aliasing uses the footprint `max(step.x, step.y)`.
  - **Leak:** `d = 1 - (1 - d) * (1 - colour * i)`.
    - The colour is `(1.0, 0.45, 0.15)`.
    - The intensity is `i = leak * exp(-dx / (0.18 * S)) * (0.6 + 0.8 * valueNoise(float2(3 * u.y, 7.0), seed))`.
    - `dx` is the distance from the right edge.
  - **Dust:**
    - Specks lie in square cells of `L / 24`. A cell holds a speck when its hash is `< 0.5 * dust`.
    - The radius is `(0.0008 + 0.0022 * h) * L`. Check the 3×3 neighbour cells.
    - Scratches number `round(4 * dust)`. They run parallel to the long edge, `0.0004 * L` wide (at least one footprint), and wander `±0.002 * L` by `valueNoise`.
    - Both apply as `d = max(d, mix(d, 0.9, 0.8 * coverage))`, so they never darken a pixel.
    - Hash with `lattice` and a seed derived from `p.seed`, never the raw grain seed.
  - **Stamp:**
    - Draw seven-segment digits and an apostrophe, using the bitmasks 0x3F, 0x06, 0x5B, 0x4F, 0x66, 0x6D, 0x7D, 0x07, 0x7F, 0x6F.
    - Digits are `0.035 * S` high and 0.55 high wide, with a gap of 0.25 high and a stroke of 0.12 high.
    - The text sits `0.06 * S` from the bottom and right edges.
    - The colour `(1.0, 0.55, 0.15)` is screened in at `coverage + 0.35 * exp(-dist / (0.15 * height))`.
  - **Border:** width `0.035 * S`.
    - Black is 0. Its inner edge is moved by `valueNoise(along / (0.01 * S)) * 0.004 * S` and its inner corners are rounded at `0.02 * S`.
    - White is 0.94, with a clean edge.
    - It replaces the pixel by coverage.
  - **Vignette:** centre on `picture` and measure against its size, replacing `fullSize`. Outside the editor, `picture` is `(0, 0, fullSize)`, so the result is bit-identical.
- [ ] **Step 4:** Run the package suite.
- [ ] **Step 5:** Commit: "Latitude 2: light leak, dust and scratches, date stamp and film border in the render graph".

---

### Task 3: Glow in the spatial pre-pass

**Files:**
- Modify:
  - `Packages/LatitudeKit/Sources/LatitudeKit/SpatialPass.swift`: `needed`, `halo`, `encode`, and a glow step.
  - `Shaders/Spatial.metal`: two small kernels, `spatialBright` and `spatialGlow`.
- Test: `Packages/LatitudeKit/Tests/LatitudeKitTests/RenderGraphGlowTests.swift`

**Interfaces:**
- Consumes: Task 1's `Effects`.
- Produces:
  - `static func glowSigma(edge: Double) -> Double`, which returns `0.015 * edge`.
  - `SpatialPass.needed(r)` is now also true when `clamped().glow > 0`.
  - `halo` adds `ceil(3 * glowSigma(edge))` when glow is on. The amount never enters it.

- [ ] **Step 1: Write the failing tests.**
  - `testGlowOffIsBitExact`: glow 0, or −1, leaves `needed` false and the bytes equal the neutral render.
  - `testGlowBrightensAroundHighlights`:
    - The image is a 300×200 dark field (0.02) with a 10×10 patch at 8.0.
    - Glow 1 raises pixels 15 px from the patch by more than 4/255.
    - Pixels more than 80 px away move by at most 1/255.
    - The patch's own pixels do not get darker.
  - `testGlowFollowsExposure`: with exposure −4 the same patch adds at least 4× less glow at 15 px.
  - `testGlowTilesMatchTheWholeFrame`:
    - The settings are glow 1, a 4:5 crop with a quarter turn, clarity 0.5 and every Task 2 effect on.
    - `renderInTiles` (tile 128) is within 2/255 of `render` and is the same size. That includes the partial bottom-right tile.
    - Through `DevelopSession.tile`, a partial bottom-right region matches the whole-frame render within 2/255.
  - `testGlowHaloIsBounded`: `halo` for glow 1e300, and for glow `.infinity` (which clamps to 0, so no halo), is at most `halo` for glow 1, which is at most `ceil(0.045 * edge) + 4 + 7`.
- [ ] **Step 2:** Run `swift test --filter RenderGraphGlowTests` and see it fail.
- [ ] **Step 3: Implement.**
  - **Placement:** glow is the last step of `encode`, after the Detail apply.
  - **The "last step writes into `target`" rule** moves to glow when glow is on. The warp, fringe and apply steps then write intermediates.
  - **`spatialBright`** writes `rgb * smoothstep(0.6, 1.6, Y * gain)`, where `gain = 2^(clamp(exposure, -8, 8) + clamp(push, -2, 2))`.
  - **The blur** is `blur(bright, sigma(glowSigma(edge)))`. `edge` is the output's long edge, as for clarity.
  - **`spatialGlow`** writes `src + amount * 0.6 * blurred`, finite and capped at 65504.
- [ ] **Step 4:** Run the package suite.
- [ ] **Step 5:** Commit: "Latitude 2: glow".

---

### Task 4: The Effects group in the editor

**Files:**
- Modify:
  - `Latitude2/App/Editor/EditorControls.swift`: `EditorGroup.effects` after `.crop`, titled "Effects"; `Tool.tools(.effects)`.
  - `EditorScreen.swift`: the border keys and the date toggle above the sliders, as `lensCorrection` and `cropKeys` sit.
- Test: `Latitude2/Tests/EditorScreenTests.swift`, `Latitude2/Tests/EditorModelTests.swift`

**Interfaces:**
- Consumes: `Effects`, `FilmBorder`; `model.change`, `model.resetTool`, `ToolSlider`, `GlassKey`.
- Produces: nothing new for later tasks.

- [ ] **Step 1: Write the failing tests.**
  - `testGroupsInTheMockupsOrder` gains "Effects" after "Crop".
  - `testEffectsTools`:
    - The sliders are "Light leak" (`\.effects.leak`), "Dust and scratches" (`\.effects.dust`) and "Glow" (`\.effects.glow`). Each runs 0…1 with a step of 0.01, and reads out of 100 ("35").
    - The border keys read "None", "Black", "White".
    - The toggle reads "Date stamp", with the hint "Shows the day the photo was taken."
  - `testHugeEffectValuesReadOut`: leak 1e300 reads "100", and −1e9 reads "0". Extend `testHugeValuesFromARecipeFileDoNotCrashTheReadouts` with the three new paths.
  - `testPasteCarriesEffectsButNotCrop`:
    - Copy a recipe with leak 0.4, a black border and the stamp on.
    - Paste it onto a frame with a 4:5 crop.
    - The effects arrive and the 4:5 crop stays.
    - A named recipe does the same.
  - `testBorderAndStampAreOneUndoStep`: choosing "White", then switching the date stamp on, are two undo steps; one undo turns the stamp off.
  - `testResetInEffectsResetsTheLook`: Reset in the Effects group returns the frame to `unedited`, effects included. An unknown effects field survives as `unedited` keeps it.
- [ ] **Step 2:** Run the two test classes and see them fail.
- [ ] **Step 3: Implement.**
  - **Border keys:** one `HStack` of three `GlassKey`s.
    - The group is a single accessibility element labelled "Film border", with the chosen title as its value and an adjustable action that steps through the styles.
    - Choosing the chosen style again does nothing.
  - **Date toggle:** `Toggle("Date stamp")`, built like `lensCorrection`.
  - **Changes:** every change goes through `model.change`.
- [ ] **Step 4:** Run the full app suite. Check in the simulator, on the outer and inner Duo screens:
  - each effect;
  - a border on a 4:5 crop, which must sit on the window;
  - the stamp on a rotated photo;
  - then export.
- [ ] **Step 5:** Commit: "Latitude 2: the editor's Effects group".

---

## Owner checks on the Duo

These come after the final review and a Release install.

1. Turn each effect up on one photo. The gallery, the viewer and the Photos copy should all look like the editor.
2. Put a black and then a white border on a cropped, rotated photo. In the editor the border should hug the crop window, and the export should match.
3. Switch the date stamp on. It should show the day the photo was taken, bottom right and upright, and be readable in the frame viewer and in a 48 MP export (in a gallery thumbnail it is too small to read).
4. Add glow to a night scene with street lights, then export at 48 MP. There should be no squares or seams in the glow.
5. Copy a look with effects onto another photo. The effects should come across and the crop should stay. The date should be the other photo's own.
6. Open an old edited photo. It should look unchanged and must not be re-sent to Photos. Then walk the Effects group with VoiceOver: every control should say its name and value.
