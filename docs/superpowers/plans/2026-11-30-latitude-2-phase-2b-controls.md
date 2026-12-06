# Latitude 2, Phase 2B: The Controls — Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** The dial, the five keys and the lens release work on the owner's Duo and look and feel like a finished instrument: turning the dial sets shutter, ISO, aperture, focus or white balance on the real camera, every refusal is shown honestly, and the controls have the depth, light and touch of the mockup.

**Architecture:** Everything that decides *what happens* is pure code in the `LatitudeKit` package, tested on the Mac: the value ladders, the dial's behaviour (drag, detents, flick, walls, which key is lit), the exposure plan (which mode the camera is asked for and which keys are marked AUTO, HELD or FIXED), and the dial face's geometry. The app holds three thin layers: a camera-control interface on the feed (real camera and synthetic), a main-actor model that joins the pure dial to the camera and to haptics, and the SwiftUI drawing. All haptics come from events the pure model emits.

**Tech Stack:** Swift 6.4 in Swift 6 language mode, SwiftUI (Canvas, iOS 26 `glassEffect`), AVFoundation, CoreHaptics, CoreMotion, Metal, XCTest. No third-party packages.

**Spec:** `docs/superpowers/specs/2026-11-29-latitude-2-design.md` — §2, §4, §5, §12.1 to §12.3, §14, §17. Mockup: `design/latitude-2-depth.html` (CSS lines 8 to 63, `dial()` lines 261 to 274, drag and flick lines 310 to 331).

## Global Constraints

- Branch `latitude-2/phase-2b`, cut from `latitude-2/phase-2a`. Same workspace rules, test commands, commit style and personal-photo rule as plan 2A (`.superpowers/sdd/…phase-2a…/constraints.md` is copied forward).
- Package tasks work only under `Packages/LatitudeKit`; app tasks only under `Latitude2/`. Never touch `LatitudeCam/`, `project.yml` (except Task 5, which may add a usage string if CoreMotion needs one), `design/ten-decks.html`, `.serena/`.
- **Honest readouts (spec §2):** a key never shows a value the camera is not using. When the camera refuses a setting, the key shows what the camera is doing and a mark: `AUTO` (the camera chooses), `HELD` (frozen at its last automatic value because this camera cannot leave it automatic in this mode), `FIXED` (this lens cannot change it).
- **No overlaps, 44 pt targets, nothing tappable in the bottom 34 pt or under a cut-out** (spec §4). Positions come from `CameraLayout`; this plan does not move controls.
- **Colour (spec §14):** amber `#FFB057` to `#FF8F2B` for the lit key, the index and the selected value; the meter's zone colours; red `#E23E30` only for the lens's refused state. Everything else is white, black and greys.
- **Glass (spec §14):** every control surface is the system Liquid Glass (`glassEffect`), never a hand-made blur. Highlights, rims, gradients and inner shadows are drawn *over* the system glass.
- **Type (spec §14):** system font; the monospaced face for every reading and label on the controls (the spec wins over the mockup's proportional numerals).
- **Accessibility (spec §14):** Reduce Motion: no tilt, no flick, no springs. Reduce Transparency: solid dark plates (`#15171C`) instead of glass, no glare overlays. Increase Contrast: 1 pt white rims at full opacity, no soft shadows. VoiceOver: every key and the lens have a name and a value; the dial is an adjustable control whose increment and decrement move one stop.
- **The viewfinder stays at 30 frames a second**, so the slowest shutter in this plan is 1/30. Longer exposures arrive with capture in plan 2C.
- Never amend or rebase. One commit per task. No attribution lines. Never push.

## Decisions this plan makes (builder's calls; the owner may overrule)

| Question the spec leaves open | Decision |
|---|---|
| Shutter ladder | Third stops from 1/8000 to 1/30, clipped to what the camera's format allows, with AUTO as the stop past the slow end. A new ladder: the current app's full-stop `ShutterStop` is not reused. |
| ISO ladder | Third stops (32, 40, 50, 64 … 6400), clipped to the format's range, AUTO past the low end. |
| Aperture | A real ladder only on a lens with a variable iris (`DeviceApertureCapability.isVariable`), AUTO past the wide end. On a fixed lens the key shows the lens's f-number with `FIXED` and the dial does not turn. No simulated aperture. |
| Focus | Twenty even steps of lens position from nearest to farthest, marked NEAR at one end and FAR at the other, with AF as the last stop past FAR (spec: "the last stop is autofocus"). No distances in metres: the phone does not report calibrated ones, and guessed numbers would not be honest. |
| White balance | 2800 K to 8400 K in 100 K steps, clipped to what the camera's gains allow, AUTO past the warm end. Tint and the grey-card reading wait for plan 2C (the grey card uses the lens hold, which belongs with capture). |
| What "auto" looks like on the dial | Every ladder has one extra stop at one end, labelled A (AF for focus). Landing on it gives the two-pulse haptic. The key then shows the camera's live value and `AUTO`. |
| The exposure figure ("0.0") | The camera's own meter offset in stops (`exposureTargetOffset`), to one decimal, in every mode. Under it: "on the meter" within ±0.05, else "stops over" or "stops under". |
| Pressing the lens before capture exists | Rest a finger: exposure and focus lock, with a bump. Lift: the shutter snap, a black flash of the frame, and the status pill reads "NOT SAVED · CAPTURE COMES NEXT" for two seconds. Nothing is saved until plan 2C. |
| Camera Control button | One system picker whose title and stops follow the lit key; sliding it turns the dial with the same ticks. Its press does what lifting from the lens does. |
| Reusing the current app's haptics | Not by file: `MechanismHaptics` depends on settings and types the new app does not have. A new small engine in the new app uses the same pattern values. |
| Lens choice and zoom | Not in this plan. No design exists for a lens selector; it needs a short design round with the owner first. |

## Review Focus

1. **The camera refuses a setting** (the Duo's main camera refuses any locked ISO). The key shows the live value and `AUTO`; nothing crashes; the dial for that key stops at its AUTO stop. (Tasks 3, 5, 6)
2. **A setting is asked for while the last is still being applied**, or the dial is flicked through thirty stops. The camera gets the latest value, not a queue of thirty; the picture does not stutter. (Tasks 5, 6)
3. **The phone is turned or unfolded while a finger is on the dial.** The drag ends cleanly; the value stays where it was; no jump. (Tasks 2, 7)
4. **VoiceOver and Reduce Motion users** can set every value: swipe up and down on the dial moves one stop with no flick and no spring. (Task 7)
5. **The camera is interrupted or restarted** while values are manual. When it returns, the same values are applied again and the keys agree with the camera. (Tasks 5, 6)

---

### Task 0: Before starting

- [ ] **Step 1:** `git status --short` shows only `?? .serena/` and `?? design/ten-decks.html`.
- [ ] **Step 2:** `git switch -c latitude-2/phase-2b` from `latitude-2/phase-2a`.

---

### Task 1: The ladders

**Files:**
- Create: `Packages/LatitudeKit/Sources/LatitudeKit/Controls/Ladder.swift`
- Test: `Packages/LatitudeKit/Tests/LatitudeKitTests/LadderTests.swift`

**Interfaces:**
- Produces:
  ```swift
  public enum ControlKey: Int, Sendable, CaseIterable, Codable { case shutter, iso, aperture, focus, whiteBalance }   // the order of CameraLayout.keys

  /// One stop on a ladder: what it is called on the dial, and the number the camera is given (nil for the automatic stop).
  public struct Stop: Sendable, Equatable { public let label: String; public let value: Double?; public let isWhole: Bool }

  /// The stops one key can be set to, in dial order. Exactly one stop is automatic unless the ladder is fixed.
  public struct Ladder: Sendable, Equatable {
      public let key: ControlKey
      public let stops: [Stop]
      public let autoIndex: Int?            // nil when the control cannot be automatic or cannot change
      public let degreesPerStop: Double     // 6 for shutter, ISO, aperture; 12 for focus; 4.5 for white balance
      public var isFixed: Bool { stops.count <= 1 }
      public func index(nearest value: Double) -> Int      // nearest non-automatic stop, compared in stops (log2) for shutter, ISO, aperture; linearly otherwise

      public static func shutter(fastest: Double, slowest: Double) -> Ladder         // seconds; slowest is capped at 1/30
      public static func iso(lowest: Double, highest: Double) -> Ladder
      public static func aperture(stops: [Double]) -> Ladder                         // f-numbers; one entry means fixed
      public static let focus: Ladder
      public static func whiteBalance(coolest: Double, warmest: Double) -> Ladder    // kelvin
  }
  ```
- Shutter values, in dial order from the automatic stop: `A`, then 1/30, 1/40, 1/50, 1/60, 1/80, 1/100, 1/125, 1/160, 1/200, 1/250, 1/320, 1/400, 1/500, 1/640, 1/800, 1/1000, 1/1250, 1/1600, 1/2000, 1/2500, 1/3200, 1/4000, 1/5000, 1/6400, 1/8000. Whole stops: 1/30, 1/60, 1/125, 1/250, 1/500, 1/1000, 1/2000, 1/4000, 1/8000. Labels: `1/60`. Value: the fraction as seconds.
- ISO: `A`, then 32, 40, 50, 64, 80, 100, 125, 160, 200, 250, 320, 400, 500, 640, 800, 1000, 1250, 1600, 2000, 2500, 3200, 4000, 5000, 6400. Whole: 50, 100, 200, 400, 800, 1600, 3200, 6400.
- Aperture: `A`, then the given f-numbers; label `ƒ2.8` with one decimal unless it is a whole number (`ƒ4`); every given stop is whole. One f-number: a single stop, no automatic stop, `isFixed` true.
- Focus: 21 stops with values 0.00, 0.05 … 1.00, then `AF` (value nil) last. Labels: `NEAR` at 0, `FAR` at 1, empty between; whole every fifth (0, 0.25, 0.5, 0.75, 1).
- White balance: 2800, 2900 … 8400 then `A` last; label `5200K`; whole every 400 K from 2800.
- Clipping keeps only stops inside the given range (with a tolerance of one hundredth of a stop for shutter and ISO); the automatic stop always stays.

- [ ] **Step 1: Write the failing tests**

```swift
import XCTest
@testable import LatitudeKit

final class LadderTests: XCTestCase {
    func testShutterIsThirdStopsFromOneThirtiethWithAutoFirst() {
        let l = Ladder.shutter(fastest: 1.0 / 8000, slowest: 1)
        XCTAssertEqual(l.stops.first?.label, "A"); XCTAssertNil(l.stops.first?.value); XCTAssertEqual(l.autoIndex, 0)
        XCTAssertEqual(l.stops[1].label, "1/30"); XCTAssertEqual(l.stops.last?.label, "1/8000")
        XCTAssertEqual(l.stops.count, 26)
        XCTAssertEqual(l.stops.filter(\.isWhole).map(\.label), ["1/30", "1/60", "1/125", "1/250", "1/500", "1/1000", "1/2000", "1/4000", "1/8000"])
        XCTAssertEqual(l.stops[4].value!, 1.0 / 60, accuracy: 1e-9)
        XCTAssertEqual(l.degreesPerStop, 6)
    }
    func testShutterIsClippedToTheCamera() {
        let l = Ladder.shutter(fastest: 1.0 / 2000, slowest: 1.0 / 60)
        XCTAssertEqual(l.stops.map(\.label).prefix(2), ["A", "1/60"]); XCTAssertEqual(l.stops.last?.label, "1/2000")
    }
    func testISOIsThirdStopsClipped() {
        let l = Ladder.iso(lowest: 50, highest: 3200)
        XCTAssertEqual(l.stops.map(\.label).prefix(3), ["A", "50", "64"]); XCTAssertEqual(l.stops.last?.label, "3200")
        XCTAssertEqual(l.stops.filter(\.isWhole).map(\.label), ["50", "100", "200", "400", "800", "1600", "3200"])
    }
    func testAFixedLensHasOneStopAndNoAuto() {
        let l = Ladder.aperture(stops: [1.78])
        XCTAssertTrue(l.isFixed); XCTAssertNil(l.autoIndex); XCTAssertEqual(l.stops.map(\.label), ["ƒ1.8"])
    }
    func testAVariableLensGetsAutoThenItsStops() {
        let l = Ladder.aperture(stops: [1.4, 2, 2.8, 4])
        XCTAssertEqual(l.stops.map(\.label), ["A", "ƒ1.4", "ƒ2", "ƒ2.8", "ƒ4"]); XCTAssertEqual(l.autoIndex, 0); XCTAssertFalse(l.isFixed)
    }
    func testFocusEndsInAutofocus() {
        let l = Ladder.focus
        XCTAssertEqual(l.stops.count, 22); XCTAssertEqual(l.stops.first?.label, "NEAR"); XCTAssertEqual(l.stops[20].label, "FAR")
        XCTAssertEqual(l.stops.last?.label, "AF"); XCTAssertEqual(l.autoIndex, 21); XCTAssertEqual(l.stops[10].value!, 0.5, accuracy: 1e-9)
    }
    func testWhiteBalanceIsHundredKelvinStepsWithAutoLast() {
        let l = Ladder.whiteBalance(coolest: 2500, warmest: 9000)
        XCTAssertEqual(l.stops.first?.label, "2800K"); XCTAssertEqual(l.stops[l.stops.count - 2].label, "8400K"); XCTAssertEqual(l.stops.last?.label, "A")
        XCTAssertEqual(l.stops.count, 58); XCTAssertEqual(l.degreesPerStop, 4.5)
        XCTAssertEqual(Ladder.whiteBalance(coolest: 3000, warmest: 7000).stops.first?.label, "3000K")
    }
    func testNearestIgnoresTheAutoStopAndComparesInStops() {
        let s = Ladder.shutter(fastest: 1.0 / 8000, slowest: 1)
        XCTAssertEqual(s.stops[s.index(nearest: 1.0 / 70)].label, "1/60"); XCTAssertEqual(s.stops[s.index(nearest: 5)].label, "1/30")
        XCTAssertEqual(Ladder.iso(lowest: 32, highest: 6400).index(nearest: 110), 6)      // "100"
    }
    func testNonsenseRangesGiveOnlyTheAutoStopAndDoNotCrash() {
        XCTAssertEqual(Ladder.iso(lowest: 9000, highest: 10).stops.map(\.label), ["A"])
        XCTAssertEqual(Ladder.shutter(fastest: .nan, slowest: 0).stops.map(\.label), ["A"])
        XCTAssertEqual(Ladder.aperture(stops: []).stops.count, 0)
    }
}
```

- [ ] **Step 2:** Run them and see them fail.
- [ ] **Step 3:** Implement `Ladder.swift`.
- [ ] **Step 4:** Run the full package suite. Expected: 9 new tests pass.
- [ ] **Step 5:** Commit — `LatitudeKit: the value ladders for the five keys`

---

### Task 2: The dial's behaviour

**Files:**
- Create: `Packages/LatitudeKit/Sources/LatitudeKit/Controls/DialModel.swift`
- Test: `Packages/LatitudeKit/Tests/LatitudeKitTests/DialModelTests.swift`

**Interfaces:**
- Consumes: `ControlKey`, `Ladder`, `Stop`.
- Produces:
  ```swift
  /// What the hand should feel. The app turns each into a haptic; nothing else may start one.
  public enum ControlFeel: Sendable, Equatable { case tick, fullStop, autoStop, wall, keyClick, lockBump, shutterSnap, refused }

  public struct DialModel: Sendable, Equatable {
      public private(set) var lit: ControlKey
      public private(set) var ladders: [ControlKey: Ladder]
      public private(set) var index: [ControlKey: Int]            // the stop each key is on
      public private(set) var allowed: [ControlKey: Set<Int>]     // stops the camera accepts; missing means all
      public private(set) var turn: Double                         // degrees past the current stop while a finger is down; 0 at rest
      public private(set) var isCoasting: Bool

      public init(ladders: [ControlKey: Ladder], lit: ControlKey = .shutter)   // every key starts on its automatic stop, or stop 0 if it has none

      public var stop: Stop { get }                                // the lit key's current stop
      public func stop(for key: ControlKey) -> Stop
      /// The rim's rotation in degrees, for drawing: it moves with the value and with a finger between stops.
      public var rotation: Double { get }

      public mutating func light(_ key: ControlKey) -> [ControlFeel]                       // [.keyClick], or [] if already lit
      public mutating func setLadder(_ ladder: Ladder) -> [ControlFeel]                    // keeps the nearest stop to the old value; never emits
      public mutating func setAllowed(_ stops: Set<Int>?, for key: ControlKey) -> [ControlFeel]   // if the current stop is no longer allowed, moves to the automatic stop (or the nearest allowed) and emits [.refused]
      public mutating func beginDrag() -> [ControlFeel]                                    // stops any coast
      public mutating func drag(byDegrees delta: Double) -> [ControlFeel]                  // positive turns toward higher indices
      public mutating func endDrag(velocity degreesPerSecond: Double, reduceMotion: Bool) -> [ControlFeel]
      public mutating func coast(seconds dt: Double) -> [ControlFeel]                      // call each frame while isCoasting
      public mutating func step(_ by: Int) -> [ControlFeel]                                // VoiceOver, keyboard, Camera Control: whole stops, no coast
      public mutating func cancel() -> [ControlFeel]                                       // rotation or unfold mid-drag: settle on the current stop, emit nothing
  }
  ```
- Rules:
  - Crossing onto a stop emits one feel: `.autoStop` for the automatic stop, `.fullStop` for a whole stop, `.tick` otherwise. Several stops crossed in one call emit one feel each, in order.
  - A stop that is not in `allowed` is skipped over as if it were not there. If no allowed stop lies further in that direction, that is the end.
  - At either end the turn is resisted: `turn` grows at 0.22 of the finger's movement (rubber band) and never beyond half a stop; the first push against an end in a drag emits `.wall` once; no more until the finger has left the end.
  - A fixed ladder never moves; its first push emits `.wall` once per drag.
  - `endDrag`: with `reduceMotion` or a speed under 216°/s (the mockup's 0.0012 per millisecond at 6° a stop, scaled to the ladder's `degreesPerStop / 6`), settle on the nearest stop and stop. Otherwise coast: each `coast(seconds:)` advances by `velocity × dt` with `dt` capped at 0.04, velocity decays by `0.994` per millisecond, and coasting ends when the speed falls under 144°/s (same scaling) or an end is reached (then `.wall` once).
  - `rotation` is `-(index × degreesPerStop + turn)` for the lit key.

- [ ] **Step 1: Write the failing tests**

```swift
import XCTest
@testable import LatitudeKit

final class DialModelTests: XCTestCase {
    private func model() -> DialModel {
        DialModel(ladders: [.shutter: .shutter(fastest: 1.0 / 8000, slowest: 1), .iso: .iso(lowest: 32, highest: 6400),
                            .aperture: .aperture(stops: [1.78]), .focus: .focus, .whiteBalance: .whiteBalance(coolest: 2000, warmest: 10000)])
    }
    func testEveryKeyStartsOnAuto() {
        let m = model()
        XCTAssertEqual(m.lit, .shutter); XCTAssertEqual(m.stop.label, "A")
        XCTAssertEqual(m.stop(for: .focus).label, "AF"); XCTAssertEqual(m.stop(for: .whiteBalance).label, "A"); XCTAssertEqual(m.stop(for: .aperture).label, "ƒ1.8")
    }
    func testDraggingOneStopTicksAndTwoWholeStopsFeelFirmer() {
        var m = model(); _ = m.beginDrag()
        XCTAssertEqual(m.drag(byDegrees: 6), [.fullStop]); XCTAssertEqual(m.stop.label, "1/30")       // 1/30 is a whole stop
        XCTAssertEqual(m.drag(byDegrees: 6), [.tick]); XCTAssertEqual(m.stop.label, "1/40")
        XCTAssertEqual(m.drag(byDegrees: 12), [.tick, .fullStop]); XCTAssertEqual(m.stop.label, "1/60")
        XCTAssertEqual(m.drag(byDegrees: 2), []); XCTAssertEqual(m.turn, 2, accuracy: 1e-9)
        XCTAssertEqual(m.rotation, -(4 * 6 + 2), accuracy: 1e-9)
    }
    func testComingBackToAutoGivesTheAutoFeel() {
        var m = model(); _ = m.beginDrag(); _ = m.drag(byDegrees: 6)
        XCTAssertEqual(m.drag(byDegrees: -6), [.autoStop]); XCTAssertEqual(m.stop.label, "A")
    }
    func testTheEndIsAWallFeltOnceAndTheTurnIsResisted() {
        var m = model(); _ = m.beginDrag()
        XCTAssertEqual(m.drag(byDegrees: -10), [.wall]); XCTAssertEqual(m.stop.label, "A")
        XCTAssertEqual(m.turn, -2.2, accuracy: 1e-9)
        XCTAssertEqual(m.drag(byDegrees: -100), []); XCTAssertGreaterThanOrEqual(m.turn, -3.0001)
        XCTAssertEqual(m.endDrag(velocity: 0, reduceMotion: false), []); XCTAssertEqual(m.turn, 0)
    }
    func testAFixedLensDoesNotTurn() {
        var m = model(); XCTAssertEqual(m.light(.aperture), [.keyClick]); _ = m.beginDrag()
        XCTAssertEqual(m.drag(byDegrees: 30), [.wall]); XCTAssertEqual(m.stop.label, "ƒ1.8"); XCTAssertEqual(m.drag(byDegrees: 30), [])
    }
    func testLightingTheLitKeyDoesNothing() { var m = model(); XCTAssertEqual(m.light(.shutter), []) }
    func testStopsTheCameraRefusesAreSkipped() {
        var m = model(); _ = m.light(.iso)
        XCTAssertEqual(m.setAllowed([0], for: .iso), [])                    // this camera takes only automatic ISO
        _ = m.beginDrag(); XCTAssertEqual(m.drag(byDegrees: 40), [.wall]); XCTAssertEqual(m.stop.label, "A")
    }
    func testAValueThatBecomesRefusedFallsBackToAutoAndSaysSo() {
        var m = model(); _ = m.light(.iso); _ = m.step(5); XCTAssertEqual(m.stop.label, "80")
        XCTAssertEqual(m.setAllowed([0, 1, 2], for: .iso), [.refused]); XCTAssertEqual(m.stop.label, "A")
    }
    func testASlowReleaseSettlesOnTheNearestStop() {
        var m = model(); _ = m.beginDrag(); _ = m.drag(byDegrees: 4)       // two thirds of the way to 1/30
        XCTAssertEqual(m.endDrag(velocity: 50, reduceMotion: false), [.fullStop]); XCTAssertEqual(m.stop.label, "1/30"); XCTAssertFalse(m.isCoasting)
    }
    func testAFlickKeepsTurningThenStopsAndReduceMotionNeverCoasts() {
        var m = model(); _ = m.beginDrag(); _ = m.drag(byDegrees: 6)
        XCTAssertEqual(m.endDrag(velocity: 900, reduceMotion: false), []); XCTAssertTrue(m.isCoasting)
        var feels: [ControlFeel] = []; var frames = 0
        while m.isCoasting && frames < 2000 { feels += m.coast(seconds: 1.0 / 60); frames += 1 }
        XCTAssertFalse(m.isCoasting); XCTAssertGreaterThan(feels.count, 3); XCTAssertEqual(m.turn, 0)
        var r = model(); _ = r.beginDrag(); _ = r.drag(byDegrees: 6)
        _ = r.endDrag(velocity: 900, reduceMotion: true); XCTAssertFalse(r.isCoasting)
    }
    func testAFlickIntoTheEndStopsWithAWall() {
        var m = model(); _ = m.beginDrag(); _ = m.drag(byDegrees: 6 * 24)
        _ = m.endDrag(velocity: 3000, reduceMotion: false)
        var feels: [ControlFeel] = []; var frames = 0
        while m.isCoasting && frames < 2000 { feels += m.coast(seconds: 1.0 / 60); frames += 1 }
        XCTAssertEqual(m.stop.label, "1/8000"); XCTAssertEqual(feels.last, .wall)
    }
    func testStepMovesWholeStopsAndClampsAtTheEnds() {
        var m = model()
        XCTAssertEqual(m.step(1), [.fullStop]); XCTAssertEqual(m.step(-5), [.autoStop, .wall]); XCTAssertEqual(m.stop.label, "A")
    }
    func testCancelMidDragLeavesTheValueAndIsSilent() {
        var m = model(); _ = m.beginDrag(); _ = m.drag(byDegrees: 8)
        XCTAssertEqual(m.cancel(), []); XCTAssertEqual(m.stop.label, "1/30"); XCTAssertEqual(m.turn, 0); XCTAssertFalse(m.isCoasting)
    }
    func testANewLadderKeepsTheNearestValue() {
        var m = model(); _ = m.step(4); XCTAssertEqual(m.stop.label, "1/60")
        XCTAssertEqual(m.setLadder(.shutter(fastest: 1.0 / 2000, slowest: 1.0 / 50)), []); XCTAssertEqual(m.stop.label, "1/60")
        XCTAssertEqual(m.setLadder(.shutter(fastest: 1.0 / 2000, slowest: 1.0 / 125)), []); XCTAssertEqual(m.stop.label, "1/125")
    }
}
```

- [ ] **Step 2:** Run them and see them fail.
- [ ] **Step 3:** Implement `DialModel.swift`. One value type, no timers, no clocks: time arrives through `coast(seconds:)`.
- [ ] **Step 4:** Run the full package suite. Expected: 14 new tests pass. If a test's expected feel sequence cannot be right under the rules above, stop and report which rule and which assertion disagree; do not change either.
- [ ] **Step 5:** Commit — `LatitudeKit: the dial's behaviour — detents, walls, flick, refused stops`

---

### Task 3: The exposure plan

**Files:**
- Create: `Packages/LatitudeKit/Sources/LatitudeKit/Controls/ExposurePlan.swift`
- Test: `Packages/LatitudeKit/Tests/LatitudeKitTests/ExposurePlanTests.swift`

**Interfaces:**
- Produces:
  ```swift
  /// What this camera can do, read from the device by the app.
  public struct ExposureAbilities: Sendable, Equatable {
      public var canLockISO: Bool                  // false on the iPhone Duo's main camera
      public var canSetShutterWithAutoISO: Bool    // true where the system offers an automatic ISO beside a set shutter
      public var hasVariableAperture: Bool
      public init(canLockISO: Bool, canSetShutterWithAutoISO: Bool, hasVariableAperture: Bool)
  }
  public enum KeyMark: Sendable, Equatable { case none, auto, held, fixed }
  public enum ExposureCommand: Sendable, Equatable {
      case automatic                                                   // the camera sets everything
      case manual(shutter: Double?, iso: Double?, aperture: Double?)   // nil means "keep the camera's current value" for shutter and aperture, "automatic ISO" for iso
  }
  public struct ExposurePlan: Sendable, Equatable {
      public let command: ExposureCommand
      public let marks: [ControlKey: KeyMark]      // for shutter, iso, aperture
      /// `shutter`, `iso`, `aperture`: the dial's values; nil means that key is on its automatic stop.
      public static func resolve(shutter: Double?, iso: Double?, aperture: Double?, abilities: ExposureAbilities) -> ExposurePlan
  }
  ```
- Rules, in order:
  1. Aperture: without a variable iris its mark is `.fixed` and its value is ignored. With one: nil gives `.auto`, a value gives `.none`.
  2. ISO asked for on a camera that cannot lock ISO: treated as nil, mark `.auto`.
  3. Shutter nil, ISO nil, aperture nil or fixed: `.automatic`; shutter and ISO marks `.auto`.
  4. Shutter set, ISO nil: if `canSetShutterWithAutoISO`, `.manual(shutter:, iso: nil, …)` with ISO `.auto`. Otherwise `.manual(shutter:, iso: nil, …)` is not possible, so the ISO is held: the command carries `iso: nil` and the ISO mark is `.held` (the app freezes it at the live value).
  5. Shutter nil, ISO set (and lockable): the shutter is held: `.manual(shutter: nil, iso:, …)`, shutter mark `.held`.
  6. Both set: `.manual(shutter:, iso:, …)`, marks `.none`.
  7. Only the aperture set, shutter and ISO nil: `.manual(shutter: nil, iso: nil, aperture:)` with shutter and ISO `.auto` if `canSetShutterWithAutoISO`, else both `.held`.

- [ ] **Step 1: Write the failing tests**

```swift
import XCTest
@testable import LatitudeKit

final class ExposurePlanTests: XCTestCase {
    let duo = ExposureAbilities(canLockISO: false, canSetShutterWithAutoISO: true, hasVariableAperture: true)
    let phone = ExposureAbilities(canLockISO: true, canSetShutterWithAutoISO: false, hasVariableAperture: false)
    func testEverythingAutomatic() {
        let p = ExposurePlan.resolve(shutter: nil, iso: nil, aperture: nil, abilities: phone)
        XCTAssertEqual(p.command, .automatic); XCTAssertEqual(p.marks, [.shutter: .auto, .iso: .auto, .aperture: .fixed])
    }
    func testTheDuoRefusesALockedISOAndSaysAuto() {
        let p = ExposurePlan.resolve(shutter: 1.0 / 125, iso: 400, aperture: nil, abilities: duo)
        XCTAssertEqual(p.command, .manual(shutter: 1.0 / 125, iso: nil, aperture: nil))
        XCTAssertEqual(p.marks, [.shutter: .none, .iso: .auto, .aperture: .auto])
    }
    func testTheDuoWithOnlyISOAskedStaysAutomatic() {
        XCTAssertEqual(ExposurePlan.resolve(shutter: nil, iso: 400, aperture: nil, abilities: duo).command, .automatic)
    }
    func testAPhoneWithASetShutterHoldsItsISO() {
        let p = ExposurePlan.resolve(shutter: 1.0 / 250, iso: nil, aperture: nil, abilities: phone)
        XCTAssertEqual(p.command, .manual(shutter: 1.0 / 250, iso: nil, aperture: nil)); XCTAssertEqual(p.marks[.iso], .held); XCTAssertEqual(p.marks[.shutter], KeyMark.none)
    }
    func testAPhoneWithASetISOHoldsItsShutter() {
        let p = ExposurePlan.resolve(shutter: nil, iso: 800, aperture: nil, abilities: phone)
        XCTAssertEqual(p.command, .manual(shutter: nil, iso: 800, aperture: nil)); XCTAssertEqual(p.marks[.shutter], .held); XCTAssertEqual(p.marks[.iso], KeyMark.none)
    }
    func testBothSetIsFullyManual() {
        let p = ExposurePlan.resolve(shutter: 1.0 / 60, iso: 100, aperture: 4, abilities: phone)
        XCTAssertEqual(p.command, .manual(shutter: 1.0 / 60, iso: 100, aperture: nil)); XCTAssertEqual(p.marks, [.shutter: .none, .iso: .none, .aperture: .fixed])
    }
    func testASetApertureOnAVariableLens() {
        let p = ExposurePlan.resolve(shutter: nil, iso: nil, aperture: 2.8, abilities: duo)
        XCTAssertEqual(p.command, .manual(shutter: nil, iso: nil, aperture: 2.8)); XCTAssertEqual(p.marks, [.shutter: .auto, .iso: .auto, .aperture: .none])
    }
}
```

- [ ] **Step 2:** Run them and see them fail.
- [ ] **Step 3:** Implement.
- [ ] **Step 4:** Run the full package suite. Expected: 7 new tests pass.
- [ ] **Step 5:** Commit — `LatitudeKit: the exposure plan and its honest marks`

---

### Task 4: The dial face's geometry

**Files:**
- Create: `Packages/LatitudeKit/Sources/LatitudeKit/Controls/DialFace.swift`
- Test: `Packages/LatitudeKit/Tests/LatitudeKitTests/DialFaceTests.swift`

**Interfaces:**
- Consumes: `Ladder`, `DialShape`.
- Produces:
  ```swift
  public struct DialTick: Sendable, Equatable {
      public let angle: Double        // radians, screen convention (y down), where the tick sits on the ring
      public let isWhole: Bool
      public let label: String?       // numerals only on whole stops, and hidden near the index
      public let fade: Double         // 0...1 opacity multiplier toward the ends of the visible arc
      public let isSelected: Bool
  }
  public enum DialFace {
      /// The ticks to draw for a ladder whose rim is turned by `rotation` degrees (DialModel.rotation), about an index at `index` radians.
      public static func ticks(ladder: Ladder, rotation: Double, index: Double, shape: DialShape) -> [DialTick]
      public static let teeth = 128                                   // knurl teeth around the full circle
      public static func visibleSpan(_ shape: DialShape) -> Double    // degrees either side of the index: 78 half, 40 quarter
  }
  ```
- A stop `i` sits at `index + (i × degreesPerStop + rotation)` degrees, converted to radians (so the current stop is on the index when `turn` is 0). Only stops within the visible span are returned. `fade = 1 − (|offset| / span)³`. A whole stop's label is dropped when it is within 14° of the index (the selected value is drawn there instead) unless it is the selected stop. The automatic stop's label is always kept when visible. Exactly one tick is selected: the nearest stop to the index.

- [ ] **Step 1: Write the failing tests**

```swift
import XCTest
@testable import LatitudeKit

final class DialFaceTests: XCTestCase {
    let up = -Double.pi / 2
    func testTheCurrentStopSitsOnTheIndexAndIsSelected() {
        let l = Ladder.shutter(fastest: 1.0 / 8000, slowest: 1)
        let t = DialFace.ticks(ladder: l, rotation: -(4 * 6), index: up, shape: .half)      // on 1/60
        let sel = t.filter(\.isSelected); XCTAssertEqual(sel.count, 1)
        XCTAssertEqual(sel[0].angle, up, accuracy: 1e-9); XCTAssertEqual(sel[0].label, "1/60"); XCTAssertEqual(sel[0].fade, 1, accuracy: 1e-9)
    }
    func testOnlyTheVisibleArcIsReturnedAndItFades() {
        let l = Ladder.whiteBalance(coolest: 2000, warmest: 10000)
        let t = DialFace.ticks(ladder: l, rotation: -(28 * 4.5), index: up, shape: .half)
        XCTAssertTrue(t.allSatisfy { abs($0.angle - up) <= 78 * .pi / 180 + 1e-9 })
        XCTAssertEqual(t.count, 35)                                                         // 17 either side at 4.5 degrees, plus the centre
        XCTAssertLessThan(t.first!.fade, 0.1); XCTAssertGreaterThan(t[17].fade, 0.99)
        XCTAssertEqual(DialFace.ticks(ladder: l, rotation: -(28 * 4.5), index: up, shape: .quarter).count, 17)
    }
    func testNumeralsOnlyOnWholeStopsAndNotCrowdingTheIndex() {
        let l = Ladder.shutter(fastest: 1.0 / 8000, slowest: 1)
        let t = DialFace.ticks(ladder: l, rotation: -(5 * 6), index: up, shape: .half)      // on 1/80, between 1/60 and 1/125
        XCTAssertNil(t.first { abs($0.angle - (up - 6 * .pi / 180)) < 1e-9 }!.label)        // 1/60 is 6 degrees away: hidden
        XCTAssertEqual(t.first { abs($0.angle - (up + 12 * .pi / 180)) < 1e-9 }!.label, nil) // 1/125 is 12 degrees away: hidden
        XCTAssertEqual(t.first { abs($0.angle - (up + 30 * .pi / 180)) < 1e-9 }!.label, "1/250")
        XCTAssertTrue(t.filter { !$0.isWhole && !$0.isSelected }.allSatisfy { $0.label == nil })
    }
    func testAFingerBetweenStopsMovesEveryTick() {
        let l = Ladder.iso(lowest: 32, highest: 6400)
        let a = DialFace.ticks(ladder: l, rotation: -(6 * 6), index: up, shape: .half)
        let b = DialFace.ticks(ladder: l, rotation: -(6 * 6 + 3), index: up, shape: .half)
        XCTAssertEqual(b.first { $0.isSelected }!.angle, a.first { $0.isSelected }!.angle - 3 * .pi / 180, accuracy: 1e-9)
    }
    func testAFixedLadderAndAnEmptyOneAreSafe() {
        XCTAssertEqual(DialFace.ticks(ladder: .aperture(stops: [1.78]), rotation: 0, index: up, shape: .half).count, 1)
        XCTAssertTrue(DialFace.ticks(ladder: .aperture(stops: []), rotation: .nan, index: up, shape: .half).isEmpty)
    }
}
```

- [ ] **Step 2:** Run them and see them fail.
- [ ] **Step 3:** Implement.
- [ ] **Step 4:** Run the full package suite. Expected: 5 new tests pass.
- [ ] **Step 5:** Commit — `LatitudeKit: where the dial's ticks and numerals go`

---

### Task 5: The camera takes orders and reports back

**Files:**
- Create: `Latitude2/App/Camera/CameraControl.swift`
- Modify: `Latitude2/App/Camera/CameraFeed.swift`
- Modify: `Latitude2/App/Camera/SyntheticFeed.swift`
- Test: `Latitude2/Tests/CameraControlTests.swift`

**Interfaces:**
- Consumes: `ExposureCommand`, `ExposureAbilities` (Task 3); `DeviceApertureCapability.sensorISO` (already compiled into the app).
- Produces:
  ```swift
  /// What the camera is doing right now. Published at most ten times a second, and at once after a command lands.
  struct CameraReadback: Sendable, Equatable {
      var shutter: Double            // seconds
      var iso: Double
      var aperture: Double           // f-number
      var lensPosition: Double       // 0 nearest ... 1 farthest
      var kelvin: Double
      var meterOffset: Double        // stops; positive is over
      var isLocked: Bool             // exposure and focus held by the lens rest
  }
  /// What this camera can be asked for. Changes when the camera or its format changes.
  struct CameraLimits: Sendable, Equatable {
      var abilities: ExposureAbilities
      var shutterFastest: Double, shutterSlowest: Double      // seconds
      var isoLowest: Double, isoHighest: Double
      var apertureStops: [Double]                             // one entry on a fixed lens
      var kelvinCoolest: Double, kelvinWarmest: Double
      var canSetFocus: Bool
      static let none: CameraLimits                           // nothing settable; used before a camera exists
  }
  @MainActor protocol CameraControl: AnyObject {
      var limits: CameraLimits { get }
      var onLimits: (@MainActor (CameraLimits) -> Void)? { get set }
      var onReadback: (@MainActor (CameraReadback) -> Void)? { get set }
      func setExposure(_ command: ExposureCommand)
      func setFocus(lensPosition: Double?)          // nil is autofocus
      func setWhiteBalance(kelvin: Double?)         // nil is automatic
      func setLocked(_ locked: Bool)                // the lens rest: hold exposure and focus where they are
  }
  extension CameraFeed: CameraControl {}
  extension SyntheticFeed: CameraControl {}
  ```
- `CameraFeed`:
  - All device work on the session queue, inside `lockForConfiguration` / `unlockForConfiguration`. A lock that fails is logged and the command dropped; the readback then shows the truth.
  - **Latest wins:** each of the four setters keeps only its newest pending value; a new one replaces one that has not started. Never a queue of stale values.
  - `.automatic` → continuous auto exposure. `.manual`: nil shutter or aperture means the device's current value at that moment; nil ISO means `AVCaptureDevice.autoISO` where `sensorISO` allows it, else the current ISO. Values are clamped to the active format; the shutter is never longer than 1/30. On iOS 27 use the call that takes a lens aperture; below, the duration-and-ISO call.
  - Focus: `setFocusModeLocked(lensPosition:)` when supported; nil → continuous autofocus.
  - White balance: gains from temperature (tint 0), clamped to 1…`maxWhiteBalanceGain`; nil → continuous auto.
  - Locked: exposure mode `.locked` and focus mode `.locked`; unlocking re-applies the last exposure and focus commands.
  - After an interruption or a restart, the last four commands are applied again once the session is running.
  - Limits are read after configuration and after any restart: `canLockISO` from `sensorISO` returning the asked ISO for a mid-range request; `canSetShutterWithAutoISO` from it returning `autoISO`; aperture stops from `DeviceApertureCapability.recommendedStops` (one entry when not variable); kelvin limits by probing 2800…8400 for gains within range.
  - Readbacks by key-value observation of `iso`, `exposureDuration`, `lensAperture`, `lensPosition`, `deviceWhiteBalanceGains`, `exposureTargetOffset`, coalesced to ten a second.
- `SyntheticFeed` simulates a camera so the simulator and the tests exercise everything: limits like a fixed-lens phone (`canLockISO` true, 1/8000…1/30, ISO 32…6400, one aperture ƒ1.8, 2800…8400 K, focus settable); its automatic exposure is 1/60 at ISO 100; a manual exposure changes the brightness of the painted scene by the difference in stops and reports that as `meterOffset`; kelvin tints the scene; lens position blurs nothing but is reported; lock freezes the values. A launch argument `LAT2_REFUSE_ISO=1` (DEBUG) makes it refuse locked ISO like the Duo.

- [ ] **Step 1: Write the failing tests** (against `SyntheticFeed`, which runs anywhere)

```swift
import XCTest
import LatitudeKit
@testable import Latitude2

@MainActor final class CameraControlTests: XCTestCase {
    private func settle(_ feed: SyntheticFeed) async throws -> CameraReadback {
        try await Task.sleep(for: .milliseconds(250)); return feed.readback
    }
    func testTheSyntheticCameraStartsAutomaticOnTheMeter() async throws {
        let f = SyntheticFeed(); f.start(); defer { f.stop() }
        let r = try await settle(f)
        XCTAssertEqual(r.shutter, 1.0 / 60, accuracy: 1e-6); XCTAssertEqual(r.iso, 100, accuracy: 0.5); XCTAssertEqual(r.meterOffset, 0, accuracy: 0.05)
        XCTAssertTrue(f.limits.abilities.canLockISO); XCTAssertEqual(f.limits.apertureStops, [1.78])
    }
    func testAFasterShutterReadsUnder() async throws {
        let f = SyntheticFeed(); f.start(); defer { f.stop() }
        f.setExposure(.manual(shutter: 1.0 / 240, iso: 100, aperture: nil))
        let r = try await settle(f)
        XCTAssertEqual(r.shutter, 1.0 / 240, accuracy: 1e-6); XCTAssertEqual(r.meterOffset, -2, accuracy: 0.05)
    }
    func testOnlyTheLatestOfManyCommandsLands() async throws {
        let f = SyntheticFeed(); f.start(); defer { f.stop() }
        for d in [30.0, 60, 125, 250, 500, 1000] { f.setExposure(.manual(shutter: 1 / d, iso: 100, aperture: nil)) }
        XCTAssertEqual(try await settle(f).shutter, 1.0 / 1000, accuracy: 1e-7)
    }
    func testValuesAreClampedToTheLimits() async throws {
        let f = SyntheticFeed(); f.start(); defer { f.stop() }
        f.setExposure(.manual(shutter: 2, iso: 99999, aperture: nil)); f.setWhiteBalance(kelvin: 100); f.setFocus(lensPosition: 7)
        let r = try await settle(f)
        XCTAssertEqual(r.shutter, 1.0 / 30, accuracy: 1e-6); XCTAssertEqual(r.iso, 6400, accuracy: 0.5); XCTAssertEqual(r.kelvin, 2800, accuracy: 1); XCTAssertEqual(r.lensPosition, 1, accuracy: 1e-6)
    }
    func testLockFreezesAndUnlockRestores() async throws {
        let f = SyntheticFeed(); f.start(); defer { f.stop() }
        f.setLocked(true); XCTAssertTrue(try await settle(f).isLocked)
        f.setLocked(false); XCTAssertFalse(try await settle(f).isLocked)
    }
    func testCommandsSurviveAStopAndStart() async throws {
        let f = SyntheticFeed(); f.start()
        f.setExposure(.manual(shutter: 1.0 / 500, iso: 200, aperture: nil)); _ = try await settle(f)
        f.stop(); f.start(); defer { f.stop() }
        let r = try await settle(f)
        XCTAssertEqual(r.shutter, 1.0 / 500, accuracy: 1e-7); XCTAssertEqual(r.iso, 200, accuracy: 0.5)
    }
}
```
  (`readback` is an internal read-only property on `SyntheticFeed` holding the last published value.)

- [ ] **Step 2:** Run them and see them fail.
- [ ] **Step 3:** Implement the protocol, the synthetic camera, then `CameraFeed`'s conformance.
- [ ] **Step 4:** Run the app test command. Expected: 6 new tests pass; all earlier tests still pass. `CameraFeed`'s own device calls are exercised on the phone in Task 11.
- [ ] **Step 5:** Commit — `Latitude 2: the camera takes exposure, focus and white balance, and reports what it is doing`

---

### Task 6: The controls model and the haptics

**Files:**
- Create: `Latitude2/App/Controls/ControlsModel.swift`
- Create: `Latitude2/App/Controls/ControlHaptics.swift`
- Test: `Latitude2/Tests/ControlsModelTests.swift`

**Interfaces:**
- Consumes: `DialModel`, `ControlFeel`, `Ladder`, `ExposurePlan`, `KeyMark` (package); `CameraControl`, `CameraReadback`, `CameraLimits` (Task 5).
- Produces:
  ```swift
  @MainActor protocol FeelPlayer: AnyObject { func play(_ feel: ControlFeel) }
  @MainActor final class ControlHaptics: FeelPlayer { init(); func prepare() }     // CoreHaptics; silent where there is no engine

  struct KeyFace: Equatable { var name: String; var value: String; var mark: KeyMark; var isLit: Bool }

  @MainActor @Observable final class ControlsModel {
      init(camera: CameraControl, feel: FeelPlayer, reduceMotion: @escaping @MainActor () -> Bool)
      private(set) var dial: DialModel
      private(set) var keys: [KeyFace]                 // five, in ControlKey order
      private(set) var exposureFigure: String          // "0.0", "+1.3", "−0.7" (U+2212), one decimal; the sign is dropped within ±0.04
      private(set) var exposureWords: String           // "on the meter" | "stops over" | "stops under"
      private(set) var isLocked: Bool
      private(set) var lensIsRefusing: String?         // a sentence when the lens cannot fire, else nil
      private(set) var notice: String?                 // short status-pill text for two seconds, else nil

      func light(_ key: ControlKey)
      func dragBegan(); func dragged(byDegrees: Double); func dragEnded(velocity: Double); func dragCancelled()
      func tick(seconds: Double)                       // call each display frame; advances a coast
      func step(_ by: Int)
      func lensRested(); func lensLifted(fired: Bool)  // fired false when the finger slid off
  }
  ```
- Behaviour:
  - Ladders are built from the camera's limits and rebuilt (keeping the nearest value) whenever limits change. `allowed` for ISO is the automatic stop only when `canLockISO` is false; for aperture nothing moves on a fixed lens.
  - After every change of the dial's values the model resolves an `ExposurePlan` and sends its command, the focus and the white balance to the camera. During a drag or a coast it sends at most once per stop crossed.
  - `keys[i].value`: on a manual stop, that stop's label; on the automatic stop or with a mark other than `.none`, the camera's live value formatted like a stop of that ladder (shutter `1/60`, ISO `100`, aperture `ƒ1.8`, white balance `5200K` rounded to 100, focus `AF` or the nearest of NEAR / FAR / a percentage like `40%`). Names: `SHUTTER`, `ISO`, `ƒ`, `FOCUS`, `WB`.
  - Every `ControlFeel` the dial returns is played, in order, through the `FeelPlayer`, and nothing else plays haptics.
  - `lensRested`: locks the camera, plays `.lockBump`, sets `isLocked`. `lensLifted(fired: true)`: plays `.shutterSnap`, sets `notice` to "NOT SAVED · CAPTURE COMES NEXT" for two seconds, unlocks. `fired: false` just unlocks.
- `ControlHaptics` patterns (intensity, sharpness), from the current app's tuned values: tick 0.55 / 0.85; fullStop 0.7 / 0.95; autoStop 0.5 / 0.7 twice, 40 ms apart; wall 0.8 / 0.1; keyClick 0.6 / 0.9; lockBump 0.4 / 0.3; shutterSnap 0.9 / 1.0 then 0.6 / 0.8 after 55 ms; refused 1.0 / 0.0 with a 60 ms continuous 0.4 / 0.1. The engine is created lazily and restarted after it stops or resets.

- [ ] **Step 1: Write the failing tests**

```swift
import XCTest
import LatitudeKit
@testable import Latitude2

@MainActor final class ControlsModelTests: XCTestCase {
    final class Feels: FeelPlayer { var played: [ControlFeel] = []; func play(_ f: ControlFeel) { played.append(f) } }
    private func make(refuseISO: Bool = false) -> (ControlsModel, SyntheticFeed, Feels) {
        let cam = SyntheticFeed(refusesLockedISO: refuseISO); cam.start(); let feels = Feels()
        return (ControlsModel(camera: cam, feel: feels, reduceMotion: { false }), cam, feels)
    }
    private func wait() async throws { try await Task.sleep(for: .milliseconds(300)) }

    func testItStartsAutomaticAndShowsLiveValuesWithAutoMarks() async throws {
        let (m, cam, _) = make(); defer { cam.stop() }; try await wait()
        XCTAssertEqual(m.keys.map(\.name), ["SHUTTER", "ISO", "ƒ", "FOCUS", "WB"])
        XCTAssertEqual(m.keys[0], KeyFace(name: "SHUTTER", value: "1/60", mark: .auto, isLit: true))
        XCTAssertEqual(m.keys[1].value, "100"); XCTAssertEqual(m.keys[1].mark, .auto)
        XCTAssertEqual(m.keys[2], KeyFace(name: "ƒ", value: "ƒ1.8", mark: .fixed, isLit: false))
        XCTAssertEqual(m.keys[3].value, "AF"); XCTAssertEqual(m.exposureFigure, "0.0"); XCTAssertEqual(m.exposureWords, "on the meter")
    }
    func testTurningTheDialSetsTheCameraAndTheFigureMoves() async throws {
        let (m, cam, feels) = make(); defer { cam.stop() }; try await wait()
        m.step(8)                                                         // A → 1/160
        try await wait()
        XCTAssertEqual(m.keys[0].value, "1/160"); XCTAssertEqual(m.keys[0].mark, KeyMark.none)
        XCTAssertEqual(cam.readback.shutter, 1.0 / 160, accuracy: 1e-6)
        XCTAssertEqual(m.keys[1].mark, .held)                             // this camera cannot leave ISO automatic beside a set shutter
        XCTAssertEqual(m.exposureFigure, "−1.4"); XCTAssertEqual(m.exposureWords, "stops under")
        XCTAssertEqual(feels.played.count, 8); XCTAssertEqual(feels.played.last, .tick)
    }
    func testLightingAKeyClicksAndTheDialThenSetsThatKey() async throws {
        let (m, cam, feels) = make(); defer { cam.stop() }; try await wait()
        m.light(.whiteBalance); XCTAssertEqual(feels.played, [.keyClick]); XCTAssertTrue(m.keys[4].isLit); XCTAssertFalse(m.keys[0].isLit)
        m.step(-10); try await wait()
        XCTAssertEqual(m.keys[4].mark, KeyMark.none); XCTAssertEqual(cam.readback.kelvin, 7500, accuracy: 1)
    }
    func testACameraThatRefusesISOKeepsTheKeyOnAuto() async throws {
        let (m, cam, feels) = make(refuseISO: true); defer { cam.stop() }; try await wait()
        m.light(.iso); m.step(6)
        XCTAssertEqual(m.keys[1].mark, .auto); XCTAssertEqual(m.dial.stop.label, "A"); XCTAssertEqual(feels.played, [.keyClick, .wall])
    }
    func testTheFixedApertureKeyDoesNotTurn() async throws {
        let (m, cam, feels) = make(); defer { cam.stop() }; try await wait()
        m.light(.aperture); m.step(3)
        XCTAssertEqual(m.keys[2].value, "ƒ1.8"); XCTAssertEqual(feels.played, [.keyClick, .wall])
    }
    func testRestingOnTheLensLocksAndLiftingSnapsAndSaysNothingWasSaved() async throws {
        let (m, cam, feels) = make(); defer { cam.stop() }; try await wait()
        m.lensRested(); try await wait(); XCTAssertTrue(m.isLocked); XCTAssertTrue(cam.readback.isLocked)
        m.lensLifted(fired: true); try await wait()
        XCTAssertFalse(m.isLocked); XCTAssertEqual(feels.played, [.lockBump, .shutterSnap]); XCTAssertEqual(m.notice, "NOT SAVED · CAPTURE COMES NEXT")
        try await Task.sleep(for: .milliseconds(2100)); XCTAssertNil(m.notice)
    }
    func testSlidingOffTheLensDoesNotFire() async throws {
        let (m, cam, feels) = make(); defer { cam.stop() }; try await wait()
        m.lensRested(); m.lensLifted(fired: false)
        XCTAssertEqual(feels.played, [.lockBump]); XCTAssertNil(m.notice)
    }
    func testADragCancelledByRotationKeepsTheValue() async throws {
        let (m, cam, feels) = make(); defer { cam.stop() }; try await wait()
        m.dragBegan(); m.dragged(byDegrees: 8); m.dragCancelled()
        XCTAssertEqual(m.dial.stop.label, "1/30"); XCTAssertEqual(m.dial.turn, 0); XCTAssertEqual(feels.played, [.fullStop])
    }
}
```
  (`SyntheticFeed.init(refusesLockedISO: Bool = false)` is added in this task if Task 5 only read the launch argument.)

- [ ] **Step 2:** Run them and see them fail.
- [ ] **Step 3:** Implement the model, then the haptics.
- [ ] **Step 4:** Run the app test command. Expected: 8 new tests pass.
- [ ] **Step 5:** Commit — `Latitude 2: the controls model joins the dial, the camera and the haptics`

---

### Task 7: The dial and the keys, drawn and touchable

**Files:**
- Create: `Latitude2/App/Controls/DialView.swift`
- Create: `Latitude2/App/Controls/KeyView.swift`
- Create: `Latitude2/App/Controls/ControlStyle.swift`
- Modify: `Latitude2/App/Screen/CameraScreen.swift`
- Delete: `Latitude2/App/Screen/ControlPlaceholders.swift` (its `View.place` helper moves to `ControlStyle.swift`)
- Test: `Latitude2/Tests/ControlStyleTests.swift`

**Interfaces:**
- Consumes: `ControlsModel`, `KeyFace`, `DialFace.ticks`, `DialFace.teeth`, `CameraLayout`.
- Produces: `struct DialView: View { init(model: ControlsModel, layout: CameraLayout, screen: CGSize) }`, `struct KeyView: View { init(face: KeyFace, action: @escaping () -> Void) }`, and
  ```swift
  enum ControlStyle {
      /// The dial's drag: the signed angle in degrees a finger moved around `centre` from `from` to `to`, wrapped to ±180.
      static func turn(from: CGPoint, to: CGPoint, about centre: CGPoint) -> Double
      /// True when a touch at `point` is on the dial's ring (between the label band's inner edge and the rim + 12 pt) and not on a key or the lens.
      static func isOnRing(_ point: CGPoint, layout: CameraLayout) -> Bool
      static func markText(_ mark: KeyMark) -> String?      // "AUTO", "HELD", "FIXED", nil
  }
  ```
- **The dial, back to front** (all radii from `layout.dialRadius` = R; drawn in one `Canvas` over a system-glass collar; the collar's shape is the half or quarter shape the placeholders used):
  1. Collar: `glassEffect(.smoked)` in the collar shape. Over it, a vertical gradient white 16% → 5%; a 1 pt rim white 18%; an inner top highlight (1 pt, white 45%); a deep inner shadow at the bottom (black 30%, blur 50, offset −30); a drop shadow above (black 40%, blur 40, offset −12).
  2. Knurled rim: the outer 5 pt band, 128 teeth around the full circle, each tooth a light face (white 42%), a dark face (black 30%) and a land (white 6%) in the proportions 1 : 1 : 2; the whole band rotates with `model.dial.rotation`.
  3. Ticks from `DialFace.ticks`: from R − 5 inward to R − 17 (whole) or R − 11; white at 95% (whole, 1.6 pt) or 50% (1 pt), times the tick's fade.
  4. Numerals on labelled ticks at R − 31, rotated to stand on the ring, monospaced semibold 11.5 pt, white 85% times fade.
  5. Selected value under the index at R − 32: monospaced bold 17 pt, amber. With a mark, the mark's text sits under it in monospaced 8 pt, amber 70%.
  6. Index: an amber triangle at R + 1 pointing inward: (−6, −9), (6, −9), (0, 2) in the index's frame.
  7. On each stop crossed, the tick layer flashes to 1.9× brightness and back over 130 ms (not with Reduce Motion).
- **A key:** 52 × 44 (or the layout's rectangle), corner radius 18, system glass; over it a vertical gradient white 16% → 5%, a 1 pt rim white 18%, an inner top highlight white 40%, a drop shadow black 40% blur 20 offset 8. Lit: fill gradient `#FFC98A` → `#FFB057` at 40% → `#FF8F2B`, text `#1C1305`, rim `#FFE6C4` 80%, inner highlight white 75%, glow `#FF8F2B` 45% blur 26 offset 8. Two lines: the name, monospaced semibold 8 pt, tracking 0.4, 80%; the value, monospaced semibold 13 pt, tabular. A mark shows as a 6 pt monospaced tag in the key's top-right corner. Pressed: scale 0.92 with a spring (response 0.34, damping 0.55); no spring with Reduce Motion.
- **Touch:** a drag that starts on the ring turns the dial through `ControlsModel.dragged(byDegrees:)`; the velocity at lift comes from the last 80 ms of movement. A `TimelineView(.animation)` calls `model.tick(seconds:)` only while coasting. A tap on a key lights it. When the layout changes mid-drag, call `dragCancelled()`.
- **Accessibility:** the dial is one adjustable element, label "<key name> dial", value the selected stop's spoken form ("one sixtieth of a second", "ISO 400", "5200 kelvin", "autofocus", "automatic"); increment and decrement call `step(±1)`. Each key is a button, label its full name, value its value and mark ("ISO, 100, automatic"); a lit key has the selected trait.
- Reduce Transparency and Increase Contrast as in Global Constraints.

- [ ] **Step 1: Write the failing tests**

```swift
import XCTest
import LatitudeKit
@testable import Latitude2

final class ControlStyleTests: XCTestCase {
    func testTurnIsTheSignedAngleAboutTheCentreWrapped() {
        let c = CGPoint(x: 200, y: 800)
        XCTAssertEqual(ControlStyle.turn(from: CGPoint(x: 200, y: 600), to: CGPoint(x: 400, y: 800), about: c), 90, accuracy: 1e-6)
        XCTAssertEqual(ControlStyle.turn(from: CGPoint(x: 400, y: 800), to: CGPoint(x: 200, y: 600), about: c), -90, accuracy: 1e-6)
        XCTAssertEqual(ControlStyle.turn(from: CGPoint(x: 1, y: 801), to: CGPoint(x: 1, y: 799), about: c), 0.576, accuracy: 0.01)   // across the ±180 seam: small, not 359
        XCTAssertEqual(ControlStyle.turn(from: c, to: c, about: c), 0)
    }
    func testOnlyTheRingTakesTheDrag() {
        let L = CameraLayout.resolve(size: CGSize(width: 402, height: 874), safe: Insets(top: 62, bottom: 34))
        let c = L.dialCentre, R = L.dialRadius
        XCTAssertTrue(ControlStyle.isOnRing(CGPoint(x: c.x, y: c.y - R + 20), layout: L))
        XCTAssertFalse(ControlStyle.isOnRing(CGPoint(x: L.keys[2].midX, y: L.keys[2].midY), layout: L))
        XCTAssertFalse(ControlStyle.isOnRing(CGPoint(x: L.lens.midX, y: L.lens.midY), layout: L))
        XCTAssertFalse(ControlStyle.isOnRing(CGPoint(x: c.x, y: c.y - R - 40), layout: L))
        XCTAssertFalse(ControlStyle.isOnRing(L.frame.origin, layout: L))
    }
    func testMarks() {
        XCTAssertEqual(ControlStyle.markText(.auto), "AUTO"); XCTAssertEqual(ControlStyle.markText(.held), "HELD")
        XCTAssertEqual(ControlStyle.markText(.fixed), "FIXED"); XCTAssertNil(ControlStyle.markText(.none))
    }
}
```

- [ ] **Step 2:** Run them and see them fail.
- [ ] **Step 3:** Implement the style helpers, the views, and put them on the screen in place of the placeholders.
- [ ] **Step 4:** Run the app test command. Expected: 3 new tests pass, nothing else breaks.
- [ ] **Step 5:** With the synthetic feed, take screenshots on the Duo simulator (folded, unfolded both hands), the iPhone 17e and the iPhone 18 Pro, upright and sideways, each with a different key lit and the dial on a manual value, into `design/screens/latitude-2/phase-2b/`. Open `design/latitude-2-depth.html` in a browser beside them and compare the dial, the keys and their lit state. List every visible difference in the report.
- [ ] **Step 6:** Commit — `Latitude 2: the dial and keys, drawn and working`

---

### Task 8: The lens release

**Files:**
- Create: `Latitude2/App/Controls/LensView.swift`
- Modify: `Latitude2/App/Viewfinder/ViewfinderRenderer.swift`, `Latitude2/App/Viewfinder/ViewfinderView.swift`
- Modify: `Latitude2/App/Screen/CameraScreen.swift`
- Test: `Latitude2/Tests/ViewfinderRendererTests.swift` (add), `Latitude2/Tests/LensViewTests.swift`

**Interfaces:**
- Produces: `struct LensView: View { init(model: ControlsModel, renderer: ViewfinderRenderer, layout: CameraLayout) }`; `enum LensTouch { static func phase(start: CGPoint, now: CGPoint, lens: CGRect) -> Phase; enum Phase { case resting, slidOff } }` (resting while the finger is within the lens rectangle grown by 24 pt); and on the renderer `func drawLoupe(into target: MTLTexture, present: @escaping @Sendable () -> Void) -> Bool`, which draws the centre of the last linear frame, one seventh of its width and height, through the same render graph into a second small Metal layer.
- **The lens, back to front:** a socket of diameter lens + 14: radial gradient `#08080A` to 60% then `#1E2026`, inner shadows (black 95% blur 12 offset 5; white 30% 1 pt at the bottom edge). The orb: the live magnified centre clipped to a circle; rims white 90% 2.5 pt and white 22% at 4 pt; drop shadow black 55% blur 30 offset 14; glare: radial white 75% → 8% at 34% → clear at 52%, centred at 32% / 24%; a warm reflection, radial amber `#FFAB4A` 50% → clear, centred at 60% / 110%; inner shadows black 45% blur 16 offset −8 and white 60% blur 3 offset 2. Resting (finger down): scale 0.9 with the keys' spring, drop shadow blur 12 offset 4, and a thin amber ring. Refused: the rims turn red `#E23E30` and the sentence in `model.lensIsRefusing` shows above the dial.
- **Touch:** finger down → `model.lensRested()`; finger up inside → `model.lensLifted(fired: true)` and the picture flashes black (opacity 1 between 15% and 55% of 0.3 s; with Reduce Motion a single 0.1 s dim to 40%); finger slid off → `lensLifted(fired: false)`.
- The loupe draws at most 15 times a second and never when the renderer is busy with the main picture.
- Accessibility: a button, label "Shutter release", hint "Rest to lock exposure and focus. Lift to shoot.", value "locked" while resting; a double tap fires.

- [ ] **Step 1: Write the failing tests**

```swift
// LensViewTests.swift
import XCTest
@testable import Latitude2

final class LensViewTests: XCTestCase {
    func testAFingerNearTheLensIsRestingAndFarAwayHasSlidOff() {
        let lens = CGRect(x: 169, y: 762, width: 64, height: 64)
        XCTAssertEqual(LensTouch.phase(start: CGPoint(x: 201, y: 794), now: CGPoint(x: 210, y: 800), lens: lens), .resting)
        XCTAssertEqual(LensTouch.phase(start: CGPoint(x: 201, y: 794), now: CGPoint(x: 150, y: 794), lens: lens), .resting)     // within 24 pt of the edge
        XCTAssertEqual(LensTouch.phase(start: CGPoint(x: 201, y: 794), now: CGPoint(x: 120, y: 794), lens: lens), .slidOff)
    }
}
// added to ViewfinderRendererTests.swift
    func testTheLoupeShowsTheCentreOfTheLastFrame() throws {
        // A frame that is black except for a white centre ninth: the loupe must come out bright, the corners of the main picture dark.
        let gpu = try GPU.shared(), r = try ViewfinderRenderer(gpu: gpu), main = try target(gpu, 126, 126), loupe = try target(gpu, 32, 32)
        var recipe = Recipe.neutral; recipe.film.grain = 0; r.recipe = recipe
        let drawn = expectation(description: "main"); XCTAssertTrue(r.draw(try centreLitFrame(126, 126), into: main) { drawn.fulfill() }); wait(for: [drawn], timeout: 5)
        let done = expectation(description: "loupe"); XCTAssertTrue(r.drawLoupe(into: loupe) { done.fulfill() }); wait(for: [done], timeout: 5)
        var px = [UInt8](repeating: 0, count: 32 * 32 * 4)
        loupe.getBytes(&px, bytesPerRow: 32 * 4, from: MTLRegionMake2D(0, 0, 32, 32), mipmapLevel: 0)
        XCTAssertGreaterThan(px[(16 * 32 + 16) * 4 + 1], 200); XCTAssertGreaterThan(px[(2 * 32 + 2) * 4 + 1], 200)      // the whole loupe is inside the lit centre
    }
    func testTheLoupeBeforeAnyFrameDrawsNothing() throws {
        let gpu = try GPU.shared(), r = try ViewfinderRenderer(gpu: gpu), loupe = try target(gpu, 32, 32)
        XCTAssertFalse(r.drawLoupe(into: loupe) { XCTFail("nothing to present") })
    }
```
  (`centreLitFrame(w, h)` is a test helper beside `greyFrame`: BGRA, zero everywhere except the middle third in each direction at 255.)

- [ ] **Step 2:** Run them and see them fail.
- [ ] **Step 3:** Implement the loupe pass (the render graph's `frame:` parameter places a region; keep the renderer's lock discipline: no lock held across GPU calls, logging or callbacks), then the view and its touch.
- [ ] **Step 4:** Run the app test command. Expected: 3 new tests pass.
- [ ] **Step 5:** Screenshots as in Task 7, with the lens at rest and held; compare with the mockup's lens; list differences.
- [ ] **Step 6:** Commit — `Latitude 2: the lens release — a live loupe that locks and fires`

---

### Task 9: The readings come alive, and the layers have depth

**Files:**
- Modify: `Latitude2/App/Screen/CameraScreen.swift`
- Create: `Latitude2/App/Controls/Tilt.swift`
- Test: `Latitude2/Tests/CameraScreenTests.swift` (add), `Latitude2/Tests/TiltTests.swift`

**Interfaces:**
- Produces: `enum Tilt { static func offset(roll: Double, pitch: Double, depth: Double) -> CGSize }` — the parallax for a layer at `depth` (picture 0, readings 40, status 70, dial 100, keys 140, lens 190): `nx = clamp(roll / 0.35, −1…1)`, `ny = clamp(pitch / 0.35, −1…1)` (radians from the pose when the screen appeared), offset `(nx × depth × 0.09, ny × depth × 0.09)` points; and `@MainActor @Observable final class TiltSource { var roll: Double; var pitch: Double; func start(); func stop() }` over CoreMotion device motion at 30 Hz, silent where there is no motion hardware.
- The reading block shows `model.exposureFigure` (replacing the fixed "0.0") and, under it, `model.exposureWords` then the lost line. The status pill shows `model.notice` when there is one. `ScreenText.exposure` is removed.
- Each layer is offset by `Tilt.offset` for its depth; none with Reduce Motion; the motion source stops in the background. Offsets never move a control's touch target by more than 6 pt (clamp), so the layout's no-overlap rules still hold.

- [ ] **Step 1: Write the failing tests**

```swift
// TiltTests.swift
import XCTest
@testable import Latitude2

final class TiltTests: XCTestCase {
    func testNearerLayersMoveMoreAndThePictureDoesNot() {
        XCTAssertEqual(Tilt.offset(roll: 0.35, pitch: 0, depth: 0), .zero)
        XCTAssertEqual(Tilt.offset(roll: 0.35, pitch: 0, depth: 100).width, 9, accuracy: 1e-9)
        XCTAssertEqual(Tilt.offset(roll: 0.35, pitch: -0.175, depth: 190).height, -8.55, accuracy: 1e-9)
    }
    func testItIsClampedAndSafeForNonsense() {
        XCTAssertEqual(Tilt.offset(roll: 9, pitch: -9, depth: 100), CGSize(width: 9, height: -9))
        XCTAssertEqual(Tilt.offset(roll: .nan, pitch: .infinity, depth: 100), .zero)
    }
}
```
  and in `CameraScreenTests.swift`, a test that `ScreenText.reading(lost:)` is unchanged and that the figure formatting lives in the model (`ControlsModelTests` covers the values).

- [ ] **Step 2:** Run them and see them fail.
- [ ] **Step 3:** Implement.
- [ ] **Step 4:** Run the app test command. Expected: the new tests pass.
- [ ] **Step 5:** Commit — `Latitude 2: live exposure figure, and layers that move with the hand`

---

### Task 10: The Camera Control button

**Files:**
- Create: `Latitude2/App/Controls/CameraControlButton.swift`
- Modify: `Latitude2/App/Camera/CameraFeed.swift`, `Latitude2/App/Controls/ControlsModel.swift`
- Test: `Latitude2/Tests/CameraControlButtonTests.swift`

**Interfaces:**
- Produces: `struct ButtonLadder: Equatable { var title: String; var symbol: String; var labels: [String]; var selected: Int }`; `extension ControlsModel { var buttonLadder: ButtonLadder { get } }` (the lit key's ladder: titles "Shutter", "ISO", "Aperture", "Focus", "White Balance"; symbols `timer`, `camera.aperture`, `f.cursive`, `scope`, `thermometer.medium`); and a bridge that keeps one `AVCaptureIndexPicker` on the session in step with it.
- Rules from the current app's hard-won experience (`LatitudeCam/Sources/CameraControls.swift`, read it): check `supportsControls`, `maxControlsCount`, `canAddControl`; set the action queue **before** `selectedIndex` (the wrong order crashes); all session changes on the session queue; the picker is replaced when the lit key or its ladder changes, not on every value change.
- Sliding the picker calls `model.step(to:)`'s equivalent so the dial, the keys and the haptics follow with the same ticks. A press of the button (`AVCaptureEventInteraction` on the screen's view) does what lifting from the lens does. On phones without the button nothing is added and nothing is shown.

- [ ] **Step 1: Write the failing tests**

```swift
import XCTest
import LatitudeKit
@testable import Latitude2

@MainActor final class CameraControlButtonTests: XCTestCase {
    final class Quiet: FeelPlayer { func play(_ f: ControlFeel) {} }
    func testTheButtonFollowsTheLitKey() async throws {
        let cam = SyntheticFeed(); cam.start(); defer { cam.stop() }
        let m = ControlsModel(camera: cam, feel: Quiet(), reduceMotion: { false }); try await Task.sleep(for: .milliseconds(300))
        XCTAssertEqual(m.buttonLadder.title, "Shutter"); XCTAssertEqual(m.buttonLadder.labels.first, "A"); XCTAssertEqual(m.buttonLadder.selected, 0)
        m.step(4); XCTAssertEqual(m.buttonLadder.selected, 4); XCTAssertEqual(m.buttonLadder.labels[4], "1/60")
        m.light(.whiteBalance); XCTAssertEqual(m.buttonLadder.title, "White Balance"); XCTAssertEqual(m.buttonLadder.labels.last, "A")
    }
    func testAFixedApertureOffersOneChoice() async throws {
        let cam = SyntheticFeed(); cam.start(); defer { cam.stop() }
        let m = ControlsModel(camera: cam, feel: Quiet(), reduceMotion: { false }); try await Task.sleep(for: .milliseconds(300))
        m.light(.aperture); XCTAssertEqual(m.buttonLadder.labels, ["ƒ1.8"])
    }
}
```

- [ ] **Step 2:** Run them and see them fail.
- [ ] **Step 3:** Implement.
- [ ] **Step 4:** Run the app test command. Expected: 2 new tests pass. The bridge itself is exercised on the phone in Task 12.
- [ ] **Step 5:** Commit — `Latitude 2: the Camera Control button turns the dial and fires the lens`

---

### Task 11: The finish gate

**Files:** changes under `Latitude2/App/Controls/` and `Latitude2/App/Screen/` only; screenshots in `design/screens/latitude-2/phase-2b/`.

This task exists because "it works" is not the bar. The owner's words: the controls must not look like "a basic design"; they must be "polished and best design one could ever have".

- [ ] **Step 1:** Install the build on the owner's Duo and capture the real screen (`xcrun devicectl device capture screenshot`, inner display by its unique id from `devicectl device info displays`) folded and unfolded, with the phone pointed at a neutral wall. Simulator screenshots for the other phones. Screens of the owner's surroundings are deleted after viewing and never committed.
- [ ] **Step 2:** A design reviewer (a separate agent, not the builder) compares each screen with the mockup and with the bar above, and writes findings under five heads: depth and light (do the collar, keys and lens read as glass and metal with a consistent light from above?), type and numerals (weight, tracking, alignment on the ring, nothing clipped), colour (amber only where the rules allow; lit state unmistakable), motion and feel (described from the code and a screen recording: detents, flick, springs, the flash), and coherence across folded, unfolded, sideways and small. Each finding names the screen, the element and the change wanted.
- [ ] **Step 3:** The builder fixes every finding the controller rules in scope. Repeat Steps 1 to 3 at most three times; anything left is listed for the owner with the reviewer's reason.
- [ ] **Step 4:** Commit — `Latitude 2: controls finish pass` (one commit per round).

---

### Task 12: On the Duo

- [ ] **Step 1:** Build, install, launch with the console attached. Record frames per second, dropped frames and GPU time with the loupe running; the target stays under 8 ms.
- [ ] **Step 2:** Ask the owner to check and record each answer: every key lights and the dial sets it; the picture gets darker and lighter with the shutter and the figure follows; ISO shows AUTO on the main camera and the dial stops there; aperture turns if the lens allows; focus pulls from near to far and AF returns it; white balance warms and cools; the detents can be felt and whole stops feel firmer; a flick coasts and the ends feel like a wall; resting on the lens locks and lifting snaps; the Camera Control button turns the dial; folded, unfolded, turned and with each hand; VoiceOver can set a value.
- [ ] **Step 3:** Ten minutes of use: memory flat, phone not unusually warm.

## What this plan leaves out, on purpose

| Left out | Where it comes |
|---|---|
| Saving a photograph; the roll and frame count; the match figure; RAW metering and the sensor's own limit | Plan 2C |
| Shutter speeds longer than 1/30 | Plan 2C (the viewfinder holds 30 frames a second) |
| White balance tint and the grey-card reading | Plan 2C |
| Focus distances in metres; focus peaking | Needs calibration data; a later plan |
| Lens choice and zoom | Needs a design round with the owner first |
| Films other than Neutral | Phase 3 |
| A haptics and sound setting | Phase 4 (settings) |

## Outcome (2026-12-03)

Built on branch `latitude-2/phase-2b` (from `latitude-2/phase-2a`), ending at b6067f7. Every task reviewed; a whole-branch review and a three-round design gate passed; 161 package tests and 64 app tests pass. The owner tried it on the iPhone Duo: "Tried it, all good".

Changes from this plan, decided during the build:
- The exposure command carries `ExposureSetting { automatic, held, value }` per value, so the command alone says what the camera must do.
- Focus between its ends reads as a position 1–19 (10 = middle); the ring prints only NEAR, 10, FAR and AF.
- The loupe magnifies 4× on screen (the plan's "one seventh" gave about 1.1×).
- While the lens rest holds the camera, the dial refuses for every key except white balance.
- The picture never sits under the status pill or the dial (owner's decision); the reading and meter sit wholly on or wholly off the picture.
- Keys grow with a large dial (56×50 on the unfolded Duo); a flick coasts down to 20°/s before settling.

Carried forward:
- A key the camera refuses stays on automatic until the camera's limits change.
- Not yet felt or heard on hardware beyond the owner's check: VoiceOver, Reduce Motion, the red refused-lens state.
- Tune by eye: a soft light patch near the lens on the unfolded Duo.
- Plan 2C: capture of every layer into the negative store and Photos, the roll, the match figure, RAW metering, shutter speeds longer than 1/30, white-balance tint and the grey card.
