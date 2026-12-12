import AVFoundation
import CoreImage
import XCTest
import LatitudeKit
@testable import Latitude2

final class LensTests: XCTestCase {
    func testLabelsFollowTheSystemCamera() {
        XCTAssertEqual(Lens(id: "u", zoom: 0.5).label, "0.5")
        XCTAssertEqual(Lens(id: "w", zoom: 1).label, "1×")
        XCTAssertEqual(Lens(id: "t", zoom: 3).label, "3×")
        XCTAssertEqual(Lens(id: "t", zoom: 2.5).label, "2.5×")
        XCTAssertEqual(Lens(id: "f", zoom: 1, front: true).label, "")
        XCTAssertEqual(Lens(id: "u", zoom: 0.5).spoken, "Ultra wide 0.5×")
        XCTAssertEqual(Lens(id: "w", zoom: 1).spoken, "Wide 1×")
        XCTAssertEqual(Lens(id: "t", zoom: 5).spoken, "Telephoto 5×")
        XCTAssertEqual(Lens(id: "f", zoom: 1, front: true).spoken, "Front")
        // A crop of a 48 MP camera: the camera to run, and the zoom to set on it.
        let eight = Lens(id: "tele@2", zoom: 8)
        XCTAssertEqual(eight.device, "tele"); XCTAssertEqual(eight.crop, 2); XCTAssertEqual(eight.spoken, "Crop 8×")
        XCTAssertEqual(Lens(id: "tele", zoom: 4).device, "tele"); XCTAssertEqual(Lens(id: "tele", zoom: 4).crop, 1)
    }

    func testBackLensesInZoomOrderThenTheFront() {
        let shuffled = Lens.synthetic.reversed().map { $0 }
        XCTAssertEqual(Lens.sorted(shuffled).map(\.id), ["synthetic.0.5", "synthetic.1", "synthetic.1@2", "synthetic.4", "synthetic.4@2", "synthetic.front"])
    }

    func testATapStepsThroughTheBackLensesOnly() {
        let all = Lens.synthetic
        XCTAssertEqual(Lens.nextBack(after: all[0], in: all)?.id, "synthetic.1")
        XCTAssertEqual(Lens.nextBack(after: all[1], in: all)?.id, "synthetic.1@2")
        XCTAssertEqual(Lens.nextBack(after: all[4], in: all)?.id, "synthetic.0.5")   // round, never to the front
        XCTAssertEqual(Lens.nextBack(after: all[5], in: all)?.id, "synthetic.1")     // from the front: the wide
        XCTAssertEqual(Lens.nextBack(after: nil, in: all)?.id, "synthetic.1")
    }
}

final class StillPlanTests: XCTestCase {
    private let pro = StillAbilities(sensorRAW: true, proRAW: true, fullMegapixels: 48)
    private let bayerOnly = StillAbilities(sensorRAW: true, proRAW: false, fullMegapixels: 12)
    private let none = StillAbilities(sensorRAW: false, proRAW: false, fullMegapixels: 12)   // the front camera

    func testEachFormatAsksForItsFiles() {
        XCTAssertEqual(StillPlan.plan(.heif, .twelve, abilities: pro), StillPlan(raw: nil, processed: .hevc, full: false))
        XCTAssertEqual(StillPlan.plan(.jpeg, .full, abilities: pro), StillPlan(raw: nil, processed: .jpeg, full: true))
        XCTAssertEqual(StillPlan.plan(.raw, .twelve, abilities: pro), StillPlan(raw: .bayer, processed: nil, full: false))
        XCTAssertEqual(StillPlan.plan(.raw, .full, abilities: pro), StillPlan(raw: .proRAW, processed: nil, full: true))
        XCTAssertEqual(StillPlan.plan(.rawJPEG, .twelve, abilities: pro), StillPlan(raw: .bayer, processed: .jpeg, full: false))
        XCTAssertEqual(StillPlan.plan(.rawJPEG, .full, abilities: pro), StillPlan(raw: .proRAW, processed: .jpeg, full: true))
    }

    func testWhatCannotBeTakenFallsBackNeverRefuses() {
        // Bayer RAW is never full resolution: without ProRAW it stays 12 MP.
        XCTAssertEqual(StillPlan.plan(.raw, .full, abilities: bayerOnly), StillPlan(raw: .bayer, processed: nil, full: false))
        // A zoomed camera cannot take Bayer RAW: ProRAW instead, or the processed photo.
        XCTAssertEqual(StillPlan.plan(.raw, .twelve, abilities: pro, zoomed: true).raw, .proRAW)
        XCTAssertEqual(StillPlan.plan(.raw, .twelve, abilities: bayerOnly, zoomed: true), StillPlan(raw: nil, processed: .hevc, full: false))
        // No RAW at all (the front camera): RAW becomes the HEIF, RAW + JPEG the JPEG.
        XCTAssertEqual(StillPlan.plan(.raw, .twelve, abilities: none), StillPlan(raw: nil, processed: .hevc, full: false))
        XCTAssertEqual(StillPlan.plan(.rawJPEG, .full, abilities: none), StillPlan(raw: nil, processed: .jpeg, full: true))
        // No HEVC encoder: JPEG.
        XCTAssertEqual(StillPlan.plan(.heif, .twelve, abilities: none, hevc: false).processed, .jpeg)
    }

    func testThePlanSaysWhatItKeeps() {
        for f in StillFormat.allCases { XCTAssertEqual(StillPlan.plan(f, .full, abilities: pro).format, f) }
        XCTAssertEqual(StillPlan.plan(.raw, .twelve, abilities: none).format, .heif)
        XCTAssertEqual(StillPlan.plan(.rawJPEG, .twelve, abilities: none).format, .jpeg)
        XCTAssertEqual(Set(StillPlan.plan(.rawJPEG, .twelve, abilities: pro).layers), [.sensorRAW, .processed])
        XCTAssertEqual(StillPlan.plan(.raw, .full, abilities: pro).layers, [.proRAW])
        XCTAssertEqual(StillPlan.plan(.jpeg, .twelve, abilities: pro).layers, [.processed])
        XCTAssertEqual(StillFormat.allCases.map(\.title), ["HEIF", "JPEG", "RAW", "RAW + JPEG"])
    }

    /// Depth only with a processed photo and no RAW, only where the camera delivers it, and only with Settings → Depth on.
    func testDepthPlan() {
        let depth = StillAbilities(sensorRAW: true, proRAW: true, fullMegapixels: 48, depth: true, depthCamera: true)
        for f in [StillFormat.heif, .jpeg] {
            let p = StillPlan.plan(f, .twelve, abilities: depth, depthWanted: true)
            XCTAssertTrue(p.depth, f.title); XCTAssertEqual(p.layers, [.processed, .depth], f.title)
            XCTAssertEqual(p.format, f)
            // Depth only at 12 MP: a full-size request with depth can raise an exception Swift cannot catch.
            let full = StillPlan.plan(f, .full, abilities: depth, depthWanted: true)
            XCTAssertFalse(full.depth, f.title); XCTAssertEqual(full.layers, [.processed], f.title); XCTAssertTrue(full.full)
        }
        for f in [StillFormat.raw, .rawJPEG] {
            for size in [StillSize.twelve, .full] {
                let p = StillPlan.plan(f, size, abilities: depth, depthWanted: true)
                XCTAssertFalse(p.depth, f.title); XCTAssertFalse(p.layers.contains(.depth), f.title)
            }
        }
        XCTAssertFalse(StillPlan.plan(.heif, .twelve, abilities: depth, depthWanted: false).depth)      // the switch is off
        XCTAssertFalse(StillPlan.plan(.heif, .twelve, abilities: pro, depthWanted: true).depth)         // no depth from this camera
        XCTAssertEqual(StillPlan.plan(.jpeg, .twelve, abilities: pro, depthWanted: true).layers, [.processed])
        XCTAssertFalse(StillPlan.plan(.heif, .twelve, abilities: depth).depth)                          // not asked: none
    }

    func testTheFootnoteSaysWhenAFallbackIsTaken() {
        XCTAssertNil(StillPlan.note(.raw, .twelve, abilities: pro))
        XCTAssertNil(StillPlan.note(.rawJPEG, .full, abilities: pro))
        XCTAssertEqual(StillPlan.note(.raw, .twelve, abilities: none), "This camera has no RAW: the processed HEIF is kept instead.")
        XCTAssertEqual(StillPlan.note(.rawJPEG, .twelve, abilities: none), "This camera has no RAW: the JPEG alone is kept.")
        XCTAssertEqual(StillPlan.note(.raw, .full, abilities: bayerOnly), "Full resolution RAW needs ProRAW: RAW is kept at 12 MP.")
        XCTAssertEqual(StillPlan.note(.heif, .full, abilities: none), "This camera's largest is 12 MP.")
    }
}

/// The depth camera opens the 1× lens: it is wanted only there, with HEIF or JPEG and the switch on, and changes nothing the lens shows.
final class DepthCameraTests: XCTestCase {
    func testDepthIsWantedOnlyForTheBackWideWithHEIFOrJPEG() {
        XCTAssertTrue(DepthCamera.wanted(format: .heif, size: .twelve, keep: true))
        XCTAssertTrue(DepthCamera.wanted(format: .jpeg, size: .twelve, keep: true))
        XCTAssertFalse(DepthCamera.wanted(format: .raw, size: .twelve, keep: true))
        XCTAssertFalse(DepthCamera.wanted(format: .rawJPEG, size: .twelve, keep: true))
        XCTAssertFalse(DepthCamera.wanted(format: .heif, size: .twelve, keep: false))
        XCTAssertFalse(DepthCamera.wanted(format: .heif, size: .full, keep: true))      // full size stays on the wide, without depth
        XCTAssertTrue(DepthCamera.opens(type: .builtInWideAngleCamera, position: .back, crop: 1))
        XCTAssertFalse(DepthCamera.opens(type: .builtInWideAngleCamera, position: .back, crop: 2))    // the 2× crop
        XCTAssertFalse(DepthCamera.opens(type: .builtInWideAngleCamera, position: .front, crop: 1))   // the front camera
        XCTAssertFalse(DepthCamera.opens(type: .builtInUltraWideCamera, position: .back, crop: 1))
        XCTAssertFalse(DepthCamera.opens(type: .builtInTelephotoCamera, position: .back, crop: 1))
        XCTAssertFalse(DepthCamera.opens(type: nil, position: nil, crop: 1))
    }

    /// The frame's lens is the wide's ("Back Camera"), never the depth camera's own ("Back LiDAR Depth Camera").
    func testDepthCameraKeepsTheLensName() {
        XCTAssertEqual(DepthCamera.lensName("Back LiDAR Depth Camera", constituents: [(.builtInWideAngleCamera, "Back Camera")]), "Back Camera")
        XCTAssertEqual(DepthCamera.lensName("Back Dual Wide Camera", constituents: [(.builtInUltraWideCamera, "Back Ultra Wide Camera"),
                                                                                   (.builtInWideAngleCamera, "Back Camera")]), "Back Camera")
        XCTAssertEqual(DepthCamera.lensName("Back Camera", constituents: []), "Back Camera")   // the plain wide names itself
    }

    /// On the depth camera the RAW and size abilities shown are the wide lens's own; only depth is the depth camera's.
    func testTheDepthCameraReportsTheWidesAbilities() {
        let wide = StillAbilities(sensorRAW: true, proRAW: true, fullMegapixels: 48, depth: false, depthCamera: true)
        let live = StillAbilities(sensorRAW: false, proRAW: false, fullMegapixels: 12, depth: true, depthCamera: true)
        XCTAssertEqual(DepthCamera.reported(live: live, wide: wide), StillAbilities(sensorRAW: true, proRAW: true, fullMegapixels: 48, depth: true, depthCamera: true))
        XCTAssertEqual(DepthCamera.reported(live: wide, wide: nil), wide)   // on the plain camera: what it reports itself
        // What Settings then says for RAW on the 1× lens is the wide's, not "This camera has no RAW".
        XCTAssertNil(StillPlan.note(.raw, .twelve, abilities: DepthCamera.reported(live: live, wide: wide)))
    }

    /// The zoom on the depth camera that shows the wide's own field: the dual wide starts at its ultra wide.
    func testTheDepthCameraOpensAtTheWidesField() {
        XCTAssertEqual(DepthCamera.wideZoom([.builtInUltraWideCamera, .builtInWideAngleCamera], switchOvers: [2]), 2)
        XCTAssertEqual(DepthCamera.wideZoom([.builtInWideAngleCamera, .builtInTelephotoCamera], switchOvers: [2]), 1)
        XCTAssertEqual(DepthCamera.wideZoom([.builtInWideAngleCamera], switchOvers: []), 1)                 // the LiDAR depth camera
        XCTAssertEqual(DepthCamera.wideZoom([.builtInUltraWideCamera, .builtInWideAngleCamera], switchOvers: []), 1)   // nothing to go on
    }
}

@MainActor final class SyntheticLensTests: XCTestCase {
    private var saved: UserDefaults!
    override func setUp() async throws { saved = Preferences.defaults; Preferences.defaults = UserDefaults(suiteName: UUID().uuidString)! }
    override func tearDown() async throws { Preferences.defaults = saved }

    func testTheSyntheticFeedOffersFakeLensesAndRemembersTheChoice() {
        let feed = SyntheticFeed()
        XCTAssertEqual(feed.lenses.map(\.label), ["0.5", "1×", "2×", "4×", "8×", ""])
        XCTAssertEqual(feed.lens?.id, "synthetic.1")
        var reported: [CameraLimits] = []
        feed.onLimits = { reported.append($0) }
        feed.choose(Lens.synthetic[5])
        XCTAssertEqual(Preferences.lens, "synthetic.front")
        // The front camera's narrower range reaches the ladders, and it has no focus to set.
        XCTAssertEqual(reported.last?.isoHighest, 2000)
        XCTAssertEqual(reported.last?.canSetFocus, false)
        XCTAssertEqual(SyntheticFeed().lens?.front, true)    // a new launch opens on it
        feed.choose(Lens.synthetic[0])
        XCTAssertEqual(reported.last?.isoHighest, 6400)
    }

    func testAJPEGShotIsAJPEGTheDeveloperCanRead() async throws {
        let feed = SyntheticFeed(); feed.start(); defer { feed.stop() }
        try await Task.sleep(for: .milliseconds(300))
        let still = try await feed.capture(.twelve, .jpeg)
        let file = try XCTUnwrap(still.files[.processed])
        XCTAssertEqual(file.pathExtension, "jpg")
        XCTAssertEqual(try Data(contentsOf: file).prefix(2), Data([0xFF, 0xD8]))
        // The store names the processed layer .heic whatever it holds; it must still open by its content.
        let named = file.deletingPathExtension().appendingPathExtension("heic")
        try FileManager.default.moveItem(at: file, to: named)
        defer { try? FileManager.default.removeItem(at: named) }
        XCTAssertNotNil(CIImage(contentsOf: named))
        // RAW where there is none: the processed HEIF, never a refusal.
        let fallback = try await feed.capture(.full, .raw)
        XCTAssertEqual(fallback.files[.processed]?.pathExtension, "heic")
    }
}
