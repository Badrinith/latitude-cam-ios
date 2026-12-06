import XCTest
@testable import LatitudeKit

final class RollBookTests: XCTestCase {
    func testFrameLabels() {
        let r = Roll(stockID: "neutral-200", startedAt: Date())
        XCTAssertEqual(r.frameLabel(7), "07"); XCTAssertEqual(r.frameLabel(123), "123")
        XCTAssertEqual(Roll(stockID: "neutral-200", startedAt: Date(), length: 36).frameLabel(7), "07/36")
    }
    func testTheFirstCallStartsARollAndLaterCallsKeepIt() async throws {
        let root = try temporaryDirectory(), t = Date(timeIntervalSince1970: 1_800_000_000)
        let book = try RollBook(root: root)
        let a = try await book.current(startingWith: "neutral-200", at: t)
        let b = try await book.current(startingWith: "something-else", at: t.addingTimeInterval(60))
        XCTAssertEqual(a, b); XCTAssertNil(a.length); XCTAssertEqual(a.stockID, "neutral-200")
        let reopened = try await RollBook(root: root).current(startingWith: "x", at: t)
        XCTAssertEqual(reopened, a)
    }
    func testStartingANewRollKeepsTheOldOne() async throws {
        let book = try RollBook(root: try temporaryDirectory()), t = Date()
        let a = try await book.current(startingWith: "neutral-200", at: t)
        let b = try await book.startNew(stockID: "neutral-200", length: 36, at: t.addingTimeInterval(1))
        XCTAssertNotEqual(a.id, b.id)
        let cur = try await book.current(startingWith: "x", at: t); XCTAssertEqual(cur, b)
        let all = await book.all(); XCTAssertEqual(all.map(\.id), [a.id, b.id])
    }
    func testSetStockIsWrittenAndReadBack() async throws {
        let root = try temporaryDirectory(), t = Date()
        let book = try RollBook(root: root)
        let a = try await book.current(startingWith: "neutral-200", at: t)
        let changed = try await book.setStock("grit-400", for: a.id)
        XCTAssertEqual(changed.stockID, "grit-400"); XCTAssertEqual(changed.id, a.id)
        let reopened = try await RollBook(root: root).all()
        XCTAssertEqual(reopened, [changed])
        do { _ = try await book.setStock("x", for: UUID()); XCTFail("an unknown roll must throw") }
        catch { XCTAssertEqual(error as? StoreError, .cannotWrite) }
    }
    func testADamagedBookIsSetAsideNotFatal() async throws {
        let root = try temporaryDirectory()
        try Data("not json".utf8).write(to: root.appendingPathComponent("rolls.json"))
        let book = try RollBook(root: root)
        let r = try await book.current(startingWith: "neutral-200", at: Date()); XCTAssertEqual(r.stockID, "neutral-200")
        let names = try FileManager.default.contentsOfDirectory(atPath: root.path)
        XCTAssertTrue(names.contains { $0.hasPrefix("rolls.json.damaged-") })
    }
}
