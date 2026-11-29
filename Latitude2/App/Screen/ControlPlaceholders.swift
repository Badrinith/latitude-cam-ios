import LatitudeKit
import SwiftUI

/// Where the dial, the five keys and the lens will go, drawn in glass and dimmed so the layout can be judged by eye.
/// They do nothing yet, so they take no touches and are hidden from accessibility.
struct ControlPlaceholders: View {
    let layout: CameraLayout
    let screen: CGSize

    private static let keyNames = ["SHUTTER", "ISO", "ƒ", "FOCUS", "WB"]
    /// A thin light rim, so the shapes read on a dark picture: about 20% white once the whole set is dimmed to 0.45.
    private static let rim = Color.white.opacity(0.44)

    var body: some View {
        ZStack(alignment: .topLeading) {
            let (dialRect, dialShape) = dial
            Color.clear
                .glassEffect(.smoked, in: dialShape)
                .overlay { dialShape.strokeBorder(Self.rim, lineWidth: 1) }
                .place(dialRect)
            ForEach(Array(zip(Self.keyNames, layout.keys)), id: \.0) { name, key in
                Text(name)
                    .font(.system(size: 8, weight: .semibold, design: .monospaced))
                    .foregroundStyle(.white)
                    .frame(width: key.width, height: key.height)
                    .glassEffect(.smoked, in: .rect(cornerRadius: 18))
                    .overlay { RoundedRectangle(cornerRadius: 18).strokeBorder(Self.rim, lineWidth: 1) }
                    .place(key)
            }
            Color.clear
                .glassEffect(.smoked, in: .circle)
                .overlay { Circle().strokeBorder(Self.rim, lineWidth: 1) }
                .place(layout.lens)
        }
        .frame(width: screen.width, height: screen.height, alignment: .topLeading)
        .opacity(0.45)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    /// The dial's collar, as the mockup draws it: a half ring standing on the bottom edge, or a quarter ring in a bottom corner.
    private var dial: (CGRect, UnevenRoundedRectangle) {
        let c = layout.dialCentre, R = layout.dialRadius
        switch layout.dial {
        case .half:
            return (CGRect(x: c.x - R, y: c.y - R, width: 2 * R, height: screen.height - (c.y - R)),
                    UnevenRoundedRectangle(topLeadingRadius: R, topTrailingRadius: R))
        case .quarter where c.x > screen.width / 2:
            // The centre sits 6 in from the safe side, so the collar ends at the safe edge and stays out of any side inset.
            return (CGRect(x: c.x - R, y: c.y - R, width: R + 6, height: screen.height - (c.y - R)),
                    UnevenRoundedRectangle(topLeadingRadius: R))
        case .quarter:
            return (CGRect(x: c.x - 6, y: c.y - R, width: R + 6, height: screen.height - (c.y - R)),
                    UnevenRoundedRectangle(topTrailingRadius: R))
        }
    }
}

extension View {
    /// Puts the view at `rect`, in the coordinates of a top-leading, full-screen ZStack.
    func place(_ rect: CGRect) -> some View {
        frame(width: max(0, rect.width), height: max(0, rect.height)).offset(x: rect.minX, y: rect.minY)
    }
}
