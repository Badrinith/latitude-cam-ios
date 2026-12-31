import AVFoundation
import LatitudeKit
import StoreKit
import SwiftUI

/// The settings Latitude shows, in order.
enum SettingsCategory: CaseIterable, Hashable {
    case controls, luts, button, frontScreen, display, haptics, storage, guide, support, privacy, moreApps, about

    /// The list's plates, each under its header (`headers`, by index).
    static let groups: [[SettingsCategory]] = [[.controls, .luts, .button, .frontScreen, .display], [.haptics, .storage], [.guide, .support, .privacy, .moreApps], [.about]]
    static let headers: [String?] = ["Camera", "This phone", "Help", nil]

    /// The plates as shown: the front screen only on a foldable; Camera Control only on a phone with one; More apps, Privacy and Support once AppInfo has something for them.
    static func shown(hinged: Bool, button: Bool = ButtonMode.hasButton, apps: Bool = !AppInfo.otherApps.isEmpty,
                      privacy: Bool = !AppInfo.privacy.isEmpty || AppInfo.privacyURL != nil,
                      support: Bool = AppInfo.supportURL != nil || AppInfo.supportEmail != nil)
        -> [(header: String?, items: [SettingsCategory])] {
        zip(headers, groups).map { header, group in
            (header, group.filter {
                switch $0 {
                case .button: button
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
        case .luts: "LUTs"
        case .button: "Camera Control"
        case .frontScreen: "Front screen"
        case .display: "Display and HDR"
        case .haptics: "Haptics and sound"
        case .storage: "Storage"
        case .guide: "Help guide"
        case .support: "Support"
        case .privacy: "Privacy"
        case .moreApps: "More apps"
        case .about: "About"
        }
    }
    var symbol: Mark {
        switch self {
        case .controls: .shutter
        case .luts: .colour
        case .button: .button
        case .frontScreen: .duo
        case .display: .screen
        case .haptics: .haptics
        case .storage: .reel
        case .guide: .book
        case .support: .speech
        case .privacy: .lock
        case .moreApps: .contact
        case .about: .about
        }
    }
}

/// Latitude's own settings, full screen. One pane (a phone, the folded Duo): the list, each category pushing its page.
/// Two panes (the open Duo): the list left of the fold, the chosen category's page right of it.
struct SettingsScreen: View {
    private let gallery: GalleryModel, capture: CaptureModel?, abilities: StillAbilities, onClose: () -> Void
    @Binding private var hand: Hand
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var path: [SettingsCategory]
    @State private var chosen: SettingsCategory          // the page shown beside the list in two panes
    @State private var below = true                      // the next page lies under this one in the list, and comes up from there
    @State private var twoPanes = false
    @Namespace private var checks
    @State private var hinged = false                    // a foldable: the front-screen page is shown
    @State private var clicks = Preferences.clicks
    @State private var frontScreen = Preferences.frontScreen
    @State private var hdrOnScreen = Preferences.hdrOnScreen
    @State private var size = Preferences.size          // shown while there is no capture model to ask
    @State private var format = Preferences.format
    @State private var keepDepth = Preferences.keepDepth
    @State private var mirrorSelfies = Preferences.mirrorSelfies
    @State private var location = Preferences.location
    @State private var buttonMode = Preferences.buttonMode
    @State private var buttonOwn = Preferences.buttonOwn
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
    static func value(_ c: SettingsCategory, kept: String, clicks: Bool, bytes: Int64?, version: String, luts: Int = 0, frontScreen: Bool = false, hdrOnScreen: Bool = true,
                      button: ButtonMode = .everyday) -> String {
        switch c {
        case .controls: kept      // what each shot keeps; the hand is on the page
        case .luts: luts > 0 ? "\(luts) of your own" : ""
        case .button: button.title
        case .frontScreen: frontScreen ? "On" : "Off"
        case .display: hdrOnScreen ? "HDR on" : "HDR off"
        case .haptics: clicks ? "Clicks on" : "Clicks off"
        case .storage: bytes.map(Self.bytes) ?? ""
        case .guide, .support, .privacy, .moreApps: ""
        case .about: version
        }
    }

    /// What the camera really keeps, after any fallback: "RAW, 12 MP", "RAW + JPEG, 48 MP", "HEIF, 12 MP".
    static func kept(_ format: StillFormat, _ size: StillSize, abilities: StillAbilities) -> String {
        let plan = StillPlan.plan(format, size, abilities: abilities)
        return "\(plan.format.title), \(plan.full ? abilities.fullMegapixels : min(12, abilities.fullMegapixels)) MP"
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
                   version: AppInfo.version, luts: gallery.luts.shown.count, frontScreen: frontScreen, hdrOnScreen: hdrOnScreen, button: buttonMode)
    }

    /// A new mail to support, with the app's version and the phone's model under the space for the message.
    static func supportMail(to address: String, version: String, device: String) -> URL? {
        var mail = URLComponents()
        mail.scheme = "mailto"
        mail.path = address
        mail.queryItems = [URLQueryItem(name: "subject", value: "\(AppInfo.name) support"),
                           URLQueryItem(name: "body", value: "\n\n\n\(AppInfo.name) \(version), \(device)")]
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
            .tint(.accent)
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
                            PageHeader(title: c.title, caption: value(c), backLabel: "Settings", back: { if !path.isEmpty { path.removeLast() } }) {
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
                    ZStack { detail(chosen).transition(reduceMotion ? .opacity : .rail(from: below ? .bottom : .top)) }.clipped()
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

    private func show(_ c: SettingsCategory) {
        let all = SettingsCategory.shown(hinged: hinged).flatMap(\.items)
        below = all.firstIndex(of: c) ?? 0 > all.firstIndex(of: chosen) ?? 0
        // The side is set a moment before, or the page leaving would still go by the last one's.
        Task { withAnimation(Motion.of(Motion.slide, reduceMotion)) { chosen = c } }
    }

    private func list(two: Bool) -> some View {
        page {
            // The top rail: title over caption; Close is a 52 pt key here on a phone and goes to the Duo's side strip by itself.
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 4) {
                    largeTitle("Settings")
                    Text("\(AppInfo.name) \(AppInfo.version)").galleryLabel()
                }
                .accessibilityElement(children: .combine)
                .accessibilityAddTraits(.isHeader)
                Spacer(minLength: 8)
                BarGlyph(symbol: .close, label: "Close", action: onClose).padding(.trailing, -BarGlyph.inset)
            }
            .padding(.top, 4).padding(.bottom, 20)
            VStack(alignment: .leading, spacing: 20) {
                ForEach(SettingsCategory.shown(hinged: hinged), id: \.items) { group in
                    VStack(alignment: .leading, spacing: 0) {
                        if let header = group.header { sectionLabel(header) }
                        VStack(spacing: 0) {
                            ForEach(group.items, id: \.self) { c in
                                if c != group.items.first { divider }
                                categoryRow(c, value: value(c), selected: two && chosen == c, chevron: !two,
                                            first: c == group.items.first, last: c == group.items.last) {
                                    if two { show(c) } else { path.append(c) }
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
                Text(c.title).font(GalleryStyle.pageTitle).foregroundStyle(ControlStyle.text)
                if !value(c).isEmpty { Text(value(c)).galleryLabel() }
            }
            .accessibilityElement(children: .combine)
            .accessibilityAddTraits(.isHeader)
            .padding(.top, 4).padding(.bottom, 20)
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
        Text(text).font(GalleryStyle.title).foregroundStyle(ControlStyle.text).accessibilityAddTraits(.isHeader)
    }

    /// A group's name, over its plate.
    private func sectionLabel(_ text: String) -> some View {
        Text(text).galleryLabel().padding(.horizontal, 16).padding(.bottom, 8).accessibilityAddTraits(.isHeader)
    }

    /// A sentence under a plate.
    private func note(_ text: String) -> some View {
        Text(text).font(.footnote).foregroundStyle(GalleryStyle.labelColour).padding(.horizontal, 16).padding(.top, 8)
    }

    /// A category: its glyph, its name, what it is set to and a chevron. In two panes the one shown beside it is the app's
    /// selected plate (raised, red edge) with a red glyph. At AX3 and above the value moves under the name.
    private func categoryRow(_ c: SettingsCategory, value: String?, selected: Bool, chevron: Bool = true, first: Bool = true, last: Bool = true,
                             action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 14) {
                CameraMark(c.symbol, size: CameraMark.row).foregroundStyle(selected ? Color.accent : ControlStyle.muted)
                RowStack {
                    Text(c.title).foregroundStyle(ControlStyle.text)
                    Spacer(minLength: 8)
                    if let value, !value.isEmpty { Text(value).font(Self.value).foregroundStyle(ControlStyle.muted) }
                }
                if chevron {
                    CameraMark(.forward, size: 18).foregroundStyle(ControlStyle.muted)
                }
            }
            .padding(.horizontal, 16)
            .frame(minHeight: ControlStyle.rowHeight)
            // The plate's 22 pt corners where the row meets the plate's edge, 8 pt inside it.
            .selectedPlate(selected, in: UnevenRoundedRectangle(topLeadingRadius: first ? 22 : 8, bottomLeadingRadius: last ? 22 : 8,
                                                                bottomTrailingRadius: last ? 22 : 8, topTrailingRadius: first ? 22 : 8),
                           check: false)
            .contentShape(.rect)
        }
        .buttonStyle(PressStyle(click: .tick))
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    /// A row's value.
    private static let value = Font.subheadline

    /// A row that does something or opens somewhere: red text and a glyph at the end.
    private func actionRow(_ title: String, symbol: Mark, hint: String = "", action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 12) {
                Text(title).font(.body.weight(.semibold))
                Spacer(minLength: 8)
                CameraMark(symbol, size: CameraMark.cell)
            }
            .foregroundStyle(ControlStyle.text)
            .padding(.vertical, 8)
            .frame(minHeight: ControlStyle.rowHeight)
            .contentShape(.rect)
        }
        .buttonStyle(PressStyle(click: .tick))
        .accessibilityHint(hint)
    }

    private var divider: some View { Rectangle().fill(ControlStyle.hairline).frame(height: 1) }

    // MARK: Categories

    @ViewBuilder private func content(_ c: SettingsCategory) -> some View {
        switch c {
        case .controls: controls
        case .luts: LUTPage(shelf: gallery.luts)
        case .button: button
        case .frontScreen: front
        case .display: display
        case .haptics: haptics
        case .storage: storage
        case .guide: GuidePage(foldable: hinged) { Preferences.firstRunDone = false; onClose() }
        case .support: support
        case .privacy: privacy
        case .moreApps: moreApps
        case .about: about
        }
    }

    private var controls: some View {
        VStack(alignment: .leading, spacing: 0) {
            if hinged {      // on a phone the shutter is in the middle for either hand
                sectionLabel("Shutter hand")
                Segmented(options: [Hand.left, .right], selected: hand, title: { $0 == .left ? "Left" : "Right" }) {
                    hand = $0
                    Preferences.hand = $0
                }
                .padding(.bottom, 22)
            }
            saved
        }
    }

    /// What a slide on the Camera Control changes: a set, or up to four of one's own.
    private var button: some View {
        VStack(alignment: .leading, spacing: 0) {
            sectionLabel("Slide to change")
            SettingsGroup {
                ForEach(ButtonMode.allCases, id: \.self) { m in
                    choiceRow(m.title, detail: Self.detail(m), on: buttonMode == m, of: "button") { buttonMode = m; Preferences.buttonMode = m }
                }
            }
            if buttonMode == .own {
                sectionLabel("Your own, up to \(ButtonMode.most)").padding(.top, 22)
                SettingsGroup {
                    ForEach(ButtonMode.picks, id: \.self) { c in
                        let on = buttonOwn.contains(c), full = !on && buttonOwn.count >= ButtonMode.most
                        choiceRow(c.name, detail: nil, on: on, of: c.rawValue) {
                            buttonOwn = ButtonMode.picks.filter { $0 == c ? !on : buttonOwn.contains($0) }
                            Preferences.buttonOwn = buttonOwn
                        }
                        .disabled(full).opacity(full ? 0.4 : 1)
                    }
                }
            }
            note("A press always takes the picture. A control this lens can't change, such as a fixed aperture, is left out.")
            note("To open Film-Prograph with the button, choose it in the iPhone's Settings, Camera, Camera Control. On a locked iPhone it offers the same, but for the control used last.")
        }
    }
    private static func detail(_ m: ButtonMode) -> String {
        switch m {
        case .everyday: "Zoom, exposure, film, last used"
        case .manual: "Shutter, ISO, focus, white"
        case .zoom: "One lens to the next"
        case .own: "Pick up to \(ButtonMode.most)"
        }
    }

    private var front: some View {
        VStack(alignment: .leading, spacing: 0) {
            SettingsGroup {
                Toggle("Viewfinder on the front screen", isOn: $frontScreen)
                    .padding(.vertical, 6)
                    .frame(minHeight: ControlStyle.rowHeight)
                    .onChange(of: frontScreen) { _, on in ControlHaptics.shared.play(on ? .fullStop : .tick); Preferences.frontScreen = on }
            }
            note("While the phone is open and the camera is running, the outside screen shows the viewfinder, so the people you photograph can see the picture.")
        }
    }

    private var display: some View { DisplayPage(on: $hdrOnScreen) }

    private var haptics: some View {
        SettingsGroup {
            Toggle("Clicks you can feel", isOn: $clicks)
                .frame(minHeight: ControlStyle.rowHeight)
                .onChange(of: clicks) { _, on in Preferences.clicks = on; ControlHaptics.shared.play(.lockBump) }
        }
    }

    /// The resolution and the files each shot keeps. What this camera cannot keep falls back, and the footnote says so.
    private var saved: some View {
        VStack(alignment: .leading, spacing: 0) {
            sectionLabel("Resolution")
            SettingsGroup {
                choiceRow("12 MP", detail: nil, on: chosenSize == .twelve, of: "size") { setSize(.twelve) }
                choiceRow("Full resolution", detail: "\(abilities.fullMegapixels) MP", on: chosenSize == .full, of: "size") { setSize(.full) }
            }
            .padding(.bottom, 22)
            sectionLabel("Format")
            SettingsGroup {
                ForEach(StillFormat.allCases, id: \.self) { f in
                    choiceRow(f.title, detail: Self.detail(f), on: chosenFormat == f, of: "format") { setFormat(f) }
                }
            }
            if let note = StillPlan.note(chosenFormat, chosenSize, abilities: abilities) { self.note(note) }
            VStack(alignment: .leading, spacing: 0) { depthSwitch }.padding(.top, 22)
            VStack(alignment: .leading, spacing: 0) { mirrorSwitch }.padding(.top, 22)
            VStack(alignment: .leading, spacing: 0) { locationSwitch }.padding(.top, 22)
        }
    }

    /// Beside the format: a greyed-out switch shows off and says why.
    @ViewBuilder private var depthSwitch: some View {
        let reason = Self.depthReason(chosenFormat, chosenSize, abilities: abilities)
        SettingsGroup {
            Toggle(Self.depthTitle, isOn: Binding(get: { (capture?.keepDepth ?? keepDepth) && reason == nil }, set: { ControlHaptics.shared.play($0 ? .fullStop : .tick); setKeepDepth($0) }))
                .frame(minHeight: ControlStyle.rowHeight)
                .disabled(reason != nil)
                .accessibilityHint(reason ?? "Keeps the camera's depth beside HEIF and JPEG shots on the 1× lens.")
        }
        if let reason { note(reason) }
    }

    @ViewBuilder private var mirrorSwitch: some View {
        SettingsGroup {
            Toggle("Mirror selfies", isOn: Binding(get: { mirrorSelfies }, set: { ControlHaptics.shared.play($0 ? .fullStop : .tick); mirrorSelfies = $0; Preferences.mirrorSelfies = $0 }))
                .frame(minHeight: ControlStyle.rowHeight)
        }
        note("On keeps new selfies as you see them in the viewfinder. Off keeps them as others see you. Flip in the editor turns any photo.")
    }

    /// Off until turned on; iOS asks then. Refused in iPhone Settings, the switch stays off and says where to allow it.
    @ViewBuilder private var locationSwitch: some View {
        let refused = Whereabouts.shared.isRefused
        SettingsGroup {
            Toggle("Add location to photos", isOn: Binding(get: { location && !refused }, set: { ControlHaptics.shared.play($0 ? .fullStop : .tick); location = $0; Whereabouts.shared.set($0) }))
                .frame(minHeight: ControlStyle.rowHeight)
                .disabled(refused)
            if refused {
                actionRow("Allow it in iPhone Settings", symbol: .outside) { if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) } }
            }
        }
        note(refused ? "Location is not allowed for Film-Prograph." : "New shots remember where they were taken. Only the photo carries it, and Export can leave it out.")
    }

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

    /// A choice of `group`, with its check when chosen. At AX3 and above the detail moves under the title.
    private func choiceRow(_ title: String, detail: String?, on: Bool, of group: String, action: @escaping () -> Void) -> some View {
        Button { withAnimation(Motion.of(Motion.slide, reduceMotion), action) } label: {
            HStack(spacing: 12) {
                RowStack {
                    Text(title).foregroundStyle(ControlStyle.text)
                    Spacer(minLength: 8)
                    if let detail { Text(detail).font(Self.value).foregroundStyle(ControlStyle.muted) }
                }
                // One check for the group: it travels to the row that is chosen.
                Color.clear.frame(width: 22, height: 22)
                    .overlay { if on { CameraMark(.check, size: 20).foregroundStyle(Color.accent).matchedGeometryEffect(id: group, in: checks) } }
            }
            .padding(.vertical, 8)
            .frame(minHeight: ControlStyle.rowHeight)
            .contentShape(.rect)
        }
        .buttonStyle(PressStyle(click: .tick))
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
                    Text(gallery.loaded ? Self.bytes(gallery.rolls.reduce(0) { $0 + $1.bytes }) : "…").font(Self.value).foregroundStyle(ControlStyle.muted)
                }
                .frame(minHeight: ControlStyle.rowHeight)
                .accessibilityElement(children: .combine)
            }
            if gallery.loaded {
                VStack(alignment: .leading, spacing: 0) {
                    sectionLabel("Rolls")
                    SettingsGroup {
                        if gallery.rolls.isEmpty {
                            Text("No rolls yet.").foregroundStyle(GalleryStyle.labelColour).frame(maxWidth: .infinity, minHeight: ControlStyle.rowHeight, alignment: .leading)
                        }
                        ForEach(gallery.rolls) { roll in rollRow(roll) }
                    }
                    .animation(Motion.of(Motion.slide, reduceMotion), value: gallery.rolls.map(\.id))      // the rows below close up
                }
            }
        }
    }

    private func rollRow(_ roll: GalleryRoll) -> some View {
        RowStack {     // at AX3 the key goes under the roll, so its lines are not cut short
            VStack(alignment: .leading, spacing: 5) {
                HStack(alignment: .firstTextBaseline, spacing: 10) {
                    Text(roll.title).font(.body.weight(.semibold))
                    Text(Self.bytes(roll.bytes)).galleryLabel(ControlStyle.text)
                }
                // The film is left out: the frames and the date are what tell rolls apart here.
                Text(roll.countLine)
                    .galleryLabel()
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(roll.title)
            .accessibilityValue("\(roll.subtitle), \(Self.bytes(roll.bytes))")
            Spacer(minLength: 8)
            Button { doomed = roll } label: {
                Text("Delete RAWs").font(.system(size: 14, weight: .semibold)).foregroundStyle(ControlStyle.text)
                    .padding(.horizontal, 14).frame(minHeight: 44)
                    .contentShape(.capsule)
            }
            .buttonStyle(PressStyle(click: .tick))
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
            do { try await gallery.deleteRAWs(roll.frames.map(\.id)); ControlHaptics.shared.play(.lockBump) } catch { ControlHaptics.shared.play(.refused); failure = "The RAWs could not be deleted." }
        }
    }

    /// The App Store's write-a-review page once the app has an id there; until then the system's own review prompt.
    private var rateRow: some View {
        actionRow("Rate \(AppInfo.name)", symbol: .star) {
            if let id = AppInfo.appStoreID, let url = URL(string: "https://apps.apple.com/app/id\(id)?action=write-review") {
                openURL(url)
            } else {
                requestReview()
            }
        }
    }

    private var support: some View {
        VStack(alignment: .leading, spacing: 22) {
            SettingsGroup {
                if let email = AppInfo.supportEmail, let mail = Self.supportMail(to: email, version: AppInfo.version, device: Self.device) {
                    actionRow("Email support", symbol: .postcard) { openURL(mail) }
                }
                if let url = AppInfo.supportURL {
                    actionRow("Support on the web", symbol: .outside) { openURL(url) }
                }
                rateRow
            }
            Text("\(AppInfo.name) \(AppInfo.version)").galleryLabel().padding(.horizontal, 16)
        }
    }

    private var privacy: some View {
        VStack(alignment: .leading, spacing: 22) {
            if !AppInfo.privacyUpdated.isEmpty { Text("Updated \(AppInfo.privacyUpdated)").galleryLabel().padding(.horizontal, 16) }
            ForEach(AppInfo.privacy) { s in
                VStack(alignment: .leading, spacing: 6) {
                    Text(s.title).font(.headline).foregroundStyle(ControlStyle.text).accessibilityAddTraits(.isHeader)
                    Text(s.body).foregroundStyle(ControlStyle.text.opacity(0.82))
                }
                .padding(.horizontal, 16)
            }
            if let url = AppInfo.privacyURL {
                SettingsGroup { actionRow("Read it on the web", symbol: .outside) { openURL(url) } }
            }
        }
    }

    private var moreApps: some View {
        SettingsGroup {
            ForEach(AppInfo.otherApps) { app in
                Button { openURL(app.url) } label: {
                    HStack(spacing: 12) {
                        CameraMark(app.symbol, size: CameraMark.row).foregroundStyle(ControlStyle.text)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(app.name).font(.body.weight(.semibold)).foregroundStyle(ControlStyle.text)
                            Text(app.blurb).font(.subheadline).foregroundStyle(ControlStyle.muted)
                        }
                        Spacer(minLength: 8)
                        CameraMark(.outside, size: 18).foregroundStyle(ControlStyle.muted)
                    }
                    .padding(.vertical, 10)
                    .frame(minHeight: ControlStyle.rowHeight)
                    .contentShape(.rect)
                }
                .buttonStyle(PressStyle(click: .tick))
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
                    Text(AppInfo.version).font(Self.value).foregroundStyle(ControlStyle.muted)
                }
                .frame(minHeight: ControlStyle.rowHeight)
                .accessibilityElement(children: .combine)
            }
            VStack(alignment: .leading, spacing: 0) {
                sectionLabel("Access")
                SettingsGroup {
                    accessRow("Camera", allowed: camera)
                    accessRow("Photos", allowed: photos)
                    actionRow("Open iPhone Settings", symbol: .outside) {
                        if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) }
                    }
                }
            }
            VStack(alignment: .leading, spacing: 0) {
                sectionLabel(Self.colourAccuracy)
                SettingsGroup {
                    if colourRows.isEmpty {
                        RowStack { Text(Self.uncalibrated).foregroundStyle(GalleryStyle.labelColour); Spacer(minLength: 8) }
                            .frame(minHeight: ControlStyle.rowHeight).accessibilityElement(children: .combine)
                    }
                    ForEach(colourRows) { row in
                        RowStack {
                            Text(row.label)
                            Spacer(minLength: 8)
                            Text(row.figure).font(Self.value).foregroundStyle(ControlStyle.muted)
                        }
                        .frame(minHeight: ControlStyle.rowHeight)
                        .accessibilityElement(children: .ignore).accessibilityLabel(row.spoken)
                    }
                }
            }
            SettingsGroup {
                rateRow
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
        .frame(minHeight: ControlStyle.rowHeight)
        .accessibilityElement(children: .combine)
    }
}

/// The Display and HDR page: the one switch, and what it does.
struct DisplayPage: View {
    @Binding var on: Bool
    static let note = "Highlights in the editor and viewfinder shine brighter than in the saved photo, as they will in an HDR export. Off shows the photo as it is saved."

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            SettingsGroup {
                Toggle("HDR on screen", isOn: $on)
                    .padding(.vertical, 6)
                    .frame(minHeight: ControlStyle.rowHeight)
                    .contentShape(Rectangle())
                    .onChange(of: on) { _, on in ControlHaptics.shared.play(on ? .fullStop : .tick); Preferences.hdrOnScreen = on }
            }
            Text(Self.note).font(.footnote).foregroundStyle(GalleryStyle.labelColour).padding(.horizontal, 16).padding(.top, 8)
        }
    }
}

/// A question whose answer slides out from under it, with the app's own arrow turning down.
struct AnswerStyle: DisclosureGroupStyle {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func makeBody(configuration: Configuration) -> some View {
        VStack(spacing: 0) {
            Button { withAnimation(Motion.of(Motion.slide, reduceMotion)) { configuration.isExpanded.toggle() } } label: {
                HStack {
                    configuration.label
                    Spacer(minLength: 8)
                    CameraMark(.forward, size: 18).foregroundStyle(ControlStyle.muted).rotationEffect(.degrees(configuration.isExpanded ? 90 : 0))
                }
            }
            .buttonStyle(PressStyle(click: .keyClick))
            .accessibilityValue(configuration.isExpanded ? "Open" : "Closed")
            if configuration.isExpanded { configuration.content.transition(reduceMotion ? .opacity : .move(edge: .top).combined(with: .opacity)) }
        }
        .clipped()
    }
}

/// A plate of rows with hairlines between them, as the mockup's groups are.
struct SettingsGroup<Content: View>: View {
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
