#if os(macOS)
import XCTest
import CoreGraphics
import CoreImage
import ImageIO
import UniformTypeIdentifiers
import simd
@testable import LatitudeKit

/// Synthetic negatives: the reference chart exposed through a known film (S, curves, C), printed as transmittance
/// base · 10^(−D') onto 16-bit TIFFs, with a clear rebate strip at the left. The chart is found from explicit corners.
final class FilmFitTests: XCTestCase {
    private let w = 900, h = 600, pitch = 120.0
    private let origin = CGPoint(x: 60, y: 30)
    private let filmBase = SIMD3(0.85, 0.65, 0.45)
    private let rebate = CGRect(x: 5, y: 5, width: 30, height: 590)
    private let trueS: [Double] = [0.85, 0.1, 0.05, 0.08, 0.84, 0.08, 0.03, 0.12, 0.85]
    private let trueC: [Double] = [0.9, 0.07, 0.03, 0.05, 0.88, 0.07, 0.02, 0.1, 0.88]

    /// S-shaped density curves with a toe and a shoulder, a different shape per layer.
    private func logistic(_ dmin: Double, _ range: Double, _ k: Double, _ mid: Double) -> [[Double]] {
        stride(from: -3.0, through: 2.0, by: 0.25).map { [$0, dmin + range / (1 + exp(-k * ($0 - mid)))] }
    }
    private var trueCurves: FilmModel.Curves { .init(r: logistic(0.15, 1.5, 2.2, -0.3), g: logistic(0.25, 1.7, 2.6, -0.1), b: logistic(0.35, 1.6, 3.0, 0.1)) }
    /// Straight lines: the wrong film for these negatives.
    private var wrongCurves: FilmModel.Curves {
        let line = stride(from: -3.0, through: 2.0, by: 1.0).map { [$0, 1 + 0.6 * $0] }
        return .init(r: line, g: line, b: line)
    }

    private var corners: [CGPoint] {
        [origin, CGPoint(x: origin.x + 6.5 * pitch, y: origin.y), CGPoint(x: origin.x + 6.5 * pitch, y: origin.y + 4.5 * pitch),
         CGPoint(x: origin.x, y: origin.y + 4.5 * pitch)]
    }

    /// The negative's density above base for scene light `rgb` exposed `stops` off, through the true film.
    private func density(_ rgb: SIMD3<Double>, stops: Double) -> SIMD3<Double> {
        let m = FilmFit.model(trueCurves, s: trueS, c: trueC)
        let t = m.table().map(Double.init)
        let e = SIMD3((0..<3).map { r in (0..<3).reduce(0.0) { $0 + trueS[r * 3 + $1] * rgb[$1] * pow(2, stops) } })
        let d = SIMD3((0..<3).map { FilmModel.density(t, $0, log10(max(e[$0], 1e-6) / 0.18)) })
        return SIMD3((0..<3).map { r in (0..<3).reduce(0.0) { $0 + trueC[r * 3 + $1] * d[$1] } })
    }

    private func transmittance(_ rgb: SIMD3<Double>, stops: Double) -> SIMD3<Double> {
        let dPrime = density(rgb, stops: stops)
        return filmBase * SIMD3((0..<3).map { pow(10, -dPrime[$0]) })
    }

    /// Writes a 16-bit TIFF of RGB `pixel(x, y)`, tagged linear Display P3 unless `tagged` is false.
    private func writeTIFF(_ url: URL, tagged: Bool = true, space name: CFString = CGColorSpace.linearDisplayP3, float: Bool = false,
                           _ pixel: (Int, Int) -> SIMD3<Double>) throws {
        let space = tagged ? CGColorSpace(name: name)! : CGColorSpaceCreateDeviceRGB()
        let bits = float ? 32 : 16
        var data = Data(count: w * h * 4 * bits / 8)
        data.withUnsafeMutableBytes { raw in
            for y in 0..<h { for x in 0..<w {
                let p = pixel(x, y), i = (y * w + x) * 4
                for c in 0..<4 {
                    let v = c == 3 ? 1 : p[c]
                    if float { raw.storeBytes(of: Float(v), toByteOffset: (i + c) * 4, as: Float.self) }
                    else { raw.storeBytes(of: UInt16((min(max(v, 0), 1) * 65535).rounded()), toByteOffset: (i + c) * 2, as: UInt16.self) }
                }
            } }
        }
        let info: CGBitmapInfo = float ? [.floatComponents, .byteOrder32Little, CGBitmapInfo(rawValue: CGImageAlphaInfo.noneSkipLast.rawValue)]
                                       : [.byteOrder16Little, CGBitmapInfo(rawValue: CGImageAlphaInfo.noneSkipLast.rawValue)]
        let image = try XCTUnwrap(CGImage(width: w, height: h, bitsPerComponent: bits, bitsPerPixel: bits * 4, bytesPerRow: w * bits / 2, space: space,
                                          bitmapInfo: info, provider: CGDataProvider(data: data as CFData)!, decode: nil, shouldInterpolate: false,
                                          intent: .defaultIntent))
        let dest = try XCTUnwrap(CGImageDestinationCreateWithURL(url as CFURL, UTType.tiff.identifier as CFString, 1, nil))
        CGImageDestinationAddImage(dest, image, nil)
        XCTAssertTrue(CGImageDestinationFinalize(dest))
    }

    /// A negative of the chart exposed `stops` off: rebate strip, grey surround, the chart's black frame and its 24 flat patches.
    private func negative(_ dir: URL, _ name: String, stops: Double, tagged: Bool = true, clearRebate: SIMD3<Double>? = nil,
                          blackBorder: Bool = false, space: CFString = CGColorSpace.linearDisplayP3) throws -> URL {
        // The same light, encoded in `space`'s primaries.
        let fromP3 = toP3(CGColorSpace(name: space)!).inverse
        let patches = ColourChart.referenceLinear.map { transmittance($0, stops: stops) }
        let frame = transmittance(SIMD3(repeating: 0.03), stops: stops), surround = transmittance(SIMD3(repeating: 0.2), stops: stops)
        let url = dir.appendingPathComponent(name)
        func pixel(_ x: Int, _ y: Int) -> SIMD3<Double> {
            if blackBorder, y < 12 { return .zero }   // 2% of the picture: the carrier's edge
            if x < 40 { return clearRebate ?? filmBase }
            let u = (Double(x) + 0.5 - origin.x) / pitch, v = (Double(y) + 0.5 - origin.y) / pitch
            guard (0..<6.5).contains(u), (0..<4.5).contains(v) else { return surround }
            let cu = u - 0.25, cv = v - 0.25
            if cu >= 0, cv >= 0, cu < 6, cv < 4, abs(cu - cu.rounded(.down) - 0.5) < 0.45, abs(cv - cv.rounded(.down) - 0.5) < 0.45 {
                return patches[Int(cv) * 6 + Int(cu)]
            }
            return frame
        }
        try writeTIFF(url, tagged: tagged, space: space, float: space != CGColorSpace.linearDisplayP3) { x, y in fromP3 * pixel(x, y) }
        return url
    }

    /// The 3x3 taking linear `space` to linear Display P3: its unit primaries through Core Image's colour management.
    private func toP3(_ space: CGColorSpace) -> simd_double3x3 {
        let p3 = CGColorSpace(name: CGColorSpace.extendedLinearDisplayP3)!
        var px: [Float] = [1, 0, 0, 1, 0, 1, 0, 1, 0, 0, 1, 1], out = [Float](repeating: 0, count: 12)
        let unit = CIImage(bitmapData: Data(bytes: &px, count: 48), bytesPerRow: 48, size: CGSize(width: 3, height: 1), format: .RGBAf, colorSpace: space)
        out.withUnsafeMutableBytes {
            CIContext(options: [.workingColorSpace: p3]).render(unit, toBitmap: $0.baseAddress!, rowBytes: 48,
                                                                bounds: CGRect(x: 0, y: 0, width: 3, height: 1), format: .RGBAf, colorSpace: p3)
        }
        return simd_double3x3(columns: (SIMD3(Double(out[0]), Double(out[1]), Double(out[2])), SIMD3(Double(out[4]), Double(out[5]), Double(out[6])),
                                        SIMD3(Double(out[8]), Double(out[9]), Double(out[10]))))
    }

    private func curvesFile(_ dir: URL, _ curves: FilmModel.Curves) throws -> URL {
        struct Sheet: Encodable { var realName: String, dataSheet: String, curves: FilmModel.Curves }
        let url = dir.appendingPathComponent("curves.json")
        try JSONEncoder().encode(Sheet(realName: "Test Colour 200", dataSheet: "Test sheet E-1, 2026-01", curves: curves)).write(to: url)
        return url
    }

    private func bracket(_ dir: URL, blackBorder: Bool = false) throws -> [URL] {
        try [(-1.0, "m1.tif"), (0, "0.tif"), (1, "p1.tif")].map { try negative(dir, $0.1, stops: $0.0, blackBorder: blackBorder) }
    }

    private func existing(_ id: String, cleared: Bool) -> FilmModel {
        FilmModel(stockID: id, realName: "Old", cleared: cleared, dataSheet: "Old sheet", curves: trueCurves,
                  sensitivity: [1, 0, 0, 0, 1, 0, 0, 0, 1], dye: [1, 0, 0, 0, 1, 0, 0, 0, 1],
                  meanDeltaE: 9, worstDeltaE: 9, shots: 3, passed: false, fitted: "2026-01-01")
    }

    func testInversionRecoversDensity() throws {
        let dir = try temporaryDirectory(), url = dir.appendingPathComponent("flat.tif")
        let dense = SIMD3(0.3, 1.1, 2.0)
        try writeTIFF(url, float: true) { x, _ in x < 40 ? self.filmBase : self.filmBase * SIMD3((0..<3).map { pow(10, -dense[$0]) }) }
        let scan = try FilmFit.loadScan(url, assumeLinear: false)
        let base = try FilmFit.base(scan, rebate, file: "flat.tif")
        for c in 0..<3 { XCTAssertEqual(base[c], filmBase[c], accuracy: 1e-5) }
        for (x, y) in [(100, 10), (500, 300), (899, 599)] {
            let i = (y * w + x) * 4
            for c in 0..<3 {
                XCTAssertEqual(FilmFit.density(Double(scan.pixels[i + c]), base: base[c]), dense[c], accuracy: 1e-4)
                XCTAssertEqual(FilmFit.density(Double(scan.pixels[(y * w + 10) * 4 + c]), base: base[c]), 0, accuracy: 1e-4, "the rebate")
            }
        }
        // An untagged scan is read as linear only when asked.
        let plain = dir.appendingPathComponent("plain.tif")
        try writeTIFF(plain, tagged: false) { _, _ in SIMD3(0.5, 0.25, 0.125) }
        XCTAssertThrowsError(try FilmFit.loadScan(plain, assumeLinear: false))
        let linear = try FilmFit.loadScan(plain, assumeLinear: true)
        for c in 0..<3 { XCTAssertEqual(Double(linear.pixels[c]), [0.5, 0.25, 0.125][c], accuracy: 1e-4) }
    }

    func testFitRecoversAKnownFilm() throws {
        let dir = try temporaryDirectory(), models = dir.appendingPathComponent("FilmModels.json")
        try Data("[]\n".utf8).write(to: models)
        var lines: [String] = []
        let made = try FilmFit.run(try bracket(dir), stock: "petal-160", curves: try curvesFile(dir, trueCurves), base: [rebate], corners: [corners],
                                   bracket: [-1, 0, 1], models: models, today: Date(timeIntervalSince1970: 1_800_000_000), out: { lines.append($0) })
        for i in 0..<9 {
            XCTAssertEqual(made.sensitivity[i], trueS[i], accuracy: 1e-2, "S[\(i)]")
            XCTAssertEqual(made.dye[i], trueC[i], accuracy: 1e-2, "C[\(i)]")
        }
        XCTAssertLessThan(made.meanDeltaE, 1)
        XCTAssertTrue(made.passed)
        XCTAssertFalse(made.cleared, "the tool never clears a name")
        XCTAssertEqual(made.realName, "Test Colour 200")
        XCTAssertEqual(made.shots, 3)
        XCTAssertEqual(try JSONDecoder().decode([FilmModel].self, from: Data(contentsOf: models)), [made])
        // Tool to app: the written entry loads, is valid and attaches to its stock (not cleared, so the name stays).
        let loaded = FilmModels.load(try Data(contentsOf: models))
        XCTAssertEqual(loaded, [made])
        XCTAssertTrue(FilmModels.isValid(made))
        let stock = FilmStock.base.first { $0.id == "petal-160" }!.attaching(loaded)
        XCTAssertEqual(stock.model, made)
        XCTAssertEqual(stock.name, "Petal 160")
        XCTAssertEqual(lines.filter { $0.hasPrefix("Leave-one-out mean ΔE") && $0.contains("PASS") }.count, 1)
        XCTAssertTrue(lines.contains(ChartTool.checkOverlays))
        XCTAssertTrue(["m1.tif", "0.tif", "p1.tif"].allSatisfy {
            lines.contains(ChartTool.overlayURL(for: dir.appendingPathComponent($0)).path)
                && FileManager.default.fileExists(atPath: ChartTool.overlayURL(for: dir.appendingPathComponent($0)).path)
        })
    }

    func testAMismatchFailsAndIsRecorded() throws {
        let dir = try temporaryDirectory(), models = dir.appendingPathComponent("FilmModels.json")
        try ChartTool.encode([existing("blush-400", cleared: false)]).write(to: models)
        var lines: [String] = []
        let made = try FilmFit.run(try bracket(dir), stock: "petal-160", curves: try curvesFile(dir, wrongCurves), base: [rebate], corners: [corners],
                                   models: models, out: { lines.append($0) })
        XCTAssertFalse(made.passed)
        XCTAssertTrue(made.meanDeltaE > FilmFit.passMean || made.worstDeltaE > FilmFit.passWorst)
        XCTAssertEqual(lines.filter { $0.hasPrefix("Leave-one-out mean ΔE") && $0.contains("FAIL") }.count, 1)
        let list = try JSONDecoder().decode([FilmModel].self, from: Data(contentsOf: models))
        XCTAssertEqual(list.map(\.stockID), ["blush-400", "petal-160"], "sorted by stock id")
        XCTAssertEqual(list[1], made)
        XCTAssertTrue(FilmModels.load(try Data(contentsOf: models)).isEmpty, "a failed entry is on record but never used")
    }

    func testABadScanWritesNothing() throws {
        let dir = try temporaryDirectory(), models = dir.appendingPathComponent("FilmModels.json")
        try ChartTool.encode([existing("petal-160", cleared: true)]).write(to: models)
        let before = try Data(contentsOf: models)
        let good = try bracket(dir), curves = try curvesFile(dir, trueCurves)
        func fails(_ what: String, _ needle: String, files: [URL]? = nil, stock: String = "petal-160", base: CGRect? = nil, line: UInt = #line) {
            XCTAssertThrowsError(try FilmFit.run(files ?? good, stock: stock, curves: curves, base: [base ?? rebate], corners: [corners],
                                                 models: models, out: { _ in }), what, line: line) {
                XCTAssertTrue($0.localizedDescription.contains(needle), "\(what): \($0.localizedDescription)", line: line)
            }
            XCTAssertEqual(try? Data(contentsOf: models), before, what, line: line)
        }
        let untagged = try [-1.0, 0, 1].map { try negative(dir, "u\($0).tif", stops: $0, tagged: false) }
        fails("an untagged scan", "has no embedded colour profile", files: untagged)
        fails("a base off the image", "lies off the image", base: CGRect(x: 880, y: 0, width: 40, height: 40))
        let black = try [-1.0, 0, 1].map { try negative(dir, "b\($0).tif", stops: $0, clearRebate: .zero) }
        fails("a base of 0", "reads 0 or less", files: black)
        let white = try [-1.0, 0, 1].map { try negative(dir, "w\($0).tif", stops: $0, clearRebate: SIMD3(repeating: 0.99)) }
        fails("a clipped scan", "the scan is clipped (the rebate or a patch reads white); ask the lab for a flat scan with headroom", files: white)
        fails("two frames", "needs 3 or more frames", files: Array(good.prefix(2)))
        fails("a duplicate frame", "was given twice", files: [good[0], good[1], good[0]])
        let link = dir.appendingPathComponent("link.tif")
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: good[0])
        fails("a frame and a link to it", "was given twice", files: [good[0], good[1], link])
        fails("an unknown stock", "Unknown stock id \"kodak-gold\"", stock: "kodak-gold")
    }

    func testABlackBorderStillFits() throws {
        let dir = try temporaryDirectory(), models = dir.appendingPathComponent("FilmModels.json")
        let made = try FilmFit.run(try bracket(dir, blackBorder: true), stock: "petal-160", curves: try curvesFile(dir, trueCurves), base: [rebate],
                                   corners: [corners], bracket: [-1, 0, 1], models: models, dryRun: true, out: { _ in })
        XCTAssertTrue(made.passed)
        XCTAssertLessThan(made.meanDeltaE, 1)
        XCTAssertFalse(FileManager.default.fileExists(atPath: models.path), "a dry run writes nothing")
    }

    /// One frame's red density off by 15%: the fit on every frame absorbs some of it, the held-out check cannot.
    func testLeaveOneOutIsHarderThanInSample() {
        let gamma = FilmModel.gamma(FilmFit.model(trueCurves, s: [], c: []).table().map(Double.init))
        let frames = [-1.0, 0, 1].enumerated().map { n, stops in
            ColourChart.referenceLinear.map { rgb -> SIMD3<Double> in
                var d = density(rgb, stops: stops)
                if n == 0 { d.x *= 1.15 }
                return SIMD3((0..<3).map { pow(10, d[$0] / gamma) })
            }
        }
        let fit = FilmFit.check(curves: trueCurves, frames: frames, stops: [-1, 0, 1])
        // About 0.736 against 0.719; checking with the all-frames fit in place of the held-out one gives ≤ 0.719, and fails.
        XCTAssertGreaterThan(fit.meanDeltaE, fit.inSampleMeanDeltaE + 0.01)
    }

    /// The figure describes what ships: the fitted entry, loaded as the app loads it and rendered through `FilmModel.apply` on the
    /// reference chart, is as far from the scans as the tool's in-sample figure says. The scans are tagged linear sRGB (float, so
    /// out-of-gamut light survives): decoded to linear P3, the true film still fits and passes.
    func testTheFigureIsWhatTheAppRenders() throws {
        let dir = try temporaryDirectory()
        let files = try [(-1.0, "m1.tif"), (0, "0.tif"), (1, "p1.tif")].map { try negative(dir, $0.1, stops: $0.0, space: CGColorSpace.linearSRGB) }
        var lines: [String] = []
        let made = try FilmFit.run(files, stock: "petal-160", curves: try curvesFile(dir, trueCurves), base: [rebate], corners: [corners],
                                   bracket: [-1, 0, 1], models: dir.appendingPathComponent("m.json"), dryRun: true, out: { lines.append($0) })
        XCTAssertTrue(made.passed)
        XCTAssertLessThan(made.meanDeltaE, 1)
        // The run's own measurement and fit, with the exposures it found.
        let frames = try FilmFit.measure(files, base: [rebate], corners: [corners], gamma: FilmModel.gamma(made.table().map(Double.init)),
                                         assumeLinear: false, detect: ChartTool.detectFrame)
        let fit = FilmFit.check(curves: trueCurves, frames: frames, stops: [-1, 0, 1])
        XCTAssertEqual(fit.sensitivity, made.sensitivity)
        XCTAssertEqual(fit.dye, made.dye)
        XCTAssertEqual(lines.filter { $0.hasPrefix("In-sample mean ΔE \(String(format: "%.2f", fit.inSampleMeanDeltaE)) ") }.count, 1)
        // As the app gets it: through the JSON, loaded and attached.
        let model = try XCTUnwrap(FilmStock.base.first { $0.id == "petal-160" }!.attaching(FilmModels.load(try ChartTool.encode([made]))).model)
        var errors: [Double] = []
        for (k, measured) in zip(fit.inSampleStops, fit.measured) {
            let print = FilmFit.greyMatched(ColourChart.referenceLinear.map { model.apply($0 * pow(2, k), strength: 1) })
            errors += zip(print, measured).map { MatchFigure.deltaE2000(ColourChart.lab(linearP3: $0), ColourChart.lab(linearP3: $1)) }
        }
        // The same arithmetic on the same doubles (JSON round-trips them exactly), so only rounding order can differ.
        XCTAssertEqual(errors.reduce(0, +) / Double(errors.count), fit.inSampleMeanDeltaE, accuracy: 1e-6)
    }

    func testClearedSurvivesARefit() throws {
        let dir = try temporaryDirectory(), models = dir.appendingPathComponent("FilmModels.json")
        try ChartTool.encode([existing("petal-160", cleared: true)]).write(to: models)
        let made = try FilmFit.run(try bracket(dir), stock: "petal-160", curves: try curvesFile(dir, trueCurves), base: [rebate], corners: [corners],
                                   bracket: [-1, 0, 1], models: models, out: { _ in })
        XCTAssertTrue(made.cleared)
        XCTAssertEqual(made.realName, "Test Colour 200")
        let list = try JSONDecoder().decode([FilmModel].self, from: Data(contentsOf: models))
        XCTAssertEqual(list, [made])
        XCTAssertTrue(list[0].passed && list[0].cleared)
        // A new stock is never cleared, whatever is already in the list.
        XCTAssertFalse(FilmFit.merge(existing("blush-400", cleared: true), into: list).first { $0.stockID == "blush-400" }!.cleared)
        // A dry run returns what would be written, cleared included, and leaves the file alone.
        let before = try Data(contentsOf: models)
        let dry = try FilmFit.run(try bracket(dir), stock: "petal-160", curves: try curvesFile(dir, trueCurves), base: [rebate], corners: [corners],
                                  bracket: [-1, 0, 1], models: models, dryRun: true, out: { _ in })
        XCTAssertTrue(dry.cleared)
        XCTAssertEqual(try Data(contentsOf: models), before)
    }
}
#endif
