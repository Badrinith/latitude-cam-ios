import LatitudeKit
import XCTest
@testable import Latitude2

/// A picture on its way from the gate into the gallery's key.
@MainActor final class CanisterTests: XCTestCase {
    func testItLeavesFromRestNeverTurnsBackAndIsAllIn() {
        let from: ClosedRange<CGFloat> = 86...657, mouth: CGFloat = 864
        func at(_ t: Double) -> Canister { Canister(at: t, from: from, mouth: mouth) }
        let start = at(0), end = at(Canister.time)
        XCTAssertEqual(start.far, 86); XCTAssertEqual(start.near, 657); XCTAssertEqual(start.length, 571); XCTAssertEqual(start.bend, 0, "exactly over the picture")
        XCTAssertEqual(end.far, mouth, accuracy: 0.001); XCTAssertEqual(at(9), at(10), "and it stays in")
        var was = start, speed: CGFloat = 0
        for i in 1...66 {
            let c = at(Double(i) / 100), v = c.far - was.far
            XCTAssertGreaterThanOrEqual(c.near, was.near); XCTAssertLessThanOrEqual(c.near, mouth)
            XCTAssertGreaterThan(v, speed, "ever faster, at \(i)"); speed = v
            if Double(i) / 100 > Canister.grip + 0.01 { XCTAssertEqual(c.length, was.length, accuracy: 0.001, "in the mouth it is not stretched any more") }
            was = c
        }
        XCTAssertLessThan(at(0.02).far - 86, 1, "no jump at the start")
    }

    private func image(_ v: CGFloat) -> CGImage {
        let c = CGContext(data: nil, width: 4, height: 4, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        c.setFillColor(gray: v, alpha: 1); c.fill([CGRect(x: 0, y: 0, width: 4, height: 4)]); return c.makeImage()!
    }
    private func deck(calm: Bool) -> (FilmDeck, () -> [ControlFeel]) {
        final class Felt { var all: [ControlFeel] = [] }
        let felt = Felt(), d = FilmDeck(controls: ControlsModel(camera: SyntheticFeed(), feel: FilmDeckTests.Quiet(), reduceMotion: { calm }))
        d.feel = { felt.all.append($0) }; d.calm = { calm }
        return (d, { felt.all })
    }
    private func take(_ d: FilmDeck, _ i: CGImage) { d.took(.init(id: UUID(), roll: UUID(), image: i), number: 1, film: "Neutral") }

    func testItsShaderCompiles() { XCTAssertNotNil(CanisterLayer.gpu); XCTAssertNotNil(CanisterLayer.gpu?.picture(image(0.5))) }

    func testTheKeyShowsAPictureOnlyOnceItHasLanded() {
        let (d, felt) = deck(calm: false), a = image(0.2), b = image(0.5), clip = image(0.8)
        take(d, a); XCTAssertNil(d.pocket)
        take(d, b); d.filmed(clip); XCTAssertEqual(d.flights.count, 3); XCTAssertNil(d.pocket)      // three in a row, none lost
        d.land(d.flights[0].id); XCTAssertIdentical(d.pocket, a)
        d.land(d.flights[0].id); XCTAssertIdentical(d.pocket, b)
        let last = d.flights[0].id
        d.land(last); d.land(last); XCTAssertIdentical(d.pocket, clip); XCTAssertEqual(d.landings, 3); XCTAssertEqual(felt(), [.lockBump, .lockBump, .lockBump])
        take(d, a); XCTAssertIdentical(d.pocket, clip); d.land(d.flights[0].id); XCTAssertIdentical(d.pocket, a)
    }
    /// The viewfinder's picture stands in only until the photograph itself is developed, and is then not developed again.
    func testThePhotographTakesTheViewfindersPlace() async {
        let (d, _) = deck(calm: true), live = image(0.8), real = image(0.4); var asked = 0
        d.develop = { _, _ in asked += 1; return real }
        take(d, live); XCTAssertIdentical(d.frames[0].image, live); XCTAssertTrue(d.frames[0].isQuick)
        await d.see(d.frames[0].id); XCTAssertIdentical(d.frames[0].image, real); XCTAssertFalse(d.frames[0].isQuick)
        await d.see(d.frames[0].id); XCTAssertEqual(asked, 1)
    }
    func testASelfieIsTurnedAsItsPhotographIs() throws {
        let c = CGContext(data: nil, width: 4, height: 2, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.displayP3)!, bitmapInfo: CGImageAlphaInfo.noneSkipFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue)!
        c.setFillColor(gray: 0, alpha: 1); c.fill([CGRect(x: 0, y: 0, width: 4, height: 2)]); c.setFillColor(gray: 1, alpha: 1); c.fill([CGRect(x: 0, y: 1, width: 1, height: 1)])
        func white(_ i: CGImage) -> [Int] { let d = i.dataProvider!.data! as Data; return (0..<8).filter { d[($0 / 4) * i.bytesPerRow + ($0 % 4) * 4] > 200 } }
        let was = c.makeImage()!, turned = try XCTUnwrap(was.unmirrored)
        XCTAssertEqual(white(was), [0]); XCTAssertEqual(white(turned), [3]); XCTAssertEqual(turned.colorSpace, was.colorSpace)
    }
    func testADeletedPictureRunsIntoTheBinAndThePageWaitsForTheLastOne() async {
        let run = BinRun(); var felt: [ControlFeel] = []; run.feel = { felt.append($0) }
        await run.take(image(0.2), of: "a", isLast: true, calm: false)
        XCTAssertNil(run.flight, "no bin on the page yet: nothing to wait for"); XCTAssertEqual(felt, [.lockBump])
        run.room = CGRect(x: 0, y: 60, width: 400, height: 600); run.mark = CGRect(x: 20, y: 800, width: 22, height: 22)
        XCTAssertFalse(run.isSideways); XCTAssertEqual(run.way, CGVector(dx: 0, dy: 1))
        await run.take(image(0.2), of: "a", isLast: true, calm: true); XCTAssertNil(run.flight, "Reduce Motion")
        await run.take(image(0.2), of: "a", isLast: false, calm: false)
        XCTAssertNotNil(run.flight); XCTAssertEqual(run.leaving, "a")
        run.land(UUID()); XCTAssertNotNil(run.flight, "another one's landing")
        run.land(run.flight!.id); XCTAssertNil(run.flight); XCTAssertEqual(run.landings, 1); XCTAssertEqual(felt, [.lockBump, .lockBump, .tick, .lockBump])
        var over = false
        let last = Task { await run.take(image(0.5), of: "b", isLast: true, calm: false); over = true }
        try? await Task.sleep(for: .milliseconds(80)); XCTAssertFalse(over, "the page stays until it is in")
        run.land(run.flight!.id); await last.value; XCTAssertTrue(over)
        run.mark = CGRect(x: 1230, y: 300, width: 22, height: 22); XCTAssertTrue(run.isSideways); XCTAssertEqual(run.way.dx, 1)      // the Duo's side strip
    }
    func testUnderReduceMotionNothingFlies() {
        let (d, felt) = deck(calm: true), a = image(0.2)
        take(d, a); XCTAssertTrue(d.flights.isEmpty); XCTAssertIdentical(d.pocket, a); XCTAssertEqual(d.wind, 0); XCTAssertEqual(felt(), [])
    }
    func testTheClipsFrameMakesRoomForTheLastPhotograph() async throws {
        let (d, _) = deck(calm: false), a = image(0.2)
        take(d, a); d.land(d.flights[0].id); d.filmed(image(0.8)); d.land(d.flights[0].id)
        d.clipsSaved()
        for _ in 0..<100 where d.clipFrame != nil { try await Task.sleep(for: .milliseconds(50)) }
        XCTAssertIdentical(d.pocket, a)
    }
}
