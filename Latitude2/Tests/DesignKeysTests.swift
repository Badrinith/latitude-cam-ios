import XCTest
import CoreGraphics
import LatitudeKit
@testable import Latitude2

/// Settings and Pro are the same keys in the same place in every design, for either hand: where Classic's top bar has them.
final class DesignKeysTests: XCTestCase {
    func testEveryDesignPutsSettingsAndProWhereClassicDoes() {
        for phone in PopLayoutTests.phones {
            let (size, safe) = (phone.size, phone.safe)
            let keys = CameraDesign.keys(size: size, safe: safe)
            XCTAssertEqual(keys.settings.size, CGSize(width: CameraLayout.toolSide, height: CameraLayout.toolSide), phone.name)
            XCTAssertEqual(keys.pro.size, keys.settings.size, phone.name)
            XCTAssertLessThan(keys.settings.maxX, keys.pro.minX, phone.name)
            if size.height >= 700 {   // shorter, Classic stacks its keys in a column instead of the top bar
                let classic = CameraLayout.resolve(size: size, safe: safe)
                XCTAssertEqual(classic[.settings], keys.settings, "\(phone.name) Classic settings")
                XCTAssertEqual(classic[.pro], keys.pro, "\(phone.name) Classic Pro")
            }
            for hand in [Hand.right, .left] {
                let tag = "\(phone.name) \(hand)"
                let designs: [(String, CGRect, CGRect)] = [
                    { let l = PopLayout.resolve(size: size, safe: safe, hand: hand, flapOpen: false); return ("Pop", l.settings, l.pro) }(),
                    { let l = PopLayout.resolve(size: size, safe: safe, hand: hand, flapOpen: true); return ("Pop open", l.settings, l.pro) }(),
                    { let l = LoadedLayout.resolve(size: size, safe: safe, hand: hand); return ("Loaded", l.settings, l.pro) }(),
                    { let l = SheetLayout.resolve(size: size, safe: safe, hand: hand, rulerOpen: false); return ("Sheet", l.settings, l.pro) }(),
                    { let l = SheetLayout.resolve(size: size, safe: safe, hand: hand, rulerOpen: true); return ("Sheet ruler", l.settings, l.pro) }(),
                    { let l = StrataLayout.resolve(size: size, safe: safe, hand: hand, lifted: .light); return ("Strata", l.settings, l.pro) }(),
                    { let l = WellglassLayout.resolve(size: size, safe: safe, hand: hand, keys: 4); return ("Wellglass", l.settings, l.pro) }(),
                    { let l = DropLayout.resolve(size: size, safe: safe, hand: hand, place: nil); return ("Drop", l.settings, l.pro) }(),
                ]
                for (name, settings, pro) in designs {
                    XCTAssertEqual(settings, keys.settings, "\(tag) \(name) settings")
                    XCTAssertEqual(pro, keys.pro, "\(tag) \(name) Pro")
                }
            }
        }
    }
}
