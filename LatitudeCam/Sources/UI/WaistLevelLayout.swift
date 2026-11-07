//
//  WaistLevelLayout.swift
//  LatitudeCam
//
//  Geometry for the Waist Level screen on an open Duo: the square ground glass
//  on the left, filling the height, and every control in a panel that sits
//  wholly past the crease. Pure arithmetic, no views.
//

import CoreGraphics

enum WaistLevelLayout {
    static let minPanelWidth: CGFloat = 240

    /// `division` is the hinge's reserved region; only a vertical fold (taller
    /// than wide) is a crease, anything else falls back to the middle of the
    /// screen. `occlusions` are the under-display camera and similar, in the
    /// same coordinate space.
    static func open(size: CGSize, division: CGRect? = nil, occlusions: [CGRect] = [])
        -> (frame: CGRect, panel: CGRect, panelContentTop: CGFloat) {
        let crease = division.flatMap { $0.height > $0.width ? $0.maxX : nil } ?? size.width / 2
        // The frame may cross the crease; it shrinks before the panel does.
        let side = max(0, min(size.height, size.width - minPanelWidth))
        let frame = CGRect(x: 0, y: (size.height - side) / 2, width: side, height: side)
        let panelX = min(max(frame.maxX, crease), size.width)
        let panel = CGRect(x: panelX, y: 0, width: size.width - panelX, height: size.height)
        let top = occlusions.filter { $0.intersects(panel) }.map(\.maxY).max() ?? 0
        return (frame, panel, top)
    }
}
