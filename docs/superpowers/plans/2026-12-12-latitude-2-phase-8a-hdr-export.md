# Latitude 2 — Phase 8A: HDR export Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Export's HDR key works. It writes a HEIF that holds the normal picture plus an ISO 21496-1 gain map. HDR screens show brighter highlights; every other screen and app shows the normal picture.

**Architecture:**
- **Built on 7C, merged at bab6558.** These already exist: the render graph, tiled export, the Export sheet with an HDR placeholder (`Destination.hdr`, whose options are nil), and `Display { case sdr }`.
- **One develop, two renditions.** The SDR picture is rendered exactly as today. HDR is that same picture multiplied by a per-pixel gain `g ≥ 1`. The gain depends only on how bright the pixel was before the display transform, so:
  - shadows and midtones match the normal picture exactly;
  - only highlights above paper white go brighter.

  The gain is the gain map. The file's HDR rendition is the editor's picture with its highlights lifted, and nothing else changes.
- **The develop kernel** computes `g` at the input to stage 6. In HDR mode it writes `g` into the target's alpha channel. In SDR mode nothing changes, bit for bit.
- **The exporter** keeps writing the SDR picture into its 16-bit raster, tile by tile. In HDR mode it also averages each tile's alpha over 2×2 blocks into a half-size gain buffer. The buffer holds a quarter of the pixels at 2 bytes each, so there is no second full-size raster.
- **Core Image** then builds the HDR image as SDR × gain and writes a HEIF with Apple's gain map (`kCIImageRepresentationHDRImage`). Our own SDR picture is the base, and Core Image computes the ISO gain map and its metadata.

**Tech Stack:** Swift 6, Metal compute, Core Image, ImageIO, SwiftUI, XCTest.

**Spec:** `docs/superpowers/specs/2026-11-29-latitude-2-design.md`:
- §2: "HDR gain maps, the HDR screen";
- §7.1: the HDR gain map, ISO 21496-1;
- §8 stage 6: one display transform to SDR or HDR;
- §13: Export's destinations, HDR among them;
- §16: phase 8.

## Decisions

**Owner, 2026-12-12:**
- **Split.** 8A is the HDR develop and the HDR export file. 8B is HDR on the phone's screen: the editor and viewfinder show the brighter highlights, plus Settings' Display and HDR. Spec §16 item 8 is updated to say so.
- **The file is HEIF with a gain map.** This is Apple's adaptive HDR, ISO 21496-1: a normal picture plus a gain map. There is no JPEG gain map and no pure PQ file.
- **Same picture, brighter highlights.** There is one develop. The HDR rendition matches the normal picture in shadows and midtones; only highlights above paper white go brighter, up to the file's headroom. There is no separate HDR grade.

## Builder's calls

Each call says what it costs if it is wrong.

1. **The gain.** In `HDRGain` (LatitudeKit), with a Metal copy in Develop.metal:
   - `Y` is the pixel's linear luminance, with the shader's `luma` weights, at the input to stage 6 (after the Grade, masks included).
   - `s = log2(max(Y, 1e-6) / 0.18)`.
   - `sw = log2(white / 0.18)`, where `white` is the shoulder white point the pixel's tone uses, so Whites moves the knee.
   - `log2 g = headroomStops · smoothstep(1, sw + 1, s)`, with `HDRGain.headroomStops = 2`, a 4× headroom.

   So `g = 1` at or below one stop over mid grey, and `g` reaches 4 at one stop past the white point. The SDR display value rises with `Y` and `g` never falls, so the HDR luminance `d · g` keeps rising.
   Cost if wrong: one formula and one constant. The owner tunes them on the phone.
2. **Where `g` is applied.** The exported HDR pixel is the final SDR pixel (after the curve, effects, grain and border), decoded to linear and multiplied by `g`.
   - In the kernel, `g` is carried to the end.
   - Where the border covers a pixel, `g` is mixed toward 1 by `cover`, so a white border never glows.
   - The editor's mask overlay is never exported.

   Cost if wrong: one mix.
3. **Carrying `g`.**
   - `Display` becomes `enum Display { case sdr, hdr }`, and `DevelopParams` gains `uint hdr`.
   - In `.hdr` the kernel writes `float4(saturate(encoded), g)`. In `.sdr` it writes `px.a` exactly as now.
   - Any pass after the develop kernel must carry alpha through unchanged. The implementer checks every pass that runs on the develop target.
   - `Developer.encode`, `render`, `renderInTiles` and `DevelopSession` take `display`, defaulting to `.sdr`.

   Cost if wrong: the gain is lost after a pass. Review Focus 4 catches it.
4. **`ExportOptions.hdr: Bool`**, default false.
   - `ExportOptions.hdrExport = ExportOptions(space: .displayP3, format: .heif10, longEdge: nil, fit: .keepHue, hdr: true)`.
   - With `hdr`, the exporter renders tiles in `.hdr` and writes HEIF whatever the format says.
   - sRGB, JPEG and TIFF with `hdr` are not offered.

   Cost if wrong: one field.
5. **The gain buffer.** `[Float16]` at `ceil(w/2) × ceil(h/2)`.
   - Each cell is the mean of `g` over its 2×2 block. Edge cells average the pixels they have.
   - Tile origins are multiples of 1024, so blocks never straddle tiles.
   - A NaN or infinite `g` counts as 1.

   Cost if wrong: a softer gain map, which is normal: Apple's own maps are lower resolution.
6. **Writing the file.**
   - `sdr` is a `CIImage` of the 16-bit Display P3 `CGImage` the exporter already makes. Its `.properties` are the exporter's EXIF, TIFF and orientation dictionary, so Core Image writes them.
   - `gain` is a `CIImage` of the buffer (`.Rh` format), broadcast to RGB with `CIColorMatrix` (red into every channel), scaled ×2 with linear sampling, and cropped to `sdr.extent`.
   - `hdr` is `sdr` multiplied by `gain` (`CIMultiplyCompositing`), in a context whose working space is extended linear Display P3. Its content headroom is set to `2^headroomStops` where the SDK allows it.
   - `CIContext.heif10Representation(of: sdr, colorSpace: displayP3, options: [.hdrImage: hdr])` makes the data. As today, it is written beside the destination and swapped in.
   - **Fallback**, used if the EXIF test fails because Core Image dropped the properties:
     1. Read the gain map back with `CGImageSourceCopyAuxiliaryDataInfoAtIndex(…, kCGImageAuxiliaryDataTypeISOGainMap)`.
     2. Write the file with `CGImageDestination`: our SDR image with today's properties, then that auxiliary data.

   Cost if wrong: about one function.
7. **The out-of-range figure** for HDR is the SDR picture's, as today. Cost if wrong: none, since the figure describes the base.
8. **Spec text.** §16 item 8 becomes: "8. HDR. Split (owner, 2026-12-12): 8A the HDR develop and export, a HEIF with an ISO 21496-1 gain map whose base is the normal picture and whose highlights alone go brighter, `docs/superpowers/plans/2026-12-12-latitude-2-phase-8a-hdr-export.md`; 8B HDR on the phone's screen in the editor and viewfinder, and Settings' Display and HDR." The plan and spec are committed before Task 1.

## Global Constraints

- iOS 26 minimum, Swift 6, strict concurrency. No new dependencies.
- **SDR output is unchanged bit for bit.** Every existing render, tile, export and digest test passes untouched.
- **One renderer.** The HDR rendition is the SDR render plus `g`. There is no second tone path.
- **Full-size work stays tiled.** No full-size working texture and no second full-size raster.
- **Export never changes the negative.**
- **Every control** is 44 pt or larger and labelled for VoiceOver, with its disabled reason both visible and spoken.
- **Copy is exact:**
  - the HDR key reads "HDR";
  - its format line reads "HEIF with HDR";
  - the help text in AppInfo names HDR among the destinations: "…choose Web, Wide colour, HDR or Print…".
- **Commits:**
  - Use plain subjects in the house style ("Latitude 2: …"), with no attribution lines.
  - Add files by path, and never amend.
  - Never touch `design/ten-decks.html` or `.serena/`.
- Never open, copy or describe `Packages/LatitudeKit/Tests/Fixtures/sensor.dng`.
- App tests run only on the Duo 2 simulator (`id=C0CA58BA-3800-4CD0-A185-7C9E60BA77A7`), one xcodebuild at a time.

## Review Focus

1. **The base is our normal picture.** An HDR file read without HDR (the primary image) equals the Wide colour export of the same frame within 1/1023 per channel. Core Image must not tone-map the base. Test: Task 2's `testTheBaseIsTheNormalPicture`.
2. **Midtones match.** In the HDR rendition (`CIImage(contentsOf:options:[.expandToHDR: true])`), a mid-grey patch reads the same as in the base, within 2 %. A patch two stops over white reads at least 3× brighter. Test: Task 2's `testOnlyHighlightsGoBrighter`.
3. **A frame with no highlights still exports.** A dim frame writes a valid HEIF, with or without a gain map, and never throws. Test: Task 2's `testADimFrameStillExports`.
4. **Tiles and passes keep the gain.** A tiled HDR export at tile 256 has the same gain buffer as a whole-frame render's alpha averaged the same way, within 1e-3. This holds with crop, turn and straighten, and with clarity and sharpen on. Test: Task 2's `testTheGainIsTheSameInTiles`.
5. **48 MP stays within memory.** The only new allocation near full-size scale is the quarter-size gain buffer, about 24 MB at 48 MP. The Core Image write streams from the mapped raster. Test: Task 2's `testHDRExportMakesNoSecondFullRaster` asserts the buffer's byte count is `ceil(w/2)·ceil(h/2)·2`. The owner checks a 48 MP HDR export on the phone.

---

### Task 1: The gain, in the render graph

**Files:**
- Create: `Packages/LatitudeKit/Sources/LatitudeKit/HDRGain.swift`
- Modify:
  - `Packages/LatitudeKit/Sources/LatitudeKit/RenderGraph.swift`: `Display`, `DevelopParams.hdr`, and `display` threaded through;
  - `Packages/LatitudeKit/Sources/LatitudeKit/Shaders/Develop.metal`: the gain at stage 6, carried to the write, and the border mix;
  - `Packages/LatitudeKit/Sources/LatitudeKit/Developer.swift`: `display:` on `encode`, `render` and `DevelopSession`;
  - any pass after develop that drops alpha.
- Test: `Packages/LatitudeKit/Tests/LatitudeKitTests/HDRGainTests.swift`

**Interfaces:**
- Produces:
  - `public enum HDRGain { public static let headroomStops: Float; public static func gain(luminance: Float, white: Float) -> Float }`;
  - `Display.hdr`;
  - `Developer.encode(…, display: Display = .sdr)`;
  - `DevelopSession(…, display:)`, so in `.hdr` a tile's alpha holds `g`.

- [ ] **Step 1: Write the failing tests**
  - `testGainIsOneUpToAStopOverGrey`: `gain(luminance: 0.36, white: 4) == 1` and `gain(luminance: 0.05, white: 4) == 1`.
  - `testGainReachesTheHeadroom`: `gain(luminance: 8, white: 4) == 4` within 1e-5, and it stays at 4 above that.
  - `testHDRLuminanceKeepsRising`: over 200 log-spaced Y from 0.01 to 16, the SDR curve value times `gain` never falls. Copy the curve from Develop.metal stage 6 into the test as a reference.
  - `testSDRRenderIsUnchanged`: a test image rendered with `.sdr` matches today's render bit for bit, and its alpha equals the source alpha.
  - `testHDRAlphaIsTheGain`: a `.hdr` render has the same RGB as `.sdr`, bit for bit. Its alpha is 1 on a mid-grey patch and within 1e-2 of 4 on a patch at 16× grey.
  - `testABorderDoesNotGlow`: with the white border on, a bright patch under the border has alpha 1 in `.hdr`.
  - `testTilesCarryTheGain`: the alpha of `renderInTiles(…, display: .hdr, tile: 256)` equals the whole render's within 1e-3. This holds with crop and turn, and with clarity and sharpen on.
- [ ] **Step 2: Run** `cd Packages/LatitudeKit && swift test --filter HDRGainTests`. Expected: FAIL, because `HDRGain` is not defined.
- [ ] **Step 3: Implement** calls 1–3.
- [ ] **Step 4: Run** the filter, then `swift test`. Expected: PASS, with every older test unchanged.
- [ ] **Step 5: Commit** "Latitude 2: the HDR gain, carried with the picture".

### Task 2: The HDR file

**Files:**
- Modify: `Packages/LatitudeKit/Sources/LatitudeKit/Exporter.swift`: `ExportOptions.hdr` and `.hdrExport`, the gain buffer in `place`, and the Core Image write.
- Test: `Packages/LatitudeKit/Tests/LatitudeKitTests/HDRExportTests.swift`

**Interfaces:**
- Consumes: Task 1's `Display.hdr` and `DevelopSession(…, display:)`.
- Produces: `ExportOptions.hdr` and `ExportOptions.hdrExport`. `Exporter.export(…, options: .hdrExport, …)` writes a HEIF with an ISO gain map.

- [ ] **Step 1: Write the failing tests**, with synthetic negatives as the existing export tests use.
  - `testTheFileHasAGainMap`: the file is HEIC, and `CGImageSourceCopyAuxiliaryDataInfoAtIndex(src, 0, kCGImageAuxiliaryDataTypeISOGainMap)` is non-nil.
  - `testTheBaseIsTheNormalPicture`: Review Focus 1.
  - `testOnlyHighlightsGoBrighter`: Review Focus 2.
  - `testADimFrameStillExports`: Review Focus 3.
  - `testTheGainIsTheSameInTiles`: Review Focus 4.
  - `testHDRExportMakesNoSecondFullRaster`: Review Focus 5.
  - `testHDRKeepsTheShotsMetadata`: EXIF `DateTimeOriginal` and TIFF `Model` read back equal to what was passed.
  - `testHDRExportLeavesTheNegative`: the negative's files are byte-identical before and after.
- [ ] **Step 2: Run** `swift test --filter HDRExportTests`. Expected: FAIL, because `.hdrExport` is not defined.
- [ ] **Step 3: Implement** calls 4–7. Use call 6's fallback only if `testHDRKeepsTheShotsMetadata` fails with the Core Image path.
- [ ] **Step 4: Run** the filter, then `swift test`. Expected: PASS.
- [ ] **Step 5: Commit** "Latitude 2: an HDR export with the normal picture and a gain map".

### Task 3: The HDR key in Export

**Files:**
- Modify:
  - `Latitude2/App/Library/ExportModel.swift`: `Destination.hdr` gets options `.hdrExport` and formats `[.heif10]`; the "waits for HDR develop" note goes;
  - `Latitude2/App/Library/ExportSheet.swift`: HDR is enabled, with the format line "HEIF with HDR";
  - `Latitude2/App/Library/AppInfo.swift`: the help text.
- Test: the existing Export sheet and model tests in `Latitude2/Tests/`.

**Interfaces:**
- Consumes: Task 2's `ExportOptions.hdrExport`.

- [ ] **Step 1: Write the failing tests**
  - `Destination.hdr.options == .hdrExport` and `formats == [.heif10]`.
  - In the hosted accessibility tree, the HDR key is enabled, labelled "HDR", 44 pt or larger, and selectable. Once chosen, the format line reads "HEIF with HDR".
  - Exporting one frame with HDR through the model's writer seam passes `.hdrExport` and names the file `.heic`.
  - The AppInfo help text contains "Web, Wide colour, HDR or Print".
- [ ] **Step 2: Run** the app suite on the Duo 2 simulator, filtered to these tests. Expected: FAIL.
- [ ] **Step 3: Implement** the changes listed under Files.
- [ ] **Step 4: Run** the full app suite on the Duo 2 simulator, then the Release build (`generic/platform=iOS`). Expected: PASS, and exit 0.
- [ ] **Step 5: Commit** "Latitude 2: Export's HDR key writes an HDR photo".
