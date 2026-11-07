import SwiftUI

// Drums and Film Box tall row weights differ from the prototype so every control keeps 44 pt on SE.
// Values transcribed from design/controls-10.html: DESIGNS, the .tN theme blocks and the arc branch of build().
private func flat(_ hex: UInt32) -> AnyShapeStyle { AnyShapeStyle(Color(hex: hex)) }
private func linear(_ a: UInt32, _ b: UInt32) -> AnyShapeStyle {
    AnyShapeStyle(LinearGradient(colors: [Color(hex: a), Color(hex: b)], startPoint: .top, endPoint: .bottom))
}
private func radial(_ a: UInt32, _ b: UInt32) -> AnyShapeStyle {
    AnyShapeStyle(RadialGradient(colors: [Color(hex: a), Color(hex: b)], center: .init(x: 0.4, y: 0.32), startRadius: 0, endRadius: 80))
}

/// Safelight's release: a lit red lamp, hard-edged at the prototype's 30% of the corner ray, in a dark surround.
private let lamp = AnyShapeStyle(EllipticalGradient(stops: [.init(color: Color(hex: 0xFF3B2A), location: 0), .init(color: Color(hex: 0xFF3B2A), location: 0.42),
                                                            .init(color: Color(hex: 0x3A0703), location: 0.44), .init(color: Color(hex: 0x3A0703), location: 1)],
                                                    center: .center, startRadiusFraction: 0, endRadiusFraction: 0.5))

enum CameraStyles {
    static let all: [CameraStyle] = [
        CameraStyle(
            id: .rollei, name: "Rollei Body", line: "The panel is the side of the camera itself.",
            materials: StyleMaterials(
                body: linear(0x1A1A1A, 0x121212), knurl: Color(hex: 0xD6D9DC), cap: radial(0x2B2B2B, 0x090909),
                ink: Color(hex: 0xF2EFE8), muted: Color(hex: 0x9A958C), accent: Color(hex: 0xE2342B),
                meterFace: flat(0x0E0E0E), meterTick: Color(hex: 0xF2EFE8), needle: Color(hex: 0xE2342B),
                release: radial(0xFFFFFF, 0x6C7075), releaseSide: Color(hex: 0x3C3F42)),
            focus: .knob, shutter: .wheel, aperture: .wheel, wind: .crank, meter: .needle,
            tall: PanelArrangement(areas: [
            [.meter, .meter, .roll],
            [.focus, .focus, .wind],
            [.shut, .ap, .wind],
            [.loupe, .rew, .rel]],
            columns: [1, 1, 1], rows: [0.7, 1.35, 1.1, 1]),
            wide: PanelArrangement(areas: [
            [.focus, .shut, .ap, .meter, .roll, .wind],
            [.focus, .shut, .ap, .loupe, .rew, .rel]],
            columns: [1.3, 0.75, 0.75, 1, 0.7, 1], rows: [1, 1]),
            rings: false, arc: false, hood: false, color: false),
        CameraStyle(
            id: .hood, name: "Hood", line: "You look down into the camera; the controls ring the top plate.",
            materials: StyleMaterials(
                body: linear(0x25282C, 0x16181B), knurl: Color(hex: 0x3B3F45), cap: radial(0x16181A, 0x050506),
                ink: Color(hex: 0xECEBE7), muted: Color(hex: 0x7F838A), accent: Color(hex: 0xF2B84B),
                meterFace: linear(0x0B0C0D, 0x141618), meterTick: Color(hex: 0xBFC3C8), needle: Color(hex: 0xF2B84B),
                release: radial(0xFFD98A, 0xD99A26), releaseSide: Color(hex: 0x6B4708)),
            focus: .fixedDial, shutter: .fixedDial, aperture: .fixedDial, wind: .crank, meter: .needle,
            tall: PanelArrangement(areas: [
            [.roll, .meter, .meter],
            [.shut, .focus, .ap],
            [.rew, .focus, .wind],
            [.loupe, .rel, .wind]],
            columns: [1, 1.2, 1], rows: [0.7, 1.1, 1, 1]),
            wide: PanelArrangement(areas: [
            [.shut, .focus, .ap, .meter, .meter],
            [.shut, .focus, .ap, .roll, .wind],
            [.loupe, .focus, .rew, .rel, .wind]],
            columns: [1, 1.3, 1, 0.9, 1], rows: [0.8, 0.8, 1]),
            rings: false, arc: false, hood: true, color: false),
        CameraStyle(
            id: .thumbArc, name: "Thumb Arc", line: "Everything within one thumb sweep.",
            materials: StyleMaterials(
                body: radial(0x1C1C1C, 0x060606), knurl: Color(hex: 0x303030), cap: radial(0x2A2A2A, 0x080808),
                ink: Color(hex: 0xF1F1F1), muted: Color(hex: 0x6F6F6F), accent: Color(hex: 0xFF8A1F),
                meterFace: flat(0x0E0E0E), meterTick: Color(hex: 0xF1F1F1), needle: Color(hex: 0xFF8A1F),
                release: radial(0xFFB36B, 0xFF7A00), releaseSide: Color(hex: 0x7A3500)),
            focus: .knob, shutter: .knob, aperture: .knob, wind: .crank, meter: .needle,
            tall: nil,
            wide: nil,
            rings: false, arc: true, hood: false, color: false),
        CameraStyle(
            id: .drums, name: "Drums", line: "Odometer drums you roll with a thumb.",
            materials: StyleMaterials(
                body: linear(0x121614, 0x0B0D0C), knurl: Color(hex: 0xD9DDD9), cap: flat(0x040504),
                ink: Color(hex: 0xE9ECE9), muted: Color(hex: 0x6F7A74), accent: Color(hex: 0x3DDC84),
                meterFace: flat(0x040504), meterTick: Color(hex: 0xA9B3AD), needle: Color(hex: 0x3DDC84),
                release: radial(0x7FF0B0, 0x1FA35A), releaseSide: Color(hex: 0x0D4A28)),
            focus: .drum, shutter: .drum, aperture: .drum, wind: .lever, meter: .needle,
            tall: PanelArrangement(areas: [
            [.meter, .meter, .roll],
            [.shut, .ap, .focus],
            [.shut, .ap, .focus],
            [.loupe, .rew, .rel],
            [.wind, .wind, .rel]],
            columns: [1, 1, 1], rows: [0.45, 0.95, 0.95, 0.8, 0.8]),
            wide: PanelArrangement(areas: [
            [.shut, .ap, .focus, .meter, .roll, .loupe, .rel],
            [.shut, .ap, .focus, .wind, .wind, .rew, .rel]],
            columns: [0.8, 0.8, 0.8, 1, 0.6, 0.5, 1], rows: [1, 1]),
            rings: false, arc: false, hood: false, color: false),
        CameraStyle(
            id: .instrument, name: "Instrument", line: "The light meter is the hero.",
            materials: StyleMaterials(
                body: radial(0x2C2318, 0x110D09), knurl: Color(hex: 0xD4B47A), cap: radial(0xFBF5E6, 0xD8CAA9),
                ink: Color(hex: 0xF1E8D4), muted: Color(hex: 0xA18C66), accent: Color(hex: 0xD23C2A),
                meterFace: radial(0xFBF4E2, 0xE1D3B2), meterTick: Color(hex: 0x1D1A14), needle: Color(hex: 0xC3301F),
                release: radial(0xF0D9A6, 0xA98551), releaseSide: Color(hex: 0x4C391C),
                engraving: Color(hex: 0x1C1A16), meterBezel: Color(hex: 0xA98551)),
            focus: .knob, shutter: .knob, aperture: .wheel, wind: .crank, meter: .needle,
            tall: PanelArrangement(areas: [
            [.meter, .meter, .meter, .roll],
            [.meter, .meter, .meter, .loupe],
            [.shut, .focus, .focus, .ap],
            [.rew, .wind, .rel, .rel]],
            columns: [1, 1, 1, 0.8], rows: [1, 1, 1.3, 1]),
            wide: PanelArrangement(areas: [
            [.meter, .meter, .roll, .rel],
            [.meter, .meter, .loupe, .rew],
            [.shut, .focus, .ap, .wind]],
            columns: [1, 1, 0.9, 1], rows: [0.8, 0.8, 1.2]),
            rings: false, arc: false, hood: false, color: false),
        CameraStyle(
            id: .signal, name: "Signal", line: "Flat, bold, colour-coded encoders.",
            materials: StyleMaterials(
                body: flat(0xEBE9E4), knurl: Color(hex: 0x141414), cap: flat(0xDDDBD5),
                ink: Color(hex: 0x141414), muted: Color(hex: 0x6D6A63), accent: Color(hex: 0x141414),
                meterFace: flat(0x141414), meterTick: Color(hex: 0xEBE9E4), needle: Color(hex: 0xFF4F12),
                release: flat(0x141414), releaseSide: Color(hex: 0x000000),
            focusColor: (Color(hex: 0xFF4F12), Color(hex: 0xC43A08)),
            shutterColor: (Color(hex: 0x2F5BFF), Color(hex: 0x1C3BB8)),
            apertureColor: (Color(hex: 0x12A150), Color(hex: 0x0B6E36)),
            crank: (arm: Color(hex: 0x141414), hub: Color(hex: 0xFF4F12), handle: Color(hex: 0x141414), ring: Color(hex: 0xFF4F12))),
            focus: .knob, shutter: .knob, aperture: .knob, wind: .crank, meter: .needle,
            tall: PanelArrangement(areas: [
            [.roll, .meter, .meter],
            [.focus, .shut, .ap],
            [.focus, .shut, .ap],
            [.rew, .loupe, .wind],
            [.rel, .rel, .rel]],
            columns: [1, 1, 1], rows: [0.65, 1, 0.5, 0.9, 0.75]),
            wide: PanelArrangement(areas: [
            [.focus, .shut, .ap, .wind, .rel],
            [.roll, .meter, .loupe, .rew, .rel]],
            columns: [1.1, 1.1, 1.1, 1, 1], rows: [1.2, 0.8]),
            rings: false, arc: false, hood: false, color: true),
        CameraStyle(
            id: .leverSlide, name: "Lever & Slide", line: "Notched slides and a throw lever instead of dials.",
            materials: StyleMaterials(
                body: linear(0xC3C8CD, 0x9AA0A6), knurl: Color(hex: 0x3A3A3A), cap: flat(0x1B1B1B),
                ink: Color(hex: 0x16181A), muted: Color(hex: 0x3C4045), accent: Color(hex: 0xD7261E),
                meterFace: flat(0x151617), meterTick: Color(hex: 0xD6D8DA), needle: Color(hex: 0xD7261E),
                release: radial(0xFF6B5E, 0xB5160F), releaseSide: Color(hex: 0x5D0904), plate: radial(0xD7DBDF, 0x8F959B)),
            focus: .slide, shutter: .slide, aperture: .slide, wind: .lever, meter: .needle,
            tall: PanelArrangement(areas: [
            [.meter, .meter, .roll, .roll],
            [.shut, .ap, .focus, .wind],
            [.shut, .ap, .focus, .wind],
            [.loupe, .rew, .rel, .rel]],
            columns: [1, 1, 1, 1], rows: [0.7, 1, 1, 0.9]),
            wide: PanelArrangement(areas: [
            [.shut, .shut, .meter, .roll, .wind],
            [.ap, .ap, .loupe, .rew, .wind],
            [.focus, .focus, .rel, .rel, .rel]],
            columns: [1, 1, 0.9, 0.6, 1], rows: [1, 1, 1]),
            rings: false, arc: false, hood: false, color: false),
        CameraStyle(
            id: .lensRings, name: "Lens Rings", line: "Focus, aperture and shutter as rings around the lens.",
            materials: StyleMaterials(
                body: radial(0x161616, 0x070707), knurl: Color(hex: 0x2C2C2C), cap: flat(0x0D0D0D),
                ink: Color(hex: 0xF0F0F0), muted: Color(hex: 0x6C6C6C), accent: Color(hex: 0xE23A2E),
                meterFace: flat(0x0E0E0E), meterTick: Color(hex: 0xF0F0F0), needle: Color(hex: 0xE23A2E),
                release: radial(0xF5F5F5, 0x9A9A9A), releaseSide: Color(hex: 0x3A3A3A)),
            focus: .knob, shutter: .knob, aperture: .knob, wind: .crank, meter: .needle,
            // The rings take most of the panel so each band keeps 44 pt; the rest is a strip.
            tall: PanelArrangement(areas: [
            [.meter, .roll, .loupe, .rew, .wind],
            [.rings, .rings, .rings, .rings, .rings]],
            columns: [1.6, 1.2, 1, 1, 1], rows: [1.1, 5]),
            wide: PanelArrangement(areas: [
            [.rings, .meter, .meter],
            [.rings, .roll, .roll],
            [.rings, .loupe, .rew],
            [.rings, .wind, .wind]],
            columns: [6.4, 1, 1], rows: [1, 1, 1, 1]),
            rings: true, arc: false, hood: false, color: false),
        CameraStyle(
            id: .safelight, name: "Safelight", line: "Darkroom red; light instead of material.",
            materials: StyleMaterials(
                body: flat(0x030000), knurl: Color(hex: 0xFF3B2A), cap: flat(0x000000),
                ink: Color(hex: 0xFF3B2A), muted: Color(hex: 0x7A1C10), accent: Color(hex: 0xFF3B2A),
                meterFace: flat(0x050000), meterTick: Color(hex: 0xFF3B2A), needle: Color(hex: 0xFF3B2A),
                release: lamp, releaseSide: Color(hex: 0x1A0201), engraving: Color(hex: 0xC0301C),
                crank: (arm: Color(hex: 0xFF3B2A), hub: .black, handle: .black, ring: Color(hex: 0xFF3B2A)),
                teeth: (36, 0.07, Color(hex: 0xFF3B2A).opacity(0.75)), glow: true),
            focus: .knob, shutter: .knob, aperture: .knob, wind: .crank, meter: .ladder,
            tall: PanelArrangement(areas: [
            [.meter, .meter, .meter],
            [.shut, .focus, .ap],
            [.wind, .rel, .rew],
            [.loupe, .rel, .roll]],
            columns: [1, 1.2, 1], rows: [0.5, 1.2, 1, 0.8]),
            wide: PanelArrangement(areas: [
            [.meter, .meter, .meter, .roll],
            [.shut, .focus, .ap, .rel],
            [.rew, .loupe, .wind, .rel]],
            columns: [1, 1.2, 1, 1.1], rows: [0.65, 1.1, 0.9]),
            rings: false, arc: false, hood: false, color: false),
        CameraStyle(
            id: .filmBox, name: "Film Box", line: "Warm card and print, like the end of a film box.",
            materials: StyleMaterials(
                body: linear(0xDDC8A2, 0xCDB286), knurl: Color(hex: 0xEFE4CC), cap: radial(0xF6EEDD, 0xF6EEDD),
                ink: Color(hex: 0x1C140C), muted: Color(hex: 0x6B5232), accent: Color(hex: 0xD9381E),
                meterFace: flat(0xF6EEDD), meterTick: Color(hex: 0x1C140C), needle: Color(hex: 0xD9381E),
                release: radial(0xF0553A, 0xC22A12), releaseSide: Color(hex: 0x7A1806),
                crank: (arm: Color(hex: 0x1C140C), hub: Color(hex: 0xD9381E), handle: Color(hex: 0x1C140C), ring: Color(hex: 0xD9381E)),
                teeth: (12, 0.5, Color(hex: 0xE6D6B6)), capRing: Color(hex: 0x1C140C)),
            focus: .knob, shutter: .tab, aperture: .tab, wind: .strip, meter: .needle,
            tall: PanelArrangement(areas: [
            [.roll, .roll, .meter],
            [.wind, .focus, .focus],
            [.wind, .shut, .ap],
            [.wind, .loupe, .rel],
            [.rew, .loupe, .rel]],
            columns: [0.8, 1, 1], rows: [0.4, 0.9, 0.9, 0.7, 0.7]),
            wide: PanelArrangement(areas: [
            [.focus, .shut, .ap, .meter, .roll, .rel, .wind],
            [.focus, .shut, .ap, .loupe, .rew, .rel, .wind]],
            columns: [1.2, 0.8, 0.8, 1, 0.6, 1, 0.6], rows: [1, 1]),
            rings: false, arc: false, hood: false, color: false),
    ]
}
