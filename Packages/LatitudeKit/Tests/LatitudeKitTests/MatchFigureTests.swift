import XCTest
import CoreGraphics
@testable import LatitudeKit

final class MatchFigureTests: XCTestCase {
    func testDeltaE2000AgainstSharmaWuDalal() {
        // Sharma, Wu & Dalal (2005), supplementary test data.
        XCTAssertEqual(MatchFigure.deltaE2000(SIMD3(50, 2.6772, -79.7751), SIMD3(50, 0, -82.7485)), 2.0425, accuracy: 1e-4)
        XCTAssertEqual(MatchFigure.deltaE2000(SIMD3(50, 0, 0), SIMD3(50, -1, 2)), 2.3669, accuracy: 1e-4)
        XCTAssertEqual(MatchFigure.deltaE2000(SIMD3(50, 2.5, 0), SIMD3(73, 25, -18)), 27.1492, accuracy: 1e-4)
    }
    func testWhiteIsLabOneHundred() {
        let lab = MatchFigure.lab(sRGB: SIMD3(1, 1, 1))
        XCTAssertEqual(lab.x, 100, accuracy: 0.01); XCTAssertEqual(lab.y, 0, accuracy: 0.01); XCTAssertEqual(lab.z, 0, accuracy: 0.01)
    }
    private func image(_ w: Int, _ h: Int, red: UInt8 = 120) -> CGImage {
        let cs = CGColorSpace(name: CGColorSpace.sRGB)!
        let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4, space: cs, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
        ctx.setFillColor(CGColor(colorSpace: cs, components: [CGFloat(red) / 255, 120.0 / 255, 120.0 / 255, 1])!)
        ctx.fill(CGRect(x: 0, y: 0, width: w, height: h))
        return ctx.makeImage()!
    }
    func testIdenticalImagesMatchExactly() {
        XCTAssertEqual(MatchFigure.figure(live: image(32, 24), still: image(64, 48)) ?? -1, 0, accuracy: 1e-6)
    }
    func testMoreRedIsAFigureAboveOne() throws {
        XCTAssertGreaterThan(try XCTUnwrap(MatchFigure.figure(live: image(32, 24), still: image(32, 24, red: 132))), 1)
    }
    func testDifferentAspectIsNil() {
        XCTAssertNil(MatchFigure.figure(live: image(32, 24), still: image(32, 18)))
    }
    func testANegativeKeepsMatchAndOldRecordsHaveNone() throws {
        var n = Negative(id: UUID(), rollID: UUID(), shotAt: Date(), recipe: .neutral, layers: [.processed], processed: true, photosAssetID: nil)
        XCTAssertNil(n.match)
        n.match = 1.5
        let back = try JSONDecoder().decode(Negative.self, from: JSONEncoder().encode(n))
        XCTAssertEqual(back.match, 1.5); XCTAssertEqual(back.schema, 1)
        let text = String(decoding: try JSONEncoder().encode(Negative(id: UUID(), rollID: UUID(), shotAt: Date(), recipe: .neutral, layers: [], processed: false, photosAssetID: nil)), as: UTF8.self)
        XCTAssertFalse(text.contains("\"match\""))
    }
}
