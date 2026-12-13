import AVFoundation
import LatitudeKit
import StoreKit
import SwiftUI

/// The settings Latitude shows, in order.
enum SettingsCategory: CaseIterable, Hashable {
    case controls, frontScreen, display, haptics, storage, support, privacy, moreApps, about

    /// The list's plates, each under its header (`headers`, by index).
    static let groups: [[SettingsCategory]] = [[.controls, .frontScreen, .display], [.haptics, .storage], [.support, .privacy, .moreApps], [.about]]
    static let headers: [String?] = ["CAMERA", "THIS PHONE", "HELP", nil]

    /// The plates as shown: the front screen only on a foldable; More apps, Privacy and Support once AppInfo has something for them.
    static func shown(hinged: Bool, apps: Bool = !AppInfo.otherApps.isEmpty,
                      privacy: Bool = !AppInfo.privacy.isEmpty || AppInfo.privacyURL != nil,
                      support: Bool = !AppInfo.support.isEmpty || AppInfo.supportURL != nil || AppInfo.supportEmail != nil)
        -> [(header: String?, items: [SettingsCategory])] {
        zip(headers, groups).map { header, group in
            (header, group.filter {
                switch $0 {
                case .frontScreen: hinged
                case .moreApps: apps
                case .privacy: privacy
                case .support: support
                default: true
                }
            })
        }
        .filter { !$0.items.isEmpty }
    }

    var title: String {
        switch self {
        case .controls: "Controls"
        case .frontScreen: "Front screen"
        case .display: "Display and HDR"
        case .haptics: "Haptics and sound"
        case .storage: "Storage"
        case .support: "Support"
        case .privacy: "Privacy"
        case .moreApps: "More apps"
        case .about: "About"
        }
    }
    var symbol: String {
        switch self {
        case .controls: "camera.aperture"
        case .frontScreen: "rectangle.portrait.on.rectangle.portrait"
        case .display: "sun.max"
        case .haptics: "iphone.radiowaves.left.and.right"
        case .storage: "externaldrive"
        case .support: "questionmark.circle"
        case .privacy: "hand.raised"
        case .moreApps: "square.grid.2x2"
        case .about: "info.circle"
        }
    }
}

/// Latitude's own settings, full screen. One pane (a phone, the folded Duo): the list, each category pushing its page.
/// Two panes (the open Duo): the list left of the fold, the chosen category's page right of it.
struct SettingsScreen: View {
    private let gallery: GalleryModel, capture: CaptureModel?, abilities: StillAbilities, onClose: () -> Void
    @Binding private var hand: Hand
    @State private var path: [SettingsCategory]
    @State private var chosen: SettingsCategory          // the page shown beside the list in two panes
    @State private var twoPanes = false
    @State private var hinged = false                    // a foldable: the front-screen page is shown
    @State private var clicks = Preferences.clicks
    @State private var quickPreview = Preferences.quickPreview
    @State private var frontScreen = Preferences.frontScreen
    @State private var hdrOnScreen = Preferences.hdrOnScreen
    @State private var size = Preferences.size          // shown while there is no capture model to ask
    @State private var format = Preferences.format
    @State private var keepDepth = Preferences.keepDepth
    @State private var design = Preferences.design
    @State private var autoWind = Preferences.autoWind
    @State private var doomed: GalleryRoll?              // the roll whose RAWs the owner is asked about
    @State private var failure: String?
    @State private var colourRows: [ColourRow] = []
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.openURL) private var openURL
    @Environment(\.requestReview) private var requestReview

    init(gallery: GalleryModel, capture: CaptureModel?, abilities: StillAbilities, hand: Binding<Hand>, onClose: @escaping () -> Void) {
        self.gallery = gallery; self.capture = capture; self.abilities = abilities; self.onClose = onClose
        _hand = hand
        var pushed: [SettingsCategory] = []
        #if DEBUG
        // LAT2_SETTINGS=storage (debug builds) opens on that category, for screenshots.
        if let name = ProcessInfo.processInfo.environment["LAT2_SETTINGS"],
           let c = SettingsCategory.allCases.first(where: { "\($0)" == name }) { pushed = [c] }
        #endif
        _path = State(initialValue: pushed)
        _chosen = State(initialValue: pushed.first ?? .controls)
    }

    struct ColourRow: Equatable, Identifiable {
        let id: String, label: String, figure: String, spoken: String
    }
    static let colourAccuracy = "Colour accuracy"
    static let uncalibrated = "This iPhone is not calibrated yet"

    /// "6.86 mm" from "iPhone Duo back camera 6.86mm f/1.78"; the whole name when it holds no focal length.
    static func lensShortName(_ lens: String) -> String {
        guard let m = lens.firstMatch(of: /(\d+(?:\.\d+)?)\s?mm/) else { return lens }
        return "\(m.1) mm"
    }

    /// One row per profile for `model`; nothing when none matches (the page then says the phone is not calibrated).
    static func colourRows(_ profiles: [CameraProfile], model: String?, locale: Locale = .current) -> [ColourRow] {
        guard let model else { return [] }
        return profiles.filter { $0.model == model }.map {
            ColourRow(id: "\($0.lens)|\($0.kind.rawValue)", label: lensShortName($0.lens),
                      figure: NegativeSheet.figure($0, locale: locale),
                      spoken: "\(lensShortName($0.lens)), \(NegativeSheet.figure($0, locale: locale, delta: "Delta E"))")
        }
    }

    static func deleteTitle(_ roll: String) -> String { "Delete the RAWs of \(roll)?" }
    /// `notInPhotos`: how many of the frames have no copy in Apple Photos; those are gone for good once deleted.
    /// `importedNotInPhotos`: how many of those were imported from Photos; their originals stay there, so they are not lost.
    static func deleteMessage(frames n: Int, notInPhotos k: Int, importedNotInPhotos m: Int = 0) -> String {
        guard m > 0 else { return deleteMessage(frames: n, notInPhotos: k) }
        // Every frame not in Photos is an import: nothing is lost, so no "Apple Photos stay" line beside the originals one.
        if k == m { return n == 1 ? "It leaves Film-Prograph. " + originalStays : "Its \(n) frames leave Film-Prograph. The originals stay in your Photos library." }
        return deleteMessage(frames: n, notInPhotos: k - m) + " " + originalStays
    }
    static let originalStays = "The original stays in your Photos library."
    private static func deleteMessage(frames n: Int, notInPhotos k: Int) -> String {
        let leave = "Its \(n) \(n == 1 ? "frame leaves" : "frames leave") Film-Prograph."
        if k == 0 { return leave + " The photos in Apple Photos stay." }
        if k >= n { return leave + (n == 1 ? " It is not in Photos, so it will be gone for good." : " None of them are in Photos, so they will be gone for good.") }
        return leave + " \(k) of them \(k == 1 ? "is" : "are") not in Photos and will be gone for good. The others stay in Apple Photos."
    }

    /// What a category is set to, shown muted at the end of its row.
    static func value(_ c: SettingsCategory, kept: String, clicks: Bool, bytes: Int64?, version: String, frontScreen: Bool = false, hdrOnScreen: Bool = true) -> String {
        switch c {
        case .controls: kept      // what each shot keeps; the dial side is on the page
        case .frontScreen: frontScreen ? "On" : "Off"
        case .display: hdrOnScreen ? "HDR on" : "HDR off"
        case .haptics: clicks ? "Clicks on" : "Clicks off"
        case .storage: bytes.map(Self.bytes) ?? ""
        case .support, .privacy, .moreApps: ""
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

    static let depthTitle = "Depth"
    /// Why Settings → Depth is greyed out; nil where it can be used.
    static func depthReason(_ format: StillFormat, _ size: StillSize, abilities: StillAbilities) -> String? {
        if !abilities.depthCamera { return "This iPhone has no depth camera." }
        if format == .raw || format == .rawJPEG { return "Depth is saved with HEIF and JPEG shots only." }
        return size == .full ? "Depth is saved with 12 MP shots only." : nil      // StillPlan keeps no depth at full size
    }
    private var kept: String { Self.kept(chosenFormat, chosenSize, abilities: abilities) }

    private func value(_ c: SettingsCategory) -> String {
        Self.value(c, kept: kept, clicks: clicks, bytes: gallery.loaded ? gallery.rolls.reduce(0) { $0 + $1.bytes } : nil,
                   version: AppInfo.version, frontScreen: frontScreen, hdrOnScreen: hdrOnScreen)
    }

    /// A new mail to support, with the app's version and the phone's model under the space for the message.
    static func supportMail(to address: String, version: String, device: String) -> URL? {
        var mail = URLComponents()
        mail.scheme = "mailto"
        mail.path = address
        mail.queryItems = [URLQueryItem(name: "subject", value: "\(AppInfo.name) support"),
                           URLQueryItem(name: "body", value: "\n\n\n\(AppInfo.name) \(version) · \(device)")]
        return mail.url
    }

    /// The model identifier ("iPhone18,3") and iOS version.
    private static var device: String {
        var info = utsname()
        uname(&info)
        var model = withUnsafeBytes(of: info.machine) { String(decoding: $0.prefix { $0 != 0 }, as: UTF8.self) }
        if let simulated = ProcessInfo.processInfo.environment["SIMULATOR_MODEL_IDENTIFIER"] { model = simulated }
        return "\(model), iOS \(UIDevice.current.systemVersion)"
    }

    var body: some View {
        Group { if twoPanes { split } else { stack } }
            .background {
                GeometryReader { geo in
                    Color.clear.onChange(of: Panes.twoPanes(fold: Panes.fold(geo), width: geo.size.width), initial: true) { _, two in twoPanes = two }
                }
                .ignoresSafeArea()
            }
            .background(GalleryStyle.background.ignoresSafeArea())
            .modifier(HingeReader(hinged: $hinged))
            .tint(.amber)
            .task { await gallery.follow() }
            .alert(failure ?? "", isPresented: Binding(get: { failure != nil }, set: { if !$0 { failure = nil } })) {}
            .sideStripHost()
    }

    // MARK: Layout

    /// One pane: the list, each category pushing its page.
    private var stack: some View {
        NavigationStack(path: $path) {
            list(two: false)
                .background(SwipeBack())
                .navigationDestination(for: SettingsCategory.self) { c in
                    page { content(c) }
                        .safeAreaBar(edge: .top) {
                            PageHeader(title: c.title, caption: value(c).uppercased(), backLabel: "Settings", back: { if !path.isEmpty { path.removeLast() } }) {
                                EmptyView()
                            }
                        }
                }
        }
    }

    /// Two panes: the list left of the fold (left of the middle when the Duo lies flat and reports none), the chosen page right of it.
    /// The right pane keeps clear of the status strip down the right edge, where the close key goes.
    private var split: some View {
        GeometryReader { outer in
            let e = outer.safeAreaInsets
            GeometryReader { geo in
                let w = geo.size.width, fold = Panes.fold(geo)
                let leftEnd = fold?.minX ?? w / 2, rightStart = fold?.maxX ?? w / 2
                HStack(spacing: 0) {
                    list(two: true)
                        .safeAreaPadding(EdgeInsets(top: e.top, leading: e.leading, bottom: e.bottom, trailing: 0))
                        .frame(width: leftEnd)
                    // No fold reported: a hairline between the panes; a fold is its own gap.
                    Rectangle().fill(fold == nil ? ControlStyle.hairline : .clear).frame(width: max(1, rightStart - leftEnd))
                    detail(chosen)
                        .safeAreaPadding(EdgeInsets(top: e.top, leading: 0, bottom: e.bottom, trailing: max(e.trailing, Self.strip(geo))))
                        .frame(maxWidth: .infinity)
                }
            }
            .ignoresSafeArea()
        }
    }

    /// The width of the status strip's cut-out at the screen's top right (the open Duo's), 0 without one.
    private static func strip(_ geo: GeometryProxy) -> CGFloat {
        guard #available(iOS 27.1, *) else { return 0 }
        return geo.reservedRegions(kind: .occlusion).map(\.frame).first { $0.width >= 60 && $0.height > $0.width && $0.maxX >= geo.size.width - 1 && $0.minY <= 1 }?.width ?? 0
    }

    private func list(two: Bool) -> some View {
        page {
            // The top rail: title over caption; Close is a 52 pt key here on a phone and goes to the Duo's side strip by itself.
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 4) {
                    largeTitle("Settings")
                    Text("\(AppInfo.name) \(AppInfo.version)".uppercased()).galleryLabel()
                }
                .accessibilityElement(children: .combine)
                .accessibilityAddTraits(.isHeader)
                Spacer(minLength: 8)
                BarGlyph(symbol: "xmark", label: "Close", action: onClose)
            }
            .padding(.leading, 8).padding(.top, 18).padding(.bottom, 20)
            VStack(alignment: .leading, spacing: 20) {
                ForEach(SettingsCategory.shown(hinged: hinged), id: \.items) { group in
                    VStack(alignment: .leading, spacing: 0) {
                        if let header = group.header { sectionLabel(header) }
                        VStack(spacing: 0) {
                            ForEach(group.items, id: \.self) { c in
                                if c != group.items.first { divider }
                                categoryRow(c, value: value(c), selected: two && chosen == c, chevron: !two,
                                            first: c == group.items.first, last: c == group.items.last) {
                                    if two { chosen = c } else { path.append(c) }
                                }
                            }
                        }
                        .clipShape(.rect(cornerRadius: 22))
                        .plate(.rect(cornerRadius: 22))
                    }
                }
            }
        }
    }

    /// The chosen category's page in the right pane: its title, no back key.
    private func detail(_ c: SettingsCategory) -> some View {
        page {
            VStack(alignment: .leading, spacing: 4) {
                Text(c.title).font(GalleryStyle.pageTitle).tracking(-0.56).foregroundStyle(ControlStyle.text)
                if !value(c).isEmpty { Text(value(c).uppercased()).galleryLabel() }
            }
            .accessibilityElement(children: .combine)
            .accessibilityAddTraits(.isHeader)
            .padding(.leading, 8).padding(.top, 18).padding(.bottom, 20)
            content(c)
        }
        .id(c)     // a new category starts at its top
    }

    private func page<Content: View>(@ViewBuilder content: () -> Content) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) { content() }
                .frame(maxWidth: 560, alignment: .leading)     // a readable column on a wide screen, as the rolls list keeps
                .padding(.horizontal, 16).padding(.top, 10).padding(.bottom, 40)
                .frame(maxWidth: .infinity)              // centred: on the open Duo upright a left-hung column leaves a lopsided gap
        }
        .scrollIndicators(.hidden)
        .background(GalleryStyle.background)
        .toolbar(.hidden, for: .navigationBar)
    }

    private func largeTitle(_ text: String) -> some View {
        Text(text).font(GalleryStyle.title).tracking(-0.68).foregroundStyle(ControlStyle.text).accessibilityAddTraits(.isHeader)
    }

    /// A group's small capitals, over its plate.
    private func sectionLabel(_ text: String) -> some View {
        Text(text).galleryLabel().padding(.horizontal, 16).padding(.bottom, 8).accessibilityAddTraits(.isHeader)
    }

    /// A sentence under a plate.
    private func note(_ text: String) -> some View {
        Text(text).font(.footnote).foregroundStyle(GalleryStyle.labelColour).padding(.horizontal, 6).padding(.top, 8)
    }

    /// A category: its glyph, its name, what it is set to (Mono) and a chevron. In two panes the one shown beside it is the app's
    /// selected plate (raised, amber edge) with an amber glyph. At AX3 and above the value moves under the name.
    private func categoryRow(_ c: SettingsCategory, value: String?, selected: Bool, chevron: Bool = true, first: Bool = true, last: Bool = true,
                             action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 14) {
                Image(systemName: c.symbol).font(.system(size: 18)).frame(width: 22).foregroundStyle(selected ? Color.amber : ControlStyle.muted)
                RowStack {
                    Text(c.title).foregroundStyle(ControlStyle.text)
                    Spacer(minLength: 8)
                    if let value, !value.isEmpty { Text(value).font(Self.mono).foregroundStyle(ControlStyle.muted) }
                }
                if chevron {
                    Image(systemName: "chevron.right").font(.system(size: 13, weight: .semibold)).foregroundStyle(ControlStyle.muted)
                }
            }
            .padding(.horizontal, 16)
            .frame(minHeight: 52)
            // The plate's 22 pt corners where the row meets the plate's edge, 8 pt inside it.
            .selectedPlate(selected, in: UnevenRoundedRectangle(topLeadingRadius: first ? 22 : 8, bottomLeadingRadius: last ? 22 : 8,
                                                                bottomTrailingRadius: last ? 22 : 8, topTrailingRadius: first ? 22 : 8),
                           check: false)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    /// A row's value: 13 pt Mono, scaling with Dynamic Type.
    private static let mono = Font.system(.footnote, design: .monospaced)

    /// A row that does something or opens somewhere: amber text and a glyph at the end.
    private func actionRow(_ title: String, symbol: String, hint: String = "", action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 12) {
                Text(title).font(.body.weight(.semibold))
                Spacer(minLength: 8)
                Image(systemName: symbol).font(.system(size: 15, weight: .semibold))
            }
            .foregroundStyle(Color.amberText)
            .padding(.vertical, 8)
            .frame(minHeight: 52)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityHint(hint)
    }

    private var divider: some View { Rectangle().fill(ControlStyle.hairline).frame(height: 1) }

    // MARK: Categories

    @ViewBuilder private func content(_ c: SettingsCategory) -> some View {
        switch c {
        case .controls: controls
        case .frontScreen: front
        case .display: display
        case .haptics: haptics
        case .storage: storage
        case .support: support
        case .privacy: privacy
        case .moreApps: moreApps
        case .about: about
        }
    }

    private var controls: some View {
        VStack(alignment: .leading, spacing: 0) {
            if Self.showsDesignPicker(offered: CameraDesign.offered) {
                sectionLabel("CAMERA DESIGN")
                SettingsGroup {
                    ForEach(CameraDesign.offered, id: \.self) { d in
                        choiceRow(d.title, detail: d.line, on: design == d, design: d) { design = d; Preferences.design = d }
                    }
                }
                .padding(.bottom, 22)
            }
            if Self.showsAutoWind(chosen: design) {
                SettingsGroup {
                    Toggle("Wind on automatically", isOn: $autoWind)
                        .frame(minHeight: 52)
                        .onChange(of: autoWind) { _, on in Preferences.autoWind = on }
                }
                note("Loaded's wind lever: on, each shot winds the film on by itself.")
                    .padding(.bottom, 22)
            }
            sectionLabel("DIAL SIDE")
            Segmented(options: [Hand.left, .right], selected: hand, title: { $0 == .left ? "Left" : "Right" }) {
                hand = $0
                Preferences.hand = $0
            }
            .padding(.bottom, 22)
            SettingsGroup {
                Toggle("Show each photo after taking it", isOn: $quickPreview)
                    .frame(minHeight: 52)
                    .onChange(of: quickPreview) { _, on in Preferences.quickPreview = on }
            }
            .padding(.bottom, 22)
            saved
        }
    }

    private var front: some View {
        VStack(alignment: .leading, spacing: 0) {
            SettingsGroup {
                Toggle("Viewfinder on the front screen", isOn: $frontScreen)
                    .padding(.vertical, 6)
                    .frame(minHeight: 52)
                    .onChange(of: frontScreen) { _, on in Preferences.frontScreen = on }
            }
            note("While the phone is open and the camera is running, the outside screen shows the viewfinder, so the people you photograph can see the picture.")
        }
    }

    private var display: some View { DisplayPage(on: $hdrOnScreen) }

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
            sectionLabel("RESOLUTION")
            SettingsGroup {
                choiceRow("12 MP", detail: nil, on: chosenSize == .twelve) { setSize(.twelve) }
                choiceRow("Full resolution", detail: "\(abilities.fullMegapixels) MP", on: chosenSize == .full) { setSize(.full) }
            }
            .padding(.bottom, 22)
            sectionLabel("FORMAT")
            SettingsGroup {
                ForEach(StillFormat.allCases, id: \.self) { f in
                    choiceRow(f.title, detail: Self.detail(f), on: chosenFormat == f) { setFormat(f) }
                }
            }
            if let note = StillPlan.note(chosenFormat, chosenSize, abilities: abilities) { self.note(note) }
            depthSwitch.padding(.top, 22)
        }
    }

    /// Beside the format: a greyed-out switch shows off and says why.
    @ViewBuilder private var depthSwitch: some View {
        let reason = Self.depthReason(chosenFormat, chosenSize, abilities: abilities)
        SettingsGroup {
            Toggle(Self.depthTitle, isOn: Binding(get: { (capture?.keepDepth ?? keepDepth) && reason == nil }, set: { setKeepDepth($0) }))
                .frame(minHeight: 52)
                .disabled(reason != nil)
                .accessibilityHint(reason ?? "Keeps the camera's depth beside HEIF and JPEG shots on the 1× lens.")
        }
        if let reason { note(reason) }
    }

    /// The design choice is worth a section only once there is something to choose between.
    static func showsDesignPicker(offered: [CameraDesign]) -> Bool { offered.count > 1 }
    /// "Wind on automatically" sets Loaded's lever, so it shows only while Loaded is chosen.
    static func showsAutoWind(chosen: CameraDesign) -> Bool { chosen == .loaded }

    private static func detail(_ f: StillFormat) -> String {
        switch f {
        // Short tags, as the board's Mono values are; the plate's footnote says what falls back.
        case .heif: "Small files"
        case .jpeg: "Opens anywhere"
        case .raw: "DNG"
        case .rawJPEG: "DNG + JPEG"
        }
    }

    private func setSize(_ s: StillSize) { size = s; if let capture { capture.size = s } else { Preferences.size = s } }
    private func setFormat(_ f: StillFormat) { format = f; if let capture { capture.format = f } else { Preferences.format = f } }
    private func setKeepDepth(_ on: Bool) { keepDepth = on; if let capture { capture.keepDepth = on } else { Preferences.keepDepth = on } }

    /// A choice with a check when chosen. At AX3 and above the detail moves under the title.
    private func choiceRow(_ title: String, detail: String?, on: Bool, design: CameraDesign? = nil, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 12) {
                if let design { DesignThumbnail(design: design) }
                RowStack {
                    Text(title).foregroundStyle(ControlStyle.text)
                    Spacer(minLength: 8)
                    if let detail { Text(detail).font(Self.mono).foregroundStyle(ControlStyle.muted) }
                }
                Image(systemName: "checkmark").font(.system(size: 17, weight: .semibold)).frame(width: 22).foregroundStyle(Color.amber).opacity(on ? 1 : 0)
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
        VStack(alignment: .leading, spacing: 22) {
            SettingsGroup {
                RowStack {
                    Text("Used by Film-Prograph")
                    Spacer(minLength: 8)
                    Text(gallery.loaded ? Self.bytes(gallery.rolls.reduce(0) { $0 + $1.bytes }) : "…").font(Self.mono).foregroundStyle(ControlStyle.muted)
                }
                .frame(minHeight: 52)
                .accessibilityElement(children: .combine)
            }
            if gallery.loaded {
                VStack(alignment: .leading, spacing: 0) {
                    sectionLabel("ROLLS")
                    SettingsGroup {
                        if gallery.rolls.isEmpty {
                            Text("No rolls yet.").foregroundStyle(GalleryStyle.labelColour).frame(minHeight: 52)
                        }
                        ForEach(gallery.rolls) { roll in rollRow(roll) }
                    }
                }
            }
        }
    }

    private func rollRow(_ roll: GalleryRoll) -> some View {
        RowStack {     // at AX3 the key goes under the roll, so its lines are not cut short
            VStack(alignment: .leading, spacing: 5) {
                HStack(alignment: .firstTextBaseline, spacing: 10) {
                    Text(roll.title).font(.body.weight(.semibold))
                    Text(Self.bytes(roll.bytes).uppercased()).galleryLabel(ControlStyle.text)
                }
                // The film is left out: the frames and the date are what tell rolls apart here.
                Text("\(roll.frames.count) \(roll.frames.count == 1 ? "FRAME" : "FRAMES") · \(roll.dateText)")
                    .galleryLabel()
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
                Text(Self.deleteMessage(frames: roll.frames.count, notInPhotos: roll.frames.filter { !gallery.inPhotos($0) }.count,
                                           importedNotInPhotos: roll.frames.filter { $0.imported != nil && !gallery.inPhotos($0) }.count))
            }
        }
        .padding(.vertical, 10)
    }

    private func delete(_ roll: GalleryRoll) {
        Task {
            do { try await gallery.deleteRAWs(roll.frames.map(\.id)) } catch { failure = "The RAWs could not be deleted." }
        }
    }

    /// The App Store's write-a-review page once the app has an id there; until then the system's own review prompt.
    private var rateRow: some View {
        actionRow("Rate \(AppInfo.name)", symbol: "star") {
            if let id = AppInfo.appStoreID, let url = URL(string: "https://apps.apple.com/app/id\(id)?action=write-review") {
                openURL(url)
            } else {
                requestReview()
            }
        }
    }

    private var support: some View {
        VStack(alignment: .leading, spacing: 22) {
            if !AppInfo.support.isEmpty {
                VStack(alignment: .leading, spacing: 0) {
                    sectionLabel("QUESTIONS")
                    SettingsGroup {
                        ForEach(AppInfo.support) { s in
                            DisclosureGroup {
                                Text(s.body).foregroundStyle(ControlStyle.muted).frame(maxWidth: .infinity, alignment: .leading).padding(.bottom, 14)
                            } label: {
                                Text(s.title).font(.body.weight(.semibold)).foregroundStyle(ControlStyle.text).padding(.vertical, 14)
                            }
                        }
                    }
                }
            }
            SettingsGroup {
                if let email = AppInfo.supportEmail, let mail = Self.supportMail(to: email, version: AppInfo.version, device: Self.device) {
                    actionRow("Email support", symbol: "envelope") { openURL(mail) }
                }
                if let url = AppInfo.supportURL {
                    actionRow("Support on the web", symbol: "arrow.up.right") { openURL(url) }
                }
                rateRow
            }
            Text("\(AppInfo.name.uppercased()) \(AppInfo.version)").galleryLabel().padding(.horizontal, 6)
        }
    }

    private var privacy: some View {
        VStack(alignment: .leading, spacing: 22) {
            if !AppInfo.privacyUpdated.isEmpty { Text("UPDATED \(AppInfo.privacyUpdated.uppercased())").galleryLabel().padding(.horizontal, 6) }
            ForEach(AppInfo.privacy) { s in
                VStack(alignment: .leading, spacing: 6) {
                    Text(s.title).font(.headline).foregroundStyle(ControlStyle.text).accessibilityAddTraits(.isHeader)
                    Text(s.body).foregroundStyle(ControlStyle.text.opacity(0.82))
                }
                .padding(.horizontal, 6)
            }
            if let url = AppInfo.privacyURL {
                SettingsGroup { actionRow("Read it on the web", symbol: "arrow.up.right") { openURL(url) } }
            }
        }
    }

    private var moreApps: some View {
        SettingsGroup {
            ForEach(AppInfo.otherApps) { app in
                Button { openURL(app.url) } label: {
                    HStack(spacing: 12) {
                        Image(systemName: app.symbol).font(.system(size: 20)).frame(width: 30).foregroundStyle(Color.amberText)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(app.name).font(.body.weight(.semibold)).foregroundStyle(ControlStyle.text)
                            Text(app.blurb).font(.subheadline).foregroundStyle(ControlStyle.muted)
                        }
                        Spacer(minLength: 8)
                        Image(systemName: "arrow.up.right").font(.system(size: 14, weight: .semibold)).foregroundStyle(ControlStyle.muted)
                    }
                    .padding(.vertical, 10)
                    .frame(minHeight: 52)
                    .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .accessibilityElement(children: .combine)
                .accessibilityHint("Opens the App Store")
            }
        }
    }

    private var about: some View {
        let _ = scenePhase   // read so the two accesses are asked again on return from iPhone Settings
        let camera = AVCaptureDevice.authorizationStatus(for: .video) == .authorized
        let photos = gallery.photosAccess == .full || gallery.photosAccess == .limited
        return VStack(alignment: .leading, spacing: 22) {
            SettingsGroup {
                RowStack {
                    Text("Film-Prograph")
                    Spacer(minLength: 8)
                    Text(AppInfo.version).font(Self.mono).foregroundStyle(ControlStyle.muted)
                }
                .frame(minHeight: 52)
                .accessibilityElement(children: .combine)
            }
            VStack(alignment: .leading, spacing: 0) {
                sectionLabel("ACCESS")
                SettingsGroup {
                    accessRow("Camera", allowed: camera)
                    accessRow("Photos", allowed: photos)
                    actionRow("Open iPhone Settings", symbol: "arrow.up.right") {
                        if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) }
                    }
                }
            }
            VStack(alignment: .leading, spacing: 0) {
                sectionLabel(Self.colourAccuracy.uppercased())
                SettingsGroup {
                    if colourRows.isEmpty {
                        RowStack { Text(Self.uncalibrated).foregroundStyle(GalleryStyle.labelColour); Spacer(minLength: 8) }
                            .frame(minHeight: 52).accessibilityElement(children: .combine)
                    }
                    ForEach(colourRows) { row in
                        RowStack {
                            Text(row.label)
                            Spacer(minLength: 8)
                            Text(row.figure).font(Self.mono).foregroundStyle(ControlStyle.muted)
                        }
                        .frame(minHeight: 52)
                        .accessibilityElement(children: .ignore).accessibilityLabel(row.spoken)
                    }
                }
            }
            SettingsGroup {
                rateRow
                actionRow("Show the tour again", symbol: "arrow.counterclockwise", hint: "Closes Settings") {
                    Preferences.firstRunDone = false
                    UserDefaults.standard.set(false, forKey: "latitude2.walkthroughDone")   // the walkthrough's own key
                    onClose()
                }
            }
        }
        .task { let rows = await gallery.colourAccuracy(); if !Task.isCancelled { colourRows = rows } }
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

/// The Display and HDR page: the one switch, and what it does.
struct DisplayPage: View {
    @Binding var on: Bool
    static let note = "Bright highlights in the editor and viewfinder shine brighter, as they will in an HDR export. Off uses less battery."

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            SettingsGroup {
                Toggle("HDR on screen", isOn: $on)
                    .padding(.vertical, 6)
                    .frame(minHeight: 52)
                    .contentShape(Rectangle())
                    .onChange(of: on) { _, on in Preferences.hdrOnScreen = on }
            }
            Text(Self.note).font(.footnote).foregroundStyle(GalleryStyle.labelColour).padding(.horizontal, 6).padding(.top, 8)
        }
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

/// A design drawn small for its picker row: a phone-shaped sketch of its camera screen, not a screenshot. Decorative; the row says it.
struct DesignThumbnail: View {
    static let size = CGSize(width: 36, height: 52)
    let design: CameraDesign

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 8, style: .continuous)
        ZStack {
            switch design {
            case .classic: classic
            case .pop: pop
            case .loaded: loaded
            case .sheet: sheet
            case .strata: strata
            case .wellglass: wellglass
            case .drop: drop
            }
        }
        .frame(width: Self.size.width, height: Self.size.height)
        .clipShape(shape)
        .overlay(shape.strokeBorder(ControlStyle.hairline, lineWidth: 1))
        .accessibilityHidden(true)
    }

    /// The same small landscape stands in for the picture in every design.
    private var picture: some View {
        // The hill is an overlay so its width never widens the sketch.
        LinearGradient(colors: [Color(hex: 0x7FB6D9), Color(hex: 0xF2C89B)], startPoint: .top, endPoint: .bottom)
            .overlay(alignment: .bottom) { Ellipse().fill(Color(hex: 0x3F6B4A)).frame(width: 60, height: 16).offset(x: 10, y: 9) }
            .clipped()
    }

    /// The dial's arc over the shutter, with a key either side.
    private var classic: some View {
        VStack(spacing: 3) {
            picture.frame(height: 28).clipShape(.rect(cornerRadius: 2))
            ZStack {
                Circle().trim(from: 0.55, to: 0.95).stroke(Color.amber, style: StrokeStyle(lineWidth: 1.5, dash: [1, 1.5]))
                    .frame(width: 30, height: 30).offset(y: 9)
                HStack(spacing: 5) {
                    Circle().fill(ControlStyle.hairline).frame(width: 5)
                    Circle().fill(.white).frame(width: 9)
                    Circle().fill(ControlStyle.hairline).frame(width: 5)
                }
                .offset(y: 4)
            }
            .frame(maxHeight: .infinity)
        }
        .padding(3)
        .background(Color.black)
    }

    /// Cream plastic: the picture in a dark rim, three chunky round keys under it.
    private var pop: some View {
        VStack(spacing: 4) {
            picture.frame(height: 26).clipShape(.rect(cornerRadius: 4)).padding(1.5).background(Pop.recess, in: .rect(cornerRadius: 5))
            HStack(spacing: 2.5) {
                Circle().fill(Pop.teal).frame(width: 7)
                Circle().fill(Pop.accent).overlay(Circle().stroke(Pop.creamEdge, lineWidth: 1.5)).frame(width: 11)
                Circle().fill(Pop.yellow).frame(width: 7)
            }
            .frame(maxHeight: .infinity)
        }
        .padding(3)
        .background(Pop.cream)
    }

    /// A dark camera back: the film-memo window, a chrome shutter and the wind lever under the thumb.
    private var loaded: some View {
        VStack(spacing: 3) {
            picture.frame(height: 26).clipShape(.rect(cornerRadius: 1))
            HStack(spacing: 0) {
                Rectangle().fill(Loaded.cream).frame(width: 12, height: 7).overlay(alignment: .leading) { Rectangle().fill(Loaded.amber).frame(width: 3) }
                Spacer(minLength: 0)
                Circle().fill(Loaded.chrome).frame(width: 7)
            }
            Capsule().fill(Loaded.chrome).frame(width: 14, height: 3).rotationEffect(.degrees(-30)).frame(maxWidth: .infinity, alignment: .trailing)
            Spacer(minLength: 0)
        }
        .padding(3)
        .background(Loaded.ink)
    }

    /// Near-black body: the mirrored picture down in its hood between two knurled edge wheels, the cream meter and the ruby window.
    private var wellglass: some View {
        let knurl = RoundedRectangle(cornerRadius: 1.5).fill(Wellglass.knurl).frame(width: 3.5, height: 16)
        return VStack(spacing: 3) {
            HStack(spacing: 2) {
                knurl
                picture.scaleEffect(x: -1, y: 1).frame(width: 21, height: 28).clipShape(.rect(cornerRadius: 1))
                    .padding(1.5).background(Wellglass.hood, in: .rect(cornerRadius: 2.5))
                knurl
            }
            HStack(spacing: 2) {
                Circle().fill(Wellglass.ruby).frame(width: 5)
                RoundedRectangle(cornerRadius: 1.5).fill(Wellglass.cream).frame(width: 14, height: 5)
                Circle().fill(Wellglass.cream.opacity(0.8)).frame(width: 5)
            }
            Spacer(minLength: 0)
        }
        .padding(.top, 5)
        .background(Wellglass.body)
    }

    /// The picture to the edges, and one glass bead low on the right with its amber roll ring.
    private var drop: some View {
        ZStack(alignment: .bottomTrailing) {
            picture
            ZStack {
                Circle().fill(.white.opacity(0.3)).overlay(Circle().strokeBorder(.white.opacity(0.7), lineWidth: 0.6))
                Circle().trim(from: 0, to: 0.6).stroke(Color(hex: 0xFFB347), lineWidth: 1.2).rotationEffect(.degrees(-90)).padding(1.2)
                Circle().fill(.white).padding(3.5)
            }
            .frame(width: 13, height: 13)
            .padding(.trailing, 6).padding(.bottom, 12)
        }
    }

    /// The picture to the edges, and at the foot three tinted sheet edges (Glass, Film, Light) beside the white shutter.
    private var strata: some View {
        ZStack(alignment: .bottom) {
            picture
            HStack(spacing: 1.5) {
                ForEach([StrataSheet.light, .film, .glass], id: \.self) { s in
                    RoundedRectangle(cornerRadius: 1.5).fill(StrataInk.tint(s).opacity(0.85)).frame(width: 6.5, height: 5)
                }
                Circle().fill(.white).frame(width: 8, height: 8).padding(.leading, 1)
            }
            .padding(.bottom, 4)
        }
    }

    /// Near-black: the picture up top, the orange settings line, and the strip ending in the empty frame with its white shutter.
    private var sheet: some View {
        VStack(spacing: 2.5) {
            picture.frame(width: 22, height: 31).clipShape(.rect(cornerRadius: 2.5))
            Capsule().fill(Sheet.accent.opacity(0.8)).frame(width: 24, height: 1.5)
            HStack(spacing: 2) {
                RoundedRectangle(cornerRadius: 1.5).fill(Sheet.paper.opacity(0.35)).frame(width: 8, height: 9)
                RoundedRectangle(cornerRadius: 1.5).fill(Sheet.paper.opacity(0.5)).frame(width: 8, height: 9)
                RoundedRectangle(cornerRadius: 1.5).strokeBorder(Sheet.accent, lineWidth: 0.8)
                    .overlay(Circle().fill(.white).frame(width: 4.5)).frame(width: 8, height: 9)
            }
            Spacer(minLength: 0)
        }
        .padding(3)
        .background(Sheet.ground)
    }
}
