# Submission checklist: Film-Prograph 2.1.1 (8), an update

The flash and steady light, and Camera Control on a locked iPhone. App Store Connect takes a new version only once 2.1 is released.

- [x] Version 2.1.1, build 8, in all three targets
- [x] Texts in `listing.md`: What's New, and the flash in the description. The rest is as in 2.1
- [x] Images: as in 2.1
- [x] All tests, 31 December 2026. App: 585 run, 1 skipped (ProRes). LatitudeKit: unchanged since 2.1, not run again
- [x] Archived, 31 December 2026
- [ ] Try on a phone: the flash (done by the owner, 30 December 2026), and Camera Control on a locked iPhone: eight presses, eight photos on 31 December 2026; opening it a second time after locking again is still to try
- [x] App Privacy: still Data Not Collected (`docs/app-store-privacy.md`)
- [ ] Upload 2.1.1 (8)
- [ ] Add version 2.1.1 in App Store Connect, paste the texts, pick build 8, manual release
- [ ] Submit for review
- [ ] Release

# 2.1 (7), waiting for review on 31 December 2026

The films button, favourites, LUTs and the films as three panes of glass.

- [x] Version 2.1, build 7, in all three targets
- [x] Texts in `listing.md`: subtitle, promotional text, description, keywords, What's New. `review-notes.md` says where the LUTs come from
- [x] Images: `store-6.3/01`–`08`, `store-duo/01`–`08`, `creative/header.png`, `creative/search.jpg`. New: `03-luts`
- [x] All tests, 27 December 2026. App: 580, 1 skipped (ProRes). LatitudeKit: all
- [x] Archived, 27 December 2026
- [x] Try on a phone: a photo and a clip with a LUT, and Settings, LUTs, Add a LUT: tried by the owner, all fine, 29 December 2026
- [x] Upload 2.1 (7): done 27 December 2026, not submitted
- [x] Add version 2.1 in App Store Connect, paste the texts, replace the images, pick build 7: done 27 December 2026, manual release
- [x] App Privacy: still Data Not Collected (`docs/app-store-privacy.md`)
- [x] Submit for review (2.1 (7) submitted 30 December 2026)
- [ ] Release, and update the promotional text: until 21 January 2027 the one with the launch price

# 2.0 (6), live since 25 December 2026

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
- [x] Business: Paid Apps Agreement, bank and tax forms, all Active on 25 December 2026
- [x] Apply to the App Store Small Business Program (15% commission instead of 30%): applied 25 December 2026, waiting for Apple's email
- [x] Version Release: choose "Manually release this version", so that the price and the new design start together
- [x] Release 2.0 and set the price: 2.0 went live on 25 December 2026, free at first, and the price was set later that day. US$4.99 launch price in all 175 countries until 22 January 2027, then US$9.99 by itself
- [ ] By 22 January 2027, put the promotional text in `listing.md` back in App Store Connect. Until then it opens with "Launch price: US$4.99 until 21 January", which does not change by itself
- [x] Add version 2.0 to the app in App Store Connect (the + beside iOS App), then paste the listing and What's New from `listing.md`
- [x] App Privacy: check that the answers given for 1.0.0 still match `docs/app-store-privacy.md` (Data Not Collected)
- [x] Age rating questionnaire: still 4+
- [x] Screenshots, header and search image: `store-6.3` (iPhone), `store-duo` (iPhone Duo), `creative/header.png` and `creative/search.jpg`. The app's screens are real; the photographs in them are the owner's own (birds, coast, bay, crow) and public-domain (CC0) ones, listed in `creative/photos/credits.json`. Replaced in App Store Connect on 25 December 2026. To change one: put them over the files in `creative/photos/` (same names, 1800 x 2400, and `-wide` 2400 x 1800), run `creative/shoot.sh` for the iPhone and the Duo, then `creative/compose.py`
- [x] Film names are original words (Harvest, Glacier, Crimson, Slate…), none echoing a real film stock or brand; only the ISO numbers are kept
- [x] Upload 2.0 (5): done 24 December 2026, not submitted. 2.0 (4) was uploaded that day too and is not to be submitted. Any archive from before 23 December 2026 is the old design. Every upload of the same version needs a higher `CURRENT_PROJECT_VERSION`, and every update a higher `MARKETING_VERSION`, in all three targets of `Latitude2/project.yml`
- [x] Update from 1.0.0 to 2.0: photos, edits and Photos links kept (24 December 2026, in a simulator, HEIF only, with build 4)
- [x] Upload 2.0 (6): done 24 December 2026, not submitted. Adds the Mirror key over the shutter for selfies, and photos as bright as the viewfinder
- [x] Pick build 6 (not 4: slow gallery, dark selfies; not 5: Mirror selfies is only in Settings, and photos come out darker than the viewfinder) under version 2.0, paste `review-notes.md`, then submit for review: submitted 25 December 2026, manual release
- [x] Build 6 tried on the phone, 25 December 2026: Mirror on and off, the shutter dial, one Pro photo. All fine
