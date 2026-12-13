import XCTest
import Metal
import QuartzCore
import SwiftUI
import LatitudeKit
@testable import Latitude2

/// HDR on screen (8B): the layers' two states, and the front mirror following the viewfinder.
@MainActor
final class HDRScreenLayerTests: XCTestCase {
    private func state(_ l: CAMetalLayer) -> (MTLPixelFormat, String?, CALayer.DynamicRange, CGFloat) {
        (l.pixelFormat, l.colorspace?.name as String?, l.preferredDynamicRange, l.contentsHeadroom)
    }

    func testOnIsAnHDRLayer() {
        let l = CAMetalLayer()
        ScreenRange.apply(to: l, hdr: true, sdrFormat: .bgra8Unorm)
        XCTAssertEqual(l.pixelFormat, .rgba16Float)
        XCTAssertEqual(l.colorspace?.name as String?, CGColorSpace.extendedLinearDisplayP3 as String)
        XCTAssertEqual(l.preferredDynamicRange, .high)
        XCTAssertEqual(l.contentsHeadroom, 4)
    }

    func testOffIsTodaysLayer() {
        let l = CAMetalLayer()
        ScreenRange.apply(to: l, hdr: false, sdrFormat: .bgra8Unorm)
        XCTAssertEqual(l.pixelFormat, .bgra8Unorm)
        XCTAssertEqual(l.colorspace?.name as String?, CGColorSpace.displayP3 as String)
        XCTAssertEqual(l.preferredDynamicRange, .standard)
        XCTAssertEqual(l.contentsHeadroom, 0)
        let off = state(l)
        ScreenRange.apply(to: l, hdr: true, sdrFormat: .bgra8Unorm)
        ScreenRange.apply(to: l, hdr: false, sdrFormat: .bgra8Unorm)
        XCTAssertTrue(state(l) == off, "on then off ends where off began")
    }

    /// Both views hosted together; each value of `hdr` given at first and then by an update. The layers as the views set them:
    /// the shared mirror is detached once the view has attached it, so frames from other tests' viewfinders cannot reformat it.
    func testMirrorMatchesTheViewfinder() throws {
        let renderer = try ViewfinderRenderer(gpu: try GPU.shared()), feed = SyntheticFeed()
        func layers(_ root: UIView) -> [CAMetalLayer] {
            var out: [CAMetalLayer] = []
            func walk(_ v: UIView) { if let l = v.layer as? CAMetalLayer { out.append(l) }; v.subviews.forEach(walk) }
            walk(root); return out
        }
        for first in [true, false] {
            let host = UIHostingController(rootView: AnyView(VStack {
                ViewfinderView(renderer: renderer, source: feed, hdr: first); FrontMirrorView(hdr: first)
            }))
            let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 300, height: 400))
            window.rootViewController = host; window.makeKeyAndVisible(); window.layoutIfNeeded()
            FrontMirror.shared.attach(nil)
            for hdr in [first, !first] {
                host.rootView = AnyView(VStack { ViewfinderView(renderer: renderer, source: feed, hdr: hdr); FrontMirrorView(hdr: hdr) })
                window.layoutIfNeeded()
                let deadline = Date().addingTimeInterval(2)
                while layers(window).count < 2 || layers(window).contains(where: { $0.pixelFormat != (hdr ? .rgba16Float : .bgra8Unorm) }), Date() < deadline {
                    RunLoop.main.run(until: Date().addingTimeInterval(0.01))
                }
                let found = layers(window)
                XCTAssertEqual(found.count, 2)
                guard found.count == 2 else { continue }
                XCTAssertTrue(state(found[0]) == state(found[1]), "hdr \(hdr): the mirror's layer is the viewfinder's")
                XCTAssertEqual(found[0].pixelFormat, hdr ? .rgba16Float : .bgra8Unorm)
            }
            window.isHidden = true
        }
        FrontMirror.shared.attach(nil)
    }

    /// A mirror of its own: the shared one also gets frames from any viewfinder another test left running.
    func testMirrorSkipsAMismatchedFrame() throws {
        let gpu = try GPU.shared(), l = CAMetalLayer(), mirror = FrontMirror()
        l.device = gpu.device; l.framebufferOnly = false
        ScreenRange.apply(to: l, hdr: false, sdrFormat: .bgra8Unorm)
        l.drawableSize = CGSize(width: 8, height: 8)
        mirror.attach(l)
        let hdrFrame = try gpu.texture(width: 64, height: 48)
        for _ in 0..<3 { mirror.copy(hdrFrame) }               // rgba16Float into a bgra8Unorm layer, a run of them
        XCTAssertEqual(l.drawableSize, CGSize(width: 8, height: 8), "a frame of another format is skipped, nothing drawn")
        let deadline = Date().addingTimeInterval(2)
        while l.pixelFormat != .rgba16Float, Date() < deadline { RunLoop.main.run(until: Date().addingTimeInterval(0.01)) }
        XCTAssertEqual(l.pixelFormat, .rgba16Float, "after a main-queue turn the layer has the source's format")
        XCTAssertEqual(l.preferredDynamicRange, .high)
        mirror.copy(hdrFrame)
        XCTAssertEqual(l.drawableSize, CGSize(width: 64, height: 48), "a frame of its format is copied")
    }
}
