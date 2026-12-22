import XCTest
import LatitudeKit
@testable import Latitude2

@MainActor final class ControlsModelTests: XCTestCase {
    private var saved: UserDefaults?
    override func setUp() async throws { saved = Preferences.defaults; Preferences.defaults = UserDefaults(suiteName: UUID().uuidString)! }
    override func tearDown() async throws { if let saved { Preferences.defaults = saved } }
    final class Feels: FeelPlayer { var played: [ControlFeel] = []; func play(_ f: ControlFeel) { played.append(f) } }
    private func make(refuseISO: Bool = false) -> (ControlsModel, SyntheticFeed, Feels) {
        let cam = SyntheticFeed(refusesLockedISO: refuseISO); cam.start(); let feels = Feels()
        return (ControlsModel(camera: cam, feel: feels, reduceMotion: { false }), cam, feels)
    }
    private func wait() async throws { try await Task.sleep(for: .milliseconds(300)) }

    func testItStartsAutomaticAndShowsLiveValuesWithAutoMarks() async throws {
        let (m, cam, _) = make(); defer { cam.stop() }; try await wait()
        XCTAssertEqual(m.keys.map(\.name), ["Shutter", "ISO", "Aperture", "Focus", "White balance", "Exposure", "Tint"])
        XCTAssertEqual(m.keys[0], KeyFace(name: "Shutter", value: "1/60", mark: .auto, isLit: true))
        XCTAssertEqual(m.keys[1].value, "100"); XCTAssertEqual(m.keys[1].mark, .auto)
        XCTAssertEqual(m.keys[2], KeyFace(name: "Aperture", value: "ƒ1.8", mark: .fixed, isLit: false))
        XCTAssertEqual(m.keys[3].value, "AF"); XCTAssertEqual(m.ev, "EV 0")
    }
    func testATurnStartsFromTheValueInUseAndSetsTheCamera() async throws {
        let (m, cam, feels) = make(); defer { cam.stop() }; try await wait()
        XCTAssertEqual(m.position(.shutter), Double(m.dial.ladders[.shutter]!.index(nearest: 1.0 / 60)), accuracy: 1e-6)   // the ring follows the camera
        m.step(1); XCTAssertEqual(m.dial.stop.label, "1/80")                   // one stop from 1/60, not from the end of the scale
        m.step(3); try await wait()
        XCTAssertEqual(m.keys[0].value, "1/160"); XCTAssertEqual(m.keys[0].mark, KeyMark.none)
        XCTAssertEqual(cam.readback.shutter, 1.0 / 160, accuracy: 1e-6)
        XCTAssertEqual(m.keys[1].mark, .held)                             // this camera cannot leave ISO automatic beside a set shutter
        XCTAssertEqual(m.ev, "EV −1⅓"); XCTAssertTrue(m.showsMeter)
        XCTAssertEqual(feels.played.count, 4)
        m.step(-99); XCTAssertNotNil(m.dial.stop.value)                        // the end is a wall: only A goes back to automatic
        m.toggleAutomatic(.shutter); XCTAssertTrue(m.isAutomatic(.shutter)); XCTAssertEqual(feels.played.last, .autoStop); XCTAssertFalse(m.showsMeter)
    }
    func testALitAHoldsTheValueInUse() async throws {
        let (m, cam, _) = make(); defer { cam.stop() }; try await wait()
        m.toggleAutomatic(.iso); XCTAssertEqual(m.dial.stop(for: .iso).label, "100"); XCTAssertFalse(m.isAutomatic(.iso))
        m.toggleAutomatic(.iso); XCTAssertTrue(m.isAutomatic(.iso))
    }
    func testATouchWithoutATurnChangesNothing() async throws {
        let (m, cam, _) = make(); defer { cam.stop() }; try await wait()
        m.dragBegan(); m.dragged(byDegrees: 0); m.dragEnded(velocity: 0); XCTAssertTrue(m.isAutomatic(.shutter))
    }
    func testKelvinAndTintAreTakenOverTogetherAndGoBackTogether() async throws {
        let (m, cam, _) = make(); defer { cam.stop() }; try await wait()
        m.show(.whiteBalance); m.light(.tint); m.step(5); try await wait()
        XCTAssertEqual(cam.readback.kelvin, 5500, accuracy: 1); XCTAssertEqual(cam.readback.tint, 10, accuracy: 1e-6)
        m.light(.whiteBalance); m.step(2); try await wait()
        XCTAssertEqual(cam.readback.kelvin, 5700, accuracy: 1); XCTAssertEqual(cam.readback.tint, 10, accuracy: 1e-6)
        m.toggleAutomatic(.whiteBalance); try await wait()
        XCTAssertEqual(cam.readback.tint, 0); XCTAssertEqual(m.dial.stop(for: .tint).value, 0)
    }
    func testAValueTappedBringsItsRingAndPro() {
        let (m, _, _) = spied()
        m.isPro = false; XCTAssertEqual(m.lit, .exposure)
        m.show(.focus); XCTAssertTrue(m.isPro); XCTAssertEqual(m.rings, .focus); XCTAssertEqual(m.lit, .focus)
        m.show(.whiteBalance); XCTAssertEqual(m.rings, .white); m.show(.iso); XCTAssertEqual(m.rings, .main); XCTAssertEqual(m.lit, .iso)
        m.show(.focus); m.isPro = false; XCTAssertEqual(m.rings, .main); XCTAssertEqual(m.lit, .exposure)
    }
    func testATapOnThePictureHandsASetFocusBackAndNothingElse() async throws {
        let (m, cam, _) = make(); defer { cam.stop() }; try await wait()
        m.show(.iso); m.step(3); m.show(.focus); m.step(5); XCTAssertFalse(m.isAutomatic(.focus))
        m.focusesByTap(); XCTAssertTrue(m.isAutomatic(.focus)); XCTAssertFalse(m.isAutomatic(.iso))
    }
    func testLightingAKeyClicksAndTheDialThenSetsThatKey() async throws {
        let (m, cam, feels) = make(); defer { cam.stop() }; try await wait()
        m.light(.whiteBalance); XCTAssertEqual(feels.played, [.keyClick]); XCTAssertTrue(m.keys[4].isLit); XCTAssertFalse(m.keys[0].isLit)
        m.step(-10); try await wait()
        XCTAssertEqual(m.keys[4].mark, KeyMark.none); XCTAssertEqual(cam.readback.kelvin, 4500, accuracy: 1)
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
        XCTAssertEqual(m.refusal, "This lens's aperture is fixed at ƒ1.8.")
    }
    func testApertureVariesOnlyWithMoreThanOneStop() {
        XCTAssertFalse(spied().0.dial.ladders[.aperture]?.autoIndex != nil)
        let spy = Spy(); spy.limits.apertureStops = [1.4, 2, 2.8, 4]; spy.limits.abilities.hasVariableAperture = true
        let m = ControlsModel(camera: spy, feel: Feels(), reduceMotion: { false })
        XCTAssertTrue(m.dial.ladders[.aperture]?.autoIndex != nil)
        m.light(.aperture); m.step(2); XCTAssertEqual(m.keys[ControlKey.aperture.rawValue].value, "ƒ2")
        spy.onLimits?(CameraLimits(abilities: spy.limits.abilities, shutterFastest: 1.0 / 8000, shutterSlowest: 1.0 / 30, isoLowest: 32,
                                   isoHighest: 6400, apertureStops: [2.2, 2.2], kelvinCoolest: 2800, kelvinWarmest: 8400, canSetFocus: true))
        XCTAssertFalse(m.dial.ladders[.aperture]?.autoIndex != nil, "one stop twice is still one stop")
    }
    func testAKeyIsFeltOnceAndAStoppedCoastLetsTheValueGo() async throws {
        let (m, cam, feels) = make(); defer { cam.stop() }; try await wait()
        m.press(); m.show(.focus)
        XCTAssertEqual(feels.played, [.keyClick])
        m.show(.shutter); m.dragBegan(); m.dragged(byDegrees: 12); m.dragEnded(velocity: 3000)
        XCTAssertTrue(m.dial.isCoasting); XCTAssertTrue(m.isTurning)
        m.toggleAutomatic(.shutter)
        XCTAssertFalse(m.dial.isCoasting)
        try await Task.sleep(for: .milliseconds(1100))
        XCTAssertFalse(m.isTurning)
    }
    func testTurningRaisesTheValueChipUntilShortlyAfterTheLastStep() async throws {
        let (m, cam, _) = make(); defer { cam.stop() }; try await wait()
        XCTAssertFalse(m.isTurning); XCTAssertNil(m.refusal)
        m.step(1); XCTAssertTrue(m.isTurning)
        m.dragBegan(); try await Task.sleep(for: .milliseconds(1000)); XCTAssertTrue(m.isTurning)   // held while a finger is on the dial
        m.dragEnded(velocity: 0); try await Task.sleep(for: .milliseconds(1200)); XCTAssertFalse(m.isTurning)
    }
    func testRestingOnTheLensLocksAndLiftingSnaps() async throws {
        let (m, cam, feels) = make(); defer { cam.stop() }; try await wait()
        m.lensRested(); try await wait(); XCTAssertTrue(m.isLocked); XCTAssertTrue(cam.readback.isLocked)
        m.lensLifted(fired: true); try await wait()
        XCTAssertFalse(m.isLocked); XCTAssertEqual(feels.played, [.lockBump, .shutterSnap]); XCTAssertNil(m.notice)
        XCTAssertFalse(cam.readback.isLocked)
    }
    func testAFiredLiftShowsWhatTheCaptureSays() async throws {
        let (m, cam, _) = make(); defer { cam.stop() }; try await wait()
        var results: [CaptureResult] = [.saved(frame: 7), .savedNotInPhotos(frame: 8, why: "Photos access is off."), .notSaved("Storage is full.")]
        m.onFire = { results.removeFirst() }
        for expected in ["Saved 07", "Photos access is off", "Storage is full"] {
            m.lensRested(); m.lensLifted(fired: true); try await wait()
            XCTAssertEqual(m.notice, expected)
        }
        m.frameLabel = { Roll(stockID: "neutral-200", startedAt: Date(), length: 36).frameLabel($0) }
        m.onFire = { .saved(frame: 7) }; m.lensRested(); m.lensLifted(fired: true); try await wait()
        XCTAssertEqual(m.notice, "Saved 07/36")
        XCTAssertFalse(cam.readback.isLocked)
    }
    func testACaptureStillBeingTakenKeepsTheCameraHeld() async throws {
        let (m, cam, _) = make(); defer { cam.stop() }; try await wait()
        m.onFire = { try? await Task.sleep(for: .milliseconds(600)); return .saved(frame: 1) }
        m.lensRested(); m.lensLifted(fired: true)                                  // the first capture takes 600 ms
        m.onFire = { .saved(frame: 2) }
        m.lensRested(); m.lensLifted(fired: true); try await wait()                // the second returns at once
        XCTAssertEqual(m.notice, "Saved 02"); XCTAssertTrue(cam.readback.isLocked)   // the first is still being taken
        XCTAssertTrue(m.isCapturing)
        try await Task.sleep(for: .milliseconds(600))
        XCTAssertEqual(m.notice, "Saved 01"); XCTAssertFalse(cam.readback.isLocked)
        XCTAssertFalse(m.isCapturing)
    }
    func testASlidOffLiftDoesNotCallTheCapture() async throws {
        let (m, cam, _) = make(); defer { cam.stop() }; try await wait()
        var calls = 0; m.onFire = { calls += 1; return .saved(frame: 1) }
        m.lensRested(); m.lensLifted(fired: false); try await wait()
        XCTAssertEqual(calls, 0); XCTAssertNil(m.notice)
    }
    func testTheLensRefusesWhileTheCaptureCannotShoot() async throws {
        let (m, cam, feels) = make(); defer { cam.stop() }; try await wait()
        m.shootingRefusal = { "Storage is full." }
        XCTAssertEqual(m.lensIsRefusing, "Storage is full.")
        m.lensRested(); XCTAssertFalse(m.isLocked); XCTAssertEqual(feels.played, [.refused])
        m.shootingRefusal = { nil }; XCTAssertNil(m.lensIsRefusing)
        m.lensRested(); XCTAssertTrue(m.isLocked)
    }
    func testOnlyALiftThatFiresCountsAShot() async throws {
        let (m, cam, _) = make(); defer { cam.stop() }; try await wait()
        m.lensRested(); m.lensLifted(fired: true); XCTAssertEqual(m.shots, 1)
        m.lensRested(); m.lensLifted(fired: false); XCTAssertEqual(m.shots, 1)        // slid off
        m.lensLifted(fired: true); XCTAssertEqual(m.shots, 1)                          // a lift with no rest before it
    }
    func testTheLensRestMarksOnlyAutomaticValuesHeld() async throws {
        let (m, cam, _) = make(); defer { cam.stop() }; try await wait()
        m.step(3); try await wait()
        m.lensRested()
        XCTAssertEqual(m.keys[3].mark, .auto)                                           // asked, not yet reported held
        try await wait()
        XCTAssertEqual(m.keys[0].mark, .none)                                           // a set shutter is held already: no word for it
        XCTAssertEqual(m.keys[3].mark, .held)                                           // autofocus, held where it is
        XCTAssertEqual(m.keys[4].mark, .auto)                                           // white balance is not locked by the rest
    }
    func testWhileTheLensRestsExposureAndFocusRefuseToTurnButWhiteBalanceTurns() async throws {
        let (m, cam, feels) = make(); defer { cam.stop() }; try await wait()
        m.lensRested(); try await wait(); feels.played = []
        m.step(3)
        XCTAssertEqual(m.dial.stop.label, "A"); XCTAssertEqual(feels.played, [.refused])
        m.dragBegan(); m.dragged(byDegrees: 30); m.dragged(byDegrees: 30); m.dragEnded(velocity: 0)
        XCTAssertEqual(m.dial.stop.label, "A"); XCTAssertEqual(feels.played, [.refused, .refused])   // once per gesture
        m.light(.whiteBalance); m.step(-1)
        XCTAssertEqual(m.dial.stop.label, "5400K"); XCTAssertEqual(feels.played.last == .refused, false)
    }
    func testRestingStopsACoastInProgress() async throws {
        let (m, cam, _) = make(); defer { cam.stop() }; try await wait()
        m.dragBegan(); m.dragged(byDegrees: 2); m.dragEnded(velocity: 1500); XCTAssertTrue(m.dial.isCoasting)
        m.lensRested(); XCTAssertFalse(m.dial.isCoasting)
        let label = m.dial.stop.label; m.tick(seconds: 1.0 / 60); XCTAssertEqual(m.dial.stop.label, label)
    }
    func testACameraThatCannotSetAShutterKeepsTheShutterOnAuto() async throws {
        let (m, cam, feels) = make(refuseISO: true); defer { cam.stop() }; try await wait()
        m.step(3)
        XCTAssertEqual(m.dial.stop.label, "A"); XCTAssertEqual(m.keys[0].mark, .auto); XCTAssertEqual(feels.played, [.wall])
    }
    func testAValueTheCameraRefusesGoesBackToAutomatic() {
        let (m, spy, feels) = spied()
        m.step(3); XCTAssertNotEqual(m.dial.stop.label, "A")
        spy.onRefused?(.shutter)
        XCTAssertEqual(m.dial.stop.label, "A"); XCTAssertEqual(feels.played.last, .refused); XCTAssertEqual(spy.exposures.last, .automatic)
    }
    func testARefusedRestDoesNotCountAShot() {
        let (m, _, _) = spied()                                                          // the camera has not reported: it refuses
        m.lensRested(); m.lensLifted(fired: true); XCTAssertEqual(m.shots, 0)
    }
    func testSlidingOffTheLensDoesNotFire() async throws {
        let (m, cam, feels) = make(); defer { cam.stop() }; try await wait()
        m.lensRested(); m.lensLifted(fired: false)
        XCTAssertEqual(feels.played, [.lockBump]); XCTAssertNil(m.notice)
    }
    func testADragCancelledByRotationKeepsTheValue() async throws {
        let (m, cam, feels) = make(); defer { cam.stop() }; try await wait()
        m.dragBegan(); m.dragged(byDegrees: 8); m.dragCancelled()
        XCTAssertEqual(m.dial.stop.label, "1/80"); XCTAssertEqual(m.dial.turn, 0); XCTAssertEqual(feels.played, [.tick])
    }
    /// A phone-like camera that records what it is told and never reports.
    final class Spy: CameraControl {
        var limits = CameraLimits(abilities: ExposureAbilities(canLockISO: true, canSetShutterWithAutoISO: false, hasVariableAperture: false),
                                  shutterFastest: 1.0 / 8000, shutterSlowest: 1.0 / 30, isoLowest: 32, isoHighest: 6400,
                                  apertureStops: [1.78], kelvinCoolest: 2800, kelvinWarmest: 8400, canSetFocus: true)
        var onLimits: (@MainActor (CameraLimits) -> Void)?
        var onReadback: (@MainActor (CameraReadback) -> Void)?
        var onRefused: (@MainActor (ControlKey) -> Void)?
        var exposures: [ExposureCommand] = [], focuses: [Double?] = [], kelvins: [Double?] = [], tints: [Double] = [], measured: [SIMD3<Double>] = [], measureResult: (kelvin: Double, tint: Double)?
        func setExposure(_ command: ExposureCommand) { exposures.append(command) }
        var biases: [Double] = []
        func setBias(_ stops: Double) { biases.append(stops) }
        func setFocus(lensPosition: Double?) { focuses.append(lensPosition) }
        func setWhiteBalance(kelvin: Double?, tint: Double) { kelvins.append(kelvin); tints.append(tint) }
        /// While true, `measureWhite` waits until the test calls `release`.
        var suspends = false
        var waiting: [CheckedContinuation<(kelvin: Double, tint: Double)?, Never>] = []
        func measureWhite(centre: SIMD3<Double>) async -> (kelvin: Double, tint: Double)? {
            measured.append(centre)
            guard suspends else { return measureResult }
            return await withCheckedContinuation { waiting.append($0) }
        }
        func release(_ index: Int, _ result: (kelvin: Double, tint: Double)?) { waiting[index].resume(returning: result) }
        var locks: [Bool] = []
        func setLocked(_ locked: Bool) { locks.append(locked) }
    }
    private func reading(shutter: Double) -> CameraReadback {
        CameraReadback(shutter: shutter, iso: 100, aperture: 1.78, lensPosition: 0.5, kelvin: 5500, meterOffset: 0, isLocked: false)
    }
    func testExposureStepsInThirdsAndStopsAtThree() {
        let (m, spy, feels) = spied()
        m.isPro = false; feels.played = []
        m.step(1); XCTAssertEqual(m.bias, 1.0 / 3, accuracy: 1e-9); XCTAssertEqual(spy.biases.last ?? 0, 1.0 / 3, accuracy: 1e-9)
        m.step(20); XCTAssertEqual(m.bias, 3); XCTAssertEqual(feels.played.last, .wall)
        m.step(-30); XCTAssertEqual(m.bias, -3); XCTAssertEqual(spy.biases.last, -3)
        m.toggleAutomatic(.exposure); XCTAssertEqual(m.bias, 0); XCTAssertEqual(spy.biases.last, 0)
        m.step(3); m.isPro = true; XCTAssertEqual(m.bias, 1)                      // compensation carries into Pro
        m.isPro = false; XCTAssertEqual(m.bias, 0)                                // Pro off is the reset
    }
    func testTheSlowestStopIsSentAsTheLongExposureNotClamped() {
        let (m, spy, _) = spied(slowest: 1)
        m.select(index: 1)
        guard case let .manual(shutter, _, _)? = spy.exposures.last else { return XCTFail("no manual command") }
        XCTAssertEqual(shutter, .value(1.0))
    }
    func testAShutterOfASecondShowsExposingUntilTheStillIsTaken() async throws {
        let (m, spy, _) = spied(slowest: 1)
        spy.onReadback?(reading(shutter: 1))
        m.onFire = { try? await Task.sleep(for: .milliseconds(200)); return .saved(frame: 1) }
        m.lensRested(); m.lensLifted(fired: true)
        XCTAssertEqual(m.exposingSeconds, 1)
        try await Task.sleep(for: .milliseconds(500))
        XCTAssertNil(m.exposingSeconds)
    }
    func testAFastShutterNeverShowsExposing() async throws {
        let (m, spy, _) = spied()
        spy.onReadback?(reading(shutter: 1.0 / 60))
        m.onFire = { try? await Task.sleep(for: .milliseconds(100)); return .saved(frame: 1) }
        m.lensRested(); m.lensLifted(fired: true)
        XCTAssertNil(m.exposingSeconds)
        try await Task.sleep(for: .milliseconds(300))
        XCTAssertNil(m.exposingSeconds)
    }
    func testTheExposingSentence() {
        XCTAssertEqual(ScreenText.exposing(label: "1"), "Hold still: exposing for 1 second.")
        XCTAssertEqual(ScreenText.exposing(label: "0.4"), "Hold still: exposing for 0.4 seconds.")
        XCTAssertEqual(ScreenText.exposing(label: "1/3"), "Hold still: exposing for 1/3 seconds.")
    }
    func testTheExposingLabelIsTheLadderStopWithoutItsQuoteMark() {
        let (m, spy, _) = spied(slowest: 1)
        for (shutter, label) in [(1.0, "1"), (0.4, "0.4"), (1.0 / 3, "1/3"), (0.5, "1/2")] {
            spy.onReadback?(reading(shutter: shutter))
            m.onFire = { .saved(frame: 1) }
            m.lensRested(); m.lensLifted(fired: true)
            XCTAssertEqual(m.exposingLabel, label)
            m.lensRested(); m.lensLifted(fired: false)
        }
    }
    private func spied(slowest: Double = 1.0 / 30) -> (ControlsModel, Spy, Feels) {
        let spy = Spy(), feels = Feels()
        spy.limits.shutterSlowest = slowest
        return (ControlsModel(camera: spy, feel: feels, reduceMotion: { false }), spy, feels)
    }

    func testProOffReturnsEveryRingToAutomaticAndReleasesTheLock() {
        let (m, spy, _) = spied()
        spy.onReadback?(reading(shutter: 1.0 / 60))
        m.step(8); m.light(.iso); m.step(3); m.light(.focus); m.step(4); m.applyMeasured(kelvin: 5000, tint: 7)
        m.lensRested(); XCTAssertTrue(m.isLocked)
        m.isPro = false
        for key in ControlKey.allCases where key != .aperture { XCTAssertEqual(m.dial.stop(for: key).value ?? 0, 0, "\(key)") }
        XCTAssertEqual(spy.exposures.last, .automatic); XCTAssertEqual(spy.focuses.last, .some(nil))
        XCTAssertEqual(spy.kelvins.last, .some(nil)); XCTAssertEqual(spy.tints.last, 0)
        XCTAssertFalse(m.isLocked); XCTAssertFalse(m.greyCard); XCTAssertEqual(spy.locks.last, false)
        XCTAssertFalse(Preferences.pro); XCTAssertEqual(m.buttonLadder(.shutter).selected, 0)
        m.isPro = true; XCTAssertNotEqual(spy.exposures.last, .automatic); XCTAssertEqual(spy.tints.last, 7)   // and back as it was
    }
    func testAMeasuredReadingReachesTheCameraWithItsTintInOneSend() {
        let (m, spy, _) = spied()
        let before = spy.kelvins.count
        m.applyMeasured(kelvin: 5200, tint: 18)
        XCTAssertEqual(spy.kelvins.count, before + 1)
        XCTAssertEqual(try XCTUnwrap(spy.kelvins.last!), 5200, accuracy: 100); XCTAssertEqual(spy.tints.last, 18)
        XCTAssertEqual(m.keys[4].mark, .card); XCTAssertEqual(m.dial.stop(for: .tint).value, 18)
    }
    func testTurningWhiteBalanceDoesNotRefreezeAHeldISO() {
        let (m, spy, _) = spied()
        m.step(8); XCTAssertEqual(spy.exposures.last, .manual(shutter: .value(1.0 / 160), iso: .held, aperture: .held))
        let exposuresSent = spy.exposures.count, focusesSent = spy.focuses.count
        m.light(.whiteBalance); m.step(-1)
        XCTAssertEqual(spy.exposures.count, exposuresSent); XCTAssertEqual(spy.focuses.count, focusesSent); XCTAssertEqual(spy.kelvins.last, 8400)
    }
    func testASlowReleaseSendsTheValueItSettlesOn() {
        let (m, spy, _) = spied()
        m.dragBegan(); m.dragged(byDegrees: 4); XCTAssertEqual(spy.exposures, [.automatic])
        m.dragEnded(velocity: 0)
        XCTAssertEqual(m.dial.stop.label, "1/30"); XCTAssertEqual(spy.exposures.last, .manual(shutter: .value(1.0 / 30), iso: .held, aperture: .held))
    }
    func testACoastSendsTheValueItComesToRestOn() {
        let (m, spy, _) = spied()
        m.dragBegan(); m.dragged(byDegrees: 2); m.dragEnded(velocity: 1500); XCTAssertTrue(m.dial.isCoasting)
        for _ in 0..<1000 where m.dial.isCoasting { m.tick(seconds: 1.0 / 60) }
        XCTAssertFalse(m.dial.isCoasting); let rest = try? XCTUnwrap(m.dial.stop.value)
        XCTAssertNotNil(rest); XCTAssertNotEqual(m.dial.stop.label, "1/30")
        XCTAssertEqual(spy.exposures.last, .manual(shutter: .value(rest ?? 0), iso: .held, aperture: .held))
    }
    func testBeforeTheCameraReportsNothingClaimsToBeInUse() {
        let (m, _, feels) = spied()
        XCTAssertEqual(m.keys[0].value, "—"); XCTAssertEqual(m.keys[0].mark, .auto); XCTAssertEqual(m.keys[4].value, "—")
        XCTAssertEqual(m.ev, "EV —"); XCTAssertNotNil(m.lensIsRefusing)
        m.step(1); XCTAssertEqual(m.keys[0], KeyFace(name: "Shutter", value: "1/30", mark: .none, isLit: true))
        m.lensRested(); XCTAssertFalse(m.isLocked); XCTAssertEqual(feels.played.last, .refused)
    }

    // MARK: self-timer and bracket

    func testTheSelfTimerCountsThenFiresAndASecondPressCallsItOff() async throws {
        let (m, spy, _) = spied(); spy.onReadback?(reading(shutter: 1.0 / 60))
        var fired = 0; m.onFire = { fired += 1; return .saved(frame: 1) }
        Preferences.timer = 3; m.second = .milliseconds(20)
        m.lensRested(); m.lensLifted(fired: true); XCTAssertEqual(m.countdown, 3); XCTAssertEqual(fired, 0)
        try await until { fired == 1 }; XCTAssertNil(m.countdown)
        m.second = .seconds(5)
        m.lensRested(); m.lensLifted(fired: true); XCTAssertEqual(m.countdown, 3)
        m.lensRested(); XCTAssertNil(m.countdown); m.lensLifted(fired: true)
        try await Task.sleep(for: .milliseconds(60)); XCTAssertEqual(fired, 1); XCTAssertEqual(m.shots, 1)
    }
    func testABracketTakesThreeFramesAStopApartAndPutsTheExposureBack() async throws {
        let (m, cam, _) = make(); defer { cam.stop() }; try await wait()
        Preferences.bracket = 1
        var shutters: [Double] = []; m.onFire = { shutters.append(cam.readback.shutter); return .saved(frame: 1) }
        m.lensRested(); m.lensLifted(fired: true)
        try await until { shutters.count == 3 && !m.isCapturing }
        XCTAssertEqual(shutters.map { log2($0 * 60) }.map { ($0 * 10).rounded() / 10 }, [0, -1, 1])
        try await wait(); XCTAssertEqual(cam.readback.shutter, 1.0 / 60, accuracy: 1e-6)
    }
    func testAFailedFrameEndsTheBracket() async throws {
        let (m, cam, _) = make(); defer { cam.stop() }; try await wait()
        Preferences.bracket = 2; var fired = 0; m.onFire = { fired += 1; return .notSaved("no") }
        m.lensRested(); m.lensLifted(fired: true)
        try await until { !m.isCapturing }; XCTAssertEqual(fired, 1)
        try await wait(); XCTAssertEqual(cam.readback.shutter, 1.0 / 60, accuracy: 1e-6)
    }

    // MARK: the grey card

    /// The white-balance rings up on a camera that has reported, and a sample to give; fires are counted.
    private func white(result: (kelvin: Double, tint: Double)? = (5200, 18), sampleAt: Double = .greatestFiniteMagnitude) -> (ControlsModel, Spy, Feels, Box) {
        let (m, spy, feels) = spied(), box = Box()
        spy.measureResult = result
        spy.onReadback?(reading(shutter: 1.0 / 60))
        m.greyCardSample = { (SIMD3(0.4, 0.5, 0.6), sampleAt) }
        m.onFire = { box.fired += 1; return .saved(frame: 1) }
        m.show(.whiteBalance); m.asksWhite = true
        return (m, spy, feels, box)
    }
    final class Box { var fired = 0 }
    /// Waits for `done`, polling the model rather than sleeping a fixed time.
    private func until(_ done: () -> Bool) async throws {
        for _ in 0..<300 where !done() { try await Task.sleep(for: .milliseconds(10)) }
        XCTAssertTrue(done())
    }

    func testTheButtonMeasuresACardWhileTheWhiteRingsAreUntouchedThenShootsAgain() async throws {
        let (m, spy, feels, box) = white()
        m.lensRested(); m.lensLifted(fired: true)
        try await until { m.greyCard }
        XCTAssertEqual(spy.measured, [SIMD3(0.4, 0.5, 0.6)]); XCTAssertEqual(spy.tints.last, 18); XCTAssertEqual(m.keys[4].value, "5200K")
        XCTAssertEqual(m.noticeSentence, "White set from the grey card: 5200 K, tint +18."); XCTAssertEqual(feels.played.contains(.lockBump), true)
        XCTAssertEqual(box.fired, 0); XCTAssertEqual(m.shots, 0); XCTAssertEqual(m.rings, .main)
        m.lensRested(); m.lensLifted(fired: true); try await until { box.fired == 1 }
        m.light(.whiteBalance); m.step(1); XCTAssertFalse(m.greyCard); XCTAssertEqual(spy.tints.last, 18)   // turned on from the card's white
    }
    func testAfterAWhiteRingIsTurnedTheButtonTakesThePhotograph() async throws {
        let (m, spy, _, box) = white()
        m.step(2); XCTAssertFalse(m.measuresWhite)
        m.lensRested(); m.lensLifted(fired: true); try await until { box.fired == 1 }; XCTAssertTrue(spy.measured.isEmpty)
    }
    func testNoCardOrAWildReadingIsRefusedAndChangesNothing() async throws {
        for result in [nil, (12000.0, 5.0), (1500, 5), (.nan, 5)] as [(kelvin: Double, tint: Double)?] {
            let (m, _, feels, box) = white(result: result)
            var said: [String] = []; m.announce = { said.append($0) }
            m.lensRested(); try await until { m.refusal != nil }
            XCTAssertEqual(m.refusal, ControlsModel.noGreyCard); XCTAssertEqual(said, [ControlsModel.noGreyCard]); XCTAssertEqual(feels.played.last, .refused)
            XCTAssertFalse(m.greyCard); XCTAssertTrue(m.isAutomatic(.whiteBalance)); XCTAssertEqual(box.fired, 0)
        }
    }
    func testAReadingFromBeforeThePressIsNotUsed() async throws {
        let (m, spy, _, _) = white(sampleAt: 0)
        m.lensRested(); try await until { m.refusal != nil }; XCTAssertTrue(spy.measured.isEmpty)
    }
    func testLeavingWhileAReadingIsUnderWayAppliesNothing() async throws {
        let (m, spy, _, _) = white(); spy.suspends = true
        m.lensRested(); try await until { spy.waiting.count == 1 }
        m.show(.shutter); spy.release(0, (5200, 18)); try await Task.sleep(for: .milliseconds(50))
        XCTAssertFalse(m.greyCard); XCTAssertTrue(m.isAutomatic(.whiteBalance))
    }
    func testTheCapturedWhiteIsNilForAutomaticAndMarksTheCard() async throws {
        let (m, spy, _, _) = white()
        XCTAssertNil(m.capturedWhite)
        m.lensRested(); try await until { m.greyCard }
        func report(tint: Double) { spy.onReadback?(CameraReadback(shutter: 1.0 / 60, iso: 100, aperture: 1.78, lensPosition: 0.5, kelvin: 5200, tint: tint, meterOffset: 0, isLocked: false)) }
        report(tint: 18); XCTAssertEqual(m.capturedWhite, CapturedWhite(kelvin: 5200, tint: 18, greyCard: true))
        report(tint: .nan); XCTAssertNil(m.capturedWhite)
    }
}
