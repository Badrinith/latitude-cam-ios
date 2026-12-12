# Latitude 2 — Phase 7C: Retouch Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** The editor's twelfth group, Retouch. Tap the picture to heal or clone a round spot. The app picks the source next to it, and you can drag either circle. A Find dust key finds small dark specks by measuring the picture and adds them as heal spots.

**Architecture:**
- **Built on 7B (merged at c3d9fbc).** The recipe (format 9), the render graph, tiled export, the editor's groups, the brush pad's touch-to-source mapping (`BrushMath.point`), undo gestures and the 44 pt control rules all exist.
- **A spot is data in the recipe**, in upright, uncropped source coordinates, like a brush stroke. So crop, turn, flip and straighten move spots with the content.
- **Retouch runs first, on the linear source, before the pre-pass and develop.** It is whole-picture: masks, film and every tool apply on top of the retouched picture.
- **Each spot is computed from two patches the caller reads:** the source disc and the destination disc, each with its ring. In the editor and the in-memory tiled render, a patch is a region of the texture already in memory. In the full-size export (`DevelopSession`), each patch is decoded on its own. So a spot whose source lies in another tile is exact, and no tile has to grow.
- **Heal is a membrane (seamless) clone.** The source's texture is used, and a smooth correction makes its edge match the destination's ring: the Poisson integral on a disc. **Clone** copies the source as it is. Both blend in with a soft edge.
- **Finding is plain measurement on a small luminance copy**, on the CPU, in LatitudeKit. It is used for picking a spot's source and for Find dust. No machine learning and nothing generative.

**Tech Stack:** Swift 6, SwiftUI, Metal compute, XCTest.

**Spec:** `docs/superpowers/specs/2026-11-29-latitude-2-design.md`:
- §11: the Retouch row ("Heal, clone, dust removal, brush size"), "Nothing generative is used", and double-tap reset;
- §7.5: the recipe rules (round-trips exactly, older recipes open, unknown fields kept);
- §6 and §11: one renderer for screen and file;
- §14 and §15: VoiceOver, 44 pt targets;
- §16: phase 7 (7C).

## Decisions

**Owner, 2026-12-12:**
- **Dust is found by measuring the picture.** Apple has no on-device dust or spot finder, so the spec's "automatic dust removal uses Apple's on-device recognition" cannot hold as written. Find dust measures small specks that differ sharply from their surroundings. It adds them as heal spots, which the owner can keep, move or delete. The app labels it: "Found by measuring the picture. Nothing is generated." Spec §11 is updated to say so.
- **Spots are placed by tapping.** One tap drops a round spot whose size is the brush size. The source is picked automatically and both circles can be dragged. There are no painted heal strokes.

## Builder's calls

Each call says what it costs if it is wrong.

1. **`RetouchSpot`** has:
   - `kind`: `.heal` or `.clone`;
   - `x`, `y`: the destination centre, normalised to the upright source's width and height, like `BrushStroke.points`;
   - `sx`, `sy`: the source centre, in the same units;
   - `radius`: a fraction of the long edge, `0.002...0.1`, default `0.02`;
   - `unknown`: kept for §7.5.

   `Recipe.spots: [RetouchSpot]`, at most `RetouchSpot.limit = 100`. Clamping drops non-finite spots, clamps the radius, and clamps both centres to `0...1`. The JSON key is `spots`, and the list is omitted when empty.
   Cost if wrong: one model file.
2. **Recipe format 10.** `FrameImages.digest` lowers 10→9 when `spots` is empty, before the existing 9→8 step. So every older photo keeps its digest. Cost if wrong: one line and one test.
3. **Spots belong to the frame, like brush masks.**
   - `EditorModel`'s look (copy, paste, named recipes) never carries `spots`.
   - Pasting keeps the frame's own spots.
   - Reset (the bottom-row reset) clears them like every other edit.

   Cost if wrong: one filter.
4. **Every spot reads the un-retouched picture**, and spots composite in recipe order, so a later spot wins where two overlap. There is one pass and no dependency between spots. Cost if wrong: an overlapping heal of a heal looks slightly different from Lightroom's.
5. **Heal formula.** In texture pixels, with R the radius:
   - Take K = 32 boundary angles θk.
   - `d_k` is the mean of `dst − src` at radii 0.95R, R and 1.05R along θk, per RGB channel. `src` is read at the matching offset around the source centre.
   - Inside the disc, at polar (r, φ) with ρ = r/R < 1:
     `out = src(p + offset) + Σk d_k · P(ρ, φ − θk) / K`, where `P(ρ, a) = (1 − ρ²) / (1 − 2ρ cos a + ρ²)`.
   - Blend weight `α = 1 − smoothstep(0.85R, R, r)`.
   - Clone: `out = src(p + offset)`, `α = 1 − smoothstep(0.7R, R, r)`.
   - Values are linear-light, and additive.
   - `d_k` is computed once per spot by a small kernel into a buffer, then read by the spot's kernel.

   Cost if wrong: one kernel's arithmetic.
6. **Patches.** A spot's patch is the square around its centre, with half-size `1.1R` plus 2 px, in full-size source pixels, clipped to the picture.
   - Reads outside the picture clamp to its edge.
   - `RenderGraph.encode` takes an optional `patches: PatchReader?`, which returns a texture and that texture's origin for a full-size rect. A nil reader reads from `source` itself through `sourceFrame`.
   - `renderInTiles` passes a reader over `image.texture`. `DevelopSession` passes one that decodes `decoder.decode(image, region:)`.
   - The pass writes into a copy of `source`, never into `source`: `LinearImage` textures are never written after creation.
   - Spots whose destination disc misses `sourceFrame` are skipped.

   Cost if wrong: tiles disagree with the editor. Review Focus 1 catches it.
7. **Finding works on a `LumaImage`:** `width`, `height` and `[Float]` of log2 luminance (linear P3 weights 0.2290, 0.6917, 0.0793, floored at 1e-4).
   - It is made from the open negative scaled to a 1024 px long edge (`OpenNegative.scaled`) and read back once.
   - The editor builds it lazily, the first time Retouch needs it, and caches it per frame.
   - The search for a spot's source is `RetouchFinder.source(for:radius:in:)`:
     - It tries distances 2.2R, 3R and 4R at 16 angles. A candidate whose disc (×1.1) leaves the picture is skipped.
     - Each candidate is scored by the mean squared log-luma difference between the destination's ring R…1.5R and the candidate's matching ring, plus 0.002 for each R of distance.
     - The lowest score wins. If every candidate is skipped, the nearest one inside the picture is used.
   - Cost if wrong: the first source is a poor match until it is dragged.
8. **Find dust** is `RetouchFinder.dust(in:) -> [SIMD3<Double>]`, returning x, y and radius, normalised like a spot.
   - The residual is `luma − blur(luma, σ = 6 px)`.
   - A candidate is a strict local minimum of the residual over 5×5 pixels, with residual ≤ −0.12 (about 8 % darker).
   - It must lie more than 2 % of the long edge from the frame's edge.
   - Smoothness: the standard deviation of luma on the ring at 6…12 px is ≤ 0.06.
   - The blob radius is the mean distance at which the residual rises above half its minimum, along 8 directions.
   - The spot radius is `clamp(2.2 × blob radius / long edge, 0.004, 0.03)`.
   - Results are sorted by residual, deepest first, and capped at 40.
   - Find dust adds only the spots not already covered by an existing spot's destination, up to the 100 cap. The adding is one undo step.

   Cost if wrong: thresholds the owner tunes on the phone. They are named constants in one place.
9. **The Retouch group** (`EditorGroup.retouch`, last in the row) shows:
   - Heal and Clone keys. The lit one is the kind a tap adds.
   - Brush size, a slider (0.004…0.1, step 0.001, default 0.02, double tap 0.02). It also resizes the selected spot.
   - A Find dust key.
   - When a spot is selected: Delete spot, and a Heal/Clone switch for that spot.
   - The note lines: "Tap the picture to heal a spot." when there are no spots; "Found by measuring the picture. Nothing is generated." after a Find dust that added spots; "No dust found." after one that added none.
   - At 100 spots the keys and taps add nothing, and the note says "A photo keeps at most 100 spots."

   The brush size is UI state, not recipe state, like `BrushSettings`. Cost if wrong: one panel.
10. **The Retouch pad** sits over the picture while the group is open.
    - A tap on empty picture adds a spot: `BrushMath.point` gives the destination, then the finder gives the source.
    - A tap on a spot selects it.
    - A drag that starts on a destination or source circle moves that circle. One drag is one undo step, through `beginGesture`/`endGesture`.
    - Circles are drawn by mapping source positions to the canvas through `CropGeometry.uncropped()`'s inverse. Add `output(ofSource:)` beside `source(ofOutput:)` if it is missing.
    - The overlay draws the destination with a solid line, the source with a dashed line, and a line between them. The selected spot is brighter.
    - Cost if wrong: one view.
11. **VoiceOver.**
    - Each spot is an accessibility element: "Heal spot 3 of 7" or "Clone spot 3 of 7". Its actions are Select, Delete, and Switch to clone (or heal).
    - The pad itself is "Picture" with the hint "Double tap to heal a spot here."
    - The Find dust result is announced with the note line.

    Cost if wrong: labels.
12. **Performance.** A spot's dispatches cover only its patch, so the cost grows with the spots' area, not the picture's. The pass runs only when `spots` is non-empty. The editor logs the render time with 40 spots for the owner's check. Cost if wrong: an editor that stutters with many spots, fixed by caching the retouched source.

## Global Constraints

- Nothing generative. Finding is measurement only, and it is labelled with the exact note in call 9.
- Recipe: round-trips exactly, a format-9 recipe opens, unknown spot fields are kept, and an older photo's digest never changes (call 2).
- One renderer: the editor, gallery, viewer, Photos and export all go through `RenderGraph.encode`, so a spot looks the same everywhere.
- Every control: 44 pt hit targets, a VoiceOver label, double-tap reset on sliders, and reasons visible and spoken when something is disabled.
- Copy, exact: "Heal", "Clone", "Brush size", "Find dust", "Delete spot", "Tap the picture to heal a spot.", "Found by measuring the picture. Nothing is generated.", "No dust found.", "A photo keeps at most 100 spots."
- Tests: package tests with `cd Packages/LatitudeKit && swift test`. App tests only on the iPhone Duo 2 simulator (`C0CA58BA-3800-4CD0-A185-7C9E60BA77A7`). Release device build exit 0.
- Never read, open, copy or describe `Packages/LatitudeKit/Tests/Fixtures/sensor.dng`.

## Review Focus

1. **A spot whose source lies in another tile, or outside the region a tile decodes,** exports exactly as the editor shows it. Test: whole-frame render equals `renderInTiles` and `DevelopSession` tiles, with a spot whose source is two tiles away (Task 2).
2. **Spots at the frame's edge**, with discs partly outside the picture: no crash, and edge reads clamp. The finder's source stays inside, and a dragged source past the edge is clamped to it (Tasks 1, 2 and 3).
3. **Old photos keep their digest.** A format-9 look with no spots hashes as before, pasting never carries spots, and unknown spot fields round-trip (Task 1).
4. **Find dust on a picture with no dust, or on a noisy high-ISO one,** finds nothing or very little, never hundreds. Test: flat noise at σ 0.03 in log2 luma finds 0 (Task 3).
5. **Crop, turn and flip after spots:** spots stay on the same content, and a tap on a turned and cropped view puts the spot under the finger. Test: tap → spot → circle mapped back to within 1 px, on a turned, straightened crop (Task 5).

---

### Task 1: Spots in the recipe, format 10

**Files:**
- Create: `Packages/LatitudeKit/Sources/LatitudeKit/Retouch.swift`
- Modify: `Recipe.swift` (add `spots`, coding, clamping), `RecipeFormat.swift` (10)
- Modify: `Latitude2/App/Library/FrameImages.swift` (10→9 lowering), `Latitude2/App/Editor/EditorModel.swift` (look and paste)
- Test: `Packages/LatitudeKit/Tests/LatitudeKitTests/RetouchTests.swift`, `Latitude2/Tests/FrameImagesTests.swift`, the existing recipe version tests

**Interfaces:**
- Produces: `public enum SpotKind: String, Codable, Sendable { case heal, clone }`
- Produces: `public struct RetouchSpot: Codable, Equatable, Sendable, Identifiable`, with:
  - `id: UUID`, which is not encoded;
  - `kind`, `x`, `y`, `sx`, `sy`, `radius`, `unknown`;
  - `static let limit = 100`, `static let radii = 0.002...0.1`;
  - `func clamped() -> RetouchSpot?`, nil for a non-finite spot.
- Produces: `Recipe.spots: [RetouchSpot]`. `Recipe.clamped()` clamps every spot and keeps the first 100.

- [ ] **Step 1: Write the failing tests.**
  - `testSpotRoundTrips`: a heal spot and a clone spot with an unknown key `"z": 1`, encoded and decoded, are equal and keep `"z"`.
  - `testFormatNineOpens`: a version-9 recipe without `spots` decodes with `spots == []`.
  - `testSpotsClamp`: a radius of 0.5 → 0.1; x = 1.4 → 1; a NaN centre drops the spot; 120 spots → 100.
  - `testNoSpotsWritesNoKey`: the encoded neutral recipe has no `"spots"` key.
  - `FrameImagesTests.testFormatNineLookKeepsItsDigest`: the 7B look's digest at format 10 equals the literal `c5fa4e89e8d3b1d9` used in `testFormatEightLookKeepsItsDigest`, and adding one spot changes it.
  - `EditorModelTests.testPasteKeepsTheFramesSpots`: a frame with 2 spots, pasted with a look that has 1, keeps its own 2.
- [ ] **Step 2: Run them and see them fail.** Run `swift test --filter RetouchTests` and the two app tests.
- [ ] **Step 3: Implement.**
  - Follow `BrushStroke`'s coding pattern: `unknown` kept, numbers read through `number(_:_:from:)`.
  - Bump the version literals in existing tests 9→10. Future-version tests move to 11.
- [ ] **Step 4: Run the package suite and the app suite.** Expect 0 failures.
- [ ] **Step 5: Commit.** `Latitude 2: retouch spots in the recipe, format 10`

### Task 2: Retouch in the render graph

**Files:**
- Create: `Packages/LatitudeKit/Sources/LatitudeKit/RetouchPass.swift`, `Packages/LatitudeKit/Sources/LatitudeKit/Shaders/Retouch.metal`
- Modify: `RenderGraph.swift` (`encode` and `renderInTiles`), `Developer.swift` (`DevelopSession.tile`)
- Test: `Packages/LatitudeKit/Tests/LatitudeKitTests/RetouchRenderTests.swift`

**Interfaces:**
- Produces: `public typealias PatchReader = (CGRect) throws -> (texture: MTLTexture, origin: CGPoint)`. The rect is in full-size upright source pixels. The returned origin is where the texture's (0, 0) sits, in that texture's scale of full-size pixels.
- Produces: `RenderGraph.encode(…, patches: PatchReader? = nil)`, which is the existing signature plus this.
- Produces: `struct RetouchPass { func encode(_ spots: [RetouchSpot], source: MTLTexture, sourceFrame: CGRect, fullSize: CGSize, patches: PatchReader?, on: MTLCommandBuffer) throws -> MTLTexture }`. It returns `source` itself when no spot touches `sourceFrame`.

- [ ] **Step 1: Write the failing tests.** Use synthetic linear images built in the test.
  - `testNoSpotsIsTheSamePicture`: a render with `spots = []` is byte-equal to the render before this task, from the same recipe.
  - `testHealRemovesASpeck`: a smooth horizontal gradient with a dark Gaussian speck (σ 3 px, 30 % darker), healed by a spot at the speck (R 12 px) with its source 40 px to the side.
    - Inside the disc, the maximum relative error against the speck-free gradient is < 1 %.
    - Outside 1.05R, pixels are unchanged.
  - `testHealMatchesTheRing`: the source is in a region 2× brighter. The healed disc's mean is within 2 % of the destination ring's mean, so heal corrects brightness.
  - `testCloneCopies`: a clone spot's centre pixel equals the source centre pixel exactly.
  - `testLaterSpotWins`: two overlapping spots with different sources. The overlap shows the later spot's source.
  - `testSpotTilesEqualTheWholeFrame`: a 1600×1200 picture with three spots:
    - one whose source is two 512 px tiles away;
    - one straddling a tile edge;
    - one at the frame's corner, partly outside.

    The whole-frame render, `renderInTiles(tile: 512)` and `DevelopSession` tiles (via `Developer.tile`) agree within 1e-3. Use `MatteRenderTests`' pattern for building the session.
  - `testSpotOutsideTheFrameIsSkipped`: a tile whose `sourceFrame` misses every spot runs no retouch dispatch. Expose a dispatch count for tests.
- [ ] **Step 2: Run them and see them fail.**
- [ ] **Step 3: Implement the pass and wire it in.**
  - It is the first thing in `encode`: `let raw = try retouch(source)`. In `renderInTiles`, the reader is over `image.texture`, at scale k. In `DevelopSession.tile`, the reader is decode by region.
  - The kernels are `retouchRing` (K = 32 `d_k` into a buffer) and `retouchSpot` (writes the patch area of the copy).
  - Heal and clone use call 5's formulas exactly.
- [ ] **Step 4: Run the package suite.** Expect 0 failures.
- [ ] **Step 5: Commit.** `Latitude 2: heal and clone spots in the render graph, exact across tiles`

### Task 3: Finding a source and finding dust

**Files:**
- Create: `Packages/LatitudeKit/Sources/LatitudeKit/RetouchFinder.swift`
- Test: `Packages/LatitudeKit/Tests/LatitudeKitTests/RetouchFinderTests.swift`

**Interfaces:**
- Produces: `public struct LumaImage: Sendable { width, height, values: [Float] }`, with:
  - `init(width:height:values:)`;
  - `static func make(from: OpenNegative, gpu: GPU) throws -> LumaImage`, at a 1024 px long edge, per call 7.
- Produces: `public enum RetouchFinder`, with:
  - `static func source(for centre: SIMD2<Double>, radius: Double, in: LumaImage) -> SIMD2<Double>`;
  - `static func dust(in: LumaImage) -> [SIMD3<Double>]`.

  Both work in normalised source units, and every tunable number is a `static let` in one block.

- [ ] **Step 1: Write the failing tests.**
  - `testSourceAvoidsTexture`: the left half is stripes (period 6 px, ±0.5 log2) and the right half is flat. A spot on the flat side, 3R from the boundary, gets its source on the flat side.
  - `testSourceStaysInside`: a spot at (0.01, 0.01) with radius 0.03 gets a source whose disc ×1.1 is inside 0…1 on both axes.
  - `testFindsDust`: a flat gradient with 6 dark Gaussian specks (σ 1.5…3 px, depth 10…25 %) at known places. Exactly 6 are found, each within 2 px, with radii in `0.004...0.03`.
  - `testNoDustOnNoise`: Gaussian noise at σ 0.03 in log2 over a flat field finds 0.
  - `testDustIgnoresTexture`: specks placed in a striped region are not found.
  - `testDustIsCapped`: 200 specks → 40, deepest first.
  - `testLumaFromNegative`: a 4000×3000 constant P3 (0.18, 0.18, 0.18) image gives a 1024×768 `LumaImage` with values ≈ log2(0.18).
- [ ] **Step 2: Run them and see them fail.**
- [ ] **Step 3: Implement per calls 7 and 8.** Plain Swift loops over `[Float]` are fine at 1024 px. No dependencies.
- [ ] **Step 4: Run the package suite.**
- [ ] **Step 5: Commit.** `Latitude 2: picking a spot's source and finding dust, by measuring the picture`

### Task 4: The Retouch group

**Files:**
- Create: `Latitude2/App/Editor/RetouchPanel.swift`
- Modify:
  - `EditorControls.swift`: `.retouch`, titled "Retouch", with no sliders in `Tool.tools`;
  - `EditorModel.swift`: `addSpot`, `addSpots` (one undo step), `deleteSpot`, `setSpot`, `selectedSpot`;
  - `EditorRenderer.swift`: `luma()`, lazy and cached per frame, per call 7;
  - `EditorScreen.swift`: show the panel.
- Test: `Latitude2/Tests/RetouchPanelTests.swift`, in `MaskPanelTests`' accessibility-tree style, with accessibility automation on as `MaskPanelTests` does since 708bcf1.

**Interfaces:**
- Consumes: Task 1's model and Task 3's `RetouchFinder` and `LumaImage`.
- Produces:
  - `EditorModel.addSpot(at: SIMD2<Double>, radius: Double, kind: SpotKind, luma: LumaImage?) -> UUID?`. It is nil at 100 spots. Without luma, the source sits 3R to the right, or to the left if that is inside.
  - `EditorModel.findDust(luma: LumaImage) -> Int`, the number of spots added.
  - `struct RetouchSettings { var kind: SpotKind = .heal; var radius = 0.02 }`.

- [ ] **Step 1: Write the failing tests.**
  - The panel shows Heal (selected), Clone, Brush size and Find dust, with the exact labels. Each is ≥ 44 pt and carries the `isSelected` trait where it applies.
  - With no spots, the note reads "Tap the picture to heal a spot."
  - `findDust` with a `LumaImage` holding 3 specks adds 3 spots in one undo step, and the note reads the "Found by measuring…" line. With none, it reads "No dust found."
  - At 100 spots, Find dust is disabled, its hint and note read "A photo keeps at most 100 spots.", and `addSpot` returns nil.
  - With a spot selected, Delete spot removes it, and the switch flips heal↔clone. Each is one undo step.
  - Brush size: a double tap resets to 0.02. With a spot selected, moving it resizes that spot.
- [ ] **Step 2: Run them and see them fail.**
- [ ] **Step 3: Implement.** Plain, accessible controls in the existing panel style. No new visual design.
- [ ] **Step 4: Run the full app suite on the Duo 2 simulator, then the Release build.**
- [ ] **Step 5: Commit.** `Latitude 2: the Retouch group, with heal, clone, brush size and Find dust`

### Task 5: Placing spots on the picture

**Files:**
- Create: `Latitude2/App/Editor/RetouchPad.swift`
- Modify: `Packages/LatitudeKit/Sources/LatitudeKit/CropGeometry.swift` (`output(ofSource:)`, if it is missing), `EditorScreen.swift` (the pad over the canvas while Retouch is open)
- Test: `Latitude2/Tests/RetouchPadTests.swift`, and a `CropGeometryTests` case

**Interfaces:**
- Consumes: `BrushMath.point`, `EditorModel.addSpot`, `setSpot`, `beginGesture` and `endGesture`.
- Produces: `enum RetouchMath`:
  - `static func canvasPoint(_ p: SIMD2<Double>, in picture: CGSize, crop: Crop, fullSize: CGSize) -> CGPoint?`, the inverse of `BrushMath.point`;
  - `static func hit(_ canvas: CGPoint, spots: [RetouchSpot], …) -> (id: UUID, part: Part)?`, with `enum Part { case destination, source }`, and a minimum hit radius of 22 pt.

- [ ] **Step 1: Write the failing tests.**
  - `testCanvasPointInvertsBrushPoint`: on a crop turned 90°, straightened 7° and flipped, `canvasPoint(BrushMath.point(q))` is within 1 px of q, for 20 points.
  - `testTapAddsASpotUnderTheFinger`: a tap on the pad adds a spot whose destination maps back within 1 px.
  - `testDragMovesOneCircle`: a drag from a source circle moves only `sx`, `sy`, and is one undo step.
  - `testHitPrefersTheNearestAndLaterSpot`.
  - `testDraggedSourceClamps`: a drag past the edge leaves the source in 0…1.
  - VoiceOver: spot elements carry the call-11 labels and actions, and the pad carries its label and hint.
- [ ] **Step 2: Run them and see them fail.**
- [ ] **Step 3: Implement the pad and the overlay per calls 10 and 11.**
- [ ] **Step 4: Run the package suite, the full app suite and the Release build.** Log the 40-spot render time from the editor (call 12).
- [ ] **Step 5: Commit.** `Latitude 2: tap to place heal and clone spots, and drag either circle`
