import XCTest
import UIKit
import LatitudeKit
@testable import Latitude2

@MainActor final class DeviceTurnTests: XCTestCase {
    func testTheAngleReadsUprightForEachWayTheDeviceIsHeld() {
        XCTAssertEqual(DeviceTurn.angle(for: .portrait, keeping: 55), 0)
        XCTAssertEqual(DeviceTurn.angle(for: .landscapeLeft, keeping: 0), 90)
        XCTAssertEqual(DeviceTurn.angle(for: .landscapeRight, keeping: 0), -90)
        XCTAssertEqual(DeviceTurn.angle(for: .portraitUpsideDown, keeping: 0), 180)
    }
    func testFaceUpFaceDownAndUnknownKeepTheLastAngle() {
        for o: UIDeviceOrientation in [.faceUp, .faceDown, .unknown] { XCTAssertEqual(DeviceTurn.angle(for: o, keeping: 90), 90) }
        let source = DeviceTurnSource()
        source.update(.landscapeRight); source.update(.faceUp)
        XCTAssertEqual(source.degrees, -90)
        source.update(.portrait); XCTAssertEqual(source.degrees, 0)
    }
    func testTheAngleIsZeroWhereTheInterfaceRotatesItself() {
        XCTAssertEqual(DeviceTurn.shown(90, locked: false), 0)
        XCTAssertEqual(DeviceTurn.shown(-90, locked: true), -90)
    }
    func testTheOuterScreenIsPortraitOnlyAndTheInnerScreenTakesEveryOrientation() {
        XCTAssertEqual(OrientationPolicy.supported(screen: CGSize(width: 466, height: 678)), .portrait)
        XCTAssertEqual(OrientationPolicy.supported(screen: CGSize(width: 678, height: 466)), .portrait)   // the same screen, sideways
        XCTAssertEqual(OrientationPolicy.supported(screen: CGSize(width: 440, height: 956)), .portrait)   // a phone
        XCTAssertEqual(OrientationPolicy.supported(screen: CGSize(width: 951, height: 669)), .all)
        XCTAssertEqual(OrientationPolicy.supported(screen: CGSize(width: 669, height: 951)), .all)
    }
    func testTheAppDelegateAnswersByTheWindowsScreen() {
        let outer = UIWindow(frame: CGRect(x: 0, y: 0, width: 10, height: 10))
        // A window without a scene has the main screen, which on a phone simulator is portrait-only, on an iPad all.
        let mask = AppDelegate().application(.shared, supportedInterfaceOrientationsFor: outer)
        XCTAssertEqual(mask, OrientationPolicy.supported(screen: UIScreen.main.bounds.size))
    }
}

@MainActor final class QuickPreviewTests: XCTestCase {
    private func shot() -> CaptureModel.Preview {
        let cs = CGColorSpace(name: CGColorSpace.sRGB)!
        let ctx = CGContext(data: nil, width: 4, height: 4, bitsPerComponent: 8, bytesPerRow: 16, space: cs, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
        return CaptureModel.Preview(id: UUID(), roll: UUID(), image: ctx.makeImage()!)
    }
    func testItShowsWhenOnAndStaysHiddenWhenOff() {
        var on = true
        let m = QuickPreviewModel(seconds: 60, enabled: { on })
        m.offer(shot()); XCTAssertNotNil(m.shot)
        on = false
        m.offer(shot()); XCTAssertNil(m.shot)
    }
    func testANewShotReplacesItAndANilOneClearsIt() {
        let m = QuickPreviewModel(seconds: 60, enabled: { true })
        let a = shot(), b = shot()
        m.offer(a); m.offer(b); XCTAssertEqual(m.shot?.id, b.id)
        m.offer(nil); XCTAssertNil(m.shot)
    }
    func testItFadesAwayAfterItsTime() async throws {
        let m = QuickPreviewModel(seconds: 0.05, enabled: { true })
        m.offer(shot()); XCTAssertNotNil(m.shot)
        try await Task.sleep(for: .milliseconds(300))
        XCTAssertNil(m.shot)
    }
    func testTheCardSitsClearOfEveryControlAndIsBigEnoughToTap() throws {
        // Plain screens, then the Duo as its simulator reports itself (folded: the status strip down the right; open: the strip's
        // corner, with and without the fold; both hands).
        let strip = [CGRect(x: 382, y: 0, width: 84, height: 174)], corner = [CGRect(x: 867, y: 0, width: 84, height: 124)]
        let fold = CGRect(x: 455.5, y: 0, width: 40, height: 669)
        let screens: [(CGSize, Insets, CGRect?, [CGRect], Hand)] = [
            (CGSize(width: 466, height: 678), Insets(top: 20, bottom: 20), nil, [], .right),
            (CGSize(width: 440, height: 956), Insets(top: 20, bottom: 20), nil, [], .right),
            (CGSize(width: 951, height: 669), Insets(top: 20, bottom: 20), nil, [], .right),
            (CGSize(width: 466, height: 678), Insets(bottom: 34, right: 84), nil, strip, .right),
            (CGSize(width: 440, height: 956), Insets(top: 62, bottom: 34), nil, [], .right),
            (CGSize(width: 951, height: 669), Insets(bottom: 34, right: 84), nil, corner, .right),
            (CGSize(width: 951, height: 669), Insets(bottom: 34, right: 84), fold, corner, .right),
            (CGSize(width: 951, height: 669), Insets(bottom: 34, right: 84), fold, corner, .left)]
        for (size, safe, f, cutouts, hand) in screens { for wide in [true, false] {
            let layout = CameraLayout.resolve(size: size, safe: safe, fold: f, cutouts: cutouts, pictureIsWide: wide, hand: hand)
            let avoid = cutouts + (f.map { [$0] } ?? [])
            let card = try XCTUnwrap(QuickPreviewModel.place(layout: layout, size: size, safe: safe, avoid: avoid), "\(size) \(safe)")
            XCTAssertTrue(CGRect(x: safe.left, y: safe.top, width: size.width - safe.left - safe.right, height: size.height - safe.top - safe.bottom).contains(card), "\(size): in the safe area")
            XCTAssertGreaterThan(card.midY, size.height / 2, "\(size) \(safe): it sits low, just above the controls")
            for c in avoid + [layout.film] { XCTAssertFalse(c.intersects(card), "\(size) \(c)") }
            XCTAssertGreaterThanOrEqual(min(card.width, card.height), 44)
            let r = layout.dialRadius
            let disc = CGRect(x: layout.dialCentre.x - r, y: layout.dialCentre.y - r, width: 2 * r, height: 2 * r)
            // A zero-height reading is not drawn (the picture's foot is under the ring there).
            // The half ring's square is kept clear; the quarter ring (a wide screen) is a circle, which the card clears by 8 pt.
            let c = layout.dialCentre, near = CGPoint(x: min(max(c.x, card.minX), card.maxX), y: min(max(c.y, card.minY), card.maxY))
            if layout.dial == .quarter { XCTAssertGreaterThanOrEqual(hypot(c.x - near.x, c.y - near.y), r + 8 - 0.5, "\(size): on the ring") }
            for c in layout.keys + layout.tools + [layout.lens, layout.status, layout.reading] + (layout.dial == .quarter ? [] : [disc]) where c.height > 0 { XCTAssertFalse(c.intersects(card), "\(size) \(c)") }
        } }
    }
}
