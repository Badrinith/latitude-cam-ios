//
//  WaistLevelLayout.swift
//  LatitudeCam
//
//  Geometry for the Waist Level screen on a phone, an open Duo (book) and a
//  Duo in tabletop: the square ground glass and the control panel, each
//  wholly on its own side of the fold. Pure arithmetic, no views.
//

import SwiftUI

enum ScreenClass: Equatable { case phone, book, tabletop }

struct ScreenLayout: Equatable {
    let screen: ScreenClass
    let glass: CGRect
    /// Occlusions already pushed out of it.
    let panel: CGRect
    let caption: CGRect?
}

enum WaistLevelLayout {
    private static let gap: CGFloat = 16

    /// `division` is the hinge's reserved region; only a thin vertical or
    /// horizontal one is a fold, anything else (including `.zero`) is none.
    /// `occlusions` are the under-display camera and similar, in the same
    /// coordinate space.
    static func resolve(size: CGSize, safe: EdgeInsets, division: CGRect?, occlusions: [CGRect]) -> ScreenLayout {
        let w = size.width, h = size.height
        let screen: ScreenClass, glass: CGRect, caption: CGRect?, panel: CGRect
        if let d = division, d.height >= 4 * d.width, d.width > 0 {
            let edge = d.minX - gap
            let usable = h - safe.top - safe.bottom
            let side = max(0, min(edge - 40, usable - 80))
            glass = CGRect(x: (edge - side) / 2, y: safe.top + (usable - side - 46) / 2, width: side, height: side)
            caption = CGRect(x: glass.minX, y: glass.maxY + 12, width: side, height: 46)
            let x = d.maxX + gap
            panel = CGRect(x: x, y: safe.top, width: max(0, w - x - 14), height: usable)
            screen = .book
        } else if let d = division, d.width >= 4 * d.height, d.height > 0 {
            let edge = d.minY - gap
            let side = max(0, min(w - 48, edge - 16))
            glass = CGRect(x: (w - side) / 2, y: (edge - side) / 2, width: side, height: side)
            caption = nil
            let y = d.maxY + gap
            panel = CGRect(x: 10, y: y, width: w - 20, height: max(0, h - safe.bottom - y))
            screen = .tabletop
        } else {
            let side = max(0, min(w - 24, (h - safe.top - safe.bottom) * 0.52))
            glass = CGRect(x: (w - side) / 2, y: safe.top + 6, width: side, height: side)
            caption = nil
            let y = glass.maxY + 14
            panel = CGRect(x: 0, y: y, width: w, height: max(0, h - safe.bottom - y))
            screen = .phone
        }
        let top = occlusions.filter { $0.intersects(panel) }.map(\.maxY).max() ?? panel.minY
        let free = CGRect(x: panel.minX, y: max(top, panel.minY), width: panel.width,
                          height: max(0, panel.maxY - max(top, panel.minY)))
        return ScreenLayout(screen: screen, glass: glass, panel: free, caption: caption)
    }
}
