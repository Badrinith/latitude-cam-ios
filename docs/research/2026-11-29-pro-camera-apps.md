# Pro camera apps on iOS: capture features and manual control (as of 2026-11-29)

Scope: capture and manual control only. UI styling is in `2026-11-07-camera-app-ui-landscape.md` and is not repeated here.

Method: WebSearch plus WebFetch of App Store listings and press. No Reddit thread could be retrieved directly. Reddit/r/iPhoneography/r/iosapps coverage is therefore **unverified (gap)**. Complaint evidence comes from App Store review excerpts shown on listings, Adobe Community, MacRumors forums and press. Several fetches returned 403 (PetaPixel, Adobe help). Ratings are App Store US snapshots as fetched, and the review samples on listings are small. "Unverified" means I found it only in a secondary snippet, or not at all.

## 1. Per-app findings

### Halide Mark III (Lux Optics)
- Rating: 4.4 from about 14K (US listing). One complaint aggregator shows 3.2 from 352 reviews, which is a low-reliability source.
- Price: free, 7-day trial. The US listing shows $19.99/yr, $9.99 (monthly, per listing) and $69.99 one-time. Lux's page and Engadget/PetaPixel cite $59.99 one-time at launch, so the sources conflict. Mark II owners and existing subscribers get a free upgrade.
- Capture: RAW DNG, ProRAW, **Process Zero** (single-frame, no computational processing, claimed 10-25x faster than ProRAW per Lux, which is a developer claim). Process Zero II (HDR, Night, pairing with ProRAW) is reported only in a search summary of PetaPixel (unverified, since Lux's Mark III page does not mention it). RAW was still labelled beta at launch per PetaPixel. Process Zero looks can be applied after the fact.
- Manual: Shutter Priority and ISO Priority added (also Auto and Manual). Focus peaking, framing guides (thirds, grid, golden ratio, rabatment), exposure meter, Macro mode, aspect ratios (3:2, 1:1, 65:24 pano, dynamic Instagram, 16:9 added in 3.2). Lens picker includes cropped views.
- Looks: 9 film looks with colorist Cullen Kelly, HDR-capable. Per Macworld they are baked in unless shooting RAW. Grain strength is adjustable only with RAW.
- Photo Lab: built-in editor, Tone Fusion slider, imports RAW from Canon, Sony, Nikon, Leica, Fuji and Hasselblad.
- 3.2 (Oct 2026): iPhone 18 Pro variable aperture with continuous f/1.48-4.0, Aperture Priority and full Manual (aperture, shutter, ISO).
- Praise: Gruber says it suits people who avoided Halide because of the post-processing burden. Process Zero natural look.
- Complaints: price (Macworld calls the fee relatively high). Same Macworld comparison: no Live Photos, shutter reportedly capped at 1/2,000 s in the author's tests, interface "dated". Older App Store reviews cite ProRAW slower than native, manual mode not working with 48MP (2023, may be fixed), and unreliable volume-button shutter. Lifetime-license grumbles are an aggregator claim (weak).
- Sources: https://lux.camera/halide-mark-iii/ , https://apps.apple.com/us/app/halide-mark-iii-pro-camera/id885697368 , https://petapixel.com/2026/05/27/halide-mark-iii-promises-most-beautiful-photos-possible-on-iphone/ , https://www.macrumors.com/2026/10/01/iphone-18-pro-aperture-control-fully-manual-halide/ , https://macworld.com/article/3264217/halide-mark-iii-vs-apples-new-iphone-18-pro-camera-app.html , https://daringfireball.net/linked/2026/06/06/halide-mark-iii , https://www.macstories.net/news/manual-camera-app-halide-introduces-process-zero-a-new-unprocessed-image-capture-mode/

### Kino (Lux Optics, video)
- 4.7 from about 2K. $9.99 one-time, iPhone only. v1.4.3 (Jun 2026 listing date).
- Capture: Instant Grade (named filmmaker looks, baked into footage), AutoMotion (180-degree shutter bias), manual mode, focus peaking, **colour waveform**, audio meters, grid with level, .cube LUT import (up to 33x33), Camera Control on iPhone 16 Pro, up to 4K120, Apple Log and Log 2 (1.4.0), geotagging.
- Complaints: Nov 2025 review cites launch freezes and lens switching up to 5 s. Over half the grades need Apple Log (iPhone 15 Pro+). Early LUT import and Bluetooth mic issues (2024, may be fixed). Baked grades with no unaltered Log backup (RedShark, MacRumors forum; early period). Anamorphic desqueeze was requested early (current status unverified).
- Sources: https://apps.apple.com/us/app/kino-pro-video-camera/id6472380172 , https://redsharknews.com/lux-optics-kino-camera-app-review-for-iphone , https://prolost.com/blog/kino , https://www.provideocoalition.com/review-kino-a-new-iphone-video-app/amp/

### Leica LUX (Leica, includes former Fjorden)
- 4.9 from about 8.2K. Free; PRO is $6.99/mo or $69.99/yr (trial). "Lifetime PRO" ships with the LUX Grip bundle.
- Capture: lens simulations (Summilux-M 28, Noctilux-M 50, simulated bokeh), 15+ Leica Looks (Pure, Cine, Halation, Bloom, artist look), RAW and ProRAW, Looks applicable to RAW per the listing (the 2025 PetaPixel re-review said otherwise at the time), shutter, ISO, WB, exposure comp, customizable Quick Menu, variable aperture on iPhone 18 Pro. LUX 2.0 announced Sept 2026. Press PDF unreadable, so 2.0 details are unverified.
- Praise: "spot on 90% of the time" for lens emulations (App Store reviewer). Fstoppers: the only app that made them slow down and compose.
- Complaints: Aperture mode and manual exposure cannot be combined (listing review). Bokeh sometimes blurs in-focus subject edges. Editing tools limited. Subscription cost. PetaPixel 2024/2025: lag, "a few stops short". Fjorden Camera (separate older app) requires the Fjorden grip and has no grip integration inside LUX (App Store reviewer).
- Sources: https://apps.apple.com/us/app/id6477182657?l=en-us , https://petapixel.com/2025/06/06/leica-lux-review-revisited-a-year-of-progression-but-still-a-few-stops-short , https://fstoppers.com/reviews/leica-lux-app-leica-looks-your-iphone-698878 , https://apps.apple.com/us/app/fjorden-camera/id1542528184

### Project Indigo (Adobe Labs)
- 3.8 from 737 (listing v1.2.0, Nov 19). Free, experimental, no Adobe account.
- Capture: Photo, Night, Long Exposure modes. Each shot is a merged burst, and Night lets you set the frame count. Manual focus, shutter, ISO, EC, WB with tint. Multi-frame super-resolution zoom ("SR"), macro, live histogram, **zebras**, level. "Natural look" embedded in DNG as a suggestion with raw pixels intact. Send to Lightroom. Tech previews: AI Denoise, Remove Reflections, Face Dewarp. 364 MB.
- Praise: the Natural look with a computational-stack approach. Free.
- Complaints: Adobe Community users report softer RAW than Camac or Google stacked RAW, and a request for single-frame DNG (Adobe said DNG-only capture is planned), heat and instability, shutter sounds during viewfinding, colour-consistency issues, lens-correction profile reset needed after import (May 2026). Listing reviews: exposure comp resets to auto when manual controls hide, macro cannot be toggled with manual open, several seconds of processing, stutter in low-power mode, blue tint in low light on iPhone 17 series (known issue).
- Sources: https://apps.apple.com/app/id6742591546 , https://community.adobe.com/t5/lightroom-ecosystem-cloud-based-discussions/p-introducing-the-project-indigo-camera-app/td-p/15337510 , https://helpx.adobe.com/project-indigo/get-started/faq.html (403, summary from search only)

### Blackmagic Camera (video)
- 4.8 from 25K. Free. Cloud storage paid.
- Capture: shutter angle, ISO, WB, audio HUD, ProRes (10-bit, up to 4K), H.264/265, Apple Log and Log 2, ProRes RAW in later versions, 3D LUT monitoring, anamorphic desqueeze, lens correction, false colour, zebras, peaking, histogram, frame guides, time-lapse, off-speed, Apple Watch, REST API, Blackmagic Cloud with live proxy to Resolve, iPad.
- Complaints: three taps to toggle false colour (reviewer), auto mode drift (shutter near 1/30, dynamic range loss), tap-to-focus also changes exposure, built-in Rec.709 LUT weak, wants waveform instead of histogram, crashes in long recordings on iPhone 11, LUT-under-record Media page crash (aggregator), complexity for casual use.
- Sources: https://apps.apple.com/us/app/id6449580241 , https://www.videomaker.com/reviews/software/blackmagic-camera-review-todays-best-camera-app-for-professionals/ , https://nofilmschool.com/blackmagic-camera-for-ios-211-update

### Final Cut Camera (Apple, video)
- App Store rating not fetched (unverified). Free app, but features such as multicam require Apple Creator Studio ($12.99/mo or $129/yr per MacRumors-linked coverage).
- Capture: v2.0 ProRes RAW open gate. v2.4 (Sept 2026): iPhone 18 Pro variable aperture, with iOS 27 pro video scopes, clean SDI out, genlock offset, Cinematic mode effects on ProRes and Apple Log footage. Zebra and waveform overlays (A13+). Tally light. Iphone-Mac USB-C link.
- Complaints: subscription gating (reader comments, not reviews). No independent hands-on review of 2.4 found.
- Sources: https://www.newsshooter.com/2026/09/29/final-cut-camera-version-2-4/ , https://www.apple.com/newsroom/2026/09/final-cut-camera-now-supports-variable-aperture-on-iphone-18-pro/ , https://macrumors.com/2026/09/29/apple-creator-studio-new-features , https://support.apple.com/guide/final-cut-camera/deva751720e2/ios

### Obscura (Ben McCarthy)
- 4.1 from 278 (US listing, low count). Free with Ultra: $1.49/wk, $3.99/mo, $24.99/yr, $74.99 one-time.
- Capture: RAW, ProRAW, HEIC, JPEG, Live Photos, portraits, video. Histogram, focus peaking, focus loupe, clipping highlights, spirit level, grid. Custom in-camera filters (2026.3), Aperture and Shutter Priority (2026.7), Apple Watch complications (2026.5). Camera Control and 18 Pro aperture: unverified.
- Praise: approachable, haptics (MacStories, TWiT 2026 roundup: friendliest for learning).
- Complaints: no JPEG/HEIC quality choice, imprecise exposure reticle, overwhelming at first.
- Sources: https://apps.apple.com/us/app/obscura-pro-camera/id1579306989 , https://www.macstories.net/reviews/obscura-2-review-an-approachable-manual-camera-app-with-tasteful-filters/ , https://twit.tv/posts/tech/best-iphone-camera-apps-2026-halide-obscura-and-beyond

### ProCamera (Cocologics)
- 4.7 from about 12K. Free plus subscription: $3.99/wk, $7.99/mo, $29.99/yr, lifetime $149.99 (and an "Up" lifetime $69.99). Add-ons: vivid HDR $3.99, Night and Long Exposure $3.99, Private Lightbox $19.99.
- Capture: auto, semi-auto, manual, focus peaking, histogram, RAW, ProRAW, TIFF, HEIF, JPG, 48MP, zoom to 24x, 4K video with ProRes, **timer and intervalometer**, Apple Watch remote, **Camera Control**, 18 Pro aperture, **external storage**, gimbal, constant-ISO bracketing and Smart Depth (premium), RAW exposure bracketing.
- Complaints: auto-exposure reliability after an update (2022), over-sensitive landscape rotation, stripped iPad version (2021), cluttered UI (guides), a 48MP save bug (2024, fixed), RAW sometimes failing to save (reviewer). Fragmented pricing.
- Sources: https://apps.apple.com/app/id694647259

### Camera M (bxb, LLC)
- 4.5 from 1.4K. $8.99 one-time (US listing). Version 10 adds aperture and exposure priority on iPhone 18 Pro.
- Capture: manual focus, ISO, shutter, WB with grey-card calibration, RAW, ProRAW, HEIF, TIFF, PNG, Burst, Timer, **Depth**, **Bracket**, Triple Photo, peaking, 4x loupe, RGB histograms, Camera Control, widgets, Shortcuts, Watch shutter.
- Praise: WB tool, ISO with auto shutter, one reviewer "better than Halide in most respects" (App Store review, subjective).
- Complaints: Shortcuts action gaps (telephoto switch, set ISO), historical magnifier freeze (fixed).
- Source: https://apps.apple.com/us/app/camera-m-pro-manual-camera/id1239098425

### Moment Pro Camera II
- 4.5 from 571. Free, rent-to-own $2.99/mo (12 months converts to lifetime) or $24.99 lifetime.
- Capture: "Natural" RAW-based pipeline, **Dynamic Range Enhancer** (Off/Light/Medium/Strong), **LUT import**, Auto/Shutter/ISO/Manual, WB, peaking, loupe, RAW, ProRAW, HEIF, JPG, TIFF, Apple Log, ProRes, HEVC, slow shutter, **waveform and histogram**, external storage and mics, **anamorphic desqueeze**, per-camera focal lengths (for Moment lenses), unlimited profiles, widgets, Shortcuts, Watch.
- Complaints: learning curve, stability (100 mm photos not saved, rapid multi-shot not processed, camera failing to load, per one reviewer), perceived developer focus on video.
- Source: https://apps.apple.com/app/id6748837351

### (Not Boring) Camera
- Covered for UI in the prior doc. For capture: manual controls and styles are free, RAW (DNG) is behind a paywall of about 14.99 GBP/yr (59.99 GBP lifetime), per coolcuration. Preview does not always match the saved photo. Stills only. Rating: unverified (not fetched).
- Sources: https://coolcuration.com/not-boring-camera-app-review-uk , https://apps.apple.com/app/not-boring-camera/id6737783441

### Zerocam
- 4.0 from 154. Free, $1.99-$34.99 unlock tiers.
- Capture: film "recipes" shareable by QR, RAW, 48MP RAW, **Bayer RAW (DNG)**, ISO, shutter, EC, WB, manual focus, **zebra warnings** in PRO, auto horizon and vertical correction, lock-screen camera, VoiceOver.
- Complaints: no tap-to-focus (developer: "not part of our vision"), shutter/lens button overlap on iPhone SE (fixed), neon highlights clip with harsh roll-off, Tom's Guide: no night mode, no front camera, not better than stock, paying monthly for zero-AI seems crazy.
- Sources: https://apps.apple.com/us/app/zerocam/id6483933438 , https://www.tomsguide.com/computing/mobile-apps/i-tried-this-zero-ai-app-on-the-iphone-15-pro-max-and-pixel-9-pro-to-see-how-good-the-cameras-actually-are

### Mood.camera
- Rating not fetched (unverified). 7-day trial, then free "random" mode only; lifetime or subscription.
- Capture: film emulation point-and-shoot, adjustable grain and tone per film, halation. Complaints: no live preview of the selected film, no RAW (users ask for RAW Max), no manual control.
- Source: https://apps.apple.com/us/app/mood-camera/id6472954208

### Lampa
- 4.7 from 363 (4.7/233 in an earlier snapshot). Free (5 captures/day), $4.99/mo, $29.99/yr, $59.99 lifetime.
- Capture: RAW processed with film/digicam profiles, no HDR or AI, grain-free profiles, post-shoot profile and exposure adjustment, RAW export (paid), Log for natural video (iPhone 15 Pro+), Lock Screen and Control Center.
- Complaints: high subscription price, photos sometimes not saving and iPhone Air front camera bug (both reported fixed).
- Source: https://apps.apple.com/us/app/id6478854930

### Mavis Camera (video; not on your list, noted as 2026 18 Pro adopter)
- 3.7 on an aggregator (low reliability). App free, Pro Pack $14.99, API $19.99.
- 8.2: iPhone 18 Pro aperture via Camera Control wheel, adjustable while recording; ProRes RAW on all iPhones including 4K and open gate to external SSD; HDMI output; waveform, vectorscope, false colour, zebras, peaking. Complaint: not casual-friendly.
- Sources: https://nofilmschool.com/mavis-camera-update-82 , https://apps.apple.com/us/app/id979227459?l=en-us

### Fjorden Camera
- Older Leica-owned app that needs a Fjorden grip. Unmaintained status unverified. Effectively subsumed by LUX. Source: https://apps.apple.com/us/app/fjorden-camera/id1542528184

### "No-AI / no-processing" newcomers (2026)
Only listings found, no independent reviews. All claims are developer claims.
- Truly Simple RAW Camera (free, uncompressed 14-bit Bayer DNG): https://apps.apple.com/app/id6773828027
- RawCam (free, open source, Apple caps third-party RAW at 12MP per listing): https://apps.apple.com/app/id6765531876
- Iris: Pro Camera (Zero AI, ISO/shutter/focus, peaking, luma waveform, zebras, +-1/2/3 EV HDR bracketing, original RAW export per search snippet): https://apps.apple.com/app/id6759491431
- Puro (v1.0 June 2026, single-exposure RAW DNG, free tier 15 Zero AI captures per month): https://apps.apple.com/app/id6772064633
- Better Camera: No AI, Proseezion, Unpro Camera (name "Unpro" itself unverified): listed in search, not examined. "NoFusion" returned no result (unverified/may not exist).

### Apple Camera (iOS 26 / iOS 27)
- iOS 27 (Sept 2026): customizable controls per mode on all supported iPhones. **iPhone 18 Pro/Pro Max only:** Pro controls (aperture, shutter speed, white balance, histogram; one source also lists ISO, which Macworld says is NOT manually settable), Photographic Styles 3 (texture and grain), Apple Reference Mode / Reference Images (provenance), variable aperture in four fixed stops f/1.48, f/1.8, f/2.8, f/4.0, Focus Tracking, focus peaking (Macworld). "Siri mode" visual intelligence. Process Zero is listed in Macworld's table row for Apple but that cell is ambiguous (unverified).
- Not found: waveform, zebras, bracketing controls in stock app.
- Sources: https://9to5mac.com/2026/09/15/ios-27-gives-camera-app-on-iphone-three-powerful-new-features/ , https://www.imaging-resource.com/news/apple-ios-27-adds-new-camera-and-photo-editing-features/ , https://macrumors.com/2026/09/09/iphone-18-pro-gains-manual-aperture-and-more , https://macworld.com/article/3264217/halide-mark-iii-vs-apples-new-iphone-18-pro-camera-app.html

## 2. Feature matrix
Y = documented in sources above, N = not found or explicitly absent, ? = unverified. "Look@cap" means a look/LUT applied or previewed at capture.

| App | RAW/ProRAW | Bayer/unprocessed mode | 48MP | Peaking/loupe | Zebra | Waveform | Histogram | Shutter/ISO priority | Look@cap | Bracketing | Long exp. | Camera Control | Apple Watch | Ext. storage | 18 Pro aperture | Video Log/ProRes |
|---|---|---|---|---|---|---|---|---|---|---|---|---|---|---|---|---|
| Halide III | Y | Y (Process Zero) | ? | peaking Y | ? | ? (older listing: Y) | ? | Y | Y | ? | ? | ? | ? | ? | Y (continuous) | N (Kino) |
| Kino | n/a (video) | n/a | n/a | peaking Y | ? | Y (colour) | ? | AutoMotion 180 | Y (LUT, bakes) | n/a | n/a | Y | ? | ? | ? | Y (Log, Log 2) |
| Leica LUX | Y | ? | ? | ? | ? | ? | ? | Y (aperture not with manual) | Y | ? | ? | ? | ? | ? | Y | ? |
| Project Indigo | Y (DNG) | partial (stacked) | ? | ? | Y | ? | Y | manual only | Natural look | burst merge | Y | ? | ? | ? | ? | N |
| Blackmagic | ProRes RAW | n/a | n/a | Y | Y | ? (user asks) | Y | shutter angle | Y (3D LUT) | n/a | time-lapse | Y | Y | ? | ? | Y |
| Final Cut Camera | ProRes RAW | n/a | n/a | ? | Y | Y | ? | ? | ? | n/a | n/a | ? | ? | ? | Y | Y |
| Obscura | Y | ? | ? | Y (+loupe) | clip highlights | ? | Y | Y | Y (custom filters) | ? | ? | ? | Y | ? | ? | Y (video) |
| ProCamera | Y | ? | Y | Y | ? | ? | Y | semi-auto | filters | Y (premium) | Y (add-on) | Y | Y | Y | Y | Y |
| Camera M | Y | ? | ? | Y (+4x loupe) | ? | RGB histograms | Y | Y | N | Y | ? | Y | Y | ? | Y | ? |
| Moment Pro II | Y | ? | ? | Y (+loupe) | ? | Y | Y | Y | Y (LUT import) | ? | slow shutter | ? | Y | Y | ? | Y (Log, ProRes) |
| (Not Boring) Camera | Y (paid) | ? | ? | Y | ? | ? | Y | N (no shutter priority) | Y (styles) | ? | ? | ? | ? | ? | ? | N |
| Zerocam | Y | Y (Bayer DNG) | Y | ? | Y (warnings) | ? | ? | manual | Y (recipes) | ? | ? | ? | ? | ? | ? | ? |
| Mood.camera | N | N | ? | N | N | N | N | N | N (no live preview) | N | N | ? | ? | ? | ? | ? |
| Lampa | Y (export) | RAW-based | ? | ? | ? | ? | ? | ? | Y | ? | ? | ? | ? | ? | ? | Y (Log) |
| Apple Camera (18 Pro) | Y (ProRAW) | ? | Y | Y (peaking) | N found | N found | Y | aperture/shutter, no ISO | Styles 3 | N found | ? | Y | ? | ? | Y (4 stops) | Y |

Note: blanks marked ? mean I did not find documentation, not that the feature is absent.

## 3. Top 10 unmet needs and recurring complaints (ranked)
Ranking is by how often the same issue appears across independent apps and sources, then by severity. Evidence is mostly App Store reviews and press, and is anecdotal.

1. **Preview does not match the saved file (looks, RAW, stacking, HDR).** (Not Boring) Camera: preview mismatch (coolcuration). Mood.camera: no live preview of the selected film. Halide looks are baked unless RAW. Indigo: Natural look is only a "suggestion" in the DNG, and Apple Photos doesn't render it (Adobe reply on listing). Leica: Looks-on-RAW inconsistent (PetaPixel 2025).
2. **Subscription fatigue and fragmented pricing.** Halide $19.99/yr or $59.99-$69.99, Leica $69.99/yr, ProCamera weekly to $149.99 lifetime, Lampa/Zerocam/Mood paid unlocks, FCC tied to $129/yr suite. Tom's Guide: paying monthly for zero-AI is "crazy". Not Boring gates RAW.
3. **RAW quality and fidelity versus processing.** Indigo RAW softer than Camac or Google stacked RAW, with a request for single-frame DNG. Apple caps third-party RAW at 12MP unless using ProRAW (RawCam listing). Halide 48MP manual issue (2023). ProRAW slower than native (Halide review, ProCamera).
4. **Stability, speed and shot loss.** Kino launch freezes and 5 s lens switching, Indigo freezes, heat and multi-second processing, Moment unsaved 100 mm shots, ProCamera 48MP and RAW save failures, Lampa photos not saving, Camera M multi-shot drops. Missed shots are the worst failure for a camera.
5. **Exposure control that fights the user.** Blackmagic tap-to-focus also changes exposure and auto drifts to slow shutter. Indigo EC resets when manual controls hide. ProCamera auto exposure regression. Halide manual blowing out and auto locking ISO (2020). Obscura imprecise exposure reticle. Apple's stock Pro controls offer no manual ISO (Macworld).
6. **Missing or half-implemented pro monitoring in photo apps.** Zebras only in Indigo, Zerocam (warnings), Iris (claimed). Waveform in video apps and Moment/Halide (older listing). Blackmagic users ask for waveform not just histogram. Apple's stock app shows histogram only per the iOS 27 coverage found. False colour exists only in video apps (Blackmagic, Mavis) and is 3 taps deep in Blackmagic.
7. **Mode conflicts and missing exposure modes.** Leica: aperture and manual cannot combine. Indigo: no priority modes. Not Boring: no shutter priority. Halide: priority modes arrived only in Mark III. Zerocam: no tap-to-focus at all. Indigo: macro cannot be toggled with manual controls open.
8. **Baked-in grades with no safety net.** Kino Instant Grade and LUTs burn in without unaltered Log backup (MacRumors forum, early). Halide looks permanent unless RAW. A RAW+look dual save is repeatedly requested (PetaPixel 2025 for Leica; Mood users ask for RAW).
9. **Hardware parity lag and device fragmentation.** iPhone 18 Pro variable aperture: Halide shipped continuous control within weeks, Apple's own app gives 4 stops, many apps had no support found (Obscura, Leica LUX 2.0 unverified). Kino and Blackmagic features gated by Apple Log (iPhone 15 Pro+). Apple Pro controls 18 Pro-only.
10. **Interface density and onboarding.** Obscura "overwhelming", Moment learning curve, ProCamera cluttered, Mavis "not for casual", Blackmagic "overly complex", Halide older "hidden controls" review, Zerocam shutter and lens buttons overlapping on SE. The opposite complaint also appears: Zerocam has "no settings".

## 4. Features only ONE app has (as far as found)
- Continuous (non-stepped) f-stop control on the 18 Pro main camera: Halide 3.2 (Apple has 4 stops, Mavis control by wheel is also present, so partially shared).
- Process Zero as an in-app single-frame "no computational" capture with Looks: Halide (others, such as Puro/Iris/Zerocam, copy the idea but are unreviewed).
- Lens simulations with simulated bokeh of named Leica lenses: Leica LUX.
- Merged-burst Night and Long Exposure with user-set frame count, plus Lightroom handoff and zebras in a free photo app: Project Indigo.
- Photo-RAW import from other cameras into an in-app editor: Halide Photo Lab (Canon, Sony, Nikon, Leica, Fuji, Hasselblad).
- Dynamic Range Enhancer plus LUT import plus anamorphic desqueeze in a photo app: Moment Pro Camera II.
- Grey-card white-balance calibration, Depth and Triple Photo modes: Camera M.
- Intervalometer, external storage and gimbal support in a photo app: ProCamera.
- Shareable film "recipes" via QR code: Zerocam.
- Multicam from multiple devices, SDI out, genlock offset, Mac USB-C link: Final Cut Camera.
- Live proxy to Resolve via Blackmagic Cloud and a REST API for remote control: Blackmagic (Mavis has an API too, so not strictly unique).
- Reference Images (capture provenance) and Photographic Styles 3 texture/grain: Apple Camera on iPhone 18 Pro.
- Motion-driven tilt lighting and haptic dial skeuomorphism: (Not Boring) Camera, covered in the UI doc.

## 5. What none of them do well (gaps for Latitude Cam)
- **One honest pipeline from viewfinder to file to editor.** None guarantees "what you see is what you save" across look, RAW and edit, and none stores the capture look as a reversible, re-editable parameter set that survives the Photos library. Looks are baked or only embedded as suggestions.
- **Pro monitoring in a stills app.** No stills app found combines zebras, waveform and false colour with a live look preview and a clean UI. Photo apps give histogram, peaking and at most zebras. Video apps give the rest.
- **Unprocessed capture without losing 48MP, speed or low light.** Process Zero is 12MP RAW Bayer, with noise and no night mode (Tom's Guide on Zerocam). No app offers a user-controlled multi-frame RAW stack that stays linear and editable apart from Indigo's partly baked version.
- **Capture-to-edit cohesion for a two-in-one app.** Halide Photo Lab is the only built-in editor found with RAW import, and Macworld calls Halide dated overall. Nobody pairs a manual camera with a full non-destructive editor that reads the same capture metadata (focus distance, aperture, bracketing set).
- **Burst, timers and bracketing combined with RAW.** Only ProCamera and Camera M document bracketing, and neither is praised for polish.
- **Camera Control as a real dial for every setting.** Support exists in Kino, ProCamera, Camera M and Mavis but there are no complaint-level reviews of quality, so fit is unknown.
- **Anamorphic and external-lens workflow for stills.** Only Moment documented, and only for video-style desqueeze.
- **A fair, predictable price.** Every serious app is subscription-forward. No one offers a clear one-time price for a full capture-plus-edit app without trial caps.
- **Reddit evidence is missing.** r/iPhoneography and r/iosapps threads could not be retrieved, so grassroots pain points are under-sampled. Re-check before locking the roadmap.

## 6. Verification flags
- Halide Mark III one-time price conflicts between $59.99 (Lux, PetaPixel, Engadget) and $69.99 (App Store listing, Macworld). Process Zero II specifics are from a search summary only.
- Leica LUX 2.0 contents, Obscura Camera Control and 18 Pro aperture, Mood.camera rating, Not Boring rating, Final Cut Camera rating are unverified.
- Macworld's table (shutter caps, Live Photos) is one author's testing, not independent confirmation.
- Developer-claim ratings and "no AI" claims on newcomers are unreviewed.
- iOS 27 and iPhone 18 Pro features come from launch-period press (Sept 2026) and may not be fully confirmed. Earlier leaks were discarded.
- Apple Developer Forums thread on the variable aperture API contained no usable detail. The `AVCaptureDevice` aperture API shape for iOS 27 is unverified here.
