import XCTest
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
