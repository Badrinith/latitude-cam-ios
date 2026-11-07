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

    /// A top/bottom fold is not a crease: the panel keeps its width on screen.
    func testHorizontalDivisionIsNotACrease() {
        let size = CGSize(width: 669, height: 951)
        let l = WaistLevelLayout.open(size: size, division: CGRect(x: 0, y: 470, width: 669, height: 12))
        XCTAssertGreaterThanOrEqual(l.panel.width, 240)
        XCTAssertGreaterThanOrEqual(l.panel.minX, 0)
        XCTAssertLessThanOrEqual(l.panel.maxX, 669)
        XCTAssertLessThanOrEqual(l.frame.maxX, l.panel.minX)
    }

    func testVerticalDivisionIsTheCrease() {
        let l = WaistLevelLayout.open(size: CGSize(width: 1000, height: 626),
                                      division: CGRect(x: 700, y: 0, width: 10, height: 626))
        XCTAssertEqual(l.panel.minX, 710)   // past the frame (626), so the crease decides
        XCTAssertEqual(l.panel.width, 290)
    }
}
