import XCTest
import Metal
import CoreGraphics
@testable import LatitudeKit

/// The latitude band's two ranges: the film's, from a Swift copy of the develop shader, and the scene's, from the meter.
final class LatitudeTests: XCTestCase {
    func testEveryStockHoldsMidGrey() {
        for s in FilmStock.all {
            let r = s.latitude()
            XCTAssertLessThan(r.lowerBound, 0, s.id); XCTAssertGreaterThan(r.upperBound, 0, s.id)
            XCTAssertGreaterThan(r.upperBound - r.lowerBound, 4, s.id)
        }
    }
    func testSlideStocksAreNarrowerThanNeutral() {
        let neutral = FilmStock.neutral200.latitude()
        for s in FilmStock.all where s.family == .slide {
            let r = s.latitude()
            XCTAssertLessThan(r.upperBound - r.lowerBound, neutral.upperBound - neutral.lowerBound, s.id)
        }
    }
    func testPushNarrowsAndPullWidens() {
        let s = FilmStock.stock(id: "slate-400")
        func width(_ r: ClosedRange<Double>) -> Double { r.upperBound - r.lowerBound }
        XCTAssertLessThan(width(s.latitude(push: 1)), width(s.latitude()))
        XCTAssertGreaterThan(width(s.latitude(push: -1)), width(s.latitude()))
    }
    func testLowerWhitesKeepsMoreHighlight() {
        let s = FilmStock.neutral200
        XCTAssertGreaterThan(s.latitude(whites: -1).upperBound, s.latitude().upperBound)
    }
    func testNoStrengthIsNeutral() {
        XCTAssertEqual(FilmStock.stock(id: "canyon-50").latitude(strength: 0), FilmStock.neutral200.latitude())
    }
    func testRecipeExposureMovesTheBandTheOtherWay() {
        var r = Recipe.neutral; r.exposure = 1
        let base = FilmStock.neutral200.latitude()
        XCTAssertEqual(r.latitude.lowerBound, base.lowerBound - 1, accuracy: 1e-9)
        XCTAssertEqual(r.latitude.upperBound, base.upperBound - 1, accuracy: 1e-9)
    }

    /// The shader agrees: a wedge rendered through RenderGraph has its limits within a quarter stop of the Swift ones,
    /// measured, as `latitude` does, against the print's own black and white.
    func testTheShaderAgreesWithinAQuarterStop() throws {
        let gpu = try GPU.shared(), graph = try RenderGraph(gpu: gpu)
        let stops = (-160...96).map { Double($0) / 16 }, w = stops.count + 2   // the wedge, then pure black and blinding white
        let t = try gpu.texture(width: w, height: 1)
        var px = [Float16](repeating: 1, count: w * 4)
        for (i, v) in (stops.map { 0.18 * pow(2, $0) } + [0, 65504]).enumerated() { for c in 0..<3 { px[i * 4 + c] = Float16(v) } }
        px.withUnsafeBytes { t.replace(region: MTLRegionMake2D(0, 0, w, 1), mipmapLevel: 0, withBytes: $0.baseAddress!, bytesPerRow: w * 8) }
        let image = LinearImage(texture: t, fullSize: CGSize(width: w, height: 1))
        func linear(_ e: Float) -> Double { let e = Double(e); return e <= 0.04045 ? e / 12.92 : pow((e + 0.055) / 1.055, 2.4) }
        for id in ["canyon-50", "grit-400", "snap-640"] {
            let stock = FilmStock.stock(id: id)
            var recipe = Recipe.neutral; recipe.film = .picking(stock); recipe.film.grain = 0
            let out = gpu.read(try graph.render(image, recipe: recipe, stock: stock, grain: false))
            let y = (0..<w).map { i in 0.2290 * linear(out[i * 4]) + 0.6917 * linear(out[i * 4 + 1]) + 0.0793 * linear(out[i * 4 + 2]) }
            let black = y[w - 2], white = y[w - 1]
            let printed = y.prefix(stops.count).map { v -> Double in
                let n = min(max((v - black) / (white - black), 0), 1)
                return n <= 0.0031308 ? 12.92 * n : 1.055 * pow(n, 1 / 2.4) - 0.055
            }
            let lo = stops[try XCTUnwrap(printed.firstIndex { $0 >= 0.02 })], hi = stops[try XCTUnwrap(printed.lastIndex { $0 <= 0.98 })]
            let swift = stock.latitude()
            XCTAssertEqual(swift.lowerBound, lo, accuracy: 0.25, id)
            XCTAssertEqual(swift.upperBound, hi, accuracy: 0.25, id)
        }
    }

    private func reading(_ shares: [Int: Float]) -> MeterReading {
        var bins = [Float](repeating: 0, count: 56)
        for (i, s) in shares { bins[i] = s }
        return MeterReading(bins: bins, lost: 0, centre: nil)
    }
    func testOneStopSpansNothing() throws {
        XCTAssertEqual(try XCTUnwrap(reading([32: 1]).span()), 0...0)
    }
    func testAWideSceneSpansItsFirstToNinetyNinthPercentile() throws {
        // Half a percent at each end, the rest spread from −4 to +4.
        var shares: [Int: Float] = [0: 0.005, 55: 0.005]
        for i in 16...48 { shares[i] = 0.99 / 33 }
        let r = try XCTUnwrap(reading(shares).span())
        XCTAssertEqual(r.lowerBound, -4, accuracy: 0.26); XCTAssertEqual(r.upperBound, 4, accuracy: 0.26)
    }
    func testAnEmptyReadingHasNoSpan() {
        XCTAssertNil(MeterReading.empty.span())
    }
}
