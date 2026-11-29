//
//  WaistLevelLayoutTests.swift
//  LatitudeCam
//
//  The layout resolver: phone, Duo book and Duo tabletop, nothing on the fold.
//

import XCTest
import SwiftUI
@testable import LatitudeCam

final class WaistLevelLayoutTests: XCTestCase {

    func testPhoneStacksGlassOverPanel() {
        let l = WaistLevelLayout.resolve(size: CGSize(width: 402, height: 874), safe: EdgeInsets(top: 62, leading: 0, bottom: 34, trailing: 0), division: nil, occlusions: [])
        XCTAssertEqual(l.screen, .phone)
        XCTAssertEqual(l.glass.width, l.glass.height)
        XCTAssertEqual(l.glass.width, 378, accuracy: 0.5)
        XCTAssertEqual(l.panel.minY, l.glass.maxY + 14, accuracy: 0.5)
    }

    func testBookKeepsEverythingOffTheFold() {
        let fold = CGRect(x: 437, y: 0, width: 16, height: 626)
        let l = WaistLevelLayout.resolve(size: CGSize(width: 890, height: 626), safe: EdgeInsets(), division: fold, occlusions: [])
        XCTAssertEqual(l.screen, .book)
        XCTAssertLessThanOrEqual(l.glass.maxX, fold.minX - 16 + 0.5)
        XCTAssertGreaterThanOrEqual(l.panel.minX, fold.maxX + 16 - 0.5)
        XCTAssertNotNil(l.caption)
    }

    func testTabletopPutsGlassAboveFold() {
        let fold = CGRect(x: 0, y: 437, width: 626, height: 16)
        let l = WaistLevelLayout.resolve(size: CGSize(width: 626, height: 890), safe: EdgeInsets(), division: fold, occlusions: [])
        XCTAssertEqual(l.screen, .tabletop)
        XCTAssertLessThanOrEqual(l.glass.maxY, fold.minY)
        XCTAssertGreaterThanOrEqual(l.panel.minY, fold.maxY)
    }

    func testTabletopPanelStopsAboveBottomInset() {
        let fold = CGRect(x: 0, y: 437, width: 626, height: 16)
        let l = WaistLevelLayout.resolve(size: CGSize(width: 626, height: 890), safe: EdgeInsets(top: 0, leading: 0, bottom: 20, trailing: 0), division: fold, occlusions: [])
        XCTAssertEqual(l.panel.maxY, 870)
    }

    func testOddDivisionFallsBackToPhone() {
        for d in [CGRect(x: 400, y: 300, width: 20, height: 20), .zero] {
            XCTAssertEqual(WaistLevelLayout.resolve(size: CGSize(width: 626, height: 890), safe: EdgeInsets(), division: d, occlusions: []).screen, .phone)
        }
    }

    func testOcclusionPushesPanelDown() {
        let fold = CGRect(x: 437, y: 0, width: 16, height: 626)
        let l = WaistLevelLayout.resolve(size: CGSize(width: 890, height: 626), safe: EdgeInsets(), division: fold,
                                         occlusions: [CGRect(x: 800, y: 0, width: 40, height: 40)])
        XCTAssertEqual(l.panel.minY, 40)
        XCTAssertEqual(l.panel.maxY, 626)
    }

    func testNoSizeYieldsAnUnusablePanel() {
        let widths = stride(from: 300.0, through: 1400, by: 50), heights = stride(from: 300.0, through: 1400, by: 50)
        for w in widths { for h in heights {
            let divisions: [CGRect?] = [nil, CGRect(x: w / 2 - 8, y: 0, width: 16, height: h), CGRect(x: 0, y: h / 2 - 8, width: w, height: 16)]
            for d in divisions {
                let l = WaistLevelLayout.resolve(size: CGSize(width: w, height: h), safe: EdgeInsets(top: 30, leading: 0, bottom: 20, trailing: 0),
                                                 division: d, occlusions: [CGRect(x: 0, y: 0, width: w, height: h)])
                XCTAssertGreaterThanOrEqual(l.panel.width, 44, "\(w)x\(h) \(String(describing: d))")
                XCTAssertGreaterThanOrEqual(l.panel.height, 44, "\(w)x\(h) \(String(describing: d))")
            }
        } }
    }

    func testPreviewTurnFollowsTheWindow() {
        XCTAssertEqual(WaistLevelScreen.turn(for: .portrait), 0)
        XCTAssertEqual(WaistLevelScreen.turn(for: .landscapeLeft), 90)
        XCTAssertEqual(WaistLevelScreen.turn(for: .portraitUpsideDown), 180)
        XCTAssertEqual(WaistLevelScreen.turn(for: .landscapeRight), 270)
    }
}
