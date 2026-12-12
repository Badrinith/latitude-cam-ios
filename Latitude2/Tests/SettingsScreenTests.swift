import XCTest
import SwiftUI
import LatitudeKit
@testable import Latitude2

final class SettingsScreenTests: XCTestCase {
    func testTwoPanesWhenAFoldStandsBetweenLeftAndRightOrTheScreenIsWide() {
        XCTAssertFalse(Panes.twoPanes(fold: nil, width: 466))
        XCTAssertFalse(Panes.twoPanes(fold: nil, width: 440))      // the 18 Pro Max, upright
        XCTAssertTrue(Panes.twoPanes(fold: nil, width: 951))      // the Duo lying flat reports no fold
        XCTAssertTrue(Panes.twoPanes(fold: CGRect(x: 470, y: 0, width: 11, height: 669), width: 951))
        XCTAssertFalse(Panes.twoPanes(fold: CGRect(x: 0, y: 470, width: 669, height: 11), width: 951))   // a fold across: no left and right
    }

    /// Menus, settings and sheets go right of the fold on the open Duo, right of the middle with no fold reported, nowhere on a phone.
    func testTheRightPaneStartsPastTheFold() {
        XCTAssertEqual(Panes.rightPane(fold: CGRect(x: 470, y: 0, width: 11, height: 669), width: 951), 481)
        XCTAssertEqual(Panes.rightPane(fold: nil, width: 951), 475.5)
        XCTAssertNil(Panes.rightPane(fold: nil, width: 466))
        XCTAssertNil(Panes.rightPane(fold: nil, width: 440))
        XCTAssertNil(Panes.rightPane(fold: CGRect(x: 0, y: 470, width: 669, height: 11), width: 951))
    }

    func testCategoriesInOrderAndGroupedAsTheMockup() {
        XCTAssertEqual(SettingsCategory.allCases.map(\.title), ["Controls", "Front screen", "Haptics and sound", "Storage",
                                                                "Support", "Privacy", "More apps", "About"])
        XCTAssertEqual(SettingsCategory.groups, [[.controls, .frontScreen], [.haptics, .storage], [.support, .privacy, .moreApps], [.about]])
        XCTAssertEqual(SettingsCategory.groups.flatMap { $0 }, SettingsCategory.allCases)    // every category is in a plate, once
        XCTAssertEqual(SettingsCategory.headers.count, SettingsCategory.groups.count)
    }

    /// The front screen only on a foldable; More apps, Privacy and Support only once AppInfo has something for them.
    func testCategoriesShownOnlyWhenTheyHaveSomethingToShow() {
        let bare = SettingsCategory.shown(hinged: false, apps: false, privacy: false, support: false)
        XCTAssertEqual(bare.map(\.items), [[.controls], [.haptics, .storage], [.about]])
        XCTAssertEqual(bare.map(\.header), ["CAMERA", "THIS PHONE", nil])
        let all = SettingsCategory.shown(hinged: true, apps: true, privacy: true, support: true)
        XCTAssertEqual(all.map(\.items), SettingsCategory.groups)
        XCTAssertEqual(SettingsCategory.shown(hinged: false, apps: false, privacy: true, support: false)[2].items, [.privacy])
    }

    func testDesignPickerShowsOnlyWhenMoreThanOneIsOffered() {
        XCTAssertFalse(SettingsScreen.showsDesignPicker(offered: [.classic]))
        XCTAssertTrue(SettingsScreen.showsDesignPicker(offered: [.classic, .pop]))
        XCTAssertEqual(CameraDesign.offered, [.classic, .pop, .loaded, .sheet, .strata, .wellglass, .drop])
    }

    /// "Wind on automatically" is Loaded's lever: it shows only while Loaded is the chosen design.
    @MainActor func testAutoWindShowsOnlyForLoaded() {
        XCTAssertEqual(CameraDesign.offered.filter { SettingsScreen.showsAutoWind(chosen: $0) }, [.loaded])
    }

    /// Every row of the picker draws its design small, and each design's first-use card names the gesture it turns on.
    @MainActor func testEachDesignHasAThumbnailAndAHintWithItsKeyGesture() throws {
        let gesture: [CameraDesign: String] = [.classic: "dial", .pop: "LIGHT", .loaded: "lever", .sheet: "ruler", .strata: "edge", .wellglass: "wheel", .drop: "hold"]
        for d in CameraDesign.offered {
            let image = try XCTUnwrap(ImageRenderer(content: DesignThumbnail(design: d)).cgImage, "\(d)")
            XCTAssertEqual(CGSize(width: image.width, height: image.height), DesignThumbnail.size, "\(d)")
            XCTAssertTrue(d.hint.hasPrefix(d.line), "\(d)")
            XCTAssertTrue(d.hint.contains(try XCTUnwrap(gesture[d])), "\(d): \(d.hint)")
        }
    }

    func testSupportMailCarriesTheVersionAndDevice() throws {
        let url = try XCTUnwrap(SettingsScreen.supportMail(to: "help@example.com", version: "2.0 (114)", device: "iPhone18,3, iOS 27.1"))
        XCTAssertEqual(url.scheme, "mailto")
        XCTAssertTrue(url.absoluteString.hasPrefix("mailto:help@example.com?subject=Film-Prograph%20support&body="))
        XCTAssertTrue(url.absoluteString.removingPercentEncoding!.hasSuffix("Film-Prograph 2.0 (114) · iPhone18,3, iOS 27.1"))
    }

    func testEachRowSaysWhatItIsSetTo() {
        func value(_ c: SettingsCategory, kept: String = "RAW · 12 MP", clicks: Bool = true, bytes: Int64? = nil) -> String {
            SettingsScreen.value(c, kept: kept, clicks: clicks, bytes: bytes, version: "2.0 (114)")
        }
        XCTAssertEqual(value(.controls), "RAW · 12 MP")      // Controls holds the size and format too
        XCTAssertEqual(value(.controls, kept: "RAW + JPEG · 48 MP"), "RAW + JPEG · 48 MP")
        XCTAssertEqual(value(.haptics), "Clicks on")
        XCTAssertEqual(value(.haptics, clicks: false), "Clicks off")
        XCTAssertEqual(value(.storage), "")                         // not loaded yet
        XCTAssertEqual(value(.storage, bytes: 1_200_000_000), "1.2 GB")
        XCTAssertEqual(value(.about), "2.0 (114)")
        XCTAssertEqual(SettingsScreen.value(.frontScreen, kept: "", clicks: true, bytes: nil, version: "", frontScreen: true), "On")
        XCTAssertEqual(SettingsScreen.value(.frontScreen, kept: "", clicks: true, bytes: nil, version: ""), "Off")
    }

    func testSavedSummarySaysWhatIsReallyKept() {
        let pro = StillAbilities(sensorRAW: true, proRAW: true, fullMegapixels: 48)
        XCTAssertEqual(SettingsScreen.kept(.raw, .twelve, abilities: pro), "RAW · 12 MP")
        XCTAssertEqual(SettingsScreen.kept(.rawJPEG, .full, abilities: pro), "RAW + JPEG · 48 MP")
        XCTAssertEqual(SettingsScreen.kept(.jpeg, .full, abilities: pro), "JPEG · 48 MP")
        let front = StillAbilities(sensorRAW: false, proRAW: false, fullMegapixels: 12)
        XCTAssertEqual(SettingsScreen.kept(.raw, .full, abilities: front), "HEIF · 12 MP")
        XCTAssertEqual(SettingsScreen.kept(.rawJPEG, .twelve, abilities: front), "JPEG · 12 MP")
    }

    /// Settings → Depth is greyed out with the reason: no depth camera first, then a format that keeps a RAW, then full size.
    func testTheDepthSwitchSaysWhyItIsOff() {
        let phone = StillAbilities(sensorRAW: true, proRAW: true, fullMegapixels: 48, depthCamera: true)
        XCTAssertEqual(SettingsScreen.depthTitle, "Depth")
        XCTAssertNil(SettingsScreen.depthReason(.heif, .twelve, abilities: phone))
        XCTAssertNil(SettingsScreen.depthReason(.jpeg, .twelve, abilities: phone))
        XCTAssertEqual(SettingsScreen.depthReason(.raw, .twelve, abilities: phone), "Depth is saved with HEIF and JPEG shots only.")
        XCTAssertEqual(SettingsScreen.depthReason(.rawJPEG, .twelve, abilities: phone), "Depth is saved with HEIF and JPEG shots only.")
        let none = StillAbilities(sensorRAW: true, proRAW: false)
        XCTAssertEqual(SettingsScreen.depthReason(.heif, .twelve, abilities: none), "This iPhone has no depth camera.")
        XCTAssertEqual(SettingsScreen.depthReason(.raw, .twelve, abilities: none), "This iPhone has no depth camera.")
        XCTAssertEqual(SettingsScreen.depthReason(.heif, .full, abilities: phone), "Depth is saved with 12 MP shots only.")
        XCTAssertEqual(SettingsScreen.depthReason(.jpeg, .full, abilities: phone), "Depth is saved with 12 MP shots only.")
        XCTAssertEqual(SettingsScreen.depthReason(.raw, .full, abilities: phone), "Depth is saved with HEIF and JPEG shots only.")
        XCTAssertEqual(SettingsScreen.depthReason(.heif, .full, abilities: none), "This iPhone has no depth camera.")
    }

    func testDeleteQuestionNamesTheRollAndItsFrames() {
        XCTAssertEqual(SettingsScreen.deleteTitle("Roll 14"), "Delete the RAWs of Roll 14?")
        XCTAssertEqual(SettingsScreen.deleteMessage(frames: 12, notInPhotos: 0), "Its 12 frames leave Film-Prograph. The photos in Apple Photos stay.")
        XCTAssertEqual(SettingsScreen.deleteMessage(frames: 1, notInPhotos: 0), "Its 1 frame leaves Film-Prograph. The photos in Apple Photos stay.")
    }

    func testDeleteQuestionSaysWhichFramesAreGoneForGood() {
        XCTAssertEqual(SettingsScreen.deleteMessage(frames: 12, notInPhotos: 3),
                       "Its 12 frames leave Film-Prograph. 3 of them are not in Photos and will be gone for good. The others stay in Apple Photos.")
        XCTAssertEqual(SettingsScreen.deleteMessage(frames: 12, notInPhotos: 1),
                       "Its 12 frames leave Film-Prograph. 1 of them is not in Photos and will be gone for good. The others stay in Apple Photos.")
        XCTAssertEqual(SettingsScreen.deleteMessage(frames: 12, notInPhotos: 12),
                       "Its 12 frames leave Film-Prograph. None of them are in Photos, so they will be gone for good.")
        XCTAssertEqual(SettingsScreen.deleteMessage(frames: 1, notInPhotos: 1), "Its 1 frame leaves Film-Prograph. It is not in Photos, so it will be gone for good.")
    }
}
