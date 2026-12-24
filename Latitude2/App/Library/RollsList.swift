import LatitudeKit
import SwiftUI

/// Every roll as a card, newest first; a tap opens the roll. The roll in the camera comes first,
/// with a red edge and an IN CAMERA badge. Select chooses rolls to export; the last plate loads a new roll.
struct RollsList: View {
    @Environment(\.dynamicTypeSize) private var type
    let model: GalleryModel, images: FrameImages, darkroom: Darkroom
    let onCamera: () -> Void
    var onSettings: (() -> Void)?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.feel) private var feel
    @State private var width: CGFloat = 0
    @State private var selecting = false
    @State private var selected: Set<UUID> = []
    @State private var exporting: ExportModel?
    @State private var importModel: ImportModel
    @State private var picking = false
    @Namespace private var names
    @Environment(\.scenePhase) private var phase
    @Environment(\.openURL) private var openURL

    init(model: GalleryModel, images: FrameImages, darkroom: Darkroom, onCamera: @escaping () -> Void, onSettings: (() -> Void)? = nil) {
        self.model = model; self.images = images; self.darkroom = darkroom; self.onCamera = onCamera; self.onSettings = onSettings
        _importModel = State(initialValue: ImportModel(darkroom: darkroom) { await model.load() })
    }

    /// "IN CAMERA · 12/36", or "IN CAMERA · 12" for a roll with no length.
    static func inCameraBadge(_ roll: GalleryRoll) -> String {
        "In camera, \(roll.frames.count)" + (roll.roll.length.map { " of \($0)" } ?? "")
    }

    /// The chosen rolls' frames for one export, oldest roll first, numbered on through them; titled by the roll when there is one.
    static func export(_ rolls: [GalleryRoll], selected: Set<UUID>) -> (title: String, frames: [ExportModel.Frame]) {
        let chosen = rolls.filter { selected.contains($0.id) }.sorted { ($0.roll.startedAt, $0.number) < ($1.roll.startedAt, $1.number) }
        let frames = chosen.flatMap(\.frames).enumerated().map { ExportModel.Frame(negative: $0.element, number: $0.offset + 1) }
        return (chosen.count == 1 ? chosen[0].title : "Rolls", frames)
    }

    var body: some View { page.sideStripHost() }

    @ViewBuilder private var page: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                header.padding(.bottom, 14)
                if model.showsClips { ClipsGrid(model: model, columns: GalleryScreen.columns(width: width)).transition(page(.trailing)) }
                else if !model.rolls.isEmpty { grid.transition(page(.leading)) }
            }
            .padding(.horizontal, 16)
            .padding(.top, 4)
            .padding(.bottom, 40)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .scrollIndicators(.hidden)
        .swipesToCamera(!selecting, first: true)
        .onScrollPhaseChange { _, new in if new == .interacting { importModel.clearResult() } }
        .sheet(isPresented: $picking) {
            PhotoPicker(onFinish: { picking = false }) { picks, folder in
                importModel.begin()
                Task { await importModel.run(picks, folder: folder) }
            }
            .ignoresSafeArea()
        }
        .safeAreaBar(edge: .top) {
            VStack(alignment: .leading, spacing: 4) {
                rail
                if let line = importModel.line { Text(line).galleryLabel().padding(.horizontal, 16).padding(.bottom, 4) }
            }
        }
        .safeAreaInset(edge: .bottom) { if selecting { exportBar.transition(reduceMotion ? .opacity : .move(edge: .bottom)) } }
        .animation(Motion.of(Motion.slide, reduceMotion), value: selecting)
        .animation(Motion.of(Motion.key, reduceMotion), value: selected)
        .animation(Motion.of(Motion.slide, reduceMotion), value: model.showsClips)
        .animation(Motion.of(Motion.slide, reduceMotion), value: model.rolls.map(\.id))
        .animation(Motion.of(Motion.slide, reduceMotion), value: model.clips.map(\.id))
        .animation(Motion.of(Motion.slide, reduceMotion), value: importModel.line)
        .task(id: phase) { if phase == .active { await model.loadClips() } }          // Photos may have changed meanwhile
        .overlay {
            if model.showsClips {
                if model.clipsLoaded, model.clips.isEmpty { noClips }
            } else if model.loaded, model.rolls.isEmpty {
                EmptyState(symbol: .film, title: "No rolls yet", message: "Take a picture and it lands here, with its negative.",
                           action: "Open camera", perform: onCamera,
                           second: ("Import photos", { if !importModel.busy { picking = true } }))
            }
        }
        .background(GalleryStyle.background)
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
        .onChange(of: model.rolls.map(\.id)) { _, ids in selected.formIntersection(ids); if ids.isEmpty { selecting = false } }
        .paneSheet(item: $exporting, onDismiss: { selecting = false; selected = [] }) { ExportSheet(model: $0).recipeNotice().presentationDetents([.large]) }
        .toolbar(.hidden, for: .navigationBar)
    }

    /// Back to the camera on the left; Select (a lit Cancel while choosing) and Settings on the right. On the Duo the side strip takes them.
    private var rail: some View {
        HStack(spacing: 8) {
            BarGlyph(symbol: .back, label: "Camera", hint: "Back to the camera.", action: onCamera)
            Spacer(minLength: 0)
            if !model.showsClips {
                BarGlyph(symbol: ImportModel.symbol, label: ImportModel.label, hint: ImportModel.hint) { picking = true }
                    .disabled(importModel.busy)
            }
            if !model.showsClips, !model.rolls.isEmpty {
                SelectKey(selecting: selecting, hint: "Choose rolls to export.") { selecting.toggle(); selected = [] }
            }
            if let onSettings { BarGlyph(symbol: .settings, label: "Settings", action: onSettings) }
        }
        .padding(.horizontal, BarGlyph.margin).padding(.vertical, 4)
    }

    private var header: some View {
        HStack(alignment: .lastTextBaseline) {
            HStack(spacing: 20) { word("Rolls", clips: false); word("Clips", clips: true) }.padding(.vertical, -6)
            Spacer(minLength: 8)
            if selecting { SelectedCount(n: selected.count) }
        }
    }

    /// A page's name: the one shown is white, with the red line that slides between them.
    private func word(_ name: String, clips: Bool) -> some View {
        let on = model.showsClips == clips
        return Button { feel(.tick); withAnimation(Motion.of(Motion.slide, reduceMotion)) { model.showsClips = clips; selecting = false; selected = [] } } label: {
            Text(name).font(GalleryStyle.title).foregroundStyle(on ? ControlStyle.text : ControlStyle.muted).frame(minHeight: 44)
                .overlay(alignment: .bottom) { if on { Capsule().fill(Color.accent).frame(height: 2).matchedGeometryEffect(id: "page", in: names) } }
                .contentShape(.rect)
        }
        .buttonStyle(PressStyle())
        .accessibilityAddTraits(on ? [.isHeader, .isSelected] : .isHeader)
    }
    private func page(_ edge: Edge) -> AnyTransition { reduceMotion ? .opacity : .move(edge: edge).combined(with: .opacity) }

    @ViewBuilder private var noClips: some View {
        if model.photosAccess == .refused, let settings = URL(string: UIApplication.openSettingsURLString) {
            EmptyState(symbol: .video, title: "Clips are in Photos", message: "Film-Prograph keeps clips in your Photos library, and needs access to show them.", action: "Open Settings") { openURL(settings) }
        } else {
            EmptyState(symbol: .video, title: "No clips yet", message: "Switch the camera to video and film one. It lands here.", action: "Open camera", perform: onCamera)
        }
    }

    private var grid: some View {
        let columns = Array(repeating: GridItem(.flexible(), spacing: 12, alignment: .top), count: GalleryScreen.rollColumns(width: width, large: type.isAccessibilitySize))
        return LazyVGrid(columns: columns, alignment: .leading, spacing: 22) {
            ForEach(model.rolls) { roll in
                if selecting {
                    Button { if !selected.insert(roll.id).inserted { selected.remove(roll.id) } } label: { card(roll) }
                        .buttonStyle(PressStyle(click: .tick))
                } else {
                    NavigationLink(value: GalleryRoute.roll(roll.id)) { card(roll) }.opens(roll.id)
                        .buttonStyle(PressStyle(click: .tick))
                        .settlesIn()
                }
            }
            if !selecting { loadPlate }
        }
    }

    private func card(_ roll: GalleryRoll) -> some View {
        let inCamera = roll.id == model.inCamera, on = selected.contains(roll.id)
        return VStack(alignment: .leading, spacing: 0) {
            if let last = roll.frames.last {
                FrameThumb(negative: last, images: images, corner: 16)
                    .overlay {
                        if inCamera || on {
                            RoundedRectangle(cornerRadius: 16).strokeBorder(Color.accent, lineWidth: 2).allowsHitTesting(false)
                        }
                    }
                    .overlay(alignment: .topLeading) {
                        if inCamera {
                            Text(Self.inCameraBadge(roll)).font(.caption.weight(.semibold))
                                .foregroundStyle(ControlStyle.text).lineLimit(1).minimumScaleFactor(0.7)
                                .padding(.horizontal, 9).padding(.vertical, 4)
                                .keyMetal(in: .capsule)
                                .padding(8)
                        }
                    }
                    .overlay(alignment: .topTrailing) { if selecting { SelectMark(on: on).padding(8) } }
            }
            Text(roll.title).font(.subheadline.weight(.semibold)).foregroundStyle(ControlStyle.text).padding(.top, 8)
            Text(roll.subtitle).galleryLabel().lineLimit(2).padding(.top, 2)
        }
        .contentShape(.rect)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(roll.title)
        .accessibilityValue([inCamera ? "in the camera" : nil, on ? "selected" : nil,
                             "\(roll.subtitle), holds \(roll.bracket) stops, \(ByteCountFormatter.string(fromByteCount: roll.bytes, countStyle: .file))"]
                                .compactMap { $0 }.joined(separator: ", "))
        .accessibilityAddTraits(on ? [.isButton, .isSelected] : .isButton)
    }

    /// Films are loaded at the camera, from its film key: the plate takes you there.
    private var loadPlate: some View {
        Button(action: onCamera) {
            RoundedRectangle(cornerRadius: 16).fill(ControlStyle.plate)
                .aspectRatio(4 / 3, contentMode: .fit)
                .overlay {
                    VStack(spacing: 8) {
                        CameraMark(.plus).foregroundStyle(ControlStyle.muted)
                        Text("Load a new roll").font(.footnote).foregroundStyle(ControlStyle.muted).multilineTextAlignment(.center)
                            .minimumScaleFactor(0.7)
                    }
                    .padding(8)
                }
            .contentShape(.rect)
        }
        .buttonStyle(PressStyle(click: .keyClick))
        .accessibilityHint("Opens the camera, where the film key loads a new roll.")
    }

    private var exportBar: some View {
        let (title, frames) = Self.export(model.rolls, selected: selected), n = frames.count
        return HStack {
            Spacer(minLength: 0)
            CapsuleKey(title: "Export \(n) \(n == 1 ? "photo" : "photos")", lit: n > 0) {
                exporting = ExportModel(darkroom: darkroom, rollTitle: title, frames: frames)
            }
            .disabled(n == 0)
        }
        .padding(4)
        .keyMetal(in: .capsule)
        .frame(maxWidth: 560)
        .padding(.horizontal, 16).padding(.bottom, 8)
        .frame(maxWidth: .infinity)
    }
}

/// "3 selected", in red.
struct SelectedCount: View {
    let n: Int
    var body: some View {
        Text("\(n) selected").font(.footnote.weight(.semibold)).contentTransition(.numericText(value: Double(n))).foregroundStyle(Color.accentText)
            .accessibilityLabel("\(n) selected")
    }
}

/// On a photo while choosing: an empty ring, or a red disc with a dark check once chosen.
struct SelectMark: View {
    let on: Bool
    var body: some View {
        Group {
            if on {
                CameraMark(.check, size: 14).foregroundStyle(Color.onAccent)
                    .frame(width: 22, height: 22).background(Circle().fill(Color.accentFill))
            } else {
                Circle().strokeBorder(.white.opacity(0.8), lineWidth: 1.5).frame(width: 20, height: 20).shadow(color: .black.opacity(0.4), radius: 2)
            }
        }
        .accessibilityHidden(true)
    }
}

/// Select, or a lit Cancel in the same spot while choosing. On the Duo it goes to the side strip as a plain key.
struct SelectKey: View {
    let selecting: Bool, hint: String
    let action: () -> Void
    @Environment(\.sideStrip) private var strip
    @Environment(\.feel) private var feel

    var body: some View {
        if selecting && !strip {
            Button(action: action) { BarGlyph.face(.close) }
                .buttonStyle(BarrelKeyStyle(lit: true, onPress: { feel(.keyClick) }))
                .frame(width: BarGlyph.size, height: BarGlyph.size)
                .accessibilityLabel("Cancel")
        } else {
            // shortcut: the side strip draws every key plain, so Cancel is not lit there; light it once StripKey carries `lit`.
            BarGlyph(symbol: selecting ? .close : .select, label: selecting ? "Cancel" : "Select", hint: selecting ? "" : hint, action: action)
        }
    }
}
