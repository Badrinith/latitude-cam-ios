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

/// Every film: the favourites, then the rest by family. A tap picks one.
struct FilmRack: View {
    let loaded: String
    @Binding var picked: String
    @Environment(\.feel) private var feel
    @Environment(\.panelScroll) private var scroll

    private var groups: [(title: String, films: [FilmStock])] {
        let all = FilmStock.offered(keeping: loaded), liked = Set(Preferences.favouriteFilms)
        return ([("Favourites", all.filter { liked.contains($0.id) })] + FilmFamily.allCases.map { f in (f.rawValue, all.filter { $0.family == f && !liked.contains($0.id) }) }).filter { !$0.1.isEmpty }
    }

    var body: some View {
        let groups = groups
        LazyVStack(alignment: .leading, spacing: 0) {
            ForEach(groups, id: \.title) { group in
                Text(group.title).font(.footnote).foregroundStyle(ControlStyle.muted).dynamicTypeSize(...DynamicTypeSize.accessibility2).padding(.top, group.title == groups.first?.title ? 0 : 16).padding(.bottom, 4)
                    .accessibilityAddTraits(.isHeader)
                ForEach(group.films) { stock in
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
