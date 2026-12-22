import SwiftUI
import UIKit

/// One of the app's own icons, drawn in the colour round it. The sizes are the same everywhere: `key` on a round key, `row` before a
/// row's words, `cell` over or beside a word.
struct CameraMark: View {
    static let key: CGFloat = 26, row: CGFloat = 24, cell: CGFloat = 22
    let mark: Mark
    var size = Self.key

    init(_ mark: Mark, size: CGFloat = Self.key) { self.mark = mark; self.size = size }

    var body: some View { mark.outline(size).fill().frame(width: size, height: size).accessibilityHidden(true) }
}

extension Mark {
    /// For the places iOS draws itself: a menu's rows and the large-content view.
    @MainActor var image: Image {
        let side = CameraMark.row
        return Image(uiImage: UIGraphicsImageRenderer(size: CGSize(width: side, height: side)).image { c in
            c.cgContext.addPath(outline(side).cgPath); c.cgContext.fillPath()
        }.withRenderingMode(.alwaysTemplate))
    }
}
