import AVFoundation
import LatitudeKit
import SwiftUI

/// The settings Latitude shows, in order.
enum SettingsCategory: CaseIterable, Hashable {
    case controls, saved, haptics, storage, about

    /// The iPhone list's plates, as the mockup groups them.
    static let groups: [[SettingsCategory]] = [[.controls, .saved], [.haptics, .storage], [.about]]

    var title: String {
        switch self {
        case .controls: "Controls"
        case .saved: "Saved layers"
        case .haptics: "Haptics and sound"
        case .storage: "Storage"
        case .about: "About"
        }
    }
    var symbol: String {
        switch self {
        case .controls: "camera.aperture"
        case .saved: "square.3.layers.3d"
        case .haptics: "iphone.radiowaves.left.and.right"
        case .storage: "externaldrive"
        case .about: "info.circle"
        }
    }
}

/// Latitude's own settings: on the open Duo the categories left of the fold and the chosen one right of it; elsewhere one list after another.
struct SettingsScreen: View {
    private let gallery: GalleryModel, capture: CaptureModel?, abilities: StillAbilities, onClose: () -> Void
    @Binding private var hand: Hand
    @State private var chosen: SettingsCategory
    @State private var path: [SettingsCategory]
    @State private var fold: CGRect?
    @State private var screen: CGSize = .zero
    @State private var insets = EdgeInsets()
    @State private var clicks = Preferences.clicks
    @State private var quickPreview = Preferences.quickPreview
    @State private var size = Preferences.size          // shown while there is no capture model to ask
    @State private var format = Preferences.format
    @State private var doomed: GalleryRoll?              // the roll whose RAWs the owner is asked about
    @State private var failure: String?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.openURL) private var openURL

    init(gallery: GalleryModel, capture: CaptureModel?, abilities: StillAbilities, hand: Binding<Hand>, onClose: @escaping () -> Void) {
        self.gallery = gallery; self.capture = capture; self.abilities = abilities; self.onClose = onClose
        _hand = hand
        var first = SettingsCategory.controls, pushed: [SettingsCategory] = []
        #if DEBUG
        // LAT2_SETTINGS=storage (debug builds) opens on that category, for screenshots.
        if let name = ProcessInfo.processInfo.environment["LAT2_SETTINGS"],
           let c = SettingsCategory.allCases.first(where: { "\($0)" == name }) { first = c; pushed = [c] }
        #endif
        _chosen = State(initialValue: first)
        _path = State(initialValue: pushed)
    }

    /// Two panes when a fold runs top to bottom, so there is a left and a right of it, or, with no fold reported (the Duo lying flat
    /// reports none), on a screen at least 700 pt wide, split at the middle.
    static func twoPanes(fold: CGRect?, width: CGFloat) -> Bool { fold.map { $0.height > $0.width } ?? (width >= 700) }

    static func deleteTitle(_ roll: String) -> String { "Delete the RAWs of \(roll)?" }
    /// `notInPhotos`: how many of the frames have no copy in Apple Photos; those are gone for good once deleted.
    static func deleteMessage(frames n: Int, notInPhotos k: Int) -> String {
        let leave = "Its \(n) \(n == 1 ? "frame leaves" : "frames leave") Latitude."
        if k == 0 { return leave + " The photos in Apple Photos stay." }
        if k >= n { return leave + (n == 1 ? " It is not in Photos, so it will be gone for good." : " None of them are in Photos, so they will be gone for good.") }
        return leave + " \(k) of them \(k == 1 ? "is" : "are") not in Photos and will be gone for good. The others stay in Apple Photos."
    }

    /// What a category is set to, shown muted at the end of its row.
    static func value(_ c: SettingsCategory, hand: Hand, kept: String, clicks: Bool, bytes: Int64?, version: String) -> String {
        switch c {
        case .controls: hand == .left ? "Dial left" : "Dial right"
        case .saved: kept
        case .haptics: clicks ? "Clicks on" : "Clicks off"
        case .storage: bytes.map(Self.bytes) ?? ""
        case .about: version
        }
    }

    /// What the camera really keeps, after any fallback: "RAW · 12 MP", "RAW + JPEG · 48 MP", "HEIF · 12 MP".
    static func kept(_ format: StillFormat, _ size: StillSize, abilities: StillAbilities) -> String {
        let plan = StillPlan.plan(format, size, abilities: abilities)
        return "\(plan.format.title) · \(plan.full ? abilities.fullMegapixels : min(12, abilities.fullMegapixels)) MP"
    }
    private var chosenSize: StillSize { capture?.size ?? size }
    private var chosenFormat: StillFormat { capture?.format ?? format }
    private var kept: String { Self.kept(chosenFormat, chosenSize, abilities: abilities) }

    private var version: String {
        let info = Bundle.main.infoDictionary
        return "\(info?["CFBundleShortVersionString"] as? String ?? "1.0") (\(info?["CFBundleVersion"] as? String ?? "1"))"
    }

    private func value(_ c: SettingsCategory) -> String {
        Self.value(c, hand: hand, kept: kept, clicks: clicks, bytes: gallery.loaded ? gallery.rolls.reduce(0) { $0 + $1.bytes } : nil,
                   version: version)
    }

    var body: some View {
        Group {
            if Self.twoPanes(fold: fold, width: screen.width) {
                panes(fold ?? CGRect(x: screen.width / 2, y: 0, width: 0, height: screen.height))
            } else { stack }
        }
        .background {
            // Read as CameraScreen does: from a reader over the whole screen.
            GeometryReader { geo in
                Color.clear
                    .onChange(of: Self.fold(geo), initial: true) { _, f in fold = f }
                    .onChange(of: geo.size, initial: true) { _, s in screen = s }
            }
            .ignoresSafeArea()
        }
        .onGeometryChange(for: EdgeInsets.self) { $0.safeAreaInsets } action: { insets = $0 }
        .background(GalleryStyle.background.ignoresSafeArea())
        .tint(.amber)
        .task { await gallery.follow() }
        .alert(failure ?? "", isPresented: Binding(get: { failure != nil }, set: { if !$0 { failure = nil } })) {}
    }

    private static func fold(_ geo: GeometryProxy) -> CGRect? {
        if #available(iOS 27.1, *) { return geo.reservedRegions(kind: .division).first?.frame }
        return nil
    }

    // MARK: Layouts

    /// The open Duo: categories left of the fold, the chosen one right of it. The fold is in full-screen coordinates, so the row ignores
    /// the side insets to share them.
    private func panes(_ fold: CGRect) -> some View {
        HStack(alignment: .top, spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    HStack(alignment: .top) {
                        largeTitle("Settings")
                        Spacer(minLength: 8)
                        BarGlyph(symbol: "xmark", label: "Close", action: onClose)
                    }
                    .padding(.leading, 4).padding(.bottom, 14)
                    VStack(spacing: 0) {
                        ForEach(SettingsCategory.allCases, id: \.self) { c in
                            if c != SettingsCategory.allCases.first { divider }
                            categoryRow(c, value: nil, selected: c == chosen) { chosen = c }
                        }
                    }
                    .plate(.rect(cornerRadius: 22))
                }
                .padding(.leading, 24).padding(.trailing, 20).padding(.top, 10).padding(.bottom, 32)
            }
            .scrollIndicators(.hidden)
            .padding(.leading, insets.leading)
            .frame(width: fold.minX)
            Color.clear.frame(width: fold.width)
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    Text(chosen.title).font(GalleryStyle.pageTitle).tracking(-0.56).foregroundStyle(ControlStyle.text)
                        .accessibilityAddTraits(.isHeader)
                        .padding(.leading, 4).padding(.top, 8).padding(.bottom, 16)
                    content(chosen)
                }
                .accessibilityElement(children: .contain)
                .id(chosen)
                .transition(.opacity)
                .padding(.leading, 24).padding(.trailing, 24 + insets.trailing)
                .padding(.top, 10)
                .padding(.bottom, 32)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .scrollIndicators(.hidden)
            .animation(.easeOut(duration: reduceMotion ? 0.15 : 0.22), value: chosen)
        }
        .ignoresSafeArea(edges: .horizontal)
    }

    /// Any other iPhone: the categories in their plates, each pushing its own page.
    private var stack: some View {
        NavigationStack(path: $path) {
            page {
                HStack(alignment: .top) {
                    largeTitle("Settings")
                    Spacer(minLength: 8)
                    BarGlyph(symbol: "xmark", label: "Close", action: onClose)
                }
                .padding(.leading, 4).padding(.bottom, 20)
                VStack(spacing: 16) {
                    ForEach(SettingsCategory.groups, id: \.self) { group in
                        VStack(spacing: 0) {
                            ForEach(group, id: \.self) { c in
                                if c != group.first { divider }
                                categoryRow(c, value: value(c), selected: false) { path.append(c) }
                            }
                        }
                        .plate(.rect(cornerRadius: 22))
                    }
                }
            }
            .background(SwipeBack())
            .navigationDestination(for: SettingsCategory.self) { c in
                page {
                    content(c)
                }
                .safeAreaBar(edge: .top) {
                    PageHeader(title: c.title, caption: value(c).uppercased(), backLabel: "Settings", back: { if !path.isEmpty { path.removeLast() } }) {
                        EmptyView()
                    }
                }
            }
        }
    }

    private func page<Content: View>(@ViewBuilder content: () -> Content) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) { content() }
                .frame(maxWidth: 560, alignment: .leading)     // a readable column on a wide screen, as the rolls list keeps
                .padding(.horizontal, 16).padding(.top, 10).padding(.bottom, 40)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .scrollIndicators(.hidden)
        .background(GalleryStyle.background)
        .toolbar(.hidden, for: .navigationBar)
    }

    private func largeTitle(_ text: String) -> some View {
        Text(text).font(GalleryStyle.title).tracking(-0.68).foregroundStyle(ControlStyle.text).accessibilityAddTraits(.isHeader)
    }

    /// A category: its glyph, its name, what it is set to and a chevron; on the open Duo the one shown beside it is marked
    /// with a raised plate and an amber edge. At AX3 and above the value moves under the name.
    private func categoryRow(_ c: SettingsCategory, value: String?, selected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(alignment: .firstTextBaseline, spacing: 12) {
                Image(systemName: c.symbol).font(.system(size: 17)).frame(width: 26).foregroundStyle(ControlStyle.text)
                RowStack {
                    Text(c.title).foregroundStyle(ControlStyle.text)
                    Spacer(minLength: 8)
                    if let value { Text(value).font(.subheadline).foregroundStyle(ControlStyle.muted) }
                }
                Image(systemName: "chevron.right").font(.system(size: 13, weight: .semibold)).foregroundStyle(ControlStyle.muted)
            }
            .padding(.horizontal, 14)
            .frame(minHeight: 56)
            .background {
                if selected {
                    ControlStyle.plateRaised.overlay(alignment: .leading) { Color.amberText.frame(width: 3) }
                }
            }
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private var divider: some View { Rectangle().fill(ControlStyle.hairline).frame(height: 1) }

    // MARK: Categories

    @ViewBuilder private func content(_ c: SettingsCategory) -> some View {
        switch c {
        case .controls: controls
        case .saved: saved
        case .haptics: haptics
        case .storage: storage
        case .about: about
        }
    }

    private var controls: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("DIAL SIDE").galleryLabel().padding(.horizontal, 6).padding(.bottom, 8)
            Segmented(options: [Hand.left, .right], selected: hand, title: { $0 == .left ? "Left" : "Right" }) {
                hand = $0
                Preferences.hand = $0
            }
            .padding(.bottom, 16)
            SettingsGroup {
                Toggle("Show each photo after taking it", isOn: $quickPreview)
                    .frame(minHeight: 52)
                    .onChange(of: quickPreview) { _, on in Preferences.quickPreview = on }
            }
        }
    }

    private var haptics: some View {
        SettingsGroup {
            Toggle("Clicks you can feel", isOn: $clicks)
                .frame(minHeight: 52)
                .onChange(of: clicks) { _, on in Preferences.clicks = on }
        }
    }

    /// The resolution and the files each shot keeps. What this camera cannot keep falls back, and the footnote says so.
    private var saved: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("RESOLUTION").galleryLabel().padding(.horizontal, 6).padding(.bottom, 8)
            SettingsGroup {
                choiceRow("12 MP", detail: nil, on: chosenSize == .twelve) { setSize(.twelve) }
                choiceRow("Full resolution", detail: "\(abilities.fullMegapixels) MP", on: chosenSize == .full) { setSize(.full) }
            }
            .padding(.bottom, 16)
            Text("FORMAT").galleryLabel().padding(.horizontal, 6).padding(.bottom, 8)
            SettingsGroup {
                ForEach(StillFormat.allCases, id: \.self) { f in
                    choiceRow(f.title, detail: Self.detail(f), on: chosenFormat == f) { setFormat(f) }
                }
            }
            if let note = StillPlan.note(chosenFormat, chosenSize, abilities: abilities) {
                Text(note).font(.footnote).foregroundStyle(GalleryStyle.labelColour).padding(.horizontal, 6).padding(.top, 8)
            }
        }
    }

    private static func detail(_ f: StillFormat) -> String {
        switch f {
        case .heif: "Processed by Apple, small files"
        case .jpeg: "Processed by Apple, opens anywhere"
        case .raw: "Untouched sensor data (DNG)"
        case .rawJPEG: "Both files for each shot"
        }
    }

    private func setSize(_ s: StillSize) { size = s; if let capture { capture.size = s } else { Preferences.size = s } }
    private func setFormat(_ f: StillFormat) { format = f; if let capture { capture.format = f } else { Preferences.format = f } }

    /// A choice with a check when chosen. At AX3 and above the detail moves under the title.
    private func choiceRow(_ title: String, detail: String?, on: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 12) {
                RowStack {
                    Text(title).foregroundStyle(ControlStyle.text)
                    Spacer(minLength: 8)
                    if let detail { Text(detail).font(.subheadline).foregroundStyle(ControlStyle.muted) }
                }
                Image(systemName: "checkmark").font(.system(size: 16, weight: .bold)).foregroundStyle(Color.amberText).opacity(on ? 1 : 0)
            }
            .padding(.vertical, 8)
            .frame(minHeight: 52)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(title)
        .accessibilityValue(detail ?? "")
        .accessibilityAddTraits(on ? [.isButton, .isSelected] : .isButton)
    }

    private static func bytes(_ n: Int64) -> String { ByteCountFormatter.string(fromByteCount: n, countStyle: .file) }

    private var storage: some View {
        VStack(alignment: .leading, spacing: 20) {
            SettingsGroup {
                RowStack {
                    Text("Used by Latitude")
                    Spacer(minLength: 8)
                    Text(gallery.loaded ? Self.bytes(gallery.rolls.reduce(0) { $0 + $1.bytes }) : "…").font(.subheadline).foregroundStyle(ControlStyle.muted)
                }
                .frame(minHeight: 52)
                .accessibilityElement(children: .combine)
            }
            if gallery.loaded {
                SettingsGroup {
                    if gallery.rolls.isEmpty {
                        Text("No rolls yet.").foregroundStyle(GalleryStyle.labelColour).frame(minHeight: 52)
                    }
                    ForEach(gallery.rolls) { roll in rollRow(roll) }
                }
            }
        }
    }

    private func rollRow(_ roll: GalleryRoll) -> some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 5) {
                HStack(alignment: .firstTextBaseline, spacing: 10) {
                    Text(roll.title).font(.body.weight(.semibold))
                    Text(Self.bytes(roll.bytes).uppercased()).galleryLabel(ControlStyle.text)
                }
                // The film is left out: the frames and the date are what tell rolls apart here.
                Text("\(roll.frames.count) \(roll.frames.count == 1 ? "FRAME" : "FRAMES") · \(roll.dateText)")
                    .galleryLabel().lineLimit(1).minimumScaleFactor(0.75)
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(roll.title)
            .accessibilityValue("\(roll.subtitle.lowercased()), \(Self.bytes(roll.bytes))")
            Spacer(minLength: 8)
            Button { doomed = roll } label: {
                Text("Delete RAWs").font(.system(size: 14, weight: .semibold)).foregroundStyle(ControlStyle.text)
                    .padding(.horizontal, 14).frame(minHeight: 44)
                    .contentShape(.capsule)
            }
            .buttonStyle(.plain)
            .background(Capsule().fill(ControlStyle.plateRaised))
            .accessibilityLabel("Delete the RAWs of \(roll.title)")
            // On the key, so its popover points at the roll it asks about.
            .confirmationDialog(Self.deleteTitle(roll.title),
                                isPresented: Binding(get: { doomed?.id == roll.id }, set: { if !$0 { doomed = nil } }),
                                titleVisibility: .visible) {
                Button("Delete RAWs", role: .destructive) { delete(roll) }
            } message: {
                Text(Self.deleteMessage(frames: roll.frames.count, notInPhotos: roll.frames.filter { !gallery.inPhotos($0) }.count))
            }
        }
        .padding(.vertical, 10)
    }

    private func delete(_ roll: GalleryRoll) {
        Task {
            do { try await gallery.deleteRAWs(roll.frames.map(\.id)) } catch { failure = "The RAWs could not be deleted." }
        }
    }

    private var about: some View {
        let _ = scenePhase   // read so the two accesses are asked again on return from iPhone Settings
        let camera = AVCaptureDevice.authorizationStatus(for: .video) == .authorized
        let photos = gallery.photosAccess == .full || gallery.photosAccess == .limited
        return VStack(alignment: .leading, spacing: 20) {
            SettingsGroup {
                RowStack {
                    Text("Latitude 2")
                    Spacer(minLength: 8)
                    Text(version).font(.subheadline).foregroundStyle(ControlStyle.muted)
                }
                .frame(minHeight: 52)
                .accessibilityElement(children: .combine)
            }
            SettingsGroup {
                accessRow("Camera", allowed: camera)
                accessRow("Photos", allowed: photos)
                Button {
                    if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) }
                } label: {
                    HStack {
                        Text("Open iPhone Settings").font(.body.weight(.semibold))
                        Spacer(minLength: 8)
                        Image(systemName: "arrow.up.right").font(.system(size: 14, weight: .semibold))
                    }
                    .foregroundStyle(Color.amberText)
                    .frame(minHeight: 52)
                    .contentShape(.rect)
                }
                .buttonStyle(.plain)
            }
        }
    }

    private func accessRow(_ name: String, allowed: Bool) -> some View {
        RowStack {
            Text(name)
            Spacer(minLength: 8)
            Text(allowed ? "Allowed" : "Not allowed").fontWeight(allowed ? .regular : .semibold)
                .foregroundStyle(allowed ? GalleryStyle.labelColour : ControlStyle.text)
        }
        .frame(minHeight: 52)
        .accessibilityElement(children: .combine)
    }
}

/// A plate of rows with hairlines between them, as the mockup's groups are.
private struct SettingsGroup<Content: View>: View {
    @ViewBuilder var content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Group(subviews: content) { rows in
                ForEach(rows) { row in
                    if row.id != rows.first?.id { Rectangle().fill(ControlStyle.hairline).frame(height: 1) }
                    row
                }
            }
        }
        .foregroundStyle(ControlStyle.text)
        .padding(.horizontal, 16)
        .plate(.rect(cornerRadius: 22))
    }
}

/// The amber the camera's keys light with, for the selected item.
enum SettingsStyle {
    static let onAmber = Color.onAmber

    static func lit<S: Shape>(_ shape: S) -> some View {
        shape.fill(LinearGradient(stops: [.init(color: Color(hex: 0xFFC98A), location: 0), .init(color: .amber, location: 0.4),
                                          .init(color: .amberDeep, location: 1)], startPoint: .top, endPoint: .bottom))
            .shadow(color: Color.amberDeep.opacity(0.35), radius: 9, y: 5)
    }
}
