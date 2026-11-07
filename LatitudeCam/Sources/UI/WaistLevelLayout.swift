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

    /// `creaseX` defaults to the middle of the screen; `occlusions` are the
    /// under-display camera and similar, in the same coordinate space.
    static func open(size: CGSize, creaseX: CGFloat? = nil, occlusions: [CGRect] = [])
        -> (frame: CGRect, panel: CGRect, panelContentTop: CGFloat) {
        let crease = creaseX ?? size.width / 2
        // The frame may cross the crease; it shrinks before the panel does.
        let side = max(0, min(size.height, size.width - minPanelWidth))
        let frame = CGRect(x: 0, y: (size.height - side) / 2, width: side, height: side)
        let panelX = min(max(frame.maxX, crease), size.width)
        let panel = CGRect(x: panelX, y: 0, width: size.width - panelX, height: size.height)
        let top = occlusions.filter { $0.intersects(panel) }.map(\.maxY).max() ?? 0
        return (frame, panel, top)
    }
}
