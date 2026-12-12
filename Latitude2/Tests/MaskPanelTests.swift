import SwiftUI
import UIKit
import XCTest
import LatitudeKit
@testable import Latitude2

/// The Masks group as VoiceOver reads it: the panel hosted in a window and its accessibility tree walked.
@MainActor final class MaskPanelTests: XCTestCase {
    /// SwiftUI builds its accessibility tree only while an assistive client is on, so turn on automation (as KIF does)
    /// rather than depend on VoiceOver or the Accessibility Inspector happening to be running.
    private typealias SetAutomation = @convention(c) (Bool) -> Void
    private static var automation: (set: SetAutomation, was: Bool)?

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

    private func model() throws -> EditorModel {
        let d = try Darkroom(root: FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString), library: MemoryPhotoLibrary())
        let n = Negative(id: UUID(), rollID: UUID(), shotAt: Date(), recipe: .neutral, layers: [.processed], processed: true, photosAssetID: nil)
        return EditorModel(negative: n, darkroom: d)
    }

    private struct Host: View {
        let model: EditorModel
        @State var chosen: UUID?
        @State var overlay = true
        @State var brush = BrushSettings()
        var body: some View {
            ScrollView {
                MaskPanel(model: model, chosen: $chosen, overlay: $overlay, brush: $brush, slider: { t in
                    let v = model.recipe[keyPath: t.key]
                    return ToolSlider(label: t.label, readout: Tool.readout(v, t), position: 0, origin: 0, begin: {}, move: { _ in },
                                      end: {}, reset: {}, adjust: { _ in }, hint: t.hint)
                }, curve: { _ in AnyView(Color.clear.frame(height: 300)) })
            }
            .frame(width: 400, height: 2000)
        }
    }

    struct Element { let label: String, value: String, hint: String, traits: UIAccessibilityTraits, frame: CGRect, object: NSObject }

    private var window: UIWindow?

    /// `reusing` walks the window already up, so state the panel holds (the brush settings) is kept.
    private func elements(_ model: EditorModel, chosen: UUID?, reusing: Bool = false) -> [Element] {
        let window: UIWindow
        if reusing, let w = self.window {
            window = w
        } else {
            self.window?.isHidden = true
            window = UIWindow(frame: CGRect(x: 0, y: 0, width: 400, height: 2000))
            window.rootViewController = UIHostingController(rootView: Host(model: model, chosen: chosen))
            window.makeKeyAndVisible()
        }
        window.layoutIfNeeded()
        RunLoop.main.run(until: Date().addingTimeInterval(0.3))
        var out: [Element] = [], seen = Set<ObjectIdentifier>()
        func walk(_ o: NSObject, depth: Int) {
            guard depth < 60, seen.insert(ObjectIdentifier(o)).inserted, out.count < 200 else { return }
            if o.isAccessibilityElement {
                out.append(Element(label: o.accessibilityLabel ?? "", value: o.accessibilityValue ?? "", hint: o.accessibilityHint ?? "",
                                   traits: o.accessibilityTraits, frame: o.accessibilityFrame, object: o))
                return
            }
            if let kids = o.accessibilityElements, !kids.isEmpty {
                for case let k as NSObject in kids { walk(k, depth: depth + 1) }
            } else if let v = o as? UIView {
                for s in v.subviews { walk(s, depth: depth + 1) }
            }
        }
        walk(window, depth: 0)
        self.window = window
        return out
    }

    private func settle() { RunLoop.main.run(until: Date().addingTimeInterval(0.3)) }

    func testTheChosenMasksControlsReadOut() throws {
        let m = try model()
        let id = try XCTUnwrap(m.addMask(.colour))
        m.change { $0[mask: id].invert = true }
        let all = elements(m, chosen: id)
        func one(_ label: String) throws -> Element { try XCTUnwrap(all.first { $0.label == label }, label) }
        let row = try one("Masks")
        XCTAssertEqual(row.value, "Colour 1"); XCTAssertTrue(row.traits.contains(.adjustable))
        XCTAssertTrue(try one("Invert").traits.contains(.selected))
        XCTAssertTrue(try one("Show mask").traits.contains(.selected))
        let delete = try one("Delete")
        XCTAssertEqual(delete.hint, "Undo brings it back."); XCTAssertTrue(delete.traits.contains(.button))
        XCTAssertEqual(try one("Hue").value, "220°")
        XCTAssertEqual(try one("Amount").value, "100%")
        XCTAssertEqual(try one("Exposure").value, "0.00")
        XCTAssertEqual(all.filter { $0.label == "Light" }.count, 1)
        for e in all {
            XCTAssertFalse(e.label.isEmpty)
            XCTAssertGreaterThanOrEqual(e.frame.height, 44, e.label); XCTAssertGreaterThanOrEqual(e.frame.width, 44, e.label)
        }
    }

    func testTheMasksRowStepsThroughTheMasks() throws {
        let m = try model()
        m.addMask(.brightness); m.addMask(.brush)
        var row = try XCTUnwrap(elements(m, chosen: nil).first { $0.label == "Masks" })
        XCTAssertEqual(row.value, "None")
        row.object.accessibilityIncrement(); settle()
        XCTAssertEqual(row.object.accessibilityValue, "Brightness 1")
        row.object.accessibilityIncrement(); row.object.accessibilityIncrement(); settle()
        XCTAssertEqual(row.object.accessibilityValue, "Brush 2, 0 strokes")       // stops at the last
        row.object.accessibilityDecrement(); row.object.accessibilityDecrement(); settle()
        row = try XCTUnwrap(elements(m, chosen: nil).first { $0.label == "Masks" })
        XCTAssertEqual(row.value, "None")
    }

    func testWithNoMasksTheAddKeysSayWhatTheyAdd() throws {
        let all = elements(try model(), chosen: nil)
        XCTAssertNil(all.first { $0.label == "Masks" })
        XCTAssertEqual(all.filter { $0.traits.contains(.button) }.map(\.label), ["Brightness", "Colour", "Brush"])
        XCTAssertEqual(all.first { $0.label == "Brush" }?.hint, "Adds a brush mask.")
    }

    func testAtEightTheAddKeysAreOffAndSayWhy() throws {
        let m = try model()
        for _ in 0..<8 { m.addMask(.brightness) }
        let all = elements(m, chosen: nil)
        for k in ["Brightness", "Colour", "Brush"] {
            let e = try XCTUnwrap(all.first { $0.label == k && $0.traits.contains(.button) }, k)
            XCTAssertEqual(e.hint, MaskPanel.addHint(count: 8))
            XCTAssertTrue(e.traits.contains(.notEnabled), k)
        }
    }

    func testBrushSettingsReadOut() throws {
        let m = try model()
        let id = try XCTUnwrap(m.addMask(.brush))
        m.change { $0[mask: id].strokes = Array(repeating: BrushStroke(points: [0.5, 0.5]), count: 3) }
        var all = elements(m, chosen: id)
        func one(_ label: String) throws -> Element { try XCTUnwrap(all.first { $0.label == label }, label) }
        XCTAssertEqual(try one("Masks").value, "Brush 1, 3 strokes")
        XCTAssertEqual(try one("Size").value, "30")
        XCTAssertEqual(try one("Feather").value, "50")
        XCTAssertEqual(try one("Flow").value, "100")
        XCTAssertEqual(try one("Amount").value, "100%")
        let erase = try one("Erase")
        XCTAssertTrue(erase.traits.contains(.button)); XCTAssertFalse(erase.traits.contains(.selected))
        XCTAssertTrue(erase.object.accessibilityActivate()); settle()
        all = elements(m, chosen: id, reusing: true)
        XCTAssertTrue(try one("Erase").traits.contains(.selected))
        let clear = try one("Clear")
        XCTAssertFalse(clear.traits.contains(.notEnabled))
        XCTAssertTrue(clear.object.accessibilityActivate()); settle()
        XCTAssertTrue(m.recipe[mask: id].strokes.isEmpty)
        all = elements(m, chosen: id, reusing: true)
        XCTAssertTrue(try one("Clear").traits.contains(.notEnabled))
        for e in all {
            XCTAssertGreaterThanOrEqual(e.frame.height, 44, e.label); XCTAssertGreaterThanOrEqual(e.frame.width, 44, e.label)
        }
    }
}
