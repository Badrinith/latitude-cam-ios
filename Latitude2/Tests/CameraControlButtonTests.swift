import XCTest
import LatitudeKit
@testable import Latitude2

@MainActor final class CameraControlButtonTests: XCTestCase {
    final class Quiet: FeelPlayer { func play(_ f: ControlFeel) {} }
    private var saved: UserDefaults!
    override func setUp() async throws { saved = Preferences.defaults; Preferences.defaults = UserDefaults(suiteName: UUID().uuidString)! }
    override func tearDown() async throws { Preferences.defaults = saved }
    func testALadderFollowsItsControl() async throws {
        let cam = SyntheticFeed(); cam.start(); defer { cam.stop() }
        let m = ControlsModel(camera: cam, feel: Quiet(), reduceMotion: { false }); try await Task.sleep(for: .milliseconds(300))
        XCTAssertEqual(m.buttonLadder(.shutter).title, "Shutter"); XCTAssertEqual(m.buttonLadder(.shutter).labels.first, "A"); XCTAssertEqual(m.buttonLadder(.shutter).selected, 0)
        let i = try XCTUnwrap(m.buttonLadder(.shutter).labels.firstIndex(of: "1/60"))   // the ladder runs past 1/30 since 2D, so find the stop by name
        m.select(index: i); XCTAssertEqual(m.buttonLadder(.shutter).selected, i); XCTAssertEqual(m.buttonLadder(.shutter).labels[i], "1/60")
        XCTAssertEqual(m.buttonLadder(.whiteBalance).title, "White Balance"); XCTAssertEqual(m.buttonLadder(.whiteBalance).labels.last, "A")
    }
    func testAFixedApertureOffersOneChoice() async throws {
        let cam = SyntheticFeed(); cam.start(); defer { cam.stop() }
        let m = ControlsModel(camera: cam, feel: Quiet(), reduceMotion: { false }); try await Task.sleep(for: .milliseconds(300))
        XCTAssertEqual(m.buttonLadder(.aperture).labels, ["ƒ1.8"])
    }
    func testASlideOnTheButtonTurnsTheDialAStopAtATime() async throws {
        let cam = SyntheticFeed(); cam.start(); defer { cam.stop() }
        let m = ControlsModel(camera: cam, feel: Quiet(), reduceMotion: { false }); try await Task.sleep(for: .milliseconds(300))
        m.select(index: 4); XCTAssertEqual(m.buttonLadder(.shutter).selected, 4)
        m.select(index: 999); XCTAssertEqual(m.buttonLadder(.shutter).selected, 4)   // no such stop
        m.select(index: 0); XCTAssertEqual(m.buttonLadder(.shutter).selected, 0)
        XCTAssertEqual(m.buttonLadder(.focus).pickerTitle(0), "Near"); XCTAssertEqual(m.buttonLadder(.focus).pickerTitle(999), "")
    }
    /// Zoom, exposure, film and the control used last, each doing what it says.
    func testTheButtonOffersFour() async throws {
        let cam = SyntheticFeed(); cam.start(); defer { cam.stop() }
        let m = ControlsModel(camera: cam, feel: Quiet(), reduceMotion: { false }), d = FilmDeck(controls: m); try await Task.sleep(for: .milliseconds(300))
        d.feel = { _ in }; d.camera = cam; d.readLens()
        XCTAssertEqual(d.buttonLadders.map(\.title), ["Zoom", "Exposure", "Film", "Shutter"])
        XCTAssertEqual(d.buttonLadders[0].labels, ["0.5", "1×", "2×", "4×", "8×"])
        d.select(ladder: 0, stop: 3); XCTAssertEqual(d.zoom, 4); XCTAssertEqual(d.buttonLadders[0].selected, 3)
        let home = d.buttonLadders[1].selected
        d.select(ladder: 1, stop: home + 3); XCTAssertEqual(m.bias, 1, accuracy: 0.01)
        d.select(ladder: 2, stop: 5); XCTAssertEqual(d.open, .film); XCTAssertEqual(d.buttonLadders[2].selected, 5)
        d.unfold(.iso); XCTAssertEqual(d.buttonLadders[3].title, "ISO")
        d.select(ladder: 3, stop: 4); XCTAssertEqual(m.dial.index[.iso], 4)
    }
    /// Each mode offers its own controls, and a slide turns the one it names.
    func testTheButtonFollowsTheModeChosen() async throws {
        let cam = SyntheticFeed(); cam.start(); defer { cam.stop() }
        let m = ControlsModel(camera: cam, feel: Quiet(), reduceMotion: { false }), d = FilmDeck(controls: m); try await Task.sleep(for: .milliseconds(300))
        d.feel = { _ in }; d.camera = cam; d.readLens()
        Preferences.buttonMode = .manual; d.read()
        XCTAssertEqual(d.buttonLadders.map(\.title), ["Shutter", "ISO", "Focus", "White Balance"])
        for (slot, key) in [ControlKey.shutter, .iso, .focus, .whiteBalance].enumerated() {
            d.select(ladder: slot, stop: 3); XCTAssertEqual(m.dial.index[key], 3, "\(key)")
            XCTAssertEqual(d.buttonLadders.map(\.title), ["Shutter", "ISO", "Focus", "White Balance"])   // nothing moves under the finger
        }
        Preferences.buttonMode = .zoom; d.read(); XCTAssertEqual(d.buttonLadders.map(\.title), ["Zoom"])
        d.select(ladder: 0, stop: 2); XCTAssertEqual(d.zoom, 2)
        d.select(ladder: 3, stop: 1); XCTAssertEqual(d.zoom, 2)      // a slide told late, from the mode before
        Preferences.buttonMode = .own; Preferences.buttonOwn = [.film, .tint]; d.read()
        XCTAssertEqual(Preferences.buttonOwn, [.film, .tint]); XCTAssertEqual(d.buttonLadders.map(\.title), ["Film", "Tint"])
        Preferences.buttonOwn = []; d.read(); XCTAssertEqual(d.buttonLadders, [])
        for mode in ButtonMode.allCases { XCTAssertLessThanOrEqual(mode.controls?.count ?? 0, ButtonMode.most) }
    }

    /// A quick slide is ahead of the model, which follows a moment later: what it already said is never pushed back under the finger.
    func testAQuickSlideIsNotPulledBack() {
        var e = ButtonEcho(shows: 3)
        e.heard(5); e.heard(6); e.heard(7)
        XCTAssertFalse(e.pushes(5)); XCTAssertFalse(e.pushes(6)); XCTAssertFalse(e.pushes(7)); XCTAssertEqual(e.shows, 7)
        XCTAssertTrue(e.pushes(5), "turned on the screen since")
        XCTAssertFalse(e.pushes(5)); XCTAssertTrue(e.pushes(7), "and back")
    }

    /// Everything that can be picked in Settings works on the locked phone too; only the one used last is left out there.
    func testTheLockedCameraOffersWhatSettingsChose() {
        XCTAssertEqual(ButtonMode.picks.map(\.rawValue).sorted(), LockedControl.allCases.map(\.rawValue).sorted())
        XCTAssertEqual(LockedControl.chosen(ButtonMode.manual.controls?.map(\.rawValue)), [.shutter, .iso, .focus, .white])
        XCTAssertEqual(LockedControl.chosen(ButtonMode.everyday.controls?.map(\.rawValue)), [.zoom, .exposure, .film])
        XCTAssertEqual(LockedControl.chosen(nil), [.zoom, .exposure, .film])
    }
    /// The locked camera takes this for a press when it is already up: iOS can hand it the button as "open".
    func testOpeningIsHeardByACameraAlreadyUp() async throws {
        let heard = expectation(forNotification: CaptureIntent.asked, object: nil)
        _ = try await CaptureIntent().perform()
        await fulfillment(of: [heard], timeout: 1)
    }
}
