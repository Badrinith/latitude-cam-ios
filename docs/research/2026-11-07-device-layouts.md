# Device layouts for Waist Level: iPhone SE to iPhone Duo (research, 2026-11-07)

Scope: read-only research for laying out camera controls on every iPhone that runs iOS 26/27, up to the iPhone Duo (iOS 27.1 SDK).
Confidence tags: **[A]** Apple primary source, **[S]** secondary/community source, **[M]** from memory, not re-verified today, **[?]** unknown / conflicting.

## 0. What the repo has today

- `WaistLevelLayout.open(size:division:occlusions:)` is the only layout function. It is the *open Duo* layout: square frame on the left (side = min(height, width - 240)), panel from the crease rightwards, `panelContentTop` pushed below any occlusion that hits the panel.
- `WaistLevelScreen` calls only `open`. It reads `geo.reservedRegions(kind: .division).first` and `.occlusion` under `#available(iOS 27.1, *)`; below 27.1 it passes none. There is no iPhone (portrait stack), half-fold, or outer-display path in code yet, only in spec 6.5.
- The screen uses `.ignoresSafeArea()` on the whole view. Controls are scaled by `u = clamp(min(w/280, h/640), 0.6...)` inside `ControlPanel`.
- Accessibility today: labels on the dials/release (`accessibilityLabel`), `.isButton` on the release. No `accessibilityAdjustableAction`, no `accessibilityReduceMotion` use found by grep.
- Spec 6.6 says "no orientation handling" because the frame is square. Caveat found below: on the inner display in *portrait* the side-by-side layout gives a frame of only ~386 to ~430 pt wide next to a 240 pt panel, wasting the height.
- Spec says 6.8: Camera Control half-press/full-press via `AVCaptureEventInteraction` (not yet built), slide adjusts last-touched wheel.

## 1. Screens

### 1.1 Table (points, scale)

Points/scale: ios-resolution.com and iosref.com agree except the Duo inner display (see note).
Safe-area values come from useyourloaf (16 and 17 families) and Apple/iosref where noted; everything else is flagged.

| Device | Points (W x H) | Scale | Pixels | Diag / PPI | Portrait safe area (T/B/L/R) | Landscape safe area (T/B/L/R) | Size class portrait / landscape |
|---|---|---|---|---|---|---|---|
| iPhone SE 3rd gen | 375 x 667 | 2x | 750x1334 | 4.7" / 326 | 20 / 0 / 0 / 0 [M] (home button, status bar 20) | 0 / 0 / 0 / 0 [M] | C x R / C x C [M] |
| iPhone 13 mini | 375 x 812 | 3x (native 2.88x) | 1080x2340 | 5.4" / 476 | 50 / 34 / 0 / 0 [M] (notch) | 0 / 21 / 50 / 50 [M] | C x R / C x C [M] |
| iPhone 16e | 390 x 844 | 3x | 1170x2532 | 6.1" / 460 | 47 / 34 / 0 / 0 [M] (notch, not Dynamic Island) | 0 / 21 / 47 / 47 [M] | C x R / C x C [M] |
| iPhone 17e | 390 x 844 | 3x | 1170x2532 | 6.1" / 460 | not published; assume same as 16e [?] | same [?] | C x R / C x C [M] |
| iPhone 16 | 393 x 852 | 3x | 1179x2556 | 6.1" | 59 / 34 / 0 / 0 [S] | 0 / 21 / 59 / 59 [S] | C x R / C x C [S] |
| iPhone 16 Plus | 430 x 932 | 3x | 1290x2796 | 6.7" | 59 / 34 / 0 / 0 [S] | 0 / 21 / 59 / 59 [S] | C x R / **R** x C [S] |
| iPhone 17 | 402 x 874 | 3x | 1206x2622 | 6.3" | 62 / 34 / 0 / 0 [S] | 20 / 20 / 62 / 62 [S] (a different source gives 0 / 21 for the 16 Pro, same size) | C x R / C x C |
| iPhone 16 Pro | 402 x 874 | 3x | 1206x2622 | 6.3" | 62 / 34 / 0 / 0 [S] | 0 / 21 / 62 / 62 [S] | C x R / C x C [S] |
| iPhone 17 Pro | 402 x 874 | 3x | 1206x2622 | 6.3" | 62 / 34 / 0 / 0 [S] | 20 / 20 / 62 / 62 [S] | C x R / C x C |
| iPhone Air | 420 x 912 | 3x | 1260x2736 | 6.5" | 68 / 34 / 0 / 0 [S] | 20 / 29 / 68 / 68 [S] | C x R / C x C (assumed; 420 < 430) [?] |
| iPhone 16 Pro Max | 440 x 956 | 3x | 1320x2868 | 6.9" | 62 / 34 / 0 / 0 [S] | 0 / 21 / 62 / 62 [S] | C x R / **R** x C [S] |
| iPhone 17 Pro Max | 440 x 956 | 3x | 1320x2868 | 6.9" | 62 / 34 / 0 / 0 [S] | 20 / 20 / 62 / 62 [S] | C x R / **R** x C |
| iPhone 18 Pro / Pro Max | 402x874 / 440x956 | 3x | as 17 Pro / Pro Max | 6.3" / 6.9" / 460 | assume as 17 Pro / Pro Max [?] | same [?] | same |
| **iPhone Duo, outer** | **466 x 678** | 3x | 1398x2034 | 5.4" / 460 | asymmetric; vertical bar on trailing edge reports **84 pt trailing, 0 leading** (simulator observation) [S]. Numbers for top/bottom not published. | Rotated: bar is still on the side, so left inset is added in landscape [S] | **C x R** portrait / **C x C** landscape [S] |
| **iPhone Duo, inner** | **626 x 890** (3x, ios-resolution.com) **or 669 x 951** (~2.81x, iosref.com) **[? conflict]** | 3x / 2.81x | 1878x2670 | 7.6" / 430 | not published; asymmetric, handle each side separately [A] | Inner display **ignores supported interface orientations**; it rotates in place [A] | **R x R** full screen; Split View 50/50 expected C [S, unverified] |

Notes on the table:
- Display Zoom on iPhones (ios-resolution.com): Pro/17e class shows 320 x 693 "Zoomed". Zoom shrinks the point grid on the same panel, so layouts must not hard-code 402/440.
- Duo inner conflict: both sources agree on 1878 x 2670 px and 430 ppi. 626 x 890 is 1878/3; 669 x 951 is 1878/2.81 (iosref footnote "native scale ~2.81x"). Neither is Apple primary. **Do not hard-code**; design for a width window of ~620 to 670 and read `geo.size` at runtime. Apple says the inner display is 50% larger than the 18 Pro Max and "both displays share the same aspect ratio" [A, newsroom]; the sources above give roughly 2:3 outer and 3:4 inner, so the "same ratio" wording is loose. A third-party piece puts the outer ratio at ~1.45 and the inner at ~1.42.
- Which of these models run iOS 26/27 is not something I could confirm from Apple today. iOS 26 dropped XS/XR. SE 3 and 13 mini are not on the iOS 26 drop list as far as I know [M]; whether either stays on iOS 27 is **unverified**. Check Apple's iOS 27 compatibility page before cutting them.

### 1.2 Dynamic Island, Camera Control, corner radii

| Item | What I could establish |
|---|---|
| Dynamic Island size | **No source fetched gave it.** From memory: ~126 x 37 pt, top-centre, ~11 pt from the top on 14 Pro onwards [M]. 16/17 Pro are ~125 x 37 [M]. Treat as unverified and **read it at runtime**: on 27.1, `reservedRegions(kind: .occlusion)` returns the camera region; Apple says the outer-display region "expands into the Dynamic Island for Live Activities" [A]. |
| Duo outer camera | A single corner cut-out, always present, vertically aligned with the controls on the side; the occlusion frame is "scoped to the corner, not a full-width band" [A forum reply, S]. |
| Duo inner camera | Under-display, hidden until the camera is active; an `.occlusion` region that is **inactive by default** and active while capturing [A, S]. Use `.includeInactive` so the layout does not jump when the camera starts (see 2.3). |
| Camera Control position | Right-hand edge in portrait, lower half, a bit below the midpoint: ~43 mm from the bottom edge, ~17 mm long, ~3 mm wide (hands-on measurement, iPhone 16) [S]. In landscape it is on the top-edge (or, held with the camera on the left, the bottom-edge) of the long side, which reviewers call awkward to reach [S]. iPhone Air and Duo: **position not confirmed**. 16e/17e: I believe no Camera Control (16e has an Action button) [M]. SE 3 / 13 mini: none. |
| Camera Control overlay | The system overlay and its labels "occupy the screen area adjacent to the Camera Control in both portrait and landscape"; Apple says to keep UI out of that area, maximise the viewfinder, and not duplicate sliders/toggles that the overlay is showing [A, HIG Camera Control]. |
| Display corner radius | Apple does not publish it. Community values stop at 55 pt for iPhone 14 Pro / Pro Max [S, ScreenCorners]; 16/17 Pro are larger, number unverified. Use `ContainerRelativeShape` / safe-area insets and keep controls at least ~16 pt inside the corner arc rather than using a number. |
| Status bar | 54 pt on iPhone 17 family (useyourloaf) [S]; 20 pt on SE. |

### 1.3 Duo APIs (iOS 27.1 SDK)

Apple primary: HIG "Designing for iPhone Duo" (new page, 2026-09-09) and "Preparing your app for iPhone Duo". Everything about exact signatures below that is not in those two pages comes from GitHub samples and blog posts built on the 27.1 beta SDK.

- **Build SDK matters.** "When you build with Xcode 26 and earlier, your app doesn't extend under the status bar and camera." Build with the latest Xcode to use the whole screen [A].
- **Size classes.** Compact width for the outer display and regular width for the inner display "give you the fundamentals for every pose" [A]. Don't layout on idiom or orientation [A].
- **Reserved regions** (`GeometryProxy.reservedRegions(kind:options:layoutDirectionBehavior:)`, UIKit `UIView.reservedRegions(kind:options:)`) [A].
  - `.division` is the fold. It is active only while partially folded and inactive when flat. When flat and queried with `.includeInactive`: observed as a 40 pt wide frame with 20 pt margins each side and a zero-width fold line [S, simulator].
  - `.occlusion` is camera hardware (and, per one write-up, the Dynamic Island and window controls).
  - Each region has `frame`, `margins`, `kind`, `identifier`, `isActive` [S]. `frame` includes the margins [S].
  - `.includeInactive` lets you lay out for a region before it becomes active so nothing reflows [S].
  - Read them in the `GeometryReader` body, not cached. They appear after the first layout pass [S].
  - **The outer display, folded, reports no division region** [S]. It does report the outer camera occlusion [A forum].
  - Beta bug report: inside the `UIHingeInteraction` handler `reservedRegions` still returned the pre-move regions. Verify on your build [S, single report].
- **Hinge** (`onHingeChange(isEnabled:_:)` SwiftUI, `UIHingeInteraction` UIKit) [A names; shape from S].
  - Callback gets old/new context; `newContext.hinge` is a `DeviceHinge?` (our spec says `DeviceHingeContext`; the context type wraps it). `hinge` is `nil` on a device that cannot fold, so one code path covers all iPhones.
  - `hinge.status`: `.closed`, `.partiallyOpen`, `.fullyOpen` (UIKit adds `.unknown`; treat as fully open). `hinge.angle` is an `Angle`, 180 degrees when flat.
  - Apple's own guidance: the hinge API is "for interactions and effects, not layout"; use reserved regions and arrangement views for layout [S, relaying Apple session]. **Our spec 6.5 uses `onHingeChange` for posture; keep it only for interaction effects, and derive layout posture from the division region being active.**
- **Half-fold posture**: the division region *is* the signal [S]. Tabletop (fold horizontal) vs book (fold vertical) is told apart by the division frame's aspect: our `open()` already treats only a vertical fold (`height > width`) as a crease. A horizontal division (`width > height`) = tabletop.
- **ArrangementView / UIArrangementViewController**: `.split` (side by side when wider than tall, stacked when taller than wide) and `.overlay` (primary over secondary; splits at the fold when partially open). Don't put one inside a scroll view or navigation split view [A]. A custom `ArrangementViewStyle` can read the division region and place primary/secondary around the fold [S].
- **Vertical bars**: system toolbars/tab bars move to the side on the outer display and on the inner display in landscape; inner portrait keeps horizontal bars [A]. `toolbarVerticalEdge` / `verticalBarEdge` trait report the side. Our camera screen draws its own chrome, so mainly: **do not put controls where the system will put a bar/status/Dynamic Island**; use the 84 pt trailing safe-area inset instead of assuming zero [S].
- **Cameras** [A for the existence, S for details]: `AVCaptureDeviceDirectionCoordinator`, `.builtInOuterUltraWideCamera` (up to 4K/120), `.builtInInnerUltraWideCamera` (1080p/60, under-display). The rear camera is unaffected, which is all Waist Level uses (spec: main camera only).
- **Camera Capture Accessory** (`sceneAccessory(content:)`, `CameraCaptureAccessory`): with the Duo fully open and using the rear camera, show something on the outer display. Not available when folded [A, S]. Possible later: show the frame or roll counter on the outer display.
- **Simulator / testing**: Xcode 27.1 Device Hub can open/close/fold/rotate a simulated Duo [A]. The simulator does not simulate cameras, so the occlusion regions for the inner camera and capture must be tested on hardware [S].
- **Asymmetric safe areas** are called out by Apple: handle each side independently; do not double one inset [A, S].

## 2. Apple HIG guidance relevant to a camera screen

All from the Apple .md pages fetched today (URLs in section 6) unless tagged otherwise.

### 2.1 Hit targets, spacing, reach
- **Accessibility HIG, iOS/iPadOS: default control size 44 x 44 pt, minimum 28 x 28 pt.** Spacing "as important as size": ~12 pt around controls with a bezel, ~24 pt around controls without one. [A]
- Dynamic Type: at least 200% enlargement for text; custom type default 17 pt, minimum 11 pt on iOS. [A]
- Layout HIG: use safe areas, layout margins and size classes, not device type or orientation; "Don't change your app's functionality based on the space it occupies. However, you can change the amount of functionality that's visible onscreen." [A]
- Thumb zones and one-handed reach: **Apple's current HIG has no thumb-zone diagram or numeric reach rule** (the fetched Layout page carries none; the Duo page says only that moving bars to the side keeps controls "within easy reach"). Use the convention: primary, frequent controls in the bottom third and toward the dominant-hand side; infrequent ones (settings) at top. That is a design heuristic [M], not Apple text. Reachability (swipe down) is a system fallback, not a design target.
- Duo HIG: "Avoid extreme layout changes as people fold the device. Move only what's necessary to keep elements visible and easy to tap... favor small adjustments over rearrangement." and "Keep controls consistent across device poses... so people don't have to relearn where actions live." [A]
- Duo HIG: "Make your game playable in every device pose... Prefer changing the aspect ratio over letterboxing". For a camera, the frame is a fixed-ratio square, so the analogue is: scale the frame, don't letterbox it, and move controls into the freed space.

### 2.2 Camera Control
- "Make space for the overlay in the viewfinder." Keep UI outside the overlay area adjacent to the Camera Control in portrait and landscape; the overlay appears over the viewfinder. [A]
- "Minimize distractions in the viewfinder"; don't duplicate sliders/toggles on screen while the overlay shows them. [A]
- Slider vs picker; define prominent values; keep names short; control set can't be changed at runtime; remembers last-used control. [A]
- Implication: the Camera Control sits on the right edge in portrait (lower half). Do **not** park the aperture or shutter wheels flush to the right bezel in the lower half in portrait; keep them inside the frame's side gutters (spec 6.3 already puts them at the frame's sides). For landscape the Camera Control is at the top or bottom of the long side, so keep the landscape right/top edge near it clear. Because Waist Level's frame is square and viewed from above, the practical rule is: keep ~56 to 72 pt of lateral clearance on the right edge in the zone ~30 to 60% from the bottom for the overlay label.

### 2.3 Landscape and rotation
- Size classes, not orientation. On iPhone, landscape is compact height; Plus/Max/Pro Max become regular width. [A, S]
- Spec 6.6 ("no orientation handling") is compatible with this **only if** the layout is fully derived from `geo.size` + safe area, never from `UIDevice.orientation`. Keep capture rotation on `RotationCoordinator` (already planned).
- On the Duo inner display, interface orientation locks are ignored and the screen rotates freely, so *both* portrait (626 x 890) and landscape (890 x 626) must work. [A]

### 2.4 Reduce Motion
- HIG Accessibility: when Reduce Motion is on, reduce automatic and repetitive animations including zooming, scaling and peripheral motion; tighten springs; make animations track gestures directly; avoid animating z-depth changes; replace x/y/z transitions with fades; avoid animating into and out of blurs. [A]
- HIG Motion: motion must be optional; supplement with haptics and audio; avoid motion on frequent interactions; let people cancel motion. [A]
- For us: the self-turning shutter wheel on **A** (spec 6.4), the light that shifts with phone attitude (Core Motion), the crank/rewind spins, and any posture-change animation of the controls should be gated on `accessibilityReduceMotion`: jump (or cross-fade) to the value, freeze the attitude light at a fixed direction, and snap controls to the new fold layout. Keep the *user-driven* rotation (it tracks the finger, which is allowed).

### 2.5 VoiceOver for custom dials
- HIG VoiceOver: label all key custom elements, keep labels current, group related elements, announce layout changes. [A]
- Adjustable pattern (Apple accessibility docs, not in the HIG page; standard API) [A/M]: for each rotating dial expose `accessibilityLabel` ("Shutter speed"), `accessibilityValue` ("1/250") and `.accessibilityAdjustableAction { increment/decrement }` (trait `.adjustable`), so a swipe up/down steps one detent. The value must be the engineering value ("f/5.6", "AF"), not an angle.
- The crank, release, loupe and rewind are not dials in VoiceOver terms: make them buttons with `accessibilityAction`, because a full 360-degree rotate gesture is not usable. A "Wind on" action that performs the whole crank, and a "Rewind" action, satisfy "offer alternatives to gestures". [A, HIG Accessibility] Spec 6.8 says the crank is never automated; a VoiceOver custom action is a *user-invoked* alternative, not automation. **Needs a product decision.**
- Half-press/full-press on the release has no VoiceOver equivalent: a plain activate = full press; add a custom action "Lock focus and exposure".
- Post an `AccessibilityNotification.LayoutChanged` when the layout changes between poses so VoiceOver re-reads the new arrangement.
- Today's code has labels only on some elements, no adjustable actions; this is a gap regardless of device size.

## 3. How good camera apps adapt (patterns to copy in spirit)

Sources are thin here; most of this is description of documented behavior, not teardown.

- **Apple Camera on a larger iPhone**: viewfinder fills; the shutter/mode controls stay in the thumb zone at the bottom; secondary controls (flash, timer, etc.) are near the top or in an expandable row; the Camera Control provides zoom/exposure. Compact-height landscape: controls move to the side strip nearest the thumb (shutter at the trailing edge). [M]
- **Samsung Flex Mode**: partially folding "shifts the viewfinder to the top of the screen and frees up the bottom for controls"; the same phone, same controls, rearranged by half. Also **Capture View**: a strip of recent shots beside the viewfinder (Fold, One UI 8+). [S, Samsung support pages, SamMobile]
- **Android developer guidance (tabletop / book)**: tabletop = hinge horizontal and half open; **viewfinder above the fold, controls below it**; book = hinge vertical, can be used for photography "to capture a different aspect ratio while taking pictures hands-free"; on dual-screen devices use tabletop/book layouts even when flat; don't place controls too close to the hinge because they are hard to reach. [A, developer.android.com]
- **Pixel Fold**: its camera tabletop layout is poorly documented in what I could fetch. Reports suggest a "dual-screen" mode (one screen viewfinder, the other controls) existed in a teardown but was not enabled, and a tabletop feature is on the Pixel 10 Pro Fold. Treat as unconfirmed. [S]
- **Patterns worth copying in spirit**:
  1. The posture decides the *axis* of the split: fold horizontal -> viewfinder top, controls bottom; fold vertical -> viewfinder one side, controls the other. (Our spec 6.5 already does this.)
  2. The control *set* never changes between postures; only position does (Apple's Duo HIG says the same).
  3. Leave the fold's dead zone empty; don't straddle it with an interactive control. (Both Apple's division margins and Android's `occlusionType` say this.)
  4. Use the freed space for state, not new features (Samsung's Capture View is the one extra; our equivalent is the roll counter / last frame thumbnail).
  5. Keep the primary action (release) where the thumb already is in the previous posture.
  6. On the outer Duo display (wide, short, controls on a side bar), put the strip of controls on the trailing edge, which matches Apple's vertical-bar logic, and the Dynamic Island/status at its top.

## 4. Recommended size-class strategy

### 4.1 Principles
1. **Decide by the actual container (`geo.size` + safe area + reserved regions), not by device.** Use the three inputs: the width in points, the aspect (portrait vs landscape-like), and whether a division region is active.
2. **One control set, three arrangements** (matches spec 6.5): *Stack* (frame on top, controls below), *Side* (frame left, controls right of crease), *Half* (frame above fold, controls below).
3. **Scale, don't branch.** Keep `u` scaling for controls, but clamp it so a dial is never below the 44 pt minimum hit target; wheels and knobs get a hit area of at least 44 pt even if drawn smaller.
4. **Only the fold moves things.** When the fold becomes active, shift the minimum that keeps controls clear of the division frame (including its margins), per Apple's "small adjustments" rule.

### 4.2 Breakpoints (points, container size, not device)

| Class | Condition (container w x h) | Arrangement | Matches |
|---|---|---|---|
| **A. Compact phone** | w < 400 (and no division) | *Stack*, tight: meter + counter on top, frame = w - 2 x 12, controls below in two rows (see 4.3). u clamp 0.8 | SE 3 (375x667), 13 mini (375x812), 16e/17e (390x844), 16 (393x852) |
| **B. Regular phone** | 400 <= w < 430 | *Stack*, standard | 17 / 16 Pro / 17 Pro (402x874), Air (420x912) |
| **C. Large phone** | w >= 430 and w < 460 | *Stack*, roomy: frame fills up to w - 2 x 16, wheels move into the side gutters | 16 Plus (430), Pro Max (440) |
| **D. Duo outer, folded** | w ~ 466, h ~ 678, no division (inactive/absent), taller than wide | *Stack-short*: frame = min(w - side bar, h - controls) ; **controls on the trailing strip** like the system bars. Honour trailing inset (~84 pt) and the corner camera occlusion. Do not place anything at the top-trailing corner. | iPhone Duo outer |
| **E. Duo half-folded, horizontal fold (tabletop)** | division active and wider than tall | *Half*: frame above fold (side = min(topHalfHeight - meter, w)), controls below | spec 6.5 half-folded |
| **F. Duo half-folded, vertical fold (book)** | division active and taller than wide | *Side*, with the crease from the division frame (already implemented by `open()`) | |
| **G. Duo open, landscape** | w >= 700 and w > h | *Side* (current `open()`): frame left, panel past crease. Panel min 240 pt, max ~300 pt | inner, rotated, ~890 x 626 |
| **H. Duo open, portrait** | 600 <= w < 700 and h > w | **Not side-by-side.** *Stack-wide*: frame = min(w - 48, h - 300) (~578 at 626 wide), controls in a single row below plus the wheels at the frame's sides; or *Side* only if h - w < 260. See 4.4 | inner, upright (626 x 890 / 669 x 951) |
| **I. Split View on the inner display** | any, w < 400 inside a 50% split | Falls into A/B automatically; honour asymmetric safe areas (bar on the outer edge of each window) | |

Cut-offs are chosen with ~10% slack around the known widths: 375 | 390 | 393 | 402 | 420 | 430 | 440 | 466 | 626-669. The Duo inner width is in doubt (626 vs 669), so no breakpoint sits within 600 to 700 except H, which tolerates both.

Why not use `horizontalSizeClass` directly: iPhone portrait is Compact for *every* phone size from SE to Pro Max (and Air), so size classes cannot tell A/B/C apart. Use size classes only for the coarse A-C vs "Duo inner" split (regular width) and use points for the rest.

### 4.3 Which control goes where (Stack classes A to C)
- **Top band** (safe-area top + 8): roll counter (left) and meter window (centre, above the frame as on a real TLR) and settings gear (right). Keep clear of the Dynamic Island: centred 126 x 37 occlusion at y ~ 11 [M] -> put the meter window *below* the status/island region (top inset 59 to 68 pt on Dynamic Island phones, 47 on notch, 20 on SE).
- **Frame**: square, width = min(w - 2 x margin, h - top - bottomControlsMin). Bottom controls need ~ 230 pt (knob 64 + release 72 + crank 64 + 12 pt gaps and safe area 34). On SE (667 high) and 13 mini that leaves frame <= ~330 pt; on 16 Pro 402 pt.
- **Wheels** (shutter, aperture): at the frame's side gutters when w - frame >= 2 x 44 + gaps; otherwise overlay them over the frame's lower corners as thumb-width rollers, or on compact phones place them in a row just under the frame.
- **Bottom band** (dominant-thumb zone): left -> focus knob; centre -> release; right -> crank. The release stays centred so the Camera Control (right edge) and thumb overlay do not conflict. Crank on the right is the one that gets a half-turn; right-handed thumb sweeps clockwise toward the bezel, which is fine.
- **Loupe and rewind**: small (44 pt hit area) along the very bottom, inside the home-indicator inset.
- **SE 3 / 13 mini specifics**: no Dynamic Island; SE has a 20 pt status bar and zero bottom inset. Drop the meter window's secondary needle label or let the needle share a row with the counter; keep the 44 pt minimum by dropping the knob diameter to 56 + 44 hit area rather than shrinking the hit area.

### 4.4 Duo-specific rules
- **Outer (D)**: portrait 466 x 678 with the vertical bar region on the trailing edge. Controls sit in a vertical strip on the trailing edge, release at mid-height (thumb), frame to the leading side. Keep the outer camera's corner occlusion free. No division region exists here, so the position must come from the safe area (trailing inset) + `.occlusion`.
- **Half-folded tabletop (E)**: split exactly at the division frame; keep an extra margin = division `margins` (20 pt each side while flat 40 pt, observed) so no control touches the fold. The wheels stay on the frame's sides (above the fold). Release/knob/crank below, in a row, release centre. This is Samsung Flex / Android tabletop pattern.
- **Half-folded book (F)**: either use the open layout, with the crease at the division `maxX` (already in `open()`), or accept the frame crossing the crease if it is square-cropped (spec 6.5 allows it). Better: do **not** let the frame cross the crease in book posture; a seam through the ground glass will look like a fault. This is a change from the "may cross the crease" comment in `WaistLevelLayout`.
- **Open portrait (H)**: this is the one hole in spec 6.6. Computed from the current `open()`: at 626 x 890, `side = min(890, 626 - 240) = 386`, leaving 504 pt empty above and below the frame; at 669 x 951, `side = 429`. So the frame uses less than 60% of the width. *Stack-wide* gives a ~578 pt frame and ~280 pt for the controls, which is the same ratio as an iPhone Pro. Rotation is free here (inner ignores locks), so the user can also turn the phone; both must look right.
- **Open flat, `.includeInactive`**: query division with `.includeInactive` and keep a `crease` of 0 width when it is inactive, so going from open to half-folded animates only the controls, not the entire layout (Apple: "avoid extreme layout changes").
- **Camera occlusion (inner)**: it is inactive until the camera is active. We use the rear camera only, so ignore it unless the app starts the front camera later. `open()` already pushes the panel top below any occlusion that intersects the panel, which also handles the outer camera.
- **Trailing edge**: apply `safeAreaInsets` on both sides (asymmetric); do not mirror one side's inset.
- **Hinge angle**: use `onHingeChange` only to soften motion (e.g. pause the attitude light while the angle is changing); use division activity for layout.

### 4.5 Implementation shape (suggested, not done)
- Extend `WaistLevelLayout` with one pure function `arrange(size:safeArea:division:occlusions:) -> Arrangement` returning `.stack`, `.side`, `.half(fold: CGRect)`, each with rects for frame, meter, wheels, bottom band, so it stays unit-testable like today's `open()`.
- Tests (pure math, easy): table of the sizes above (375x667, 375x812, 390x844, 393x852, 402x874, 420x912, 430x932, 440x956, 466x678, 626x890, 669x951, 890x626, 951x669, plus a horizontal-fold and a vertical-fold division) asserting: frame is square, inside safe area, >= 44 pt controls, no control rect intersects the division frame or an active occlusion, and the area ratio of frame to screen is above a floor.
- Test on the Duo simulator in Device Hub (open, closed, half, rotate) and on hardware for occlusion/camera.

## 5. Open questions and risks
1. **Duo inner point size is unresolved** (626 x 890 vs 669 x 951). Resolve in the iOS 27.1 simulator with `UIScreen`/scene bounds.
2. **Safe-area numbers for 13 mini / SE / 16e / 17e / Duo are from memory or not published.** Read `safeAreaInsets` at runtime; do not copy this table's numbers into code.
3. **Dynamic Island size, corner radii, Camera Control position on Air/Duo/17e**: not established from a primary source.
4. **iOS 27 support list** for SE 3 / 13 mini not verified.
5. Most Duo API detail beyond Apple's two HIG/Doc pages is from beta-SDK community write-ups. Re-check the `DeviceHinge` vs `DeviceHingeContext` naming and the `reservedRegions` options in the installed SDK (spec says verified in 27.2).
6. Beta report that `reservedRegions` is stale inside a hinge callback: don't compute layout from a hinge callback; compute it from the `GeometryReader` pass.
7. Spec 6.5/6.6 and the current `open()` need updating for: inner portrait (H), outer display (D), book-posture frame crossing the crease, VoiceOver adjustable actions, Reduce Motion gating.
8. Whether a VoiceOver "Wind on" custom action conflicts with spec 6.8's "winding on is never automated" is a product call.

## 6. Sources

Apple primary
- Designing for iPhone Duo (HIG, 2026-09-09): https://developer.apple.com/design/human-interface-guidelines/designing-for-iphone-duo.md
- Preparing your app for iPhone Duo: https://developer.apple.com/documentation/TechnologyOverviews/preparing-your-app-for-iphone-duo.md
- Developers bring new app experiences to iPhone Duo (newsroom, Oct 2026): https://www.apple.com/newsroom/2026/10/developers-bring-incredible-new-app-experiences-to-iphone-duo/
- HIG Layout: https://developer.apple.com/design/human-interface-guidelines/layout.md
- HIG Accessibility (44/28 pt, Reduce Motion): https://developer.apple.com/design/human-interface-guidelines/accessibility.md
- HIG VoiceOver: https://developer.apple.com/design/human-interface-guidelines/voiceover.md
- HIG Motion: https://developer.apple.com/design/human-interface-guidelines/motion.md
- HIG Camera Control: https://developer.apple.com/design/human-interface-guidelines/camera-control.md
- Apple Developer forums, iPhone Duo and the Safe-Area: https://developer.apple.com/forums/thread/848203
- Tech Talk 111461 (Prepare your app for iPhone Duo; referenced by Apple): https://developer.apple.com/videos/play/tech-talks/111461/

Device sizes
- ios-resolution.com: https://www.ios-resolution.com/
- iosref.com: https://www.iosref.com/res
- Use Your Loaf, iPhone 17 screen sizes: https://useyourloaf.com/blog/iphone-17-screen-sizes/
- Use Your Loaf, iPhone 16 screen sizes: https://useyourloaf.com/blog/iphone-16-screen-sizes/
- Corner-radius community data (ScreenCorners): https://swiftpackageregistry.com/kylebshr/ScreenCorners
- Camera Control position hands-on: https://gigazine.net/gsc_news/en/20240928-iphone-16-camera-control

Duo API write-ups (community, beta SDK)
- Examples repo: https://github.com/artemnovichkov/iPhone-Duo-by-Examples
- Another sample set: https://github.com/Codelaby/IphoneDuo
- Six foldable APIs: https://slekens.dev/en/blog/iphone-duo-xcode-27-1-six-foldable-apis/
- New APIs overview: https://dev.classmethod.jp/en/articles/ios27-1-iphone-duo-new-apis/
- Adapt your app (sizes, size classes): https://adapty.io/blog/adapt-your-ios-app-to-iphone-duo/

Foldable camera patterns
- Android fold-aware layouts (tabletop/book, camera codelab): https://developer.android.com/develop/ui/compose/layouts/adaptive/foldables/make-your-app-fold-aware
- Samsung Flex mode support: https://www.samsung.com/us/support/answer/ANS10003223/
- Flex mode explainer: https://www.sammobile.com/news/galaxy-z-flip-flex-mode-explained-samsung-videos/
- Samsung Fold2 tips (Flex mode, Capture View): https://samsungmobilepress.com/articles/all-in-the-flex-how-to-maximize-the-galaxy-z-fold2-for-work-and-play
