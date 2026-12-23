import AVFoundation
import LatitudeKit
import SwiftUI

/// A deleted picture on its way out of the page and into the bin, as a new one runs into the gallery's key (Canister.swift).
@MainActor @Observable final class BinRun {
    private(set) var flight: Flight?
    /// The page of this one stays empty: its picture has left it.
    private(set) var leaving: String?
    private(set) var landings = 0
    /// Where the page shows its pictures, and the bin's mark, both on the screen.
    var room = CGRect.zero
    var mark = CGRect.zero
    @ObservationIgnored var feel: (ControlFeel) -> Void = { ControlHaptics.shared.play($0) }

    /// Beside the picture, as in the Duo's side strip, it runs sideways; else down.
    var isSideways: Bool { mark.midY <= room.maxY }
    var way: CGVector { isSideways ? CGVector(dx: mark.midX < room.midX ? -1 : 1, dy: 0) : CGVector(dx: 0, dy: 1) }
    /// The bin's open top.
    var mouth: CGPoint { CGPoint(x: mark.midX, y: mark.minY + BinFace.lid) }

    /// It is deleted: run it in. With `isLast` this returns once it has landed, for a page that closes after it.
    func take(_ image: CGImage?, of id: String, isLast: Bool, calm: Bool) async {
        guard let image, !calm, !room.isEmpty, !mark.isEmpty else { return feel(.lockBump) }
        feel(.tick)
        leaving = id
        flight = Flight(image: image, before: nil)
        guard isLast else { return }
        while flight != nil { try? await Task.sleep(for: .milliseconds(20)) }
        try? await Task.sleep(for: .milliseconds(200))      // the lid is seen to shut
    }
    /// The page has closed up behind it.
    func settled() { leaving = nil }
    func land(_ id: UUID) {
        guard flight?.id == id else { return }
        flight = nil
        landings += 1
        feel(.lockBump)
    }
}

/// The bin's mark: its lid swings open for the picture, away from the side it comes from, and shuts on it.
struct BinFace: View {
    let run: BinRun
    /// Down from the mark's top, a whole pixel: where the lid ends and the bin begins.
    static let lid: CGFloat = 20 / 3

    var body: some View {
        let open = run.flight != nil, right = run.way.dx > 0
        ZStack {
            CameraMark(.bin).mask(alignment: .bottom) { Rectangle().frame(height: CameraMark.key - Self.lid) }
            CameraMark(.bin).mask(alignment: .top) { Rectangle().frame(height: Self.lid) }
                .rotationEffect(.degrees(open ? (right ? 105 : -105) : 0), anchor: UnitPoint(x: (right ? 20 : 4) / 24, y: 6.4 / 24))
        }
        .animation(open ? Motion.slide : Motion.key, value: open)
        .modifier(Catch(landings: run.landings, way: run.way))
        .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { run.mark = $0 }
    }
}

extension View {
    /// On the page's root, over its keys: draws what runs into the bin.
    func runsIntoBin(_ run: BinRun) -> some View {
        overlay {
            GeometryReader { page in
                if let f = run.flight {
                    let o = page.frame(in: .global).origin
                    FlightView(flight: f, picture: AVMakeRect(aspectRatio: CGSize(width: f.image.width, height: f.image.height), insideRect: run.room).offsetBy(dx: -o.x, dy: -o.y),
                               key: CGPoint(x: run.mouth.x - o.x, y: run.mouth.y - o.y), sideways: run.isSideways, half: 5) { run.land(f.id) }
                        .id(f.id)
                }
            }
            .allowsHitTesting(false)
        }
    }
    /// On the pager: where its pictures are.
    func roomOf(_ run: BinRun) -> some View { onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { run.room = $0 } }
}
