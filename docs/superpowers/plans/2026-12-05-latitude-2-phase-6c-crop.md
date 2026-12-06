# Latitude 2 — Phase 6C: Crop Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** The editor's Crop group: the aspects Original, square, 2:3, 4:5 and 9:16; straighten; flip; rotate; and perspective. Every saved and exported picture comes out cropped.

**Architecture:**
- One pure-Swift geometry type, `CropGeometry`, turns a recipe's `crop` into a size and a map. The size is the output size. The map takes an output pixel to an upright source pixel, as a 3×3 homography.
- The 6B warp pass (`spatialWarp`) applies that homography before its radial distortion step. So crop, rotate, flip, straighten and perspective cost one resample and add no new kernel.
- Everything downstream works in output coordinates. That covers export tiles, previews, the viewer, the Photos copy, vignette and grain.
- The editor canvas is the one exception. It shows the transformed picture uncropped, with the crop as a window over the dimmed picture (spec §11).

**Tech Stack:** Swift 6, SwiftUI, Metal (the existing `spatialWarp` kernel), simd.

**Spec:** `docs/superpowers/specs/2026-11-29-latitude-2-design.md`:
- §11 table: the Crop row;
- §11 behaviour: "The picture keeps its 4:3 shape on screen. Crop is shown as a window over the dimmed picture and is applied only at export.";
- §8: all full-size work is tiled;
- §7.5: the recipe rules;
- §16: phase 6.

## Builder's calls

1. **"Applied only at export" means everywhere but the editor canvas.**
   - The gallery, the viewer, thumbnails, the Photos copy and the export all show the crop. A photo then looks the same in the app as in Photos.
   - The editor always shows the whole picture, with the crop drawn as a window.
   - Cost if wrong: the gallery would have to be switched back to showing the full frame, which is one call site in `Developer.preview`.
2. **The order of operations**, from source to output:
   - first the flip (horizontal only; "flip" in the spec is singular);
   - then the quarter turns;
   - then perspective;
   - then straighten;
   - then the crop rectangle, held in normalized coordinates of the transformed picture's bounding box.
   - Lens distortion (6B) acts on the source, so its radial step runs after the homography in the inverse map: `q = radial(H(p))`.
   - Cost if wrong: an old crop shifts when this order changes later.
3. **The crop is kept inside the picture.**
   - When straighten or perspective changes, the crop is clamped so all four of its corners map inside the source.
   - If the rectangle can't fit, it shrinks about its centre, keeping its aspect.
   - The canvas never shows empty corners inside the window.
   - Cost if wrong: one clamp function.
4. **Aspect.**
   - Original means the transformed picture's own aspect.
   - A ratio applies in the picture's orientation: 2:3 on a portrait picture is tall. A "Turn" key swaps it.
   - There is no free aspect, because the spec doesn't list one.
   - Cost if wrong: adding a free aspect later is one enum case.
5. **Frame-relative sizes follow the output.**
   - Vignette (6B), grain, and the clarity and texture radii are measured against the output frame. So the vignette becomes post-crop.
   - A neutral crop keeps the output equal to the full frame, so nothing changes for existing pictures.
   - Cost if wrong: the 6B vignette sits off-centre on a cropped picture.
6. **Copy and paste, and named recipes, leave the target's crop alone.**
   - A crop belongs to one frame, as Lightroom's default sync does it.
   - Reset in the Crop group resets only the crop.
   - Cost if wrong: one line in the paste path.
7. **Rotate swaps the canvas shape.**
   - A quarter turn makes the 4:3 picture 3:4 on screen, so "keeps its 4:3 shape" is read as "is never cropped on screen".
   - Cost if wrong: a letterboxed rotated canvas.

## Global Constraints

- **Platform:** iOS 26 minimum; Swift 6 language mode. No new package dependencies.
- **Recipe rules:**
  - The recipe keeps unknown fields at every level.
  - A known field that is missing reads as neutral.
  - A known field that is mistyped makes the whole recipe `RecipeError.notARecipe`.
  - `RecipeFormat.version` becomes **6**.
- **Neutral is bit-exact.** A recipe whose crop is neutral renders exactly as before: the same output size, no warp pass unless 6B's distortion already asks for one, and the same digest.
- **Clamping:** every crop value read from a recipe is clamped on the CPU, whatever finite number a file holds:
  - rectangle components to 0…1, with a minimum size of 0.05;
  - straighten to −45…45°;
  - perspective to −1…1;
  - quarter turns to 0…3.
- **Every control:**
  - uses the existing editor style (`ToolSlider`, `GlassKey`);
  - has a touch target of at least 44 pt;
  - has an accessibility label and value;
  - resets on a double tap.
- **Copy:** plain and short. Use exact copy where this plan gives it.
- **Visual polish is out of scope.** The owner redesigns the controls after main development.
- **The fixture photo:** never read, open, copy or describe `Packages/LatitudeKit/Tests/Fixtures/sensor.dng`. Tests may load it through the existing `fixture("sensor.dng")` helper.
- **Git:**
  - Add files by path. No attribution lines.
  - Never push, amend, rebase or switch branches.
  - Never touch `design/ten-decks.html` or `.serena/`.
- **Package tests:** `cd Packages/LatitudeKit && swift test --filter <Class>`.
- **App tests:** `xcodegen generate --spec Latitude2/project.yml >/dev/null && xcodebuild test -project Latitude2/Latitude2.xcodeproj -scheme Latitude2 -destination 'platform=iOS Simulator,id=9A7E1FBC-82AC-44B1-A123-160B209203FD' -derivedDataPath Latitude2/build -only-testing:Latitude2Tests/<Class>`.
  - Run one xcodebuild at a time. Never `simctl shutdown all`.
  - After the format bump, run the **full** app suite once.

## Review Focus

1. **A tiled export of a straightened and cropped picture against the whole frame.** There must be no seam or offset at tile edges, and the output size must equal `CropGeometry.outputSize`. Test: Task 2 `testCroppedTilesMatchTheWholeFrame`.
2. **An old photo after the format bump.** A format-5 look must hash to the exact bytes 4061fd3 wrote. Test: Task 1, against a literal captured from 4061fd3.
3. **Strong straighten or perspective on a small crop.** No output pixel may come from outside the source: no black or smeared corners. Tests: Task 1 `testClampKeepsCornersInside` and Task 2 `testNoPixelFromOutsideTheSource`.
4. **A recipe file with absurd crop values,** such as a negative width, an x of 1e9, 7 quarter turns or 1e6 degrees. Opening, rendering and exporting must not crash, and the result must equal the clamped values. Tests: Task 1 `testAbsurdValuesClamp`, Task 2 `testAbsurdCropRendersAsClamped`.
5. **A rotated or cropped photo in the viewer's deep zoom.** The zoom cap must use the cropped size. Test: Task 2 `testFullLongEdgeIsTheCroppedSize`.

---

### Task 1: The recipe's crop (format 6) and `CropGeometry`

**Files:**
- Create: `Packages/LatitudeKit/Sources/LatitudeKit/Crop.swift`, `Packages/LatitudeKit/Sources/LatitudeKit/CropGeometry.swift`
- Modify: `Packages/LatitudeKit/Sources/LatitudeKit/Recipe.swift`, `RecipeFormat.swift` (version 6), `Latitude2/App/Library/FrameImages.swift` (`digest`, `oldest`)
- Test: `Packages/LatitudeKit/Tests/LatitudeKitTests/CropTests.swift`, `CropGeometryTests.swift`, `RecipeTests.swift`, `PackageTests.swift`; `Latitude2/Tests/FrameImagesTests.swift`, `CaptureModelTests.swift`

**Interfaces:**
- Produces:
  - `public enum CropAspect: String, CaseIterable, Sendable { case original, square, twoThree = "2:3", fourFive = "4:5", nineSixteen = "9:16" }`
    - `var ratio: Double?`: long over short, nil for original.
    - `var title: String`: "Original", "Square", "2:3", "4:5", "9:16".
  - `public struct Crop: Equatable, Sendable, Codable`, with these fields and neutral defaults:
    - `aspect: CropAspect = .original`
    - `turned: Bool = false` (the ratio swapped against the picture's orientation)
    - `rect: CGRect = (0,0,1,1)` (normalized in the transformed picture)
    - `quarterTurns: Int = 0`, clockwise
    - `flipped: Bool = false`
    - `straighten: Double = 0`, in degrees
    - `vertical: Double = 0` and `horizontal: Double = 0`, for perspective
    - `unknown: [String: JSONValue]`
  - `Crop` also has `isNeutral`, `init?(json:)` (the 6B `Optics` pattern), and `clamped() -> Crop`.
  - `Recipe.crop: Crop`, under JSON key `"crop"`.
  - `public struct CropGeometry: Sendable`, with:
    - `init(crop: Crop, fullSize: CGSize)`
    - `var outputSize: CGSize`, rounded to whole pixels, at least 1×1
    - `var transformedSize: CGSize`, the bounding box before the crop; used by the editor canvas
    - `func source(ofOutput p: CGPoint) -> CGPoint`, the inverse map
    - `var homography: simd_float3x3`, which maps output pixels to source pixels and matches `source(ofOutput:)`
    - `func sourceRect(forOutput r: CGRect) -> CGRect`, a conservative footprint that samples the perimeter every 8 px plus 4 px, clipped to the source
    - `static func clampedRect(_ crop: Crop, fullSize: CGSize) -> CGRect`, the builder's call 3 clamp
    - `func uncropped() -> CropGeometry`, the same transform with `rect` = the full transformed box; used by the editor

- [ ] **Step 1: Write the failing tests.**
  - `testNeutralCropRoundTripsAndIsOmittedFromTheDigest`:
    - `Recipe.neutral.crop.isNeutral`.
    - The encoded neutral recipe decodes equal.
    - `FrameImages.digest(neutral)` equals the hash of the literal format-5 bytes captured from 4061fd3. Capture them in a detached worktree, as in 6A Task 1 fix round 2.
  - `testUnknownCropFieldsSurvive`: `{"crop":{"aspect":"4:5","future":3}}` encodes back with `future` kept.
  - `testMistypedCropIsNotARecipe`: `"quarterTurns":"two"` throws `.notARecipe`.
  - `testAbsurdValuesClamp`:
    - `rect` (−5, 1e9, −1, 2) clamps inside 0…1 with a size of at least 0.05;
    - `quarterTurns` 7 becomes 3;
    - `straighten` 1e6 becomes 45;
    - `vertical` −1e9 becomes −1.
  - `testOutputSizeForEachAspect`, on a 4032×3024 frame:
    - original gives 4032×3024;
    - square gives 3024×3024;
    - 4:5 gives 3780×3024 (wide, following the landscape picture);
    - 4:5 turned gives 2419×3024 (tall);
    - choosing an aspect sets `rect` to the largest centred rectangle of that ratio;
    - one quarter turn gives 3024×4032.
  - `testFlipAndQuarterTurnAreExactPermutations`: `source(ofOutput:)` of the pixel centres maps exactly onto source pixel centres.
  - `testHomographyMatchesSourceOfOutput`: 100 random points agree within 1e-3 px.
  - `testClampKeepsCornersInside`: with straighten 30° and perspective 0.8, all four mapped corners of the clamped rect lie inside the source.
  - `testSourceRectContainsTheFootprint`: 400 random points inside an output tile map inside `sourceRect`.
  - App: the existing golden digests still pass. `CaptureModelTests` gains `formatFiveDefault` captured from 4061fd3.
- [ ] **Step 2:** Run the tests and see them fail.
- [ ] **Step 3: Implement.**
  - Decode `crop` as 6B decodes `optics`.
  - `digest`: when `crop.isNeutral`, drop `"crop"` and map version 6 to 5 before 6B's existing reductions.
- [ ] **Step 4:** Run the package suite, then the full app suite.
- [ ] **Step 5:** Commit: "Latitude 2: the recipe's crop and its geometry (format 6)".

---

### Task 2: Crop in the render graph, previews and export

**Files:**
- Modify:
  - `Packages/LatitudeKit/Sources/LatitudeKit/Shaders/Spatial.metal` (`spatialWarp` takes a homography)
  - `SpatialPass.swift` (`needed`, `warp`, `sourceRect`, `halo` through `CropGeometry`)
  - `RenderGraph.swift` (`render`, `renderInTiles`, `encode`: frame and fullSize follow the output)
  - `Developer.swift` (`preview`, `render`, `DevelopSession.tile`, `fullSize(_:cropped:)`)
  - `Exporter.swift` (the grid over `outputSize`)
  - `Latitude2/App/Library/FrameImages.swift` (`fullLongEdge` uses the cropped size)
- Test: `Packages/LatitudeKit/Tests/LatitudeKitTests/RenderGraphCropTests.swift`, `ExporterTests.swift`; `Latitude2/Tests/FrameImagesTests.swift`

**Interfaces:**
- Consumes: Task 1's `CropGeometry`.
- Produces:
  - `Developer.fullSize(_ id:, source:, cropped: Bool = true) -> CGSize`. Cropped means `CropGeometry(...).outputSize` under the saved recipe.
  - `Developer.encode(_ negative:, recipe:, into:, on:, crop: Bool = true)`. The editor passes `false` and gets the `uncropped()` geometry, sized to `transformedSize`.
  - `RenderGraph` accepts a `CropGeometry?`. Nil, or a neutral one, means today's path, unchanged.

- [ ] **Step 1: Write the failing tests.**
  - `testNeutralCropIsBitExact`: the render of a neutral recipe is byte-equal to the 4061fd3 render, with and without 6B distortion.
  - `testCroppedTilesMatchTheWholeFrame`: straighten 12°, 4:5 crop, quarter turn 1 and clarity 0.5. A tiled export equals the whole-frame render within 2/255, and the export size equals `outputSize`.
  - `testNoPixelFromOutsideTheSource`: straighten 40° and perspective 1 on a source that is pure green inside and NaN-free red in a 1-px border. No output pixel is more red than 1/255.
  - `testQuarterTurnAndFlipAreLossless`: a quarter turn with flip on a pixel grid reproduces the permuted grid exactly, with no resample blur.
  - `testAbsurdCropRendersAsClamped`: the absurd recipe from Task 1 renders and exports equal to its `clamped()` recipe.
  - `testVignetteCentresOnTheCrop`: with a vignette of −1 and a 1:1 crop of the left half, the output's darkest corners are symmetric within 1/255.
  - `testFullLongEdgeIsTheCroppedSize` (app): with a square crop on a 4032×3024 frame, it reads 3024.
- [ ] **Step 2:** Run the tests and see them fail.
- [ ] **Step 3: Implement.**
  - In `spatialWarp`: `q = radial(H * (p, 1))`.
  - The warp runs when the crop is not neutral or distortion is not 0. Its output is in output pixels.
  - The develop kernel then sees `frame` in output pixels and `fullSize = outputSize`.
  - `DevelopSession.tile(region)` takes output regions:
    - the halo pads in output space;
    - `CropGeometry.sourceRect` gives the decode rectangle.
  - `renderInTiles` works the same way.
  - Exporter:
    - `width` and `height` come from `outputSize`;
    - the orientation tag stays 1.
- [ ] **Step 4:** Run the package suite, then the full app suite.
- [ ] **Step 5:** Commit: "Latitude 2: crop, rotate, flip, straighten and perspective in the render graph and export".

---

### Task 3: The Crop group in the editor

**Files:**
- Create: `Latitude2/App/Editor/CropWindow.swift` (the overlay, handles and dimming)
- Modify:
  - `Latitude2/App/Editor/EditorControls.swift` (`EditorGroup.crop`, after `.optics`; title "Crop")
  - `EditorScreen.swift` (the crop panel and the overlay on `picture`; the aspect follows `transformedSize`)
  - `EditorRenderer.swift` (`crop: false`)
  - `EditorModel.swift` (paste and named recipes keep the target's crop; reset in the Crop group resets only the crop)
- Test: `Latitude2/Tests/EditorScreenTests.swift`, `Latitude2/Tests/CropWindowTests.swift`

**Interfaces:**
- Consumes: `Crop`, `CropAspect`, `CropGeometry.transformedSize` and `CropGeometry.clampedRect`, and `Developer.encode(..., crop: false)`.
- Produces:
  - `enum CropWindowMath`, with:
    - `static func moved(_ rect: CGRect, by: CGSize, in: CGRect) -> CGRect`
    - `static func resized(_ rect: CGRect, corner: Int, by: CGSize, ratio: Double?, minimum: Double) -> CGRect`
  - Both are pure and work in normalized coordinates.

- [ ] **Step 1: Write the failing tests.**
  - `testGroupsInTheMockupsOrder` gains `.crop` after `.optics`.
  - `testCropToolsAndCopy`:
    - The aspect keys read "Original", "Square", "2:3", "4:5", "9:16".
    - The buttons read "Turn", "Rotate", "Flip".
    - The sliders are Straighten (±45, step 0.1, readout "+2.5°"), Vertical (±1) and Horizontal (±1).
  - `testMovingKeepsTheWindowInside`: moving by (1, 1) from the centre stops at the edge.
  - `testResizingKeepsTheRatio`: a 4:5 corner drag keeps w/h = 4/5 in pixels, and never goes below the minimum.
  - `testRotateSwapsTheCanvasShape`: after Rotate, the canvas aspect becomes 3/4.
  - `testPasteKeepsThisFramesCrop`: paste a recipe with a square crop onto a frame with a 4:5 crop, and the 4:5 crop stays.
  - `testStraightenClampsTheWindow`: after straighten 30°, the recipe's rect equals `CropGeometry.clampedRect`.
  - `testCropUndoIsOneStep`: one window drag is one undo step.
- [ ] **Step 2:** Run the tests and see them fail.
- [ ] **Step 3: Implement.**
  - **The window:** a dimmed outside with four 44 pt corner handles. Dragging inside moves the window, and dragging a corner resizes it.
  - **Changes:** every edit goes through `model.beginGesture`, `model.change` and `model.endGesture`.
  - **Visibility:** the window shows only while the Crop group is open. In other groups the canvas shows the whole picture, with a thin line marking the crop.
  - **VoiceOver:** the window is one element, labelled "Crop" with the value "4:5, 80% of the picture". It has adjustable actions to grow and shrink it, and custom actions "Move left", "Move right", "Move up" and "Move down", each moving it by 5%.
- [ ] **Step 4:** Run the full app suite. Check in the simulator on the outer and inner Duo screens: straighten, rotate, flip, a 9:16 crop, and then export.
- [ ] **Step 5:** Commit: "Latitude 2: the editor's Crop group".

---

## Owner checks on the Duo

These come after the final review and a Release install.

1. Crop a photo to each aspect. The gallery, the viewer and Photos should show the crop, and the editor should still show the whole picture with the window.
2. Straighten a tilted horizon. The window should never show empty corners, and the export should be level.
3. Use Rotate and Flip on a portrait photo, then export it.
4. Use Vertical perspective on a building shot from below.
5. Copy a look onto another photo. Its crop should stay.
6. Open an old edited photo. It should look unchanged and must not be re-sent to Photos.
