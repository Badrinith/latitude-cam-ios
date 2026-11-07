# Latitude Waist Level — Design

**Date:** 7 Nov 2026 · **Branch:** `design/waist-level` · **Status:** draft for approval

Latitude's UI is rebuilt from the ground up as a twin-lens reflex (TLR) camera.
The capture engine stays. Everything the owner touches is replaced.

Visual references, all in `design/`:

- `rethink-10.html`: the ten directions this design came out of
- `prototypes-4.html`: the four clickable control prototypes. **Prototype D** is the one chosen.

Decisions marked **(owner)** came from the owner. Decisions marked **(my call)** were made while
writing this document and are open to correction.

---

## 1. Intent

The current app is a capable camera with no point of view:

- six interchangeable control styles behind a setting
- a PRO toggle
- five gallery layouts
- a faked landscape mode that produced the hardest bugs in the codebase

What the owner misses is **authentic film-camera controls**: the feeling of operating a mechanism,
not adjusting software.

Waist Level answers that with one specific camera. You load a roll of film. You look down at a
square, mirrored ground glass. You focus with a knob. You fire. You turn a crank to wind on.
The phone becomes the camera rather than an app that mimics one.

Two devices matter most (owner):

- **A regular iPhone.**
- **The iPhone Duo**, especially half-folded and held at the waist. That posture is a TLR: the
  ground glass is on the top half, and the hands are on the mechanism on the bottom half.

## 2. Goals

1. **A camera with one point of view.** There is one control system, not a setting to pick one.
2. **Controls that feel mechanical.** Each control has unique, deliberately designed
   **3D depth and haptic feedback (owner)**. Turning the crank must feel different in the hand
   from turning the focus knob, and both must feel different from clicking a wheel.
3. **Rolls.** You commit to one stock for a fixed number of frames.
4. **Built for the Duo**, without making a regular iPhone a second-class device.
5. **Honest controls.** Nothing shows a value it isn't actually applying.

## 3. Non-goals

- Video.
- Any landscape layout. The frame is square and viewed from above, so it has none (see §6.6).
- User-selectable control styles, themes or colourways.
- Hiding photos until a roll is "developed". **Frames go to Photos as you shoot (owner).**
- Real authentication. Login is out of scope (today it is decorative).

## 4. Anti-goals: it fails if…

- **It reads as (Not Boring) Camera.** Specifically:
  - a 3D camera body framing a small picture
  - an A/M switch that changes what a dial does
  - a focus ring dragged from anywhere on the picture
  - toy-bright colours or user colourways
  - a dozen randomised click sounds that ignore the silent switch

  The owner asked for inspiration from it, not a copy.
- **A control shows a value it isn't setting.** This is carried over from the current app's own
  rule, which was learned the hard way.
- **The control geometry is tuned by guessing constants.** The handover documents four rounds of
  adjusting one padding constant. Every geometric relationship must be a named value with a test
  that checks it (as `KnobMath`, `LeafShutterGeometry` and `PlateDial.Band` do today).
- **Controls rebuild with every camera frame.** Architectural constraint 1 in `HANDOVER.md` still
  applies.
- **The app crashes on an unsupported exposure combination.** See §7.

## 5. What carries over unchanged

These keep their tests and behaviour:

- `CameraManager` and its capture path:
  - `FrameBuffer` for the preview
  - `AVCapturePhotoOutput` for stills
  - the GPU `CIFilter` chain
- Film profiles and the 11 stocks in 4 families (`FilmPreset`, `FilmProfiles.swift`)
- Photos as the only copy: the "Latitude" album, `PhotoExporter`, and editing in place through
  PhotoKit adjustment data
- `HistogramSampler`, the `Haptics` strength levels, and `CameraControls.swift` (the hardware
  Camera Control bridge)
- All four architectural constraints in `HANDOVER.md`

**Removed:**

- the six viewfinder control styles: Film Label, Bellows, Crown, Top Plate, Strip and Pill, plus
  `Barrel`, `PillDeck`, `StripDeck`, `ViewfinderControls`, `FilmKnob` and `RotaryDial`
- the PRO toggle and sheet
- the moving landscape controls (`DeviceOrientation`-driven placement, `skyEdge`, `viewfinderRegion`)
- the ISO dial
- the five gallery layouts
- the dead code already listed in the handover

## 6. The product

### 6.1 Rolls (the Shelf)

- **Launch.** The app opens straight to the camera with the loaded roll. With no roll loaded, it
  opens to the **Shelf**.
- **The Shelf.**
  - Stocks are grouped by family: Reversal, Print, Monochrome, Signature, plus Neutral.
  - Each stock shows a square sample frame and its blurb.
  - You pick a stock and a length: 12, 24 or 36 frames.
  - **12 is the default (my call)**, since 6×6 film gives 12 frames.
- **ISO comes from the stock**, as the box speed (Harbour 400 means ISO 400). There is no ISO
  control anywhere.
  - Push/pull (−1, 0, +1, +2 stops) is chosen once when loading the roll (my call).
  - It is fixed for the whole roll.
- **The stock can't change mid-roll.**
- **End of roll.**
  - At the last frame the crank goes slack and will not cock.
  - You turn the **rewind knob** to finish the roll, and the Shelf opens.
  - You can rewind early to abandon a roll partway.
- **Photos (my call).** PhotoKit can't nest an album inside an album, so the existing "Latitude"
  album stays exactly as it is and keeps receiving every frame. No migration.
  - Each roll also gets its own album, `<Stock> · <date>`, inside a new top-level folder
    "Latitude Rolls" (`PHCollectionList`).
  - Frames are saved the moment they are taken.
  - The gallery reads roll membership from the app's own roll index (asset IDs per roll).
  - Frames shot before rolls existed appear as one group, "Before rolls".
- **Film speeds (my call; the stocks are Latitude's own, so these are invented):**

  | Stock | ISO |
  |---|---|
  | Neutral | 200 |
  | Vermilion | 100 |
  | Meridian | 200 |
  | Porcelain | 160 |
  | Amber | 200 |
  | Harbour | 400 |
  | Ledger | 500 |
  | Mono | 400 |
  | Ash | 100 |
  | Slate | 200 |
  | Rust | 400 |

  - The Shelf disables any push/pull setting whose ISO falls outside the active format's
    `minISO`…`maxISO`.
  - Nothing is ever clamped silently.
- **Launch flow (my call).**
  - Keep the splash (the iris sequence).
  - Replace onboarding with a first-run Shelf.
  - Remove login.
  - The `LAT_SCREEN` debug routes become `splash · shelf · camera · gallery · edit · settings`.
- **Persistence.** The roll state survives quitting the app and relaunching it:
  - stock
  - length
  - push/pull
  - frames shot
  - cocked or uncocked

### 6.2 The frame

- **Shape.** Square (6×6), cropped from the sensor. The saved JPEG is square.
- **Mirroring.**
  - The live view is **mirrored left to right by default, on every device**, like a real TLR
    ground glass. **(owner: "surprise them".)**
  - It can be turned off in Settings.
  - Saved photos are never mirrored.
- **Ground glass.**
  - A faint 3×3 grid is etched on the ground glass.
  - The ground glass has a subtle falloff toward the corners. This is preview-only and never baked
    into the photo.
- **Loupe.** Holding the LOUPE control shows a circular 2.5× magnifier at the centre of the frame
  for checking focus.
- **Lens (my call).** The main camera only, at 1×, like a TLR's single fixed lens.
  - This is also the camera that has the real aperture (§7).
  - No lens selector. The front camera and the other lenses are out of scope for now.

### 6.3 The controls

Every control is an object with **3D depth**, its own **haptic character** and its own **sound**.
They are listed as a set because they must be designed as a family.

| Control | Gesture | Feel (haptics) | Effect |
|---|---|---|---|
| **Wind crank** | Rotate one full turn clockwise | A ratchet click every 30°. Resistance builds toward the end of the turn. A heavy *clunk* at the stop. Turning backwards does nothing. | Cocks the shutter and advances the counter. The shutter is locked until this happens. |
| **Focus knob** | Rotate | A smooth, fine texture with no detents. A soft hard-stop bump at the near limit. Past ∞ there is one firm detent into **AF**. | An **AF** position past ∞ (the default) gives continuous autofocus. Turning out of AF gives manual focus at that distance (my call: same pattern as the shutter wheel's A). |
| **Shutter wheel** | Rolled by the thumb at the frame's side | A crisp detent per stop. A softer, double detent on **A**. | Shutter speed. **A** means auto: aperture priority. |
| **Aperture wheel** | Rolled by the thumb at the frame's other side | A crisp detent per stop. | Aperture: real or simulated (§7). |
| **Shutter release** | Press | Two stages. A half-press is a soft bump. It locks autofocus (only when the knob is on AF) and locks auto exposure (only when the shutter wheel is on A). A full press is a sharp leaf-shutter *tick-tock*. A locked press is a dull, dead thud. | Fires (if cocked). There is no tap-to-focus on the frame. |
| **Loupe** | Press and hold | A light tick on, a light tick off. | Magnifier. |
| **Rewind knob** | Rotate (only at end of roll, or deliberately) | A loose, free spin with a faint drag. A release click when the roll is fully rewound. | Ends the roll, then opens the Shelf. |

**The meter window** sits above the frame, like the readout on top of a real TLR. It shows:

- shutter speed and aperture, as they actually are
- a centred-needle match meter, in ±stops

**Sound.**

- Each mechanism has one recorded sound, not a randomised pool.
- Sound respects the silent switch (my call; deliberately the opposite of the reference app).
- Haptics follow the existing Subtle / Standard / Strong preference.

### 6.4 The 3D and material language

- **The look (owner: 3D depth; specifics my call).**
  - Controls look machined, not moulded: satin-chrome knurling, black enamel, engraved numerals
    filled with white paint (red for the *A* and the infinity mark).
  - The deck behind the controls is black leatherette.
  - The palette stays Latitude's: `Ink` blacks, `Tone.primary` warm white, `Accent.amber` for
    indexes only.
- **Depth comes from light, not models.**
  - Controls are relief objects: height, bevels and knurling rendered with normal-mapped shading.
  - They are lit by a single light that shifts slightly with the phone's attitude.
  - Controls are **not** placed inside a 3D camera body, and the picture is never inset into one.
- **Rendering technology (my call, open to the builder).** SwiftUI with Metal shader effects
  (`layerEffect` / `colorEffect`) and Core Motion for the light direction. Not SceneKit, because
  SceneKit is the reference app's approach and is heavy for a handful of controls.
- **Motion.**
  - Controls move only when touched, or when the camera moves them. For example, with the
    shutter wheel on **A** (aperture priority), the camera picks the speed. The shutter wheel
    then turns itself to show that speed, while the **A** index stays lit.
  - Every rotation is driven by the value, never the other way round.

### 6.5 Layout per device

| Device / posture | Layout |
|---|---|
| **iPhone** | The meter window and roll counter on top. Below them, the square frame with the wheels at its sides. At the bottom: the focus knob, release and crank. The loupe and rewind are small controls along the bottom edge. |
| **Duo, half-folded** | **Top half:** the frame, filling the half's height, with the meter window. **Bottom half:** the focus knob on the left, the release and loupe in the centre, the crank on the right. The wheels stay at the sides of the frame. The fold is the boundary between the two halves. |
| **Duo, open flat** | The frame on the left, filling the height. A column of controls on the right, past the crease. |
| **Duo, closed (outer screen)** | Same as iPhone. |

- **Positions come from the system, not hard-coded values.** The fold and the camera-cutout
  positions come from the reserved-region APIs:
  - `reservedRegions(kind:options:layoutDirectionBehavior:)` with `.division` and `.occlusion`
- **Posture from `onHingeChange(isEnabled:_:)`**, which delivers `DeviceHingeContext`
  (UIKit: `UIHingeInteraction`).
  - Both this and `reservedRegions(kind:options:layoutDirectionBehavior:)` are verified in the
    installed iOS 27.2 SDK.
  - An **iPhone Duo simulator** device type is installed (`com.apple.CoreSimulator.SimDeviceType.iPhone-Duo`).
- **Layout by available size**, not by `UIScreen.main.bounds` or device idiom.

### 6.6 Orientation

- **No orientation handling.** The frame is square and viewed from above, so it never reflows.
  The Duo's inner display ignores orientation locks, and this layout doesn't care.
- **Capture rotation still comes from `AVCaptureDevice.RotationCoordinator`**, so a photo taken
  with the phone turned saves the right way up.

### 6.7 Gallery

- **One layout.** Rolls are listed newest first. Each roll is a contact sheet of its square frames,
  with the stock name and date.
- **The existing photo viewer and in-place editor stay.**

### 6.8 Hardware Camera Control (my call)

- **Press:** a half-press locks focus and exposure, and a full press fires. This uses
  `AVCaptureEventInteraction`, which the handover lists as not yet built.
- **Slide:** adjusts whichever wheel was touched last. The default is the shutter wheel.
- **Crank:** the crank still has to be turned on screen. Winding on is never automated.

### 6.9 What happens to today's processing and settings (my call)

| Today | In Waist Level |
|---|---|
| Grain, halation, vignette, film intensity | **Part of the stock.** Each stock carries fixed values. There are no user controls, and they are baked into the photo, as now. The stock's vignette is a film characteristic and *is* baked. The ground-glass corner falloff (§6.2) is a separate, preview-only effect. |
| White balance | **Set by the film (owner: "keep film authentic").** There is no white balance control anywhere. The camera's white balance is locked to daylight (≈5500K, via `setWhiteBalanceModeLocked(with:)` gains), and each stock's own colour balance does the rest. All stocks are daylight-balanced except **Ledger**, a tungsten-balanced cine stock (≈3200K), which renders daylight scenes blue, as a real tungsten film does (my call). To change the colour balance, load a different stock. The seven named white balance temperatures are retired. |
| Exposure compensation | **Removed.** Exposure comes from the shutter wheel and the match meter. |
| Focus peaking | **Shown only inside the loupe**, coloured with the existing peaking-colour setting. |
| Live histogram | **Removed from the viewfinder.** The match meter replaces it. `HistogramSampler` may stay as code the meter uses. |
| Grid setting | **Replaced** by the ground glass's fixed 3×3 grid. |
| Aspect ratio | **Removed.** Always square. |
| JPEG quality, resolution, haptic strength | **Kept in Settings.** |
| RAW format | **Kept in Settings.** The DNG keeps the full sensor frame and is saved as a separate asset beside the square JPEG. This accepts the known pairing split (error 3300) rather than cropping sensor data. |

## 7. Exposure

- **ISO.** Fixed by the roll: box speed plus push/pull.
- **Aperture on iPhone 18 Pro (real).**
  - Hardware: a six-blade iris, f/1.48–f/4.0, on the main camera.
  - Confirmed in the installed iOS 27.2 SDK headers:
    - `setExposureModeCustom(lensAperture:duration:iso:completionHandler:)`
    - `AVCaptureDevice.autoLensAperture` / `currentLensAperture`
    - per-format `minLensAperture`, `maxLensAperture` and `recommendedLensApertureStops`
    - `supportsExposureModeCustom(lensAperture:duration:iso:)`
    - `automaticallyAdjustsLensAperture`
  - **The wheel's stops are `recommendedLensApertureStops`.** These are Apple's calibrated
    positions.
  - **The readout shows `lensAperture`**, the physical position, which may differ slightly from
    the requested value.
- **Aperture everywhere else, including the Duo (fixed f/1.6).**
  - **(Owner: simulate, labelled.)** The wheel drives the existing depth-matte blur
    (`CameraManager.separate(_:matte:aperture:)`).
  - The readout marks it as simulated: a hollow ƒ and "SIM".
  - The blur applies to the photo at capture, as it does today. It is not shown live.
  - **A simulated aperture never changes exposure or the meter (my call).** It is a depth
    effect only, and the SIM label says so. Faking the darkening would mean moving ISO, which the
    roll fixes, or lying about exposure.
- **Shutter wheel A (aperture priority).**
  - Pass `autoExposureDuration` with the chosen aperture and the roll's ISO.
  - On a fixed-aperture phone this is simply auto exposure at the roll's ISO.
- **Validation.**
  - Every combination is checked with `supportsExposureModeCustom(...)` against the active format
    before it is set.
  - Unsupported combinations are skipped (the wheel won't land on them), never sent to the camera.
  - The setter throws `NSInvalidArgumentException` otherwise. This is the same class of crash as
    the old photo-quality bug.
- **Build requirements.**
  - Build with the iOS 27.x SDK (Xcode 27.1+). This is also required for the Duo.
  - The deployment target stays at iOS 17 (my call).
  - Real aperture and the Duo layout APIs sit behind `#available(iOS 27…)`.

## 8. Constraints

- **The four architectural constraints in `HANDOVER.md` hold.**
- **Haptics need a real device to verify.** Their *wiring* must be tested, meaning each control
  emits its own pattern at the right moments. Their *feel* is judged on glass by the owner.
- **Test hardware (owner): a physical iPhone Duo.** It is the primary device for feel, haptics
  and all three Duo postures. The iPhone Duo simulator covers layout in between.
  - **There is no iPhone 18 Pro available.**
  - The real-aperture path (§7) is therefore built behind a small capability protocol over
    `AVCaptureDevice` and `AVCaptureDevice.Format`, and fully unit-tested with fakes:
    - stop lists
    - min and max limits
    - `supportsExposureModeCustom` rejections
    - the physical value differing slightly from the requested one
  - It stays marked **unverified on hardware** until an 18 Pro is available.
  - On the Duo, every aperture path runs as SIM.
- **The source list is manual.** New source files must be added to `project.pbxproj` by hand.
- **The Duo and the variable aperture are new hardware.** API names taken from blogs (not the
  SDK) must be checked against the SDK before use. The ones in §7 are already verified.

## 9. Left to the builder

- The exact visual design of each control within §6.3–6.4. The prototype in
  `design/prototypes-4.html` is a starting point, not a specification.
- The Core Haptics pattern parameters, tuned on device.
- Recording or sourcing the mechanism sounds.
- The internal structure of the new UI layer, and the order in which old code is deleted.
- The Shelf's visual design.

## 10. How we know it's done

- On the owner's physical iPhone Duo, in all three postures, and on its outer screen, the owner can load a roll, shoot it out with crank-and-release, rewind,
  and find the roll as an album in Photos.
- Each of the seven controls is recognisable by feel alone, with eyes closed.
- On an iPhone 18 Pro, turning the aperture wheel physically changes the iris. On every other
  phone, the readout says SIM.
- No exposure combination can crash the app. Tests check the validation rule.
- There are no landscape code paths. The removed files are gone, and the suite is green.
