import XCTest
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
    func testASlideLoadsOnlyWhereItRests() async throws {
        let settle = FilmSettle(quiet: .milliseconds(100))
        var loads: [Int] = []
        for i in [1, 2, 3] { settle.report(i, live: { 0 }, load: { loads.append($0) }) }
        XCTAssertEqual(loads, [])
        try await Task.sleep(for: .milliseconds(400))
        XCTAssertEqual(loads, [3])
    }
    func testTheOverlayClosingLoadsAtOnce() async throws {
        let settle = FilmSettle(quiet: .seconds(10))
        var loads: [Int] = []
        settle.report(5, live: { 2 }, load: { loads.append($0) })
        settle.flush()
        XCTAssertEqual(loads, [3])
        settle.flush(); XCTAssertEqual(loads, [3])   // nothing left to load
    }
    func testTheStepIsFromTheFilmLoadedNowAndStaysOnTheRoll() async throws {
        let settle = FilmSettle(quiet: .seconds(10))
        var loads: [Int] = [], live = 4
        settle.report(4, live: { live }, load: { loads.append($0) }); settle.flush()
        XCTAssertEqual(loads, [])                                  // already loaded
        live = 2
        settle.report(4, live: { live }, load: { loads.append($0) }); settle.flush()
        XCTAssertEqual(loads, [2])
        live = FilmStock.all.count - 1
        settle.report(FilmStock.all.count + 3, live: { live }, load: { loads.append($0) }); settle.flush()
        XCTAssertEqual(loads, [2])                                 // past the last stock: no wrap to the first
    }
}
