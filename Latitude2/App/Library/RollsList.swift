import SwiftUI

/// Every roll, newest first, with the space each takes; a tap opens the roll.
struct RollsList: View {
    let model: GalleryModel, images: FrameImages
    let onBack: () -> Void

    private static func size(_ bytes: Int64) -> String {
        ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file)
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                VStack(alignment: .leading, spacing: 6) {
                    Text("Rolls").font(GalleryStyle.title).tracking(-0.68).foregroundStyle(ControlStyle.text)
                    let n = model.rolls.count
                    Text("\(n) \(n == 1 ? "ROLL" : "ROLLS") · \(Self.size(model.rolls.reduce(0) { $0 + $1.bytes }).uppercased())")
                        .galleryLabel()
                }
                .accessibilityElement(children: .combine)
                .accessibilityAddTraits(.isHeader)
                .padding(.bottom, 24)
                if !model.rolls.isEmpty { list }
            }
            .padding(.horizontal, 16)
            .padding(.top, 10)
            .padding(.bottom, 40)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .scrollIndicators(.hidden)
        .background(GalleryStyle.background)
        .safeAreaBar(edge: .top) {
            GalleryBar(backLabel: "Back", back: onBack) { EmptyView() } trailing: { EmptyView() }
        }
        .toolbar(.hidden, for: .navigationBar)
    }

    private var list: some View {
        VStack(spacing: 0) {
            ForEach(Array(model.rolls.enumerated()), id: \.element.id) { i, roll in
                if i > 0 { Rectangle().fill(ControlStyle.hairline).frame(height: 1).padding(.leading, 58) }
                NavigationLink(value: GalleryRoute.roll(roll.id)) { row(roll) }
                    .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 14)
        .plate(.rect(cornerRadius: 22))
        .frame(maxWidth: 560)     // a readable column on the open Duo
    }

    private func row(_ roll: GalleryRoll) -> some View {
        HStack(spacing: 14) {
            if let last = roll.frames.last {
                FrameThumb(negative: last, images: images, corner: 4).frame(width: 44)
            }
            VStack(alignment: .leading, spacing: 5) {
                HStack(alignment: .firstTextBaseline) {
                    Text(roll.title).font(.system(size: 17, weight: .semibold)).foregroundStyle(ControlStyle.text)
                    Spacer(minLength: 8)
                    Text(Self.size(roll.bytes).uppercased()).galleryLabel(ControlStyle.text)
                }
                Text(roll.subtitle).galleryLabel().lineLimit(1).minimumScaleFactor(0.75)
            }
            Image(systemName: "chevron.right").font(.system(size: 13, weight: .semibold)).foregroundStyle(GalleryStyle.quietColour)
        }
        .padding(.vertical, 12)
        .frame(minHeight: 44)
        .contentShape(.rect)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(roll.title)
        .accessibilityValue("\(roll.subtitle.lowercased()), \(Self.size(roll.bytes))")
        .accessibilityAddTraits(.isButton)
    }
}
