import LatitudeKit
import SwiftUI

/// The Film group's stocks, family by family, in one sideways strip: a small picture of the frame in each, its name under it,
/// and an amber ring on the one chosen. A tap picks it.
struct StockStrip: View {
    let chosen: String
    /// One per stock in `FilmStock.all` order; empty or nil until rendered.
    let thumbnails: [CGImage?]
    let pick: (FilmStock) -> Void

    var body: some View {
        ScrollView(.horizontal) {
            HStack(alignment: .top, spacing: 18) {
                ForEach(FilmFamily.allCases, id: \.self) { family in
                    VStack(alignment: .leading, spacing: 6) {
                        Text(family.rawValue.uppercased()).galleryLabel()
                        HStack(alignment: .top, spacing: 10) {
                            ForEach(FilmStock.all.filter { $0.family == family }) { card($0) }
                        }
                    }
                }
            }
            .padding(.vertical, 8)
        }
        .scrollIndicators(.hidden)
    }

    private func card(_ stock: FilmStock) -> some View {
        let on = stock.id == chosen
        let i = FilmStock.all.firstIndex(of: stock) ?? 0
        let image = i < thumbnails.count ? thumbnails[i] : nil
        return Button { pick(stock) } label: {
            VStack(spacing: 5) {
                ZStack {
                    RoundedRectangle(cornerRadius: 10).fill(GalleryStyle.plate)
                    if let image { Image(decorative: image, scale: 1).resizable().scaledToFill() }
                }
                .frame(width: 64, height: 64)
                .clipShape(.rect(cornerRadius: 10))
                .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(on ? Color.amber : .white.opacity(0.08), lineWidth: on ? 2 : 1))
                Text(stock.name).font(.system(size: 11, weight: on ? .semibold : .regular))
                    .foregroundStyle(on ? Color.amber : .white).lineLimit(1)
            }
            .frame(width: 72)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(stock.name), \(stock.family.rawValue), \(stock.character)")
        .accessibilityValue(on ? "chosen" : "")
        .accessibilityAddTraits(on ? [.isButton, .isSelected] : .isButton)
    }
}
