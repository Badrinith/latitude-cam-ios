# Submission checklist: Film-Prograph 1.0.0 (3)

## Done in the code
- [x] Version 1.0.0, build 1 (`MARKETING_VERSION`, `CURRENT_PROJECT_VERSION` in `Latitude2/project.yml`)
- [x] iPhone only: `TARGETED_DEVICE_FAMILY` 1 on the app target (XcodeGen's app default 1,2 overrode the project base, so builds 1 and 2 also listed iPad); Mac and Vision Pro "Designed for iPhone" off in the build and in Pricing and Availability
- [x] Home-screen name "Film-Prograph"; category Photography
- [x] `ITSAppUsesNonExemptEncryption` = NO (no export compliance question on upload)
- [x] Privacy manifest `Latitude2/App/PrivacyInfo.xcprivacy`
- [x] Camera and Photos permission wording
- [x] App icon: light, dark and tinted
- [x] Signing team CF52J3SDFC, bundle id `com.latitude.cam.two`
- [x] Release build archives (Release, generic iOS): 1.0.0 (1), "Film-Prograph", encryption NO, Photography

- [x] Release archive of main is in Xcode Organizer as "Latitude2 1.0.0 (1)" (2026-12-06)

## Needs you
- [ ] Sign in to Xcode with your Apple developer account (Xcode > Settings > Accounts). Without it Xcode cannot make the App Store signing profile, so the export fails with "No Accounts"
- [x] App Store Connect record: Film-Prograph, app ID 6843756874, English (U.K.), SKU filmprograph-ios
- [x] Privacy and support pages hosted on GitHub Pages: https://badrinith.github.io/latitude-cam-ios/privacy.html and support.html; the app links to both
- [x] `AppInfo.appStoreID` set, so Rate opens the review page
- [ ] Paste the listing from `listing.md`
- [ ] App Privacy: answers in `docs/app-store-privacy.md` (Data Not Collected)
- [ ] Age rating questionnaire: all None/No (4+)
- [ ] Screenshots: upload `screenshots/01`–`08` (1320 x 2868, the 6.9" slot; App Store Connect scales them for smaller iPhones). The viewfinder shots use AI-generated scenes (`scenes/`), fed in with the debug-only `LAT2_FEED_IMAGE`; the app's UI, films and controls in them are real
- [x] Film names are original words (Harvest, Glacier, Crimson, Slate…), none echoing a real film stock or brand; only the ISO numbers are kept
- [ ] Validate the archive in Xcode Organizer (needs the App Store Connect record first)
- [ ] Upload the build (Xcode Organizer > Distribute App > App Store Connect), then submit for review with `review-notes.md`

## Known issue
- `EditorRendererTests.testThumbnailsAreNilWhenAnotherFrameOpensFirst` depends on timing; it can fail on the open Duo simulator. It is a test problem, not an app problem.
