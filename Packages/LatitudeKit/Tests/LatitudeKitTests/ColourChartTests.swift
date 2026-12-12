import XCTest
import CoreImage
import simd
@testable import LatitudeKit

final class ColourChartTests: XCTestCase {
    private let known = simd_double3x3(rows: [SIMD3(1.2, -0.1, -0.1), SIMD3(-0.05, 1.1, -0.05), SIMD3(0.0, -0.2, 1.2)])

    /// A shot as a camera with matrix `known⁻¹` would see the chart, under a diagonal white gain.
    private func shot(gain: SIMD3<Double>, noise: Double = 0, seed: UInt64 = 1) -> [SIMD3<Double>] {
        var s = seed
        func rnd() -> Double { s = s &* 6364136223846793005 &+ 1442695040888963407; return Double(s >> 11) / Double(1 << 53) * 2 - 1 }
        return ColourChart.referenceLinear.map { gain * (known.inverse * $0) * (1 + noise * rnd()) }
    }

    func testReferenceHas24Patches() {
        XCTAssertEqual(ColourChart.reference.count, 24)
        XCTAssertEqual(ColourChart.reference[0], SIMD3(37.54, 14.37, 14.92))
        XCTAssertEqual(ColourChart.reference[23], SIMD3(20.64, 0.07, -0.46))
    }

    func testPerfectShotFitsIdentity() {
        let f = ColourChart.fit([ColourChart.referenceLinear])
        for r in 0..<3 { for c in 0..<3 { XCTAssertEqual(f.matrix[c][r], r == c ? 1 : 0, accuracy: 1e-4) } }
        XCTAssertLessThan(f.meanDeltaE, 0.05)
    }

    func testFitRecoversAKnownMatrix() {
        let f = ColourChart.fit([shot(gain: SIMD3(0.5, 0.4, 0.3)), shot(gain: SIMD3(0.9, 0.7, 0.6)), shot(gain: SIMD3(0.2, 0.2, 0.15))])
        var worst = 0.0
        for r in 0..<3 { for c in 0..<3 { worst = max(worst, abs(f.matrix[c][r] - known[c][r])) } }
        print("ColourChartTests recovered-matrix worst entry error \(worst), mean ΔE \(f.meanDeltaE), worst ΔE \(f.worstDeltaE)")
        // Loosened from 1e-3 per ruling 3: the reference greys are not exactly neutral, so the grey gain is slightly off (measured 2.35e-3).
        XCTAssertLessThan(worst, 3e-3)
        XCTAssertLessThan(f.meanDeltaE, 0.1)
    }

    func testNeutralsStayNeutral() {
        let shots = (1...3).map { shot(gain: SIMD3(0.6, 0.5, 0.4) * Double($0) / 2, noise: 0.01, seed: UInt64($0)) }
        let f = ColourChart.fit(shots)
        for r in 0..<3 { XCTAssertEqual(f.matrix[0][r] + f.matrix[1][r] + f.matrix[2][r], 1, accuracy: 1e-9) }
        for s in shots {
            let g = ColourChart.neutralGain(s)
            for p in 18..<24 {
                let lab = ColourChart.lab(linearP3: f.matrix * (g * s[p])), ref = ColourChart.reference[p]
                XCTAssertEqual(lab.y, ref.y, accuracy: 1, "a* of patch \(p + 1)")
                XCTAssertEqual(lab.z, ref.z, accuracy: 1, "b* of patch \(p + 1)")
            }
        }
    }

    func testPatchCentresFollowTheCorners() {
        let flat = ColourChart.patchCentres(corners: [CGPoint(x: 0, y: 0), CGPoint(x: 650, y: 0), CGPoint(x: 650, y: 450), CGPoint(x: 0, y: 450)])
        XCTAssertEqual(flat.count, 24)
        XCTAssertEqual(flat[0].x, 75, accuracy: 1e-9); XCTAssertEqual(flat[0].y, 75, accuracy: 1e-9)
        XCTAssertEqual(flat[1].x - flat[0].x, 100, accuracy: 1e-9)
        XCTAssertEqual(flat[6].y - flat[0].y, 100, accuracy: 1e-9)
        XCTAssertEqual(flat[23].x, 575, accuracy: 1e-9); XCTAssertEqual(flat[23].y, 375, accuracy: 1e-9)

        let a = Double.pi / 6, c = cos(a), s = sin(a)
        func rot(_ p: CGPoint) -> CGPoint { CGPoint(x: 100 + c * (p.x - 100) - s * (p.y - 100), y: 100 + s * (p.x - 100) + c * (p.y - 100)) }
        let turned = ColourChart.patchCentres(corners: [CGPoint(x: 0, y: 0), CGPoint(x: 650, y: 0), CGPoint(x: 650, y: 450), CGPoint(x: 0, y: 450)].map(rot))
        for (p, q) in zip(flat.map(rot), turned) { XCTAssertEqual(p.x, q.x, accuracy: 1e-9); XCTAssertEqual(p.y, q.y, accuracy: 1e-9) }
    }

    /// 650 × 450 chart, 100 px pitch, 25 px margin, painted in linear Display P3 (top-down rows).
    private func chartImage(override: [Int: SIMD3<Double>] = [:]) -> CIImage {
        let w = 650, h = 450
        var px = [Float](repeating: 0.02, count: w * h * 4)
        for y in 0..<h { for x in 0..<w {
            let col = (x - 25) / 100, row = (y - 25) / 100
            var v = SIMD3<Double>(repeating: 0.02)
            if x >= 25, y >= 25, col < 6, row < 4 { let i = row * 6 + col; v = override[i] ?? ColourChart.referenceLinear[i] }
            let i = (y * w + x) * 4
            px[i] = Float(v.x); px[i + 1] = Float(v.y); px[i + 2] = Float(v.z); px[i + 3] = 1
        } }
        let data = px.withUnsafeBufferPointer { Data(buffer: $0) }
        return CIImage(bitmapData: data, bytesPerRow: w * 16, size: CGSize(width: w, height: h), format: .RGBAf,
                       colorSpace: CGColorSpace(name: CGColorSpace.extendedLinearDisplayP3))
    }
    private let corners = [CGPoint(x: 0, y: 0), CGPoint(x: 650, y: 0), CGPoint(x: 650, y: 450), CGPoint(x: 0, y: 450)]

    func testSamplingReadsThePatches() throws {
        let got = try ColourChart.sample(chartImage(), corners: corners)
        for (g, r) in zip(got, ColourChart.referenceLinear) { XCTAssertLessThan(simd_length(g - r), 2e-3) }
    }

    func testClippedPatchThrows() {
        XCTAssertThrowsError(try ColourChart.sample(chartImage(override: [18: SIMD3(1, 1, 1)]), corners: corners)) {
            XCTAssertEqual($0 as? ChartError, .clipped(patch: 19))
        }
    }
}
