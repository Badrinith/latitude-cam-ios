# Submission checklist: Film-Prograph 2.0 (6), an update

Version 1.0.0 (3), the old design, has been on the App Store since 6 December 2026. Apple takes no more builds of 1.0.0, so the new design goes out as 2.0.

## Done in the code
- [x] Version 2.0, build 6 (`MARKETING_VERSION`, `CURRENT_PROJECT_VERSION` in `Latitude2/project.yml`)
- [x] iPhone only: `TARGETED_DEVICE_FAMILY` 1 on the app target (XcodeGen's app default 1,2 overrode the project base, so builds 1 and 2 also listed iPad); Mac and Vision Pro "Designed for iPhone" off in the build and in Pricing and Availability
- [x] Home-screen name "Film-Prograph"; category Photography
- [x] `ITSAppUsesNonExemptEncryption` = NO (no export compliance question on upload)
- [x] Privacy manifest `Latitude2/App/PrivacyInfo.xcprivacy`, in the app and in its Lock Screen camera
- [x] Camera, microphone, location and Photos permission wording
- [x] App icon: light, dark and tinted
- [x] Signing team CF52J3SDFC, bundle id `com.latitude.cam.two`
- [x] Release build archives (Release, generic iOS): 1.0.0 (1), "Film-Prograph", encryption NO, Photography

## Needs you
- [x] Sign in to Xcode with your Apple developer account (Xcode > Settings > Accounts). Without it Xcode cannot make the App Store signing profile, so the export fails with "No Accounts"
- [x] App Store Connect record: Film-Prograph, app ID 6843756874, English (U.K.), SKU filmprograph-ios
- [x] Privacy and support pages hosted on GitHub Pages: https://badrinith.github.io/latitude-cam-ios/privacy.html and support.html; the app links to both
- [x] `AppInfo.appStoreID` set, so Rate opens the review page
- [ ] Business: accept the Paid Apps Agreement and fill in the bank and tax forms. Until it is active the app can only be free
- [ ] Apply to the App Store Small Business Program (15% commission instead of 30%)
- [ ] Version Release: choose "Manually release this version", so that the price and the new design start together
- [ ] On release day, first set US$9.99 in Pricing and Availability, then release 2.0. Set sooner, the price applies to the old design
- [ ] Add version 2.0 to the app in App Store Connect (the + beside iOS App), then paste the listing and What's New from `listing.md`
- [ ] App Privacy: check that the answers given for 1.0.0 still match `docs/app-store-privacy.md` (Data Not Collected)
- [ ] Age rating questionnaire: check it still says all None/No (4+)
- [ ] Screenshots: the store shows the old design; replace them with `screenshots/01`–`08` (1320 x 2868, the 6.9" slot; App Store Connect scales them for smaller iPhones, or use `screenshots-6.3`). For the Duo use `screenshots-duo` (inner display) once App Store Connect takes them; Apple requires them from April 2027 for apps built with the iOS 27.1 SDK or later. The scenes in them are AI-generated (`scenes/`), fed in with the debug-only `LAT2_FEED_IMAGE` and `LAT2_DEMO_PHOTOS`; the app's screens, films and controls are real
- [x] Film names are original words (Harvest, Glacier, Crimson, Slate…), none echoing a real film stock or brand; only the ISO numbers are kept
- [x] Upload 2.0 (5): done 24 December 2026, not submitted. 2.0 (4) was uploaded that day too and is not to be submitted. Any archive from before 23 December 2026 is the old design. Every upload of the same version needs a higher `CURRENT_PROJECT_VERSION`, and every update a higher `MARKETING_VERSION`, in all three targets of `Latitude2/project.yml`
- [x] Update from 1.0.0 to 2.0: photos, edits and Photos links kept (24 December 2026, in a simulator, HEIF only, with build 4)
- [x] Upload 2.0 (6): done 24 December 2026, not submitted. Adds the Mirror key over the shutter for selfies, and photos as bright as the viewfinder
- [ ] Pick build 6 (not 4: slow gallery, dark selfies; not 5: Mirror selfies is only in Settings, and photos come out darker than the viewfinder) under version 2.0, paste `review-notes.md`, then submit for review
