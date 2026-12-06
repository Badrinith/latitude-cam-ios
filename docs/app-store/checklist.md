# Submission checklist: Film-Prograph 1.0.0 (1)

## Done in the code
- [x] Version 1.0.0, build 1 (`MARKETING_VERSION`, `CURRENT_PROJECT_VERSION` in `Latitude2/project.yml`)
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
- [ ] App Store Connect: create the app record for `com.latitude.cam.two` (name, primary language, SKU)
- [ ] Host `docs/privacy.html` and `docs/support.html`, enter both URLs in App Store Connect, and set `AppInfo.privacyURL` / `supportURL`
- [ ] After the record exists: set `AppInfo.appStoreID` so "Rate Film-Prograph" opens the review page (a later build)
- [ ] Paste the listing from `listing.md`
- [ ] App Privacy: answers in `docs/app-store-privacy.md` (Data Not Collected)
- [ ] Age rating questionnaire: all None/No (4+)
- [ ] Screenshots: upload `screenshots/01`–`08` (1320 x 2868, the 6.9" slot; App Store Connect scales them for smaller iPhones). The viewfinder shots use AI-generated scenes (`scenes/`), fed in with the debug-only `LAT2_FEED_IMAGE`; the app's UI, films and controls in them are real
- [ ] Decide on the film name "Koda 64": it echoes Kodachrome, a Kodak trademark, and App Review can reject on that; the other names are generic words
- [ ] Validate the archive in Xcode Organizer (needs the App Store Connect record first)
- [ ] Upload the build (Xcode Organizer > Distribute App > App Store Connect), then submit for review with `review-notes.md`

## Known issue
- `EditorRendererTests.testThumbnailsAreNilWhenAnotherFrameOpensFirst` depends on timing; it can fail on the open Duo simulator. It is a test problem, not an app problem.
