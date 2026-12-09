import XCTest
import LatitudeKit
@testable import Latitude2

/// The words and choices the one-look sheets (Negative, Film, Export, Recipes) draw.
@MainActor final class OneLookSheetsTests: XCTestCase {
    func testTheFilmRowsSayTheFitInThirdsOfAStop() {
        XCTAssertEqual(FilmSheet.fitText(Fit(scene: -3...3, film: -5...5)), "FITS")
        XCTAssertEqual(FilmSheet.fitText(Fit(scene: -3...6, film: -5...5)), "+1 OVER")
        XCTAssertEqual(FilmSheet.fitText(Fit(scene: -3...7.33, film: -5...5)), "+2⅓ OVER")
        XCTAssertEqual(FilmSheet.fitText(Fit(scene: -5.67...3, film: -5...5)), "\u{2212}⅔ UNDER")
        XCTAssertEqual(FilmSheet.fitText(Fit(scene: -3...3, film: -5...5, lost: 0.02)), "LOST")   // the sensor clipped: no film holds it
    }

    func testAFilmRowsCaptionNamesItsFamilyCharacterAndLatitude() {
        let stock = FilmStock.stock(id: "harvest-200"), band = stock.latitude()
        XCTAssertEqual(FilmSheet.caption(stock),
                       "\(stock.family.rawValue) · \(stock.character) · [\(Int((band.upperBound - band.lowerBound).rounded()))]".uppercased())
    }

    func testTheNegativesBracketNamesWhatTheFilmHolds() {
        XCTAssertEqual(NegativeSheet.bracket(FilmStock.stock(id: "harvest-200"), band: -6.2...4.9), "HARVEST 200 HOLDS 11 ST")
    }

    func testWideColoursKeyIsShortAndTheOthersKeepTheirNames() {
        XCTAssertEqual(Destination.allCases.map(ExportSheet.keyTitle), ["Web", "Wide", "HDR", "Print"])
    }

    func testTheAppliedLookIgnoresTheFramesCrop() {
        var look = Recipe.neutral; look.exposure = 0.5
        var frame = look; frame.crop.turned = true
        XCTAssertTrue(RecipesSheet.applied(look, on: frame))
        frame.exposure = 0.2
        XCTAssertFalse(RecipesSheet.applied(look, on: frame))
        XCTAssertEqual(RecipesSheet.caption(count: 1), "1 look · every edit and the film, as one value")
    }

    func testImportingARecipeSavesItUnderAFreeNameAndSaysSo() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let shelf = RecipeShelf(file: dir.appendingPathComponent("recipes.json"))
        try shelf.save("Warm", .neutral)
        let url = dir.appendingPathComponent("Warm.latrecipe")
        try Recipe.neutral.encoded().write(to: url)
        let said = RecipeImport.add(url, to: shelf)
        XCTAssertEqual(said.title, "Recipe added"); XCTAssertEqual(said.message, "Warm 2 is in your recipes.")
        XCTAssertTrue(shelf.has("Warm 2"))
        let junk = dir.appendingPathComponent("Junk.latrecipe")
        try Data("no".utf8).write(to: junk)
        XCTAssertEqual(RecipeImport.add(junk, to: shelf).title, "Can't open this recipe")
    }
}
