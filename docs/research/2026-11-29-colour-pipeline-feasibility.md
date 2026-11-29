# Latitude Cam rebuild: colour pipeline feasibility study

Date: 2026-11-29. Scope: iOS 26/27, late-2026 hardware (48 MP Quad Bayer sensors), Swift/SwiftUI/AVFoundation/Core Image/Metal.
Legend: **[V]** verified in a fetched source this session; **[F]** forum/press/vendor claim, not independently verified; **[U]** unverified, from background knowledge or inference. Treat [U] as "check before betting on it".

---

## 1. What the current code actually does

Files read: `PreviewEngine.swift`, `FilmProfiles.swift`, `FilmStock.swift`, `PhotoExporter.swift`, `HistogramEngine.swift`; `CameraManager.swift` (grep + render and capture sections); `UI/Theme.swift`, `UI/LibraryScreens.swift` (grep).

**Capture**
- Viewfinder: `AVCaptureVideoDataOutput` at `.photo` preset, `kCVPixelFormatType_32BGRA` (8-bit, gamma-encoded) (`CameraManager.swift:806,825`).
- Stills: `AVCapturePhotoOutput`. Processed = HEVC with `.quality` prioritisation (line 1270-1278); RAW = user choice of Bayer DNG (physical wide only, 12 MP class) or Apple ProRAW (`isAppleProRAWEnabled`). RAW+processed pair supported. `maxPhotoDimensions` is only set on the processed path. No bracketing, no constant colour, no deferred processing, no gain-map/depth delivery beyond portrait matte.
- Note: Apple states manual ISO/shutter are honoured only with `.speed`; `.quality`/`.balanced` run Fusion and override them [V, WWDC26 8018]. The processed path uses `.quality`, so manual exposure on the HEVC frame may not be what the dials say. Worth a test.

**Working space and bit depth**
- No `workingColorSpace`, `workingFormat`, `outputColorSpace`, Metal kernel or `.metal` file anywhere. All maths is stock `CIFilter`s inside one `CIContext(mtlDevice:)` with default options. Core Image's default working space is extended linear sRGB [U: confirm for current OS]; intermediate precision is whatever CI picks (likely half-float) but is never specified.
- Input is the 8-bit BGRA preview or the already-rendered HEVC still (`CIImage(data:)`), so the film look runs on Apple's *finished, tone-mapped* picture, not on scene-linear data.

**Where the film look is applied** (`CameraManager.render`, one function shared by viewfinder and still)
1. `CITemperatureAndTint` with Kelvin used as a "claimed neutral" hack (no camera matrices, no CAT).
2. `CIExposureAdjust` (EV, clamped ±4).
3. Per-stock `CIColorMatrix` (hand-tuned 3x3 multipliers, e.g. Amber R×1.2 G×0.9 B×0.8) plus `CIGammaAdjust` and a black lift. Values are artistic, not measured. Mono uses Rec.601 weights.
4. "Halation" = `CIBloom` radius 12 px, intensity 0.7: not red-weighted, not scale-aware, not applied before a tone curve.
5. `CIVignette`; grain = `CIRandomGenerator` tile scaled 2.4x, soft-light blended, amplitude from ISO. Single monochrome layer, in pixel units.

**How stills are rendered and saved**
- Full-res HEVC (or the DNG as fallback review source) is decoded, rendered through the same `render()`, then `ciContext.createCGImage` (no explicit colour space, so presumably the context default; likely sRGB, which would clip Display P3 from the HEVC [U, verify]) then `UIImage.jpegData(0.95)` in `Theme.swift:1072`/`PhotoGallery.swift:465`.
- `PhotoExporter.saveCapture` stores JPEG as `.photo` and the untouched DNG as `.alternatePhoto` on one `PHAsset` (falls back to two assets). No `PHAdjustmentData`, no gain map, no ICC/profile control, no re-develop path: the look is baked into an 8-bit JPEG. The DNG never receives the look.
- Legacy: `PreviewEngine` (CPU `[Pixel]` loops, 0-255 `Int`, pass-through) and `FilmProfiles` are reference implementations/dead weight; `exportToFile` writes `image.heicData()` under a `_RAW.heif` name (misleading). `HistogramEngine` uses GPU `CIAreaHistogram`, 256 bins on the display-referred image, with fixed thresholds (<85, >170); fine as a UI aid, not a scene-referred exposure tool.

**Weaknesses for colour accuracy and detail**
- Film look is applied after Apple's rendering (Smart HDR/Fusion/Photonic Engine, local tone mapping) so it can never be "authentic": it is a colour filter on a processed photo.
- 8-bit capture/preview chain and JPEG output; no HDR output; likely wide-gamut loss.
- No camera characterisation, no real chromatic adaptation, no gamut mapping, no tone-mapper choice.
- Resolution-dependent effects (halation radius, grain size, vignette) look different at preview vs 48 MP.
- DNG captures are never developed by the app; the edit tab works on JPEG/HEIC.

---

## 2. Research findings by topic

### 2.1 Capture

| Item | Finding | Source |
|---|---|---|
| Bayer RAW | Unprocessed sensor mosaic. On Quad Bayer 48 MP sensors it is **binned to ~12 MP**; third parties cannot get native 48 MP Bayer. Apple engineers confirmed this at WWDC26 and a full-res Quad Bayer RAW request (FB25352517) is "open and under investigation", no commitment. | [V] WWDC26 8018; forum 853978 |
| ProRAW | Linear DNG, demosaiced, Photonic Engine multi-frame fused; **only route to 48 MP**. "Scene-referred and linearizable" via LinearizationTable, per-image BaselineExposure; not exposure-proportional across brackets; Apple will not document fusion. | [V] forum 825883; WWDC21 |
| Bracketed capture | `AVCapturePhotoBracketSettings` with `AVCaptureManualExposureBracketedStillImageSettings`; Bayer RAW works at fixed ISO, `.speed` priority, zoom 1.0; no flash/stabilisation/Live Photo; forum reports of clipped highlights and 16 Pro issues. Apple does not say ProRAW brackets. | [V] docs; forums 729766, 767755 |
| Deferred processing / responsive capture | iOS 26: Deferred Start, `responsiveCaptureEnabled`, `setPreparedPhotoSettingsArray`. Deferred processing is needed for 24 MP capture. | [V] WWDC26 8018 |
| Constant colour | `isConstantColorSupported/Enabled`; needs flash; seconds to capture; confidence map. Niche (flash-lit colour consistency), not a general accuracy tool. | [V] Apple docs |
| Apple Log / Log 2 | In the WWDC26 lab Apple lists Log/Log 2 as the only camera-side scene-referred-style source, but as a *video* feature. **No Log for stills.** | [V] 8018 (video context inferred) |
| No linear Bayer preview | Apple confirms no linear, un-tone-mapped Bayer preview stream; the viewfinder cannot be scene-linear from the camera. Closest is Log video formats. | [V] 8018 |
| HDR / gain maps | Core Graphics and Core Image both write ISO-conformant gain maps; ISO 21496-1 supported since iOS 18 era; HEIC keeps it, JPEG transcode may not. | [V] 8018; Apple forum 791283 [F] |
| 10-bit HEIF stills | Apple Camera uses 10-bit HEIC; whether `AVCapturePhotoOutput` exposes a 10-bit processed path to third parties explicitly is not confirmed here. | [U] |
| Camera Control | `AVCaptureSlider`, `AVCaptureIndexPicker`, system exposure-bias/zoom sliders (iOS 18); Remote Camera Control (iOS 26). | [V] Apple docs, WWDC25 253 |
| iOS 27 aperture | iPhone 18 Pro has four discrete apertures f/1.48, 1.8, 2.8, 4.0 (spec) and Final Cut Camera 2.4 supports it; **no confirmed public AVFoundation API found**; Apple forum thread unanswered. Beta code hints at aperture-dependent lens correction. Your code already calls `setExposureModeCustom(lensAperture:...)`: confirm it actually drives the aperture on 18 Pro hardware before building UX on it. | [V] forum 845196; [F] MacRumors; Apple newsroom |
| Zero shutter lag | Not a third-party capture mode in AVFoundation. Indigo achieves it by running a continuous raw frame buffer; Process Zero is single-frame. | [V] Adobe |

### 2.2 RAW development on device

- **CIRAWFilter** (iOS 27 "RAW 9"): opt-in via `decoderVersion = .version9`; tiled **CoreML demosaic+denoise on the Neural Engine**; 20 calibrated properties (exposure, luminance NR, sharpness, contrast); `colorNoiseReductionAmount` no longer works, `detailAmount` and `moireReductionAmount` gone; works for iPhone DNG automatically; export guidance: `cacheIntermediates=false`, raise `memoryLimit` (iOS default 256 MB; 512-1024 MB helps), use `heifRepresentation`/`jpegRepresentation`. Also `CIImageProcessor` gains explicit tile sizes and 64RGBAHalf temp buffers. [V] WWDC26 305. Consequence: **you cannot honestly say "no AI processing" if you use RAW 9** (it is an ML demosaic). Offer a "classic" decoder choice.
- Linear scene-referred output: disable the default look (`baselineExposure=0`, `shadowBias=0`, `boostAmount=0`, `localToneMapAmount=0`, `isGamutMappingEnabled=false`). Even then ProRAW has been fused. [V] forum 825883 (WWDC21 snippet). `extendedDynamicRangeAmount` and `linearSpaceFilter` exist; ordering of highlight recovery vs linearSpaceFilter is undocumented. [V] Apple docs; [F] forums.
- **Custom demosaic in Metal** (AMaZE/RCD/LMMSE-style): feasible. RCD is cheap and GPU-friendly; AMaZE-class is heavier. At 12 MP Bayer it is a few ms to tens of ms on A-series GPU [U, estimate]. But Apple's RAW 9 ML demosaic will likely beat hand-written RCD on noise; the credible reason to write your own is **control and determinism** (reproducible, no ML, tunable), not raw quality. Low priority unless the "no AI" claim matters.
- **Burst merge (HDR+/align-and-merge)**: Adobe Indigo does exactly this on iPhone: up to 32 raw frames, alignment, robust merge, noise falls ~sqrt(N), super-resolution from hand tremor, outputs 16-bit linear pre-demosaic DNG and an SDR+gain-map JPEG; free via Adobe Labs. [V] research.adobe.com Indigo. Constraints on you: Bayer RAW is 12 MP binned; ProRAW is already fused; AVFoundation burst rate/latency and the 12 MP cap limit super-resolution value. Memory: 48 MP half-float RGBA = ~384 MB per full frame (48e6 x 8 B); 12 MP Bayer 16-bit = ~24 MB/frame, so a 16-frame merge is memory-feasible only on the Bayer path with tiling. Effort is XL and the ground is already occupied by Adobe.

### 2.3 Colour accuracy

- **Working space**: scene-referred, linear, wide-gamut, half-float. For Core Image that means set `.workingColorSpace` (e.g. extended linear Display P3, or a custom linear Rec.2020 / ACEScg `CGColorSpace`) and `.workingFormat = .RGBAh`. If you leave the pipeline in CI, you stay bound to its limits; custom Metal compute kernels (RGBA16F) give exact control, tiling and deterministic maths. [U on exact CI defaults]
- **darktable's model** is the reference for a scene-referred raw pipeline: process linear scene values, apply exactly **one** display transform (filmic/sigmoid/AgX, never stacked), colour in display-referred space only after. [V] darktable docs (sigmoid, AgX, color pipeline).
- **Camera characterisation**: DNG supplies ColorMatrix1/2 (+ForwardMatrix1/2, dual illuminant A and D50-ish); Adobe's DNG SDK interpolates by correlated colour temperature; DNG Profile Editor and X-Rite show the dual-illuminant approach. [V] Adobe/X-Rite pages [F] on details. A ColorChecker-derived per-model profile (fit a 3x3 or small LUT on linear RAW to XYZ, report CIEDE2000) is straightforward; **per-model** is realistic (units of the same model vary little [U]); per-unit calibration is not worth it. Caveat: ProRAW already contains Apple's tags and fusion/local processing, so the profile benefit is clearest on **Bayer RAW** (12 MP) and for the *live* look.
- **WB / adaptation**: use Bradford or CAT16 in XYZ (or LMS) with the camera's matrices interpolated by CCT, instead of `CITemperatureAndTint`. Bradford is what LCMS/ICC/DNG use; CAT16 is the CAM16 choice and Oklab's constants were fit from CAM16 data. [F] Ottosson/Lilley notes. Neither is a visible win over the other for typical WB; the win is doing it at all in a calibrated space [U].
- **Perceptual editing**: Oklab/OKLCH are cheap (two matrices + cube root) and good for hue-uniform saturation/chroma edits and gamut clipping; Ottosson's gamut-clipping article gives the algorithms. JzAzBz is better for HDR but heavier and less supported. [V/F] bottosson.github.io; W3C slides.
- **Tone mapping**: Apple's default is a local-tone-mapped, highly processed look; AgX/sigmoid/filmic are global, hue-preserving-ish scene→display transforms. Choosing and exposing one is a real, defensible difference.
- **HDR**: ISO 21496-1 gain map output (SDR base + gain map) via Core Image/ImageIO [V]; HDR preview via `CAMetalLayer` with `wantsExtendedDynamicRangeContent` and `extendedLinearDisplayP3` pixel format (RGBA16F) [U, standard practice, verify against current docs]. Headroom Adaptive Gain Curve (ST 2094-50) metadata also appears in ColorSync docs. [V]
- **Soft proofing/export**: ICC embed for sRGB/P3/Rec.2020; gamut warning in Oklab; CMYK/print soft proof via `CGColorSpace` ICC profiles is feasible on iOS. [U]

### 2.4 Film as a physical model

- **Published, usable physics**: Kodak datasheets (spectral sensitivity, spectral dye density, sensitometric curves, e.g. Portra 400 e4050, Vision3, 2383/2302/2393 print stocks). Open-source **spektrafilm** (Andrea Volpato) models exposure of three layers, development with DIR couplers and inter-layer inhibition, enlarger with dichroic filters, print paper, scanning, halation, stochastic grain; data from datasheets (CMY diffuse densities often generic); **GPLv3 code, CC BY-SA 4.0 profiles, restrictive LUT licence**; **~10 s for 6 MP on a laptop in Python, "very slow" at full res**; a Vulkan port in vkdt is reportedly very fast. darktable has a **spektrafilm** module (scene-referred in, display-referred out; stocks incl. Portra, Ektar, Vision3, Gold 200, UltraMax 400, Double-X; prints 2302/2383/2393). [V] github.com/andreavolpato/spektrafilm; darktable manual. Filmbox/Dehancer: vendor FAQs say grain/halation/gate weave modelled from scans of test patterns, colour from a 250D→2383 print characterisation: "not pure empiricism"; accuracy unverified. [F]
- **Model structure that works in real time**: (a) exposure in linear scene light; (b) spectral → three-layer "exposure" via a camera-RGB to film-layer 3x3 (spectral upsampling bypassed) ; (c) per-layer characteristic curve (toe/straight/shoulder) = three 1D LUTs; (d) layer cross-talk/couplers = 3x3 plus local chroma gain; (e) print stock = second set of curves + matrix; (f) pre-bake a **3D LUT per stock** from the full spectral model on the Mac/Python side, and ship LUT + a few parameters (exposure offset, push/pull) — LUT chain in half-float is trivially real-time. Exposure dependence (over/under) needs a LUT family or an analytic (b-d) front-end with only (e-f) baked. Full spectral per-pixel simulation on device in the viewfinder is **not** necessary and probably not feasible at 60 fps at 48 MP; it is feasible at preview resolution for stills.
- **Halation**: physically a red-weighted (anti-halation layer fails mostly in R, some G) large-radius scatter of highlights *in linear light, before the print curve*, with a stock-specific radius that is a fraction of the frame, not fixed pixels. Cheap real-time with a downsampled Gaussian pyramid. Current `CIBloom` is none of those things.
- **Grain**: per-layer (3 independent noise fields, different RMS and size), signal-dependent (amplitude peaks in mid-densities), **specified in physical frame size** (so 12 MP and 48 MP match). Procedural noise in Metal is cheap; the credible step beyond a noise overlay is density-domain, per-layer grain.
- **Measurable vs marketing**: "authentic" is defensible only if each stock can be shown to track a measured curve/patch set; claiming a specific Kodak/Fuji stock without measured data (and ignoring trademarks) is marketing. Honest wording: "modelled from published datasheet curves; validated against X".

### 2.5 Editing architecture

- **Sidecar edit graph**: JSON of ordered nodes + versions; store in-app plus `PHAdjustmentData` (formatIdentifier, formatVersion) when saving edits back to Photos. Photos keeps only **one** adjustment record per asset and the original; other apps can resume only if they understand your format; Apple states there is no public API to decode other adjustments. [V] Apple docs; WWDC26 8018 ("Adjustment plist: no API to decode it").
- **Viewfinder = editor**: one render graph (Metal compute or CI custom kernels), parameterised by: source (live frame / RAW / ProRAW), look, WB, tone mapper, output. The live path must accept 8/10-bit camera video (it is already display-referred; **inverse-transform it approximately** or run the look on a "preview-grade" approximation) while stills develop from RAW with the exact same downstream nodes. Be explicit that the live preview is *close*, the still is *exact*.
- **Proxy rendering and tiled export**: render preview at screen scale (`CIRAWFilter.scaleFactor`) with a cached `CIContext` per view; export at full res with `cacheIntermediates=false`, raised `memoryLimit`, 512 px tiles for custom nodes. [V] WWDC26 305. 48 MP half-float RGBA is ~384 MB per full buffer; never hold more than one or two; tile the graph.
- **Performance budget (targets, [U])**: viewfinder < 8 ms GPU/frame at 60 fps, still develop (preview) < 100 ms, 48 MP export < 3-5 s on A19-class.

---

## 3. Who already does what (iOS, per sources)

| Capability | Existing apps | Status |
|---|---|---|
| Single-frame minimal-processing RAW | Halide Process Zero (2024), single exposure, 12 MP, DNG + HEIC/JPEG | Shipped [V/F] |
| Multi-frame raw merge, 32 frames, super-res, linear DNG, SDR+gain-map JPEG | Adobe Project Indigo | Shipped, free [V] |
| ProRAW capture and develop | Apple Camera, Lightroom, Halide, many | Table stakes |
| Film emulation with grain/halation | Dehancer (iOS app, 86 presets, Lab grain/bloom/halation), Film(ish) (claims RAW, gain-map HDR, scatter/halation), Film Lab 35 ("physically-informed", 1,500 scans), Licht, mood.camera (uses gain map to find highlights for halation) | Shipped; "physical" claims unverifiable [F] |
| Spectral film model with DIR couplers | spektrafilm / darktable (desktop, slow) | Open source, **not on iOS** [V] |
| ColorChecker camera profiling | Adobe DNG Profile Editor, X-Rite (desktop) | **No iOS app found** [U] |
| HDR gain-map output | Lightroom, Indigo, Film(ish), Apple | Shipped |
| Re-develop later via sidecar | Lightroom (cloud catalogue), Darkroom etc. | Partially; film-model re-develop from RAW [U] unclaimed |

---

## 4. Ranked differentiators

1. **One scene-referred graph: viewfinder = editor = export.** What: the picture you frame, the edit you tweak and the file you save all run through the same maths. Why better: no surprises; look is exact and re-editable. Who: nobody found end-to-end on iOS [U]. Effort: L. Risk: live camera video is not linear; preview is approximate and you must say so; large engineering surface (replace CI chain with Metal/CI custom kernels).
2. **Per-model colorimetric profile with a published accuracy report.** What: each iPhone model is measured against a colour chart and the app shows its ΔE. Why better: "colour accuracy" becomes a number. Who: desktop only (Adobe DNG Profile Editor, X-Rite); no iOS app found [U]. Effort: M-L (chart shots per model, fitting, validation harness). Risk: ProRAW already embeds Apple's processing, so gains mostly on Bayer RAW; lens/ISP variance; need many devices.
3. **Re-develop any shot with any look later, from RAW.** What: tap an old frame and change the film, the white balance or the tone curve without quality loss. Why better: the look is never baked. Who: Lightroom-style catalogues; film-model re-develop unclaimed [U]. Effort: M-L. Risk: Photos keeps one `PHAdjustmentData` per asset and offers no decode API for others; need your own store plus DNG retention.
4. **Physical film model (negative, print stock, layer cross-talk).** What: simulate how light hits film layers and how it is developed and printed instead of applying a colour filter. Why better: colours roll off and shift with exposure as film does. Who: spektrafilm/darktable (desktop); iOS apps claim "physical" without evidence [F]. Effort: XL. Risk: data from datasheets (generic dye densities), GPL/CC BY-SA licensing, trademark/name use, hard to validate; bake to LUT chain for speed.
5. **Hue-preserving scene-referred tone mapping and gamut mapping.** What: a cleaner way to squeeze bright scenes into a screen without muddy skies or neon colours. Why better: avoids Apple's heavy local tone map look. Who: darktable (AgX/sigmoid), Lightroom; not on iOS camera apps [U]. Effort: M. Risk: taste, not measurability; two tone mappers must never stack.
6. **HDR-native film looks.** What: film looks that keep real highlight brightness on HDR screens, saved with a standard gain map. Why better: halation and highlight roll-off look right on iPhone displays. Who: Film(ish) claims HDR/gain maps; Indigo and Apple output gain maps [F]. Effort: M. Risk: EDR preview complexity, gain maps lost on JPEG transcode or social upload.
7. **Physically based halation and resolution-aware, per-layer grain.** What: red-tinted glow around highlights and grain that looks the same at any export size. Why better: today's bloom and noise overlay are the telltale "filter" look. Who: Dehancer, Filmbox (desktop), Film Lab 35 claims [F]. Effort: M. Risk: partly claimed; needs real references to avoid just "nicer bloom".
8. **Exposure-faithful rendering.** What: the film look responds to how much light you gave it (overexpose and highlights roll off like film). Why better: it behaves like loading film, not applying a preset. Who: unclaimed [U]. Effort: M. Risk: needs trustworthy exposure metadata (ISO/shutter/aperture, plus 18 Pro variable aperture, API unconfirmed) and `.speed` capture.
9. **Calibrated white balance (real Kelvin and tint, proper adaptation).** What: white balance that matches the number on the dial. Why better: neutral greys stay neutral. Who: Lightroom/Halide RAW editors; unclaimed in a live film viewfinder [U]. Effort: S-M. Risk: little visible win vs good existing RAW WB.
10. **Multi-frame Bayer RAW merge (Indigo-style).** What: stack several raw shots to cut noise and add detail. Why better: cleaner shadows without AI sharpening. Who: **Adobe Project Indigo (free)** [V]. Effort: XL. Risk: 12 MP binned Bayer cap, latency, memory, Adobe already there; not a differentiator, only parity.
11. **Soft proof and export profiles.** What: preview how a photo will look in print, sRGB or P3 and warn about colours that will not survive. Why better: what you see is what you publish. Who: Lightroom desktop; rare on iOS [U]. Effort: M. Risk: niche audience.
12. **Full-resolution 48 MP develop with ML-free option and tiled export.** What: develop ProRAW/Bayer RAW at full size, with a choice between Apple's AI RAW 9 and a classic non-ML decode. Why better: honest "no AI" mode and sharper exports. Who: parity with Lightroom, Darkroom for quality; "no-AI mode" echoes Halide Process Zero [F]. Effort: M-L. Risk: custom demosaic (RCD/AMaZE-class) will not beat RAW 9 on noise; mostly a positioning choice.

### Marketing vs measurable
- "Authentic", "no other app has" and "high-level colour accuracy" are not measurable. Measurable: ΔE2000 on a chart per model/look, tone-curve match to datasheet D-log-E, grain RMS vs scale, round-trip bit-exactness of viewfinder vs export, export gamut coverage. Publish those and drop the superlatives.
- "No AI" is incompatible with CIRAWFilter RAW 9 [V]. Adobe's "natural look" and "real, not hallucinated detail" claims are vendor claims [V/F].
- Film stock names are trademarks; "emulating Kodak Portra" needs wording care.

### Biggest feasibility constraints
1. Third parties cannot get native 48 MP Bayer RAW; 48 MP means ProRAW (already fused). [V]
2. Live camera video is never scene-linear. [V]
3. Manual exposure requires `.speed`; Fusion overrides otherwise. [V]
4. One `PHAdjustmentData` per asset, no cross-app decoding API. [V]
5. iOS 27 variable-aperture third-party API unconfirmed. [V for absence of evidence]

---

## 5. Sources

- Adobe Project Indigo (Levoy, Kainz): https://research.adobe.com/articles/indigo/indigo.html ; FAQ https://helpx.adobe.com/project-indigo/get-started/faq.html
- Halide Process Zero (press): https://techcrunch.com/2024/08/14/camera-app-halides-latest-update-adds-an-option-for-zero-ai-image-processing ; https://www.macstories.net/news/manual-camera-app-halide-introduces-process-zero-a-new-unprocessed-image-capture-mode/ (Lux post cited there: lux.camera/introducing-process-zero-for-iphone/, not fetched)
- WWDC26 session 305, Enhance RAW processing with Core Image (RAW 9): https://developer.apple.com/videos/play/wwdc2026/305/
- WWDC26 session 8018, Camera and Photo technologies lab: https://developer.apple.com/videos/play/wwdc2026/8018/
- Apple forums: Quad Bayer RAW https://developer.apple.com/forums/thread/853978 ; ProRAW radiometry https://developer.apple.com/forums/thread/825883 ; variable aperture https://developer.apple.com/forums/thread/845196 ; CIRAWFilter linearSpaceFilter https://developer.apple.com/forums/thread/746573 ; bracketing https://developer.apple.com/forums/thread/729766 ; gain map transcode https://developer.apple.com/forums/thread/791283
- Apple docs: CIRAWFilter https://developer.apple.com/documentation/coreimage/cirawfilter ; AVCapturePhotoBracketSettings https://developer.apple.com/documentation/avfoundation/avcapturephotobracketsettings ; constant colour https://developer.apple.com/documentation/avfoundation/avcapturephotooutput/isconstantcolorenabled ; Camera Control https://developer.apple.com/tutorials/data/documentation/avfoundation/enhancing-your-app-experience-with-the-camera-control.md ; PHAdjustmentData https://developer.apple.com/documentation/photos/phadjustmentdata ; PHContentEditingOutput https://developer.apple.com/documentation/photos/phcontenteditingoutput ; headroom adaptive gain curve https://developer.apple.com/documentation/colorsync/headroom-adaptive-gain-curve ; WWDC25 253 https://developer.apple.com/videos/play/wwdc2025/253/
- Final Cut Camera variable aperture (iPhone 18 Pro): https://www.apple.com/newsroom/2026/09/final-cut-camera-now-supports-variable-aperture-on-iphone-18-pro/
- spektrafilm: https://github.com/andreavolpato/spektrafilm ; darktable module https://docs.darktable.org/usermanual/development/en/module-reference/processing-modules/spektrafilm/
- darktable sigmoid/AgX/colour pipeline: https://docs.darktable.org/usermanual/development/en/module-reference/processing-modules/agx/ ; https://docs.darktable.org/usermanual/development/en/special-topics/color-pipeline/overview/
- Filmbox technical FAQ: https://videovillage.com/filmbox/technical_faq ; Dehancer https://dehancer.com/profiles/film/kodak-vision3-250d
- iOS film apps (App Store listings): Film Lab 35 https://apps.apple.com/app/id6762418907 ; Dehancer https://apps.apple.com/app/id6443648413 ; Licht https://apps.apple.com/app/id6759532359 ; mood.camera https://apps.apple.com/lk/app/mood-camera/id6472954208
- Colour science: Ottosson gamut clipping https://bottosson.github.io/posts/gamutclipping ; W3C Lilley Oklab slides https://www.w3.org/Graphics/Color/Workshop/slides/lilley/lilley.html ; Adobe DNG https://www.adobe.com/in/products/dng/ ; X-Rite dual-illuminant https://xrite.com/service-support/dualilluminant_dng_profiles_and_lighting_conditions

Not researched this session (background knowledge only, marked [U]): ACES/OpenColorIO specifics, JzAzBz, CAT16 vs Bradford quality comparison, Core Image default working format, CAMetalLayer EDR configuration details, 10-bit HEIF capture, A-series performance numbers.
