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
                       "\(stock.family.rawValue) · [\(Int((band.upperBound - band.lowerBound).rounded()))]".uppercased())
    }

    private func modelled(_ id: String, cleared: Bool) -> FilmStock {
        let c: [[Double]] = [[-3, 0.1], [-1, 0.4], [0, 0.8], [2, 1.8]]
        let m = FilmModel(stockID: id, realName: "Real 400", cleared: cleared, dataSheet: "", curves: .init(r: c, g: c, b: c),
                          sensitivity: [1, 0, 0, 0, 1, 0, 0, 0, 1], dye: [1, 0, 0, 0, 1, 0, 0, 0, 1],
                          meanDeltaE: 1, worstDeltaE: 2, shots: 3, passed: true, fitted: "")
        return FilmStock.stock(id: id).attaching([m])
    }

    func testCountLine() {
        let all = FilmStock.all
        XCTAssertEqual(FilmSheet.countLine(all), "21 stocks · in the style of, not a match")
        let one = [modelled("petal-160", cleared: true)] + all.filter { $0.id != "petal-160" }
        XCTAssertEqual(FilmSheet.countLine(one), "21 stocks · 1 modelled on their film, the rest in the style of")
        let notCleared = [modelled("petal-160", cleared: false)] + all.filter { $0.id != "petal-160" }
        XCTAssertEqual(FilmSheet.countLine(notCleared), "21 stocks · in the style of, not a match")
        XCTAssertEqual(FilmSheet.speed(one[0]), "ISO 400")   // a modelled stock reads the real film's speed from its name
    }

    /// The built-in looks name their stocks by id, so a stock renamed to its real film is still found, not Neutral 200.
    func testBuiltInLooksFindTheirStockWhenItIsModelled() {
        XCTAssertEqual(NamedRecipe.builtIn.map(\.recipe.film.stockID), ["marquee-250", "harvest-200", "onyx-100", "glacier-100", "canyon-50"])
        let renamed = modelled("marquee-250", cleared: true)
        XCTAssertEqual(renamed.name, "Real 400")
        let stocks = [renamed] + FilmStock.all.filter { $0.id != "marquee-250" }
        for look in NamedRecipe.builtIn { XCTAssertTrue(stocks.contains { $0.id == look.recipe.film.stockID }, look.name) }
        XCTAssertEqual(stocks.first { $0.id == NamedRecipe.builtIn[0].recipe.film.stockID }?.name, "Real 400")
    }

    func testTheHelpSaysWhenAFilmIsModelled() {
        let style = "The films are in the style of classic stocks, not exact copies."
        XCTAssertEqual(AppInfo.filmStyle(FilmStock.all), style)
        XCTAssertEqual(AppInfo.filmStyle([modelled("petal-160", cleared: false)] + FilmStock.all), style)
        XCTAssertEqual(AppInfo.filmStyle([modelled("petal-160", cleared: true)] + FilmStock.all),
                       "Most films are in the style of classic stocks; a few are modelled on the real film and named for it.")
        XCTAssertTrue(AppInfo.support.contains { $0.title == "Changing film" && $0.body.contains(AppInfo.filmStyle(FilmStock.all)) })
    }

    func testRecipesKeepTheID() throws {
        let stock = modelled("petal-160", cleared: true)
        XCTAssertEqual(stock.name, "Real 400")
        let setting = FilmSetting.picking(stock)
        XCTAssertEqual(setting.stockID, "petal-160")
        let back = try JSONDecoder().decode(FilmSetting.self, from: JSONEncoder().encode(setting))
        XCTAssertEqual(back.stockID, "petal-160")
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
        XCTAssertEqual(RecipesSheet.caption(count: 1), "1 look · film and edits")
    }

    func testAPreviewKeepsThisFramesCropAndSpotsNotTheRecipes() throws {
        let d = try Darkroom(root: FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString), library: MemoryPhotoLibrary())
        let n = Negative(id: UUID(), rollID: UUID(), shotAt: Date(), recipe: .neutral, layers: [.processed], processed: true, photosAssetID: nil)
        let m = EditorModel(negative: n, darkroom: d)
        m.change { $0.crop.turned = true }
        m.addSpot(at: SIMD2(0.3, 0.3), radius: 0.02, kind: .heal, luma: nil, aspect: 1.5)
        var saved = Recipe.neutral; saved.exposure = 0.5
        saved.spots = [RetouchSpot(x: 0.8, y: 0.8, sx: 0.1, sy: 0.1, radius: 0.01)]
        let shown = m.look(saved)
        XCTAssertEqual(shown.spots, m.recipe.spots)
        XCTAssertEqual(shown.crop, m.recipe.crop)
        XCTAssertEqual(shown.exposure, 0.5)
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
        XCTAssertEqual(shelf.recipes.map(\.isShared), [false, true])     // a recipe someone sent goes under Shared
        let junk = dir.appendingPathComponent("Junk.latrecipe")
        try Data("no".utf8).write(to: junk)
        XCTAssertEqual(RecipeImport.add(junk, to: shelf).title, "Can't open this recipe")
    }

    func testTheChipsSortRecipesIntoMineSharedAndBuiltIn() {
        let mine = NamedRecipe(name: "Mine", recipe: .neutral), sent = NamedRecipe(name: "Sent", recipe: .neutral, shared: true)
        XCTAssertEqual(RecipesSheet.recipes(.mine, from: [mine, sent]), [mine])
        XCTAssertEqual(RecipesSheet.recipes(.shared, from: [mine, sent]), [sent])
        XCTAssertEqual(RecipesSheet.recipes(.builtIn, from: [mine, sent]), NamedRecipe.builtIn)
        XCTAssertEqual(RecipesSheet.firstKind([mine, sent]), .mine)
        XCTAssertEqual(RecipesSheet.firstKind([sent]), .shared)
        XCTAssertEqual(RecipesSheet.firstKind([]), .builtIn)
        XCTAssertEqual(RecipesSheet.caption(count: 6, shared: 2), "6 looks · 2 shared with you")
    }

    func testBuiltInLooksHaveTheirOwnFilmsAndNames() {
        XCTAssertEqual(Set(NamedRecipe.builtIn.map(\.id)).count, NamedRecipe.builtIn.count)
        XCTAssertTrue(NamedRecipe.builtIn.allSatisfy { r in FilmStock.all.contains { $0.id == r.recipe.film.stockID } })
        XCTAssertEqual(Set(NamedRecipe.builtIn.map(\.recipe.film.stockID)).count, NamedRecipe.builtIn.count)   // none fell back to the default stock
    }

    func testRecipesSavedBeforeSharingExistedReadAsYourOwn() throws {
        var json = try JSONSerialization.jsonObject(with: JSONEncoder().encode([NamedRecipe(name: "Old", recipe: .neutral)])) as! [[String: Any]]
        json[0].removeValue(forKey: "shared")
        let read = try JSONDecoder().decode([NamedRecipe].self, from: JSONSerialization.data(withJSONObject: json))
        XCTAssertFalse(read[0].isShared)
    }
}
