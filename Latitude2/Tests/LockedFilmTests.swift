import AVFoundation
import LatitudeKit
import XCTest

/// The locked camera's film: the plain picture stays until a frame has been drawn, then the film covers it in the frame's shape.
@MainActor final class LockedFilmTests: XCTestCase {
    func testTheFilmShowsOnceAFrameIsDrawn() async throws {
        var shape = CGSize.zero
        let film = LockedFilm(FilmStock.neutral200) { shape = $0 }
        XCTAssertTrue(film.layer.isHidden)
        var made: CVPixelBuffer?
        CVPixelBufferCreate(nil, 96, 128, kCVPixelFormatType_32BGRA, [kCVPixelBufferIOSurfacePropertiesKey: [:], kCVPixelBufferMetalCompatibilityKey: true] as CFDictionary, &made)
        let buffer = try XCTUnwrap(made)
        film.show(buffer)                                    // the first only says its size
        for _ in 0..<50 where shape == .zero { try await Task.sleep(for: .milliseconds(20)) }
        XCTAssertEqual(shape, CGSize(width: 96, height: 128)); XCTAssertTrue(film.layer.isHidden)
        film.layer.frame = CGRect(x: 0, y: 0, width: 96, height: 128); film.layer.drawableSize = shape
        for _ in 0..<50 where film.layer.isHidden { film.show(buffer); try await Task.sleep(for: .milliseconds(40)) }
        XCTAssertFalse(film.layer.isHidden)
    }
}
