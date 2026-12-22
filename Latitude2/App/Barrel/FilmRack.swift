import LatitudeKit
import SwiftUI

extension EnvironmentValues { @Entry var panelScroll: ScrollViewProxy? }

/// A film: its cartridge, its name and what it is like.
struct Cartridge: View {
    let stock: FilmStock, loaded: Bool, picked: Bool
    var body: some View {
        HStack(spacing: 14) {
            FilmCan(stockID: stock.id).frame(width: 24, height: 32)
            VStack(alignment: .leading, spacing: 1) {
                Text(stock.name).font(.system(.callout, weight: .medium)).foregroundStyle(picked ? Color.accent : .white).lineLimit(1).minimumScaleFactor(0.7)
                Text(stock.character).font(.footnote).foregroundStyle(ControlStyle.muted).lineLimit(2).minimumScaleFactor(0.8)
            }
            Spacer(minLength: 0)
            if picked { CameraMark(.check, size: 18).foregroundStyle(Color.accent) }
            else if loaded { Text("Loaded").font(.footnote).foregroundStyle(ControlStyle.muted) }
        }
        .frame(maxWidth: .infinity, minHeight: 52)
        .dynamicTypeSize(...DynamicTypeSize.accessibility2)
        .contentShape(.rect)
    }
}

/// Every film, by family. A tap picks one.
struct FilmRack: View {
    let loaded: String
    @Binding var picked: String
    @Environment(\.feel) private var feel
    @Environment(\.panelScroll) private var scroll

    var body: some View {
        LazyVStack(alignment: .leading, spacing: 0) {
            ForEach(FilmFamily.allCases, id: \.self) { family in
                Text(family.rawValue).font(.footnote).foregroundStyle(ControlStyle.muted).dynamicTypeSize(...DynamicTypeSize.accessibility2).padding(.top, family == FilmFamily.allCases.first ? 0 : 16).padding(.bottom, 4)
                    .accessibilityAddTraits(.isHeader)
                ForEach(FilmStock.all.filter { $0.family == family }) { stock in
                    Button { if picked != stock.id { feel(.fullStop); withAnimation(Motion.key) { picked = stock.id } } } label: {
                        Cartridge(stock: stock, loaded: stock.id == loaded, picked: stock.id == picked)
                    }
                        .buttonStyle(PressStyle()).id(stock.id)
                        .accessibilityElement(children: .ignore)
                        .accessibilityLabel("\(stock.name), \(stock.character)")
                        .accessibilityValue(stock.id == loaded ? "on this roll" : "")
                        .accessibilityAddTraits(stock.id == picked ? [.isButton, .isSelected] : .isButton)
                }
            }
        }
        .onAppear { scroll?.scrollTo(picked, anchor: .center) }
    }
}
