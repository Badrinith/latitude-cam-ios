import XCTest

/// Fixtures are git-ignored, so locate the folder from this file, not from the bundle.
func fixture(_ name: String) throws -> URL {
    let url = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent().deletingLastPathComponent()
        .appendingPathComponent("Fixtures").appendingPathComponent(name)
    guard FileManager.default.fileExists(atPath: url.path) else {
        throw XCTSkip("Fixture \(name) is not on this machine")
    }
    return url
}

extension XCTestCase {
    /// A free function cannot register teardown, so this is a method: call as `try temporaryDirectory()`.
    func temporaryDirectory() throws -> URL {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: url) }
        return url
    }
}
