# Latitude 2 — Design

Date: 2026-11-29
Status: the owner's ten decisions are recorded in §19; awaiting the owner's approval of the document
Mockups: `design/latitude-2-depth.html` (camera and seven screens), `design/latitude-2-editor.html` (editor, film library, Duo settings)
Research: `docs/research/2026-11-29-pro-camera-apps.md`, `2026-11-29-photo-editing-apps.md`, `2026-11-29-colour-pipeline-feasibility.md`

Marks used below: **[owner]** the owner decided this in conversation. **[call]** my decision, listed again in §18 for checking. **[decided]** the owner decided this on 2026-11-29 by accepting the recommendation, recorded in §19.

## 1. Intent

Rebuild Latitude Cam from the ground up as one app that is both a pro manual camera and a full photo editor **[owner]**.

The research found one gap that runs through the whole category: trust. The top complaint about camera apps is that the preview does not match the saved file. The top complaints about editors are subscriptions, looks that are baked in, and edits locked in one app. Almost no app joins camera and editor properly.

Latitude 2 answers that with three things no app in the studies does together:

1. One renderer draws the viewfinder, the editor and the saved file.
2. Every frame keeps an untouched negative and a recipe, so any frame can be developed again with any film.
3. Colour accuracy is stated as a measured number, not claimed.

## 2. Goals

- Use everything Apple gives a third-party app: sensor RAW, ProRAW at 48 MP, bracketed RAW, depth, HDR gain maps, the HDR screen, the Camera Control button **[owner]**.
- Full manual control with honest readouts: when the phone refuses a setting, the control says so.
- A complete editor: twelve tool groups (§11) and a library of film stocks (§9) **[owner]**.
- Liquid Glass throughout, with depth and controls that feel physical **[owner]**.
- Every iPhone the minimum iOS supports gets the whole app. The open Duo gets its own layouts, with the camera controls on the right and switchable to the left **[owner]**.
- No control or text overlaps another, every touch target is at least 44 pt, and the picture is never cropped or stretched in the viewfinder **[owner]**.

## 3. Non-goals for this project

- Video. Latitude 2 is a stills app **[call]**.
- Merging many frames for low noise. Adobe's Project Indigo ships this free; matching it is very large work for parity at best **[call]**.
- Generative AI of any kind **[call]**.
- Cloud sync, accounts, sharing feeds **[call]**.
- A custom demosaic. Apple's decoder is used (§7.2), with a classic non-ML option **[call]**.

## 4. Anti-goals

These would make it a failure even if it runs:

- A viewfinder that shows something the file will not contain.
- A look that cannot be changed after the shot, or an export that replaces the original.
- A colour-accuracy or "authentic film" claim with no measurement behind it.
- A "no processing" claim on a 48 MP file. Apple's ProRAW is already merged and processed.
- A control placed in the bottom 34 pt home-bar area, or under the camera cut-out.

## 5. What exists today, and what happens to it

The current app (about 20,000 lines of Swift, 23 test files) applies film looks as stock Core Image filters over Apple's already-processed 8-bit photo. The RAW file is saved but never gets the look, the look cannot be re-opened, and grain and glow change size between the preview and the 48 MP photo. Full findings are in §1 of the feasibility study.

- Latitude 2 is a new app target in the same repository, built beside the current app, which stays shippable until Latitude 2 replaces it **[call]**. It ships as an update to the current app, under the same listing, and keeps the user's rolls and photo history **[decided]**.
- Carried over, because they are tested and correct: `ExposureResolver`, `DeviceApertureCapability` (including the auto-ISO fallback for cameras that cannot lock ISO), `Roll` and `RollStore`, `MechanismHaptics`, the hinge and cut-out reading in `WaistLevelLayout`, and the Photos export path in `PhotoExporter`.
- Not carried over: the Core Image look pipeline (`FilmProfiles`, `PreviewEngine`), all current viewfinder decks, and the Waist Level screen with its ten camera styles, which are dropped **[decided]**.
- The Waist Level fixes made on `design/waist-level` after commit `589a982` are uncommitted. They include the auto-ISO fallback above, so they must be committed before this work starts.

## 6. Platform

- Minimum iOS 26, because Liquid Glass needs it. The current app targets iOS 17, so phones that stop before iOS 26 stay on the current version **[decided]**.
- Swift 6 language mode for the new target, SwiftUI for screens, Metal for the renderer **[call]**.
- Layout classes, reusing today's: phone, Duo folded (treated as a large phone), Duo unfolded (951 × 669 pt on the owner's device).
- Small phones without a home bar (375 × 667 pt) are supported and get every control.

## 7. The negative

### 7.1 What is saved with each frame

| Layer | Source | Note |
|---|---|---|
| Sensor RAW | Bayer DNG, about 12 MP | The untouched data. Apple offers nothing larger to other apps. |
| ProRAW 48 MP | Linear DNG | Already merged and processed by Apple. Used for detail. |
| Depth | Depth data and mattes where the lens has them | For masks. |
| HDR gain map | Written at develop time | ISO 21496-1. |
| Recipe | Text, versioned | Every edit and the film, as data. |

Each layer has a switch in Settings. A layer the phone cannot record is shown greyed out with the reason.

Bracketed RAW (three frames) is an option, off by default. The frames are stored only. Developing uses the middle frame, and combining them is out of scope, because it is merging by another name **[call]**.

### 7.2 Developing

- The look is developed from the sensor RAW by default, through `CIRAWFilter` with its default look switched off so the output is linear **[call]**. A setting chooses Apple's classic decoder over the machine-learning one.
- When the user picks ProRAW as the source, the same graph runs on it and the screen says the file was merged by Apple.
- The saved photo defaults to 12 MP from the sensor RAW, with 48 MP from ProRAW one tap away on the camera and in export **[decided]**.

### 7.3 What happens at the shutter

- Every back lens is in scope. The front camera is not, in this project **[call]**.
- Capture is never blocked. Where a lens or zoom gives no sensor RAW, the negative is ProRAW if the phone has it, and otherwise the best processed file the camera offers. Such a frame is marked "processed negative" on the negative screen, and can still be re-developed, with less latitude **[call]**.
- A developed photo is written straight away with the roll's film, so the frame is in Photos at once **[call]**.

### 7.4 Where it is stored

- The developed photo goes to Apple Photos with the RAW attached as it is today, plus the recipe in `PHAdjustmentData`.
- The app also keeps its own store of negatives and recipes, because Photos holds only one edit record per photo and other apps cannot read it **[call]**.
- Re-developing therefore works inside Latitude only. This is stated in the app, not hidden.
- Latitude's store is the truth for negatives **[call]**. Deleting or editing the photo in Apple Photos does not touch the negative. The roll shows such a frame as "not in Photos" and offers to export it again or delete the negative.
- The store is included in the phone's backup and is never cleaned up automatically. A full frame with both RAW layers is roughly 100 MB, so the storage screen shows the space each roll uses and lets the user delete a roll's negatives or one layer of them **[call]**.
- The store's design and this reconcile logic belong to phase 1, not phase 4.

### 7.5 The recipe

A versioned, ordered list of the tool settings in §11 plus the film and its settings. Requirements: it round-trips exactly, an older recipe opens in a newer app, and an unknown field is kept, not dropped. Copy, paste and named recipes all move this one value.

## 8. One renderer

One Metal render graph in 16-bit half-float, linear light, wide gamut. It has three callers: the viewfinder, the editor and the export.

Order of stages **[call]**:

1. Source to linear camera colour (RAW decode, or the live frame's approximate inverse).
2. Camera profile to the working space (§10).
3. White balance, as a chromatic adaptation.
4. Exposure, then the film's negative stage, halation in linear light, then the print stage (§9).
5. Light and colour tools, mixer and grade.
6. One display transform to SDR or HDR.
7. Grain, sized against the frame, not pixels.
8. Output: screen, or a tiled full-resolution export.

Honest limit: Apple gives no linear live feed, so the viewfinder runs the same graph on an approximation. The still is exact and the viewfinder is close. The camera shows a match figure, measured by comparing the last live frame with the developed still.

Targets, to be confirmed on devices: viewfinder under 8 ms a frame, develop for screen under 100 ms, 48 MP export under 5 s. They apply to the two newest iPhone generations. Older phones get every feature and may be slower, and all full-size work is tiled so it fits their memory **[call]**.

## 9. Film

### 9.1 The library

21 stocks in five families, as in the editor mockup: colour negative (8), cinema (2), slide (4), black-and-white (5), instant (2). The table of stocks, characters and the real films they are modelled on is in `design/latitude-2-editor.html`.

### 9.2 What a stock is

A stock sets together: colour balance, contrast curve per layer, saturation, shadow and highlight tint, fade, grain amount and size, and halation. Picking a stock sets its own grain and halation, which the user can then change. Strength blends from none to full. Push and pull shift exposure, contrast and grain together.

### 9.3 Two stages of fidelity

- **Stage A, ships first.** Each stock is a parameter set plus a baked lookup table, tuned by eye. This is what the mockup shows. The app describes these as "in the style of", never as a match. A family is accepted when the owner has judged it on their own photographs on the Duo, including skin, foliage, sky and night scenes **[call]**.
- **Stage B.** Each stock is fitted to published sensitometric curves and checked against a colour chart shot through the real film. Only a stock that has passed is described as modelled on a named film.

### 9.4 Names

The app's stock names are invented. A real film's name appears only after that stock has passed stage B and the name has been cleared for use **[decided]**. The open-source spektrafilm model is a reference only: its licence does not allow its code or profiles in an App Store app.

### 9.5 Rolls

A roll is a group of frames with a default film. Because every frame keeps its negative, the film can be changed for any frame at any time, and a whole roll can be re-developed in one step. This replaces the earlier rule that a stock cannot change mid-roll **[call]**.

`Roll` and `RollStore` are carried over with two changes: the film is a default, not a lock, and a roll's length becomes optional, with no length as the default. The wind-on mechanic belongs to Waist Level and follows open decision 1. Rolls from the current app are kept and shown **[call]**.

## 10. Colour

- A camera profile per iPhone model and lens, fitted from photos of a 24-patch colour chart, replaces the generic matrices.
- The app reports the average and worst colour error (CIEDE2000) for the profile in use. Until a model has been measured, the figure is blank and the profile is marked "not calibrated".
- White balance is real Kelvin and tint, with a grey-card reading, saved with the negative.
- The Colour screen shows pictures on neutral grey. Everywhere else uses the dark glass.
- The owner's Duo is measured first, then the current Pro iPhone **[decided]**.

## 11. The editor

Twelve groups in a sideways-scrolling row, the picture above, the active group's controls below, and a fixed bottom row.

| Group | Tools |
|---|---|
| Film | Stock, strength, grain, grain size, halation, fade, push and pull |
| Light | Exposure, contrast, highlights, shadows, whites, blacks |
| Curve | Five-point curve for all channels and for red, green, blue |
| Colour | Temperature, tint, vibrance, saturation |
| Mixer | Eight colours, each with hue, saturation, brightness |
| Grade | Wheels for shadows, midtones, highlights; balance |
| Detail | Sharpen, clarity, texture, dehaze, noise reduction, colour noise |
| Optics | Lens correction, fringe removal, distortion, vignette, vignette midpoint |
| Crop | Original, square, 2:3, 4:5, 9:16; straighten; flip; rotate; perspective |
| Masks | By brightness, colour, depth, subject, brush. The local tools apply inside a mask (below) |
| Effects | Light leak, dust and scratches, film border, date stamp, glow |
| Retouch | Heal, clone, dust removal, brush size |

Always present: undo, redo, hold to compare with the unedited picture, copy and paste a recipe, named recipes, reset.

Behaviour:

- Double-tap a control to reset it.
- The picture keeps its 4:3 shape on screen. Crop is shown as a window over the dimmed picture and is applied only at export.
- Each tool is a sheet of glass over the picture. A sheet opened from another sits in front of it, and a swipe down goes back.
- Hue, saturation and brightness edits in Mixer are done in a perceptual space (OKLCH), so changing a colour's hue does not change its brightness **[call]**.
- Inside a mask the local tools work: Light, Colour, Curve, and Detail's clarity, texture, dehaze and sharpen. Film, Crop, Effects, Optics, Mixer, Grade, noise reduction and grain stay whole-picture **[decided, owner 2026-12-12]**.
- Subject masks use Apple's on-device recognition and are labelled as such in the app. Apple has no dust finder, so automatic dust removal measures the picture for small specks and is labelled "Found by measuring the picture. Nothing is generated." (owner, 2026-12-12). Nothing generative is used **[decided]**.
- The editor also opens pictures from the Photos library and RAW files from other cameras. They get every tool, but not the full negative, and the app says so **[decided]**.

## 12. The camera

### 12.1 Layout

- The viewfinder is the true 4:3 frame, never cropped or stretched. Behind it is a dim blur of the scene.
- A glass dial rises from the bottom edge. Five keys sit inside it: shutter, ISO, aperture, focus, white balance. The lit key is the one the dial sets.
- The release is a lens in the dial's hub. It shows a magnified centre of the picture.
- A meter on the left edge plots the scene's tones in stops. A line marks the sensor's limit, and anything above it is red and counted as a percentage of the frame.
- A status pill at the top shows the film, the frame count and what is being saved.
- Five depth layers, back to front: picture, readings, status, dial, lens. Nearer layers are brighter and move more with tilt.

### 12.2 Controls

| Control | Touch | Feel | When refused |
|---|---|---|---|
| Dial | Drag along the ring; a flick keeps it turning | Tick each third stop, firmer at full stops, a wall at the ends | Stops at the last accepted value |
| Shutter, ISO, aperture | Tap the key, turn the dial | A click as the key lights | The key shows the automatic value and an AUTO mark |
| Focus | Tap FOCUS, turn; the last stop is autofocus | Tick at each marked distance | None found |
| White balance | Tap WB, turn; or hold the lens on a grey card | Tick each 100 K | Stops at the camera's limits |
| Lens release | Rest to lock exposure and focus, press to shoot | Bump at the lock, snap at the shot | The lens turns red and says why |
| Camera Control button | Slide turns the dial, press shoots | Same ticks | Phones without it use the dial |

Exposure modes follow from which keys are set and which are left on auto. All haptics come from model events through `MechanismHaptics`, as today.

### 12.3 Sizes

- **Standard and large phones.** Frame above, dial below, nothing overlapping. Every control is above the 34 pt home bar.
- **Small phones.** Same dial, lens and five keys. The dial's glass rim covers the bottom edge of the frame, because the screen cannot hold both.
- **Duo unfolded.** The picture takes the full height. The dial is a quarter ring in a bottom corner with the lens in the corner, right by default, switchable to the left by a key in the top corner and by a setting. The meter and reading move to the opposite edge. The side is remembered.
- **An ordinary iPhone held sideways** gets the Duo's corner dial, with the same right and left switch **[decided]**. Its screen is not drawn in the mockups yet.

## 13. Other screens

- **The roll.** A contact sheet of 4:3 frames. A red dot marks lost highlights. Keys: share recipe, develop roll.
- **The negative.** The layers of §7.1 as a stack, each with a switch, and the develop source.
- **Export.** Destinations: web, wide colour, HDR, print. Format, size, how out-of-range colours are fitted, and the amount out of range once rendered. The negative is always kept.
- **First run.** One screen: turn the ring, press the lens, allow the camera. No account.
- **Price.** One payment, no subscription **[decided]**.
- **Settings.** Controls, saved layers, film and develop, display and HDR, storage, haptics and sound, about. On the open Duo it is two panes: categories left of the fold, the chosen category right **[owner]**.

## 14. Visual language

- Apple's Liquid Glass material for every control surface. The mockups imitate it with a blur.
- One accent, amber, for the control in use and the main action. The meter's zone colours are the only other hues.
- Controls spring when pressed. The dial has a knurled rim that turns. The lens sits in a recessed socket.
- Type: the system font; a monospaced face for readings and labels.
- Reduce Motion: no tilt, no flick, no springs. Reduce Transparency: solid dark plates. Increase Contrast: hard edges. VoiceOver: every control has a name and a value, and the dial is an adjustable control.

## 15. Verification

- **Layout.** The checks in the two mockup pages become unit tests on the real layout code: no overlaps, nothing off screen or in the home-bar area, touch targets at least 44 pt, a 4:3 picture, at every size class and with the Duo's controls on each side.
- **One renderer.** A test develops a frame through the editor path and the export path and compares the results.
- **Recipe.** Round-trip and old-version tests.
- **Colour.** The chart measurement is a repeatable script whose output is the figure the app shows.
- **On device.** Each phase ends with the owner's check on the Duo, as now. The Duo is a real phone with cameras, connected to the build machine. The simulator has no camera, so a small set of sensor RAW and ProRAW files shot on the Duo is used as test data for phase 1. They are 14 to 75 MB each, so they stay on the build machine and out of git, and a test that needs one is skipped where the file is absent.

## 16. Phases

This is several projects. Proposed order, each with its own plan **[call]**:

1. Render core and negative: develop a sensor RAW through the graph to a screen-sized image and to an exported file. This phase is a package with no interface; the first screen is phase 2. Plan: `docs/superpowers/plans/2026-11-29-latitude-2-phase-1-render-core.md`.
2. Camera: the new viewfinder, dial, lens, meter and capture of all layers. Built as three plans (builder's call): 2A the live picture, meter and layout, 2B the working controls, 2C capture. The new app is its own Xcode project in `Latitude2/`, generated by xcodegen, installed beside the current app until it replaces it. Plan 2A: `docs/superpowers/plans/2026-11-30-latitude-2-phase-2a-live-camera.md`. Plan 2B: `docs/superpowers/plans/2026-11-30-latitude-2-phase-2b-controls.md`. Capture is split again (builder's call): 2C the capture pipeline, `docs/superpowers/plans/2026-12-03-latitude-2-phase-2c-capture.md`; 2D the exposure extras (long exposures, tint and grey card, RAW metering, the match figure), `docs/superpowers/plans/2026-12-04-latitude-2-phase-2d-exposure-extras.md`.
3. Editor, first half: Film (stage A), Light, Colour, Curve, recipes, undo. Split (owner, 2026-12-03): 3A the editor and its tools (Light, Colour, Curve, recipes, undo, saving to Photos) with Neutral 200 only, `docs/superpowers/plans/2026-12-03-latitude-2-phase-3a-editor-tools.md`; 3B the film library, tuned with the owner on their photos, `docs/superpowers/plans/2026-12-03-latitude-2-phase-3b-film-library.md`.
4. Library: roll, negative screen, export, first run, settings. Built first in part (owner, 2026-12-03): 4A the gallery and settings, `docs/superpowers/plans/2026-12-03-latitude-2-phase-4a-gallery-settings.md`; 4B the negative, export, the roll's keys and first run, `docs/superpowers/plans/2026-12-04-latitude-2-phase-4b-negative-export-first-run.md`.
5. Colour measurement and the first calibrated phones. Built before phase 9, which needs it (owner, 2026-12-12): a 3×3 matrix per lens fitted from a ColorChecker Classic by a repeatable Mac script, `latitude-chart`, with the profiles shipped in the app, `docs/superpowers/plans/2026-12-12-latitude-2-phase-5-colour.md`.
6. Editor, second half: Mixer, Grade, Detail, Optics, Crop, Effects. Split (builder's call), each plan finishing whole groups: 6A Mixer and Grade, `docs/superpowers/plans/2026-12-04-latitude-2-phase-6a-mixer-grade.md`; 6B Detail and Optics, `docs/superpowers/plans/2026-12-04-latitude-2-phase-6b-detail-optics.md`; 6C Crop, `docs/superpowers/plans/2026-12-05-latitude-2-phase-6c-crop.md`; 6D Effects, `docs/superpowers/plans/2026-12-05-latitude-2-phase-6d-effects.md`.
7. Masks and Retouch. Split (builder's call): 7A masks by brightness, colour and brush, `docs/superpowers/plans/2026-12-12-latitude-2-phase-7a-masks.md`; 7B subject and depth masks, using Apple's on-device recognition and labelled in the app, with depth saved at the shutter with HEIF and JPEG shots on the 1× lens only, because Apple gives no depth with a RAW (owner, 2026-12-12), `docs/superpowers/plans/2026-12-12-latitude-2-phase-7b-subject-depth.md`; 7C Retouch (heal, clone, dust removal, brush size), nothing generative: spots placed by a tap with the source picked automatically, and dust found by measuring the picture (owner, 2026-12-12), `docs/superpowers/plans/2026-12-12-latitude-2-phase-7c-retouch.md`.
8. HDR. Split (owner, 2026-12-12): 8A the HDR develop and export, a HEIF with an ISO 21496-1 gain map whose base is the normal picture and whose highlights alone go brighter, `docs/superpowers/plans/2026-12-12-latitude-2-phase-8a-hdr-export.md`; 8B HDR on the phone's screen in the editor and viewfinder, and Settings' Display and HDR with one switch, "HDR on screen", on by default (owner, 2026-12-12; the gallery, frame viewer and loupe stay SDR), `docs/superpowers/plans/2026-12-12-latitude-2-phase-8b-hdr-screen.md`.
9. Film stage B. First round (owner, 2026-12-12): 1–2 colour negatives, flat lab TIFF scans, per-layer data-sheet curves plus a fitted sensitivity and dye matrix, passing at mean ΔE2000 ≤ 3 and worst ≤ 6, `docs/superpowers/plans/2026-12-12-latitude-2-phase-9-film-stage-b.md`.
10. Opening photos not shot in Latitude: an import screen and a second input path into the renderer. From the Photos library only, one roll per import, any file Apple can decode, saved edits written as new photos (owner, 2026-12-13), `docs/superpowers/plans/2026-12-13-latitude-2-phase-10-import.md`.

## 17. Left to the builder

- The Metal shader structure, tiling and caching.
- The recipe's exact field names.
- The store's file layout on disk.
- Animation curves and haptic strengths, within the descriptions above.
- How the viewfinder's approximate inverse is built.

## 18. Calls I made (please check)

1. Stills only; no video.
2. No multi-frame merging.
3. No generative AI.
4. No sync or accounts.
5. Apple's RAW decoder, not a custom one, with a classic non-ML option.
6. A new app target beside the current app, in the same repository.
7. Swift 6, SwiftUI and Metal.
8. Sensor RAW is the default develop source.
9. Latitude keeps its own store of negatives as well as writing to Photos.
10. The order of render stages in §8.
11. The film can change mid-roll, reversing the Waist Level spec.
12. Mixer edits in OKLCH.
13. Nine phases in the order of §16.
14. Bracketed RAW is stored only, never combined.
15. All back lenses, no front camera; capture never blocked; a frame with no RAW is a marked "processed negative".
16. A developed photo is written to Photos at the shutter.
17. Latitude's store is the truth for negatives, is backed up, and is never cleaned automatically.
18. Speed targets apply to the two newest iPhone generations.
19. Stage A film looks are accepted by the owner's eye on their own photographs.
20. Rolls keep an optional length, and old rolls are kept.

## 19. Decisions the owner made (2026-11-29)

The owner accepted the recommendation on each.

1. **The current app's screens.** Waist Level and its ten camera styles are dropped.
2. **Minimum iOS.** iOS 26.
3. **Default saved size.** 12 MP from untouched sensor data, with 48 MP one tap away.
4. **Pricing.** One payment, no subscription.
5. **Real film names.** Only after a stock passes stage B and the name is cleared.
6. **Phones to measure first.** The Duo, then the current Pro iPhone.
7. **Sideways iPhone.** Gets the corner dial.
8. **Photos not shot in Latitude.** The editor opens them, in a later phase.
9. **Same app or a new one.** An update to the current app.
10. **Machine learning for masks.** Apple's on-device recognition is allowed and labelled. No generative AI.
