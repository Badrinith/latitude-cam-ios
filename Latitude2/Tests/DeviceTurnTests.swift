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
        for size in [CGSize(width: 466, height: 678), CGSize(width: 440, height: 956), CGSize(width: 951, height: 669)] {
            let safe = Insets(top: 20, bottom: 20)
            let layout = CameraLayout.resolve(size: size, safe: safe)
            let card = try XCTUnwrap(QuickPreviewModel.place(layout: layout, size: size, safe: safe, avoid: []), "\(size)")
            XCTAssertGreaterThanOrEqual(min(card.width, card.height), 44)
            if size.height > size.width { XCTAssertGreaterThan(card.midY, size.height / 2, "\(size): upright it sits low, just above the controls") }   // sideways the meter fills the free edge
            let r = layout.dialRadius
            let disc = CGRect(x: layout.dialCentre.x - r, y: layout.dialCentre.y - r, width: 2 * r, height: 2 * r)
            // A zero-height reading is not drawn (the picture's foot is under the ring there).
            for c in layout.keys + layout.tools + [layout.lens, layout.status, layout.reading, disc] where c.height > 0 { XCTAssertFalse(c.intersects(card), "\(size) \(c)") }
        }
    }
}
