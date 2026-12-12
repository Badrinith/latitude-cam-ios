import XCTest
import SwiftUI
import LatitudeKit
@testable import Latitude2

@MainActor final class CameraControlSetTests: XCTestCase {
    final class Quiet: FeelPlayer { func play(_ f: ControlFeel) {} }
    let lenses = [Lens(id: "ultra", zoom: 0.5), Lens(id: "wide", zoom: 1), Lens(id: "tele", zoom: 3), Lens(id: "front", zoom: 1, front: true)]

    private func model() async throws -> (ControlsModel, SyntheticFeed) {
        let cam = SyntheticFeed(); cam.start()
        let m = ControlsModel(camera: cam, feel: Quiet(), reduceMotion: { false }); try await Task.sleep(for: .milliseconds(300))
        return (m, cam)
    }

    func testProOnOffersTheExposureTheKeysTheFilmAndTheLens() async throws {
        let (m, cam) = try await model(); defer { cam.stop() }
        let was = m.isPro; defer { m.isPro = was }
        m.isPro = true
        let set = m.buttonSet(film: FilmStock.all[0], lenses: lenses, lens: lenses[1])
        XCTAssertEqual(set.map(\.title), ["Exposure", "Shutter", "ISO", "Focus", "White Balance", "Film", "Lens"])
        XCTAssertEqual(set.last?.labels, ["0.5", "1×", "3×"]); XCTAssertEqual(set.last?.selected, 1)
    }

    func testProOffOffersTheExposureTheFilmAndTheLens() async throws {
        let (m, cam) = try await model(); defer { cam.stop() }
        let was = m.isPro; defer { m.isPro = was }
        m.isPro = false
        XCTAssertEqual(m.buttonSet(film: FilmStock.all[0], lenses: lenses, lens: nil).map(\.title), ["Exposure", "Film", "Lens"])
        XCTAssertEqual(m.buttonSet(film: FilmStock.all[0], lenses: [lenses[1]], lens: nil).map(\.title), ["Exposure", "Film"])   // one lens: nothing to choose
    }

    func testTheExposureLadderRunsInThirds() async throws {
        let (m, cam) = try await model(); defer { cam.stop() }
        let ev = try XCTUnwrap(m.buttonSet(film: FilmStock.all[0], lenses: lenses, lens: nil).first)
        XCTAssertEqual(ev.labels.count, 19); XCTAssertEqual(ev.labels.first, "−3"); XCTAssertEqual(ev.labels.last, "+3")
        XCTAssertEqual(ev.labels[9], "0"); XCTAssertEqual(ev.labels[10], "+⅓"); XCTAssertEqual(ev.labels[4], "−1⅔")
        XCTAssertEqual(ev.selected, 9)
        m.nudgeBias(3); defer { m.nudgeBias(-3) }
        XCTAssertEqual(m.buttonSet(film: FilmStock.all[0], lenses: lenses, lens: nil).first?.selected, 12)
        XCTAssertEqual(m.biasLabel, "+1 EV")
    }

    func testTheFilmLadderIsEveryStockWithTheLoadedOneSelected() async throws {
        let (m, cam) = try await model(); defer { cam.stop() }
        let film = try XCTUnwrap(m.buttonSet(film: FilmStock.all[4], lenses: lenses, lens: nil).first { $0.title == "Film" })
        XCTAssertEqual(film.labels, FilmStock.all.map(\.name)); XCTAssertEqual(film.selected, 4)
    }
}

@MainActor final class FilmSettleTests: XCTestCase {
    final class Quiet: FeelPlayer { func play(_ f: ControlFeel) {} }
    private func deck(_ m: ControlsModel, film: Int = 0, step: @escaping (Int) -> Void) -> CameraDeck {
        CameraDeck(picture: AnyView(EmptyView()), controls: m, capture: nil, film: FilmStock.all[film], size: .zero, safe: Insets(),
                   hand: .right, openGallery: {}, openSettings: {}, openFilmSheet: {}, onStepFilm: step, onStepLens: { _ in },
                   onSetPro: { _ in })
    }
    private func model() -> (ControlsModel, SyntheticFeed) {
        let cam = SyntheticFeed()
        return (ControlsModel(camera: cam, feel: Quiet(), reduceMotion: { false }), cam)
    }

    func testAPauseMidSlideLoadsNothingAndTheOverlayClosingLoadsOnce() async throws {
        let (m, _) = model()
        let settle = FilmSettle(); var loads: [Int] = []
        settle.deck = deck(m) { loads.append($0) }
        for i in [1, 2, 3] { settle.report(i) }
        try await Task.sleep(for: .milliseconds(600))
        XCTAssertEqual(loads, [])                                  // no timer: a rest is not a lift
        settle.flush(); XCTAssertEqual(loads, [3])
        settle.flush(); XCTAssertEqual(loads, [3])                 // nothing left to load
    }
    func testTheStepIsFromTheFilmLoadedNowAndStaysOnTheRoll() {
        let (m, _) = model()
        let settle = FilmSettle(); var loads: [Int] = []
        settle.deck = deck(m, film: 4) { loads.append($0) }
        settle.report(4); settle.flush(); XCTAssertEqual(loads, [])          // already loaded
        settle.deck = deck(m, film: 2) { loads.append($0) }
        settle.report(4); settle.flush(); XCTAssertEqual(loads, [2])
        let last = FilmStock.all.count - 1
        settle.deck = deck(m, film: last) { loads.append($0) }
        settle.report(last + 3); settle.flush(); XCTAssertEqual(loads, [2])  // past the last stock: no wrap to the first
    }
    func testLeavingTheSetDropsTheSlide() {
        let (m, _) = model()
        let settle = FilmSettle(); var loads: [Int] = []
        settle.deck = deck(m) { loads.append($0) }
        settle.report(3); settle.drop(); settle.flush()
        XCTAssertEqual(loads, [])
    }
    /// The cold launch: the set is sent from a deck drawn before capture opened. The deck that arrives later is the one that loads.
    func testAHandlerMadeBeforeCaptureActsOnTheDeckAsItIsNow() {
        let (m, _) = model()
        let settle = FilmSettle(); var stale: [Int] = [], now: [Int] = []
        settle.deck = deck(m) { stale.append($0) }
        let film = CameraControlButton.handler(for: "Film", model: m, film: settle, zoom: { _ in })
        settle.deck = deck(m) { now.append($0) }
        film(5); settle.flush()
        XCTAssertEqual(stale, []); XCTAssertEqual(now, [5])
    }
    func testEachTitleDoesItsOwnThing() async throws {
        let (m, cam) = model(); cam.start(); defer { cam.stop() }
        try await Task.sleep(for: .milliseconds(300))
        let was = m.isPro; defer { m.isPro = was; m.resetToAutomatic() }
        m.isPro = true
        let settle = FilmSettle(); var zooms: [Int] = [], loads: [Int] = []
        settle.deck = deck(m) { loads.append($0) }
        func h(_ title: String) -> @MainActor @Sendable (Int) -> Void {
            CameraControlButton.handler(for: title, model: m, film: settle, zoom: { zooms.append($0) })
        }
        h("Exposure")(12); XCTAssertEqual(m.bias, 1)
        h("Exposure")(6); XCTAssertEqual(m.bias, -1)
        h("ISO")(3); XCTAssertEqual(m.dial.lit, .iso); XCTAssertEqual(m.dial.index[.iso], 3)
        h("Focus")(2); XCTAssertEqual(m.dial.lit, .focus); XCTAssertEqual(m.dial.index[.focus], 2)
        h("Lens")(2); XCTAssertEqual(zooms, [2])
        h("Film")(7); XCTAssertEqual(loads, []); settle.flush(); XCTAssertEqual(loads, [7])
    }
}
