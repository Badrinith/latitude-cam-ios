import LatitudeKit
import XCTest
@testable import Latitude2

@MainActor final class FilmDeckTests: XCTestCase {
    final class Quiet: FeelPlayer { func play(_ f: ControlFeel) {} }
    private var saved: UserDefaults!
    override func setUp() async throws { saved = Preferences.defaults; Preferences.defaults = UserDefaults(suiteName: UUID().uuidString)! }
    override func tearDown() async throws { Preferences.defaults = saved }

    private func deck() async throws -> (FilmDeck, ControlsModel, SyntheticFeed) {
        let cam = SyntheticFeed(); cam.start()
        let m = ControlsModel(camera: cam, feel: Quiet(), reduceMotion: { false }), d = FilmDeck(controls: m)
        d.feel = { _ in }; d.camera = cam; d.readLens()
        try await Task.sleep(for: .milliseconds(300))
        return (d, m, cam)
    }

    func testEveryFilmHasItsOwnLabelColour() {
        let films = FilmStock.all + FilmStock.luts
        XCTAssertEqual(Set(films.map { Barrel.film($0.id) }).count, films.count)
    }
    /// A star puts a film first the next time the films open; while they are open nothing moves under the finger.
    func testFavouritesComeFirstButNeverMoveWhileOpen() async throws {
        let (d, _, cam) = try await deck(); defer { cam.stop() }
        d.unfold(.film); d.choose(.film, 6)
        let was = d.stocks, liked = was[6]
        d.toggleFavourite()
        XCTAssertEqual(Preferences.favouriteFilms, [liked.id]); XCTAssertEqual(d.stocks, was); XCTAssertEqual(d.seen, liked)
        d.fold(); d.unfold(.film)
        XCTAssertEqual(d.stocks.first, liked); XCTAssertEqual(d.seen, d.stock); XCTAssertEqual(Set(d.stocks.map(\.id)), Set(was.map(\.id)))
        XCTAssertEqual(d.labels(.film), d.stocks.map(\.name))
        d.fold(); d.go(to: was[9]); XCTAssertEqual(d.seen, was[9]); XCTAssertEqual(d.open, .film)
        d.go(to: liked); d.toggleFavourite(); XCTAssertEqual(Preferences.favouriteFilms, [])
        d.fold(); d.unfold(.film); XCTAssertEqual(d.stocks, was)
    }
    /// A loaded film that was taken off the list is still there to see.
    func testTheLoadedFilmIsAlwaysOnTheScale() async throws {
        let (d, _, cam) = try await deck(); defer { cam.stop(); FilmStock.bring([]) }
        let mine = FilmStock.own(id: "lut-000001aa", name: "Mine") { nil }
        FilmStock.bring([], away: [mine]); d.stock = mine
        XCTAssertEqual(d.seen, mine); d.unfold(.film); XCTAssertEqual(d.seen, mine); XCTAssertEqual(d.stocks.filter { $0 == mine }.count, 1)
    }
    /// Auto lets go of everything set by hand, and the same key brings it back.
    func testAutoKeepsTheSettingsAndGivesThemBack() async throws {
        let (d, m, cam) = try await deck(); defer { cam.stop() }
        d.choose(.iso, 6); d.choose(.white, 5)
        let iso = m.face(.iso).value, white = m.face(.whiteBalance).value
        XCTAssertTrue(d.isSet(.iso)); d.fold()
        d.toggleAuto(); XCTAssertTrue(d.isSlim); XCTAssertFalse(d.isSet(.iso)); XCTAssertTrue(m.isAutomatic(.whiteBalance))
        d.toggleAuto(); XCTAssertFalse(d.isSlim); XCTAssertEqual(m.face(.iso).value, iso); XCTAssertEqual(m.face(.whiteBalance).value, white)
        d.toggleAuto(); d.unfold(.aperture); XCTAssertTrue(m.isPro)             // opening an exposure control leaves Auto
    }

    func testAnotherFilmPartwayThroughARollIsAskedFirst() async throws {
        let (d, _, cam) = try await deck(); defer { cam.stop() }
        var loaded: [String] = [], seen: [String] = []
        d.load = { loaded.append($0.id) }; d.preview = { seen.append($0.id) }
        d.unfold(.film); d.choose(.film, 6); d.fold()                            // an empty roll just changes
        XCTAssertNil(d.asks); XCTAssertEqual(loaded, [FilmStock.all[6].id]); XCTAssertEqual(seen, loaded)
        d.unfold(.film); d.fold(); XCTAssertEqual(loaded.count, 1)               // its own film again: nothing to load
    }

    func testAPerforationSaysLittleAndTheFigureAll() async throws {
        let (d, _, cam) = try await deck(); defer { cam.stop() }
        XCTAssertEqual(d.brief(.focus), "A"); XCTAssertEqual(d.brief(.timer), "–"); XCTAssertEqual(d.brief(.exposure), "0"); XCTAssertEqual(d.brief(.size), "12")
        d.choose(.timer, 2); XCTAssertEqual(d.brief(.timer), "10"); XCTAssertEqual(d.value(.timer), "10 s"); XCTAssertTrue(d.isSet(.timer)); XCTAssertEqual(Preferences.timer, 10)
        d.pick(.histogram); XCTAssertTrue(d.histogram); XCTAssertTrue(Preferences.histogram); XCTAssertNil(d.open)
        d.pick(.print); XCTAssertFalse(d.print)
        XCTAssertFalse(d.items.contains(.depth)); XCTAssertFalse(d.items.contains(.front)); d.hasFront = true; XCTAssertEqual(d.items.last, .front)
        for c in FilmControl.allCases { XCTAssertFalse(c.word.isEmpty); XCTAssertFalse(c.name.isEmpty) }
        XCTAssertEqual(Set(FilmControl.allCases.map(\.mark)).count, FilmControl.allCases.count)
    }

    /// Every switch lights while it is on, goes out when it is off, and is remembered; one that cannot work says why and stays off.
    func testEverySwitchShowsAndKeepsWhatItIs() async throws {
        let (d, m, cam) = try await deck(); defer { cam.stop() }
        Preferences.format = .heif; d.read(); d.hasFront = true
        d.abilities = StillAbilities(sensorRAW: true, proRAW: true, fullMegapixels: 48, depthCamera: true)
        for c in d.items where c.isFlip {
            let was = d.isOn(c); XCTAssertEqual(d.isSet(c), was, "\(c)")
            d.pick(c); XCTAssertEqual(d.isOn(c), !was, "\(c)"); XCTAssertEqual(d.isSet(c), !was, "\(c)"); XCTAssertNil(d.open)
            d.pick(c); XCTAssertEqual(d.isOn(c), was, "\(c)")
        }
        d.pick(.peaking); d.pick(.clipping); d.pick(.grid); XCTAssertTrue(Preferences.peaking); XCTAssertTrue(Preferences.warnClipping); XCTAssertTrue(Preferences.grid)
                d.abilities = StillAbilities(sensorRAW: false, proRAW: false, fullMegapixels: 12); d.pick(.size); XCTAssertEqual(m.refusal, "This camera's largest is 12 MP.")
        d.choose(.format, 2); XCTAssertEqual(d.brief(.format), "RAW"); XCTAssertEqual(m.refusal, StillPlan.note(.raw, d.size, abilities: d.abilities)); XCTAssertNotNil(m.refusal)
    }

    /// Depth takes what it needs (HEIF or JPEG, 12 MP, the 1× lens), says so, and gives back what it took.
    func testDepthTurnsOnFromAnyFormatAndLens() async throws {
        let (d, m, cam) = try await deck(); defer { cam.stop() }
        d.abilities = StillAbilities(sensorRAW: true, proRAW: true, fullMegapixels: 48, depthCamera: true)
        d.camera = cam; d.readLens()
        d.format = .raw; d.size = .full; XCTAssertFalse(d.isOn(.depth))
        let far = try XCTUnwrap(d.backs.last); d.choose(far)
        d.pick(.depth)
        XCTAssertTrue(d.isOn(.depth)); XCTAssertEqual(d.format, .heif); XCTAssertEqual(d.size, .twelve); XCTAssertEqual(d.zoom, 1)
        XCTAssertEqual(m.refusal, "Depth is on: HEIF, 12 MP, 1× lens.")
        d.choose(far); XCTAssertFalse(d.isOn(.depth)); d.pick(.depth); XCTAssertTrue(d.isOn(.depth)); XCTAssertEqual(d.zoom, 1)   // no depth there
        d.pick(.depth); XCTAssertFalse(d.isOn(.depth)); XCTAssertEqual(d.format, .raw); XCTAssertEqual(d.size, .full)
        d.format = .rawJPEG; d.pick(.depth); XCTAssertEqual(d.format, .jpeg)
        d.format = .raw; d.size = .twelve; d.pick(.depth); XCTAssertEqual(d.format, .heif)      // RAW chosen by hand puts it out; a tap brings it back
        d.abilities = StillAbilities(sensorRAW: true, proRAW: true); d.pick(.depth); XCTAssertEqual(m.refusal, "This iPhone has no depth camera.")
    }

    /// The flash as each lens and video can give it; the one chosen comes back with the lens, and a steady light is not remembered.
    func testTheFlashAndTheSteadyLight() async throws {
        let (d, m, cam) = try await deck(); defer { cam.stop() }
        XCTAssertFalse(d.items.contains(.flash))                                  // a lens with neither
        d.abilities = StillAbilities(sensorRAW: true, proRAW: true, flash: true, torch: true)
        XCTAssertTrue(d.items.contains(.flash)); XCTAssertEqual(d.labels(.flash), ["Off", "Auto", "On", "25%", "50%", "75%", "100%"]); XCTAssertEqual(d.brief(.flash), "–"); XCTAssertFalse(d.isSet(.flash))
        d.choose(.bracket, 1); d.choose(.flash, 1); XCTAssertEqual(d.light, .auto); XCTAssertEqual(Preferences.flash, .auto); XCTAssertTrue(d.isSet(.flash))
        XCTAssertEqual(d.bracket, 0); XCTAssertEqual(Preferences.bracket, 0); XCTAssertEqual(m.refusal, "Bracket is off: the flash sets its own light.")
        d.choose(.bracket, 2); XCTAssertEqual(d.light, .off); XCTAssertEqual(Preferences.flash, .off)
        d.choose(.flash, 4); XCTAssertEqual(d.light, .half); XCTAssertEqual(d.value(.flash), "Steady 50%"); XCTAssertEqual(d.bracket, 2)      // steady, the bracket still works
        XCTAssertEqual(Preferences.flash, .off)
        d.abilities.torch = false; XCTAssertEqual(d.light, .off); XCTAssertEqual(d.labels(.flash), ["Off", "Auto", "On"])      // the front camera
        d.abilities.torch = true; XCTAssertEqual(d.light, .half)
        XCTAssertEqual(Flash.offered(films: true, flash: true, torch: true).map(\.label), ["Off", "Auto", "25%", "50%", "75%", "100%"])
        XCTAssertEqual(Flash.offered(films: true, flash: true, torch: false), [.off])
    }

    /// Each scale opens, and moves what it is for.
    func testEveryScaleOpensAndSets() async throws {
        let (d, _, cam) = try await deck(); defer { cam.stop() }
        for c in d.items where !c.isFlip {
            d.pick(c); XCTAssertEqual(d.open, c); d.fold(); XCTAssertNil(d.open, "\(c)")
            guard c != .aperture, c != .film else { continue }                      // fixed on this lens; asked first
            let to = d.labels(c).count / 2 + 1, was = d.value(c)
            d.unfold(c); d.choose(c, min(to, d.labels(c).count - 1)); XCTAssertNotEqual(d.value(c), was, "\(c)"); d.fold()
        }
    }

    /// A slide on a scale moves it a stop a pitch, to the left for higher, and gives only a little past its ends.
    func testAChoiceTurnsWithTheFinger() async throws {
        let (d, _, cam) = try await deck(); defer { cam.stop() }
        Preferences.format = .heif; d.read()
        d.grab(.format); d.turn(.format, by: -d.pitch(.format)); XCTAssertEqual(d.format, .jpeg)
        d.turn(.format, by: -d.pitch(.format) * 9); XCTAssertEqual(d.format, .rawJPEG); XCTAssertGreaterThan(d.at, 3); XCTAssertLessThan(d.at, 6)
        d.release(.format, velocity: 0); XCTAssertEqual(d.at, 3); XCTAssertNil(d.held)
    }

    func testTheZoomBetweenTheLenses() async throws {
        let zooms = [0.5, 1, 2, 4, 8]
        for z in [0.5, 0.7, 1, 2.4, 4, 7.9, 8] { XCTAssertEqual(FilmDeck.zoom(at: FilmDeck.position(z, among: zooms), among: zooms), z, accuracy: 0.001) }
        XCTAssertEqual(FilmDeck.position(2, among: zooms), 2); XCTAssertEqual(FilmDeck.zoom(at: 99, among: zooms), 8); XCTAssertEqual(FilmDeck.zoom(at: -1, among: zooms), 0.5)
        XCTAssertEqual(FilmDeck.written(0.5), ".5×"); XCTAssertEqual(FilmDeck.written(1), "1×"); XCTAssertEqual(FilmDeck.written(2.4), "2.4×")
        let (d, _, cam) = try await deck(); defer { cam.stop() }
        d.zoom(to: 2.4, settled: true); XCTAssertEqual(d.zoom, 2.4); XCTAssertEqual(d.lens?.zoom, 2)
        d.zoom(to: 3.95, settled: true); XCTAssertEqual(d.zoom, 4)                // close enough: the lens holds it
        d.toggleMacro(); XCTAssertTrue(d.isMacro); XCTAssertEqual(d.zoom, 1); d.toggleMacro(); XCTAssertFalse(d.isMacro); XCTAssertEqual(d.lens?.zoom, 1)
        d.turnAround(); XCTAssertEqual(d.lens?.front, true); d.turnAround(); XCTAssertEqual(d.lens?.zoom, 1)
    }

    /// The best camera is run once the finger lifts; while it slides the one running is kept where it reaches.
    func testWhichCameraShowsAZoom() {
        let back = Lens.sorted(Lens.synthetic).filter { !$0.front }
        let far = Lens.at(5, in: back, running: "synthetic.1", settled: true)!
        XCTAssertEqual(far.run.device, "synthetic.4"); XCTAssertEqual(far.run.crop, 1.25, accuracy: 0.001); XCTAssertEqual(far.counts.zoom, 4)
        let sliding = Lens.at(5, in: back, running: "synthetic.1", settled: false)!
        XCTAssertEqual(sliding.run.device, "synthetic.1"); XCTAssertEqual(sliding.run.crop, 5, accuracy: 0.001)
        let wide = Lens.at(0.7, in: back, running: "synthetic.1", settled: false)!           // nothing but the ultra wide sees that much
        XCTAssertEqual(wide.run.device, "synthetic.0.5"); XCTAssertEqual(wide.counts.zoom, 0.5)
        XCTAssertEqual(Lens.at(1, in: back, running: nil, settled: true)?.run.id, "synthetic.1")
    }

    func testTheRollWindsOnAndBack() async throws {
        let (d, _, cam) = try await deck(); defer { cam.stop() }
        d.fill((1...3).map { ReelFrame(id: UUID(), roll: UUID(), number: $0, film: "Blush 400") })
        d.settle(wind: 1); XCTAssertTrue(d.isWound); XCTAssertEqual(d.shown?.number, 3)
        d.settle(wind: 9); XCTAssertEqual(d.wind, 3); XCTAssertEqual(d.shown?.number, 1)
        // A deleted frame: the one before it is in the gate, the newer ones count one less, and with none before it the next one is.
        let reel = d.frames; d.settle(wind: 2); d.drop(reel[1].id); XCTAssertEqual(d.shown?.id, reel[0].id); XCTAssertEqual(d.frames.map(\.number), [1, 3])
        d.drop(reel[0].id); XCTAssertEqual(d.shown?.id, reel[2].id); d.drop(reel[2].id); XCTAssertFalse(d.isWound)
        let same = UUID(); d.fill((1...3).map { ReelFrame(id: UUID(), roll: same, number: $0, film: "Blush 400") }); d.settle(wind: 3)
        d.drop(d.frames[2].id); XCTAssertEqual(d.shown?.number, 1); d.drop(d.frames[0].id); XCTAssertEqual(d.frames.map(\.number), [1])
        d.fill([]); XCTAssertEqual(d.wind, 0); XCTAssertNil(d.shown)
        // A whole roll: every frame has its small picture, and only those near the gate, and the last, a large one.
        let dot = try XCTUnwrap(CGContext(data: nil, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)?.makeImage())
        d.develop = { _, _ in dot }
        d.fill((1...12).map { ReelFrame(id: UUID(), roll: same, number: $0, film: "Blush 400") })
        for f in d.frames { await d.seeSmall(f.id) }
        XCTAssertTrue(d.frames.allSatisfy { $0.small != nil })
        await d.see(d.frames[11].id); await d.see(d.frames[6].id); await d.see(d.frames[1].id)
        XCTAssertEqual(d.frames.filter { $0.image != nil }.map(\.number), [2, 12])
        XCTAssertEqual(FilmSheetRows.aside(0, row: 1), 1); XCTAssertEqual(FilmSheetRows.aside(1, row: 3), 0)
    }
}
