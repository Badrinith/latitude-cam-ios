import LatitudeKit
import SwiftUI

/// What the pages share with the camera: its type, its dark key and its films' own colours.
enum Barrel {
    static let key = Color(hex: 0x242424), scrim = Color(hex: 0x0E0E0E)

    static func din(_ size: CGFloat) -> Font { .custom("DINAlternate-Bold", fixedSize: size) }
    /// DIN that follows Dynamic Type, for titles on pages.
    static func title(_ size: CGFloat) -> Font { .custom("DINAlternate-Bold", size: size, relativeTo: .title) }

    static func face(lit: Bool) -> Color { lit ? .accentFill : key }

    /// The owner's LUTs take a colour from their table's own number, so each keeps its.
    private static func own(_ id: String) -> UInt32 {
        guard id.hasPrefix("lut-"), let n = Int(id.dropFirst(4).prefix(6), radix: 16) else { return 0xB9B9B4 }
        return [0x6FA3C4, 0xC48A6F, 0x8FB06A, 0xB07AA8, 0x5FB3A0, 0xC9B458, 0x8A86C9, 0xC76F7E][n % 8]
    }
    /// A film's label colour, as on its cartridge.
    static func film(_ id: String) -> Color {
        Color(hex: ["neutral-200": 0xB9B9B4, "petal-160": 0xE9A6A0, "blush-400": 0xF2937E, "harvest-200": 0xEDB02E, "ember-400": 0xEA6A2B,
                    "fern-400": 0x5FA15A, "seaglass-400": 0x7CC6BC, "prism-100": 0x4C79E0, "fjord-100": 0x2F6F7E, "marquee-250": 0xC99A5B, "neon-500": 0xC8324A,
                    "canyon-50": 0xB4532A, "atlas-100": 0x7D93A8, "glacier-100": 0x5FA8DC, "crimson-64": 0xB3202E, "courier-200": 0xA39B7C, "boulevard-160": 0x7A2F4B,
                    "grit-400": 0x77736E,
                    "slate-400": 0x97A0A8, "silk-100": 0xC9CACC, "onyx-100": 0x2B2C30, "umber-100": 0x8A6A4E, "snap-640": 0x8FB7B2,
                    "snap-cream": 0xE6D3AE,
                    "afterglow": 0x1F8A8C, "silver-bath": 0x8E9396, "moonlit": 0x2B3F73, "rosewood": 0x9C4A55, "crossfade": 0xA8B83C, "linen": 0xDCCFC0][id] ?? own(id))
    }
}

/// A round or capsule key: flat and dark, red while on, sinking a little under the finger.
struct BarrelKeyStyle: ButtonStyle {
    var lit = false
    var onPress: () -> Void = {}
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorSchemeContrast) private var contrast

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .foregroundStyle(lit ? Color.onAccent : .white)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background {
                Capsule().fill(Barrel.face(lit: lit))
                    .overlay { if contrast == .increased { Capsule().strokeBorder(.white, lineWidth: 2) } }
            }
            .contentShape(.capsule)
            .scaleEffect(configuration.isPressed && !reduceMotion ? 0.94 : 1)
            .brightness(configuration.isPressed ? -0.08 : 0)
            .animation(Motion.key, value: configuration.isPressed)
            .onChange(of: configuration.isPressed) { _, down in if down { onPress() } }
    }
}

/// A 35 mm cartridge standing on its end: the film's colour between dark caps, with the spool's nub.
struct FilmCan: View {
    let stockID: String
    var body: some View {
        VStack(spacing: 0) {
            UnevenRoundedRectangle(topLeadingRadius: 2, topTrailingRadius: 2).fill(Color(hex: 0x55585B)).frame(width: 14, height: 5)
            VStack(spacing: 0) {
                Color(hex: 0x1D1E20).frame(height: 6)
                Barrel.film(stockID)
                Color(hex: 0x1D1E20).frame(height: 6)
            }
            .overlay { LinearGradient(stops: [.init(color: .black.opacity(0.55), location: 0), .init(color: .white.opacity(0.35), location: 0.3),
                                              .init(color: .clear, location: 0.55), .init(color: .black.opacity(0.6), location: 1)],
                                      startPoint: .leading, endPoint: .trailing) }
            .clipShape(.rect(cornerRadius: 5))
            .overlay { RoundedRectangle(cornerRadius: 5).strokeBorder(.white.opacity(0.18), lineWidth: 1) }
        }
    }
}
