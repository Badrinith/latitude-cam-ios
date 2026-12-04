import AVFoundation
import LatitudeKit
import SwiftUI

/// The settings Latitude shows, in order.
enum SettingsCategory: CaseIterable, Hashable {
    case controls, saved, storage, about

    var title: String {
        switch self {
        case .controls: "Controls"
        case .saved: "Saved with every frame"
        case .storage: "Storage"
        case .about: "About"
        }
    }
    var subtitle: String {
        switch self {
        case .controls: "HOW THE CAMERA FEELS IN YOUR HAND"
        case .saved: "WHAT EACH SHOT KEEPS"
        case .storage: "SPACE ON THIS PHONE"
        case .about: "LATITUDE 2"
        }
    }
    var symbol: String {
        switch self {
        case .controls: "dial.low"
        case .saved: "camera.aperture"
        case .storage: "internaldrive"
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
    @State private var tilt = Preferences.tilt
    @State private var quickPreview = Preferences.quickPreview
    @State private var size = Preferences.size          // shown while there is no capture model to ask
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
        .preferredColorScheme(.dark)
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
            VStack(alignment: .leading, spacing: 0) {
                GalleryBar(backLabel: "Close", back: onClose) { EmptyView() } trailing: { EmptyView() }
                    .padding(.horizontal, 8)
                ScrollView {
                    VStack(alignment: .leading, spacing: 0) {
                        largeTitle("Settings").padding(.horizontal, 8).padding(.bottom, 20)
                        VStack(spacing: 2) {
                            ForEach(SettingsCategory.allCases, id: \.self) { c in
                                categoryRow(c, selected: c == chosen) { chosen = c }
                            }
                        }
                        .padding(6)
                        .glassEffect(.instrument, in: .rect(cornerRadius: 22))
                    }
                    .padding(.horizontal, 20).padding(.top, 10).padding(.bottom, 32)
                }
                .scrollIndicators(.hidden)
            }
            .padding(.leading, insets.leading)
            .frame(width: fold.minX)
            Color.clear.frame(width: fold.width)
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    Text(chosen.title).font(.system(size: 26, weight: .bold)).tracking(-0.52).foregroundStyle(.white)
                    Text(chosen.subtitle).galleryLabel().padding(.top, 6).padding(.bottom, 20)
                    content(chosen)
                }
                .accessibilityElement(children: .contain)
                .id(chosen)
                .transition(.opacity)
                .padding(.leading, 20).padding(.trailing, 24 + insets.trailing)
                .padding(.top, 56 + 16)          // the title lines up with "Settings", under the close key's bar
                .padding(.bottom, 32)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .scrollIndicators(.hidden)
            .animation(.easeOut(duration: reduceMotion ? 0.15 : 0.22), value: chosen)
        }
        .ignoresSafeArea(edges: .horizontal)
    }

    /// Any other iPhone: the categories, each pushing its own page.
    private var stack: some View {
        NavigationStack(path: $path) {
            page(backLabel: "Close", back: onClose) {
                largeTitle("Settings").padding(.bottom, 24)
                VStack(spacing: 0) {
                    ForEach(SettingsCategory.allCases, id: \.self) { c in
                        if c != SettingsCategory.allCases.first { divider }
                        categoryRow(c, selected: false) { path.append(c) }
                    }
                }
                .padding(.horizontal, 6)
                .glassEffect(.instrument, in: .rect(cornerRadius: 22))
            }
            .background(SwipeBack())
            .navigationDestination(for: SettingsCategory.self) { c in
                page(backLabel: "Back", back: { if !path.isEmpty { path.removeLast() } }) {
                    largeTitle(c.title)
                    Text(c.subtitle).galleryLabel().padding(.top, 6).padding(.bottom, 24)
                    content(c)
                }
            }
        }
    }

    private func page<Content: View>(backLabel: String, back: @escaping () -> Void, @ViewBuilder content: () -> Content) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) { content() }
                .frame(maxWidth: 560, alignment: .leading)     // a readable column on a wide screen, as the rolls list keeps
                .padding(.horizontal, 16).padding(.top, 10).padding(.bottom, 40)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .scrollIndicators(.hidden)
        .background(GalleryStyle.background)
        .safeAreaBar(edge: .top) {
            GalleryBar(backLabel: backLabel, back: back) { EmptyView() } trailing: { EmptyView() }
        }
        .toolbar(.hidden, for: .navigationBar)
    }

    private func largeTitle(_ text: String) -> some View {
        Text(text).font(GalleryStyle.title).tracking(-0.68).foregroundStyle(.white).accessibilityAddTraits(.isHeader)
    }

    /// A category: amber when it is the one shown beside it; otherwise a plain row that opens it.
    private func categoryRow(_ c: SettingsCategory, selected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 14) {
                Image(systemName: c.symbol).font(.system(size: 17, weight: .semibold)).frame(width: 26)
                    .foregroundStyle(selected ? SettingsStyle.onAmber : GalleryStyle.labelColour)
                Text(c.title).font(.body.weight(selected ? .semibold : .regular))
                Spacer(minLength: 8)
                Image(systemName: "chevron.right").font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(selected ? SettingsStyle.onAmber.opacity(0.7) : GalleryStyle.quietColour)
            }
            .foregroundStyle(selected ? SettingsStyle.onAmber : .white)
            .padding(.horizontal, 14)
            .frame(minHeight: 54)
            .background { if selected { SettingsStyle.lit(.rect(cornerRadius: 16)) } }
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private var divider: some View { Rectangle().fill(.white.opacity(0.09)).frame(height: 1) }

    // MARK: Categories

    @ViewBuilder private func content(_ c: SettingsCategory) -> some View {
        switch c {
        case .controls: controls
        case .saved: saved
        case .storage: storage
        case .about: about
        }
    }

    private var controls: some View {
        SettingsGroup {
            HStack(spacing: 12) {
                Text("Dial side")
                Spacer(minLength: 8)
                HStack(spacing: 6) {
                    sideKey(.right, "Right")
                    sideKey(.left, "Left")
                }
            }
            .frame(minHeight: 62)
            Toggle("Clicks you can feel", isOn: $clicks)
                .frame(minHeight: 52)
                .onChange(of: clicks) { _, on in Preferences.clicks = on }
            Toggle("Layers move with tilt", isOn: $tilt)
                .frame(minHeight: 52)
                .onChange(of: tilt) { _, on in Preferences.tilt = on }
            Toggle("Show each photo after taking it", isOn: $quickPreview)
                .frame(minHeight: 52)
                .onChange(of: quickPreview) { _, on in Preferences.quickPreview = on }
        }
        .tint(.amberDeep)
    }

    private func sideKey(_ side: Hand, _ name: String) -> some View {
        let on = hand == side
        return Button {
            hand = side
            Preferences.hand = side
        } label: {
            Text(name).font(.system(size: 15, weight: .semibold)).lineLimit(1).fixedSize()
                .foregroundStyle(on ? SettingsStyle.onAmber : .white)
                .padding(.horizontal, 18)
                .frame(minWidth: 72, minHeight: 44)
                .background { if on { SettingsStyle.lit(.capsule) } }
                .contentShape(.capsule)
        }
        .buttonStyle(.plain)
        .glassEffect(.instrument.interactive(), in: .capsule)
        .accessibilityLabel("Dial on the \(name.lowercased())")
        .accessibilityAddTraits(on ? .isSelected : [])
    }

    private var saved: some View {
        // The size the camera keeps: 48 MP only where this iPhone has ProRAW.
        let kept: StillSize = (capture?.size ?? size) == .proRAW48 && abilities.proRAW ? .proRAW48 : .sensor12
        return SettingsGroup {
            sizeRow(.sensor12, "12 MP · untouched sensor data", kept: kept, note: nil)
            sizeRow(.proRAW48, "48 MP · ProRAW", kept: kept, note: abilities.proRAW ? nil : "This iPhone has no ProRAW.")
        }
    }

    private func sizeRow(_ s: StillSize, _ title: String, kept: StillSize, note: String?) -> some View {
        let enabled = note == nil
        return Button {
            size = s
            if let capture { capture.size = s } else { Preferences.size = s }
        } label: {
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 3) {
                    Text(title).foregroundStyle(enabled ? .white : GalleryStyle.quietColour)
                    if let note { Text(note).font(.footnote).foregroundStyle(GalleryStyle.labelColour) }
                }
                Spacer(minLength: 8)
                if kept == s {
                    Image(systemName: "checkmark").font(.system(size: 16, weight: .bold)).foregroundStyle(Color.amber)
                }
            }
            .padding(.vertical, 8)
            .frame(minHeight: 52)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .disabled(!enabled)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(title)
        .accessibilityHint(note ?? "")
        .accessibilityAddTraits(kept == s ? [.isButton, .isSelected] : .isButton)
    }

    private static func bytes(_ n: Int64) -> String { ByteCountFormatter.string(fromByteCount: n, countStyle: .file) }

    private var storage: some View {
        VStack(alignment: .leading, spacing: 20) {
            SettingsGroup {
                HStack {
                    Text("Used by Latitude")
                    Spacer(minLength: 8)
                    Text(gallery.loaded ? Self.bytes(gallery.rolls.reduce(0) { $0 + $1.bytes }).uppercased() : "…").galleryLabel(.white)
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
                    Text(Self.bytes(roll.bytes).uppercased()).galleryLabel(.white)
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
                Text("Delete RAWs").font(.system(size: 14, weight: .semibold)).foregroundStyle(.white)
                    .padding(.horizontal, 14).frame(minHeight: 44)
                    .contentShape(.capsule)
            }
            .buttonStyle(.plain)
            .glassEffect(.instrument.interactive(), in: .capsule)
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
        let info = Bundle.main.infoDictionary
        let version = info?["CFBundleShortVersionString"] as? String ?? "1.0", build = info?["CFBundleVersion"] as? String ?? "1"
        return VStack(alignment: .leading, spacing: 20) {
            SettingsGroup {
                HStack {
                    Text("Latitude 2")
                    Spacer(minLength: 8)
                    Text("VERSION \(version) (\(build))").galleryLabel(.white)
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
                    .foregroundStyle(Color.amber)
                    .frame(minHeight: 52)
                    .contentShape(.rect)
                }
                .buttonStyle(.plain)
            }
        }
    }

    private func accessRow(_ name: String, allowed: Bool) -> some View {
        HStack {
            Text(name)
            Spacer(minLength: 8)
            Text(allowed ? "Allowed" : "Not allowed").fontWeight(allowed ? .regular : .semibold)
                .foregroundStyle(allowed ? GalleryStyle.labelColour : .white)
        }
        .frame(minHeight: 52)
        .accessibilityElement(children: .combine)
    }
}

/// A glass panel of rows with hairlines between them, as the mockup's groups are.
private struct SettingsGroup<Content: View>: View {
    @ViewBuilder var content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Group(subviews: content) { rows in
                ForEach(rows) { row in
                    if row.id != rows.first?.id { Rectangle().fill(.white.opacity(0.09)).frame(height: 1) }
                    row
                }
            }
        }
        .foregroundStyle(.white)
        .padding(.horizontal, 16)
        .glassEffect(.instrument, in: .rect(cornerRadius: 22))
    }
}

/// The amber the camera's keys light with, for the selected item.
enum SettingsStyle {
    static let onAmber = Color(hex: 0x1C1305)

    static func lit<S: Shape>(_ shape: S) -> some View {
        shape.fill(LinearGradient(stops: [.init(color: Color(hex: 0xFFC98A), location: 0), .init(color: .amber, location: 0.4),
                                          .init(color: .amberDeep, location: 1)], startPoint: .top, endPoint: .bottom))
            .shadow(color: Color.amberDeep.opacity(0.35), radius: 9, y: 5)
    }
}
