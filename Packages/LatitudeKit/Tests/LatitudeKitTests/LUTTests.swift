import Metal
import simd
import XCTest
@testable import LatitudeKit

final class LUTTests: XCTestCase {
    private func text(_ n: Int, _ head: String = "", _ f: (SIMD3<Float>) -> SIMD3<Float> = { $0 }) -> Data {
        var s = "\u{FEFF}# made by a test\r\nTITLE \"A look\"\r\n" + head + "LUT_3D_SIZE \(n)\r\n\r\n"
        for b in 0..<n { for g in 0..<n { for r in 0..<n { let c = f(SIMD3(Float(r), Float(g), Float(b)) / Float(n - 1)); s += "\(c.x) \(c.y) \(c.z)\r\n" } } }
        return Data(s.utf8)
    }
    private func close(_ a: SIMD3<Float>, _ b: SIMD3<Float>, _ within: Float = 0.003, _ what: String = "", line: UInt = #line) { XCTAssertLessThan(simd_reduce_max(abs(a - b)), within, what, line: line) }
    private let colours: [SIMD3<Float>] = [[0, 0, 0], [1, 1, 1], [0.2, 0.5, 0.9], [0.83, 0.41, 0.13], [0.03, 0.97, 0.5]]

    func testReadsAFileRedFirst() throws {
        let swap: (SIMD3<Float>) -> SIMD3<Float> = { SIMD3($0.y, $0.z, $0.x * 0.5) }
        for n in [2, 17, 33, 65] {
            let cube = try Cube(text: text(n, "", swap))
            XCTAssertEqual(cube.size, min(n, 33))
            for c in colours { close(cube.sample(c), swap(c)) }
        }
    }
    func testAnotherRangeIsReadOverOurs() throws {
        // The table runs from -1 to 3: its first quarter is below black.
        for head in ["DOMAIN_MIN -1 -1 -1\r\nDOMAIN_MAX 3 3 3\r\n", "LUT_3D_INPUT_RANGE -1 3\r\n"] {
            let cube = try Cube(text: text(33, head) { $0 })
            for c in colours { close(cube.sample(c), (c + 1) / 4) }
        }
    }
    func testWhatIsNotALUTIsRefused() {
        func refused(_ s: String, _ r: Cube.Refusal, line: UInt = #line) { XCTAssertThrowsError(try Cube(text: Data(s.utf8)), line: line) { XCTAssertEqual($0 as? Cube.Refusal, r, line: line) } }
        refused("", .notALUT); refused("hello there", .notALUT); refused("LUT_1D_SIZE 2\n0 0 0\n1 1 1", .oneDimensional)
        refused("LUT_3D_SIZE 200\n0 0 0", .tooLarge); refused("LUT_3D_SIZE 2\n0 0 0\n1 1 1", .notALUT); refused("LUT_3D_SIZE -3", .notALUT); refused("0 0 0\nLUT_3D_SIZE 2", .notALUT)
        let eight = String(repeating: "0 0 0\n", count: 8)
        refused("LUT_3D_SIZE 2\n" + eight + "0 0 0", .notALUT); refused("LUT_3D_SIZE 2\n" + eight.replacingOccurrences(of: "0 0 0\n0", with: "0 nan 0\n0"), .notALUT)
        refused("LUT_3D_SIZE 2\nDOMAIN_MIN 1 1 1\nDOMAIN_MAX 1 1 1\n" + eight, .notALUT)
        XCTAssertNoThrow(try Cube(text: Data(("LUT_3D_SIZE 2\n" + eight).utf8)))
    }
    func testKeptAndReadBackTheSame() throws {
        let cube = try Cube(text: text(9)), back = try XCTUnwrap(Cube(data: cube.data))
        XCTAssertEqual(back, cube); XCTAssertEqual(back.id, cube.id); XCTAssertNotEqual(cube.id, try Cube(text: text(9) { $0 * 0.5 }).id)
        XCTAssertNil(Cube(data: Data())); XCTAssertNil(Cube(data: cube.data.dropLast(8)))
    }

    private func develop(_ colours: [SIMD3<Float>], _ stock: FilmStock, strength: Double = 1) throws -> [SIMD3<Float>] {
        let gpu = try GPU.shared(), w = colours.count, t = try gpu.texture(width: w, height: 1)
        var px: [SIMD4<Float16>] = colours.map { SIMD4(Float16($0.x), Float16($0.y), Float16($0.z), 1) }
        px.withUnsafeMutableBytes { t.replace(region: MTLRegionMake2D(0, 0, w, 1), mipmapLevel: 0, withBytes: $0.baseAddress!, bytesPerRow: w * 8) }
        var r = Recipe.neutral; r.film = .picking(stock); r.film.strength = strength
        let out = gpu.read(try RenderGraph(gpu: gpu).render(LinearImage(texture: t, fullSize: CGSize(width: w, height: 1)), recipe: r, stock: stock, grain: false))
        return colours.indices.map { SIMD3(out[$0 * 4], out[$0 * 4 + 1], out[$0 * 4 + 2]) }
    }
    private let light: [SIMD3<Float>] = [[0, 0, 0], [0.02, 0.02, 0.02], [0.18, 0.18, 0.18], [4, 4, 4], [0.4, 0.2, 0.1], [0.05, 0.2, 0.6], [0.1, 0.4, 0.08], [2, 0.3, 0.1]]

    /// What the shader draws is Neutral's picture read through the table, mixed by the film's strength; a table that changes nothing changes nothing.
    func testTheShaderReadsTheTable() throws {
        let plain = try develop(light, .neutral200)
        XCTAssertGreaterThan(plain[4].x, plain[4].z + 0.2)      // the orange one: the light went in as meant
        let same = try Cube(text: text(33)), swap = try Cube(text: text(17) { SIMD3($0.z, $0.x, 1 - $0.y) })
        for (a, b) in zip(try develop(light, .own(id: "test-same", name: "Same") { same }), plain) { close(a, b, 0.002) }
        for s in [0.0, 0.4, 1] {
            for (a, b) in zip(try develop(light, .own(id: "test-swap", name: "Swap") { swap }, strength: s), plain) { close(a, simd_mix(b, swap.sample(b), SIMD3(repeating: Float(s))), 0.003, "\(s)") }
        }
        XCTAssertEqual(try develop(light, .own(id: "test-none", name: "Gone") { nil }), plain)      // its file cannot be read: the plain picture
    }

    /// Ours keep black dark, white light, greys in order, and each looks like no other.
    func testOurOwnLUTs() throws {
        XCTAssertEqual(Set(FilmStock.every.map(\.id)).count, FilmStock.every.count)
        var pictures: [[SIMD3<Float>]] = [colours]
        for s in FilmStock.luts {
            XCTAssertEqual(FilmStock.stock(id: s.id), s); XCTAssertEqual(s.id, s.name.lowercased().replacingOccurrences(of: " ", with: "-"))
            let cube = try XCTUnwrap(s.lut?.cube)
            func y(_ g: Float) -> Float { let c = cube.sample(SIMD3(repeating: g)); return 0.229 * c.x + 0.6917 * c.y + 0.0793 * c.z }
            let ramp = (0...32).map { y(Float($0) / 32) }
            for (a, b) in zip(ramp, ramp.dropFirst()) { XCTAssertGreaterThan(b, a - 0.0005, "\(s.id) turns back") }
            XCTAssertLessThan(ramp[0], 0.2, s.id); XCTAssertGreaterThan(ramp[32], s.id == "moonlit" ? 0.55 : 0.85, s.id)
            // No step between neighbours large enough to show as a band in a sky.
            for i in cube.values.indices where i % 33 != 32 { XCTAssertLessThan(simd_reduce_max(abs(SIMD4<Float>(cube.values[i]) - SIMD4<Float>(cube.values[i + 1]))), 0.16, "\(s.id) \(i)") }
            let seen = colours.map(cube.sample)
            for p in pictures { XCTAssertGreaterThan(zip(seen, p).reduce(0) { $0 + simd_distance($1.0, $1.1) }, 0.2, "\(s.id) looks like another") }
            pictures.append(seen)
            let l = s.latitude(); XCTAssertGreaterThan(l.upperBound - l.lowerBound, 4, s.id)
        }
    }

    func testTheOwnersLUTsAreFilmsAndKeepTheirPhotosLook() {
        let mine = FilmStock.own(id: "lut-1", name: "Mine") { nil }
        defer { FilmStock.bring([]) }
        XCTAssertEqual(FilmStock.stock(id: "lut-1"), .neutral200)
        FilmStock.bring([mine]); XCTAssertEqual(FilmStock.every.last, mine); XCTAssertEqual(FilmStock.stock(id: "lut-1"), mine)
        FilmStock.bring([], away: [mine]); XCTAssertFalse(FilmStock.every.contains(mine)); XCTAssertEqual(FilmStock.stock(id: "lut-1"), mine)
    }
}
