# Latitude 2 — Phase 7B: Subject and Depth Masks Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Two more mask kinds. A Subject mask selects what Apple's on-device recognition finds as the photo's subject. A Depth mask selects a near-to-far band of the scene. The camera saves depth with HEIF and JPEG shots on the 1× lens, so new frames have it.

**Architecture:**
- **Built on 7A (merged at 4177998).** Masks, the 8-mask cap, `developCore` run per mask, the brush texture in upright-source coordinates read through the crop's homography, the Masks group, and Show mask all exist.
- **A matte is a texture, like the brush.** A Subject mask reads a subject matte (coverage 0…1) in the brush slot. A Depth mask reads a depth matte (normalised disparity, 1 = nearest) in the same slot and applies the brightness band to it. Both mattes are in upright, uncropped source coordinates, exactly like the brush raster. So crop, turns and tiles need nothing new.
- **Mattes are derived, never stored in the recipe.** One function in LatitudeKit, `MatteMaker`, makes both from a negative. The editor and the exporter call the same function, so screen and file agree.
- **Depth at the shutter.** For HEIF and JPEG shots on the 1× back lens, the session runs on a depth-capable camera (the LiDAR depth camera, else the dual wide locked to its wide lens). It asks for depth with the shot and writes a `.depth` layer: upright Float32 disparity.

**Tech Stack:** Swift 6, SwiftUI, Metal (the existing `develop` kernel), AVFoundation depth delivery, Vision (`VNGenerateForegroundInstanceMaskRequest`), XCTest.

**Spec:** `docs/superpowers/specs/2026-11-29-latitude-2-design.md`:
- §7.1: the Depth layer ("Depth data and mattes where the lens has them") and "Each layer has a switch in Settings. A layer the phone cannot record is shown greyed out with the reason.";
- §11: the Masks row ("By brightness, colour, depth, subject, brush"), the owner's local set, and "Subject masks … use Apple's on-device recognition and are labelled as such in the app. Nothing generative is used";
- §11: pictures from the Photos library get every tool;
- §7.5: the recipe rules;
- §14 and §15: VoiceOver, 44 pt targets, one renderer;
- §16: phase 7 (7B).

## Decisions

**Owner, 2026-12-12:** depth is saved only with processed shots, on the 1× lens. A shot with a RAW keeps no depth, and the app says why.

- Apple delivers depth only with HEIF and JPEG, never in a request holding a Bayer RAW or ProRAW (WWDC21 "Capture and process ProRAW images"; `AVCapturePhotoSettings` docs).
- RAW + JPEG is one request, so it has no depth either.

## Builder's calls

Each call says what it costs if it is wrong.

1. **The depth camera is chosen at run time, never assumed.**
   - It is used only for the 1× back lens (not its "@2" crop, not the front camera), only when the format is HEIF or JPEG, and only when Settings → Depth is on.
   - Order: `.builtInLiDARDepthCamera`, then `.builtInDualWideCamera` with `setPrimaryConstituentDeviceSwitchingBehavior(.locked, …)`, then `.builtInDualCamera` locked the same way.
   - A candidate is taken only if all of these hold:
     - its active format has a depth format;
     - `isExposureModeSupported(.custom)`;
     - `isLockingFocusWithCustomLensPositionSupported`;
     - the photo output reports `isDepthDataDeliverySupported` once it is attached.
   - Otherwise the plain wide camera is used and the shot has no depth.
   - Switching between a RAW format and HEIF/JPEG reconfigures the session, the same path a lens change takes.
   - Cost if wrong: the phone keeps the plain wide camera and saves no depth. Capture is never blocked.
2. **The depth layer file** is `depth.tiff`: Float32 disparity, single channel. It is made by:
   - `converting(toDepthDataType: kCVPixelFormatType_DisparityFloat32)`;
   - `applyingExifOrientation` of the photo's orientation, so it is upright;
   - writing through `CIContext.writeTIFFRepresentation(… format: .Lf …)`.
   - It is written at the shutter beside the processed photo and never changes.
   - Cost if wrong: one writer and one reader.
3. **The depth matte is normalised per frame.**
   - The 1st and 99th percentile disparity map to 0 and 1, then the value is clamped.
   - Non-finite values (holes) read as 0, which counts as far.
   - So "Near" and "Far" mean the same thing on every photo.
   - Cost if wrong: one function.
4. **A Depth mask reuses `low`, `high` and `feather`** with the brightness formula, applied to the matte value. The panel labels them Far edge, Near edge and Feather. A new Depth mask starts at `low = 0.5, high = 1` (the near half). No new recipe fields.
5. **The subject matte comes from Vision.**
   - `VNGenerateForegroundInstanceMaskRequest` runs on the negative's neutral develop: `Recipe()` on its default source, upright, uncropped, long edge 1536.
   - All instances are joined (`allInstances`).
   - It runs once per frame per editor session (cached), and again in each export, through the same `MatteMaker`.
   - Vision gives no confidence that matters here. If no subject is found, the matte is empty and the mask changes nothing.
   - Cost if wrong: picking single instances would need instance indices in the recipe, which Vision does not keep stable. Left out on purpose.
6. **Imported photos.** A picture opened from Photos with depth or disparity auxiliary data (Portrait photos) gets a depth matte from that data, via `CGImageSourceCopyAuxiliaryDataInfoAtIndex` and `AVDepthData(fromDictionaryRepresentation:)`. Imported photos without it have no depth. Every picture gets subject masks.
7. **A missing matte reads as an empty matte:** coverage 0, inverted 1. A pasted look with a Depth mask, on a frame with no depth, therefore changes nothing (or everything, if inverted), exactly like a brush mask with no strokes.
8. **Copy and paste.** Subject and Depth masks travel with a pasted or named look, like Brightness and Colour masks (7A call 11). Only brush masks stay with the frame.
9. **Labels:**
   - Under a Subject mask: "Found by Apple's on-device recognition. Nothing is generated."
   - Under a Depth mask: "From the depth the camera saved."
10. **Settings → Depth**, beside the other layer switches, defaults to on. Greyed-out reasons:
    - when no candidate camera exists: "This iPhone has no depth camera.";
    - when the format keeps a RAW: "Depth is saved with HEIF and JPEG shots only."
11. **The negative sheet's Depth plate becomes real.** It shows size and "Disparity · 1× lens", and it can be switched off (deleted) like the other non-last layers. The gain-map plate stays "not recorded yet".
12. **Format 9.** New kinds are values an older build cannot read, so `RecipeFormat.version` becomes 9. A recipe without Subject or Depth masks hashes exactly as format 8 did (the 7A digest rule).
13. **Speed.** Vision runs off the main actor, after the editor's first picture is shown. The editor shows "Finding the subject…" on a Subject mask until the matte is ready. The cost is measured on the phone and reported, not budgeted.

## Global Constraints

- **Platform:** iOS 26 minimum; Swift 6 language mode. No new package dependencies.
- **Recipe rules:**
  - The recipe round-trips exactly and keeps unknown fields at every level.
  - A known field that is missing reads as its default.
  - A known field that is mistyped makes the recipe `RecipeError.notARecipe`, or `.fromTheFuture` for a newer version.
  - `RecipeFormat.version` becomes **9**. Older recipes open.
- **Bit-exact where nothing changed.** A recipe with no Subject or Depth mask renders the same bytes, whole and in tiles, as 4177998, with the same digest.
- **Clamping** happens on the CPU before any value reaches a shader. Matte values are clamped to 0…1 when the matte is made.
- **Nothing generative.** Only Apple's Vision foreground-instance request and the camera's own depth. No other model.
- **Capture is never blocked.** No depth camera, a failed depth write, or a RAW format means no depth layer, never a failed shot.
- **Every control:**
  - uses the existing editor style;
  - is at least 44 pt;
  - has an accessibility label, value and hint where needed;
  - resets on a double tap.
- **Copy:** plain and short; exact where this plan gives it.
- **Visual polish is out of scope.**
- **The fixture photo:** never read, open, copy or describe `Packages/LatitudeKit/Tests/Fixtures/sensor.dng`. Tests may load it through `fixture("sensor.dng")`.
- **Git:**
  - Add files by path. No attribution lines.
  - Never push, amend, rebase or switch branches.
  - Never touch `design/ten-decks.html` or `.serena/`.
- **Package tests:** `cd Packages/LatitudeKit && swift test` (add `--filter <Class>`).
- **App tests,** only on the iPhone Duo 2 simulator: `xcodegen generate --spec Latitude2/project.yml >/dev/null && timeout 3000 xcodebuild test -project Latitude2/Latitude2.xcodeproj -scheme Latitude2 -destination 'platform=iOS Simulator,id=C0CA58BA-3800-4CD0-A185-7C9E60BA77A7' -derivedDataPath Latitude2/build` (add `-only-testing:Latitude2Tests/<Class>`).
  - One xcodebuild at a time. Never shut down a simulator.
  - Run the full suite once after the format bump.

## Review Focus

1. **A depth or subject matte under a crop, a quarter turn and a straighten** must select the same part of the picture in the editor, the whole export and every tile, including the partial bottom-right tile. Test: Task 2 `testMatteTilesEqualTheWholeFrame`, using a synthetic matte with a hard edge at x = 0.98.
2. **The depth map's orientation.** A portrait shot (orientation tag 6) must give a depth matte whose near region sits where the near object is in the upright picture, not rotated. Test: Task 3 `testDepthLayerIsUpright`, using a synthetic `AVDepthData` with a near left half and tag 6.
3. **A Depth mask on a frame with no depth,** for example pasted from another frame, changes nothing, and changes everything when inverted. Same for a Subject mask when Vision finds nothing. Test: Task 2 `testMissingMatteIsEmpty`.
4. **The 1× lens after the device swap** keeps its lens id, its zoom label, its manual ISO, shutter and focus, and the `lens` name in the frame's metadata ("Back Camera", not "Back LiDAR Depth Camera"). A RAW format on the same lens takes Bayer RAW exactly as before. Tests: Task 3 `testDepthPlan` (pure) and `testDepthCameraKeepsTheLensName`; plus the owner's check on the phone.
5. **An old photo after the format bump** hashes exactly as before. Test: Task 1 `testFormatEightLookKeepsItsDigest`, against the digest 4177998 writes for the 7A test look.

---

### Task 1: Subject and Depth kinds (format 9)

**Files:**
- Modify: `Packages/LatitudeKit/Sources/LatitudeKit/Masks.swift`, `RecipeFormat.swift`
- Test: `Packages/LatitudeKit/Tests/LatitudeKitTests/MaskRecipeTests.swift` (the 7A recipe tests; add to them)

**Interfaces:**
- Produces: `MaskKind.subject` (title "Subject") and `MaskKind.depth` (title "Depth"); `MaskKind.carriesWithLook: Bool` (false only for `.brush`); `Mask.newDepth(id:) -> Mask` (low 0.5, high 1); `RecipeFormat.version == 9`.

- [ ] **Step 1: Write the failing tests.**
  - `testSubjectAndDepthRoundTrip`: a recipe with one mask of each kind, including unknown fields, encodes and decodes equal, byte-for-byte on the second encode.
  - `testFormatEightLookKeepsItsDigest`: capture the digest of the 7A test look at 4177998 first, then assert it is unchanged as a literal.
  - `testPasteCarriesSubjectAndDepth`: paste and named-recipe apply bring Subject and Depth masks and keep the frame's brush masks first (the 7A cap rule still holds).
  - `testUnknownKindIsNotARecipe` still passes for `"kind":"sky"`.
- [ ] **Step 2: Run them; the new ones fail.**
- [ ] **Step 3: Add the kinds, `carriesWithLook`, `newDepth`, and the version bump.** Replace 7A's brush-only check in paste and apply with `carriesWithLook`.
- [ ] **Step 4: Run the package suite.** All pass.
- [ ] **Step 5: Commit** `Latitude 2: Subject and Depth mask kinds, recipe format 9`.

### Task 2: Mattes in the render graph

**Files:**
- Create: `Packages/LatitudeKit/Sources/LatitudeKit/MaskMattes.swift`
- Modify: `RenderGraph.swift`, the `develop` kernel's mask code in `Shaders/Develop.metal`, `Developer.swift`, `Exporter.swift` (pass-through only)
- Test: `Packages/LatitudeKit/Tests/LatitudeKitTests/MatteRenderTests.swift`

**Interfaces:**
- Produces:
  - `public struct MaskMattes: @unchecked Sendable { public var subject: MTLTexture?; public var depth: MTLTexture?; public static let none }` (`r16Float` or `r8Unorm`, upright source frame, any size).
  - A `mattes: MaskMattes = .none` parameter on every `Developer.encode` / `render` overload that takes `showMask`, and on the tile path.
  - `Exporter` takes `mattes` through `ExportOptions`; Task 4 fills it.
- Kernel: kinds `subject` and `depth` read their matte from the brush slot (10…17) with the same `uv` as the brush. Subject coverage = matte. Depth weight = the brightness band of the matte value. A nil matte binds the empty texture.

- [ ] **Step 1: Write the failing tests** with synthetic 256×192 mattes (left half 1, right half 0):
  - `testSubjectMaskFollowsItsMatte`: exposure +1 inside, the left half brightens and the right half matches the base exactly.
  - `testDepthBandSelects`: matte a horizontal ramp 0…1, Depth mask low 0.5 high 1 feather 0. Only x > 0.5 changes.
  - `testMissingMatteIsEmpty`: a Depth mask with `.none` equals no mask (bit-exact); inverted, it equals the same edit made globally.
  - `testMatteTilesEqualTheWholeFrame`: crop + quarter turn + straighten, matte edge at x = 0.98. Tiles are bit-equal to the whole frame.
  - `testNoNewKindIsBitExact`: the 7A neutral and brush hashes are unchanged.
- [ ] **Step 2: Run them; they fail.**
- [ ] **Step 3: Implement.** Extend `MaskParams.kind` with the two values (and its Metal twin), bind the matte in the slot, add the two weight branches.
- [ ] **Step 4: Run the package suite.**
- [ ] **Step 5: Commit** `Latitude 2: Subject and Depth masks read their matte in the render graph`.

### Task 3: Depth at the shutter

**Files:**
- Modify:
  - `Latitude2/App/Camera/CameraFeed.swift` (device choice, depth format, per-shot `isDepthDataDeliveryEnabled`, the still delegate);
  - `Latitude2/App/Capture/StillCamera.swift` (`StillPlan.depth`, `layers`);
  - `Packages/LatitudeKit/Sources/LatitudeKit/NegativeStore.swift` (`.depth` → `tiff`);
  - `Latitude2/App/Library/NegativeSheet.swift` (the Depth plate);
  - `Preferences` and the Settings capture page (the Depth switch).
- Create: `Packages/LatitudeKit/Sources/LatitudeKit/DepthFile.swift`: `DepthFile.write(_ depth: AVDepthData, orientation: CGImagePropertyOrientation, to: URL) throws`.
- Test:
  - `Latitude2/Tests/StillPlanTests` or the existing capture tests;
  - `NegativeSheet` tests;
  - `SettingsScreenTests`;
  - `Packages/LatitudeKit/Tests/LatitudeKitTests/DepthFileTests.swift`.

**Interfaces:**
- Produces:
  - `StillAbilities.depth: Bool`.
  - `StillPlan.plan(…, depthWanted: Bool)` sets `depth` only when `processed != nil && raw == nil && depthWanted && abilities.depth`. `layers` then includes `.depth`.
  - `Preferences.keepDepth` (default true).
  - `CapturedStill.files[.depth]` when written.
- The delegate writes depth only if `photo.depthData` exists. Any failure drops the layer and logs. It never fails the shot.
- The lens name in `Known.lens` is the wide constituent's `localizedName` when the depth camera is in use.

- [ ] **Step 1: Write the failing tests:**
  - `testDepthPlan`: HEIF and JPEG with depth → `.depth` in layers; RAW, RAW + JPEG, depth off, or no ability → none.
  - `testDepthLayerIsUpright` (package): synthetic `AVDepthData` 64×48, near left half, tag 6 → the written file read back is 48×64 with the near half where the upright picture has it.
  - The Depth plate shows size and can be switched off when present, and keeps "not recorded" when absent.
  - The Settings switch is greyed out with each exact reason from call 10.
  - `testDepthCameraKeepsTheLensName` on whatever pure helper picks the name.
- [ ] **Step 2: Run them; they fail.**
- [ ] **Step 3: Implement** call 1's device choice in `configure()`, the per-shot settings, the writer, the store extension, the plate, and the switch.
- [ ] **Step 4: Run the package suite and the app suite.**
- [ ] **Step 5: Commit** `Latitude 2: depth saved with HEIF and JPEG shots on the 1× lens`.

### Task 4: Making the mattes

**Files:**
- Create: `Packages/LatitudeKit/Sources/LatitudeKit/MatteMaker.swift`
- Modify:
  - `Latitude2/App/Editor/EditorRenderer.swift` and `EditorModel` (cache per frame, pass to `encode`);
  - the app's export call site (passes the same `MatteMaker` result);
  - the editor's Photos-library open path, for imported depth.
- Test: `Packages/LatitudeKit/Tests/LatitudeKitTests/MatteMakerTests.swift`

**Interfaces:**
- Produces:
  - `public protocol SubjectFinder: Sendable { func matte(of image: CGImage) async throws -> CGImage? }`, with `VisionSubjectFinder` the real one.
  - `public struct MatteMaker { public init(gpu: …, finder: SubjectFinder = VisionSubjectFinder()) }`.
  - `func depth(from url: URL) throws -> MTLTexture?` reads a `depth.tiff`, or any image with disparity/depth auxiliary data, and normalises it (call 3).
  - `func subject(for negative: Negative, store: NegativeStore) async throws -> MTLTexture?` (call 5).
  - `func mattes(for: …) async -> MaskMattes`: both; each failure gives nil.

- [ ] **Step 1: Write the failing tests:**
  - `testDepthNormalises`: percentiles map to 0…1, and NaN reads 0.
  - `testDepthFromAuxiliaryData`: a HEIC written in the test with disparity aux data gives a matte.
  - `testSubjectUsesTheFinder`: a fake finder's matte arrives as the texture, upright, same aspect.
  - `testSubjectInputIsFixed`: the finder receives a 1536 long-edge, uncropped image regardless of the recipe's crop.
  - `testNoSubjectIsNil`.
  - One real-Vision smoke test that skips where the request is unsupported.
- [ ] **Step 2: Run them; they fail.**
- [ ] **Step 3: Implement,** then wire the editor (cache, "Finding the subject…" state) and export.
- [ ] **Step 4: Run the package suite and the app suite.**
- [ ] **Step 5: Commit** `Latitude 2: subject and depth mattes for the editor and export`.

### Task 5: Subject and Depth in the Masks group

**Files:**
- Modify: `Latitude2/App/Editor/MaskPanel.swift`, `EditorModel`
- Test: `Latitude2/Tests/MaskPanelTests.swift`

**Interfaces:**
- Consumes: Task 1's kinds, `newDepth`; Task 4's matte state (`ready`, `finding`, `none`).
- The Add row gains Subject and Depth keys, still capped at 8.
- Depth is disabled when the frame has no depth, with the hint "This photo has no depth. Depth is saved with HEIF and JPEG shots on the 1× lens."
- A Subject mask shows call 9's label, plus "Finding the subject…" while finding, or "No subject found." when Vision found none.
- A Depth mask shows Far edge, Near edge and Feather sliders and call 9's label.

- [ ] **Step 1: Write the failing tests:**
  - every new control has a label and value;
  - Depth is disabled, with the hint, on a frame without depth;
  - both keys stop at 8;
  - double-tap resets the depth sliders to 0.5 / 1 / the default feather;
  - Show mask works for a new Subject mask before any adjustment.
- [ ] **Step 2: Run them; they fail.**
- [ ] **Step 3: Implement.**
- [ ] **Step 4: Run the full app suite.**
- [ ] **Step 5: Commit** `Latitude 2: Subject and Depth in the editor's Masks group`.

### After the tasks

- Whole-branch review and one fix wave (as 7A).
- Release build, install on the iPhone 18 Pro Max (and the Duo), and ask the owner to check:
  - manual exposure and focus on the 1× in HEIF;
  - a HEIF shot's Depth plate;
  - a Depth mask on it;
  - a Subject mask on any photo;
  - RAW still taken on the 1×.
- Report the Vision time and the 1× depth camera the phone chose.
