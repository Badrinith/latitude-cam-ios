import XCTest
import LatitudeKit
@testable import Latitude2

@MainActor final class NegativeSheetTests: XCTestCase {
    private func negative(_ layers: Set<Layer>) -> Negative {
        Negative(id: UUID(), rollID: UUID(), shotAt: Date(), recipe: .neutral, layers: layers, processed: layers.isDisjoint(with: [.sensorRAW, .proRAW]), photosAssetID: nil)
    }
    private func plate(_ title: String, _ plates: [NegativeSheet.Plate]) throws -> NegativeSheet.Plate {
        try XCTUnwrap(plates.first { $0.title == title }, title)
    }

    func testPlatesForASensorRAWFrameInTheMockupsOrder() throws {
        let plates = NegativeSheet.plates(for: negative([.sensorRAW]), bytes: [.sensorRAW: 25_000_000])
        XCTAssertEqual(plates.map(\.title), ["Sensor RAW", "ProRAW 48 MP", "Depth", "HDR gain map", "Recipe"])
        let raw = plates[0]
        XCTAssertTrue(raw.present); XCTAssertFalse(raw.canSwitchOff)
        XCTAssertEqual(raw.note, "A frame keeps at least one picture."); XCTAssertEqual(raw.bytes, 25_000_000)
        XCTAssertEqual(NegativeSheet.detail(raw), "Bayer DNG · 12 MP · 25 MB · A frame keeps at least one picture.")
        XCTAssertFalse(plates[1].present); XCTAssertEqual(NegativeSheet.detail(plates[1]), "Not recorded for this frame.")
        XCTAssertFalse(plates[2].present); XCTAssertEqual(plates[2].note, "Not recorded for this frame.")   // depth: the camera records it now
        XCTAssertFalse(plates[2].canSwitchOff)
        XCTAssertFalse(plates[3].present); XCTAssertEqual(plates[3].note, "Film-Prograph doesn't record this yet.")
        let recipe = plates[4]
        XCTAssertNil(recipe.layer); XCTAssertTrue(recipe.present); XCTAssertFalse(recipe.canSwitchOff)
        XCTAssertEqual(NegativeSheet.detail(recipe), "The look, as text")
    }

    /// A kept depth layer shows what it is and its size, and can go; the photo beside it is the frame's last picture and cannot.
    func testTheDepthPlateIsRealWhenKept() throws {
        let plates = NegativeSheet.plates(for: negative([.processed, .depth]), bytes: [.processed: 3_000_000, .depth: 12_288])
        let depth = try plate("Depth", plates)
        XCTAssertTrue(depth.present); XCTAssertTrue(depth.canSwitchOff); XCTAssertNil(depth.note)
        XCTAssertEqual(depth.kind, "Disparity · 1× lens"); XCTAssertEqual(depth.bytes, 12_288)
        XCTAssertEqual(NegativeSheet.detail(depth), "Disparity · 1× lens · 12 KB")
        XCTAssertEqual(NegativeSheet.deleteTitle(depth), "Delete the Depth?")
        let photo = try plate("Camera photo", plates)
        XCTAssertFalse(photo.canSwitchOff); XCTAssertEqual(photo.note, "A frame keeps at least one picture.")
        XCTAssertEqual(try plate("HDR gain map", plates).note, "Film-Prograph doesn't record this yet.")
    }

    func testBothRAWsCanEachBeSwitchedOff() throws {
        let plates = NegativeSheet.plates(for: negative([.sensorRAW, .proRAW]), bytes: [:])
        XCTAssertTrue(try plate("ProRAW 48 MP", plates).canSwitchOff)
        XCTAssertTrue(try plate("Sensor RAW", plates).canSwitchOff)
        XCTAssertNil(try plate("Sensor RAW", plates).note)
        XCTAssertEqual(NegativeSheet.detail(try plate("ProRAW 48 MP", plates)), "Linear DNG · merged by Apple")
    }

    func testAProcessedFrameShowsTheCameraPhotoPlate() throws {
        let plates = NegativeSheet.plates(for: negative([.processed]), bytes: [:])
        let photo = try plate("Camera photo", plates)
        XCTAssertTrue(photo.present); XCTAssertFalse(photo.canSwitchOff)
        XCTAssertFalse(NegativeSheet.plates(for: negative([.sensorRAW]), bytes: [:]).contains { $0.layer == .processed })
    }

    func testCaptionNamesTheFrameRollAndWeight() {
        XCTAssertEqual(NegativeSheet.caption(frame: 12, roll: "Roll 04", bytes: 96_000_000), "FRAME 12 · ROLL 04 · 96 MB")
        XCTAssertEqual(NegativeSheet.caption(frame: 3, roll: "Roll 04", bytes: nil), "FRAME 03 · ROLL 04")    // sizes not read yet
    }
    func testTheRowUnderDevelopAgainListsTheFilmsThatHoldTheFrame() {
        var recipe = Recipe.neutral; recipe.film = .picking(.stock(id: "canyon-50"))
        let wide = NegativeSheet.holds(-3.5...2.5, recipe: recipe)
        XCTAssertTrue(wide.hasPrefix("Holds this frame: "), wide)
        XCTAssertTrue(wide.contains("Snap 640"), wide)            // the softest film holds it
        XCTAssertFalse(wide.contains("Canyon 50"), wide)          // the frame's own slide does not
        XCTAssertEqual(NegativeSheet.holds(-9...6, recipe: recipe), "No film holds this frame's whole range.")
        XCTAssertEqual(NegativeSheet.holds(-3.5...2.5, recipe: recipe, lost: 0.05), "No film holds this frame's whole range.")
    }

    func testDeleteQuestionCopy() throws {
        let p = try plate("Sensor RAW", NegativeSheet.plates(for: negative([.sensorRAW, .proRAW]), bytes: [:]))
        XCTAssertEqual(NegativeSheet.deleteTitle(p), "Delete the Sensor RAW?")
        XCTAssertEqual(NegativeSheet.deleteMessage, "This frame keeps its other layers. This can't be undone.")
    }

    func testShortNames() {
        XCTAssertEqual([Source.sensorRAW, .proRAW, .processed].map(NegativeSheet.name), ["Sensor RAW", "ProRAW 48 MP", "Camera photo"])
    }

    private func profile(_ lens: String = "iPhone Duo back camera 6.86mm f/1.78", mean: Double = 1.84, worst: Double = 4.21) -> CameraProfile {
        CameraProfile(model: "iPhone Duo", lens: lens, kind: .sensorRAW, matrix: [1, 0, 0, 0, 1, 0, 0, 0, 1],
                      meanDeltaE: mean, worstDeltaE: worst, shots: 3, fitted: "2026-12-12")
    }
    private let en = Locale(identifier: "en_US")

    func testSheetSaysNotCalibrated() {
        XCTAssertEqual(NegativeSheet.profileLine(nil, locale: en), "Colour profile · Not calibrated")
    }

    func testSheetShowsTheFigure() {
        XCTAssertEqual(NegativeSheet.profileLine(profile(), locale: en), "Colour profile · ΔE 1.8 average, 4.2 worst")
        XCTAssertEqual(NegativeSheet.profileSpoken(profile(), locale: en), "Colour profile, Delta E 1.8 average, 4.2 worst")
        XCTAssertEqual(NegativeSheet.profileLine(profile(mean: 1.84, worst: 4.21), locale: Locale(identifier: "de_DE")),
                       "Colour profile · ΔE 1,8 average, 4,2 worst")      // the reader's decimal separator
    }

    /// With no profiles the model finds none and lists no About rows.
    func testTheModelFindsNoProfileWhenTheListIsEmpty() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let darkroom = try Darkroom(root: root, library: MemoryPhotoLibrary())
        let images = FrameImages(developer: darkroom.developer, store: darkroom.store, cacheFolder: root.appendingPathComponent("cache"))
        let gallery = GalleryModel(darkroom: darkroom, images: images, profiles: [])
        let none = await gallery.colourProfile(of: UUID())
        XCTAssertNil(none)
        let rows = await gallery.colourAccuracy()
        XCTAssertTrue(rows.isEmpty)
    }

    func testTheColourLookupRestartsOnAnotherFrameWithTheSameLayers() {
        let layers: Set<Layer> = [.sensorRAW]
        XCTAssertNotEqual(NegativeSheet.colourKey(id: UUID(), layers: layers, source: .sensorRAW), NegativeSheet.colourKey(id: UUID(), layers: layers, source: .sensorRAW))
        let id = UUID()      // the same frame, the same layers, a different layer developed
        XCTAssertNotEqual(NegativeSheet.colourKey(id: id, layers: layers, source: .sensorRAW), NegativeSheet.colourKey(id: id, layers: layers, source: .processed))
    }

    /// Non-empty list: a processed-only frame and a RAW file that cannot be read both give no profile, never a number.
    func testLookupsGiveNoFigureForProcessedOrUnreadableFiles() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let darkroom = try Darkroom(root: root, library: MemoryPhotoLibrary())
        let images = FrameImages(developer: darkroom.developer, store: darkroom.store, cacheFolder: root.appendingPathComponent("cache"))
        let gallery = GalleryModel(darkroom: darkroom, images: images, profiles: [profile()])
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        func add(_ layer: Layer, _ ext: String) async throws -> UUID {
            let file = root.appendingPathComponent(UUID().uuidString + "." + ext)
            try Data("not an image".utf8).write(to: file)
            let n = negative([layer])
            try await darkroom.store.add(n, files: [layer: file])
            return n.id
        }
        let processed = try await add(.processed, "jpg"), raw = try await add(.sensorRAW, "dng")
        let a = await gallery.colourProfile(of: processed), b = await gallery.colourProfile(of: raw)
        XCTAssertNil(a); XCTAssertNil(b)
        let rows = await gallery.colourAccuracy()
        XCTAssertTrue(rows.isEmpty)
    }

    func testNegativeSheetSaysImported() {
        var n = negative([.processed]); n.processed = true
        XCTAssertEqual(NegativeSheet.sourceLines(n), [NegativeSheet.processedLine])
        n.imported = ImportedFrom(assetID: nil, at: Date())
        XCTAssertEqual(NegativeSheet.sourceLines(n), ["Imported from Photos", NegativeSheet.processedLine])
    }

    func testUnsavedImportedFrameShowsNoNotInPhotos() {
        var n = negative([.processed])
        XCTAssertEqual(NegativeSheet.inPhotosLine(n, inPhotos: false), "In Photos · No")       // camera frames unchanged
        XCTAssertEqual(NegativeSheet.inPhotosLine(n, inPhotos: true), "In Photos · Yes")
        XCTAssertTrue(RollView.showsNotInPhotos(n, inPhotos: false)); XCTAssertFalse(RollView.showsNotInPhotos(n, inPhotos: true))
        n.imported = ImportedFrom(assetID: "p", at: Date())
        XCTAssertNil(NegativeSheet.inPhotosLine(n, inPhotos: false))
        XCTAssertFalse(RollView.showsNotInPhotos(n, inPhotos: false))
        n.photosAssetID = "saved"                                                              // saved once: as a camera frame
        XCTAssertEqual(NegativeSheet.inPhotosLine(n, inPhotos: false), "In Photos · No")
        XCTAssertTrue(RollView.showsNotInPhotos(n, inPhotos: false))
    }

    func testVoiceOverMatchesTheTags() {
        var n = negative([.processed])
        XCTAssertEqual(RollView.spokenValue(n, inPhotos: false, lost: false), "not in Photos")          // camera frames unchanged
        XCTAssertEqual(RollView.spokenValue(n, inPhotos: true, lost: true), "Lost highlights, in Photos")
        n.imported = ImportedFrom(assetID: "p", at: Date())
        XCTAssertEqual(RollView.spokenValue(n, inPhotos: false, lost: false), "imported from Photos")
        n.photosAssetID = "saved"
        XCTAssertEqual(RollView.spokenValue(n, inPhotos: false, lost: false), "not in Photos")
    }
}
