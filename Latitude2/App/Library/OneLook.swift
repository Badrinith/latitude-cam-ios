import LatitudeKit
import SwiftUI

// The three pieces every "one look" board (design/one-look) shares: the capsule key, a sheet's rail, and the selected item's plate.

/// The capsule key: a word (and an optional glyph) 52 pt high, the camera's key height. Lit, it is the screen's one primary
/// action or the chosen chip: amber glass with dark ink. Otherwise it is neutral glass.
struct CapsuleKey: View {
    let title: String
    var symbol: String?
    var lit = false
    var fill = false
    let action: () -> Void
    @Environment(\.feel) private var feel

    var body: some View {
        Button(action: action) { Self.face(title: title, symbol: symbol, lit: lit, fill: fill) }
            .buttonStyle(BarrelKeyStyle(lit: lit, onPress: { feel(.keyClick) }))
            .fixedSize(horizontal: !fill, vertical: true)
            .accessibilityAddTraits(lit ? .isSelected : [])
            .dynamicTypeSize(...DynamicTypeSize.accessibility2)
    }

    /// The key's face alone, for a NavigationLink that must look like the key; the caller adds the glass.
    static func face(title: String, symbol: String?, lit: Bool = false, fill: Bool = false) -> some View {
        HStack(spacing: 8) {
            if let symbol { Image(systemName: symbol).font(.system(size: 17, weight: .semibold)) }
            Text(title).font(.body.weight(.semibold)).lineLimit(1).minimumScaleFactor(0.75)
        }
        .foregroundStyle(lit ? Color.onAmber : ControlStyle.text)
        .padding(.horizontal, 20)
        .frame(maxWidth: fill ? .infinity : nil, minHeight: ControlStyle.keySide)
        .contentShape(.capsule)
    }
}

/// A sheet's own rail: a title (28 bold) over its caption on the left, and the sheet's Close key at the right,
/// a 52 pt glass circle; on the Duo it goes to the side strip with every other key. A grabber sits above.
struct SheetRail: View {
    let title: String, caption: String
    var closeLabel = "Close"
    let close: () -> Void

    var body: some View {
        VStack(spacing: 8) {
            Capsule().fill(ControlStyle.muted.opacity(0.5)).frame(width: 36, height: 5).accessibilityHidden(true)
            HStack(alignment: .center, spacing: 12) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(title).font(GalleryStyle.pageTitle).foregroundStyle(ControlStyle.text)
                        .lineLimit(2).minimumScaleFactor(0.7)
                    Text(caption).galleryLabel().lineLimit(2).minimumScaleFactor(0.7)
                }
                .accessibilityElement(children: .combine)
                .accessibilityAddTraits(.isHeader)
                Spacer(minLength: 8)
                BarGlyph(symbol: "xmark", label: closeLabel, action: close)
            }
        }
        .padding(.horizontal, 20).padding(.top, 8)
    }
}

extension View {
    /// The app's one way of saying selected: the raised plate, an amber edge and (with `check`) an amber check at the trailing edge.
    func selectedPlate<S: InsettableShape>(_ on: Bool, in shape: S, check: Bool = true) -> some View {
        background { shape.fill(on ? ControlStyle.plateRaised : .clear) }
            .overlay { if on { shape.strokeBorder(Color.amber, lineWidth: 2).allowsHitTesting(false) } }
            .overlay(alignment: .trailing) {
                if on && check {
                    Image(systemName: "checkmark").font(.system(size: 15, weight: .bold)).foregroundStyle(Color.amber)
                        .padding(.trailing, 16).accessibilityHidden(true)
                }
            }
            .accessibilityAddTraits(on ? .isSelected : [])
    }
}
