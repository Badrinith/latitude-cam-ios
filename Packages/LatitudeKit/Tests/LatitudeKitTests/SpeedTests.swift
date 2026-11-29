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
