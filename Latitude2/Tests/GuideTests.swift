import LatitudeKit
import XCTest
@testable import Latitude2

final class GuideTests: XCTestCase {
    private let topics = Guide.groups.flatMap(\.topics)

    func testEveryTopicHasItsOwnExampleAndShortSteps() {
        XCTAssertEqual(Set(topics.map(\.demo)).count, topics.count)
        XCTAssertEqual(Set(topics.map(\.title)).count, topics.count)
        for t in topics {
            XCTAssertTrue((3...5).contains(t.steps.count), t.title)
            for s in t.steps { XCTAssertLessThanOrEqual(s.count, 120, s) }
        }
        for l in Lesson.allCases { XCTAssertTrue(topics.contains { $0.demo == .edit(l) }, "\(l)") }
        for q in AppInfo.support { XCTAssertLessThanOrEqual(q.body.count, 420, q.title) }
    }

    func testTopicsForWhatThisPhoneLacksAreLeftOut() {
        let bare = Guide.shown(foldable: false, button: false).flatMap(\.topics), all = Guide.shown(foldable: true, button: true).flatMap(\.topics)
        XCTAssertEqual(all.count, topics.count)
        XCTAssertEqual(all.filter { t in !bare.contains { $0.title == t.title } }.map(\.title), ["Camera Control", "On the iPhone Duo"])
    }

    /// Each tool of each editing example changes the guide's photo as its dial goes along, as the engine develops it. (Full grain is 4% either way.)
    func testEveryEditingExampleShowsItsTool() async throws {
        func pixels(_ r: Recipe, _ l: Lesson) async throws -> (w: Int, bytes: Data) {
            let made = await Studio.shared.picture(r, dusty: l.dusty), i = try XCTUnwrap(made)
            return (i.width * 10_000 + i.height, try XCTUnwrap(i.dataProvider?.data) as Data)
        }
        for l in Lesson.allCases {
            for (i, s) in l.steps.enumerated() {
                let before = try await pixels(l.recipe(i, s.path[0]), l)
                var most = 0
                for v in s.path {
                    let now = try await pixels(l.recipe(i, v), l)
                    most = max(most, now.w != before.w || now.bytes.count != before.bytes.count ? 255 : zip(now.bytes, before.bytes).reduce(0) { max($0, abs(Int($1.0) - Int($1.1))) })
                    XCTAssertTrue(s.range.contains(v), s.name)
                }
                XCTAssertGreaterThanOrEqual(most, 10, "\(l): \(s.name) shows nothing")
            }
        }
    }
}
