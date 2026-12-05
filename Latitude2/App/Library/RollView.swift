import LatitudeKit
import SwiftUI

/// One roll as a contact sheet: a large title, the film, frame count and date, and the frames oldest first.
struct RollView: View {
    let model: GalleryModel, images: FrameImages, darkroom: Darkroom
    /// Nil shows the newest roll.
    let rollID: UUID?
    let onBack: () -> Void
    var onRolls: (() -> Void)?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var width: CGFloat = 0
    @State private var choosingFilm = false
    @State private var updating: Int?          // photos a film change is updating: said once the sheet has closed
    @State private var notice: String?
    @State private var selecting = false
    @State private var selected: Set<UUID> = []
    @State private var exporting: ExportModel?
    @State private var sharedRecipe: [URL]?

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
                    .foregroundStyle(ControlStyle.text)
                    .instrumentGlass(in: .capsule, interactive: true)
                    .accessibilityHint("Shows every roll.")
                }
            } trailing: {
                if let roll, !roll.frames.isEmpty {
                    Button { selecting.toggle(); selected = [] } label: {
                        Text(selecting ? "Cancel" : "Select").font(.system(size: 16, weight: .semibold))
                            .padding(.horizontal, 18).frame(minHeight: 44)
                    }
                    .foregroundStyle(ControlStyle.text)
                    .instrumentGlass(in: .capsule, interactive: true)
                }
            }
        }
        .sheet(isPresented: $choosingFilm, onDismiss: { notice = updating.map { Self.updatingNotice(photos: $0) }; updating = nil }) {
            if let roll {
                FilmSheet(rollFilm: roll.roll.stockID, confirmation: { Self.filmQuestion(frames: roll.frames.count, stock: $0) }, pick: {
                    let n = try await model.changeFilm(of: roll.id, to: $0)
                    if n > 0, model.photosAccess != .refused { updating = n }    // with Photos off nothing there is updated
                }) { choosingFilm = false }
                .recipeNotice()
            }
        }
        .onChange(of: roll?.id) { selecting = false; selected = [] }
        .onChange(of: roll?.frames.isEmpty ?? true) { _, none in if none { selecting = false; selected = [] } }
        .safeAreaInset(edge: .bottom) { if let roll { keys(roll) } }
        .sheet(item: $exporting, onDismiss: { selecting = false; selected = [] }) { ExportSheet(model: $0).recipeNotice().presentationDetents([.large]) }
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

    static func lostCopy(frames: [Int]) -> String {
        frames.isEmpty ? "None" : "Frames " + frames.map { String(format: "%02d", $0) }.joined(separator: " · ")
    }

    static func storageCopy(bytes: Int64) -> String { ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file) }

    private func keys(_ roll: GalleryRoll) -> some View {
        let empty = roll.frames.isEmpty
        return HStack(spacing: 12) {
            if selecting {
                let frames = Self.chosen(roll.frames, selected: selected), n = frames.count
                Button { exporting = ExportModel(darkroom: darkroom, rollTitle: roll.title, frames: frames) } label: {
                    key("Export \(n) \(n == 1 ? "photo" : "photos")").foregroundStyle(Color.onAmber).background { SettingsStyle.lit(.capsule) }
                }
                .disabled(n == 0).opacity(n == 0 ? 0.5 : 1)
            } else {
                Button {
                    do { sharedRecipe = try model.recipeFile(for: roll.id).map { [$0] } }
                    catch { notice = "The recipe could not be shared." }
                } label: { key("Share recipe").foregroundStyle(ControlStyle.text) }
                .instrumentGlass(in: .capsule, interactive: true)
                .disabled(empty)
                Button { choosingFilm = true } label: {
                    key("Develop roll").foregroundStyle(Color.onAmber).background { SettingsStyle.lit(.capsule) }     // the primary key
                }
                .disabled(empty).opacity(empty ? 0.5 : 1)
                .accessibilityHint("Changes the film of every frame in this roll.")
            }
        }
        .buttonStyle(.plain)
        .padding(.bottom, 8)
    }

    private func key(_ title: String) -> some View {
        Text(title).font(.system(size: 16, weight: .semibold)).lineLimit(1).fixedSize()
            .padding(.horizontal, 20).frame(minHeight: 50).contentShape(.capsule)
    }

    private func rows(_ roll: GalleryRoll) -> some View {
        let lost = roll.frames.enumerated().filter { ($0.element.lost ?? 0) >= 0.005 }.map { $0.offset + 1 }
        return VStack(spacing: 0) {
            row("Lost highlights", Self.lostCopy(frames: lost))
            Divider()
            row("Storage", Self.storageCopy(bytes: roll.bytes))
        }
        .padding(.horizontal, 16).padding(.vertical, 4)
        .plate(.rect(cornerRadius: 22))
        .padding(.bottom, 24)
    }

    private func row(_ title: String, _ value: String) -> some View {
        RowStack { Text(title); Spacer(minLength: 8); Text(value).foregroundStyle(GalleryStyle.quietColour) }
            .font(.system(size: 15)).foregroundStyle(ControlStyle.text).frame(minHeight: 44)
            .accessibilityElement(children: .combine)
    }

    private func sheet(_ roll: GalleryRoll) -> some View {
        let columns = Array(repeating: GridItem(.flexible(), spacing: 8, alignment: .top),
                            count: GalleryScreen.columns(width: width))
        return VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 6) {
                Text(roll.title).font(GalleryStyle.title).tracking(-0.68).foregroundStyle(ControlStyle.text)
                Text(roll.subtitle).galleryLabel()
            }
            .accessibilityElement(children: .combine)
            .accessibilityAddTraits(.isHeader)
            .padding(.bottom, 16)
            rows(roll)
            LazyVGrid(columns: columns, alignment: .leading, spacing: 18) {
                ForEach(Array(roll.frames.enumerated()), id: \.element.id) { i, n in
                    if selecting {
                        Button { if !selected.insert(n.id).inserted { selected.remove(n.id) } } label: {
                            cell(n, number: i + 1).overlay(alignment: .bottomTrailing) {
                                if selected.contains(n.id) {
                                    Image(systemName: "checkmark.circle.fill").foregroundStyle(Color.amber).padding(4)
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
        .padding(.horizontal, 16)
        .padding(.top, 10)
        .padding(.bottom, 40)
    }

    private func cell(_ n: Negative, number: Int) -> some View {
        let inPhotos = model.inPhotos(n), lostHighlights = (n.lost ?? 0) >= 0.005
        return VStack(alignment: .leading, spacing: 5) {
            FrameThumb(negative: n, images: images)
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
        .accessibilityValue((lostHighlights ? "Lost highlights, " : "") + (inPhotos ? "in Photos" : "not in Photos"))
    }

    private var empty: some View {
        Text("No photographs yet. Take one with the lens.")
            .font(.callout.weight(.semibold))
            .multilineTextAlignment(.center)
            .foregroundStyle(ControlStyle.text)
            .padding(32)
    }
}
