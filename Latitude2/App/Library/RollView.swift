import LatitudeKit
import SwiftUI

/// One roll as a contact sheet: its title, film, frame count and date, and the frames oldest first.
struct RollView: View {
    let model: GalleryModel, images: FrameImages, darkroom: Darkroom
    let rollID: UUID
    let onBack: () -> Void
    @Environment(\.feel) private var feel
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
        .swipesToCamera(!selecting)
        .safeAreaInset(edge: .bottom) { if let roll { keys(roll) } }     // under the pane sheets, so they cover it
        .background(GalleryStyle.background)
        .background { RightPaneReader(right: $right) }
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
        .safeAreaBar(edge: .top) { if let roll { rail(roll) } }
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
        .task {
            let env = ProcessInfo.processInfo.environment
            if env["LAT2_ROLL_FILM"] == "1" { choosingFilm = true }
            // LAT2_ROLL_SELECT=n (debug builds): opens choosing, with the frames at every third place from n chosen, for screenshots.
            if let n = env["LAT2_ROLL_SELECT"].flatMap(Int.init), let roll {
                selecting = true
                selected = Set(roll.frames.enumerated().filter { $0.offset >= n && ($0.offset - n) % 3 == 0 }.map(\.element.id))
            }
        }
        #endif
        .toolbar(.hidden, for: .navigationBar)
        .animation(Motion.of(Motion.slide, reduceMotion), value: roll?.frames.map(\.id))
        .animation(Motion.of(Motion.slide, reduceMotion), value: selecting)
        .animation(Motion.of(Motion.key, reduceMotion), value: selected)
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

    /// "LOST 2%": the share of the RAW that clipped, a whole percent at least.
    static func lostTag(_ n: Negative) -> String { "Lost \(max(1, Int(((n.lost ?? 0) * 100).rounded())))%" }

    /// Back and Select on the iPhone's top rail (the Duo's side strip takes them), then the title and the film line.
    private func rail(_ roll: GalleryRoll) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                BackKeys(label: "Rolls", back: onBack)
                Spacer(minLength: 0)
                if !roll.frames.isEmpty {
                    SelectKey(selecting: selecting, hint: "Choose frames to export.") { selecting.toggle(); selected = [] }
                }
            }
            .padding(.horizontal, -BarGlyph.inset)
            HStack(alignment: .lastTextBaseline) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(roll.title).font(GalleryStyle.title).foregroundStyle(ControlStyle.text).lineLimit(1).minimumScaleFactor(0.7)
                    Text("\(roll.filmLine), \(roll.countLine)").galleryLabel().lineLimit(2)
                }
                .accessibilityElement(children: .combine)
                .accessibilityAddTraits(.isHeader)
                Spacer(minLength: 8)
                if selecting { SelectedCount(n: selected.count) }
            }
        }
        .padding(.horizontal, 16).padding(.vertical, 4)
    }

    /// One glass bar of capsule keys: Share recipe on the left, Develop roll, and the lit one thing to do next.
    private func keys(_ roll: GalleryRoll) -> some View {
        let large = type.isAccessibilitySize
        // Side by side, or one over the other at accessibility sizes, so each key keeps its whole name;
        // on a narrow screen Share recipe gives up its word first.
        return Group {
            if large { keyRow(roll, compact: false) }
            else { ViewThatFits(in: .horizontal) { keyRow(roll, compact: false); keyRow(roll, compact: true) } }
        }
        .padding(4)
        .keyMetal(in: .rect(cornerRadius: 30))
        .frame(maxWidth: 720)
        .padding(.horizontal, 16)
        .padding(.bottom, 8)
        .frame(maxWidth: .infinity)
        .inRightPane(right)     // on the open Duo the keys sit right of the fold, not across it
    }

    private func keyRow(_ roll: GalleryRoll, compact: Bool) -> some View {
        let empty = roll.frames.isEmpty, large = type.isAccessibilitySize
        let frames = Self.chosen(roll.frames, selected: selected), n = frames.count
        let share = {
            do { sharedRecipe = try model.recipeFile(for: roll.id).map { [$0] } }
            catch { feel(.refused); notice = "The recipe could not be shared." }
        }
        return (large ? AnyLayout(VStackLayout(spacing: 8)) : AnyLayout(HStackLayout(spacing: 8))) {
            Group {
                if compact { RoundKey(symbol: .share, label: "Share recipe", action: share) }
                else { CapsuleKey(title: "Share recipe", symbol: .share, fill: large, action: share) }
            }
            .disabled(empty)
            if !large { Spacer(minLength: 0) }
            CapsuleKey(title: "Develop roll", lit: !selecting, fill: large) { choosingFilm = true }
                .disabled(empty).opacity(empty ? 0.5 : 1)
                .accessibilityHint("Changes the film of every frame in this roll.")
            if selecting {
                let title = "Export \(n) \(n == 1 ? "photo" : "photos")"
                CapsuleKey(title: compact ? "Export \(n)" : title, lit: true, fill: large) {
                    exporting = ExportModel(darkroom: darkroom, rollTitle: roll.title, frames: frames)
                }
                .accessibilityLabel(title)
                .disabled(n == 0).opacity(n == 0 ? 0.5 : 1)
            }
        }
    }

    private func sheet(_ roll: GalleryRoll) -> some View {
        let columns = Array(repeating: GridItem(.flexible(), spacing: 8, alignment: .top), count: GalleryScreen.columns(width: width))
        return LazyVGrid(columns: columns, alignment: .leading, spacing: 8) {
            ForEach(Array(roll.frames.enumerated()), id: \.element.id) { i, n in
                if selecting {
                    Button { if !selected.insert(n.id).inserted { selected.remove(n.id) } } label: { cell(n, number: i + 1) }
                        .buttonStyle(PressStyle(click: .tick))
                } else {
                    NavigationLink(value: GalleryRoute.frame(roll: roll.id, frame: n.id)) { cell(n, number: i + 1) }.opens(n.id)
                        .buttonStyle(PressStyle(click: .tick))
                        .settlesIn()
                }
            }
        }
        .padding(.horizontal, 16)
        .padding(.top, 12)
        .padding(.bottom, 24)
    }

    /// The NOT IN PHOTOS tag; an imported frame never saved has its original in Photos, so it has none.
    static func showsNotInPhotos(_ n: Negative, inPhotos: Bool) -> Bool { !inPhotos && (n.imported == nil || n.photosAssetID != nil) }

    /// What VoiceOver reads for a frame, matching the tags on screen.
    static func spokenValue(_ n: Negative, inPhotos: Bool, lost: Bool) -> String {
        let place = inPhotos ? "in Photos" : showsNotInPhotos(n, inPhotos: false) ? "not in Photos" : "imported from Photos"
        return (lost ? "Lost highlights, " : "") + place
    }

    /// A frame with its number on the photo, a red Lost tag (or a quiet Not in Photos one), and while choosing a ring that
    /// turns into the red check, with the red edge round a chosen frame.
    private func cell(_ n: Negative, number: Int) -> some View {
        let inPhotos = model.inPhotos(n), lost = Self.lostHighlights(n), on = selected.contains(n.id)
        let notInPhotos = Self.showsNotInPhotos(n, inPhotos: inPhotos)
        let shape = RoundedRectangle(cornerRadius: 12)
        return FrameThumb(negative: n, images: images, corner: 12)
            .overlay(alignment: .bottomLeading) {
                Text(String(format: "%02d", number)).font(Barrel.din(14))
                    .foregroundStyle(.white).shadow(color: .black.opacity(0.8), radius: 2, y: 1)
                    .padding(.leading, 7).padding(.bottom, 6)
            }
            .overlay(alignment: .bottomTrailing) {
                if lost || notInPhotos {
                    Text(lost ? Self.lostTag(n) : "Not in Photos").font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(.white).lineLimit(1).minimumScaleFactor(0.6)
                        .padding(.horizontal, 5).padding(.vertical, 2)
                        .background(RoundedRectangle(cornerRadius: 6).fill(lost ? Color.red : Color.black.opacity(0.55)))
                        .padding(6).padding(.leading, 26)
                }
            }
            .overlay(alignment: .topTrailing) { if selecting { SelectMark(on: on).padding(6) } }
            .overlay { if on { shape.strokeBorder(Color.accent, lineWidth: 2).allowsHitTesting(false) } }
            .contentShape(shape)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Frame \(number)")
            .accessibilityValue(Self.spokenValue(n, inPhotos: inPhotos, lost: lost))
            .accessibilityAddTraits(on ? .isSelected : [])
    }
}
