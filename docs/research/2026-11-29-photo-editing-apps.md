# iOS photo editing apps: landscape study (late Nov 2026)

Purpose: input for the Latitude Cam rebuild (pro manual camera + photo editor, "authentic" pipeline, high colour accuracy and detail).

Method and honesty note. Facts come from App Store listings fetched 2026-11-29 (rating/price/version/"What's New"), vendor pages, and press. Reddit (r/iPhoneography, r/postprocessing, r/Lightroom) was NOT directly reachable with the tools used; no Reddit quotes are included. Where a point is not confirmed by a fetched source it is marked **unverified**. App Store ratings are US-storefront snapshots and drift. Several listing fields (HDR, non-destructive) are simply silent on the page; "not claimed" does not mean "absent". Several press roundups are marketing-adjacent (Skylum, Evoto, imagine.art, Unstar); they are used only for complaint themes, flagged as such.

Context facts that shape everything below:
- iOS 27 / macOS 27 ship Apple's "RAW 9" Core Image RAW pipeline (ML demosaic+denoise combined; first major revision since 2017). Apps adopt it via `CIRAWFilter`; it is not the default for third parties, and needs OS 27. (DPReview, WWDC26 session 305, Apple dev forums thread 843445 reports wrong-colour output in a dev beta.)
- Apple Creator Studio (Jan 2026, $12.99/mo or $129/yr) bundles Pixelmator Pro (now on iPad) and Final Cut/Logic. Pixelmator for iOS is no longer updated. Photomator remains a separate purchase and its listing last shows v3.4.15.
- "iPhone Duo" (a foldable iPhone) appears in 2026 release notes for Capture One, Dehancer, RNI Films and Halide. Layout adaptation is now a live concern for any new app.

---

## 1. Per-app notes

### Adobe Lightroom (iOS)
- Rating: 4.8 from ~340K (US App Store). v12.0.11, iOS 18+. Source: https://apps.apple.com/us/app/adobe-lightroom-photo-editor/id878783582
- Model: Free tier; paid via Premium plans (listing shows e.g. Premium Yearly 100GB $49.99, Lightroom 1TB $9.99/mo, plus an "AI Photo Enhancer & Blur" $49.99 IAP). Apple-billed only; an Adobe community post (May 2026) complains there is no way to pay outside Apple billing: https://community.adobe.com/questions-6/alternative-way-to-pay-for-lightroom-mobile-app-ios-1625284
- Editing: non-destructive, cloud catalogue (own library, not Photos library); edits sync across devices. Fstoppers calls it "Best Editor", notes AI masks, healing, geometry, RAW editing, batch and sync are paywalled and there is no one-time option: https://fstoppers.com/guide/best-mobile-apps-photographers-2026
- RAW engine: Adobe Camera Raw lineage (listing text does not state it; **unverified** on-page). Generative Remove/Expand, Quick Actions edit suggestions (v12.0.11), batch, presets, colour grading claimed on listing.
- Camera: built-in camera with Automatic / Professional / HDR modes; preset applied before capture; DNG or JPEG toggle; "Save Original" alongside edited capture. https://helpx.adobe.com/ee/lightroom/mobile/add-and-capture-photos/capture-photos/camera-workspace.html
- HDR: HDR export formats JPG (gain map), AVIF, JXL, TIF per Adobe help (one fetch of help via search summaries; Adobe help pages returned 403 on direct fetch). Adobe's own docs say iOS did not support Lightroom's JPG gain map data (it shows SDR in other apps); forum reports that ISO gain maps are not retained by iCloud/iMessage and that mobile-exported negative `minGainmap` values produce odd results outside Adobe apps (Jan 2026 thread; Adobe replied negative values are valid in the ISO standard): https://community.adobe.com/t5/lightroom-ecosystem-cloud-based-discussions/lightroom-mobile-gainmap-problem/m-p/15653496 . Treat the exact current export matrix as **unverified**.
- Complaints: price/sub growth, sync reliability, big-RAW performance ("Lightroom Mobile named top for sync reliability" in Unstar analysis; vendor source, 35% paywall figure is its only stat): https://unstar.app/pl/blog/photo-editing-app-reviews-what-creators-hate-most-2026 . Fstoppers "Real reason photographers are leaving Adobe": cost, unwanted generative AI, sluggishness; XMP portability weakening lock-in: https://fstoppers.com/software/real-reason-photographers-are-leaving-adobe-901527 . App Store reviewer: "Mobile Lightroom design is clunky" (3-star, 2024).

### Darkroom
- Rating: 4.8 from 29K (App Store); site claims 4.8 from 119K+ ratings (cross-store, vendor claim). v7.7. https://apps.apple.com/us/app/id953286746 , https://www.darkroom.co/
- Model: Free + IAP: Monthly $9.99, Yearly $39.99, Lifetime "Unlock Everything Forever" $99.99. Free to edit; paid tier (Darkroom+) is required on export for AI masks, colour grading, curves, selective colour, bloom/halation. Unstar names Darkroom for "subscription confusion" (vendor-source).
- Editing: non-destructive, edits live inside the Apple Photos library (no import/export), iCloud sync, Shortcuts/widgets, Mac/iPad/Vision. RAW and ProRAW at 16-bit depth (listing). Engine = Apple RAW decoder (**inferred** from Photos-library design; not stated).
- Colour: curves, selective colour, film LUT presets, colour grading, 4K/8K video grading, grain. Masks: depth/object, "Magic Select". Batch/copy-paste adjustments. 4,079 community presets (site).
- HDR: v7.7 notes "HDR gain maps are preserved when editing metadata". No marketed HDR editing; HDR editing/export **unverified**.
- Praise: "grain simulation and iOS-native feel", speed. Complaints: crashes on large batch (2023 iPad review), subscription confusion. Reviewer wanted anamorphic desqueeze.

### Photomator (Apple/Pixelmator) and Pixelmator Pro
- Photomator: 4.5 from 3.9K; v3.4.15 (Aug 27); $7.99/mo, $29.99/yr ($39.99 listed too), Lifetime $119.99 (also $79.99 offer). https://apps.apple.com/us/app/photomator-photo-editor/id1444636541
- Editing: non-destructive; edits sync to Photos or Files; 750+ RAW formats incl. ProRAW (Apple RAW engine); ML: subject/sky/background masks, Denoise, Super Resolution, Smart Deband, Repair, auto-enhance. HDR editing not claimed on page (**unverified**). Reviewer request (2024): JXL export and wider colour spaces.
- Status risk: not in Creator Studio; last major update shown is old; its future is a user worry (Wikipedia/MacRumors). Not confirmed discontinued. https://www.macrumors.com/2026/01/13/pixelmator-no-longer-being-updated/
- Pixelmator Pro (iPad + Mac only, **no iPhone app found**): 4.5 from 670; v5.0; free + $12.99/mo or $129/yr, or Creator Studio; Generate Fill, Refine Mask, super-resolution, opens HDR images, AVIF/HEIF/PSD. Reviewers object to one-time-purchase to subscription move. https://apps.apple.com/us/app/id6746662575

### VSCO
- 4.7 from 279K; v463.0.3. Plus $9.99/mo or $39.99/yr; Pro $14.99/mo or $69.99/yr. 200+ presets incl. film-style "Film X"; paste an edit to up to 100 photos; "AI Lab" (Pro): remove distractions, upscale, repair; new Retouch (skin smoothing) in Nov 2026. https://apps.apple.com/us/app/vsco-photo-video-editor/id588013838
- Own catalogue and social feed; RAW editing "trails Lightroom" (Fstoppers). Complaints: free-tier limits and paywalls (Unstar), feed distraction, confusing Recipes (2023 review).

### Snapseed (Google, v4.2.2 on iOS)
- 4.9 from 32K. Free, no ads/subs/watermark. https://apps.apple.com/us/app/snapseed/id439438619 . 3.0 relaunch June 2025 (https://9to5google.com/2025/06/12/snapseed-3-0-update-iphone/), 4.0 May 2026 with Batch Edit, One-Touch Masking, built-in Snapseed Camera (11 film emulations, Pro mode ISO/shutter/focus) whose "effects can be edited or reset later": https://9to5google.com/2026/05/08/snapseed-4-android-update/
- RAW Develop (JPG/RAW; save non-destructive or export JPG). HDR not mentioned. No sync/library/culling (Fstoppers). Complaints: new UI "cluttered" (Dec 2025 and May reviews), RAW files from some cameras hang in Develop (reviews), long-term Google commitment doubted.

### RAW Power (Gentlemen Coders)
- 4.6 from 875; $9.99 one-time. v3.5.6. "Real-time control of Apple's RAW engine" (noise reduction, black point, gamut mapping), curves with Linear and Lab modes, LUTs, batch, presets, copy/paste, histogram with clipping; works inside iCloud Photo Library or Files; round-trips with macOS RAW Power. No HDR claim. https://apps.apple.com/us/app/raw-power/id1250601531

### Nitro Photo (Gentlemen Coders)
- 4.8 from only 65 ratings. Free + 7-day trial; Monthly $3.99, Annual $29.99, Lifetime $49.99; Full Version $99.99 (discounts for RAW Power owners). v2026.09 adds support for Apple's new RAW decoder (OS 27), captions/keywords/ratings written to Photos library on OS 27, faster masking. AI subject/background masks, linear/radial gradients, edge-aware brush; Levels, curves (also on masks), HSL, split toning. HDR not mentioned. https://apps.apple.com/us/app/nitro-photo/id1591292532

### Capture One (iPhone/iPad)
- 3.4 from 332 (lowest in the set). v4.3.2. Mobile $10.99 / All-in-One $39.99 (period labels not shown); 7-day trial. Strengths: tethering to iPhone/iPad (wired/wireless), colour calibration, 550+ cameras, styles via AirDrop, export to Capture One Pro keeping edits. Reviews (2023-2025): "feels like it's in an early beta stage"; lacks masking/local adjustments, layers, healing, curves; billing/trial complaints. https://apps.apple.com/us/app/capture-one/id1514081672 . A developer reply said layers and masks were next; not confirmed shipped (**unverified**).

### Affinity (Canva), new unified app on iPad
- Free core tools, Canva account required, AI tools behind premium Canva sub; launched Nov 2026; **iPad only, no iPhone version announced**. "Fully fledged RAW image processor"; masks via Apple Pencil. Non-destructive/HDR/colour-management claims **not covered** by sources. Older Affinity Photo 2 for iPad is free but cannot open files from the new desktop edition. https://petapixel.com/2026/11/02/all-new-free-affinity-app-brings-photo-editing-sketching-and-vectors-to-ipad/ (403 on direct fetch; summary via search) , https://www.digitalcameraworld.com/tech/software/now-you-can-take-affinity-everywhere-following-ipad-app-release-and-yes-its-free

### Afterlight
- 4.71 from ~59.3K (third-party aggregator; v5.1.1.1, Feb 2026). RAW and film presets; no batch editing or cross-device sync per iTechGuides (secondary, **unverified**). Reviews mention editor opening black from Photos. https://apps.apple.com/us/app/afterlight-film-photo-editor/id1293122457

### RNI Films
- 4.8 from 9.1K; v5.50.0. Free + packs ($3.99) + Pro sub (~$9.99/yr listed). Modelled grain engine ("Grain 2.0"), Bloom, Halation, new "Analog Feel" softening, HSL, HDR editing and export added in 5.10, Siri/Shortcuts, RAW (draft-mode viewport "may show minor artefacts that do not appear on export"). Non-destructive not claimed on page. Complaints: custom preset saving, favouriting, subs. https://apps.apple.com/us/app/id1017098672

### Dehancer (iOS)
- 4.3 from 446; v7.3. 86 stock presets, Lab with Grain, Bloom, Halation; gate weave/film breath for video; RAW is **beta**; batch since 6.0. Export-gated pricing: Photo $4.99/mo or $49.99/yr; Photo+video $9.99/mo or $89.99/yr; $150 one-year non-renewable. Complaint: no lifetime on iOS, export performance (2024). LUT import/HDR not mentioned. https://apps.apple.com/us/app/id6443648413

### Tezza / mood.camera / Filmbox / others
- Tezza: Pro $6.99/mo or $39.99/yr; Luxe $9.99/$59.99; complaints of billing/restore errors and an Instagram-follow gate for one preset (App Store reviews via search). Rating **unverified**.
- mood.camera: 7-day trial, then free but locked to "random" emulation; paid = lifetime or monthly; deliberately no live preview; reviewers praise grain, some report inconsistent skin tones. Rating **unverified**. https://apps.apple.com/us/app/mood-camera/id6472954208
- Filmbox (iOS): $3.99, 7 film stocks, iOS 18+, no subs/ads/tracking. A camera/filter app, not a general editor. Rating **unverified**. https://apps.apple.com/app/filmbox/id6759696697 . Filmborn (Mastin Labs) is a separate film-stock app.
- Polarr: free + subs (Pro listing $7.99/mo, $47.99/yr). Reviewers: "now you have to pay to use anything"; current rating **unverified**. https://apps.apple.com/us/app/polarr-photo-filters-editor/id988173374
- Newcomer found: Maple: Raw Photo Editor (Helix Ten), since Sept 2026, 2 ratings, claims non-destructive RAW + library + colour control; not verified (403). No major-vendor new editor in 2026 other than Snapseed 4, Halide Mark III, Affinity iPad and Pixelmator Pro iPad.

### Halide Mark III (capture + Photo Lab editor) and Kino
- Halide: 4.4 from ~14K; v3.4.1; iOS 18+; Pro Camera + Editor + Lessons $19.99 or $9.99 tiers, one-time $69.99 (listing); press says new customers $59.99 lifetime / $19.99 yr; existing Mark II owners/subs free upgrade. https://apps.apple.com/ca/app/halide-mark-iii-pro-camera/id885697368 , https://www.redsharknews.com/halide-mark-iii-looks-photo-lab-raw-editor
- Looks (five, with colourist Cullen Kelly: Valencia, Rembrandt, Zephyr, Chroma Noir...): described as built into how the camera captures. Lux advises you "pick the final look at the time of capture", but if undecided "shoot RAW and try different looks in Image Lab" after the fact; Process Zero (no computational photography; II adds HDR); Tone Fusion highlight/shadow slider (not AI). Film looks include halation and grain, toggleable. https://www.lux.camera/mark-iii-looks/ (preview-era text), https://engadget.com/2182499/halide-mark-iii-adds-a-built-in-editor-to-the-popular-camera-app (Photo Lab: Quick Edit tab + colour balance/exposure sections; looks re-editable in Photo Lab)
- RAW import from standalone cameras (Canon, Nikon, Sony, Fujifilm, Leica, Hasselblad) still beta-flagged in press. Daring Fireball linked it as a workflow where you can "shoot with a look applied, then change it later" (as summarised in a fetch; Gruber's own text is short). Non-destructive/sidecar status **unverified**. Process-Zero-as-baked vs layer: article says it doesn't state. Missing items from Mark II at preview (custom WB, focus peaking) were later restored per the v3.4 notes (focus peaking listed).
- Kino (video): $9.99; Apple Log 2 (Mar 2026); Lux said it plans to unify the rendering pipeline between Kino and Halide. https://petapixel.com/2026/03/05/iphone-video-camera-app-kino-adds-apple-log-2-support/ . No photo features.
- Context: Lux turbulence (co-founder de With left for Apple, Jan 2026, per Engadget).

### Apple Photos editor (iOS 26 / 27)
- iOS 26: Photographic Styles editable after capture on iPhone 16+ (Apple's older Filters shown for older-iPhone photos); styles apply to HEIF capture, not ProRAW capture (AOL piece, pre-iPhone 17; **unverified** now), though Filters/edits can still be applied to RAW in the editor. Adaptive HDR editing limitations: **no reviewer coverage found**.
- iOS 27 (WWDC26): Extend, Reframe, upgraded Clean Up (Apple Intelligence); RAW 9 decoding comes to Photos automatically, including reprocessing of old RAWs. https://9to5mac.com/2026/06/16/heres-everything-new-for-apple-photos-in-ios-27/ , https://www.dpreview.com/articles/6744459009/apple-core-image-raw-9-processing
- Seam bug evidence: iOS 27 DB3 developer report that photos taken in third-party apps have Photographic Styles applied (https://developer.apple.com/forums/thread/837436). TechRepublic: new Texture and Grain controls not available on iPhone 16/17 captures (secondary, **unverified**).

---

## 2. (a) Feature matrix

Legend: Y = claimed/verified on a fetched source; P = partial; N = not claimed on fetched source (NOT proof of absence); ? = unverified.

| App | Rating (count) | Price model | Non-destr. | Edits inside Photos library | RAW engine | Curves | HSL / selective colour | Colour grade wheels | LUT import | Film emulation | Grain/halation | AI masks | HDR edit | HDR export | Denoise/SR | Batch / paste |
|---|---|---|---|---|---|---|---|---|---|---|---|---|---|---|---|---|
| Lightroom | 4.8 (340K) | Sub | Y | N (own cloud) | Adobe | Y? | Y? | Y | ? | presets | ? | Y | Y | JPG gain map, AVIF, JXL, TIF | Gen AI, enhancer IAP | Y |
| Darkroom | 4.8 (29K) | Free + sub / $99.99 lifetime | Y | Y | Apple (inferred) | Y (paid) | Y (paid) | Y (paid) | N (presets are LUT-like) | LUT-style presets | grain; bloom+halation (paid) | Y (paid) | N? | gain map preserved on metadata edit | N | Y |
| Photomator | 4.5 (3.9K) | Sub / lifetime | Y | Y | Apple (750+ RAW) | Y | Y | ? | ? | presets | ? | Y | N? | ? | Denoise, SR, deband | Y |
| Pixelmator Pro iPad | 4.5 (670) | Sub (Creator Studio) | layers | via Photos share | own/Apple (750+) | ? | Y | ? | ? | ? | ? | Y (Refine Mask) | opens HDR | AVIF/HEIF | SR | ? |
| VSCO | 4.7 (279K) | Sub | Y | N (own) | weaker | ? | HSL | ? | ? | film presets | grain | Y (Pro AI) | N | N | upscale (AI Lab) | paste to 100 |
| Snapseed | 4.9 (32K) | Free | Y (stack) | N | own RAW Develop | Y | Y | N | N | camera film emulations | grain | One-touch | N? | N | N | Batch Edit |
| RAW Power | 4.6 (875) | $9.99 | Y | Y | Apple | Y (Linear+Lab) | Y? | ? | Y | N | N | N | boost/recovery sliders | N? | NR | Y |
| Nitro | 4.8 (65) | sub/lifetime | Y | Y (sync) | Apple (new RAW 9) | Y (+masks) | HSL, split-tone | split tone | ? | N | N | Y | ? | ? | NR, moire | Y? |
| Capture One iOS | 3.4 (332) | Sub | Y (own sync) | N | Capture One | N claimed | ? | N | styles | styles | N | N (asked for) | ? | ? | ? | styles |
| Affinity (iPad) | ? | Free (AI = Canva sub) | ? | N | ? | ? | ? | ? | ? | ? | ? | pencil mask | ? | ? | AI NR (paid) | ? |
| Afterlight | 4.71 (59K, 3rd-party) | Sub/lifetime | ? | N | iOS RAW | ? | ? | ? | ? | film | dust/grain | N | N | N | N | N (3rd-party) |
| RNI Films | 4.8 (9.1K) | Free + packs + sub | ? | N (own) | iOS RAW | ? | HSL | ? | ? | stock presets | modelled grain, halation, bloom | N | Y | Y | N | ? |
| Dehancer | 4.3 (446) | export-gated sub | project | N | beta | ? | ? | Y (grade) | N | 86 stocks | grain/bloom/halation/gate weave | N | N | N | N | Y |
| Halide Mark III | 4.4 (14K) | $20/yr or ~$60-70 once | ? | N (own, plus camera roll) | Apple + Process Zero | ? | colour balance | ? | N | 5 looks | halation, grain | N | Y | HDR looks | Tone Fusion (no AI) | ? |
| Apple Photos | built-in | free | Y | native | Apple RAW 9 (OS 27) | Y (iOS 26 adj.) | Y | N | N | Styles/filters | N | Clean Up, subject | Adaptive HDR | native | RAW 9 NR | copy/paste |

(Cells marked Y? / ? mean the fetched sources did not settle it.)

---

## 3. (b) Top 10 unmet needs / recurring complaints, ranked

Ranking is judgment, weighted by breadth of evidence. Evidence is thin on Reddit (inaccessible); App Store reviews and press are the basis.

1. **Subscription fatigue and paywalled core tools.** Lightroom (no one-time option; AI masks, healing, batch, sync paywalled), VSCO free-tier limits, Photomator/Pixelmator moved or priced as sub, Polarr "now you have to pay", Dehancer iOS has no lifetime, Capture One trial billing complaints. Unstar: ~35% of 1-star reviews (vendor source, unreliable method). Evidence: https://fstoppers.com/guide/best-mobile-apps-photographers-2026 , Pixelmator Pro listing, Polarr/Dehancer reviews. Counter-signal: one-time options (RAW Power $9.99, Darkroom lifetime $99.99, Halide ~$60, Snapseed free) draw explicit praise.
2. **HDR is not round-trippable.** Gain-map JPEG from Lightroom shows SDR elsewhere; ISO gain maps lost on iCloud/iMessage (forum); odd negative-gain results vs Android UltraHDR; most editors do not even claim HDR editing (Darkroom, Photomator, RAW Power, Nitro, Snapseed, Dehancer pages are silent). Only RNI Films, Lightroom, Halide and Pixelmator Pro (opens HDR) claim any HDR path. https://community.adobe.com/t5/lightroom-ecosystem-cloud-based-discussions/lightroom-mobile-gainmap-problem/m-p/15653496
3. **Sync and library trust.** Lightroom sync losing/misplacing edits (Unstar); Darkroom/Photomator write into Photos, which risks edit-history portability; Capture One mobile is "early beta"; VSCO reviewer reported deletion from phone also removed from VSCO (2020). Nitro now writes captions/keywords/ratings into the Photos library only on OS 27, an admission this was missing.
4. **Mobile editors lack serious local/colour tools.** Capture One: no masks, layers, healing, curves (reviews); Snapseed no library/sync; Afterlight no batch; Dehancer RAW only beta; Halide editor young. Pro-grade colour (calibration, point colour, profiles) is largely absent on iPhone except in Lightroom/Darkroom+.
5. **Film emulation is mostly LUT/preset deep; fine modelling is rare and gated.** Only RNI (Grain 2.0, bloom, halation, Analog Feel), Dehancer (Lab, gate weave) and Darkroom+ (bloom/halation) model beyond a LUT; most others are presets. Users still request custom preset saving (RNI), mono grain (RNI), anamorphic desqueeze (Darkroom), ordering/favourites. Authenticity is judged by grain, halation, soft colour transitions.
6. **RAW quality and compatibility.** RAW from third-party cameras hangs/unsupported in Snapseed and struggled in Photomator (Fuji RAW; secondary source); RAW 9 promises ML demosaic+denoise but is OS 27-only, not default for third parties, and shows wrong colours in a dev beta. Detail/denoise differences between engines are not independently tested (DPReview: no independent tests yet).
7. **Stability and speed on large libraries/files.** Darkroom crash editing ~1,500 photos; Lightroom Mobile big-RAW slowness; Dehancer export frame-rate; Afterlight black screen; Capture One tether/export reports. https://apps.apple.com/us/app/id953286746
8. **AI features that overreach or underdeliver, plus generative cost.** Fstoppers: "AI experiments that working photographers did not ask for"; Adobe AI enhancer as a $49.99 IAP; Affinity AI behind Canva premium; Pixelmator "Intelligence Usage Pack" $49.99; VSCO Retouch skin smoothing contradicts "authentic". Halide's "AI-free" stance is a marketed contrast: https://petapixel.com/2026/01/28/halide-mark-iii-doubles-down-on-ai-free-iphone-photography/
9. **Colour management and export control.** Requests for JXL export and wider colour spaces (Photomator reviewer 2024); no app documents a working-space/soft-proof model on iPhone (all N/unverified); Display P3 handling not stated by any listing.
10. **UI regressions and UX friction.** Snapseed 4 "cluttered"; Lightroom "clunky" import; VSCO feed distraction; Apple Photos iOS 18 redesign backlash (MacStories); Tezza Instagram-follow gate; poor in-app help (Lightroom reviewer).

---

## 4. (c) Capabilities only ONE app has (from this evidence)

- **In-app capture styles stored as re-editable looks with a purpose-built editor, no AI, from a colourist**: Halide Mark III (Looks + Photo Lab + Process Zero re-render of ProRAW/Process Zero after the fact). (Looks are described as built into capture; "re-editable" scope is partial.)
- **Apple-grade, system-wide Photographic Styles re-editable after capture** (iPhone 16+): Apple Photos/Camera only.
- **Systemwide Apple Intelligence Extend/Reframe (perspective reframing)**: Apple Photos iOS 27 only.
- **Tethered capture to a desktop RAW editor with edit/rating continuity (Capture One Pro round-trip)**: Capture One only.
- **Mac round trip for RAW editing with live control of Apple's RAW engine, Linear and Lab curves, one-time $9.99**: RAW Power only (Nitro shares the developer).
- **Photos-library-native editing with 16-bit RAW plus 4K/8K video grading in one app and a lifetime option**: Darkroom (closest competitor Photomator lacks video grading on page).
- **Gate weave / film breath video-film effects**: Dehancer only.
- **Documented HDR editing and export in a film-emulation app with a custom grain engine**: RNI Films.
- **Free built-in camera with film emulations plus RAW Develop and no-ads**: Snapseed 4.
- **Cross-device cloud catalogue with generative remove/expand and cloud sync**: Lightroom (VSCO and Photos sync are narrower).
- **Cross-platform free pro raster/vector/layout app**: Affinity iPad (iPad only).

None of these claims were exhaustively checked against every app; "only" means no other app in this set advertised it.

---

## 5. (d) Capture + edit in one app: how well, and where the seam hurts

Apps that integrate both:
- **Halide Mark III** (best-in-class integration of photo capture and editor; Looks built into capture, Photo Lab to swap them on RAW). Seam: Lux itself says to pick the look at capture; only RAW/ProRAW/Process Zero captures can be re-looked after; whether the edit is non-destructive/sidecar is not stated; edits not documented as carrying to other apps. Also: Halide is an app of its own catalogue plus camera roll; RAW import from non-iPhone cameras is beta. Preview-era notes admitted missing features vs Mark II.
- **Snapseed 4**: Camera effects "can be edited or reset later"; Pro mode manual controls; seam is shallow (a look chosen at capture is stored so it can be reset, but no Photos-library sync, no HDR, no tethering). Detail of whether the RAW is retained alongside is **unverified**.
- **Lightroom**: Camera with presets applied before capture, DNG/JPEG toggle, "Save Original" saves both original and edited capture. Seam: a preset applied at capture can be baked unless "Save Original" is set; HDR-capture/export coupling and ProRAW-vs-DNG choice leaks into export; fine for cloud, not for Photos.
- **Apple Camera + Photos**: tightest seam (same OS pipeline, Photographic Styles re-editable on iPhone 16+; RAW 9 reprocesses old RAWs). Seam hurts for third-party apps: iOS 27 DB3 report of styles applied to third-party captures; Texture/Grain controls reportedly unavailable on iPhone 16/17 captures (secondary); styles not available when shooting ProRAW (older source).
- **Capture One mobile**: tethering is capture-adjacent; the seam is the desktop catalogue, not the phone editor.
- **Others** (Darkroom, Photomator, Nitro, RAW Power, VSCO, RNI, Dehancer, Afterlight, Polarr, Pixelmator): editors only; capture lives in Apple Camera/Halide, and the handoff is via Photos, where they rely on Photos' edit data (sidecar-like "adjustment data") which other apps cannot read.

Pain points at the seam:
1. **Baked vs re-editable.** Looks chosen at capture are baked for JPEG/HEIC output (Halide's own advice); only RAW preserves choice.
2. **RAW+look round trip.** Halide re-renders ProRAW/Process Zero with a Look, but that look model is private to Halide; moving the RAW to Lightroom/Darkroom drops it.
3. **Edits do not carry between apps.** Photos library edit data is app-specific; Lightroom is a separate catalogue; Capture One keeps edits only toward Capture One Pro; Darkroom/Photomator write to Photos but their adjustments are not interchangeable.
4. **HDR assumptions diverge** (gain map vs AVIF/JXL; Apple-encoded vs ISO gain maps), so a capture's HDR intent may not survive an edit-export round trip.
5. **Computational photography leaks in** (Deep Fusion/auto-enhance; Process Zero as a mitigation), so "authentic" capture needs a documented processing state recorded with the file.

---

## 6. Implications for Latitude Cam (opinionated)

- The open space is the **seam**: a camera that records the look as editable data (not pixels) plus the RAW, with a sidecar/XMP-style portable description so the same look re-renders in the editor, in Photos, and on another device. No competitor documents this end to end.
- HDR: ship a single, spec-correct HDR output path (ISO 21496-1 gain map HEIF/JPEG, and optionally AVIF) with a verified display check; this is the loudest technical gap.
- Pricing: a one-time or low lifetime price is a competitive wedge (RAW Power, Halide, Darkroom lifetime are praised; Adobe/VSCO/Dehancer criticised).
- Film modelling: LUT is table stakes; grain/halation/bloom modelled and toggleable (RNI, Dehancer) is the differentiator, with an "AI-free, no generative" stance (Halide) as positioning.
- Adopt Apple RAW 9 via `CIRAWFilter` when OS 27 is the floor, but QA colour (dev-beta wrong-colour report).
- Design for the iPhone Duo layout from the start (appears in four vendors' notes).

## 7. Not verified / gaps
- Reddit threads (r/iPhoneography, r/postprocessing, r/Lightroom): not reachable; no user quotes from there.
- MacStories, PetaPixel, DPReview content: only a few pages fetched (DPReview RAW 9; MacStories Photos review page had no editing detail; PetaPixel Affinity page was 403).
- Lightroom's current HDR/AVIF/JXL gain-map matrix and colour-management specifics; Adobe help pages returned 403.
- Darkroom and Photomator HDR editing/export, working colour space, soft proofing: no source found.
- Tezza, mood.camera, Filmbox, Polarr, Afterlight, Affinity ratings; Tezza/mood/Filmbox/Maple feature depth.
- Whether Halide Looks/edits are non-destructive or stored as sidecar; whether Photo Lab is on iPhone vs iPad only.
- Whether Snapseed Camera retains RAW alongside the looked JPEG.
- Photographic Styles behaviour with ProRAW on iPhone 17 and Adaptive HDR editing limits.
- Third-party claim (Fstoppers) that Adobe agreed to acquire Topaz Labs (June 2026): single source, not confirmed.

## 8. Source URLs
- https://apps.apple.com/us/app/adobe-lightroom-photo-editor/id878783582
- https://apps.apple.com/us/app/id953286746
- https://www.darkroom.co/
- https://apps.apple.com/us/app/photomator-photo-editor/id1444636541
- https://apps.apple.com/us/app/id6746662575
- https://www.macrumors.com/2026/01/13/pixelmator-no-longer-being-updated/
- https://apps.apple.com/us/app/vsco-photo-video-editor/id588013838
- https://apps.apple.com/us/app/snapseed/id439438619
- https://9to5google.com/2026/05/08/snapseed-4-android-update/
- https://apps.apple.com/us/app/raw-power/id1250601531
- https://apps.apple.com/us/app/nitro-photo/id1591292532
- https://apps.apple.com/us/app/capture-one/id1514081672
- https://apps.apple.com/us/app/id1017098672
- https://apps.apple.com/us/app/id6443648413
- https://apps.apple.com/ca/app/halide-mark-iii-pro-camera/id885697368
- https://www.lux.camera/mark-iii-looks/
- https://engadget.com/2182499/halide-mark-iii-adds-a-built-in-editor-to-the-popular-camera-app
- https://mjtsai.com/blog/?p=52023
- https://petapixel.com/2026/01/28/halide-mark-iii-doubles-down-on-ai-free-iphone-photography/
- https://petapixel.com/2026/03/05/iphone-video-camera-app-kino-adds-apple-log-2-support/
- https://www.dpreview.com/articles/6744459009/apple-core-image-raw-9-processing
- https://developer.apple.com/forums/thread/843445
- https://developer.apple.com/forums/thread/837436
- https://9to5mac.com/2026/06/16/heres-everything-new-for-apple-photos-in-ios-27/
- https://community.adobe.com/t5/lightroom-ecosystem-cloud-based-discussions/lightroom-mobile-gainmap-problem/m-p/15653496
- https://helpx.adobe.com/ee/lightroom/mobile/add-and-capture-photos/capture-photos/camera-workspace.html
- https://fstoppers.com/guide/best-mobile-apps-photographers-2026
- https://fstoppers.com/software/real-reason-photographers-are-leaving-adobe-901527
- https://unstar.app/pl/blog/photo-editing-app-reviews-what-creators-hate-most-2026
- https://www.digitalcameraworld.com/tech/software/now-you-can-take-affinity-everywhere-following-ipad-app-release-and-yes-its-free
- https://apps.apple.com/us/app/afterlight-film-photo-editor/id1293122457
- https://apps.apple.com/us/app/mood-camera/id6472954208
- https://apps.apple.com/app/filmbox/id6759696697
- https://apps.apple.com/us/app/polarr-photo-filters-editor/id988173374
