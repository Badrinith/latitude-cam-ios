import XCTest
import SwiftUI
import LatitudeKit
@testable import Latitude2

@MainActor final class CameraDeckTests: XCTestCase {
    private func model() -> (ControlsModel, ControlsModelTests.Spy, ControlsModelTests.Feels) {
        let spy = ControlsModelTests.Spy(), feels = ControlsModelTests.Feels()
        let m = ControlsModel(camera: spy, feel: feels, reduceMotion: { false })
        spy.onReadback?(CameraReadback(shutter: 1.0 / 60, iso: 100, aperture: 1.78, lensPosition: 0.5, kelvin: 5500, meterOffset: 0, isLocked: false))   // the lens rests once the camera has reported
        return (m, spy, feels)
    }

    func testShownFallsBackToClassicWhenWideFoldedOrHinged() {
        let fold = CGRect(x: 100, y: 0, width: 8, height: 400)
        XCTAssertEqual(CameraDesign.shown(chosen: .pop, wide: false, fold: nil, hinge: .none), .pop)
        XCTAssertEqual(CameraDesign.shown(chosen: .pop, wide: true, fold: nil, hinge: .none), .classic)
        XCTAssertEqual(CameraDesign.shown(chosen: .loaded, wide: false, fold: fold, hinge: .none), .classic)
        XCTAssertEqual(CameraDesign.shown(chosen: .bare, wide: false, fold: nil, hinge: .open), .classic)
        XCTAssertEqual(CameraDesign.shown(chosen: .bare, wide: false, fold: nil, hinge: .halfOpen), .classic)
    }

    func testDesignShutterFiresOnLiftAndCancelsOnDisappear() {
        let (m, spy, _) = model()
        m.onFire = { .saved(frame: 1) }
        let press = ShutterPress(m)
        press.down(); press.lift(inside: true)
        XCTAssertEqual(m.shots, 1)
        XCTAssertEqual(spy.locks, [true])
        let (m2, spy2, _) = model()
        m2.onFire = { .saved(frame: 1) }
        let gone = ShutterPress(m2)
        gone.down(); gone.cancel()                       // the view disappeared
        XCTAssertEqual(m2.shots, 0)
        XCTAssertEqual(spy2.locks, [true, false])
        let (m3, _, _) = model()
        let off = ShutterPress(m3)
        off.down(); off.dragOff(); off.down(); off.lift(inside: true)   // dragged off: the same touch does not fire
        XCTAssertEqual(m3.shots, 0)
    }

    func testStepFilmAtTheEndsRefusesLikeClassic() {
        // Classic's step wraps round the list and never refuses, so the deck, which calls the screen's own step, shows no notice.
        let (m, _, feels) = model()
        var steps: [Int] = []
        let deck = CameraDeck(picture: AnyView(EmptyView()), controls: m, capture: nil, film: FilmStock.all[0], size: .zero, safe: Insets(),
                              hand: .right, openGallery: {}, openSettings: {}, openFilmSheet: {}, onStepFilm: { steps.append($0) },
                              onStepLens: { _ in }, onSetPro: { _ in })
        deck.stepFilm(1); deck.stepFilm(-1)
        XCTAssertEqual(steps, [1, -1])
        XCTAssertNil(m.notice)
        XCTAssertEqual(feels.played, [])
        let last = FilmStock.all[FilmStock.all.count - 1]
        XCTAssertEqual(FilmCartridge.film(from: last, by: FilmCartridge.stride).id, FilmStock.all[0].id)
        XCTAssertEqual(FilmCartridge.film(from: FilmStock.all[0], by: -FilmCartridge.stride).id, last.id)
    }
}
