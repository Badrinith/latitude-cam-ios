# Camera app UI landscape (2023-2026) for the Waist Level redesign

Date: 2026-11-07. Method: web search + page fetches. Confidence note: several sources were secondary coverage; some pages 403'd (PetaPixel). Apps with NO usable sources found this pass: Obscura, Darkr, NOMO CAM, Lapse, Huji, Fimo, Moment Pro, Hipstamatic UI. Treat those as gaps, not as "nothing notable".

## Per-app findings

### (Not Boring) Camera (Andy Works / Andy Allen) - the benchmark for your concept
- Apple Design Award 2026 finalist, Visuals and Graphics (winner was Tide Guide). Apple App Store feature: ~3 years, 100+ prototypes, "haptics for every dial turn".
- Materials/depth/light: fully 3D rendered body (SceneKit). Knurled orange Style dial, toggle switches, inset viewfinder in the camera body. Dial shadows move when you tilt the phone (motion-driven lighting).
- Haptics: separate tick per detent on Style and exposure dials; "clunk" on lens swap; shutter click+buzz.
- Sound: ~a dozen slightly different click recordings per control so "no button sounds exactly the same". Ignores mute switch by default (criticised as disruptive; setting exists).
- Layout: shutter about coin-sized at the bottom; histogram and manual readouts under the viewfinder; drag on viewfinder spawns a big yellow focus ring marked with focus distances + peaking.
- Criticism: preview not matching SuperRaw/ProRaw capture; RAW paywalled; loud default sounds; iPad rotation bug; no shutter priority; stills only.
- Sources: https://coolcuration.com/not-boring-camera-app-review-uk , https://www.producthunt.com/posts/not-boring-camera , https://apps.apple.com/app/id6737783441 , https://macrumors.com/2026/05/18/apple-design-award-finalists-2026/ , https://www.mobilemarketingreads.com/apple-reveals-2026-apple-design-awards-finalists/

### Halide Mark II / Mark III (Lux)
- Mark II (2020): gesture-first, one-handed on all iPhone sizes. Vertical swipe = exposure (clamped +/-2), horizontal on focus dial = focus, edge swipes open library (left) / manual panel (right). Viewfinder stays clean; controls appear on demand ("flight simulator" UIs rejected). Focus loupe appears only while dragging the dial ("intelligent activation"). Manual-exposure toggle was moved OUT of the prime thumb zone. Last-shot thumbnail shaped to screen corner radius; histogram tucked beside the notch.
- Type (community teardown, not Lux official): labels 10pt bold rounded small caps; values 14pt monospaced digits. Dial spring response ~0.2 s, damping ~0.8; tick marks rotate with value; mode change spring 0.3; toasts fade ~2 s. Haptics: light on value change, medium on focus lock, heavy on shutter, selection on mode switch (treat as reverse-engineered guidance).
- Mark III (27 May 2026): redesign around thumb reach; focus, aspect ratio, lens picker up front; less-used items in "..." menu; active manual setting icon stays visible as reminder; analog-style exposure meter (upper left in manual); current film "Look" shown as artwork like a film-loaded window (lower right); built alongside Liquid Glass; titanium-style icon; iPad layout uses extra space to reduce navigation. Option to revert to Mark II UI. Lux's post says nothing on haptics/motion. Co-founder de With left for Apple Jan 2026.
- Sources: https://www.lux.camera/halide-mark-iii/ , https://www.lux.camera/pro-camera-action-introducing-halide-mark-ii/ , https://blakecrosley.com/guides/design/halide , https://petapixel.com/2026/05/27/halide-mark-iii-promises-most-beautiful-photos-possible-on-iphone/ , https://engadget.com/2182499/halide-mark-iii-adds-a-built-in-editor-to-the-popular-camera-app

### Leica LUX
- Sliders/dials for exposure/aperture with haptics meant to mimic a physical camera; shutter haptic; "Leica Looks" and lens simulations. Criticism: shutter lag, $69.99/yr subscription, "not yet worthy of the Leica name" (2024), re-review 2025: progress but "a few stops short". No source detailed detent feel.
- Sources: https://fstoppers.com/reviews/leica-lux-app-leica-looks-your-iphone-698878 , https://www.redsharknews.com/leica-lux-camera-app-for-iphone-review-a-good-start-but-needs-refinements , https://petapixel.com/2025/06/06/leica-lux-review-revisited-a-year-of-progression-but-still-a-few-stops-short (403 on fetch; from search snippet)

### Apple Camera iOS 26 (Liquid Glass) and iOS 27 (reported)
- iOS 26: streamlined, viewfinder centre, options on top, shutter at bottom; mode bar swipe called "jerky/snappy" by some; Apple reduced glass transparency after legibility complaints; criticism that it needs too many swipes to reach toggles.
- iOS 27 (Bloomberg-sourced rumours, unconfirmed): user-customisable control placement; foldable iPhone inner screen ~iPad mini size with iPad-style layouts; resizable apps hints.
- Sources: https://petapixel.com/2025/06/09/apple-redesigns-its-camera-app-with-new-liguid-glass-aesthetic , https://www.inkl.com/news/i-don-t-like-the-ios-26-camera-redesign-but-it-does-make-sense , https://heise.de/-10789477 , https://www.iclarified.com/100840/ios-27-to-add-fully-customizable-camera-app-new-system-ui-changes , https://macrumors.com/2026/06/08/ios-27-hints-at-foldable-iphone-with-app-resizability-push

### Final Cut Camera / Blackmagic Camera / Kino / Project Indigo
- Final Cut Camera: simple UI, manual controls on main screen, swipe-up (or corner arrow) opens settings; iPad multicam (up to 4 devices) is the standout; multicam needs subscription.
- Blackmagic Camera: deepest monitoring, denser/more complex UI; iOS only.
- Kino (Lux): preset/LUT-driven, simple for a pro tool.
- Project Indigo (Adobe Labs): "camera nerds" computational app; users asked for a cleaner viewfinder; Adobe says UI still being refined.
- Sources: https://appleinsider.com/articles/24/07/02/final-cut-camera-delivers-for-mobile-filmmakers-with-manual-controls-ipad-multi-cam , https://www.videomaker.com/reviews/software/blackmagic-camera-review-todays-best-camera-app-for-professionals/ , https://sites.duke.edu/ddmc/2024/11/04/comparing-recently-released-mobile-camera-apps/ , https://www.redsharknews.com/lux-optics-kino-camera-app-review-for-iphone , https://www.engadget.com/apps/adobe-project-indigo-is-a-new-photo-app-from-former-pixel-camera-engineers-213453207.html

### Filmborn / Dazz Cam
- Filmborn: icon-heavy, replace-the-stock-camera positioning, non-destructive edits. Dazz Cam: swap between many vintage camera "bodies" in a few taps; praised for look, users complain about paywalled effects and small bugs. Skeuomorphic framing is the draw, depth of control is shallow.
- Sources: https://www.stuff.tv/app-reviews/filmborn/review , https://www.autostraddle.com/dazz-cam-app-review/

### Foldable / iPad
- No camera-specific foldable or iPad split-layout design write-ups found. Evidence only: Halide Mark III uses iPad extra space to cut navigation; Final Cut Camera is iPad-capable with multicam; iPhone Fold inner screen rumoured iPad-mini-like. Inference: treat the ground glass as a fixed square "object" and let the extra width hold a second object (side panel with meter, roll, settings), not a stretched viewfinder.

## Ranked transferable techniques (highest impact first)
1. Make the camera a single lit 3D-ish object, not a UI over video: one consistent light source, soft contact shadows, inset ground glass with bezel depth (cf. Not Boring). Light can respond to device tilt (CoreMotion) for specular glints on knobs and crank.
2. Haptics are the control: one distinct UIImpact/CHHaptic pattern per detent, per lock, per shutter stage, per lens/mode change; tie tick density to knob teeth. Never fire haptics without matching motion.
3. Detent-based rotary controls with spring settle (response ~0.2, damping ~0.8 as Halide-like starting point) and tick marks that move with the value; allow overshoot and velocity-based flick.
4. Layered sound: several slightly varied samples per control, low-volume default, respect Silent switch (Not Boring's ignoring it was a complaint).
5. Progressive disclosure: only the 3-4 controls that matter now are tactile and visible (shutter stage, focus, exposure); the rest live behind one gesture. Show active non-default settings as a persistent small reminder (Mark III).
6. Thumb-zone layout: primary rotaries in lower third, rare toggles out of the prime zone, status in top corners; test on SE-size and Pro Max.
7. Intelligent activation: loupe/aids appear while a control is touched and fade on release (Halide).
8. Two-stage shutter as a visible physical event: first stage presses button down + meter needle/ focus confirm glow, second stage fires with mirror-black flash, blade sound, brief ground-glass blackout. Make the "film advance" crank the only way to rearm, with a satisfying ratchet.
9. Meter needle: needle with real damping/jitter and a match-index mark; colour only at match, otherwise monochrome (Mark III meter is analog-inspired).
10. Typography as engraved/printed markings: monospaced digits, small-caps labels, tiny ring scales on knobs; avoid system-looking pills. Use SF Rounded/Mono or a single custom condensed face.
11. Materials via restraint: 2-3 materials (black leatherette, brushed metal, glass). Fake with layered gradients, noise, and specular masks rather than heavy 3D; only use Metal/SceneKit where tilt-lighting pays off.
12. Film state as an object: a roll counter window and "film Look as artwork in a window" (Mark III) fits 12/24/36 rolls; animate frame count advance and rewind knob spin.
13. Keep the viewfinder uncontaminated: controls sit on the body, never over the ground glass except transient overlays (loupe, grid).
14. Make an escape hatch: a "simple" layout toggle (Halide shipped one) and Reduce Motion / Reduce Transparency variants.
15. Build adaptive layouts around a fixed square: iPad/foldable gets a second panel, not a bigger glass.

## Anti-patterns
1. Fake-3D that is just drop shadows and gradients with inconsistent light directions; reads as cheap quickly.
2. Haptics/sound on everything, or sounds that ignore Silent mode and loudly play in public (Not Boring complaint).
3. Tiny, low-contrast engraved labels that fail Dynamic Type / contrast; skeuomorphism that hides state.
4. "Flight simulator" density: every control visible all the time (Halide explicitly rejects); or the opposite, controls buried several swipes deep (iOS 26 Camera complaint).
5. Liquid-Glass-style translucency over a busy live preview (legibility problems forced Apple to dial it back), plus preview/capture mismatch that makes the meter or viewfinder lie.

## Gaps / risks
- No hands-on testing; claims about feel come from reviews and Apple copy.
- Halide numbers (type sizes, spring values) come from a third-party teardown, not Lux.
- iOS 27 and foldable details are rumour.
- Not covered: Obscura, Darkr, NOMO CAM, Lapse, Huji, Fimo, Moment, Hipstamatic, Dribbble/Behance case studies. Recommend a second pass, and hands-on screenshots from the App Store.
