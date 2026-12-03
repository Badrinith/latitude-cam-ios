import XCTest
import LatitudeKit
@testable import Latitude2

@MainActor
final class EditorRendererTests: XCTestCase {
    private var store: NegativeStore!, developer: Developer!

    override func setUp() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        store = try NegativeStore(root: root)
        developer = try Developer(gpu: try GPU.shared(), store: store)
    }
    private func add(_ file: URL) async throws -> UUID {
        let n = Negative(id: UUID(), rollID: UUID(), shotAt: Date(), recipe: .neutral, layers: [.processed], processed: true, photosAssetID: nil)
        try await store.add(n, files: [.processed: file]); return n.id
    }
    private func grey() async throws -> UUID {
        try await add(try ProcessedHEIF.grey(119, w: 640, h: 480, in: FileManager.default.temporaryDirectory))
    }
    private func renderer() throws -> EditorRenderer { EditorRenderer(developer: developer, gpu: try GPU.shared()) }
    private func exposure(_ e: Double) -> Recipe { var r = Recipe.neutral; r.exposure = e; return r }

    func testFiftyQuickChangesDrawTheLastAndFew() async throws {
        let id = try await grey(), r = try renderer()
        await r.open(id, source: .processed, longEdge: 512)
        await r.idle()
        let before = r.renders
        for i in 1...50 { r.show(exposure(Double(i) / 100)) }
        await r.idle()
        XCTAssertEqual(r.lastDrawn?.exposure, 0.50)
        XCTAssertLessThanOrEqual(r.renders - before, 3)
    }

    func testAChangeBeforeOpenIsDrawnAfter() async throws {
        let id = try await grey(), r = try renderer()
        r.show(exposure(1))
        XCTAssertEqual(r.renders, 0)
        await r.open(id, source: .processed, longEdge: 256)
        await r.idle()
        XCTAssertEqual(r.lastDrawn?.exposure, 1)
        XCTAssertEqual(r.renders, 1)
    }

    func testAnUnreadableNegativeFails() async throws {
        let junk = FileManager.default.temporaryDirectory.appendingPathComponent("junk-\(UUID()).heic")
        try Data("not an image".utf8).write(to: junk)
        let id = try await add(junk), r = try renderer()
        r.show(.neutral)
        await r.open(id, source: .processed, longEdge: 256)
        await r.idle()
        XCTAssertEqual(r.state, .failed)
        XCTAssertNil(r.lastDrawn)
    }

    func testOpenGivesTheAsShotWhite() async throws {
        let id = try await grey(), r = try renderer()
        XCTAssertEqual(r.state, .opening)
        await r.open(id, source: .processed, longEdge: 256)
        XCTAssertEqual(r.state, .ready(asShot: .d65))
    }
}
