//
//  WaistLevelLayoutTests.swift
//  LatitudeCam
//
//  The Duo-open layout: square ground glass on the left, every control in a
//  panel that never crosses the crease.
//

import XCTest
@testable import LatitudeCam

final class WaistLevelLayoutTests: XCTestCase {

    func testFrameFillsHeightAndPanelStaysPastCrease() {
        let l = WaistLevelLayout.open(size: CGSize(width: 890, height: 626))
        XCTAssertEqual(l.frame.width, 626)
        XCTAssertEqual(l.frame.height, 626)
        XCTAssertEqual(l.frame.minX, 0)
        XCTAssertGreaterThanOrEqual(l.panel.minX, 445)
        XCTAssertGreaterThanOrEqual(l.panel.width, 240)
        XCTAssertLessThanOrEqual(l.frame.maxX, l.panel.minX)
        XCTAssertEqual(l.panel.maxX, 890)
        XCTAssertEqual(l.panel.height, 626)
    }

    func testNarrowScreenShrinksFrameNotPanel() {
        let l = WaistLevelLayout.open(size: CGSize(width: 700, height: 626))
        XCTAssertGreaterThanOrEqual(l.panel.width, 240)
        XCTAssertGreaterThanOrEqual(l.panel.minX, 350)
        XCTAssertLessThanOrEqual(l.frame.width, 460)
        XCTAssertEqual(l.frame.midY, 313, accuracy: 0.001)   // centred vertically
    }

    func testOcclusionInPanelPushesContentDown() {
        let size = CGSize(width: 890, height: 626)
        XCTAssertEqual(WaistLevelLayout.open(size: size,
                                             occlusions: [CGRect(x: 800, y: 0, width: 40, height: 40)])
                        .panelContentTop, 40)
        XCTAssertEqual(WaistLevelLayout.open(size: size,
                                             occlusions: [CGRect(x: 100, y: 0, width: 40, height: 40)])
                        .panelContentTop, 0)
    }
}
