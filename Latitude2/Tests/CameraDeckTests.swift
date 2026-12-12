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

    /// The picture fits its frame's own shape inside a design's rect, centred, never stretched or cropped.
    func testThePictureFitsTheFramesShapeCentredInTheDesignsRect() {
        func near(_ a: CGRect, _ b: CGRect, file: StaticString = #filePath, line: UInt = #line) {
            XCTAssertEqual(a.minX, b.minX, accuracy: 0.001, file: file, line: line); XCTAssertEqual(a.minY, b.minY, accuracy: 0.001, file: file, line: line)
            XCTAssertEqual(a.width, b.width, accuracy: 0.001, file: file, line: line); XCTAssertEqual(a.height, b.height, accuracy: 0.001, file: file, line: line)
        }
        let tall = CGSize(width: 1440, height: 1920)   // 3:4 upright, the back camera's and the synthetic feed's
        near(CameraDeck.fit(tall, in: CGSize(width: 300, height: 400)), CGRect(x: 0, y: 0, width: 300, height: 400))          // Pop: 3:4 already
        near(CameraDeck.fit(tall, in: CGSize(width: 400, height: 600)), CGRect(x: 0, y: 33.333, width: 400, height: 533.333))  // Sheet: 2:3, bars above and below
        near(CameraDeck.fit(tall, in: CGSize(width: 440, height: 956)), CGRect(x: 0, y: 184.667, width: 440, height: 586.667)) // Strata: the whole screen
        near(CameraDeck.fit(CGSize(width: 1920, height: 1440), in: CGSize(width: 400, height: 600)), CGRect(x: 0, y: 150, width: 400, height: 300))  // a 4:3 wide frame
        near(CameraDeck.fit(CGSize(width: 1080, height: 1920), in: CGSize(width: 400, height: 400)), CGRect(x: 87.5, y: 0, width: 225, height: 400)) // 9:16: bars at the sides
        near(CameraDeck.fit(.zero, in: CGSize(width: 400, height: 600)), CGRect(x: 0, y: 0, width: 400, height: 600))        // no frame yet: the whole rect
    }

    /// A new aspect of the same orientation is fitted at once; a flip waits for the held size.
    func testTheFitTakesASameOrientationSizeAtOnceAndHoldsAFlip() {
        let tall = CGSize(width: 1440, height: 1920), tallNarrow = CGSize(width: 1080, height: 1920), wide = CGSize(width: 1920, height: 1440)
        XCTAssertEqual(CameraDeck.fitSize(seen: tallNarrow, held: tall), tallNarrow)
        XCTAssertEqual(CameraDeck.fitSize(seen: wide, held: tall), tall)
        XCTAssertEqual(CameraDeck.fitSize(seen: nil, held: tall), tall)
        XCTAssertNil(CameraDeck.fitSize(seen: nil, held: nil))
    }

    func testShownFallsBackToClassicWhenWideFoldedOrHinged() {
        let fold = CGRect(x: 100, y: 0, width: 8, height: 400)
        XCTAssertEqual(CameraDesign.shown(chosen: .pop, wide: false, fold: nil, hinge: .none), .pop)
        XCTAssertEqual(CameraDesign.shown(chosen: .pop, wide: true, fold: nil, hinge: .none), .classic)
        XCTAssertEqual(CameraDesign.shown(chosen: .loaded, wide: false, fold: fold, hinge: .none), .classic)
        XCTAssertEqual(CameraDesign.shown(chosen: .loaded, wide: false, fold: nil, hinge: .open), .classic)
        XCTAssertEqual(CameraDesign.shown(chosen: .pop, wide: false, fold: nil, hinge: .halfOpen), .classic)
    }

    func testTheWalkthroughWaitsForWhatIsDrawnToChange() {
        XCTAssertFalse(CameraDesign.shownStays(was: .classic, now: .pop, shown: .classic))   // Pop comes up: no walkthrough over it
        XCTAssertFalse(CameraDesign.shownStays(was: .pop, now: .classic, shown: .pop))       // Classic comes up: started by that change
        XCTAssertTrue(CameraDesign.shownStays(was: .classic, now: .classic, shown: .classic))
        XCTAssertTrue(CameraDesign.shownStays(was: .pop, now: .classic, shown: .classic))    // wide: Classic was drawn and still is
        XCTAssertTrue(CameraDesign.shownStays(was: .pop, now: .pop, shown: .pop))
    }

    /// A design's picture focuses on a tap and has no sideways swipe: Classic's swipe changes film unlabelled, round the list, and
    /// starts a new roll mid-roll, which only Classic's film rail explains.
    func testADesignsPictureHasNoFilmSwipe() {
        XCTAssertNil(CameraScreen.designFocus(feed: nil, lensTurns: 0).swipe)
    }

    /// Only Classic reads a grey card from a held shutter: in Pop or Loaded, Pro with WB lit, a 0.8 s hold must still take the photo.
    func testOnlyClassicReadsAGreyCard() throws {
        let renderer = try ViewfinderRenderer(gpu: try GPU.shared())
        for d in CameraDesign.offered {
            let (m, _, _) = model()
            m.isPro = true; m.light(.whiteBalance)
            m.greyCardSample = CameraScreen.greyCardSample(shown: d, renderer: renderer)
            XCTAssertEqual(m.canSetWhiteFromGreyCard, d == .classic, "\(d)")
        }
    }

    private final class Flag: @unchecked Sendable { var up = false }

    /// The body of each design, read as SwiftUI reads it: what it touches of the controls model is what redraws it.
    private func redrawn(_ d: CameraDesign, pro: Bool = false, by change: (ControlsModel, ControlsModelTests.Spy) -> Void) -> Bool {
        let (m, spy, _) = model()
        m.isPro = pro
        let deck = CameraDeck(picture: AnyView(EmptyView()), controls: m, capture: nil, film: FilmStock.all[0],
                              size: CGSize(width: 402, height: 874), safe: Insets(top: 62, bottom: 34), hand: .right,
                              openGallery: {}, openSettings: {}, openFilmSheet: {}, onStepFilm: { _ in }, onStepLens: { _ in },
                              onSetPro: { _ in }, winder: d == .loaded ? Winder(auto: false) : nil)
        let flag = Flag()
        withObservationTracking {
            _ = switch d {
            case .pop: AnyView(PopScreen(deck: deck).body)
            case .sheet: AnyView(SheetScreen(deck: deck).body)
            case .strata: AnyView(StrataScreen(deck: deck).body)
            case .wellglass: AnyView(WellglassScreen(deck: deck).body)
            case .drop: AnyView(DropScreen(deck: deck).body)
            default: AnyView(LoadedScreen(deck: deck).body)
            }
        } onChange: { flag.up = true }
        change(m, spy)
        return flag.up
    }

    /// An exposure reading (about 10 a second on a phone) redraws only a design's small views, never the whole design.
    func testAReadingDoesNotRedrawAWholeDesign() {
        for d in [CameraDesign.pop, .loaded, .sheet, .strata, .wellglass, .drop] {
            for pro in [false, true] {   // Pro's keys show live values: Loaded's edge print reads them
                XCTAssertFalse(redrawn(d, pro: pro) { _, spy in
                    spy.onReadback?(CameraReadback(shutter: 1.0 / 30, iso: 400, aperture: 1.78, lensPosition: 0.6, kelvin: 5200, meterOffset: 0.3, isLocked: false))
                }, "\(d) pro \(pro)")
            }
        }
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

    /// A lens chosen by name goes through the lens step, the places between it and the lens in use along the wheel.
    func testChooseLensStepsAlongTheWheel() {
        let (m, _, _) = model()
        let wheel = Lens.wheel(Lens.synthetic)
        var steps: [Int] = []
        let d = CameraDeck(picture: AnyView(EmptyView()), controls: m, capture: nil, film: FilmStock.all[0], size: .zero, safe: Insets(),
                           hand: .right, openGallery: {}, openSettings: {}, openFilmSheet: {}, onStepFilm: { _ in },
                           onStepLens: { steps.append($0) }, onSetPro: { _ in }, lens: wheel[2], lenses: wheel)
        XCTAssertTrue(wheel[0].front)
        d.chooseLens(wheel[5]); d.chooseLens(wheel[0]); d.chooseLens(wheel[2])
        XCTAssertEqual(steps, [3, -2])   // the lens in use is no step
    }

    func testStepFilmStopsAtTheEndsAndForwardsBetween() {
        // A design's film steps stop at the first and last stock with the end-stop feel; between them they go to the screen's own step.
        let all = FilmStock.all
        func deck(_ film: FilmStock) -> (CameraDeck, ControlsModelTests.Feels, () -> [Int]) {
            let (m, _, feels) = model()
            feels.played = []
            var steps: [Int] = []
            let d = CameraDeck(picture: AnyView(EmptyView()), controls: m, capture: nil, film: film, size: .zero, safe: Insets(),
                               hand: .right, openGallery: {}, openSettings: {}, openFilmSheet: {}, onStepFilm: { steps.append($0) },
                               onStepLens: { _ in }, onSetPro: { _ in })
            return (d, feels, { steps })
        }
        let (first, firstFeels, firstSteps) = deck(all[0])
        first.stepFilm(-1)
        XCTAssertEqual(firstSteps(), [])
        XCTAssertEqual(firstFeels.played, [.wall])
        first.stepFilm(1)
        XCTAssertEqual(firstSteps(), [1])
        first.stepFilm(all.count - 1)                     // the last pack, picked from the first
        XCTAssertEqual(firstSteps(), [1, all.count - 1])
        first.stepFilm(all.count)                         // past the last
        XCTAssertEqual(firstSteps(), [1, all.count - 1])
        XCTAssertEqual(firstFeels.played, [.wall, .wall])

        let (last, lastFeels, lastSteps) = deck(all[all.count - 1])
        last.stepFilm(1)
        XCTAssertEqual(lastSteps(), [])
        XCTAssertEqual(lastFeels.played, [.wall])
        last.stepFilm(-1)
        XCTAssertEqual(lastSteps(), [-1])
    }
}
