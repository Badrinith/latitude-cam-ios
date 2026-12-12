import XCTest
import Metal
@testable import LatitudeKit

final class SpeedTests: XCTestCase {
    func testPreviewDevelopTime() async throws {
        let gpu = try GPU.shared(), store = try NegativeStore(root: try temporaryDirectory())
        let n = Negative(id: UUID(), rollID: UUID(), shotAt: Date(), recipe: .neutral, layers: [.sensorRAW], processed: false, photosAssetID: nil)
        try await store.add(n, files: [.sensorRAW: try fixture("sensor.dng")])
        let dev = try Developer(gpu: gpu, store: store)
        _ = try await dev.preview(n.id, longEdge: 1200)            // warm up: shader compile, decoder
        let t0 = Date(); for _ in 0..<5 { _ = try await dev.preview(n.id, longEdge: 1200) }
        let each = Date().timeIntervalSince(t0) / 5
        print("PREVIEW_SECONDS \(each)")
        XCTAssertLessThan(each, 1.0)   // a loose guard on the Mac; the 100 ms target is checked on the phone in phase 2
    }
}

extension Recipe {
    static var everyDetailTool: Recipe {
        var r = Recipe.neutral
        r.detail = Detail(sharpen: 1, clarity: 1, texture: 1, dehaze: 0.5, noise: 1, colourNoise: 1)
        return r
    }
}

final class DetailSpeedTests: XCTestCase {
    func testPreviewDevelopTimeWithDetail() async throws {
        let gpu = try GPU.shared(), store = try NegativeStore(root: try temporaryDirectory())
        let n = Negative(id: UUID(), rollID: UUID(), shotAt: Date(), recipe: .neutral, layers: [.sensorRAW], processed: false, photosAssetID: nil)
        try await store.add(n, files: [.sensorRAW: try fixture("sensor.dng")])
        let dev = try Developer(gpu: gpu, store: store)
        _ = try await dev.preview(n.id, recipe: .everyDetailTool, longEdge: 1200)
        let t0 = Date(); for _ in 0..<5 { _ = try await dev.preview(n.id, recipe: .everyDetailTool, longEdge: 1200) }
        let each = Date().timeIntervalSince(t0) / 5
        print("PREVIEW_DETAIL_SECONDS \(each)")
        XCTAssertLessThan(each, 1.0)
    }

    func testPreviewDevelopTimeWithDetailMasks() async throws {
        let gpu = try GPU.shared(), store = try NegativeStore(root: try temporaryDirectory())
        let n = Negative(id: UUID(), rollID: UUID(), shotAt: Date(), recipe: .neutral, layers: [.sensorRAW], processed: false, photosAssetID: nil)
        try await store.add(n, files: [.sensorRAW: try fixture("sensor.dng")])
        let dev = try Developer(gpu: gpu, store: store)
        var r = Recipe.neutral
        for y in [0.3, 0.7] {
            var m = Mask(kind: .brush); m.local.clarity = 1
            m.strokes = [BrushStroke(points: [0.1, y, 0.9, y], radius: 0.15)]
            r.masks.append(m)
        }
        _ = try await dev.preview(n.id, recipe: r, longEdge: 1200)
        let t0 = Date(); for _ in 0..<5 { _ = try await dev.preview(n.id, recipe: r, longEdge: 1200) }
        let each = Date().timeIntervalSince(t0) / 5
        print("PREVIEW_DETAIL_MASK_SECONDS \(each)")
        XCTAssertLessThan(each, 1.0)
    }

    func testFullExportTimeWithDetail() async throws {
        let gpu = try GPU.shared(), store = try NegativeStore(root: try temporaryDirectory())
        let n = Negative(id: UUID(), rollID: UUID(), shotAt: Date(), recipe: .everyDetailTool, layers: [.sensorRAW], processed: false, photosAssetID: nil)
        try await store.add(n, files: [.sensorRAW: try fixture("sensor.dng")])
        let dev = try Developer(gpu: gpu, store: store), ex = Exporter(developer: dev, gpu: gpu)
        let out = try temporaryDirectory().appendingPathComponent("o.heic")
        _ = try await ex.export(n.id, to: out)
        let t0 = Date(); _ = try await ex.export(n.id, to: out)
        let each = Date().timeIntervalSince(t0)
        print("EXPORT_DETAIL_SECONDS \(each)")
        XCTAssertLessThan(each, 4.0)   // loose, on the Mac; the phone target is checked on the Duo
    }
}

final class ExportSpeedTests: XCTestCase {
    func testFullExportTime() async throws {
        let gpu = try GPU.shared(), store = try NegativeStore(root: try temporaryDirectory())
        let n = Negative(id: UUID(), rollID: UUID(), shotAt: Date(), recipe: .neutral, layers: [.sensorRAW], processed: false, photosAssetID: nil)
        try await store.add(n, files: [.sensorRAW: try fixture("sensor.dng")])
        let dev = try Developer(gpu: gpu, store: store), ex = Exporter(developer: dev, gpu: gpu)
        let out = try temporaryDirectory().appendingPathComponent("o.heic")
        _ = try await ex.export(n.id, to: out)
        let t0 = Date(); _ = try await ex.export(n.id, to: out)
        let each = Date().timeIntervalSince(t0)
        print("EXPORT_SECONDS \(each)")
        XCTAssertLessThan(each, 1.0)   // was about 4 s in a Debug build before Accelerate took over the per-pixel copy
    }

    func testWebExportTime() async throws {
        let gpu = try GPU.shared(), store = try NegativeStore(root: try temporaryDirectory())
        let n = Negative(id: UUID(), rollID: UUID(), shotAt: Date(), recipe: .neutral, layers: [.sensorRAW], processed: false, photosAssetID: nil)
        try await store.add(n, files: [.sensorRAW: try fixture("sensor.dng")])
        let dev = try Developer(gpu: gpu, store: store), ex = Exporter(developer: dev, gpu: gpu)
        let out = try temporaryDirectory().appendingPathComponent("o.jpg")
        _ = try await ex.export(n.id, source: .sensorRAW, options: .web, to: out)
        let t0 = Date(); _ = try await ex.export(n.id, source: .sensorRAW, options: .web, to: out)
        let each = Date().timeIntervalSince(t0)
        print("WEB_EXPORT_SECONDS \(each)")
        // Debug builds only: about 2.4 s measured (1 s is out of reach there, where the per-pixel gather and scatter loops are not
        // optimised). It was 18 s before the decode table, the planar Accelerate arithmetic and the scalar fit.
        XCTAssertLessThan(each, 5.0)
    }
}

final class MaskSpeedTests: XCTestCase {
    func testEightMasksAddLittleToTheGraph() throws {
        let gpu = try GPU.shared(), graph = try RenderGraph(gpu: gpu), w = 1600, h = 1200
        let t = try gpu.texture(width: w, height: h)
        var px = [Float16](repeating: 1, count: w * h * 4)
        for y in 0..<h { for x in 0..<w {
            let i = (y * w + x) * 4
            px[i] = Float16(0.05 + Float(x) / 2000); px[i + 1] = Float16(0.05 + Float(y) / 1500); px[i + 2] = 0.2
        } }
        px.withUnsafeBytes { t.replace(region: MTLRegionMake2D(0, 0, w, h), mipmapLevel: 0, withBytes: $0.baseAddress!, bytesPerRow: w * 8) }
        let img = LinearImage(texture: t, fullSize: CGSize(width: w, height: h))
        var m = Mask(kind: .brush); m.invert = true
        m.local = LocalAdjustments(exposure: 0.3, contrast: 0.2, saturation: 0.2); m.local.curve.all = [0, 0.3, 0.5, 0.7, 1]
        var masked = Recipe.neutral; masked.masks = (0..<8).map { _ in var c = m; c.id = UUID(); return c }
        func time(_ r: Recipe) throws -> Double {
            _ = try graph.render(img, recipe: r, seed: 3)
            let t0 = Date(); for _ in 0..<10 { _ = try graph.render(img, recipe: r, seed: 3) }
            return Date().timeIntervalSince(t0) / 10
        }
        let plain = try time(.neutral), each = try time(masked)
        print("MASK_GRAPH_SECONDS \(each) (no masks \(plain))")
        XCTAssertLessThan(each, 0.1)
    }

    func testPreviewDevelopTimeWithMasks() async throws {
        let gpu = try GPU.shared(), store = try NegativeStore(root: try temporaryDirectory())
        let n = Negative(id: UUID(), rollID: UUID(), shotAt: Date(), recipe: .neutral, layers: [.sensorRAW], processed: false, photosAssetID: nil)
        try await store.add(n, files: [.sensorRAW: try fixture("sensor.dng")])
        let dev = try Developer(gpu: gpu, store: store)
        var r = Recipe.neutral
        for (i, kind) in ([.brightness, .brightness, .brightness, .colour, .colour, .colour, .brush, .brush] as [MaskKind]).enumerated() {
            var m = Mask(kind: kind); m.low = 0.2 + 0.2 * Double(i % 3); m.hue = 60 + 100 * Double(i % 3)
            m.local = LocalAdjustments(exposure: 0.3, contrast: 0.2, saturation: -0.2)
            if kind == .brush {
                let y = i == 6 ? 0.3 : 0.6
                m.strokes = [BrushStroke(points: (0..<200).flatMap { (k: Int) -> [Double] in [0.1 + 0.8 * Double(k) / 199, y] })]
            }
            r.masks.append(m)
        }
        _ = try await dev.preview(n.id, recipe: r, longEdge: 1200)
        let t0 = Date(); for _ in 0..<5 { _ = try await dev.preview(n.id, recipe: r, longEdge: 1200) }
        let each = Date().timeIntervalSince(t0) / 5
        print("PREVIEW_MASK_SECONDS \(each)")
        XCTAssertLessThan(each, 1.0)
    }
}
