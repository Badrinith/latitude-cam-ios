# Waist Level Phase 1 — Roll & Exposure Core: Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Add the roll model, film speeds and colour balance, an exposure resolver that handles real
and simulated aperture safely, and the `CameraManager` support that applies it. All of it sits
under the existing UI, with no visible change yet.

**Architecture:**
- **Pure value types, unit-tested on the simulator:** `Roll`, `ShutterStop`, `ExposureResolver`, and
  the `ApertureCapability` protocol.
- **One adapter over `AVCaptureDevice.Format`** (`DeviceApertureCapability`).
- **One opt-in field on `RenderSettings`** (`exposureRequest`). While it is `nil`, today's exposure
  path runs untouched, so the existing UI and its 417 tests are unaffected. Phase 2's camera screen
  is the first thing that sets it.

**Tech Stack:** Swift 5.9, SwiftUI, AVFoundation (iOS 27 aperture API behind `#available`), XCTest.

**Spec:** `docs/superpowers/specs/2026-11-07-waist-level-design.md`, sections 6.1 (model), 6.9
(white balance) and 7. **Roadmap:** `docs/superpowers/plans/2026-11-07-waist-level-roadmap.md`.

## Global Constraints

- **Deployment target:** stays at `IPHONEOS_DEPLOYMENT_TARGET = 17.0`. Every iOS 27 symbol is behind
  `#available(iOS 27.0, *)`.
- **`HANDOVER.md` architectural constraint 1:** `CameraManager` publishes only `status`. Frequently
  changing values go on their own small `ObservableObject`.
- **Never call `setExposureModeCustom(...)` with a combination the active format hasn't approved**
  via `supportsExposureModeCustom(lensAperture:duration:iso:)`. The setter throws
  `NSInvalidArgumentException`.
- **A simulated (SIM) aperture never reaches the device** and never changes exposure.
- **Nothing is clamped silently.** An out-of-range request is rejected, not adjusted.
- **The project lists sources by hand.** Every new `.swift` file needs four entries in
  `LatitudeCam.xcodeproj/project.pbxproj`:
  - a `PBXBuildFile`
  - a `PBXFileReference`
  - the id in the group's `children`
  - the id in the target's Sources `files`

  Use the next free `A0xx`/`B0xx` ids (`grep -o 'A0[0-9][0-9]' project.pbxproj | sort -u`). App
  sources go in the `Sources` group, tests in `Tests` / `LatitudeCamTests`.
- **Tests that touch `UserDefaults`** use a private suite (`UserDefaults(suiteName:)`) that is
  cleared in `setUp`.
- **Running tests**, from `LatitudeCam/`, with the iPhone Duo simulator booted:

  ```bash
  xcodebuild test -scheme LatitudeCam -destination "id=9A7E1FBC-82AC-44B1-A123-160B209203FD" -derivedDataPath build -only-testing:LatitudeCamTests/<Suite> > build/test.log 2>&1; tail -25 build/test.log
  ```

  Drop `-only-testing` to run the whole suite. Redirect to a file rather than piping through `grep`.

## Review Focus

These are the inputs the spec implies but no feature test exercises. Each line is pinned by a named
test in the task that owns it.

1. **The app is killed between firing and saving.** On relaunch the roll must show the frame as
   shot and uncocked. A film frame is exposed the moment the shutter fires.
   → Task 3, `testFireIsPersistedImmediately`
2. **Corrupt or old-format roll data in UserDefaults.** It must load as "no roll" and open the
   Shelf, never crash. → Task 3, `testCorruptStoredRollLoadsAsNoRoll`
3. **The active format changes under a chosen aperture stop** (a RAW reconfigure, or a lens
   change). An aperture index that is now out of range must resolve to "no request", never crash.
   → Task 4, `testOutOfRangeApertureIndexResolvesToNil`
4. **A push/pull choice the sensor can't reach** (Ledger +2 = ISO 2000 on a 1600-max format). It
   must be unavailable, not quietly clamped. → Task 3, `testPushBeyondSensorIsUnavailable`
5. **Rapid repeated taps:** firing twice, or winding twice. The second action must do nothing and
   change nothing. → Task 2, `testSecondFireWithoutWindIsRefused` and
   `testWindWhenCockedIsRefused`

---

### Task 1: Film speeds and colour balance

**Files:**
- Create: `LatitudeCam/Sources/FilmStock.swift`
- Test: `LatitudeCam/Tests/FilmStockTests.swift`

**Interfaces:**
- Consumes: `FilmPreset` (`Sources/UI/Theme.swift`), using its `id` and `FilmPreset.all`.
- Produces:
  - `enum ColourBalance: Equatable { case daylight, tungsten; var renderKelvin: Double }`
  - `extension FilmPreset { var boxISO: Int; var balance: ColourBalance }`

- [ ] **Step 1: Write the failing tests** in `FilmStockTests`:

```swift
func testEveryStockHasTheSpecSpeed() {
    let expected = ["neutral": 200, "vermilion": 100, "meridian": 200, "porcelain": 160,
                    "amber": 200, "harbour": 400, "ledger": 500, "mono": 400,
                    "ash": 100, "slate": 200, "rust": 400]
    XCTAssertEqual(FilmPreset.all.count, expected.count)
    for p in FilmPreset.all { XCTAssertEqual(p.boxISO, expected[p.id], p.id) }
}
func testOnlyLedgerIsTungsten() {
    for p in FilmPreset.all { XCTAssertEqual(p.balance, p.id == "ledger" ? .tungsten : .daylight, p.id) }
}
/// render() maps inputNeutral → inputTargetNeutral 6500. Daylight must be the identity.
func testDaylightRendersNeutralAndTungstenCools() {
    XCTAssertEqual(ColourBalance.daylight.renderKelvin, 6500)
    XCTAssertEqual(ColourBalance.tungsten.renderKelvin, 3200)
}
```

- [ ] **Step 2: Run them** (`-only-testing:LatitudeCamTests/FilmStockTests`). Expected: build fails, `boxISO` is undefined.
- [ ] **Step 3: Implement `FilmStock.swift`.**
  - Use a `switch id` with the values from the test.
  - Any unknown id gets 200 and daylight.
  - Add the file to the project, and the test file to the test target.
- [ ] **Step 4: Run them.** Expected: 3 tests pass.
- [ ] **Step 5: Commit.**

```bash
git add LatitudeCam/Sources/FilmStock.swift LatitudeCam/Tests/FilmStockTests.swift LatitudeCam/LatitudeCam.xcodeproj/project.pbxproj
git commit -m "Film stocks carry a box speed and a colour balance"
```

---

### Task 2: The roll

**Files:**
- Create: `LatitudeCam/Sources/Roll.swift`
- Test: `LatitudeCam/Tests/RollTests.swift`

**Interfaces:**
- Consumes: `FilmPreset.boxISO` (Task 1).
- Produces:

```swift
struct Roll: Codable, Equatable, Identifiable {
    let id: UUID; let stockID: String; let length: Int; let push: Int
    let startedAt: Date
    private(set) var shot: Int          // frames exposed
    private(set) var cocked: Bool       // true = the next frame is wound on and ready
    private(set) var assetIDs: [String] // Photos local identifiers, in shot order
    static let lengths = [12, 24, 36]; static let defaultLength = 12
    static let pushes = [-1, 0, 1, 2]
    init?(stock: FilmPreset, length: Int = Roll.defaultLength, push: Int = 0, now: Date = Date())
    var stock: FilmPreset { get }       // falls back to FilmPreset.all[0] for an unknown id
    static func iso(box: Int, push: Int) -> Int   // Int((Double(box) * pow(2, Double(push))).rounded())
    var iso: Int { get }                // Roll.iso(box: stock.boxISO, push: push)
    var isFinished: Bool { get }        // shot >= length
    var nextFrame: Int { get }          // min(shot + 1, length): the number in the counter window
    mutating func fire() -> Bool        // only if cocked && !isFinished: shot += 1, cocked = false
    mutating func wind() -> Bool        // only if !cocked && !isFinished: cocked = true
    mutating func record(assetID: String)
}
```

- [ ] **Step 1: Write the failing tests** in `RollTests`. `harbour` means
  `FilmPreset.all.first { $0.id == "harbour" }!`.
  - `testNewRollIsReadyOnFrameOne`: `shot == 0`, `cocked`, `nextFrame == 1`, `length == 12`, `iso == 400`.
  - `testFireExposesAndUncocks`: `fire()` returns true, then `shot == 1`, `!cocked`, `nextFrame == 2`.
  - `testSecondFireWithoutWindIsRefused`: the second `fire()` returns false, and `shot` stays 1.
  - `testWindWhenCockedIsRefused`: on a new roll, `wind()` returns false.
  - `testWindRecocks`: `fire()` then `wind()`. Both return true, and `cocked` is true.
  - `testCrankGoesSlackAfterLastFrame`: on a 12-frame roll, fire and wind 11 times, then fire once
    more. Expect `isFinished`, `wind() == false`, `fire() == false`, `nextFrame == 12`.
  - `testPushChangesISO`: Harbour push +1 gives 800, push −1 gives 200, push +2 gives 1600.
    Porcelain push 0 gives 160.
  - `testInvalidLengthOrPushIsRejected`: `Roll(stock: harbour, length: 20) == nil` and
    `Roll(stock: harbour, push: 3) == nil`.
  - `testCodableRoundTrip`: after fire, wind and `record(assetID: "A")`, encode and decode with
    `JSONEncoder`/`JSONDecoder`. The result is equal to the original.
- [ ] **Step 2: Run them** (`RollTests`). Expected: build fails, `Roll` is undefined.
- [ ] **Step 3: Implement `Roll.swift`** to the interface above, and add it to the project.
- [ ] **Step 4: Run them.** Expected: 9 pass.
- [ ] **Step 5: Commit.** `git commit -m "A roll: one stock, fixed length, fire and wind"`

---

### Task 3: Roll persistence and availability

**Files:**
- Create: `LatitudeCam/Sources/RollStore.swift`
- Modify: `LatitudeCam/Sources/UI/Theme.swift`. Add two `Pref` keys (the enum is at line 202).
- Test: `LatitudeCam/Tests/RollStoreTests.swift`

**Interfaces:**
- Consumes: `Roll` (Task 2).
- Produces:

```swift
// Pref
static let currentRoll = "roll.current"
static let rollHistory = "roll.history"

final class RollStore: ObservableObject {
    init(defaults: UserDefaults = .standard)
    @Published private(set) var current: Roll?
    @Published private(set) var history: [Roll]     // newest first
    func load(_ roll: Roll) -> Bool                 // false if a roll is already loaded
    func update(_ change: (inout Roll) -> Void)     // no-op without a roll; persists immediately
    func rewind()                                   // moves current to history[0] if shot > 0, else discards it
    static func isAvailable(stock: FilmPreset, push: Int, isoRange: ClosedRange<Float>) -> Bool
}
```

- [ ] **Step 1: Write the failing tests** in `RollStoreTests`. The suite is
  `UserDefaults(suiteName: "RollStoreTests")!`, with `removePersistentDomain` called in `setUp`.
  - `testLoadedRollSurvivesANewStore`: load a Harbour roll. A second `RollStore(defaults:)` has an
    equal `current`.
  - `testFireIsPersistedImmediately`: `update { _ = $0.fire() }`, then a new store has `shot == 1`
    and `!cocked`.
  - `testCannotLoadOverALoadedRoll`: a second `load` returns false, and `current` is unchanged.
  - `testRewindKeepsAShotRoll`: after one fire, `rewind()` leaves `current == nil` and
    `history.first?.shot == 1`.
  - `testRewindDiscardsAnUnshotRoll`: `rewind()` on a fresh roll leaves `current == nil` and
    `history` empty.
  - `testCorruptStoredRollLoadsAsNoRoll`: set `Data("garbage".utf8)` for `Pref.currentRoll`. A new
    store has `current == nil` and doesn't crash.
  - `testPushBeyondSensorIsUnavailable`:
    - `isAvailable(ledger, push: 2, isoRange: 50...1600) == false` (ISO 2000)
    - `isAvailable(harbour, push: 2, isoRange: 50...3200) == true`
    - `isAvailable(ash, push: -1, isoRange: 50...3200) == true` (the range is inclusive at 50)
- [ ] **Step 2: Run them** (`RollStoreTests`). Expected: build fails.
- [ ] **Step 3: Implement `RollStore.swift`.**
  - Use JSON in `UserDefaults`.
  - A decode failure means nil (no roll), or empty (no history).
  - `isAvailable` builds the roll's ISO the same way `Roll.iso` does. Reuse it through a static
    helper `Roll.iso(box:push:)`, so there is one formula.
- [ ] **Step 4: Run them.** Expected: 7 pass. Then run the whole suite and check that nothing else
  regressed.
- [ ] **Step 5: Commit.** `git commit -m "Rolls persist across launches; push limited to what the sensor reaches"`

---

### Task 4: The exposure resolver

**Files:**
- Create: `LatitudeCam/Sources/ExposureResolver.swift`
- Test: `LatitudeCam/Tests/ExposureResolverTests.swift`, with a `FakeAperture: ApertureCapability`
  in the same file.

**Interfaces:**
- Consumes: nothing from earlier tasks (it takes `iso: Int` from the roll).
- Produces:

```swift
enum ShutterStop: Equatable {
    case auto
    case speed(denominator: Int)                 // 1 = 1s
    static let ladder: [ShutterStop]             // [.auto] + [1,2,4,8,15,30,60,125,250,500,1000] as .speed
    var duration: CMTime? { get }                // nil for .auto
    var label: String { get }                    // "A", "1s", "1/250"
}
protocol ApertureCapability {
    var isVariable: Bool { get }
    var recommendedStops: [Float] { get }        // empty when fixed
    /// aperture nil = leave the iris where it is; duration nil = auto (aperture priority)
    func supports(aperture: Float?, duration: CMTime?, iso: Float) -> Bool
}
enum ApertureWheel: Equatable {
    case real(stops: [Float])
    case simulated(stops: [Double])
    static let simulatedStops: [Double] = [2, 2.8, 4, 5.6, 8, 11, 16]
    var count: Int { get }
    var isSimulated: Bool { get }
}
struct ExposureRequest: Equatable {
    var lensAperture: Float?                     // nil = don't touch the iris
    var duration: CMTime?                        // nil = auto
    var iso: Float
}
enum ExposureResolver {
    static func wheel(for capability: ApertureCapability) -> ApertureWheel
    /// nil when the index is out of range or the capability rejects the combination
    static func request(shutter: ShutterStop, apertureIndex: Int, iso: Int,
                        capability: ApertureCapability) -> ExposureRequest?
    static func landableApertureIndices(shutter: ShutterStop, iso: Int,
                                        capability: ApertureCapability) -> [Int]
    static func landableShutterStops(apertureIndex: Int, iso: Int,
                                     capability: ApertureCapability) -> [ShutterStop]
}
```

- [ ] **Step 1: Write the failing tests.**

  The two test capabilities:
  - **`FakeAperture(variable: true)`** has stops `[1.48, 1.8, 2.8, 4.0]`. It rejects
    `aperture == 1.48 && duration == 1s`, and any ISO outside `50...3200`.
  - **`FakeAperture(variable: false)`** has no stops. It accepts only `aperture == nil` with ISO in
    range.

  The tests:
  - `testLadderStartsWithAuto`: `ShutterStop.ladder.count == 12`, `ladder.first == .auto`, and the
    labels of `.speed(250)` and `.speed(1)` are `"1/250"` and `"1s"`.
  - `testVariableCapabilityGivesARealWheel`: `wheel == .real(stops: [1.48, 1.8, 2.8, 4.0])`.
  - `testFixedCapabilityGivesTheSimulatedWheel`: `wheel == .simulated(stops: ApertureWheel.simulatedStops)`
    and `isSimulated` is true.
  - `testAperturePriorityRequest`: `request(shutter: .auto, apertureIndex: 2, iso: 400, real)` gives
    `ExposureRequest(lensAperture: 2.8, duration: nil, iso: 400)`.
  - `testSimulatedApertureNeverReachesTheDevice`: with a fixed capability, any index gives
    `lensAperture == nil`.
  - `testRejectedCombinationResolvesToNil`: `.speed(1)` at index 0 gives nil.
  - `testOutOfRangeApertureIndexResolvesToNil`: indices −1 and 4 give nil with the real
    capability, and 7 gives nil with the simulated one.
  - `testWheelSkipsRejectedStops`: `landableApertureIndices(.speed(1), 400, real) == [1, 2, 3]`.
  - `testISOOutsideTheSensorIsRejectedNotClamped`: `request(.auto, 2, iso: 6400, real) == nil`.
- [ ] **Step 2: Run them.** Expected: build fails.
- [ ] **Step 3: Implement `ExposureResolver.swift`.**
  - `request` builds the candidate, then returns it only if
    `capability.supports(aperture:duration:iso:)` is true.
  - The simulated wheel always passes `aperture: nil`.
- [ ] **Step 4: Run them.** Expected: 9 pass.
- [ ] **Step 5: Commit.** `git commit -m "Exposure resolver: real or simulated aperture, validated before the camera sees it"`

---

### Task 5: The device capability adapter

**Files:**
- Create: `LatitudeCam/Sources/DeviceApertureCapability.swift`
- Test: `LatitudeCam/Tests/DeviceApertureCapabilityTests.swift`

**Interfaces:**
- Consumes: `ApertureCapability` (Task 4).
- Produces:

```swift
struct DeviceApertureCapability: ApertureCapability {
    init(format: AVCaptureDevice.Format)
    // iOS 27+: isVariable = minLensAperture < maxLensAperture && !stops.isEmpty
    //          recommendedStops from the format; supports() calls
    //          format.supportsExposureModeCustom(lensAperture: aperture ?? AVCaptureDevice.currentLensAperture,
    //                                            duration: duration ?? AVCaptureDevice.autoExposureDuration, iso:)
    // below 27: isVariable = false, and supports() = Self.supportsFixed(...)
    static func supportsFixed(aperture: Float?, duration: CMTime?, iso: Float,
                              isoRange: ClosedRange<Float>,
                              durationRange: ClosedRange<Double>) -> Bool
}
```

- **The Swift spelling of `recommendedLensApertureStops`.** It is `NS_REFINED_FOR_SWIFT`. Check
  how the iOS 27.2 SDK's Swift overlay spells it:

  ```bash
  grep -rn "recommendedLensApertureStops" /Applications/Xcode.app/Contents/Developer/Platforms/iPhoneOS.platform/Developer/SDKs/iPhoneOS.sdk/System/Library/Frameworks/AVFoundation.framework/Modules
  ```

  Use whatever it declares.
- **Before iOS 27 there is no ISO-priority auto.** So `supportsFixed` returns false for
  `duration == nil`. Phase 2 falls back to continuous auto exposure there, and labels it.

- [ ] **Step 1: Write the failing tests.** Only the pure `supportsFixed` path. `Format` can't be
  constructed in tests.
  - `testFixedRejectsAnyAperture`: `aperture: 2.8` gives false.
  - `testFixedAcceptsInRangeManual`: `aperture: nil, duration: 1/125, iso: 400`, with `50...3200`
    and `0.0001...1.0`, gives true.
  - `testFixedRejectsOutOfRangeISOAndDuration`: ISO 6400 gives false, and duration 2s gives false.
  - `testFixedRejectsAutoDurationBelowiOS27`: `duration: nil` gives false.
- [ ] **Step 2: Run them.** Expected: build fails.
- [ ] **Step 3: Implement the adapter.** `init(format:)` reads `minISO`/`maxISO` and
  `minExposureDuration`/`maxExposureDuration` (as seconds) for the fixed path.
- [ ] **Step 4: Run them.** Expected: 4 pass.
- [ ] **Step 5: Commit.** `git commit -m "Adapter from AVCaptureDevice.Format to ApertureCapability"`

---

### Task 6: `CameraManager` applies the request; white balance locked to daylight; meter readout

**Files:**
- Create: `LatitudeCam/Sources/ExposureReadout.swift`
- Modify: `LatitudeCam/Sources/CameraManager.swift`:
  - `RenderSettings` (lines 36–75)
  - `applyDeviceExposure` (line 886)
  - a new `applyDeviceWhiteBalance`
  - the device-configuration call site that currently calls `applyDeviceExposure`
- Test: `LatitudeCam/Tests/ExposureCoreWiringTests.swift`

**Interfaces:**
- Consumes: `ExposureRequest`, `DeviceApertureCapability` (Tasks 4–5).
- Produces:

```swift
// RenderSettings
public var exposureRequest: ExposureRequest? = nil   // nil = today's behaviour, unchanged
public var lockDaylightWhiteBalance = false

// ExposureReadout.swift: a leaf ObservableObject, like FrameBuffer
final class ExposureReadout: ObservableObject {
    @Published private(set) var meterStops: Double = 0   // MatchMeter.needle(device.exposureTargetOffset)
    @Published private(set) var lensAperture: Float = 0  // device.lensAperture: where the iris actually is
}
enum MatchMeter {
    /// rounded to 1/3 stop, clamped to ±3
    static func needle(targetOffset: Float) -> Double
}
// CameraManager
public let readout: ExposureReadout                  // updated at most 5×/s on the main queue
static let daylightKelvin: Float = 5500
static func clampedGains(_ g: AVCaptureDevice.WhiteBalanceGains, max: Float) -> AVCaptureDevice.WhiteBalanceGains
```

**Behaviour:**
- **`applyDeviceExposure` with a request.** When `s.exposureRequest` is set, it takes a new branch,
  and the `LOCK`/auto/manual branches are untouched.
  1. Lock the device.
  2. Re-check `DeviceApertureCapability(format: device.activeFormat).supports(...)`. The format may
     have changed since the request was built. If it fails, leave the device as it is and return.
  3. On iOS 27+, call `setExposureModeCustom(lensAperture: r.lensAperture ?? AVCaptureDevice.currentLensAperture, duration: r.duration ?? AVCaptureDevice.autoExposureDuration, iso: r.iso, completionHandler: nil)`.
  4. Below 27, `r.duration == nil` falls back to `.continuousAutoExposure`, and a manual duration
     uses `setExposureModeCustom(duration:iso:)`.
  5. Set `usingDeviceExposure` as today.
- **`applyDeviceWhiteBalance`.** When `s.lockDaylightWhiteBalance` is set, use
  `setWhiteBalanceModeLocked(with: clampedGains(device.deviceWhiteBalanceGains(for: .init(temperature: 5500, tint: 0)), max: device.maxWhiteBalanceGain))`,
  if `.locked` is supported. Otherwise leave the white balance mode as it is.
- **The readout.** Key-value observe `exposureTargetOffset` and `lensAperture` on the active video
  device, throttled to 5 Hz, and publish on main. Re-attach the observers when the device changes,
  for example on a lens flip.

- [ ] **Step 1: Write the failing tests.**
  - `testDefaultsLeaveTodaysPathAlone`: `RenderSettings().exposureRequest == nil` and
    `lockDaylightWhiteBalance == false`.
  - `testNeedleRoundsToThirdsAndClamps`:
    - `needle(0.16)` ≈ 0.0 (to 1e-9)
    - `needle(0.2)` ≈ 1/3
    - `needle(-5)` ≈ −3
    - `needle(.nan)` == 0
  - `testGainsClampedIntoDeviceRange`: `(0.5, 2, 9)` with max 4 gives `(1, 2, 4)`.
  - `testReadoutIsNotCameraManagersOwnPublisher`: `CameraManager` exposes `readout`, and
    `readout !== frames`. This pins constraint 1 by construction.
- [ ] **Step 2: Run them.** Expected: build fails.
- [ ] **Step 3: Implement the readout, the two pure helpers, the `RenderSettings` fields, and both
  device branches** as described above.
- [ ] **Step 4: Run these tests, then the whole suite.** Expected: 4 new tests pass, and all
  existing tests still pass, because nothing sets `exposureRequest` yet.
- [ ] **Step 5: Build for device and smoke-test on the owner's Duo** (`HANDOVER.md` Quick Start,
  device section). The current viewfinder must behave as before: live feed, exposure and capture.
- [ ] **Step 6: Commit.** `git commit -m "CameraManager applies validated exposure requests and can lock daylight WB"`

---

## Done for Phase 1

- [ ] The whole suite is green on the iPhone Duo simulator.
- [ ] The existing app runs unchanged on the owner's Duo.
- [ ] `HANDOVER.md` gains a short "Waist Level phase 1" note listing:
  - the new types
  - the `exposureRequest` opt-in
  - the real-aperture path, marked **unverified on hardware** (no iPhone 18 Pro available)
