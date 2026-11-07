//
//  FilmStock.swift
//  LatitudeCam
//
//  What a roll of each stock is rated at, and the light it expects. Kept off
//  FilmPreset's declaration so the look table in Theme.swift stays about looks.
//

import Foundation

/// The light a stock is balanced for. Daylight film is the default; tungsten
/// film turns warm indoor light neutral and so reads cool in daylight.
enum ColourBalance: Equatable {
    case daylight, tungsten

    /// The source white point handed to the render's temperature step, which
    /// maps it to a 6500 K target. Daylight is 6500, so that step is the
    /// identity; tungsten is 3200, which pulls the picture cool.
    var renderKelvin: Double {
        switch self {
        case .daylight: return 6500
        case .tungsten: return 3200
        }
    }
}

extension FilmPreset {
    /// The speed printed on the box, which sets how far the roll's exposure
    /// is rated. Unknown ids fall back to 200.
    var boxISO: Int {
        switch id {
        case "vermilion", "ash": return 100
        case "porcelain": return 160
        case "harbour", "mono", "rust": return 400
        case "ledger": return 500
        default: return 200 // neutral, meridian, amber, slate
        }
    }

    /// Only Ledger is tungsten stock; everything else (and any unknown id) is daylight.
    var balance: ColourBalance { id == "ledger" ? .tungsten : .daylight }
}
