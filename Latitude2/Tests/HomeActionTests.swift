import UIKit
import XCTest
@testable import Latitude2

final class HomeActionTests: XCTestCase {
    /// Every shortcut in the icon's menu is one the app knows, has words and a symbol that exists, and iOS shows no more than four.
    func testTheIconsMenuMatchesTheShortcutsTheAppHandles() throws {
        let items = try XCTUnwrap(Bundle.main.object(forInfoDictionaryKey: "UIApplicationShortcutItems") as? [[String: String]])
        XCTAssertEqual(items.compactMap { $0["UIApplicationShortcutItemType"].flatMap(HomeAction.init(rawValue:)) }, HomeAction.allCases)
        XCTAssertLessThanOrEqual(items.count, 4)
        for i in items {
            XCTAssertFalse(try XCTUnwrap(i["UIApplicationShortcutItemTitle"]).isEmpty)
            XCTAssertNotNil(UIImage(systemName: try XCTUnwrap(i["UIApplicationShortcutItemIconSymbolName"])))
        }
    }
}
