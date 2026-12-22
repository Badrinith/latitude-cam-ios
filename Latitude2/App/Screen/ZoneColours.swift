import LatitudeKit
import SwiftUI
import UIKit

extension MeterZone {
    /// The meter's colours, from the mockup. The two grey zones are a gradient there; here each takes its middle.
    var colour: Color {
        switch self {
        case .crushed: Color(hex: 0x804ABE)
        case .deepShadow: Color(hex: 0x467CD6)
        case .shadow: Color(hex: 0x7A7A7A)
        case .midGrey: Color(hex: 0x54B062)
        case .light: Color(hex: 0xB4B4B4)
        case .oneOver: Color(hex: 0xEC96AA)
        case .nearLimit: Color(hex: 0xF0D654)
        case .lost: Color(hex: 0xE23E30)
        }
    }
}

extension Color {
    /// The one colour of an app in black and white: what is in use, chosen or set by hand.
    static let accent = Color(hex: 0xF0322B)
    /// Under white text, and as text on a plate: a little deeper and a little lighter, so both read clearly.
    static let accentFill = Color(hex: 0xE3261F), accentText = Color(hex: 0xFF5A50)
    static let onAccent = Color.white

    init(hex: UInt32) {
        self.init(.sRGB, red: Double(hex >> 16 & 0xFF) / 255, green: Double(hex >> 8 & 0xFF) / 255, blue: Double(hex & 0xFF) / 255)
    }
}

extension Glass {
    /// Dark smoked glass with the system's bright rim, so the zone colours, not the glass, carry the information.
    static var smoked: Glass { .clear.tint(.black.opacity(0.6)) }

    /// The instrument's glass: clear system glass under a lighter neutral dark tint than the meter's, so it reads as glass over a dark scene
    /// and stays grey whatever the white balance does to the picture.
    static var instrument: Glass { .clear.tint(.black.opacity(0.4)) }

    /// The control in use: the glass itself tinted red, not a fill under it.
    static var lit: Glass { .regular.tint(.accentFill) }
}
