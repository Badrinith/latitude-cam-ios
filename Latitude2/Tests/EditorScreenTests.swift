import XCTest
import LatitudeKit
@testable import Latitude2

final class EditorScreenTests: XCTestCase {
    func testGroupsInTheMockupsOrder() {
        XCTAssertEqual(EditorGroup.allCases.map(\.title), ["Film", "Light", "Curve", "Colour"])
    }

    func testToolsOfEachGroup() {
        XCTAssertEqual(Tool.tools(.film).map(\.label), ["Strength", "Grain", "Grain size"])
        XCTAssertEqual(Tool.tools(.light).map(\.label), ["Exposure", "Contrast", "Highlights", "Shadows", "Whites", "Blacks"])
        XCTAssertEqual(Tool.tools(.colour).map(\.label), ["Tint", "Vibrance", "Saturation"])
        XCTAssertTrue(Tool.tools(.curve).isEmpty)
    }

    func testReadouts() {
        let light = Tool.tools(.light), film = Tool.tools(.film)
        let exposure = light[0], contrast = light[1]
        XCTAssertEqual(Tool.readout(0.35, exposure), "+0.35")
        XCTAssertEqual(Tool.readout(-1.2, exposure), "−1.20")
        XCTAssertEqual(Tool.readout(0, exposure), "0.00")
        XCTAssertEqual(Tool.readout(0.12, contrast), "+12")
        XCTAssertEqual(Tool.readout(-0.4, contrast), "−40")
        XCTAssertEqual(Tool.readout(0, contrast), "0")
        XCTAssertEqual(Tool.readout(1, film[0]), "100%")
        XCTAssertEqual(Tool.readout(0.18, film[1]), "18")
        XCTAssertEqual(Tool.readout(0.18, film[2]), "18")
        XCTAssertEqual(Tool.readout(kelvin: 3150), "3150 K")
    }

    func testTemperatureSliderIsLinearInMiredsFrom2000To12000() {
        XCTAssertEqual(Tool.kelvin(slider: 0), 2000)
        XCTAssertEqual(Tool.kelvin(slider: 1), 12000)
        XCTAssertEqual(Tool.kelvin(slider: 0.5), 3450)
        XCTAssertEqual(Tool.slider(kelvin: 2000), 0)
        XCTAssertEqual(Tool.slider(kelvin: 12000), 1, accuracy: 1e-9)
    }

    func testEveryRangeHoldsTheNeutralValue() {
        for g in EditorGroup.allCases {
            for t in Tool.tools(g) {
                XCTAssertTrue(t.range.contains(Recipe.neutral[keyPath: t.key]), t.label)
            }
        }
    }
}
