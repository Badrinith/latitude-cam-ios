import XCTest
import Darwin
@testable import LatitudeKit

final class FootprintTests: XCTestCase {
    private func footprint() -> Int64 {
        var info = task_vm_info_data_t()
        var count = mach_msg_type_number_t(MemoryLayout<task_vm_info_data_t>.size / MemoryLayout<integer_t>.size)
        _ = withUnsafeMutablePointer(to: &info) { $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
            task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), $0, &count) } }
        return Int64(info.phys_footprint)
    }
    func testTwentyPreviewsDoNotGrowMemory() async throws {
        let gpu = try GPU.shared(), store = try NegativeStore(root: try temporaryDirectory())
        let n = Negative(id: UUID(), rollID: UUID(), shotAt: Date(), recipe: .neutral, layers: [.sensorRAW], processed: false, photosAssetID: nil)
        try await store.add(n, files: [.sensorRAW: try fixture("sensor.dng")])
        let dev = try Developer(gpu: gpu, store: store)
        for _ in 0..<3 { _ = try await dev.preview(n.id, longEdge: 600) }     // settle caches
        let before = footprint()
        for _ in 0..<20 { _ = try await dev.preview(n.id, longEdge: 600) }
        let grown = footprint() - before
        XCTAssertLessThan(grown, 60 * 1024 * 1024, "grew by \(grown / 1_048_576) MB over 20 previews")
    }
}
