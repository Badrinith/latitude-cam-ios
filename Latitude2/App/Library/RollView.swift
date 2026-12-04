import LatitudeKit
import SwiftUI

/// One roll as a contact sheet: a large title, the film, frame count and date, and the frames oldest first.
struct RollView: View {
    let model: GalleryModel, images: FrameImages
    /// Nil shows the newest roll.
    let rollID: UUID?
    let onBack: () -> Void
    var onRolls: (() -> Void)?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var width: CGFloat = 0
    @State private var choosingFilm = false
    @State private var updating: Int?          // photos a film change is updating: said once the sheet has closed
    @State private var notice: String?

    private var roll: GalleryRoll? {
        guard let rollID else { return model.rolls.first }
        return model.rolls.first { $0.id == rollID }
    }

    var body: some View {
        ScrollView {
            if let roll { sheet(roll) }
        }
        .scrollIndicators(.hidden)
        .overlay { if model.loaded, roll == nil { empty } }
        .background(GalleryStyle.background)
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
        .safeAreaBar(edge: .top) {
            GalleryBar(backLabel: rollID == nil ? "Close" : "Back", back: onBack) {
                if let onRolls {
                    Button(action: onRolls) {
                        Text("Rolls").font(.system(size: 16, weight: .semibold))
                            .padding(.horizontal, 18).frame(minHeight: 44)
                    }
                    .foregroundStyle(.white)
                    .glassEffect(.instrument.interactive(), in: .capsule)
                    .accessibilityHint("Shows every roll.")
                }
            } trailing: {
                if let roll, !roll.frames.isEmpty {
                    Button { choosingFilm = true } label: {
                        Text("Film").font(.system(size: 16, weight: .semibold))
                            .padding(.horizontal, 18).frame(minHeight: 44)
                    }
                    .foregroundStyle(.white)
                    .glassEffect(.instrument.interactive(), in: .capsule)
                    .accessibilityHint("Changes the film of every frame in this roll.")
                }
            }
        }
        .sheet(isPresented: $choosingFilm, onDismiss: { notice = updating.map { Self.updatingNotice(photos: $0) }; updating = nil }) {
            if let roll {
                FilmSheet(rollFilm: roll.roll.stockID, confirmation: { Self.filmQuestion(frames: roll.frames.count, stock: $0) }, pick: {
                    let n = try await model.changeFilm(of: roll.id, to: $0)
                    if n > 0, model.photosAccess != .refused { updating = n }    // with Photos off nothing there is updated
                }) { choosingFilm = false }
            }
        }
        .alert(notice ?? "", isPresented: Binding(get: { notice != nil }, set: { if !$0 { notice = nil } })) {}
        #if DEBUG
        .task { if ProcessInfo.processInfo.environment["LAT2_ROLL_FILM"] == "1" { choosingFilm = true } }
        #endif
        .toolbar(.hidden, for: .navigationBar)
        .animation(reduceMotion ? .easeOut(duration: 0.2) : .smooth(duration: 0.35), value: roll?.frames.map(\.id))
    }

    static func filmQuestion(frames n: Int, stock: FilmStock) -> String {
        "Change all \(n) \(n == 1 ? "frame" : "frames") to \(stock.name)? Your other edits stay."
    }

    static func updatingNotice(photos n: Int) -> String { "Updating \(n) \(n == 1 ? "photo" : "photos") in Photos." }

    private func sheet(_ roll: GalleryRoll) -> some View {
        let columns = Array(repeating: GridItem(.flexible(), spacing: 8, alignment: .top),
                            count: GalleryScreen.columns(width: width))
        return VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 6) {
                Text(roll.title).font(GalleryStyle.title).tracking(-0.68).foregroundStyle(.white)
                Text(roll.subtitle).galleryLabel()
            }
            .accessibilityElement(children: .combine)
            .accessibilityAddTraits(.isHeader)
            .padding(.bottom, 24)
            LazyVGrid(columns: columns, alignment: .leading, spacing: 18) {
                ForEach(Array(roll.frames.enumerated()), id: \.element.id) { i, n in
                    NavigationLink(value: GalleryRoute.frame(roll: roll.id, frame: n.id)) { cell(n, number: i + 1) }
                        .buttonStyle(.plain)
                }
            }
        }
        .padding(.horizontal, 16)
        .padding(.top, 10)
        .padding(.bottom, 40)
    }

    private func cell(_ n: Negative, number: Int) -> some View {
        let inPhotos = model.inPhotos(n), lostHighlights = (n.lost ?? 0) >= 0.005
        return VStack(alignment: .leading, spacing: 5) {
            FrameThumb(negative: n, images: images)
                .shadow(color: .black.opacity(0.5), radius: 4, y: 3)
                .overlay(alignment: .topTrailing) {
                    if lostHighlights { Circle().fill(.red).frame(width: 7, height: 7).padding(5) }
                }
            Text(String(format: "%02d", number)).galleryLabel()
            if !inPhotos {
                Text("NOT IN PHOTOS").font(.system(size: 8.5, weight: .semibold, design: .monospaced)).tracking(0.4)
                    .foregroundStyle(GalleryStyle.quietColour).lineLimit(1).minimumScaleFactor(0.7)
                    .padding(.top, -3)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Frame \(number)")
        .accessibilityValue((inPhotos ? "In Photos" : "Not in Photos") + (lostHighlights ? ", highlights lost" : ""))
    }

    private var empty: some View {
        Text("No photographs yet. Take one with the lens.")
            .font(.callout.weight(.semibold))
            .multilineTextAlignment(.center)
            .foregroundStyle(.white)
            .padding(32)
    }
}
