# Latitude 2: film simulation as physics, from the sensor data

Date: 2026-12-11. Builds on `docs/research/2026-11-29-colour-pipeline-feasibility.md` and corrects it where needed (section 0.2).
Scope: iPhone 18 Pro Max class hardware, iOS 26/27, Swift, AVFoundation, Core Image, Metal.

Legend: **[V]** read in a source fetched for this study (URL in section 8); **[P]** verified in the earlier study, not re-fetched; **[C]** read in this repository's code; **[U]** not verified: background knowledge, an estimate or an inference. Every number marked [U] must be measured before anything is promised on it.

The owner's requirement, restated: the film look must come from a model of film acting on scene light taken from the sensor data, not from a grade, LUT or overlay applied to a finished picture.

---

## 0. Where we are today

### 0.1 What the current Latitude 2 pipeline does [C]

**Capture** (`Latitude2/App/Camera/CameraFeed.swift`, `Latitude2/App/Capture/StillCamera.swift`, `CaptureModel.swift`)

- Session preset `.photo` (`CameraFeed.swift:357`). Viewfinder frames come from `AVCaptureVideoDataOutput` as `kCVPixelFormatType_32BGRA` (line 343): 8-bit, display-encoded, already tone-mapped by Apple's ISP. Colour is sRGB or Display P3 by `device.activeColorSpace` (line 507).
- Stills come from `AVCapturePhotoOutput`. `StillPlan.plan` picks: Bayer RAW (12 MP, sensor field only, `photoQualityPrioritization = .speed`, so a single un-fused frame), or Apple ProRAW (the only 48 MP RAW, `.quality`), or the processed HEIF/JPEG as a fallback. The default format is RAW (`Preferences.format`), default size 12 MP, so **the default shot is already a single-frame Bayer DNG**.
- `CaptureModel.fire()` stores the negative first, then develops a HEIF in the background. It also compares the viewfinder snapshot with a 32-pixel develop of the still and keeps the mean ΔE2000 (`lastMatch`, `MatchFigure.swift`). That figure is the right instrument for "preview equals capture" later.

**RAW to linear** (`Packages/LatitudeKit/Sources/LatitudeKit/RawDecoder.swift`)

- `CIRAWFilter` with the camera look off: `baselineExposure = 0`, `shadowBias = 0`, `boostAmount = 0`, `localToneMapAmount = 0`, `isGamutMappingEnabled = false`, `extendedDynamicRangeAmount = 1`. Output is rendered to an `rgba16Float` texture in **extended linear Display P3**, working format `RGBAh`.
- `f.exposure = 0.7` is a measured fudge ("measured on one iPhone 12 MP RAW") to line the RAW up with the viewfinder. It is not an absolute exposure calibration.
- White balance: Core Image neutralises at the as-shot white; the decoder reports `neutralChromaticity`/`neutralTemperature`, and `WhiteBalance.swift` then applies a Bradford adaptation away from it (stage 3).
- So the "linear" data is: demosaiced, denoised and (by default) lens-corrected by Apple's decoder, white-balanced, and converted by the DNG colour matrices to P3. It is not camera-native RGB.

**Live frames to "linear"** (`FrameLineariser.swift`, `Shaders/Linearise.metal`)

- Undoes the sRGB curve, converts to P3, then inverts **the app's own** display S-curve (not Apple's real tone curve, which is local and unknown). The result is a pseudo-linear picture with mid grey near 0.18 and nothing above the display white. It is good enough for a grade; it is not scene light.

**Film** (`Film.swift`, `Shaders/Develop.metal`, `RenderGraph.swift`)

- `FilmStock` is 21 invented stocks (Neutral 200, Petal 160, ... Snap Cream), each a set of **artistic numbers**: `gains` (RGB multipliers), `contrast`, `saturation`, `shadowTint`, `highlightTint`, `fade`, `mono`, `grain`, `halation`, `shoulder` (always 8).
- In `Develop.metal`: stage 4b multiplies linear P3 by `gains` and applies one power curve about mid grey (`pivot * pow(rgb / pivot, contrast)`), the same for all three channels; then saturation about luminance; editor tools; then stage 6, a log-logistic display curve `x^c / (x^c + k)` with c = 1.5; then the "print stage" is two tints and a fade **on display values**; then stage 7 adds value-noise grain **to the encoded display values**, weighted towards mid tones.
- `halation` is stored and never drawn (the comment at stage 4b says halation and a real print stage "belong here too, when they come").
- What is already right: scene-linear half-float working space; one render graph for viewfinder, editor and export; grain placed in full-frame coordinates with a per-photograph seed, so tiles and scaled previews agree; tiled 48 MP export (`Exporter.swift`, 1024-pixel tiles, memory-mapped 16-bit raster); blur kernels that are tile-exact (`Spatial.metal`: `spatialBlur`, `spatialBox`).

**Verdict.** The plumbing is scene-referred, but the film stage is a colour grade in RGB: no spectral sensitivities, no per-layer characteristic curves, no densities, no dyes, no print. Grain is an overlay in display space (resolution-aware, but not physical). This is exactly the thing the owner wants replaced. The plumbing can stay.

### 0.2 Corrections to the 2026-11-29 study

1. **Its section 1 describes the old LatitudeCam app** (`CITemperatureAndTint`, `CIBloom`, 8-bit JPEG). None of that is true of Latitude 2 (0.1 above).
2. **"Spectral upsampling bypassed by a 3×3"** undersells the 3×3 and oversells the bypass. With a *linear* upsampling basis (Mallett and Yuksel) the map from RGB to film-layer exposure **is exactly** a 3×3 (section 3.2). With a non-linear one (Jakob and Hanika) it is a smooth function of chromaticity only, which is a small 2D table. Neither is a bypass.
3. **"Pre-bake a 3D LUT per stock"** is wrong as an architecture. One RGB-to-RGB table cannot hold halation, layer diffusion or grain, which act *between* the stages and across pixels, and it freezes exposure. The model must stay factored: expose → (spatial) → develop → (grain) → print → view.
4. **"Full spectral per-pixel simulation on device ... probably not feasible"**: true for 60 fps at 48 MP, false for capture. About 41 wavelength bands per pixel is a few hundred multiply-adds; in Metal that is well under a second of GPU time per 48 MP frame [U]. spektrafilm is slow because it is Python ("roughly 10 seconds to process 6 MP" [V]), not because the physics is heavy.
5. **Grain "peaks in mid-densities"** is a statement about the *print*. In the negative, granularity rises with density (σ_D ∝ √D, section 2.6). The mid-tone peak appears because the print curve is steepest there. Model the negative and the print, and the peak comes out by itself.
6. **ProRAW local tone mapping is not baked into the pixels**: it is stored as DNG 1.6 `ProfileGainTableMap` metadata, "the recipe and not the cake" [V, WWDC21 10160]. What *is* baked: demosaic, multi-frame fusion, noise reduction and sharpening.

---

## 1. What the iPhone gives us

### 1.1 Stills

| Source | What it is | Already baked | Use for film physics |
|---|---|---|---|
| **Bayer RAW DNG** | One exposure of the sensor mosaic, binned to 12 MP on Quad Bayer sensors; third parties cannot get native 48 MP Bayer [P]. Sensor field only (no zoom), `.speed` priority [C]. | Black level, binning, defect correction, possibly some sensor-level NR [U]. Lens shading is an opcode, applied by the decoder. | **Best.** Radiometrically honest: values are proportional to light, noise is real photon and read noise, manual ISO and shutter are honoured [P]. |
| **Apple ProRAW** | Linear DNG, 12-bit through a `LinearizationTable`, "scene-referred and linearizable", up to 14 stops claimed [V, WWDC21]. Only route to 48 MP [P]. | Demosaic, multi-frame fusion, NR, sharpening. Local tone map and semantic masks (people, skin, sky) are **metadata**, not pixels [V]. | Usable. Colour is fine. Noise and micro-contrast are Apple's, not the sensor's, and not exposure-proportional across the fusion [P]. Grain statistics and adjacency effects are therefore applied to a pre-sharpened picture: say so. |
| Processed HEIF/JPEG | Finished, tone-mapped, display-referred. | Everything. | **Not acceptable** for the physical path. Fallback only, labelled. |

**CIRAWFilter controls that matter** (all already used in `RawDecoder.open`): `baselineExposure`, `shadowBias`, `boostAmount`, `localToneMapAmount`, `isGamutMappingEnabled`, `extendedDynamicRangeAmount`, `exposure`, `scaleFactor`, `isLensCorrectionEnabled`, `decoderVersion`, plus `neutralChromaticity`, `neutralTemperature`, `neutralTint`. With the first five at zero/false the output is linear and scene-referred [P]. iOS 27's "RAW 9" decoder is an ML demosaic and denoise [P]; the code already has a `classicDecoder` option.

**Two things the physical model needs that the decoder does not hand over today:**

1. **Un-white-balanced (or fixed-white) colour.** Film does not white-balance. A daylight film sees a tungsten scene as orange; a lab or a filter corrects it. Decode with `neutralTemperature` fixed at the film's balance (about 5500 K for daylight stocks, 3200 K for tungsten stocks) and tint 0 instead of the as-shot white. The scene's real illuminant then reaches the film model as a colour cast, as it would reach film. The app's "auto white balance" becomes a physical correction: a filter on the lens (a diagonal gain on layer exposures before the film) or filtration in printing (section 2.5).
2. **Camera-native RGB and the DNG matrices.** `ColorMatrix1/2`, `ForwardMatrix1/2`, `CalibrationIlluminant1/2`, `AsShotNeutral`, `BaselineExposure` are readable through ImageIO (`kCGImagePropertyDNGDictionary`) [U: confirm each key on an 18 Pro Max DNG]. With them, P3 from `CIRAWFilter` can be taken back to camera RGB when a camera-native fit is wanted (section 3.3). Default path: treat the decoder's output as the camera's best colorimetric estimate and go on from there.

**Absolute exposure.** Film response depends on how much light the film got, not on a normalised picture. The shot's ISO, shutter and aperture are in EXIF, and `BaselineExposure` in the DNG. The model needs one calibrated constant per camera module: the linear RAW value of a metered 18% grey. The current `f.exposure = 0.7` is that constant's stand-in, measured once on one phone. It has to be measured properly (phase 0). The 18 Pro's variable aperture (f/1.48 to f/4.0 [P]) must be in the metadata for this to hold; whether third-party apps can read or set it is still unconfirmed [P].

**Bit depth, range, noise.** Bayer DNG is a 12 to 14-bit linear container [U]. A single frame holds roughly 11 to 12 stops above the read-noise floor at base ISO [U]; clipping is hard, about 2.5 to 3.5 stops above a metered mid grey [U]. Colour negative film keeps separating tones 5 to 6 stops above mid grey. **The sensor clips before the film's shoulder would.** That is the main physical limit of the whole idea (section 6). Photon noise in the RAW is not film grain and must not be mistaken for it: denoise lightly before the film stage, then let the grain model supply the noise.

### 1.2 Live preview

- There is **no linear or RAW preview stream** for third parties [P]. The video data output delivers ISP-processed frames.
- Today: 8-bit BGRA, sRGB or P3 [C]. Tone-mapped, clipped at display white, 256 levels.
- Better, available now: **10-bit 4:2:0 video range** (`kCVPixelFormatType_420YpCbCr10BiPlanarVideoRange`, 'x420') with `activeColorSpace = .HLG_BT2020`. HLG has a published inverse, more highlight headroom than sRGB, and four times the code values. Still ISP-processed and locally tone-mapped [U on how much].
- Best candidate: **Apple Log** (`AVCaptureColorSpace.appleLog`, iOS 17+, BT.2020 primaries with "an Apple-defined Log curve" [V]; Apple Log 2 arrived with iPhone 17 Pro [V, vendor note]). The decode to linear scene reflectance is published (Apple Log Profile White Paper, 2023; implemented in `colour-science` and in the Academy's ACES IDT [V]):

  ```
  P_t = σ (R_t − R_0)²
  R = 2^((P − δ)/γ) − β          for P ≥ P_t
  R = sqrt(P/σ) + R_0            for 0 ≤ P < P_t
  R_0 = −0.05641088  R_t = 0.01  σ = 47.28711236  β = 0.00964052  γ = 0.08550479  δ = 0.69336945
  ```

  Apple Log formats deliver 10-bit 4:2:2 ('x422' family); TN3121 lists the 10-bit 4:2:2 bi-planar formats for `AVCaptureVideoDataOutput` [V]. Developers set `automaticallyConfiguresCaptureDeviceForWideColor = false` and pick a device format whose `supportedColorSpaces` contains `.appleLog` [V, forums].
- **Open question, must be tested on the device (phase 0):** Apple Log formats are video formats. The app runs the `.photo` preset so that `AVCapturePhotoOutput` offers Bayer RAW, ProRAW and 48 MP. Whether any format offers Apple Log *and* RAW photo capture at full dimensions is **not documented and not verified here** [U]. If none does, the choice is HLG 10-bit preview (keeps RAW stills) or a format switch at the shutter (slow, rejects itself). Assume HLG until the test says otherwise.
- Whatever the source, the live frame is the ISP's picture, with its noise reduction, sharpening and some tone mapping. **The viewfinder can run the same film model, but on worse input.** The still is the truth; the preview is an honest estimate. The ΔE figure already computed per shot should be shown in a debug overlay and tracked.

---

## 2. Physics of film

### 2.1 Structure

A colour negative film is a stack on a clear base. From the lens side: blue-sensitive layers (form **yellow** dye), a yellow filter layer (stops blue reaching the layers below, which are also natively blue-sensitive), green-sensitive layers (form **magenta** dye), red-sensitive layers (form **cyan** dye), an anti-halation layer, the base (0.10 mm ESTAR for the current 135 and 120 stock in the datasheet read here [V, E-4050]). Each colour record is usually two or three sub-layers of different speed (fast, coarse grains on top; slow, fine grains below), which is what gives the long straight line and the grain-versus-density behaviour.

### 2.2 Exposure: spectral sensitivity

For layer k ∈ {R, G, B} with spectral sensitivity S_k(λ), scene spectral irradiance on the film E(λ) and time t:

```
H_k = t ∫ E(λ) S_k(λ) dλ                                  (1)
```

Datasheets plot log sensitivity, where sensitivity is the reciprocal of the exposure (erg/cm²) that gives a stated density above minimum [U on the criterion per sheet; it is printed on each graph]. The curves are **not** camera-like: they are narrower, peak near 450, 550 and 650 nm, overlap little, and the red record peaks at longer wavelengths than any camera's red [U, typical]. No 3×3 from camera RGB or XYZ reproduces them exactly. That mismatch is a large part of why film renders some colours (foliage, skin, certain blues and purples) differently, and it is why a spectral step is worth having.

Anchoring (1) to the picture: ISO speed for colour negative is defined from the exposure that gives a small density above minimum (ISO 5800: S = √2 / H_m [U]); a metered mid grey lands roughly 0.7 to 0.9 log H above that speed point [U]. In practice: scale each layer so that an 18% grey under the film's reference illuminant, exposed at box speed, lands at the datasheet's stated mid-scale point, where the three Status M curves give the film's normal grey densities. Over- and under-exposure, and push and pull, are then shifts along log H.

### 2.3 Development: characteristic curves, interimage effects, masking

**Characteristic (H&D) curve** per layer: density against log₁₀ H, with a toe, a straight line of slope γ (about 0.55 to 0.65 for colour negative, about 3 for print film, about −1.6 to −2 for reversal [U, typical]) and a shoulder:

```
D_k = f_k(log10 H_k)                                      (2)
```

The datasheet curves are **integral** densities of a **neutral** exposure read through Status M filters (ISO 5-3). The Portra sheet says so in words: negatives are checked with "the red filter for Status M densitometry" [V]. Each Status M reading contains the wanted dye, the unwanted absorptions of the other two dyes, the base and the mask. To get the amount of each dye, c = (c_C, c_M, c_Y), unmix:

```
D_M,j(log H) = Dmin_j + Σ_k A_jk · c_k(log H)             (3)
A_jk = −log10( ∫ Π_j(λ) 10^(−d_k(λ)) dλ / ∫ Π_j(λ) dλ )   for unit dye k
```

Π_j is the Status M response, d_k(λ) the dye's spectral density from the datasheet. Solve the 3×3 at each log H. The pixls author of spektrafilm reports the same necessity and that after unmixing "data are often not self-consistent", Kodak better than Fujifilm [V].

**Interimage (interlayer) effects and DIR couplers.** Development in one layer releases inhibitor (from DIR couplers, and iodide/bromide) that slows development nearby, in the same layer and in the neighbours. The Portra sheet lists "Proprietary DIR Couplers ... Optimized sharpness, distinct edges" [V]. Two consequences:
- *Colour*: a saturated red exposes mostly the red record; with little development in the green and blue records, the red record is inhibited less than in a grey of the same red exposure, so it develops more. Saturation goes up. Neutrals are unchanged by construction.
- *Sharpness*: inhibitor diffuses tens of micrometres, so an edge gets a dark and a light fringe in density (adjacency, Eberhard and Mackie effects). This is why datasheet MTF curves rise above 100% at low frequencies.

A workable model (the form spektrafilm uses, in my notation):

```
c0_k   = f*_k(log10 H_k)                                   pre-inhibition development
I_k(x) = Σ_m M_km · (G_σ ⊛ c0_m)(x)                        inhibitor reaching layer k, G_σ Gaussian, σ ≈ 10–30 µm [U]
c_k    = f*_k(log10 H_k − I_k + Ī_k)                       (4)
```

M is a 3×3 of inhibition strengths (off-diagonal terms give colour correction, diagonal terms give edge effect); Ī_k is the inhibition a neutral exposure at the same level would give, subtracted so that **neutral, uniform exposures reproduce the datasheet curves exactly**. M is not published; it is fitted (section 3.4). spektrafilm's author found off-diagonal weights of roughly 0.8 to 1.2 in his own units reasonable [V].

**Masking couplers (the orange mask).** The magenta and cyan dyes have unwanted blue and green absorption. The film carries *coloured* couplers (yellow where magenta will form, pinkish where cyan will form). Where image dye forms, the coloured coupler is used up, so the mask's absorption falls as the dye's unwanted absorption rises; the sum stays constant across the picture and prints out as a uniform cast that the lab filters away. In the model this is a negative lobe on the dye spectra plus a constant base:

```
D_neg(λ, x) = D_base+mask(λ) + Σ_k c_k(x) · [ d_k(λ) − μ_k m_k(λ) ]       (5)
T_neg(λ, x) = 10^(−D_neg(λ, x))
```

The datasheet gives D_base+mask as the "minimum density" spectral curve and the dyes plus mid-scale neutral [V for the presence of the curves in E-4050]. Slide film has no mask, since it is looked at directly.

### 2.4 Printing a negative

A negative is an intermediate. Its colour only exists after printing on paper (RA-4) or print film (for cinema, e.g. the 2383 stock, process ECP-2E, 120 µm ESTAR base [V]). The print material's three layers see the negative through their own spectral sensitivities S^p_k:

```
H^p_k(x) = t_p ∫ L_enl(λ) · F_Y(λ)^y · F_M(λ)^m · T_neg(λ, x) · S^p_k(λ) dλ      (6)
PD_k     = −log10( H^p_k / H^p_k[no film] )                printing density
D^p_k    = f^p_k(log10 H^p_k)       then print dyes, as (3)–(5) without a mask
```

L_enl is the lamp, F_Y and F_M the yellow and magenta filtration (the lab's colour balance), t_p the print exposure (the lab's density). **Printing density is what the print material "sees"; Status M was designed to approximate it for still films**, and Academy Printing Density (SMPTE ST 2065-2, encoded as ADX in ST 2065-3) is the motion-picture equivalent [V for the standards' scope]. This is the physical reason a "film look" lives in two curves multiplied (γ_neg × γ_print ≈ 1.5 to 1.8 overall [U]) with a colour mix in between, and why editing a positive picture with one curve never quite gets there.

What the user's controls become: **white balance = filtration (y, m) or a lens filter; exposure in the editor = print exposure t_p; exposure at the shutter = negative exposure H.** They do different things, as on film: over-exposing the negative and printing down gives denser, finer-grained shadows and a different colour than exposing normally.

### 2.5 Viewing

The print (or slide) is then seen under a light:

```
XYZ(x) = k ∫ L_view(λ) · T_print(λ, x) · [x̄, ȳ, z̄](λ) dλ                          (7)
```

(reflection density for paper, with a small flare term; projection for print film and slides). Normalise k so the medium's clear/white under L_view is the display's white, adapt to D65 (Bradford, already in `WhiteBalance.swift`), convert to Display P3. Nothing after (7) is a "look": it is colour management.

**Slide (E-6) film** skips section 2.4: one material, reversal curves of high negative slope, D-max above 3.5 [U], no mask, viewed by projection or on a light table. Less latitude, more saturation, and what you shot is what you get: exposure errors are not rescued in printing. On an HDR display, a slide maps naturally to EDR headroom: clear film is the brightest thing there is.

Slides and projected prints are made for dark or dim surrounds and carry extra contrast for it (Bartleson and Breneman [U]). Shown on a phone in a bright room they look contrasty. A surround compensation is legitimate colour science, not a grade; it should be one named, optional step.

### 2.6 Grain

Density is made of discrete developed grains (silver in black and white; in colour film each developed grain leaves a dye cloud and the silver is bleached out).

- **Counting.** In a small area A with N grains, each developing with probability p(H), the developed count is Binomial(N, p). With mean projected grain area ā, Nutting's relation gives D ≈ 0.434 · n · ā (n developed grains per unit area).
- **Granularity.** The fluctuation of density measured through an aperture of area A obeys Selwyn's law, σ_D · √A = G, constant for apertures much larger than a grain. From the counting model (Siedentopf):

  ```
  σ_D² = 0.434 · ā · (1 + cv²) · D / A                                   (8)
  ```

  cv is the coefficient of variation of grain area (sizes are roughly log-normal). So **σ_D grows as √D**: denser parts of a negative are grainier in density terms, and faster films (larger ā) are grainier.
- **Published numbers.** Diffuse RMS granularity is σ_D × 1000 read with a 48 µm aperture at a stated density (usually 1.0 above minimum) [U on aperture per sheet; it is printed there]. The 2383 sheet gives a granularity-versus-density curve ("multiply by 1000 for the rms value") [V]. Kodak's still films now publish **Print Grain Index** instead, a perceptual scale that "cannot be compared to rms granularity" (Portra 400: 37, 59, 89 for 4×6, 8×10 and 16×20 inch prints from 135; 25 is the visibility threshold; 4 units is one just-noticeable difference) [V]. PGI is usable as a *validation* target (it rises with magnification as it should) but not as a model input; ā must be set from older RMS data or from scans.
- **Worked number.** RMS granularity 10 at D = 1: A = π·24² = 1810 µm², so from (8) ā(1+cv²) = 10⁻⁴ × 1810 / 0.434 ≈ 0.42 µm², a grain or dye-cloud diameter of about 0.7 µm. Plausible.
- **Spatial structure.** The best published image-domain model is the inhomogeneous **Boolean model** of Newson, Delon, Galerne and Faraj: grains are disks (radii optionally log-normal) with centres from a Poisson process whose local intensity λ(x) is set so that the covered fraction equals the picture's grey level, 1 − exp(−λ · E[πr²]) = u(x); the result is filtered and sampled at any output resolution by Monte Carlo [V for the model; the formula is the standard Boolean-model coverage, U as their exact notation]. It is resolution-independent by construction and expensive.
- **Why grain is not noise added to a picture.** It is in the negative's density, per layer and per sub-layer, uncorrelated between layers (so it is chromatic), stronger with density, and it then goes *through the print curve*, which amplifies it most in the mid tones and compresses it in the print's highlights and shadows.

### 2.7 Halation, scatter (MTF), reciprocity

- **Halation.** Light that passes through the emulsion crosses the base, reflects at the back surface and re-exposes the emulsion from behind. Total internal reflection starts at θ_c = asin(1/n); for a base of thickness h the brightest return is a ring of radius r ≈ 2h·tan θ_c. With h = 0.10 mm [V] and n ≈ 1.5 to 1.65 [U], r ≈ 0.15 to 0.18 mm: **about 0.4 to 0.5% of a 36 mm frame width**. It mostly hits the red-sensitive layer (it is nearest the base, and blue has been absorbed on the way down), then green, barely blue. An anti-halation layer (or the rem-jet backing on camera cine stock) absorbs most of it; how much is left is a stock property. spektrafilm's example uses 3% red, 0.3% green, 0.1% blue with σ = 200 µm [V].

  ```
  H'_k = (1 − a_k) · H_k + a_k · (K_h ⊛ H_k)        a_R ≫ a_G ≫ a_B                 (9)
  ```

  K_h is a ring-weighted kernel in micrometres. It acts on **exposure, before the characteristic curve**, which is why real halation is strong around lights (huge linear exposure, compressed afterwards by the shoulder) and invisible elsewhere.
- **Scatter / MTF.** Light spreads sideways in the turbid emulsion before it is absorbed; each layer has an MTF (datasheets plot it [V]). As a point spread on exposure it is a blur of a few micrometres with a long tail, different per layer (the bottom, red layer is softest). Together with (4) it gives the film's characteristic sharpness: MTF above 1 around 10 to 20 cycles/mm, falling beyond.
- **Reciprocity failure.** H = E·t fails for very long or very short times; effective exposure follows Schwarzschild, H_eff ∝ E·t^p with p < 1 beyond about a second, differently per layer (hence colour shifts). The Portra 400 sheet: "No filter correction or exposure compensation is required ... for exposures from 1/10,000 second to 1 second" [V]. The phone's shutter range sits almost entirely inside that. **Model it only for a long-exposure mode; otherwise it is correctly a no-op.**

---

## 3. Candidate pipelines, ranked

### 3.1 The common skeleton

```
RAW → linear camera/P3 (fixed film white, no look)                     RawDecoder
    → scene spectrum estimate, or its effect                           (a) or (b)
    → layer exposures H_k (1), scaled by absolute exposure, lens filter
    → scatter + halation on H (9)                                      spatial, µm
    → development: curves + interimage (2)–(4) → dye amounts c_k       spatial, µm
    → grain on c_k, per sub-layer (8)                                  µm
    → negative transmittance (5)
    → print exposure (6) → print curves → print dyes        [negatives only]
    → viewing integral (7) → XYZ → adapt → Display P3 → encode
```

The candidates differ in how the spectral integrals are evaluated and where the numbers come from.

### 3.2 (a) Spectral model from published data: **rank 1, the reference and the capture path**

**Spectral estimate.** From decoder RGB (colorimetric, relative to the film's white) recover a plausible reflectance ρ(λ), multiply by an illuminant L(λ) (D55 for daylight stocks; the scene's cast is carried in the RGB).

- *Jakob and Hanika (2019)*: ρ(λ) = s(c₀λ² + c₁λ + c₂), s(x) = ½ + x / (2√(1 + x²)); three coefficients per colour from a precomputed 3D table; smooth, bounded to [0, 1], and exact round-trip over the whole sRGB gamut [V for the claims; U for the formula as written from memory, check against the paper]. Best general choice; their tables can be regenerated for P3 or Rec.2020.
- *Mallett and Yuksel (2019)*: ρ = r·ρ_R + g·ρ_G + b·ρ_B with three fixed basis spectra; spektrafilm started with this [V]. It is **linear**, so H = M·rgb with M_kj = ∫ L ρ_j S_k dλ: candidate (b) falls out of it exactly.
- *Camera-sensitivity-based recovery*: with the camera's own spectral sensitivities, estimate the spectrum (or go straight to H) from camera-native RGB, skipping the detour through XYZ (section 3.3).

All of them return *the smoothest metamer*. Real reflectances are smooth, so this works well for surfaces and badly for narrow-band emitters (LEDs, neon, lasers, some screens), where no three-channel method can know the spectrum.

**Evaluation on device.** Two interchangeable evaluators of the same model:

1. *Direct* (capture, export, editor at rest): sample 380 to 780 nm at 10 nm (41 bands). Per pixel: 41 evaluations of ρ, three dot products for (1); later 41 exponentials for (5) and three dot products for (6); the same again for (7). A few hundred operations per pixel.
2. *Tabulated* (viewfinder, editor while dragging): because (1) is homogeneous in intensity, H / Y is a function of chromaticity only: a **2D table** (e.g. 64×64, three channels) per stock and illuminant. (5)+(6) is a smooth map c → log H^p, and print dyes → XYZ likewise: two small **3D tables in density space** (33³ is ample; the functions are near-linear in density). These tables are not looks. They are caches of the integrals above, generated by evaluator 1, with a test that bounds the difference (target: mean ΔE2000 ≤ 0.3, max ≤ 1.0 between the two evaluators).

**Data needed.**

| Quantity | Source | Status |
|---|---|---|
| S_k(λ) film | Datasheet spectral sensitivity graph, digitised | Published for most Kodak and Fujifilm stocks [V: E-4050, 2383, Fujifilm sheets exist] |
| f_k curves | Datasheet characteristic curves (Status M, neutral) | Published; need unmixing (3) |
| d_k(λ), D_min(λ) | Datasheet spectral dye density | Published. Print film dyes are "peak-normalized" [V], so absolute scale must be fitted to the D-max of the curves |
| Mask spectra m_k, μ_k | Not published separately | Inferred from D_min and mid-scale curves [U] |
| Interimage M, σ | Not published | Fitted: to saturation of real film charts (c), or to plausible ranges |
| Print paper/film S^p, f^p, dyes | Datasheets (paper sheets; 2383 sheet [V]) | Published |
| MTF | Datasheet [V] | Published per film, often one curve, not per layer |
| Grain ā, cv, sub-layers | RMS granularity where published; PGI for validation; else scans | Partial |
| Halation a_k, K_h | Base thickness published [V]; strength not | Fitted from point-source photos |
| Reflectance training sets, illuminants, CMFs | CIE data; Munsell and other open reflectance sets [U: confirm licences] | Open |

**Expected accuracy (estimates [U]; phase 6 measures them).**
- Against its own datasheet: neutral ramp within ±0.03 D by construction.
- Evaluator 2 against evaluator 1: mean ΔE2000 ≤ 0.3.
- Against a real roll of that stock, developed, printed or scanned, same scene: **mean ΔE2000 about 3 to 6, worst patches 10 or more**, before any calibration. The spektrafilm author's own judgement of his model is "60 to 85%" accurate [V]. Note the floor: batch, age, process and scanner differences between two real rolls are themselves a few ΔE.

**Cost.** Highest to build (digitising, unmixing, a reference implementation); moderate at run time.

### 3.3 (b) Exposure-space 3×3 (or rank-limited) approximation: **rank 2, as the live form of (a), not a separate model**

Replace the spectral estimate with

```
H = M_in · rgb            M_in fitted over a spectral training set:
M_in = argmin Σ_i ‖ log(M · c_i) − log(h_i) ‖²,   c_i = ∫ S_cam ρ_i L,   h_i = ∫ S_film ρ_i L       (10)
```

and (5)+(6) with printing densities linear in dye amounts, PD = P·c + PD_min (exact for narrow print sensitivities, a good approximation otherwise), and the view step with a 3×3 plus the same 1D curves. The whole film is then: matrix → three curves (+ 3×3 interimage) → matrix → three curves → matrix. This is what motion-picture colour science used for decades (Cineon printing density), and it keeps every spatial stage in the right place.

- With camera-native RGB and the **camera's measured spectral sensitivities**, (10) is a direct camera-to-film transform, the analogue of an ACES input transform, and avoids one approximation. Open measurements exist for iPhone 6s, SE, 8, X, 11 and 12 Pro Max (Tominaga et al. 2021, 20 phones, data published [V]); a 2019 calibration standard and database (Burggraaff et al. [V]) and a 2023 estimation method claiming 1,000+ cameras [V, as claimed] also exist. **Nothing for the 18 Pro Max**: measure it (monochromator or a filter set), estimate it from a chart using the Tominaga principal components (their first component explains about 99% of the variance per channel [V]), or use the DNG matrix route.
- Accuracy against (a) on natural reflectances: mean ΔE2000 about 1 to 2.5, worse for saturated colours where the missing non-linearity matters [U]. It cannot be better than (a); it is cheaper and more transparent.
- **Role: nothing to choose.** Evaluator 2 of (a) already costs about the same and is more exact. Keep (b)'s algebra as the fallback when a stock has no dye spectra (only curves), and as the explanation of what the tables contain.

### 3.4 (c) Measured: **rank 3 alone, rank 1 as the calibration and proof of (a)**

Shoot the same scenes on film and on the iPhone and fit.

- *Protocol.* ColorChecker SG (or Classic plus an IT8.7 target) and a grey scale, in daylight and tungsten, bracketed from −3 to +5 stops in whole stops, on each stock with a film camera and at the same moment as iPhone Bayer RAW from the same position. Record the illuminant with a spectrometer. Process at a lab that runs control strips. Measure the negatives with a Status M densitometer, or digitise with a camera over a narrow-band RGB light; print or scan through one fixed, documented chain. Slides: scan with an IT8-calibrated scanner.
- *Fit*, in this order, only physically meaningful parameters of model (a): per-layer speed offsets (log H shifts), small curve-shape corrections, the interimage matrix M, mask strengths μ, print filtration. Never fit a free RGB-to-RGB LUT: that is the thing the owner does not want, and it does not extrapolate across exposure.
- *Accuracy*: mean ΔE2000 about 1.5 to 3 against **that roll, that lab, that scan** [U]. It is the most accurate and the least general: it bakes in one batch and one scanner.
- *Cost*: film, processing, a densitometer or a careful scanning rig, and time. A few hundred pounds and a few weeks per group of stocks [U].

### 3.5 Recommendation

Build (a) as a double-precision reference on the Mac and as two Metal evaluators on the phone (direct for stills, tabulated for live). Use (b)'s form as the understood approximation inside the tables. Use (c) to calibrate the unpublished parameters of a few flagship stocks and to publish honest ΔE figures. Start with a **black-and-white stock** (one sensitivity curve, one H&D curve, silver grain, paper print: no dye unmixing) to prove the whole chain, then one colour negative plus paper, then one slide, then one cine negative plus print film.

### 3.6 Validation plan

| Check | Method | Pass |
|---|---|---|
| Datasheet round trip | Neutral exposure ramp through the reference; read Status M densities | within ±0.03 D of the digitised curves |
| Spectral integrity | 24 ColorChecker spectral reflectances under D55: reference vs direct Metal evaluator | mean ΔE2000 ≤ 0.2 |
| Tables | Tabulated vs direct, on a dense colour and exposure sweep | mean ≤ 0.3, max ≤ 1.0 |
| Neutrality | Grey ramp, daylight stock, D55, normal print: a\*, b\* of the print | \|a\*\|, \|b\*\| ≤ 1 from −3 to +3 stops |
| Exposure behaviour | Bracket ±3 stops, auto print exposure: mid-grey held; shadow and highlight contrast follow toe and shoulder | curve matches composed datasheet curves |
| Grain | Virtual microdensitometer (48 µm aperture) on uniform patches at several densities | RMS within ±10% of target; σ_D ∝ √D |
| Grain scale | Develop at 48 MP and downsample to 12 MP vs develop at 12 MP: patch variance and noise power spectrum | within 10% |
| Halation | Point source: radial profile in µm on the frame, at 12 and 48 MP | ring radius within 10% of 2h·tan θ_c; energy fractions = a_k |
| Tiles | Existing tile-vs-whole tests extended to the film passes | bit-close, as today (≤ 1/255) |
| Preview vs still | `CaptureModel.lastMatch` over a scene set | tracked; target mean ΔE2000 ≤ 3 [U] |
| Physical | Section 3.4 charts: model vs real film through the same print/scan | publish mean, 95th percentile, max per stock |

---

## 4. Grain and halation done physically

All lengths are in micrometres **on the film**. A `frameFormat` (135: 36×24 mm; 645; 6×6 ...) converts to pixels: pitch p = frame width / output width. For 135 at 8064 px, p ≈ 4.5 µm; at 4032 px, 8.9 µm; a 1200 px preview, 30 µm. Choosing a larger format makes grain finer and halation smaller in the picture, for the right reason.

### 4.1 Halation and scatter (exposure domain)

1. After (1), keep H_k unclipped in linear half-float (the RAW's highlights above display white are what feed halation; this is why the still beats the preview).
2. Scatter: blur H_k with the layer's point spread from the datasheet MTF. At 48 MP the core is about a pixel; at 12 MP it is sub-pixel and reduces to a known attenuation. Skip in the viewfinder.
3. Halation (9): build K_h ⊛ H at **low resolution** (the kernel is hundreds of micrometres wide, so a 1/8-scale buffer loses nothing): downsample H_R, H_G, H_B, convolve with the ring kernel (a difference of two Gaussians or a short sum of them fits the reflection geometry; fit once to the analytic profile), upsample bilinearly, mix with weights a_k. Kernel radius is set in µm, so 12 MP, 48 MP and the viewfinder show the same halo. Cost is independent of output size.
4. Only then apply the characteristic curves. The halo's colour (red-orange) and its restriction to very bright sources are consequences, not parameters.

Sensor clipping is the weak point: a clipped light has unknown true intensity, so the halo is too weak. Use the RAW's unclipped channels and `Highlights.swift`'s clip measure to estimate a floor for the clipped region, and say so (section 6).

### 4.2 Grain (density domain)

Per layer k and sub-layer s, with grain area ā_ks, coefficient of variation cv_ks and maximum density D_ks,max:

```
N_ks  = D_ks,max · A_px / (0.434 · ā_ks)                grains under one output pixel (A_px = p²)
p_ks  = c_ks / D_ks,max                                 developed fraction from the curve
n_ks ~ Binomial(N_ks, p_ks)                             developed count
c'_ks = 0.434 · ā_ks · n_ks / A_px   (+ area-variance term from cv)                 (11)
```

- For N·p·(1−p) ≳ 10 use the Gaussian limit, mean N·p, variance N·p·(1−p)·(1+cv²); otherwise draw the binomial exactly from hashed uniforms (thin shadows of a fast film at 48 MP are the only place this matters). Random numbers are a pure hash of (full-frame pixel, layer, sub-layer, photograph seed), as `lattice()` in `Develop.metal` is today, so tiles and re-renders repeat exactly.
- **Resolution consistency.** N scales with A_px, so the variance per pixel scales as 1/A_px: Selwyn's law is built in. A 12 MP render and a downsampled 48 MP render have the same statistics (to first order; exactly so if the average is taken in transmittance, which the downsample test will show).
- **Structure.** Above about 10 µm per pixel the grain field is white at pixel scale and the print and display MTF shape it. Below that (48 MP on 135, or any crop), filter the count field with the dye-cloud kernel (σ of 1 to 3 µm [U]) so clumps span pixels. For the highest fidelity at 100% crops, the Boolean model can replace (11) in the export path only: N random disk centres per pixel footprint, coverage sampled at sub-pixel points. It is tens of samples per pixel per layer; affordable on a crop, not on 48 MP [U].
- **Then print.** The grainy dye amounts go through (5) to (7). No mid-tone weighting curve is written anywhere; the print curve does it.
- **Viewfinder.** Gaussian limit only, at preview pitch (30 µm pixels average hundreds of grains: grain is faint in a small preview, which is true to a small print). Do not exaggerate it to "look like film".
- **Calibration.** ā per sub-layer from RMS granularity (8) where published; otherwise from a scan of a uniformly exposed frame (noise power spectrum per channel). PGI values check the ordering between stocks and formats.

---

## 5. Feasibility on iPhone 18 Pro Max

Hardware figures for the 18 Pro Max were not verifiable from the sources reachable in this session (search returned only pre-launch rumour). Estimates below assume an A19 Pro-class GPU or better and at least 12 GB RAM [U]. Phase 0 replaces them with measurements.

### 5.1 Capture path (48 MP, about 8064×6048)

The existing export is tiled at 1024 px with a halo, one tile on the GPU at a time, into a memory-mapped 16-bit raster of about 290 MB [C]. The film model fits that shape:

| Stage | Where | Extra cost per 48 MP frame [U] |
|---|---|---|
| Low-res halation source (1/8 scale, whole frame, once) | before the tile loop, from `Developer.open(longEdge:)` | 1008×756 half-float, about 6 MB; a few ms |
| Expose (41-band spectral or 2D table) | per tile, one kernel | 48e6 × about 150 flops ≈ 7 Gflop |
| Scatter, inhibitor diffusion (σ of 2 to 6 px) | per tile, separable blurs; needs a halo of about 3σ ≈ 20 px, within today's halo | 4 to 6 blur passes |
| Develop + grain | per tile, one kernel | hash + three curve lookups per sub-layer |
| Negative → print → view (41-band, twice) | per tile, one kernel | 48e6 × about 400 flops ≈ 20 Gflop |

About 30 to 40 Gflop of arithmetic plus texture traffic. On a mobile GPU delivering 1 to 2 Tflop/s in practice, that is on the order of **0.1 to 0.5 s of GPU time, perhaps 1 to 2 s wall time added to today's export** once tile overhead and the CPU-side raster copy are counted [U]. The RAW decode (Core Image, ML demosaic) and HEIF encode stay the larger costs.

Memory: a 1024² `rgba16Float` tile is 8 MB. The Detail pre-pass already holds about 15 such textures [C]; the film passes add about 6 (layer exposures, blurred exposures, pre-inhibition development, inhibitor, dye amounts, output): about 50 MB more, transient. No full-size float image is ever held, as now.

Precision: store **densities and log exposures**, never transmittances, between passes. Half-float resolves about 0.002 D at D = 3, far below visibility. Compute in 32-bit float inside kernels (`mathMode = .safe` is already used for the lineariser).

Background limit already known to the code: iOS refuses the GPU to a backgrounded app, so develops fail and are retried on return [C]. A longer develop raises the odds. Keep the per-shot work interruptible per tile (it is).

### 5.2 Live preview

Target under 8 ms GPU per frame at the viewfinder's size (about 2 MP). Tabulated evaluator: one 2D lookup, three 1D lookups, a 3×3, two 3D lookups, a hash. That is a fraction of a millisecond per megapixel. Halation at 1/8 scale: under 1 ms. Skipped live: scatter, inhibitor *diffusion* (the colour part of interimage stays, since it is per-pixel), sub-pixel grain structure. Same model, same tables as the editor's drag path; only the spatial refinements are missing. The editor at rest re-renders with the direct evaluator.

Input: section 1.2. Add an HLG decode and an Apple Log decode beside the existing sRGB inverse in the lineariser, and pick by the device format.

### 5.3 Where it plugs in

| Change | File / type |
|---|---|
| Physical stock data: sensitivities, curves, dye spectra, base+mask, interimage, grain, halation, base thickness, format, balance | New `Emulsion.swift` in `Packages/LatitudeKit/Sources/LatitudeKit/` (`Emulsion`, `PrintMedium`, `Illuminant`), JSON under the package's resources. `FilmStock` (`Film.swift`) gains an optional `emulsion` id; the 21 artistic stocks keep working until each has data |
| Reference model, digitising and table baking (macOS) | Extend the existing CLI target `Sources/latitude-develop/` or add `latitude-emulsion` beside it |
| Film kernels: `filmExpose`, `filmDevelop`, `filmPrint` | New `Shaders/Film.metal`. They replace stage 4b, stage 6, the display-space "print stage" tints and stage 7 grain in `Shaders/Develop.metal` **when the stock has an emulsion**; the editor's tools (stage 5, mixer, grade) move to act on the print's output or, better, become print controls |
| Orchestration, parameters | `RenderGraph.swift` (`DevelopParams`, `encode`, `renderInTiles`) |
| Halation and diffusion blurs | Reuse `spatialBlur`/`spatialBox` in `Shaders/Spatial.metal` via `SpatialPass.swift` |
| Fixed-white decode, DNG matrices, absolute exposure constant (replaces `f.exposure = 0.7`) | `RawDecoder.swift` (`open`, `asShot`), `Exporter.swift`'s `CaptureMetadata` for ISO, shutter, aperture |
| Low-res halation source for tiles | `Developer.swift` (`DevelopSession.tile`, `OpenNegative.scaled`) |
| Live decode variants (HLG, Apple Log) | `FrameLineariser.swift`, `Shaders/Linearise.metal`; format selection at `CameraFeed.swift:343` and `:357`, colour space at `:507` |
| Viewfinder passes | `Latitude2/App/Viewfinder/ViewfinderRenderer.swift` (it already calls the lineariser then `graph.encode(spatial: false)`) |
| Recipe fields: negative exposure, print exposure, print filtration, halation on/off, frame format; real push/pull | `Recipe.swift` (`FilmSetting`, next format number; unknown keys are already preserved) |
| Editor preview | `Latitude2/App/Editor/EditorRenderer.swift` (no structural change: it re-runs the graph) |
| Preview-vs-still figure | `CaptureModel.swift` (`lastMatch`), `MatchFigure.swift` |
| Tests | `Packages/LatitudeKit/Tests/LatitudeKitTests/`: new `EmulsionTests`, `FilmSpectralTests`, `GrainStatisticsTests`, `HalationTests`; extend `RenderGraphFilmTests`, `RenderGraphLiveTests`, `FrameLineariserTests`, `RawDecoderTests` |

### 5.4 Phased plan

**Phase 0. Measure the device (days).** No model code.
- Enumerate `device.formats`: which support `.appleLog` / `.appleLog2` / `.HLG_BT2020`, with what `supportedMaxPhotoDimensions`, and whether `availableRawPhotoPixelFormatTypes` is non-empty on them. Decides the live source.
- Grey card and chart, bracketed, Bayer RAW and ProRAW: linearity of decoded values against exposure; the RAW value of metered grey; clip point in stops above grey; noise against signal. Replaces the 0.7-stop fudge.
- Read the DNG matrices and aperture metadata through ImageIO.
- Time today's 48 MP export.
- *Checkpoint:* a short results note; go/no-go on Apple Log preview.

**Phase 1. Reference model on the Mac.** Double precision, 5 nm, plain Swift in the CLI. Digitise one black-and-white film and paper. Then one colour negative and one paper, with unmixing (3).
- *Tests:* datasheet round trip ±0.03 D; neutrality; ColorChecker render saved as a fixture.
- *Checkpoint:* side-by-side of the reference render against the current stock, on stored negatives.

**Phase 2. Metal, per-pixel stages.** `filmExpose`, `filmDevelop` (no diffusion), `filmPrint`; direct and tabulated evaluators.
- *Tests:* Metal direct vs reference ≤ 0.2 mean ΔE; tabulated vs direct ≤ 0.3 mean, ≤ 1.0 max; tile vs whole; a stock with no emulsion renders bit-identically to today.
- *Checkpoint:* black-and-white stock shippable behind a flag.

**Phase 3. Spatial physics.** Scatter, halation at 1/8 scale, inhibitor diffusion.
- *Tests:* section 3.6 halation and scale rows; MTF of a rendered slanted edge against the datasheet curve; tiles.

**Phase 4. Grain.** Density-domain model (11), sub-layers, seeded hash.
- *Tests:* RMS against target; √D law; 48 MP downsample vs 12 MP; determinism per seed; layers uncorrelated.

**Phase 5. Live.** Lineariser variants; tabulated evaluator in the viewfinder; negative-exposure and print-exposure controls.
- *Tests:* decode round trips for HLG and Apple Log; frame time; `lastMatch` over a scene set.

**Phase 6. Physical validation and calibration.** Section 3.4 for two or three stocks. Fit M, μ, speed offsets, halation strengths.
- *Deliverable:* a published accuracy table per stock. This is the claim the product can make.

**Phase 7. Breadth.** Slide stock (no print stage, HDR mapping), cine negative plus print film, more stocks, optional Boolean grain for crops, optional long-exposure reciprocity.

Each phase leaves the app shippable: stocks without an emulsion keep the present renderer.

---

## 6. Honest limits, and legal notes

**Physical limits**

1. **Three channels in, spectra guessed.** Any camera is metameric. The spectral step returns the smoothest plausible spectrum. Surfaces: good. LEDs, neon, fluorescent tubes, screens: can be visibly wrong, and no software fixes that.
2. **The sensor clips before film would.** A single Bayer frame runs out 2.5 to 3.5 stops above mid grey [U]; negative film keeps going. The shoulder and halation of very bright things are therefore built on estimated highlights. Mitigations: meter to protect highlights and accept more shadow noise; Bayer exposure brackets (supported at fixed ISO [P]); ProRAW's fused range at the cost of honest noise.
3. **48 MP is ProRAW**, already fused, denoised and sharpened. Colour physics holds; grain and edge effects sit on Apple's detail rendering. Only the 12 MP Bayer path is clean.
4. **The preview is not the still.** It is the ISP's processed video run through the same model. Close in colour and tone, weaker in highlights and halation.
5. **Datasheets are not the film in your camera.** Kodak's own notice: the curves "are representative of production coatings ... do not represent standards or specifications" [V]. Curves are neutral-only and Status M; print dye curves are peak-normalised [V]; interimage strengths, mask spectra, grain sizes and halation strengths are not published. Those parameters are fitted or assumed. Real film also varies with batch, age, storage, developer and scanner by several ΔE.
6. **There is no single "look" of a negative film.** It depends on the paper or scanner and the operator. The model must name its print chain (which paper, which light, which filtration rule) and keep it fixed.
7. **Instant film** has almost no public sensitometry. The two Snap stocks stay artistic and should be labelled as such.
8. **RAW 9 is an ML demosaic** [P]. "From the actual sensor data" is true; "no machine learning" is not, unless the classic decoder is chosen.
9. **Apple Log with RAW stills is untested.** The best live source may not be compatible with the photo session.

**What can be claimed.** "Modelled from published sensitometric and spectral data; rendered from the RAW sensor data through simulated exposure, development and printing; measured against real film at ΔE = X." Not "identical to film X".

**Legal notes (not legal advice; have counsel check before launch)**

- Film names (Kodak, Portra, Ektar, Tri-X, Vision3; Fujifilm, Velvia, Provia, Fujicolor, and others) are registered trademarks, and Kodak licenses its brand actively (the datasheet itself notes marks "used under license" [V]). The app's invented names (Petal 160, Ember 400 ...) are the right choice: keep them. Do not put a maker's name or stock name in the app name, stock names, icons, screenshots or keywords.
- A plain factual statement in documentation, such as "parameters derived from the manufacturer's published technical data for [stock]", is the kind of reference trademark law generally tolerates (nominative use), with a "not affiliated with or endorsed by" line. App Store review is stricter than the law about third-party marks in metadata. Other apps using real names is not evidence that it is safe.
- Datasheet graphs are copyrighted documents; the measured values they record are facts. Digitise the values ourselves, do not ship the graphs, cite the publication numbers. Database rights in the EU and UK deserve a look.
- **spektrafilm**: code GPL-3.0, profiles CC BY-SA 4.0, LUTs under a separate licence [V]. None of it can go into a closed-source App Store app. It can be read as a description of method and used on a desktop as an independent cross-check of our reference model. Everything shipped must be our own digitisation and our own code.
- Jakob and Hanika's tables and code, and any reflectance or camera-sensitivity dataset used for fitting: check each licence [U]; regenerate tables with our own optimiser where a licence is unclear. Tominaga et al. is open access [V].
- Simulating a product's measurable characteristics is not itself an infringement; implying the maker's endorsement, or copying its marks or its protected data compilations, is where the risk lies.

---

## 7. Open questions to settle in phase 0

1. Is there a device format with Apple Log (or Log 2) *and* RAW photo capture at full dimensions?
2. The RAW value of metered grey, per lens module, per aperture; is `BaselineExposure` enough to predict it?
3. Clip point above grey for Bayer and for ProRAW on this sensor.
4. Does fixing `neutralTemperature` at 5500 K give a clean "daylight film" decode, or does Core Image's dual-illuminant interpolation move the matrices with it in a way that needs undoing?
5. Is the variable aperture readable and settable by third-party apps on iOS 27?
6. Today's 48 MP export time, to budget the film passes against.

---

## 8. Sources

Fetched for this study:
- spektrafilm repository (pipeline, data sources, licences, speed): https://github.com/andreavolpato/spektrafilm
- "Spectral film simulations from scratch", pixls.us (Mallett–Yuksel upsampling, unmixing, DIR model, grain, halation figures, accuracy estimate): https://discuss.pixls.us/t/spectral-film-simulations-from-scratch/48209/1
- darktable spektrafilm module: https://docs.darktable.org/usermanual/development/en/module-reference/processing-modules/spektrafilm/
- Kodak Professional Portra 400 technical data E-4050, January 2025 (Status M, PGI table, reciprocity statement, base, curve list): https://www.freestylephoto.com/static/pdf/product_pdf/kodak/e4050_Kodak_Portra_400.pdf
- Kodak Vision Color Print Film 2383/3383 data sheet (ECP-2E, base, RMS granularity curve, peak-normalised dyes, notice): https://www.kodak.com/content/products-brochures/Film/KODAK-VISION-Color-Print-Film-2383-3383-data-sheet.pdf
- Fujifilm data sheets (existence and location; curves not read): https://asset.fujifilm.com/www/jp/files/2024-04/7d7888aab11c548b2acd50f0fee9e504/datasheet_velvia50_01.pdf ; https://asset.fujifilm.com/www/ca/files/2020-04/9cdee030ab7fc76bbcfddbcd38650038/ProfessionalFilmDataGuide.pdf
- Jakob and Hanika, "A Low-Dimensional Function Space for Efficient Spectral Upsampling", Computer Graphics Forum 38(2), 2019 (abstract and claims): https://d38rqfq1h7iukm.cloudfront.net/media/papers/Jakob2019Spectral_3.pdf
- Newson, Delon, Galerne, "A Stochastic Film Grain Model for Resolution-Independent Rendering", CGF 36(8), 2017: https://diglib.eg.org/handle/10.1111/cgf13159 ; Newson, Faraj, Delon, Galerne, "Realistic Film Grain Rendering", IPOL 2017: https://www.ipol.im/pub/art/2017/192/article.pdf ; preprint https://hal.archives-ouvertes.fr/hal-01358392
- Tominaga, Nishi, Ohtera, "Measurement and Estimation of Spectral Sensitivity Functions for Mobile Phone Cameras", Sensors 21(15), 2021 (six iPhones among 20 phones): https://www.mdpi.com/1424-8220/21/15/4985
- Burggraaff et al., "Standardized spectral and radiometric calibration of consumer cameras", 2019: https://arxiv.org/pdf/1906.04155.pdf ; Jiang et al. 2013 camera sensitivity database (archive): https://zenodo.org/records/3245883 ; Solomatov and Akkaynak 2023: https://arxiv.org/pdf/2304.11549.pdf
- Apple Log: `AVCaptureColorSpace.appleLog` https://developer.apple.com/documentation/avfoundation/avcapturecolorspace ; decode constants, citing the Apple Log Profile White Paper (2023) and the Academy IDT: https://colour.readthedocs.io/en/master/_modules/colour/models/rgb/transfer_functions/apple_log_profile.html ; TN3121 pixel formats: https://developer.apple.com/documentation/technotes/tn3121-selecting-a-pixel-format-for-an-avcapturevideodataoutput ; forum threads on setup and conversion: https://developer.apple.com/forums/thread/739028 , https://developer.apple.com/forums/thread/778869 , https://developer.apple.com/forums/thread/853370 ; background: https://www.lux.camera/apple-log-explained/
- Apple ProRAW (12-bit linear DNG, LinearizationTable, ProfileGainTableMap, semantic masks): WWDC21 session 10160 https://developer.apple.com/videos/play/wwdc2021/10160/
- Academy Printing Density and ADX: https://docs.acescentral.com/encodings/adx/ ; SMPTE ST 2065-2 / 2065-3 index https://pub.smpte.org/doc/2065/
- Camera colour matrices and the Luther condition (tutorial): https://www.spiedigitallibrary.org/journals/optical-engineering/volume-59/issue-11/110801/Color-conversion-matrices-in-digital-cameras-a-tutorial/10.1117/1.OE.59.11.110801.pdf

Carried from the 2026-11-29 study ([P]): WWDC26 sessions 305 and 8018; Apple forums 853978, 825883, 845196; CIRAWFilter documentation. See that file's source list.

Not fetched; standard references behind the [U] physics: R. W. G. Hunt, *The Reproduction of Colour*; T. H. James (ed.), *The Theory of the Photographic Process*; Dainty and Shaw, *Image Science* (Selwyn, Siedentopf, Nutting); ISO 5-3 (Status M), ISO 5800 (colour negative speed); Mallett and Yuksel, "Spectral Primary Decomposition for Rendering with sRGB Reflectance", EGSR 2019; Kodak publication E-58 (Print Grain Index).

---

## Summary (recommended pipeline)

Keep Latitude 2's scene-linear plumbing; replace its RGB "film" grade with a factored physical model fed from the RAW. Decode the Bayer DNG with the camera look off and a fixed film white, anchor absolute exposure from the shot's metadata, then: estimate the scene spectrum (Jakob–Hanika) → integrate against each emulsion layer's published spectral sensitivity → scatter and red-weighted halation on linear exposure, sized in micrometres → per-layer characteristic curves with a DIR interimage term → binomial grain per sub-layer in the density domain → dye and mask spectra → print exposure and print curves (negatives) or direct viewing (slides) → CIE XYZ → display. One model, two Metal evaluators: direct 41-band spectral for stills (about 1 to 2 s extra at 48 MP, tiled), and tables generated from it for the viewfinder. Data comes from our own digitisation of public datasheets; unpublished parameters are fitted to real film charts, and the measured ΔE2000 is published. Start with a black-and-white stock. Main limits: sensor highlight clipping, metamerism under narrow-band light, ProRAW's baked processing, and a preview that only estimates the still.

File: `/Users/badrinathgovindan/latitude-cam-ios/.claude/worktrees/keen-poincare-715dc0/docs/research/2026-12-11-film-simulation-science.md`
