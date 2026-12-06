import SwiftUI

/// Every roll as a card, newest first, with the space they take; a tap opens the roll.
struct RollsList: View {
    @Environment(\.dynamicTypeSize) private var type
    let model: GalleryModel, images: FrameImages
    let onCamera: () -> Void
    @State private var width: CGFloat = 0

    static func caption(rolls n: Int, bytes: Int64) -> String {
        "\(n) \(n == 1 ? "ROLL" : "ROLLS") · \(ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file).uppercased())"
    }

    var body: some View { page.sideStripHost() }

    @ViewBuilder private var page: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                header.padding(.bottom, 26)
                if !model.rolls.isEmpty { grid }
            }
            .padding(.horizontal, 16)
            .padding(.top, 4)
            .padding(.bottom, 40)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .scrollIndicators(.hidden)
        .overlay {
            if model.loaded, model.rolls.isEmpty {
                EmptyState(symbol: "film", title: "No rolls yet", message: "Take a picture and it lands here, with its negative.",
                           action: "Open camera", perform: onCamera)
            }
        }
        .background(GalleryStyle.background)
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
        .toolbar(.hidden, for: .navigationBar)
    }

    private var header: some View {
        HStack(alignment: .top) {
            VStack(alignment: .leading, spacing: 2) {
                Text("Rolls").font(GalleryStyle.title).tracking(-0.68).foregroundStyle(ControlStyle.text)
                Text(Self.caption(rolls: model.rolls.count, bytes: model.rolls.reduce(0) { $0 + $1.bytes })).galleryLabel()
            }
            .padding(.leading, 4)
            .accessibilityElement(children: .combine)
            .accessibilityAddTraits(.isHeader)
            Spacer(minLength: 8)
            BarGlyph(symbol: "camera", label: "Camera", hint: "Back to the camera.", action: onCamera)
        }
    }

    private var grid: some View {
        let columns = Array(repeating: GridItem(.flexible(), spacing: 12, alignment: .top), count: GalleryScreen.rollColumns(width: width, large: type.isAccessibilitySize))
        return LazyVGrid(columns: columns, alignment: .leading, spacing: 18) {
            ForEach(model.rolls) { roll in
                NavigationLink(value: GalleryRoute.roll(roll.id)) { card(roll) }
                    .buttonStyle(.plain)
            }
        }
    }

    private func card(_ roll: GalleryRoll) -> some View {
        let n = roll.frames.count
        return VStack(alignment: .leading, spacing: 0) {
            if let last = roll.frames.last {
                FrameThumb(negative: last, images: images, corner: 11)
            }
            Text(roll.title).font(.headline).foregroundStyle(ControlStyle.text).padding(.top, 8)
            Text(roll.film).galleryLabel().padding(.top, 4)
            Text("\(n) \(n == 1 ? "FRAME" : "FRAMES") · \(roll.dateText)").galleryLabel().padding(.top, 4)
        }
        .contentShape(.rect)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(roll.title)
        .accessibilityValue("\(roll.subtitle.lowercased()), \(ByteCountFormatter.string(fromByteCount: roll.bytes, countStyle: .file))")
        .accessibilityAddTraits(.isButton)
    }
}
