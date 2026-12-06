# Tactile TLR controls: hardware reference, digital craft, SwiftUI/Metal techniques, libraries

Date: 2026-11-07. Evidence labels: **[src]** = seen in a fetched/searched page (URL given); **[know]** = from general knowledge, NOT verified this session (verify before relying). Web search this session was thin on hardware photos and on Apple primary docs; gaps are listed at the end.

## 1. Real hardware reference

### What the sources confirmed
- Rolleiflex 2.8F has separate aperture wheel and shutter-speed wheel, a combined settings window, and focus/speed knobs on the body sides. The rings can be coupled/uncoupled (a groove on the front of the aperture ring; ~90 degree turn uncouples) for EV-style locked exposure. [src] https://www.photrio.com/forum/threads/rolleiflex-2-8f-aperture-and-shutter-speed-wheels-are-moving.192101
- Later 2.8F/3.5F focus knob carries dual scales (feet and metres); fold-away crank handle; "good-sized" focus knob. [src] https://flashbackcamera.jp/en/products/026144-rolleiflex-28f , https://flashbackcamera.jp/en/products/026398-rolleiflex-35f , https://www.pressreader.com/australia/australian-camera/20190301/282458530223124
- Owners describe the dials/focus as "fluid" (damped, no hard clicks on focus). Wheels drifting under use is a known wear fault, so a convincing digital version should hold position firmly. [src] https://flashbackcamera.jp/en/products/026144-rolleiflex-28f
- Review/manual sources for photo reference (no direct image URLs verified): https://dustygrain.com/rolleiflex-28f-review/ , https://manualmachine.com/rollei/flex28f/2385906-user-manual , https://www.pacificrimcamera.com/rl/04065/04065.pdf , Flashback listings above (many body photos). Wikimedia Commons search for "Rolleiflex 3.5F" / "Rolleiflex 2.8F" was not retrieved; search there manually.

### Material/feel (all [know], verify against photos)
- Body: black crackle/wrinkle enamel on Rollei (not smooth paint); chrome-plated brass top plate trim; leatherette (vulcanite on older bodies) with fine pebble grain, matte, absorbs highlights.
- Knobs: satin/bright chrome, fine diamond or straight knurl on the perimeter; focus knob larger, with engraved metre/feet scales filled with black (and red for feet on some) enamel; numerals engraved then paint-filled, so they read as recessed.
- Aperture/shutter wheels: narrow serrated wheels protruding through the housing sides, small travel (about 1 rev total), friction-detented per stop (clicks on shutter speeds; aperture clicks on full or half stops, varying by model). Sound: dry, small, metallic "tick."
- Focus: smooth, long travel (about 270 degrees to 360+ degrees), no detents, slight resistance, hard stops at infinity and close.
- Crank: fold-out; resistance is a ratchet with a firm "bite", then a mid-stroke that frees as the spring tensions; ends in a soft thud at frame stop (double-exposure prevention lock). Crank-to-wind is about one full revolution per frame on 120 film [know].
- Shutter release: two-stage feel is more physical on Leica/SLRs than on TLRs; on TLR the release is a lever/plunger with a short, light travel and a distinct "gate" before fire.
- Rewind knob: not applicable to Rolleiflex 120 (no rewind). Rewind is a 35 mm concept (Leica/Yashica Electro etc.); use it with a ratcheted crank fold-out and a free-spin with pawl clicks.

### Cross-brand design lessons
- **Dieter Rams / Braun** ("less but better"; honest, understandable, thorough to the last detail). Lesson: one visual hierarchy per control, scales legible at a glance, color used only for meaning. [src] https://principles.design/examples/ten-principles-of-good-design , https://domusweb.it/en/from-the-archive/2023/03/14/dieter-rams-and-the-10-principles-for-a-good-design.html . Braun T3/T1000 dial specifics: not retrieved [know]: dial is a recessed, color-coded ring with a single accent, and tick marks are the only graphics.
- **Teenage Engineering OP-1**: four colour-coded encoders whose function changes by mode; the colour is the labelling system; unusual constraints become identity. [src] https://www.musicradar.com/reviews/tech/teenage-engineering-op-1-504300 , https://www.moogaudio.com/en/teenage-engineering-knobs . Lesson: a tiny palette, no text labels competing with the control, and constraint = character.
- **Leica M / Fujifilm X100**: [know] distinct, assertive detents on dials (X100 aperture ring clicks in 1/3 stops, shutter dial has a lock button on some), knurled chrome on black with engraved, white-filled numerals. Lesson: detent spacing and sound communicate value without looking; limit travel to what is meaningful.

## 2. Digital craft: what makes tactile UI convincing

### Exemplars
- **Not Boring Software** (Andy Allen): utility apps that use "3D, animation, physics, haptics, and sound"; Apple Design Award winners; principle: "what the screen takes away you have to add back in: animation, sound, haptics." [src] https://notbor.ing/llms.txt (and search summary https://medium.com/@rivianpratama/making-skeuomorphism-relevant-today-6cc7fb0ffaaa). Not Boring Camera/Timer/Weather are the closest peers to study (no teardown retrieved).
- **Teenage Engineering apps** (Field System, OP-Z/OP-1 companion apps): [know] flat colour, hardware-like knob with precise ticks; very little decoration, haptics tied to value steps.
- **Rauno Freiberg**: Web Interface Guidelines https://interfaces.rauno.me ; "Invisible Details of Interaction Design" https://rauno.me/craft/interaction-design ; Devouring Details (craft with components). [src via search] https://sebastiandedeyne.com/rauno-web-interface-guidelines
- **Emil Kowalski**: animation course https://animations.dev ; writings https://emilkowal.ski/ui/building-an-animation-course , https://emilkowal.ski/ui/trash-interaction . His springs guidance (from third-party mirrors, so secondhand): springs for interruptible gestures; keep bounce low (about 0.1 to 0.3); springs preserve velocity when interrupted. https://mcpservers.org/de/agent-skills/emilkowalski/emilkowalski-skills/emil-design-eng
- Tilt lighting reference: LookingGlassUI (shimmer + parallax from Core Motion, notes axis mismatch between Core Motion and rotation3DEffect) https://github.com/ryanlintott/LookingGlassUI ; inner shadows moving with tilt https://www.hackingwithswift.com/articles/253/how-to-use-inner-shadows-to-simulate-depth-with-swiftui-and-core-motion

### Why it reads as real (checklist; most [know])
1. **One consistent light** (top-left, slightly toward viewer). Every highlight, shadow and bevel obeys it. Tilt moves the light vector a few degrees only, not the objects.
2. **Anisotropic specular on knurling/brushed chrome**: stretched highlight perpendicular to the groove direction, a band that slides as the knob rotates or the phone tilts. Fake with a gradient strip + shader mask, not a Blinn blob.
3. **Contact/ambient occlusion** where knob meets body: a dark thin ring + soft wide blur, intensity increasing when pressed. Cheap and the single biggest depth win.
4. **Travel and mass**: output lags input slightly; release carries inertia; hard stops use a damped rebound, not a bounce.
5. **Detents**: a potential-well model. Snap force pulls toward the nearest detent; haptic + sound fire exactly at the crossing, not at the settle. Detent spacing wider for rarely used values.
6. **Haptic/sound/visual lockstep** inside the same frame (about 1 frame, 8 ms at 120 Hz). Misaligned by more than ~30 ms and it feels fake.
7. **Variation**: slight randomised pitch/volume (+-3%) on repeated clicks; avoid machine-gun sameness.
8. **Imperfection restraint**: subtle noise grain on leatherette/enamel; no heavy dirt.
9. **Spring numbers** [know, starting points]: knob settle `spring(response: 0.25-0.35, dampingFraction: 0.8-0.9)`; shutter button press `response 0.12, damping 0.7`; crank release `response 0.4, damping 0.6`; aim for zero or one overshoot. Rubber-band at hard stops: displacement = limit + overshoot * (1 - exp(-d/k)).

## 3. SwiftUI implementation (iOS 18 to 27)

### Metal shaders
- Three modifiers: `colorEffect` (per-pixel colour), `distortionEffect` (position remap), `layerEffect` (sample neighbours; needs `maxSampleOffset`). Entry points `[[stitchable]]`; layer shaders take `SwiftUI::Layer`. [src] WWDC26 session 322 https://developer.apple.com/videos/play/wwdc2026/322 (also covers `TimelineView(.animation)` feeding elapsed time into the shader, and image textures as shader args). WWDC24 "Create custom visual effects with SwiftUI" (the original; not fetched).
- Sketch (confirmed pattern from session 322):
```swift
TimelineView(.animation) { tl in
  Knob().layerEffect(
    ShaderLibrary.knurlSpec(.float2(size), .float(angle), .float2(lightVec)),
    maxSampleOffset: .zero)
}
```
```metal
[[stitchable]] half4 knurlSpec(float2 p, SwiftUI::Layer l, float2 size, float angle, float2 light) {
  half4 c = l.sample(p);
  float2 uv = p/size - 0.5;
  float a = atan2(uv.y, uv.x) + angle;            // groove phase rotates with the knob
  float groove = 0.5 + 0.5*cos(a*60.0);            // [know] 60 teeth
  float spec = pow(max(0.0, cos(a - atan2(light.y, light.x))), 18.0) * groove;
  return c + half4(half3(spec*0.35), 0);
}
```
- Cost note [know]: layer effects rasterise the view to an offscreen texture; keep them on small knob-sized views, not the full screen. Do not stack many; group the dial face + knurl in one layer.

### Tilt lighting
- `CMMotionManager.startDeviceMotionUpdates` at 60 Hz, use `gravity.x/y` (fused, stable) to derive a light vector; low-pass it (alpha ~0.1) and pass as `.float2` to shaders. Hacking with Swift article above confirms SwiftUI coalesces updates. Mind portrait lock vs interface orientation; LookingGlassUI warns of axis mismatches. Pause updates when the control is offscreen.

### Canvas + TimelineView
- `TimelineView(.animation(paused: !needsFrame))` driving a `Canvas` for the ground glass dust, needle, knurling ticks. Pausing the timeline when idle is the main battery/thermal saver. Use `.drawingGroup()` only for static complex stacks (it rasterises through Metal).

### Animation
- Gesture-driven: `DragGesture` -> `value.velocity` (iOS 17+ exposes `velocity` on `DragGesture.Value`) -> on end, `withAnimation(.interpolatingSpring(...))` or custom decay + snap to nearest detent. Interruptible springs preserve velocity.
- `KeyframeAnimator` for the shutter press (press, gate, fire, release) with per-property tracks; `PhaseAnimator` for needle settle/judder. `spring(response:dampingFraction:)` or `.spring(duration:bounce:)`.
- Rotary knob: compute angle via `atan2` relative to the centre, accumulate unwrapped delta (handle the +-pi seam), quantise: `index = round(angle/step)`; fire feedback when index changes.

### Haptics
- `sensoryFeedback(.selection | .impact(flexibility:intensity:) | .increase)` is the easy path: declarative, trigger-on-change. Limited control; no sharpness tuning.
- Core Haptics (`CHHapticEngine`): create once, `start()` early, keep alive; `HapticTransient` for clicks (intensity+sharpness 0 to 1 each), `HapticContinuous` for crank drag with `CHHapticParameterCurve` for dynamic changes (dynamic `HapticSharpnessControl` is -1 to 1, applies to continuous only). Unspecified params default, out-of-range clamped. [src] https://developer.apple.com/documentation/corehaptics/representing-haptic-patterns-in-ahap-files.md . Needs a device (Simulator can't). Suggested palette [know]: shutter-stage-1 gate: transient 0.5/0.9; fire: two transients 12 ms apart 1.0/0.7 then 0.4/0.3; shutter-speed detent: 0.35/0.8; focus tick (no detent): continuous 0.15/0.2; crank ratchet: transient 0.6/0.6 each tooth.
- UIKit `prepare()` reduces latency, calling it right before firing gains nothing. [src] https://developer.apple.com/documentation/uikit/uifeedbackgenerator/prepare().md
- Haptics only fire reliably when the AVAudioSession is not in a record-heavy configuration; the camera session can interfere [src: https://dev.to/maxnxi/haptic-feedback-in-ios-a-comprehensive-guide-39fb says `sensoryFeedback` may hit the same AVAudioSession issues as UIKit generators]. Test with preview running; set `AVCaptureSession.automaticallyConfiguresApplicationAudioSession`/`setHapticsEnabled`-style options per your capture path [know: `AVAudioSession.setAllowHapticsAndSystemSoundsDuringRecording(true)`].

### Audio clicks
- Not retrieved this session. [know] Use `AVAudioEngine` with pre-loaded `AVAudioPCMBuffer`s on a small pool of `AVAudioPlayerNode`s; call `scheduleBuffer(_, at: nil, options: .interrupts)`; engine started ahead; ~5 ms IO buffer duration via `AVAudioSession.setPreferredIOBufferDuration(0.005)`. Avoid `AudioServicesPlaySystemSound` for custom sounds (ok latency but no pitch/vol variation). Mix with `.ambient`/`.mixWithOthers` category so the user's music isn't stopped. Pre-record: short (30 to 80 ms), 48 kHz mono, one sample per control type, 3 variants.

### Liquid Glass (iOS 26+)
- `glassEffect(_:in:)`, `GlassEffectContainer`, `glassEffectID` morphing, `.buttonStyle(.glass)`; use for controls/navigation layer, not content; add `.ultraThinMaterial` fallback pre-26. [src, secondary] https://levelup.gitconnected.com/swiftui-liquid-glass-from-basic-to-a-little-advance-cdef4e4c5b90 (Apple primary docs "Adopting Liquid Glass" not retrieved).
- **Do not use Liquid Glass for the TLR controls.** It reads as modern transparent UI; the point is opaque metal/enamel. Use it only, if at all, for system chrome (settings sheet, back button) away from the camera body. [know/opinion]

### Performance at 120 Hz with camera preview
- [know] Preview layer (`AVCaptureVideoPreviewLayer`) is GPU-composited; shader-heavy SwiftUI above it competes for GPU. Budgets: <4 ms GPU per frame for UI. Techniques: pause TimelineView when static; restrict shader area to the knob's bounds; avoid `.blur` + `.layerEffect` stacks; prefer pre-rendered knurl textures rotated with `rotationEffect` (cheap) and only add the specular shader over them; limit CoreMotion to 30 to 60 Hz; set `CADisableMinimumFrameDurationOnPhone` in Info.plist for 120 Hz on iPhone; profile with Instruments Metal System Trace/SwiftUI template and the Hitches view.
- Cheap-and-pretty fallback: pre-rendered 2D sprites (rendered in Blender, etc.) layered with SwiftUI gradients; much of the "3D" win comes from AO + light consistency, not real geometry.

## 4. Open-source libraries
| Library | What | License | URL |
|---|---|---|---|
| Inferno (Paul Hudson) | Collection of Metal fragment shaders for SwiftUI; copy .metal files; sample needs iOS 17 | MIT (LICENSE read: "Copyright (c) 2023 Paul Hudson and other authors") | https://github.com/twostraws/Inferno , https://www.hackingwithswift.com/articles/262/introducing-inferno-metal-shaders-for-swiftui |
| Pow (EmergeTools) | SwiftUI transitions/change effects, includes haptics-oriented effects | MIT per aggregator (not read from repo; verify) | https://github.com/EmergeTools/Pow |
| metallurgy (raphaelsalaja) | SwiftUI Metal shader library, beta | MIT per page | https://github.com/raphaelsalaja/metallurgy |
| LookingGlassUI (ryanlintott) | Core Motion shimmer + parallax modifiers | not verified | https://github.com/ryanlintott/LookingGlassUI |
| SwiftUIShaders (krispuckett) | 41 shaders as modifiers | not verified | search result: docsearch.algolia.com/mcp/docs/repo/krispuckett/swiftuishaders |
| iShader (Treata11) | ShaderToy-derived shaders for Metal/SwiftUI | per-source permissive claimed; verify | https://swiftpackageregistry.com/Treata11/iShader |

Recommendation: write own knurl/specular/AO shaders (small), borrow noise helpers from Inferno (MIT, keep copyright notice). Avoid ShaderToy ports without checking licence.

## Gaps / to verify next
- No direct image URLs for TLR controls; pull from Wikimedia Commons and Flashback listing photos.
- Braun T3, Leica M, X100 specifics unverified. Not Boring app teardowns not retrieved.
- WWDC24 "Create custom visual effects with SwiftUI", WWDC23 Core Haptics talks, WWDC25 Liquid Glass sessions, and Apple docs for `sensoryFeedback`, `CMMotionManager`, `AVAudioEngine` were not fetched; links above are searches, not confirmed pages.
- Numeric spring/haptic values are starting points, not measured.
