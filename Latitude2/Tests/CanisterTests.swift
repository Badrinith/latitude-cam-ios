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
