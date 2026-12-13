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
        XCTAssertEqual(m.keys.map(\.name), ["SHUTTER", "ISO", "APERTURE", "FOCUS", "WB"])
        XCTAssertEqual(m.keys[0], KeyFace(name: "SHUTTER", value: "1/60", mark: .auto, isLit: true))
        XCTAssertEqual(m.keys[1].value, "100"); XCTAssertEqual(m.keys[1].mark, .auto)
        XCTAssertEqual(m.keys[2], KeyFace(name: "APERTURE", value: "ƒ1.8", mark: .fixed, isLit: false))
        XCTAssertEqual(m.keys[3].value, "AF"); XCTAssertEqual(m.ev, "EV 0")
    }
    func testTurningTheDialSetsTheCameraAndTheFigureMoves() async throws {
        let (m, cam, feels) = make(); defer { cam.stop() }; try await wait()
        var n = 0; while m.dial.stop.label != "1/160" { m.step(1); n += 1; if n > 100 { return XCTFail("1/160 is not on the ladder") } }   // A → 1/160, a stop at a time
        try await wait()
        XCTAssertEqual(m.keys[0].value, "1/160"); XCTAssertEqual(m.keys[0].mark, KeyMark.none)
        XCTAssertEqual(cam.readback.shutter, 1.0 / 160, accuracy: 1e-6)
        XCTAssertEqual(m.keys[1].mark, .held)                             // this camera cannot leave ISO automatic beside a set shutter
        XCTAssertEqual(m.ev, "EV −1⅓")   // −1.4 stops, to the nearest third
        XCTAssertEqual(feels.played.count, n); XCTAssertEqual(feels.played.last, .tick)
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
        XCTAssertEqual(m.refusal, "This lens's aperture is fixed at ƒ1.8")   // the toast says why
    }
    /// Every design's Pro keys come through one rule: aperture is offered on a lens with more than one stop, and hidden on a fixed
    /// one, in the design's own order. The lens changing moves it.
    func testProKeysOfferApertureOnlyWhereItVaries() {
        let order: [ControlKey] = [.shutter, .aperture, .iso, .whiteBalance]
        XCTAssertEqual(ControlsModel.proKeys(order, apertureVaries: true), order)
        XCTAssertEqual(ControlsModel.proKeys(order, apertureVaries: false), [.shutter, .iso, .whiteBalance])
        let (fixed, _, _) = spied()
        XCTAssertFalse(fixed.apertureVaries)
        XCTAssertEqual(fixed.proKeys(order), [.shutter, .iso, .whiteBalance])
        let spy = Spy(); spy.limits.apertureStops = [1.4, 2, 2.8, 4]; spy.limits.abilities.hasVariableAperture = true
        let variable = ControlsModel(camera: spy, feel: Feels(), reduceMotion: { false })
        XCTAssertTrue(variable.apertureVaries)
        XCTAssertEqual(variable.proKeys(order), order)
        // Lit and stepped like any other key: the readout is an ƒ-number.
        variable.light(.aperture); variable.step(2)
        XCTAssertEqual(variable.keys[ControlKey.aperture.rawValue].value, "ƒ2")
        XCTAssertEqual(ControlStyle.spoken(variable.keys[ControlKey.aperture.rawValue].value), "f 2")
        spy.onLimits?(CameraLimits(abilities: spy.limits.abilities, shutterFastest: 1.0 / 8000, shutterSlowest: 1.0 / 30, isoLowest: 32,
                                   isoHighest: 6400, apertureStops: [2.2, 2.2], kelvinCoolest: 2800, kelvinWarmest: 8400, canSetFocus: true))
        XCTAssertFalse(variable.apertureVaries, "one stop twice is still one stop")
        XCTAssertEqual(variable.proKeys(order), [.shutter, .iso, .whiteBalance])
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
        for expected in ["SAVED · 07", "PHOTOS OFF", "STORAGE FULL"] {
            m.lensRested(); m.lensLifted(fired: true); try await wait()
            XCTAssertEqual(m.notice, expected)
        }
        m.frameLabel = { Roll(stockID: "neutral-200", startedAt: Date(), length: 36).frameLabel($0) }
        m.onFire = { .saved(frame: 7) }; m.lensRested(); m.lensLifted(fired: true); try await wait()
        XCTAssertEqual(m.notice, "SAVED · 07/36")
        XCTAssertFalse(cam.readback.isLocked)
    }
    func testACaptureStillBeingTakenKeepsTheCameraHeld() async throws {
        let (m, cam, _) = make(); defer { cam.stop() }; try await wait()
        m.onFire = { try? await Task.sleep(for: .milliseconds(600)); return .saved(frame: 1) }
        m.lensRested(); m.lensLifted(fired: true)                                  // the first capture takes 600 ms
        m.onFire = { .saved(frame: 2) }
        m.lensRested(); m.lensLifted(fired: true); try await wait()                // the second returns at once
        XCTAssertEqual(m.notice, "SAVED · 02"); XCTAssertTrue(cam.readback.isLocked)   // the first is still being taken
        XCTAssertTrue(m.isCapturing)
        try await Task.sleep(for: .milliseconds(600))
        XCTAssertEqual(m.notice, "SAVED · 01"); XCTAssertFalse(cam.readback.isLocked)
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
    func testTheDialSaysHeldUnderAnAutomaticStopWhileTheLensRests() async throws {
        let (m, cam, _) = make(); defer { cam.stop() }; try await wait()
        XCTAssertFalse(DialView.automaticLine(m.keys[0], stopLabel: m.dial.stop.label)?.hasPrefix("HELD") ?? false)
        m.lensRested(); try await wait()                                                // HELD once the camera reports the hold
        XCTAssertEqual(DialView.automaticLine(m.keys[0], stopLabel: m.dial.stop.label), "HELD · 1/60")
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
        XCTAssertEqual(m.dial.stop.label, "8400K"); XCTAssertEqual(feels.played.last == .refused, false)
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
    func testFocusBetweenItsEndsIsAPositionFromOneToNineteen() {
        XCTAssertEqual(ControlsModel.focus(0), "NEAR"); XCTAssertEqual(ControlsModel.focus(1), "FAR")
        XCTAssertEqual(ControlsModel.focus(0.05), "1"); XCTAssertEqual(ControlsModel.focus(0.5), "10"); XCTAssertEqual(ControlsModel.focus(0.95), "19")
        XCTAssertEqual(ControlsModel.focus(.nan), "NEAR")
        XCTAssertEqual(ControlStyle.spoken("12", focus: true), "12 of 20"); XCTAssertEqual(ControlStyle.spoken("FAR", focus: true), "far")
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
        XCTAssertEqual(m.dial.stop.label, "1\""); XCTAssertEqual(m.dial.turn, 0); XCTAssertEqual(feels.played, [.fullStop])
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
    func testBiasStepsInThirdsAndStopsAtThree() {
        let (m, spy, feels) = spied()
        m.nudgeBias(1)
        XCTAssertEqual(m.bias, 1.0 / 3, accuracy: 1e-9); XCTAssertEqual(spy.biases.last ?? 0, 1.0 / 3, accuracy: 1e-9)
        XCTAssertEqual(feels.played, [.tick])
        m.nudgeBias(20)
        XCTAssertEqual(m.bias, 3); XCTAssertEqual(spy.biases.last, 3); XCTAssertEqual(feels.played.last, .wall)
        m.nudgeBias(-30)
        XCTAssertEqual(m.bias, -3); XCTAssertEqual(spy.biases.last, -3)
    }
    /// The bias is observed, so a view showing it redraws when it moves, with no timer polling it; the camera is still told.
    func testBiasIsObserved() {
        let (m, spy, _) = spied()
        final class Flag: @unchecked Sendable { var up = false }
        let flag = Flag()
        withObservationTracking { _ = m.biasLabel } onChange: { flag.up = true }
        m.nudgeBias(1)
        XCTAssertTrue(flag.up)
        XCTAssertEqual(spy.biases.last ?? 0, 1.0 / 3, accuracy: 1e-9)
    }
    func testBiasLabel() {
        let (m, _, _) = spied()
        XCTAssertEqual(m.biasLabel, "0 EV")
        m.nudgeBias(2); XCTAssertEqual(m.biasLabel, "+⅔ EV")
        m.nudgeBias(1); XCTAssertEqual(m.biasLabel, "+1 EV")
        m.nudgeBias(-8); XCTAssertEqual(m.biasLabel, "−1⅔ EV")
        m.nudgeBias(-9); XCTAssertEqual(m.biasLabel, "−3 EV")
        m.nudgeBias(17); XCTAssertEqual(m.biasLabel, "+2⅔ EV")
    }
    func testBiasSurvivesProToggleAndResetClearsIt() {
        let (m, spy, _) = spied()
        m.nudgeBias(3)
        m.isPro = false; m.isPro = true
        XCTAssertEqual(m.bias, 1)
        m.resetToAutomatic()
        XCTAssertEqual(m.bias, 0); XCTAssertEqual(spy.biases.last, 0)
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

    func testResetReturnsEveryKeyToAutomaticReleasesTheLockAndSaysSo() async throws {
        let saved = Preferences.defaults; defer { Preferences.defaults = saved }
        Preferences.defaults = UserDefaults(suiteName: UUID().uuidString)!
        let (m, spy, feels) = spied()
        spy.onReadback?(reading(shutter: 1.0 / 60))                            // the camera has reported, so the lens can rest
        var said: [String] = []; m.announce = { said.append($0) }
        m.step(8)                                                             // a set shutter
        m.light(.iso); m.step(3); m.light(.focus); m.step(4); m.light(.whiteBalance); m.step(-2)
        m.applyMeasured(kelvin: 5000, tint: 7, card: true)
        m.lensRested(); XCTAssertTrue(m.isLocked)
        feels.played = []
        m.resetToAutomatic()
        for key in ControlKey.allCases where key != .aperture { XCTAssertNil(m.dial.stop(for: key).value, "\(key) not automatic") }   // the aperture is fixed: it has no automatic
        XCTAssertEqual(m.dial.lit, .whiteBalance)                               // the lit key stays lit
        XCTAssertEqual(spy.exposures.last, .automatic); XCTAssertEqual(spy.focuses.last, .some(nil))
        XCTAssertEqual(spy.kelvins.last, .some(nil)); XCTAssertEqual(spy.tints.last, 0)
        XCTAssertFalse(m.isLocked); XCTAssertFalse(m.greyCard)
        XCTAssertEqual(spy.locks.last, false)
        XCTAssertEqual(feels.played, [.keyClick])                                // one light click
        XCTAssertEqual(m.toast, "Reset to automatic"); XCTAssertEqual(said, ["Reset to automatic"])
        try await Task.sleep(for: .milliseconds(1700))
        XCTAssertNil(m.toast)                                                    // the toast is brief
    }

    func testProOffTellsTheCameraAutomaticAndProOnBringsTheDialBack() {
        let saved = Preferences.defaults; defer { Preferences.defaults = saved }
        Preferences.defaults = UserDefaults(suiteName: UUID().uuidString)!
        let (m, spy, _) = spied()
        XCTAssertTrue(m.isPro)                                               // on until turned off
        m.step(8); m.light(.whiteBalance); m.step(-1)
        let manual = spy.exposures.last
        m.isPro = false
        XCTAssertEqual(spy.exposures.last, .automatic); XCTAssertEqual(spy.kelvins.last, .some(nil))
        XCTAssertFalse(Preferences.pro); XCTAssertTrue(m.buttonLadder.labels.isEmpty)
        m.isPro = true
        XCTAssertEqual(spy.exposures.last, manual); XCTAssertEqual(spy.kelvins.last, 8400)
    }
    func testTheTintWaitsOutProOffAndAutomaticClearsIt() {
        let saved = Preferences.defaults; defer { Preferences.defaults = saved }
        Preferences.defaults = UserDefaults(suiteName: UUID().uuidString)!
        let (m, spy, _) = spied()
        m.light(.whiteBalance); m.step(-1)
        XCTAssertEqual(spy.kelvins.last, 8400); XCTAssertEqual(spy.tints.last, 0)
        m.whiteTint = 12; m.step(-1)
        XCTAssertNotNil(spy.kelvins.last!); XCTAssertEqual(spy.tints.last, 12)
        m.isPro = false
        XCTAssertEqual(spy.kelvins.last, .some(nil)); XCTAssertEqual(spy.tints.last, 0); XCTAssertEqual(m.whiteTint, 12)
        m.isPro = true
        XCTAssertNotNil(spy.kelvins.last!); XCTAssertEqual(spy.tints.last, 12)
        m.resetToAutomatic(); XCTAssertEqual(spy.tints.last, 0); XCTAssertEqual(m.whiteTint, 0)
    }
    func testAMeasuredReadingReachesTheCameraWithItsTintInOneSend() {
        let saved = Preferences.defaults; defer { Preferences.defaults = saved }
        Preferences.defaults = UserDefaults(suiteName: UUID().uuidString)!
        let (m, spy, _) = spied()
        let before = spy.kelvins.count
        m.applyMeasured(kelvin: 5200, tint: 18)
        XCTAssertEqual(spy.kelvins.count, before + 1)
        XCTAssertEqual(try XCTUnwrap(spy.kelvins.last!), 5200, accuracy: 100); XCTAssertEqual(spy.tints.last, 18)
        XCTAssertEqual(m.whiteTint, 18)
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
        m.step(1); XCTAssertEqual(m.keys[0], KeyFace(name: "SHUTTER", value: "1/30", mark: .held, isLit: true))
        m.lensRested(); XCTAssertFalse(m.isLocked); XCTAssertEqual(feels.played.last, .refused)
    }

    // MARK: the grey-card hold

    /// A model with white balance lit, a camera that has reported, a short hold, and a sample to give; fires are counted.
    private func holding(result: (kelvin: Double, tint: Double)? = (5200, 18), sample: SIMD3<Double>? = SIMD3(0.4, 0.5, 0.6), sampleAt: Double = .greatestFiniteMagnitude, lit: ControlKey = .whiteBalance)
        -> (ControlsModel, Spy, Feels, Box) {
        let (m, spy, feels) = spied(), box = Box()
        spy.measureResult = result
        spy.onReadback?(reading(shutter: 1.0 / 60))
        m.holdDelay = .milliseconds(30)
        m.greyCardSample = { sample.map { ($0, sampleAt) } }
        m.onFire = { box.fired += 1; return .saved(frame: 1) }
        m.light(lit)
        return (m, spy, feels, box)
    }
    final class Box { var fired = 0 }
    /// Waits for `done`, polling the model rather than sleeping a fixed time.
    private func until(_ done: () -> Bool) async throws {
        for _ in 0..<300 where !done() { try await Task.sleep(for: .milliseconds(10)) }
        XCTAssertTrue(done())
    }

    func testHoldingTheLensOnAGreyCardSetsWhiteAndLiftingDoesNotFire() async throws {
        let saved = Preferences.defaults; defer { Preferences.defaults = saved }
        Preferences.defaults = UserDefaults(suiteName: UUID().uuidString)!
        let (m, spy, feels, box) = holding()
        m.lensRested()
        try await until { m.notice == "GREY CARD" }
        XCTAssertEqual(spy.measured, [SIMD3(0.4, 0.5, 0.6)]); XCTAssertEqual(m.whiteTint, 18)
        XCTAssertEqual(m.noticeSentence, "White set from the grey card: 5200 K, tint +18.")
        XCTAssertEqual(m.keys[4].mark, .card); XCTAssertEqual(feels.played.last, .lockBump)
        m.lensLifted(fired: true)
        XCTAssertEqual(box.fired, 0); XCTAssertEqual(m.shots, 0)
    }
    func testAShortRestStillFiresAndNeverMeasures() async throws {
        let (m, spy, _, box) = holding()
        m.holdDelay = .milliseconds(60)
        m.lensRested(); m.lensLifted(fired: true)
        try await until { box.fired == 1 }
        try await Task.sleep(for: .milliseconds(200))       // longer than the hold: a cancelled hold never measures
        XCTAssertTrue(spy.measured.isEmpty); XCTAssertEqual(box.fired, 1)
    }
    func testProTurnedOffWhileTheReadingIsAwaitingAppliesNothing() async throws {
        let saved = Preferences.defaults; defer { Preferences.defaults = saved }
        Preferences.defaults = UserDefaults(suiteName: UUID().uuidString)!
        let (m, spy, _, _) = holding(); spy.suspends = true
        m.lensRested(); try await until { spy.waiting.count == 1 }
        m.isPro = false
        let sent = spy.kelvins.count
        spy.release(0, (5200, 18)); try await Task.sleep(for: .milliseconds(50))
        XCTAssertEqual(spy.kelvins.count, sent); XCTAssertNotEqual(m.keys[4].mark, .card); XCTAssertEqual(m.whiteTint, 0)
        m.isPro = true; XCTAssertNotEqual(m.keys[4].mark, .card)
    }
    func testAnotherKeyLitMidHoldLeavesWhiteAlone() async throws {
        let (m, spy, _, _) = holding(); spy.suspends = true
        m.lensRested(); try await until { spy.waiting.count == 1 }
        m.light(.iso)
        let sent = spy.kelvins.count
        spy.release(0, (5200, 18)); try await Task.sleep(for: .milliseconds(50))
        XCTAssertEqual(spy.kelvins.count, sent); XCTAssertNotEqual(m.keys[4].mark, .card)
    }
    func testANoGreyCardAnswerAfterTheLiftDoesNotStick() async throws {
        let (m, spy, feels, box) = holding(); spy.suspends = true
        m.lensRested(); try await until { spy.waiting.count == 1 }
        m.lensLifted(fired: true)
        spy.release(0, nil); try await until { feels.played.last == .refused }
        XCTAssertNil(m.lensIsRefusing); XCTAssertEqual(box.fired, 0)
        spy.suspends = false; m.holdDelay = .seconds(5)
        m.lensRested(); XCTAssertTrue(m.isLocked); m.lensLifted(fired: true)
        try await until { box.fired == 1 }
    }
    func testALateReadingFromAnEarlierTouchIsIgnored() async throws {
        let saved = Preferences.defaults; defer { Preferences.defaults = saved }
        Preferences.defaults = UserDefaults(suiteName: UUID().uuidString)!
        let (m, spy, _, _) = holding(); spy.suspends = true
        m.lensRested(); try await until { spy.waiting.count == 1 }
        m.lensLifted(fired: false)
        m.lensRested(); try await until { spy.waiting.count == 2 }
        let sent = spy.kelvins.count
        spy.release(0, (3000, 40)); try await Task.sleep(for: .milliseconds(50))
        XCTAssertEqual(spy.kelvins.count, sent); XCTAssertNotEqual(m.keys[4].mark, .card)
        spy.release(1, (5200, 18)); try await until { m.keys[4].mark == .card }
        XCTAssertEqual(m.whiteTint, 18); XCTAssertEqual(m.keys[4].value, "5200K")
    }
    func testAnotherLitKeyHoldsWithoutMeasuring() async throws {
        let (m, spy, _, box) = holding(lit: .iso)
        m.lensRested()
        try await Task.sleep(for: .milliseconds(150))      // several holds long: nothing to wait for, so a fixed wait is the check
        XCTAssertTrue(spy.measured.isEmpty)
        m.lensLifted(fired: true)
        try await until { box.fired == 1 }
    }
    func testNoGreyCardRefusesInRedAndDoesNotFire() async throws {
        let (m, spy, feels, box) = holding(result: nil)
        m.lensRested()
        try await until { m.lensIsRefusing != nil }
        XCTAssertEqual(m.lensIsRefusing, "No grey card in the centre: fill it with something neutral, not too dark or bright.")
        XCTAssertEqual(spy.measured.count, 1); XCTAssertEqual(feels.played.last, .refused); XCTAssertEqual(m.keys[4].mark, .auto)
        m.lensLifted(fired: true)
        XCTAssertEqual(box.fired, 0); XCTAssertNil(m.lensIsRefusing)
    }
    func testChoosingAKelvinOrAutoClearsTheCardMark() async throws {
        let saved = Preferences.defaults; defer { Preferences.defaults = saved }
        Preferences.defaults = UserDefaults(suiteName: UUID().uuidString)!
        let (m, _, _, _) = holding()
        m.lensRested(); try await until { m.keys[4].mark == .card }
        m.lensLifted(fired: true)
        m.step(1); XCTAssertNotEqual(m.keys[4].mark, .card); XCTAssertEqual(m.whiteTint, 0)   // the card's tint goes with its mark
    }
    func testTheCardSurvivesProOffAndOn() async throws {
        let saved = Preferences.defaults; defer { Preferences.defaults = saved }
        Preferences.defaults = UserDefaults(suiteName: UUID().uuidString)!
        let (m, spy, _, _) = holding()
        m.lensRested(); try await until { m.keys[4].mark == .card }
        m.lensLifted(fired: true)
        m.isPro = false; XCTAssertEqual(spy.tints.last, 0)
        m.isPro = true
        XCTAssertEqual(m.keys[4].mark, .card); XCTAssertEqual(spy.tints.last, 18); XCTAssertEqual(m.whiteTint, 18)
    }
    func testTheCapturedWhiteIsNilForAutomaticAndMarksTheCard() async throws {
        let saved = Preferences.defaults; defer { Preferences.defaults = saved }
        Preferences.defaults = UserDefaults(suiteName: UUID().uuidString)!
        let (m, spy, _, _) = holding()
        spy.onReadback?(reading(shutter: 1.0 / 60))
        XCTAssertNil(m.capturedWhite)
        m.lensRested(); try await until { m.keys[4].mark == .card }
        spy.onReadback?(CameraReadback(shutter: 1.0 / 60, iso: 100, aperture: 1.78, lensPosition: 0.5, kelvin: 5200, tint: 18, meterOffset: 0, isLocked: true))
        XCTAssertEqual(m.capturedWhite, CapturedWhite(kelvin: 5200, tint: 18, greyCard: true))
    }

    func testAReadingTakenBeforeTheRestIsNotUsed() async throws {
        let (m, spy, feels, box) = holding(sampleAt: 0)          // the newest centre predates the rest, as at 1 frame a second
        m.lensRested()
        try await until { m.lensIsRefusing != nil }              // waits one frame interval and a margin, then refuses like no card
        XCTAssertTrue(spy.measured.isEmpty); XCTAssertEqual(feels.played.last, .refused); XCTAssertNotEqual(m.keys[4].mark, .card)
        m.lensLifted(fired: true); XCTAssertEqual(box.fired, 0)
    }
    func testAReadingThatArrivesWithinTheBoundIsUsed() async throws {
        let saved = Preferences.defaults; defer { Preferences.defaults = saved }
        Preferences.defaults = UserDefaults(suiteName: UUID().uuidString)!
        let (m, spy, _, _) = holding()
        var at = 0.0
        m.greyCardSample = { (SIMD3(0.4, 0.5, 0.6), at) }
        m.lensRested()
        try await Task.sleep(for: .milliseconds(120)); XCTAssertTrue(spy.measured.isEmpty)
        at = .greatestFiniteMagnitude                            // the next metered frame lands
        try await until { m.keys[4].mark == .card }
        XCTAssertEqual(spy.measured, [SIMD3(0.4, 0.5, 0.6)])
    }
    func testTheCardNoticeReportsTheStopTheDialIsOn() async throws {
        let saved = Preferences.defaults; defer { Preferences.defaults = saved }
        Preferences.defaults = UserDefaults(suiteName: UUID().uuidString)!
        let (m, _, _, _) = holding(result: (5230, 18))
        m.lensRested(); try await until { m.notice == "GREY CARD" }
        XCTAssertEqual(m.noticeSentence, "White set from the grey card: 5200 K, tint +18.")
    }
    func testAReadingJustPastTheLadderEndSnapsToIt() async throws {
        let saved = Preferences.defaults; defer { Preferences.defaults = saved }
        Preferences.defaults = UserDefaults(suiteName: UUID().uuidString)!
        let (m, _, _, _) = holding(result: (8450, 0))
        m.lensRested(); try await until { m.notice == "GREY CARD" }
        XCTAssertEqual(m.noticeSentence, "White set from the grey card: 8400 K, tint +0.")
    }
    func testAReadingFarOutsideTheLadderIsRefusedLikeNoCard() async throws {
        for kelvin in [9000.0, 2500, .nan] {
            let (m, spy, feels, _) = holding(result: (kelvin, 5))
            let sent = spy.kelvins.count
            m.lensRested(); try await until { m.lensIsRefusing != nil }
            XCTAssertEqual(feels.played.last, .refused); XCTAssertNotEqual(m.keys[4].mark, .card); XCTAssertEqual(spy.kelvins.count, sent)
            XCTAssertEqual(m.whiteTint, 0)
        }
    }
    func testTheVoiceOverActionReadsTheCardWithoutAHold() async throws {
        let saved = Preferences.defaults; defer { Preferences.defaults = saved }
        Preferences.defaults = UserDefaults(suiteName: UUID().uuidString)!
        let (m, spy, _, box) = holding()
        XCTAssertTrue(m.canSetWhiteFromGreyCard)
        m.setWhiteFromGreyCard()
        try await until { m.keys[4].mark == .card }
        XCTAssertEqual(spy.measured.count, 1); XCTAssertEqual(m.noticeSentence, "White set from the grey card: 5200 K, tint +18."); XCTAssertEqual(box.fired, 0)
    }
    func testTheVoiceOverActionIsOnlyThereWithProAndWhiteBalanceLit() {
        let (m, _, _, _) = holding(lit: .iso)
        XCTAssertFalse(m.canSetWhiteFromGreyCard)
        m.setWhiteFromGreyCard()
        XCTAssertTrue(m.keys[4].mark != .card)
    }
    func testARefusedCardIsAnnouncedFromTheHoldAndFromVoiceOver() async throws {
        let (m, _, _, _) = holding(result: nil)
        var said: [String] = []
        m.announce = { said.append($0) }
        m.setWhiteFromGreyCard(); try await until { said.count == 1 }
        XCTAssertEqual(said.last, ControlsModel.noGreyCard)
        m.lensRested(); try await until { said.count == 2 }
        XCTAssertEqual(said.last, ControlsModel.noGreyCard)
    }
    func testTheCapturedWhiteIsNilWhenTheTintIsNotFinite() async throws {
        let saved = Preferences.defaults; defer { Preferences.defaults = saved }
        Preferences.defaults = UserDefaults(suiteName: UUID().uuidString)!
        let (m, spy, _, _) = holding()
        m.lensRested(); try await until { m.keys[4].mark == .card }
        spy.onReadback?(CameraReadback(shutter: 1.0 / 60, iso: 100, aperture: 1.78, lensPosition: 0.5, kelvin: 5200, tint: .nan, meterOffset: 0, isLocked: true))
        XCTAssertNil(m.capturedWhite)
    }
}
