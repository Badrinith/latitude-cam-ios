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
    static let amber = Color(hex: 0xFFB057)
    static let amberDeep = Color(hex: 0xFF8F2B)
    /// Amber as text: full amber on dark, a deep amber on light (6.2:1 on the light plate).
    static let amberText = Color(light: 0x8F5300, dark: 0xFFB057)
    /// Text on amber, in both appearances.
    static let onAmber = Color(hex: 0x1C1305)

    /// A colour that follows the system appearance: `light` in light mode, `dark` in dark mode.
    init(light: UInt32, dark: UInt32) {
        self.init(uiColor: UIColor { $0.userInterfaceStyle == .dark ? UIColor(Color(hex: dark)) : UIColor(Color(hex: light)) })
    }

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

    /// The instrument's glass in light mode: a pale tint, so the glass reads as glass over a light page.
    static var instrumentLight: Glass { .clear.tint(.white.opacity(0.35)) }

    /// The instrument glass for an appearance.
    static func instrument(_ scheme: ColorScheme) -> Glass { scheme == .dark ? instrument : instrumentLight }

    /// The control in use: the glass itself tinted amber, not a fill under it.
    static var lit: Glass { .regular.tint(.amber) }
}
