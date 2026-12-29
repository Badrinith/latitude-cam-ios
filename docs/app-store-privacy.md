# App Store Connect: App Privacy answers for Film-Prograph

These answers come from the code at the time of writing (27 December 2026). Check them again before each submission if the app gains networking, an SDK or a new permission.

## Privacy Policy URL and Support URL

https://badrinith.github.io/latitude-cam-ios/privacy.html and https://badrinith.github.io/latitude-cam-ios/support.html (hosted from `docs/`; the app links to both).

## Data collection

**Do you or your third-party partners collect data from this app?** No.

Choose **Data Not Collected**. The App Store page then shows "Data Not Collected".

Why that is true:

| Question area | Finding in the code |
|---|---|
| Networking | No `URLSession`, sockets or web views. The app never contacts a server. |
| Third-party SDKs | None. The only package is the app's own `LatitudeKit`. |
| Analytics, crash reporting, ads | None. `os.Logger` writes to the device's own log only. |
| Tracking / IDFA | No AdSupport or App Tracking Transparency, no `identifierForVendor`. |
| Contact info, identifiers, accounts | No account or sign-in; nothing about the user is asked for or stored. |
| Location | Off until the user turns on Add location to photos. Core Location (when in use) then gives the place, which is written into the user's own photo and the frame's record on the device. Nothing is sent, so it is not "collected". |
| Photos | Photographs are written to the user's Photos library (album "Film-Prograph") and read back only by their own identifiers. Nothing is sent off the device, so this is not "collection" in Apple's sense. |
| Camera and microphone | Used on device only. Video and its sound are written to a file on the device and moved to Photos. Nothing is sent to us. |
| User content | Negatives, rolls, recipes, LUT files the user adds and settings live in the app's own container (Application Support/Negatives, Caches, UserDefaults) and never leave the device unless the user shares a file through the iOS share sheet. |
| Purchases | None in code. StoreKit is used only to ask for a rating. |

Apple's definition: data is "collected" only when it is sent off the device in a way that you or your partners can reach it for longer than it takes to serve the request. Files the user sends through the share sheet go where the user chooses, not to you.

### Notes

- **Support email.** Email support opens the user's own mail app. Messages users send you are outside the app and voluntary. If you ever add an in-app form that sends to a server, revisit this and declare Contact Info and User Content under "App Functionality".
- **Apple's crash reports and analytics.** Data Apple collects and shares with you (when users opt in to share with developers) doesn't need to be declared by you.

## Tracking

**Do you or your third-party partners use data for tracking?** No. No App Tracking Transparency prompt is needed.

## Age rating hints (not part of App Privacy, asked nearby)

No user-generated content shared with others, no web access, no messaging, no ads.

## Privacy manifest (separate from the questionnaire)

`Latitude2/App/PrivacyInfo.xcprivacy`, in the app and in its Lock Screen camera, declares no tracking, no collected data, and these required-reason APIs:

| API category | Where | Suggested reason |
|---|---|---|
| `NSPrivacyAccessedAPICategoryUserDefaults` | `Library/Preferences.swift` | `CA92.1` (the app's own settings) |
| `NSPrivacyAccessedAPICategoryDiskSpace` | `Latitude2App.swift` (`volumeAvailableCapacityForImportantUsage`) | `E174.1` (check there is space before writing a photo) |
| `NSPrivacyAccessedAPICategorySystemBootTime` | `Controls/ControlHaptics.swift` (`systemUptime`) | `35F9.1` (time between events in the app) |
| `NSPrivacyAccessedAPICategoryFileTimestamp` | `LatitudeKit/NegativeStore.swift` (`attributesOfItem`, which Apple lists even though only the size is read) | `C617.1` (files inside the app's own container) |
