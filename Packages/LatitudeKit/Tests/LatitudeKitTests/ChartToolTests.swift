#if os(macOS)
import XCTest
import CoreImage
import ImageIO
import simd
@testable import LatitudeKit

final class ChartToolTests: XCTestCase {
    private let space = CGColorSpace(name: CGColorSpace.extendedLinearDisplayP3)!
    private let w = 1200, h = 800, pitch = 130.0, angle = 5.0 * Double.pi / 180

    /// What a cell is drawn with: the reference colour, scaled so that no channel clips (unless `gain` says so).
    private func drawn(_ gain: Double = 0.7) -> [SIMD3<Double>] { ColourChart.referenceLinear.map { $0 * gain } }

    /// The chart's four outer corners in pixels (clockwise from top-left), for a chart centred in the picture and turned by `angle`.
    private func corners(shift: CGPoint = .zero) -> [CGPoint] {
        let (c, s) = (cos(angle), sin(angle))
        return [(-3.25, -2.25), (3.25, -2.25), (3.25, 2.25), (-3.25, 2.25)].map { p in
            CGPoint(x: Double(w) / 2 + shift.x + (p.0 * c - p.1 * s) * pitch, y: Double(h) / 2 + shift.y + (p.0 * s + p.1 * c) * pitch)
        }
    }

    /// A dark frame with 24 coloured cells on mid grey, turned by `angle`; row 0 is the top of the picture.
    private func chartImage(gain: Double = 0.7, shift: CGPoint = .zero, withChart: Bool = true, extraTurn: Double = 0) -> CIImage {
        let colours = drawn(gain)
        var px = [Float](repeating: 0, count: w * h * 4)
        let (c, s) = (cos(angle + extraTurn), sin(angle + extraTurn))
        for y in 0..<h { for x in 0..<w {
            var rgb = SIMD3<Float>(repeating: 0.2)
            let dx = Double(x) + 0.5 - Double(w) / 2 - shift.x, dy = Double(y) + 0.5 - Double(h) / 2 - shift.y
            let u = (dx * c + dy * s) / pitch + 3.25, v = (-dx * s + dy * c) / pitch + 2.25   // chart units, frame origin top-left
            if withChart, (0..<6.5).contains(u), (0..<4.5).contains(v) {
                rgb = SIMD3<Float>(repeating: 0.02)
                let cu = u - 0.25, cv = v - 0.25
                if cu >= 0, cv >= 0, cu < 6, cv < 4, abs(cu - cu.rounded(.down) - 0.5) < 0.45, abs(cv - cv.rounded(.down) - 0.5) < 0.45 {
                    let k = colours[Int(cv) * 6 + Int(cu)]
                    rgb = SIMD3<Float>(Float(k.x), Float(k.y), Float(k.z))
                }
            }
            let i = (y * w + x) * 4
            px[i] = rgb.x; px[i + 1] = rgb.y; px[i + 2] = rgb.z; px[i + 3] = 1
        } }
        return CIImage(bitmapData: Data(bytes: px, count: px.count * 4), bytesPerRow: w * 16, size: CGSize(width: w, height: h), format: .RGBAf, colorSpace: space)
    }

    private func shot(_ name: String, in dir: URL, lens: String = "iPhone Test back camera 6.86mm f/1.78", kind: Source = .sensorRAW,
                      image: CIImage? = nil) -> ChartShot {
        ChartShot(url: dir.appendingPathComponent(name), image: image ?? chartImage(), model: "iPhone Test", lens: lens, kind: kind)
    }

    private func entry(_ model: String, _ lens: String, _ kind: Source, mean: Double = 1) -> CameraProfile {
        CameraProfile(model: model, lens: lens, kind: kind, matrix: [1, 0, 0, 0, 1, 0, 0, 0, 1], meanDeltaE: mean, worstDeltaE: 2, shots: 3, fitted: "2026-01-02")
    }

    private func assertSamples(_ got: [SIMD3<Double>], file: StaticString = #filePath, line: UInt = #line) {
        let want = drawn()
        XCTAssertEqual(got.count, 24, file: file, line: line)
        for (g, e) in zip(got, want) { XCTAssertLessThan(simd_length(g - e), 1e-3, "\(g) vs \(e)", file: file, line: line) }
    }

    func testFindsASyntheticChart() throws {
        let dir = try temporaryDirectory()
        let s = try ChartTool.measure(shot("a.dng", in: dir), corners: nil, detect: ChartTool.detectFrame, overlay: nil)
        assertSamples(s)
    }

    func testCornersOverrideDetection() throws {
        let dir = try temporaryDirectory()
        var calls = 0
        let s = try ChartTool.measure(shot("a.dng", in: dir), corners: corners(), detect: { _ in calls += 1; return nil }, overlay: nil)
        XCTAssertEqual(calls, 0, "detection is not called when corners are given")
        assertSamples(s)
    }

    func testOverlayIsWritten() throws {
        let dir = try temporaryDirectory(), a = shot("a.dng", in: dir), out = ChartTool.overlayURL(for: a.url)
        XCTAssertEqual(out.lastPathComponent, "a.dng.chart.png")
        _ = try ChartTool.measure(a, corners: corners(), detect: { _ in nil }, overlay: out)
        let src = try XCTUnwrap(CGImageSourceCreateWithURL(out as CFURL, nil))
        let png = try XCTUnwrap(CGImageSourceCreateImageAtIndex(src, 0, nil))
        XCTAssertEqual(png.width, w); XCTAssertEqual(png.height, h)
        // The middle of patch 1's top edge is on its outline (red, 255/26/26 in Display P3): some pixel next to it is that colour.
        XCTAssertEqual(png.bitsPerPixel, 32)
        let data = try bytes(png), quad = ChartTool.cells(corners())[0]
        let mx = Int((quad[0].x + quad[1].x) / 2), my = Int((quad[0].y + quad[1].y) / 2)
        let hit = (-1...1).flatMap { dy in (-1...1).map { dx in (mx + dx, my + dy) } }.contains { x, y in
            let i = y * png.bytesPerRow + x * 4
            return data[i] > 200 && data[i + 1] < 100 && data[i + 2] < 100
        }
        XCTAssertTrue(hit, "the outline colour is on the outline")
    }

    private func bytes(_ image: CGImage) throws -> Data { try XCTUnwrap(image.dataProvider?.data) as Data }

    func testAChartDrawnUpsideDownIsFoundInOrder() throws {
        let dir = try temporaryDirectory()
        let s = try ChartTool.measure(shot("a.dng", in: dir, image: chartImage(extraTurn: .pi)), corners: nil, detect: ChartTool.detectFrame, overlay: nil)
        assertSamples(s)
    }

    func testGivenCornersMustBeClockwiseAndReadTheChartUpright() throws {
        let dir = try temporaryDirectory(), file = dir.appendingPathComponent("CameraProfiles.json")
        try ChartTool.encode([entry("iPhone A", "wide", .proRAW)]).write(to: file)
        let before = try Data(contentsOf: file), k = corners()
        let wrong = [("mirrored", [k[1], k[0], k[3], k[2]]), ("anticlockwise", [k[0], k[3], k[2], k[1]]), ("upside down", [k[2], k[3], k[0], k[1]])]
        for (what, c) in wrong {
            XCTAssertThrowsError(try ChartTool.run([dir.appendingPathComponent("1.dng")], kind: .sensorRAW, corners: c, profiles: file,
                                                   load: { u, _ in self.shot(u.lastPathComponent, in: dir) }, out: { _ in }), what) {
                XCTAssertTrue($0.localizedDescription.contains("upside down or mirrored"), "\(what): \($0.localizedDescription)")
            }
            XCTAssertEqual(try Data(contentsOf: file), before, what)
        }
    }

    func testTheSameFileTwiceIsRefused() throws {
        let dir = try temporaryDirectory(), f = dir.appendingPathComponent("1.dng")
        XCTAssertThrowsError(try ChartTool.run([f, f], kind: .sensorRAW, profiles: dir.appendingPathComponent("p.json"), dryRun: true,
                                               load: { u, _ in self.shot(u.lastPathComponent, in: dir) }, out: { _ in })) {
            XCTAssertTrue($0.localizedDescription.contains("twice"))
        }
    }

    func testTheRunPrintsTheOverlaysAndTheCheckLine() throws {
        let dir = try temporaryDirectory(), f = dir.appendingPathComponent("1.dng"), p = dir.appendingPathComponent("new.json")
        var lines: [String] = []
        try ChartTool.run([f], kind: .sensorRAW, profiles: p, load: { u, _ in self.shot(u.lastPathComponent, in: dir) }, out: { lines.append($0) })
        let i = try XCTUnwrap(lines.firstIndex { $0.hasPrefix("Mean ΔE") })
        XCTAssertTrue(lines[i...].contains(ChartTool.overlayURL(for: f).path))
        XCTAssertTrue(lines[i...].contains(ChartTool.checkOverlays))
        XCTAssertTrue(lines.contains("Creating \(p.path)"))
        XCTAssertTrue(lines.contains { $0.hasSuffix("grey gain R/G 1.00, B/G 1.00") }, "the report names the grey gain")
    }

    func testTheDecodedTextureIsTurnedUpright() throws {
        // Top-left quadrant red on dark; the decoder renders the texture top row first.
        var px = [Float](repeating: 0.05, count: 8 * 8 * 4)
        for y in 0..<4 { for x in 0..<4 { px[(y * 8 + x) * 4] = 0.9 } }
        for i in 0..<64 { px[i * 4 + 3] = 1 }
        let src = CIImage(bitmapData: Data(bytes: px, count: px.count * 4), bytesPerRow: 8 * 16, size: CGSize(width: 8, height: 8), format: .RGBAf, colorSpace: space)
        let linear = try RawDecoder(gpu: .shared(), profiles: []).decode(src, .init())
        let png = try XCTUnwrap(ChartTool.display(ChartTool.ciImage(linear)))
        let data = try bytes(png)
        XCTAssertGreaterThan(data[0], 200, "row 0, column 0 is the picture's top-left red")
        XCTAssertLessThan(data[(7 * png.bytesPerRow)], 100, "bottom-left is dark")
    }

    func testMergeReplacesOneEntry() throws {
        let list = [entry("iPhone A", "wide", .proRAW), entry("iPhone B", "tele", .sensorRAW), entry("iPhone B", "wide", .sensorRAW), entry("iPhone C", "wide", .proRAW)]
        let new = entry("iPhone B", "tele", .sensorRAW, mean: 0.5)
        let merged = ChartTool.merge(new, into: list)
        XCTAssertEqual(merged.count, 4)
        XCTAssertEqual(merged.map(\.model), list.map(\.model))
        XCTAssertEqual(merged[1], new)
        XCTAssertEqual(Array(merged[0...0]) + Array(merged[2...]), [list[0], list[2], list[3]])
        // A new key is added in sorted place, kind last.
        let added = ChartTool.merge(entry("iPhone B", "tele", .proRAW), into: list)
        XCTAssertEqual(added.map(\.kind), [.proRAW, .proRAW, .sensorRAW, .sensorRAW, .proRAW])
        let text = String(decoding: try ChartTool.encode(merged), as: UTF8.self)
        XCTAssertTrue(text.contains("\"fitted\" : \"2026-01-02\""))
        XCTAssertLessThan(try XCTUnwrap(text.range(of: "\"fitted\"")).lowerBound, try XCTUnwrap(text.range(of: "\"kind\"")).lowerBound, "keys are sorted")
        XCTAssertEqual(try JSONDecoder().decode([CameraProfile].self, from: Data(text.utf8)), merged)
    }

    func testARunFitsAndWritesTheEntry() throws {
        let dir = try temporaryDirectory(), file = dir.appendingPathComponent("CameraProfiles.json")
        let other = entry("iPhone A", "wide", .proRAW)
        try ChartTool.encode([other]).write(to: file)
        var lines: [String] = []
        let files = ["1.dng", "2.dng", "3.dng"].map { dir.appendingPathComponent($0) }
        let made = try ChartTool.run(files, kind: .sensorRAW, profiles: file, today: Date(timeIntervalSince1970: 1_800_000_000),
                                     load: { url, _ in self.shot(url.lastPathComponent, in: dir) }, out: { lines.append($0) })
        XCTAssertEqual(made.shots, 3)
        XCTAssertLessThan(made.meanDeltaE, 0.3, "a perfect synthetic chart fits near identity")
        for i in 0..<3 { XCTAssertEqual(made.matrix[i * 3 + i], 1, accuracy: 0.05) }
        let list = try JSONDecoder().decode([CameraProfile].self, from: Data(contentsOf: file))
        XCTAssertEqual(list, [other, made])
        XCTAssertEqual(made.fitted.count, 10)
        XCTAssertTrue(files.allSatisfy { FileManager.default.fileExists(atPath: ChartTool.overlayURL(for: $0).path) })
        XCTAssertEqual(lines.filter { $0.hasPrefix("Mean ΔE") }.count, 1)
        print(lines.joined(separator: "\n"))
        // A dry run measures and prints but leaves the file alone.
        let before = try Data(contentsOf: file)
        try ChartTool.run(files, kind: .sensorRAW, profiles: file, dryRun: true, load: { url, _ in self.shot(url.lastPathComponent, in: dir) }, out: { _ in })
        XCTAssertEqual(try Data(contentsOf: file), before)
    }

    func testABadShotWritesNothing() throws {
        let dir = try temporaryDirectory(), file = dir.appendingPathComponent("CameraProfiles.json")
        try ChartTool.encode([entry("iPhone A", "wide", .proRAW)]).write(to: file)
        let before = try Data(contentsOf: file)
        let good = { (name: String) in self.shot(name, in: dir) }
        func fails(_ what: String, _ needle: String, files: [String], load: @escaping (String) -> ChartShot,
                   kind: Source = .sensorRAW, corners: [CGPoint]? = nil, line: UInt = #line) {
            XCTAssertThrowsError(try ChartTool.run(files.map { dir.appendingPathComponent($0) }, kind: kind, corners: corners, profiles: file,
                                                   load: { url, _ in load(url.lastPathComponent) }, out: { _ in }), what, line: line) {
                XCTAssertTrue($0.localizedDescription.contains(needle), "\(what): \($0.localizedDescription)", line: line)
            }
            XCTAssertEqual(try? Data(contentsOf: file), before, what, line: line)
        }
        fails("a clipped patch", "patch 19 is clipped", files: ["1.dng", "2.dng"]) { n in
            n == "2.dng" ? self.shot(n, in: dir, image: self.chartImage(gain: 1.2)) : good(n)
        }
        fails("no chart", "no chart was found", files: ["1.dng"]) { n in self.shot(n, in: dir, image: self.chartImage(withChart: false)) }
        fails("another lens", "differs from the first shot in lens", files: ["1.dng", "2.dng"]) { n in
            self.shot(n, in: dir, lens: n == "1.dng" ? "wide" : "tele")
        }
        fails("another kind", "differs from the first shot in kind", files: ["1.dng", "2.dng"]) { n in
            self.shot(n, in: dir, kind: n == "1.dng" ? .proRAW : .sensorRAW)
        }
        fails("a chart partly outside", "outside the picture", files: ["1.dng"], load: good, corners: corners(shift: CGPoint(x: 500, y: 0)))
        fails("a chart outside, found by detection", "outside the picture", files: ["1.dng"], load: good, corners: [CGPoint(x: -5, y: 0), CGPoint(x: 800, y: 0), CGPoint(x: 800, y: 500), CGPoint(x: 0, y: 500)])
        fails("no shots", "No chart photos", files: [], load: good)
        fails("a processed kind", "never profiled", files: ["1.dng"], load: good, kind: .processed)
        fails("a processed shot", "processed picture", files: ["1.dng"]) { n in self.shot(n, in: dir, kind: .processed) }
        let warm = chartImage().applyingFilter("CIColorMatrix", parameters: ["inputRVector": CIVector(x: 1.2, y: 0, z: 0, w: 0)])
        fails("a light that is not neutral", "the light is not neutral enough (R/G 0.83, B/G 1.00)", files: ["1.dng"],
              load: { n in self.shot(n, in: dir, image: warm) })
        fails("corners with two photos", "--corners fits one framing", files: ["1.dng", "2.dng"], load: good, corners: corners())
        fails("black greys", "black", files: ["1.dng"], load: { n in self.shot(n, in: dir, image: self.chartImage(gain: 0)) }, corners: corners())
    }
}
#endif
