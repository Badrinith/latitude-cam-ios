import XCTest
import LatitudeKit
import SwiftUI
@testable import Latitude2

final class ExportSheetTests: XCTestCase {
    /// SwiftUI builds its accessibility tree only while an assistive client is on.
    private typealias SetAutomation = @convention(c) (Bool) -> Void
    nonisolated(unsafe) private static var automation: (set: SetAutomation, was: Bool)?
    override class func setUp() {
        super.setUp()
        guard let lib = dlopen("/usr/lib/libAccessibility.dylib", RTLD_NOW),
              let set = dlsym(lib, "_AXSSetAutomationEnabled"), let get = dlsym(lib, "_AXSAutomationEnabled") else { return }
        let setter = unsafeBitCast(set, to: SetAutomation.self)
        automation = (setter, unsafeBitCast(get, to: (@convention(c) () -> Bool).self)())
        setter(true)
    }
    override class func tearDown() {
        if let a = automation { a.set(a.was) }
        super.tearDown()
    }
    func testButtonCopy() {
        XCTAssertEqual(ExportSheet.buttonTitle(photos: 1, state: .ready), "Export 1 photo")
        XCTAssertEqual(ExportSheet.buttonTitle(photos: 3, state: .ready), "Export 3 photos")
        XCTAssertEqual(ExportSheet.buttonTitle(photos: 3, state: .exporting(done: 2, of: 3)), "Exporting 2 of 3…")
    }
    func testOutOfRangeCopy() {
        XCTAssertEqual(ExportSheet.outOfRangeText(.ready), "Shown after export")
        XCTAssertEqual(ExportSheet.outOfRangeText(.finished(outOfRange: 0)), "None")
        XCTAssertEqual(ExportSheet.outOfRangeText(.finished(outOfRange: 0.023)), "2.3% fitted")
        XCTAssertEqual(ExportSheet.outOfRangeText(.finished(outOfRange: 0.0001)), "Under 0.1% fitted")
    }
    func testSizeCopy() {
        XCTAssertEqual(ExportSheet.sizeText(longEdge: 2048, megapixels: 12), "2048 px")
        XCTAssertEqual(ExportSheet.sizeText(longEdge: nil, megapixels: 12), "Full, 12 MP")
        XCTAssertEqual(ExportSheet.sizeText(longEdge: nil, megapixels: nil), "Full")
    }
    func testCaptionAndOutOfRangeBar() {
        XCTAssertEqual(ExportSheet.caption(roll: "Roll 04", numbers: [12]), "1 frame, Roll 04 / 12")
        XCTAssertEqual(ExportSheet.caption(roll: "Roll 04", numbers: [1, 2, 3]), "3 frames, Roll 04")
        XCTAssertEqual(ExportSheet.outOfRangeFill(.ready), 0)
        XCTAssertEqual(ExportSheet.outOfRangeFill(.finished(outOfRange: 0.008)), 0.08, accuracy: 1e-9)
        XCTAssertEqual(ExportSheet.outOfRangeFill(.finished(outOfRange: 0.5)), 1)
    }
    func testSkippedCopy() {
        XCTAssertEqual(ExportSheet.skippedText([3, 5]), "Frames 03, 05 couldn't be developed and were left out.")
    }

    func testTheHDRFormatLine() {
        XCTAssertEqual(ExportSheet.formatLine(.hdr, .heif10), "HEIF with HDR")
        XCTAssertEqual(ExportSheet.formatLine(.wideColour, .heif10), "HEIF 10-bit")
    }
    func testTheHelpTextNamesHDR() {
        XCTAssertTrue(Guide.groups.flatMap(\.topics).contains { $0.steps.contains("Choose Web, Wide colour, HDR or Print.") })
    }

    /// The sheet in a window, as VoiceOver sees it.
    @MainActor func testTheHDRKeyIsEnabledAndChoosingItSetsTheFormatLine() throws {
        let d = try Darkroom(root: FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString), library: MemoryPhotoLibrary())
        let frame = ExportModel.Frame(negative: Negative(id: UUID(), rollID: UUID(), shotAt: Date(), recipe: .neutral, layers: [.processed], processed: true, photosAssetID: nil), number: 1)
        let model = ExportModel(darkroom: d, rollTitle: "Roll 1", frames: [frame], write: { _, _, _ in 0 })
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 400, height: 900))
        window.rootViewController = UIHostingController(rootView: ExportSheet(model: model))
        window.makeKeyAndVisible()
        func elements() -> [(label: String, traits: UIAccessibilityTraits, frame: CGRect, object: NSObject)] {
            window.layoutIfNeeded(); RunLoop.main.run(until: Date().addingTimeInterval(0.3))
            var out: [(String, UIAccessibilityTraits, CGRect, NSObject)] = [], seen = Set<ObjectIdentifier>()
            func walk(_ o: NSObject, _ depth: Int) {
                guard depth < 60, seen.insert(ObjectIdentifier(o)).inserted else { return }
                if o.isAccessibilityElement { out.append((o.accessibilityLabel ?? "", o.accessibilityTraits, o.accessibilityFrame, o)); return }
                if let kids = o.accessibilityElements, !kids.isEmpty { for case let k as NSObject in kids { walk(k, depth + 1) } }
                else if let v = o as? UIView { for s in v.subviews { walk(s, depth + 1) } }
            }
            walk(window, 0)
            return out
        }
        let key = try XCTUnwrap(elements().first { $0.label == "HDR" })
        XCTAssertFalse(key.traits.contains(.notEnabled))
        XCTAssertGreaterThanOrEqual(key.frame.height, 43.99); XCTAssertGreaterThanOrEqual(key.frame.width, 43.99)
        XCTAssertTrue(key.object.accessibilityActivate())
        XCTAssertEqual(model.destination, .hdr)
        XCTAssertTrue(elements().contains { $0.label.contains("HEIF with HDR") })
    }
}
