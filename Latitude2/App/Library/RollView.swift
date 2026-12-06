import LatitudeKit
import SwiftUI

/// One roll as a contact sheet: its title, film, frame count and date, and the frames oldest first.
struct RollView: View {
    let model: GalleryModel, images: FrameImages, darkroom: Darkroom
    let rollID: UUID
    let onBack: () -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var type
    @State private var width: CGFloat = 0
    @State private var choosingFilm = false
    @State private var updating: Int?          // photos a film change is updating: said once the sheet has closed
    @State private var notice: String?
    @State private var selecting = false
    @State private var selected: Set<UUID> = []
    @State private var exporting: ExportModel?
    @State private var sharedRecipe: [URL]?
    @State private var right: CGFloat?          // where the open Duo's right pane starts

    private var roll: GalleryRoll? { model.rolls.first { $0.id == rollID } }

    var body: some View { page.sideStripHost() }

    @ViewBuilder private var page: some View {
        ScrollView {
            if let roll { sheet(roll) }
        }
        .scrollIndicators(.hidden)
        .safeAreaInset(edge: .bottom) { if let roll { keys(roll) } }     // under the pane sheets, so they cover it
        .background(GalleryStyle.background)
        .background { RightPaneReader(right: $right) }
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
        .safeAreaBar(edge: .top) {
            if let roll {
                PageHeader(title: roll.title, caption: roll.subtitle, backLabel: "Rolls", back: onBack) {
                    if !roll.frames.isEmpty {
                        BarGlyph(symbol: selecting ? "xmark" : "checkmark.circle", label: selecting ? "Cancel" : "Select",
                                 hint: selecting ? "" : "Choose frames to export.") { selecting.toggle(); selected = [] }
                    }
                }
            }
        }
        // The roll's last frame was deleted: the roll is gone, so go back to the rolls.
        .onChange(of: model.loaded && roll == nil) { _, gone in if gone { onBack() } }
        .paneSheet(isPresented: $choosingFilm, onDismiss: { notice = updating.map { Self.updatingNotice(photos: $0) }; updating = nil }) {
            if let roll {
                FilmSheet(rollFilm: roll.roll.stockID, confirmation: { Self.filmQuestion(frames: roll.frames.count, stock: $0) }, pick: {
                    let n = try await model.changeFilm(of: roll.id, to: $0)
                    if n > 0, model.photosAccess != .refused { updating = n }    // with Photos off nothing there is updated
                }) { choosingFilm = false }
                .recipeNotice()
            }
        }
        .onChange(of: roll?.frames.isEmpty ?? true) { _, none in if none { selecting = false; selected = [] } }
        .paneSheet(item: $exporting, onDismiss: { selecting = false; selected = [] }) { ExportSheet(model: $0).recipeNotice().presentationDetents([.large]) }
        .sheet(isPresented: Binding(get: { sharedRecipe != nil }, set: { if !$0 { sharedRecipe = nil } })) {
            if let sharedRecipe { ShareSheet(urls: sharedRecipe).recipeNotice().presentationDetents([.medium, .large]).ignoresSafeArea() }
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

    /// The selected frames that are still in the roll, in roll order, with their numbers.
    static func chosen(_ frames: [Negative], selected: Set<UUID>) -> [ExportModel.Frame] {
        frames.enumerated().filter { selected.contains($0.element.id) }.map { ExportModel.Frame(negative: $0.element, number: $0.offset + 1) }
    }

    /// A frame lost highlights when half a percent or more of its RAW clipped.
    static func lostHighlights(_ n: Negative) -> Bool { (n.lost ?? 0) >= 0.005 }

    private func keys(_ roll: GalleryRoll) -> some View {
        let empty = roll.frames.isEmpty
        // Side by side, or one over the other at accessibility sizes, so each key keeps its whole name.
        return (type.isAccessibilitySize ? AnyLayout(VStackLayout(spacing: 10)) : AnyLayout(HStackLayout(spacing: 10))) {
            if selecting {
                let frames = Self.chosen(roll.frames, selected: selected), n = frames.count
                WideKey(title: "Export \(n) \(n == 1 ? "photo" : "photos")") {
                    exporting = ExportModel(darkroom: darkroom, rollTitle: roll.title, frames: frames)
                }
                .disabled(n == 0).opacity(n == 0 ? 0.5 : 1)
            } else {
                WideKey(title: "Share recipe", symbol: "square.and.arrow.up", primary: false) {
                    do { sharedRecipe = try model.recipeFile(for: roll.id).map { [$0] } }
                    catch { notice = "The recipe could not be shared." }
                }
                .disabled(empty)
                WideKey(title: "Develop roll") { choosingFilm = true }     // the primary key
                    .disabled(empty).opacity(empty ? 0.5 : 1)
                    .accessibilityHint("Changes the film of every frame in this roll.")
            }
        }
        .frame(maxWidth: 560)
        .padding(.horizontal, 16)
        .padding(.bottom, 8)
        .frame(maxWidth: .infinity)
        .inRightPane(right)     // on the open Duo the keys sit right of the fold, not across it
    }

    private func sheet(_ roll: GalleryRoll) -> some View {
        let columns = Array(repeating: GridItem(.flexible(), spacing: 5, alignment: .top),
                            count: GalleryScreen.columns(width: width))
        let anyLost = roll.frames.contains(where: Self.lostHighlights)
        return VStack(alignment: .leading, spacing: 0) {
            if anyLost {
                HStack(spacing: 8) { ClipDot(); Text("LOST HIGHLIGHTS").galleryLabel() }
                    .padding(.leading, 9).padding(.bottom, 12)
                    .accessibilityElement(children: .combine)
            }
            LazyVGrid(columns: columns, alignment: .leading, spacing: 10) {
                ForEach(Array(roll.frames.enumerated()), id: \.element.id) { i, n in
                    if selecting {
                        Button { if !selected.insert(n.id).inserted { selected.remove(n.id) } } label: {
                            cell(n, number: i + 1).overlay(alignment: .bottomTrailing) {
                                if selected.contains(n.id) {
                                    Image(systemName: "checkmark.circle.fill").font(.title3).foregroundStyle(Color.onAmber, Color.amber)
                                        .padding(.trailing, 4).padding(.bottom, 26)
                                }
                            }
                        }
                        .buttonStyle(.plain)
                        .accessibilityValue(selected.contains(n.id) ? "Selected" : "")
                    } else {
                        NavigationLink(value: GalleryRoute.frame(roll: roll.id, frame: n.id)) { cell(n, number: i + 1) }
                            .buttonStyle(.plain)
                    }
                }
            }
        }
        .padding(.horizontal, 7)
        .padding(.top, 12)
        .padding(.bottom, 24)
    }

    private func cell(_ n: Negative, number: Int) -> some View {
        let inPhotos = model.inPhotos(n), lost = Self.lostHighlights(n)
        return VStack(alignment: .leading, spacing: 4) {
            FrameThumb(negative: n, images: images)
                .overlay(alignment: .topTrailing) { if lost { ClipDot().padding(5) } }
            let label = Text(String(format: "%02d", number)).font(.system(.footnote, design: .monospaced).weight(.semibold))
                .foregroundStyle(ControlStyle.muted)
            if inPhotos {
                label
            } else {
                let note = Text("NOT IN PHOTOS").font(.system(size: 8.5, weight: .semibold, design: .monospaced)).tracking(0.4)
                    .foregroundStyle(GalleryStyle.quietColour).lineLimit(1).minimumScaleFactor(0.7)
                // Beside the number when it fits with room to spare; in a narrow cell (the open Duo upright) under it, clear of the next frame's number.
                ViewThatFits(in: .horizontal) {
                    HStack(alignment: .firstTextBaseline, spacing: 4) { label; Spacer(minLength: 0); note.fixedSize().padding(.trailing, 10) }
                    VStack(alignment: .leading, spacing: 1) { label; note }
                }
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Frame \(number)")
        .accessibilityValue((lost ? "Lost highlights, " : "") + (inPhotos ? "in Photos" : "not in Photos"))
    }
}
