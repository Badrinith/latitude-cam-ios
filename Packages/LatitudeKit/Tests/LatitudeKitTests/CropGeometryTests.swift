import XCTest
import simd
@testable import LatitudeKit

/// A fixed sequence, so a tolerance failure reproduces.
struct LCG: RandomNumberGenerator {
    var state: UInt64 = 0x2545_f491_4f6c_dd1d
    mutating func next() -> UInt64 {
        state = state &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
        return state
    }
}

final class CropGeometryTests: XCTestCase {
    private let frame = CGSize(width: 4032, height: 3024)

    private func size(_ c: Crop) -> CGSize { CropGeometry(crop: c, fullSize: frame).outputSize }
    private func aspect(_ a: CropAspect, turned: Bool = false) -> Crop {
        let box = CropGeometry(crop: Crop(), fullSize: frame).transformedSize
        return Crop(aspect: a, turned: turned, rect: CropGeometry.centredRect(aspect: a, turned: turned, transformedSize: box))
    }

    func testOutputSizeForEachAspect() {
        XCTAssertEqual(size(Crop()), frame)
        XCTAssertEqual(size(aspect(.original)), frame)
        XCTAssertEqual(size(aspect(.square)), CGSize(width: 3024, height: 3024))
        XCTAssertEqual(size(aspect(.fourFive)), CGSize(width: 3780, height: 3024))
        XCTAssertEqual(size(aspect(.fourFive, turned: true)), CGSize(width: 2419, height: 3024))
        let r = aspect(.fourFive).rect                                // the largest centred 5:4 rectangle
        XCTAssertEqual(r.height, 1); XCTAssertEqual(r.midX, 0.5, accuracy: 1e-12); XCTAssertEqual(r.midY, 0.5, accuracy: 1e-12)
        XCTAssertEqual(size(Crop(quarterTurns: 1)), CGSize(width: 3024, height: 4032))
        // On a turned (portrait) picture, 4:5 is tall.
        let box = CropGeometry(crop: Crop(quarterTurns: 1), fullSize: frame).transformedSize
        let tall = Crop(aspect: .fourFive, rect: CropGeometry.centredRect(aspect: .fourFive, turned: false, transformedSize: box), quarterTurns: 1)
        XCTAssertEqual(size(tall), CGSize(width: 3024, height: 3780))
    }

    func testAFixedRatioStaysExactInPixels() {
        let rect = aspect(.fourFive).rect                              // chosen on 4032×3024, then lens correction trims the frame
        for full in [CGSize(width: 4030, height: 3022), CGSize(width: 4019, height: 3013), CGSize(width: 4027, height: 3021)] {
            let s = CropGeometry(crop: Crop(aspect: .fourFive, rect: rect), fullSize: full).outputSize
            XCTAssertEqual(s.height, (s.width / 1.25).rounded(), "\(full)")
        }
    }

    func testFlipAndQuarterTurnAreExactPermutations() {
        let full = CGSize(width: 6, height: 4)
        for turns in 0...3 {
            for flipped in [false, true] {
                let g = CropGeometry(crop: Crop(quarterTurns: turns, flipped: flipped), fullSize: full)
                XCTAssertEqual(g.outputSize, turns % 2 == 0 ? full : CGSize(width: 4, height: 6))
                var seen = Set<[Int]>()
                for j in 0..<Int(g.outputSize.height) {
                    for i in 0..<Int(g.outputSize.width) {
                        let s = g.source(ofOutput: CGPoint(x: Double(i) + 0.5, y: Double(j) + 0.5))
                        let si = s.x - 0.5, sj = s.y - 0.5
                        XCTAssertEqual(si, si.rounded(), "\(turns) \(flipped)"); XCTAssertEqual(sj, sj.rounded())
                        XCTAssertTrue((0..<6).contains(Int(si)) && (0..<4).contains(Int(sj)))
                        seen.insert([Int(si), Int(sj)])
                    }
                }
                XCTAssertEqual(seen.count, 24)
            }
        }
        // One clockwise turn: the output's top-left pixel comes from the source's bottom-left.
        let g = CropGeometry(crop: Crop(quarterTurns: 1), fullSize: full)
        XCTAssertEqual(g.source(ofOutput: CGPoint(x: 0.5, y: 0.5)), CGPoint(x: 0.5, y: 3.5))
        let f = CropGeometry(crop: Crop(flipped: true), fullSize: full)
        XCTAssertEqual(f.source(ofOutput: CGPoint(x: 0.5, y: 0.5)), CGPoint(x: 5.5, y: 0.5))
    }

    func testOutputOfSourceInvertsSourceOfOutput() {
        var rng = LCG()
        let c = Crop(aspect: .fourFive, rect: CGRect(x: 0.2, y: 0.15, width: 0.5, height: 0.6), quarterTurns: 3, flipped: true,
                     straighten: 7.5, vertical: 0.6, horizontal: -0.4)
        let g = CropGeometry(crop: c, fullSize: frame)
        for _ in 0..<50 {
            let p = CGPoint(x: Double.random(in: 0...g.outputSize.width, using: &rng), y: Double.random(in: 0...g.outputSize.height, using: &rng))
            let q = g.output(ofSource: g.source(ofOutput: p))
            XCTAssertEqual(q.x, p.x, accuracy: 1e-6); XCTAssertEqual(q.y, p.y, accuracy: 1e-6)
        }
    }

    func testHomographyMatchesSourceOfOutput() {
        var rng = LCG()
        let c = Crop(aspect: .fourFive, rect: CGRect(x: 0.2, y: 0.15, width: 0.5, height: 0.6), quarterTurns: 3, flipped: true,
                     straighten: 7.5, vertical: 0.6, horizontal: -0.4)
        let g = CropGeometry(crop: c, fullSize: frame), H = g.homography
        for _ in 0..<100 {
            let p = CGPoint(x: Double.random(in: 0...g.outputSize.width, using: &rng), y: Double.random(in: 0...g.outputSize.height, using: &rng))
            let q = H * SIMD3<Float>(Float(p.x), Float(p.y), 1), s = g.source(ofOutput: p)
            XCTAssertEqual(Double(q.x / q.z), s.x, accuracy: 1e-3); XCTAssertEqual(Double(q.y / q.z), s.y, accuracy: 1e-3)
        }
    }

    func testClampKeepsCornersInside() {
        for (turns, rect) in [(0, CGRect(x: 0, y: 0, width: 1, height: 1)), (1, CGRect(x: 0, y: 0, width: 0.3, height: 0.3)),
                              (2, CGRect(x: 0.9, y: 0.9, width: 0.1, height: 0.1))] {
            let c = Crop(rect: rect, quarterTurns: turns, straighten: 30, vertical: 0.8, horizontal: 0.8)
            let clamped = CropGeometry.clampedRect(c, fullSize: frame)
            XCTAssertEqual(clamped.width / clamped.height, rect.width / rect.height, accuracy: 1e-9)  // the aspect is kept
            let g = CropGeometry(crop: c, fullSize: frame)
            XCTAssertEqual(g.crop.rect, clamped)
            for p in [CGPoint.zero, CGPoint(x: g.outputSize.width, y: 0), CGPoint(x: 0, y: g.outputSize.height),
                      CGPoint(x: g.outputSize.width, y: g.outputSize.height)] {
                let s = g.source(ofOutput: p)
                XCTAssertTrue(s.x >= -1e-6 && s.y >= -1e-6 && s.x <= frame.width + 1e-6 && s.y <= frame.height + 1e-6, "\(turns) \(s)")
            }
        }
        XCTAssertEqual(CropGeometry.clampedRect(Crop(), fullSize: frame), CGRect(x: 0, y: 0, width: 1, height: 1))
    }

    func testSourceRectContainsTheFootprint() {
        var rng = LCG()
        let c = Crop(rect: CGRect(x: 0.1, y: 0.1, width: 0.7, height: 0.8), quarterTurns: 1, straighten: -12, vertical: -0.5, horizontal: 0.3)
        let g = CropGeometry(crop: c, fullSize: frame)
        let tile = CGRect(x: 512, y: 768, width: 512, height: 512), box = g.sourceRect(forOutput: tile)
        for _ in 0..<400 {
            let p = CGPoint(x: Double.random(in: tile.minX...tile.maxX, using: &rng), y: Double.random(in: tile.minY...tile.maxY, using: &rng))
            XCTAssertTrue(box.contains(g.source(ofOutput: p)), "\(p)")
        }
        XCTAssertTrue(CGRect(origin: .zero, size: frame).contains(box))
    }

    func testUncroppedIsTheWholeBox() {
        let g = CropGeometry(crop: Crop(aspect: .square, rect: CGRect(x: 0.2, y: 0, width: 0.75, height: 1), straighten: 5), fullSize: frame)
        let u = g.uncropped()
        XCTAssertEqual(u.crop.rect, CGRect(x: 0, y: 0, width: 1, height: 1)); XCTAssertEqual(u.transformedSize, g.transformedSize)
        XCTAssertEqual(u.outputSize.width, g.transformedSize.width.rounded())
        XCTAssertEqual(u.outputSize.height, g.transformedSize.height.rounded())     // not forced to the square
        XCTAssertEqual(u.crop.aspect, .original); XCTAssertFalse(u.crop.turned)
        XCTAssertGreaterThan(g.transformedSize.width, frame.width)    // straighten grows the box
    }
}
