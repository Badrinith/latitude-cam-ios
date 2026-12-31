import LatitudeKit
import SwiftUI

/// The film camera's colours: black film, white print, red for what is in use or set by hand.
enum Film {
    static let base = Color(hex: 0x1B1B1B), print = Color(hex: 0xF4F4F2), red = Color(hex: 0xF0322B), button = Color(hex: 0xE3261F), hole = Color(hex: 0x050506)
    static let stage = Color(hex: 0x050505)

    // The film's own weight in each of its movements.
    static let open = Animation.interpolatingSpring(mass: 1, stiffness: 170, damping: 23), pull = Animation.interpolatingSpring(mass: 1, stiffness: 210, damping: 25)
    static let wind = Animation.interpolatingSpring(mass: 1, stiffness: 72, damping: 15.5), sheet = Animation.interpolatingSpring(mass: 1, stiffness: 170, damping: 21)
    static let bead = Animation.interpolatingSpring(mass: 1, stiffness: 300, damping: 26)
}

/// One perforation of the film's edge: a control. In the order they come along it.
enum FilmControl: Int, CaseIterable, Identifiable {
    case film, video, rate, kind, exposure, flash, shutter, aperture, iso, focus, white, tint, timer, bracket, format, size, histogram, print, grid, peaking, clipping, depth, front
    var id: Int { rawValue }

    /// The camera's own ring for it; nil for a choice.
    var key: ControlKey? {
        switch self {
        case .exposure: .exposure; case .shutter: .shutter; case .aperture: .aperture; case .iso: .iso; case .focus: .focus; case .white: .whiteBalance; case .tint: .tint
        default: nil
        }
    }
    init?(_ key: ControlKey) { guard let c = Self.allCases.first(where: { $0.key == key }) else { return nil }; self = c }
    /// Two states: a tap turns it over.
    var isFlip: Bool { rawValue >= Self.size.rawValue || self == .video }

    /// Under its icon, and in full.
    var word: String {
        switch self {
        case .film: "Film"; case .video: "Video"; case .rate: "Frames"; case .kind: "Format"; case .exposure: "Exposure"; case .flash: "Flash"; case .shutter: "Shutter"; case .aperture: "Aperture"; case .iso: "ISO"; case .focus: "Focus"; case .white: "White"
        case .tint: "Tint"; case .timer: "Timer"; case .bracket: "Bracket"; case .format: "Format"; case .size: "Size"; case .histogram: "Histogram"; case .print: "Print"
        case .grid: "Grid"; case .peaking: "Peaking"; case .clipping: "Clipping"; case .depth: "Depth"; case .front: "Front"
        }
    }
    var name: String {
        switch self {
        case .rate: "Frames a second"; case .kind: "Video format"; case .white: "White balance"; case .timer: "Self-timer"; case .size: "Resolution"; case .print: "Live data on the film's edge"; case .grid: "Grid and level"
        case .peaking: "Focus peaking"; case .clipping: "Warn on lost highlights"; case .depth: "Keep depth"; case .front: "Viewfinder on the front screen"
        default: word
        }
    }
    var mark: Mark {
        switch self {
        case .film: .film; case .video: .video; case .rate: .frames; case .kind: .clapper; case .exposure: .light; case .flash: .flash; case .shutter: .speed; case .aperture: .iris; case .iso: .grains; case .focus: .area; case .white: .warmth; case .tint: .drop
        case .timer: .timer; case .bracket: .bracket; case .format: .format; case .size: .size; case .histogram: .histogram; case .print: .print; case .grid: .grid
        case .peaking: .peaking; case .clipping: .zebra; case .depth: .depth; case .front: .duo
        }
    }
}

/// A photograph on the film behind the frame now in the gate.
struct ReelFrame: Identifiable { let id: UUID, roll: UUID; var number: Int; let film: String; var recipe: Recipe?; var image: CGImage?; var small: CGImage?
    /// `image` is the viewfinder's at the shutter, until the photograph itself is developed.
    var isQuick = false
}

/// The film and everything done to it with a finger: pulled along, laid out whole, opened to one control's scale, wound on and back.
@MainActor @Observable final class FilmDeck {
    let controls: ControlsModel
    init(controls: ControlsModel) { self.controls = controls }

    // MARK: Where the film is

    /// The control whose scale is up.
    private(set) var open: FilmControl?
    /// 0 one row of perforations, 1 every one laid out over the picture.
    var lift: CGFloat = 0
    /// How far along the film's edge is pulled, in perforations.
    var along: CGFloat = 0
    /// How many frames back the film is wound; 0 is the live frame.
    var wind: CGFloat = 0
    private(set) var frames: [ReelFrame] = []
    /// How the frame in the gate was taken lies over it.
    var tells = false
    static let kept = 36          // a roll
    /// What a hold on a perforation, or a slide on the picture, is turning without its scale.
    var held: FilmControl?
    var isZooming = false
    @ObservationIgnored var calm: () -> Bool = { UIAccessibility.isReduceMotionEnabled }
    @ObservationIgnored var feel: (ControlFeel) -> Void = { ControlHaptics.shared.play($0) }
    @ObservationIgnored private var idle: Task<Void, Never>?

    var isWound: Bool { wind > 0.5 }
    /// How far the film hangs down while its edge is closed up; wound back it rises, for the edge to show the roll.
    func sunk(_ layout: FilmLayout) -> CGFloat { isSlim ? layout.drop * max(0, 1 - wind) : 0 }
    /// The edge has closed up: the camera sets everything.
    var isSlim: Bool { !controls.isPro && open == nil && lift == 0 }
    private func move(_ a: Animation, _ change: () -> Void) { withAnimation(Motion.of(a, calm()), change) }

    // MARK: What is set

    @ObservationIgnored var capture: CaptureModel?
    /// Filming; nil until the camera is ready for it, or where it has none.
    var clips: ClipModel? { controls.clips }
    var films: Bool { clips?.isOn == true }
    var rolls: Bool { clips?.isRolling == true }
    /// True, having said why, for what a clip keeps as it is.
    private func isKept(_ c: FilmControl) -> Bool {
        guard rolls, c == .film || c == .video || c == .rate || c == .kind else { return false }
        controls.refuse(ClipModel.filming)
        return true
    }
    /// What this lens and this phone can take.
    var abilities = StillAbilities(sensorRAW: false, proRAW: false, fullMegapixels: 48)
    var hasDepth: Bool { abilities.depthCamera }
    private var noDepth: String? { SettingsScreen.depthReason(format, size, abilities: abilities) }
    var hasFront = false
    var fullMegapixels: Int { abilities.fullMegapixels }
    var setFront: (Bool) -> Void = { _ in }
    var front = Preferences.frontScreen
    private(set) var timer = Preferences.timer
    private(set) var bracket = Preferences.bracket
    /// The one chosen, kept while this lens or video cannot give it.
    private var flash = Preferences.flash
    private var flashes: [Flash] { Flash.offered(films: films, flash: abilities.flash, torch: abilities.torch) }
    /// What the camera is to do now.
    var light: Flash { flashes.contains(flash) ? flash : .off }
    private(set) var histogram = Preferences.histogram
    private(set) var print = Preferences.edgePrint
    private(set) var grid = Preferences.grid
    private(set) var peaking = Preferences.peaking
    private(set) var clipping = Preferences.warnClipping
    var format = Preferences.format
    var size = Preferences.size
    var keepDepth = Preferences.keepDepth
    /// What Depth took the place of when it was turned on, put back when it is turned off.
    @ObservationIgnored private var beforeDepth: (format: StillFormat, size: StillSize)?
    /// Only the back 1× lens opens with depth.
    private var lensHasDepth: Bool { lens.map { !$0.front && $0.zoom == 1 && !isMacro } ?? true }
    /// What sliding on the Camera Control changes, as chosen in Settings.
    private(set) var buttonControls = Preferences.buttonControls

    /// The film in the camera; the chooser's stands on another until it is loaded.
    var stock = FilmStock.stock(id: CaptureModel.firstStock) { didSet { if !stocks.contains(where: { $0.id == stock.id }) { sortFilms() }; if open != .film { at = Double(filmIndex(stock)) } } }
    /// The films in the order they come along the scale, the favourites first. It holds still while they are open.
    private(set) var stocks = FilmStock.offered(keeping: CaptureModel.firstStock)
    private(set) var favourites = Set(Preferences.favouriteFilms)
    var favouriteStocks: [FilmStock] { FilmStock.offered(keeping: stock.id).filter { favourites.contains($0.id) } }
    private func sortFilms() {
        favourites = Set(Preferences.favouriteFilms)
        let next = FilmStock.offered(keeping: stock.id)
        if next != stocks { stocks = next }
        if open != .film { at = Double(filmIndex(stock)) }
    }
    /// Stars the film being looked at, or takes its star away. Its place changes the next time the films are opened.
    func toggleFavourite() {
        let film = seen, on = favourites.insert(film.id).inserted
        if !on { favourites.remove(film.id) }
        Preferences.favouriteFilms = favourites.sorted()
        feel(on ? .fullStop : .tick); controls.announce(on ? "\(film.name) is a favourite" : "\(film.name) is not a favourite")
        later()
    }
    /// Straight to a film from outside its scale, which opens to show it come in.
    func go(to film: FilmStock) {
        if open != .film { unfold(.film) }
        guard open == .film, let i = stocks.firstIndex(where: { $0.id == film.id }) else { return }
        choose(.film, i)
    }
    /// The film chosen that would end a roll, until it is answered.
    private(set) var asks: FilmStock?
    /// The film the picture is shown in: the one being chosen, or the roll's.
    var seen: FilmStock { asks ?? (open == .film ? stocks[index(.film)] : stock) }
    @ObservationIgnored var preview: (FilmStock) -> Void = { _ in }
    @ObservationIgnored var load: (FilmStock) -> Void = { _ in }

    /// What is for photographs alone steps aside for video. Video itself is the switch by the button.
    var items: [FilmControl] {
        FilmControl.allCases.filter { c in
            switch c {
            case .flash: flashes.count > 1; case .depth: hasDepth && !films; case .front: hasFront; case .video: false; case .rate: films; case .kind: films && (clips?.kinds.count ?? 0) > 1; case .bracket, .format, .size: !films
            default: true
            }
        }
    }
    /// The one opened last, besides exposure: it is on the Camera Control.
    private(set) var last = ControlKey.shutter

    static let timers = [0, 3, 10], brackets = [0, 1, 2], formats = [StillFormat.heif, .jpeg, .raw, .rawJPEG]
    private func filmIndex(_ s: FilmStock) -> Int { stocks.firstIndex { $0.id == s.id } ?? 0 }

    /// A choice's stops, and the one it is on.
    func labels(_ c: FilmControl) -> [String] {
        switch c {
        case .film: stocks.map(\.name)
        case .rate: VideoFormat.rates.map(String.init)
        case .kind: clips?.kinds.map(\.title) ?? []
        case .flash: flashes.map(\.label)
        case .timer: ["Off", "3 s", "10 s"]
        case .bracket: ["Off", "±1", "±2"]
        case .format: ["HEIF", "JPEG", "RAW", "RAW+J"]
        default: c.key.flatMap { controls.dial.ladders[$0]?.stops.map(\.label) } ?? []
        }
    }
    func index(_ c: FilmControl) -> Int {
        switch c {
        case .film: open == .film ? min(max(Int(at.rounded()), 0), stocks.count - 1) : filmIndex(stock)
        case .rate: VideoFormat.rates.firstIndex(of: clips?.rate ?? 30) ?? 0
        case .kind: clips.flatMap { $0.kinds.firstIndex(of: $0.kind) } ?? 0
        case .flash: flashes.firstIndex(of: light) ?? 0
        case .timer: Self.timers.firstIndex(of: timer) ?? 0
        case .bracket: Self.brackets.firstIndex(of: bracket) ?? 0
        case .format: Self.formats.firstIndex(of: format) ?? 0
        default: 0
        }
    }
    private func put(_ c: FilmControl, _ i: Int) {
        switch c {
        case .film: preview(stocks[i])
        case .rate: clips?.set(rate: VideoFormat.rates[i])
        case .kind: if let clips, clips.kinds.indices.contains(i) { clips.set(kind: clips.kinds[i]) }
        case .timer: timer = Self.timers[i]; Preferences.timer = timer
        // A flash sets its own exposure, so a bracket's three would be the same one: the one chosen last stands, and the other says it is off.
        case .flash:
            guard flashes.indices.contains(i) else { return }
            flash = flashes[i]; Preferences.flash = flash
            if flash.fires, bracket > 0 { bracket = 0; Preferences.bracket = 0; if !films { controls.refuse("Bracket is off: the flash sets its own light.") } }
        case .bracket:
            bracket = Self.brackets[i]; Preferences.bracket = bracket
            if bracket > 0, flash.fires { flash = .off; Preferences.flash = .off; controls.refuse("Flash is off: it would light a bracket’s three the same.") }
        case .format:
            format = Self.formats[i]; capture?.format = format
            if let note = StillPlan.note(format, size, abilities: abilities) { controls.refuse(note) }      // what is kept instead
        default: break
        }
    }
    /// Settings may have changed them.
    func read() {
        format = Preferences.format; size = Preferences.size; keepDepth = Preferences.keepDepth; timer = Preferences.timer; bracket = Preferences.bracket
        histogram = Preferences.histogram; print = Preferences.edgePrint; grid = Preferences.grid; peaking = Preferences.peaking; clipping = Preferences.warnClipping
        buttonControls = Preferences.buttonControls
        if open != .film { sortFilms() }
    }
    func isOn(_ c: FilmControl) -> Bool {
        switch c {
        case .video: films; case .size: size == .full && fullMegapixels > 12; case .histogram: histogram; case .print: print; case .grid: grid; case .peaking: peaking; case .clipping: clipping
        case .depth: keepDepth && noDepth == nil && lensHasDepth; case .front: front
        default: false
        }
    }
    func flip(_ c: FilmControl) {
        guard !isKept(c) else { return }
        let on = !isOn(c)
        switch c {
        case .video:
            controls.cancelTimer()
            if isWound { settle(wind: 0) }
            move(Film.pull) { clips?.turn(on); along = 0; clipFrame = nil }
            Task { await findClip() }
            controls.announce(on ? "Video" : "Photographs")
        case .size:
            guard fullMegapixels > 12 else { return controls.refuse("This camera's largest is 12 MP.") }
            size = on ? .full : .twelve; capture?.size = size
        case .histogram: histogram = on; Preferences.histogram = on
        case .print: print = on; Preferences.edgePrint = on
        case .grid: grid = on; Preferences.grid = on
        case .peaking: peaking = on; Preferences.peaking = on
        case .clipping: clipping = on; Preferences.warnClipping = on
        case .depth:
            guard hasDepth else { return controls.refuse(noDepth ?? "") }
            keepDepth = on; capture?.keepDepth = on
            if on { makeRoomForDepth() } else { undoRoomForDepth() }
        case .front: front = on; setFront(on)
        default: return
        }
        feel(on ? .fullStop : .tick)
    }

    /// Depth comes only with HEIF or JPEG at 12 MP on the 1× lens: turning it on sets those, and says so.
    private func makeRoomForDepth() {
        guard noDepth != nil || !lensHasDepth else { return }
        if noDepth != nil {
            beforeDepth = (format, size)
            size = .twelve; capture?.size = size
            format = format == .raw || format == .heif ? .heif : .jpeg; capture?.format = format
        }
        if !lensHasDepth, let wide = backs.first(where: { $0.zoom == 1 }) { choose(wide) }
        controls.refuse("Depth is on: \(format.title), 12 MP, 1× lens.")
    }
    private func undoRoomForDepth() {
        defer { beforeDepth = nil }
        // Changed by hand since: that choice stays.
        guard let before = beforeDepth, size == .twelve, format == .heif || format == .jpeg else { return }
        size = before.size; capture?.size = size
        format = before.format; capture?.format = format
        controls.refuse("Depth is off: back to \(format.title), \(size == .full ? fullMegapixels : 12) MP.")
    }

    /// Set by hand, so the camera (or the film) is no longer as it comes: red.
    func isSet(_ c: FilmControl) -> Bool {
        switch c {
        case .exposure, .tint: controls.dial.stop(for: c.key!).value ?? 0 != 0
        case .shutter, .aperture, .iso, .focus, .white: !controls.isAutomatic(c.key!) && controls.dial.ladders[c.key!]?.isFixed == false
        case .flash: light != .off
        case .timer: timer > 0
        case .bracket: bracket > 0
        default: c.isFlip && isOn(c)
        }
    }
    /// The value in a perforation: as few characters as say it.
    func brief(_ c: FilmControl) -> String {
        switch c {
        case .film: stock.name.split(separator: " ").last.map(String.init) ?? stock.name
        case .exposure, .tint: controls.dial.stop(for: c.key!).label
        case .focus, .white: controls.isAutomatic(c.key!) ? "A" : controls.face(c.key!).value.replacingOccurrences(of: "K", with: "")
        case .flash: light == .off ? "–" : light.label
        case .size: isOn(.size) ? "\(fullMegapixels)" : "12"      // what this camera really takes
        case .kind: clips.map { $0.kind == .log ? "Log" : $0.kind == .proResLog ? "PR Log" : $0.kind.title } ?? "HEVC"
        case .rate, .timer, .bracket, .format: labels(c)[index(c)].replacingOccurrences(of: "Off", with: "–").replacingOccurrences(of: " s", with: "")
        case .shutter, .aperture, .iso: controls.face(c.key!).value
        default: isOn(c) ? "On" : "–"
        }
    }
    /// The value in full, for the large figure and for VoiceOver.
    func value(_ c: FilmControl) -> String {
        if let key = c.key { let v = controls.face(key).value; return key == .whiteBalance && v.hasSuffix("K") ? v.dropLast() + " K" : v }
        if c == .flash, light.level != nil { return "Steady \(light.label)" }
        if c == .rate { return "\(brief(c)) fps" }
        if c == .kind { return clips?.kind.title ?? "" }
        if c == .size { return "\(brief(c)) MP" }
        return c.isFlip ? (isOn(c) ? "On" : "Off") : labels(c)[index(c)]
    }
    func spoken(_ c: FilmControl) -> String {
        guard let key = c.key else { return value(c) }
        let face = controls.face(key)
        return [ControlStyle.spoken(face.value, iso: key == .iso), ControlStyle.spoken(face.mark)].compactMap { $0 }.joined(separator: ", ")
    }

    // MARK: Opening and closing

    /// A tap on a perforation.
    func pick(_ c: FilmControl) { if c.isFlip { flip(c) } else { feel(.keyClick); unfold(c) } }

    func unfold(_ c: FilmControl, per: CGFloat = 6) {
        guard !isKept(c) else { return }
        idle?.cancel()
        if open == .film, c != .film { fold() }
        if c == .film, open != .film { sortFilms() }
        if let key = c.key { controls.show(key); note(key) } else { controls.finish(); at = Double(index(c)) }
        let i = CGFloat(items.firstIndex(of: c) ?? 0)
        move(Film.open) {
            wind = 0; lift = 0; open = c
            if i < along || i > along + per - 1 { along = min(max((i - per / 2).rounded(), 0), furthest(per)) }
        }
        later()
    }

    /// A film only looked at is let go of.
    func stopLooking() { if open == .film { at = Double(filmIndex(stock)) }; asks = nil }
    #if DEBUG
    func stay() { idle?.cancel() }
    #endif

    /// The perforations come back; another film is loaded, asking first where it ends a roll.
    func fold() {
        idle?.cancel()
        guard let was = open else { return }
        if controls.isCoasting { controls.dragCancelled() }
        let chosen = stocks[index(.film)]
        controls.finish()
        move(Film.open) {
            open = nil
            guard was == .film, chosen.id != stock.id else { return }
            if FilmSheet.cameraQuestion(chosen, frame: capture?.frame ?? 0) != nil { asks = chosen } else { load(chosen) }
        }
    }
    func answer(_ yes: Bool) {
        guard let film = asks else { return }
        move(Film.open) { asks = nil }
        if yes { load(film) } else { preview(stock); at = Double(filmIndex(stock)) }
    }

    /// The film's name, tapped: its scale, or back.
    func nameTapped() { if open == .film { feel(.keyClick); fold() } else { pick(.film) } }

    /// The scale folds back by itself once it is left alone.
    func later() {
        idle?.cancel()
        guard open != nil, !UIAccessibility.isVoiceOverRunning else { return }
        idle = Task { [weak self] in
            try? await Task.sleep(for: .seconds(self?.open == .film ? 3 : 1.9))
            guard !Task.isCancelled, let self, held == nil else { return }
            if controls.isTurning || controls.asksWhite { later() } else { fold() }
        }
    }

    func layOut(_ up: Bool) {
        if up, open != nil { fold() }
        idle?.cancel()
        move(Film.sheet) { if up { along = 0; wind = 0 }; lift = up ? 1 : 0 }
    }
    func furthest(_ per: CGFloat) -> CGFloat { max(0, CGFloat(items.count) - per) }
    func settle(along to: CGFloat, per: CGFloat) { move(Film.pull) { along = min(max(to.rounded(), 0), furthest(per)) } }
    func settle(wind to: CGFloat) {
        if rolls, to > 0 { return controls.refuse(ClipModel.filming) }
        move(Film.wind) { wind = min(max(to.rounded(), 0), CGFloat(frames.count)) }
    }
    /// Auto, and back to what was set before it.
    func toggleAuto() {
        feel(.fullStop)
        fold()
        move(Film.sheet) { lift = 0; along = 0; controls.isPro.toggle() }
        controls.announce(controls.isPro ? "Your settings" : "Automatic")
    }

    private func note(_ key: ControlKey) { if key != .exposure { last = key } }

    // MARK: Turning

    /// Where a choice's scale stands, in stops.
    private(set) var at = 0.0
    /// Points of film from one stop to the next.
    static func pitch(_ c: FilmControl, stops: Int) -> CGFloat { c == .film || c == .kind ? 112 : stops <= 8 ? 74 : stops <= 24 ? 17 : 10 }
    func pitch(_ c: FilmControl) -> CGFloat { Self.pitch(c, stops: labels(c).count) }
    /// How far a push past an end shows.
    static func give(_ x: Double, last: Int) -> Double { x < 0 ? x * 0.3 : x > Double(last) ? Double(last) + (x - Double(last)) * 0.3 : x }

    @ObservationIgnored private var pushed = 0.0
    func grab(_ c: FilmControl) {
        guard !isKept(c) else { return }
        idle?.cancel()
        held = c
        if let key = c.key {
            // The light can be set in Auto too, and stays when the rest is left to the camera.
            if key != .exposure || open == .exposure || controls.isPro { controls.show(key) }
            note(key); controls.dragBegan()
        } else { at = Double(index(c)); pushed = at }
    }
    func turn(_ c: FilmControl, by dx: CGFloat) {
        guard held == c else { return }
        let stops = -Double(dx / pitch(c))
        if let key = c.key { return controls.dragged(byDegrees: stops * (controls.dial.ladders[key]?.degreesPerStop ?? 0)) }
        pushed += stops
        let was = index(c), last = labels(c).count - 1
        at = Self.give(pushed, last: last)
        step(c, from: c == .film ? was : index(c), to: min(max(Int(at.rounded()), 0), last))
    }
    private func step(_ c: FilmControl, from: Int, to: Int) { if from != to { feel(.fullStop); put(c, to) } }
    func release(_ c: FilmControl, velocity: CGFloat) {
        guard held == c else { return }
        held = nil
        defer { later() }
        let speed = -Double(velocity / pitch(c))
        if let key = c.key {
            let degrees = controls.dial.ladders[key]?.degreesPerStop ?? 0
            return controls.dragEnded(velocity: ControlStyle.releaseVelocity(speed * degrees, degreesPerStop: degrees))
        }
        slide(c, to: Int((at + speed * 0.16).rounded()))
    }
    private func slide(_ c: FilmControl, to: Int) {
        let was = index(c), to = min(max(to, 0), labels(c).count - 1)
        move(Film.pull) { at = Double(to) }
        step(c, from: was, to: to)
    }
    /// A stop tapped on the scale, or chosen on the Camera Control.
    func choose(_ c: FilmControl, _ i: Int) {
        guard labels(c).indices.contains(i), !isKept(c) else { return }
        if let key = c.key { if controls.lit != key || !controls.isPro { controls.show(key) }; note(key); controls.select(index: i) } else { slide(c, to: i) }
        later()
    }
    /// VoiceOver's one stop.
    func adjust(_ c: FilmControl, _ by: Int) {
        if c.isFlip { return flip(c) }
        if c == .film, open != .film { unfold(.film) }
        if let key = c.key { controls.show(key); note(key); controls.step(by) } else { if open != c { at = Double(index(c)) }; choose(c, index(c) + by) }
    }

    // MARK: The roll

    /// The roll as it is kept, newest last; the pictures come as they are wound past.
    func fill(_ kept: [ReelFrame]) { frames = kept; wind = min(wind, CGFloat(kept.count)) }
    /// The frame the owner is asked about deleting, and what is said.
    var doomed: (frame: ReelFrame, says: String)?
    /// It is gone: the film closes up, so the one before it comes into the gate, or the camera when none is left.
    func drop(_ id: UUID) {
        guard let i = frames.firstIndex(where: { $0.id == id }) else { return }
        var kept = frames; let roll = kept.remove(at: i).roll
        for j in i..<kept.count where kept[j].roll == roll { kept[j].number -= 1 }
        // One newer than the gate leaves without moving it.
        let to = CGFloat(frames.count - i) < wind.rounded() ? wind - 1 : wind
        if calm() { fill(kept); wind = min(to, CGFloat(kept.count)) } else { withAnimation(Film.wind) { fill(kept); wind = min(to, CGFloat(kept.count)) } }
    }
    @ObservationIgnored var develop: (ReelFrame, Int) async -> CGImage? = { _, _ in nil }     // with the long edge in pixels
    func see(_ id: UUID) async {
        guard let frame = frames.first(where: { $0.id == id && ($0.image == nil || $0.isQuick) }), let image = await develop(frame, 1200), let i = frames.firstIndex(where: { $0.id == id }) else { return }
        frames[i].image = image; frames[i].isQuick = false
        // Of a whole roll only the pictures near this one stay in memory, and the last, which is on the key.
        for j in frames.indices.dropLast() where abs(j - i) > 3 { frames[j].image = nil }
    }
    /// Its small picture, for the film's edge.
    func seeSmall(_ id: UUID) async {
        guard let frame = frames.first(where: { $0.id == id && $0.small == nil }), let image = await develop(frame, 320), let i = frames.firstIndex(where: { $0.id == id }) else { return }
        frames[i].small = image
    }
    // MARK: Into the canister

    /// Pictures running from the gate into the gallery's key, oldest first.
    private(set) var flights: [Flight] = []
    /// Counts the ones that have landed: the key takes each hit.
    private(set) var landings = 0
    /// The last clip's picture, on the key while filming is on; otherwise the key is the last photograph's.
    private(set) var clipFrame: CGImage?
    /// Turns the ring round the button on by a mark; 1 is a mark behind.
    private(set) var advance: CGFloat = 0
    /// What the key shows: nothing newer than what has reached it.
    var pocket: CGImage? { flights.first.map(\.before) ?? clipFrame ?? (films ? nil : frames.last?.image) }
    /// The newest clip in Photos, for the key.
    @ObservationIgnored var newestClip: () async -> CGImage? = { nil }
    /// `again`: the gallery may have deleted or changed it.
    func findClip(again: Bool = false) async {
        guard films, again || clipFrame == nil, clips?.isSaving != true else { return }
        let found = await newestClip()
        guard films, again || clipFrame == nil, flights.isEmpty, clips?.isSaving != true else { return }
        move(Motion.slide) { clipFrame = found }
    }

    private func fly(_ image: CGImage, before: CGImage?, isClip: Bool) {
        if calm() { if isClip { clipFrame = image }; return }
        flights.append(Flight(image: image, before: before, isClip: isClip, wait: isClip ? 0 : GlassMotion.shotTime * 0.4))
    }
    func land(_ id: UUID) {
        guard let i = flights.firstIndex(where: { $0.id == id }) else { return }
        let f = flights.remove(at: i)
        clipFrame = f.isClip ? f.image : nil
        landings += 1
        feel(.lockBump)
    }
    /// A clip has ended on this picture.
    func filmed(_ last: CGImage) { fly(last, before: newest, isClip: true) }
    /// What the key will show once all that is on its way has landed.
    private var newest: CGImage? { flights.last?.image ?? pocket }
    /// Nothing more is being saved: back at photographs, the clip's frame has been seen on the key and makes room.
    func clipsSaved() {
        Task {
            while !flights.isEmpty { try? await Task.sleep(for: .milliseconds(40)) }
            try? await Task.sleep(for: .seconds(1.2))
            if clips?.isSaving != true, !films { move(Motion.slide) { clipFrame = nil } }
        }
    }

    /// A photograph was taken: it runs into the canister, and the ring turns on by one.
    func took(_ shot: CaptureModel.Preview, number: Int, film: String) {
        let was = newest
        frames.append(ReelFrame(id: shot.id, roll: shot.roll, number: number, film: film, image: shot.image, isQuick: true))
        if frames.count > Self.kept { frames.removeFirst() }
        fly(shot.image, before: was, isClip: false)
        if wind > 0 { settle(wind: 0) }
        guard !calm() else { return }
        advance = 1
        Task {
            try? await Task.sleep(for: .milliseconds(50))      // drawn a mark behind once first, or there is nothing to move from
            withAnimation(Film.wind) { advance = 0 }
        }
    }
    /// The frame in the gate while wound back.
    var shown: ReelFrame? {
        let i = frames.count - Int(wind.rounded())
        return isWound && frames.indices.contains(i) ? frames[i] : nil
    }

    // MARK: Lenses

    @ObservationIgnored weak var camera: (any LensCamera)?
    private(set) var zoom = 1.0
    private(set) var lens: Lens?
    private(set) var isMacro = false
    /// Counts the changes of lens, for what must start again with each.
    private(set) var lensTurns = 0
    /// How many times nearer the last lens taken is, where that is another camera's picture; nil where the camera zooms by itself or is turned round.
    private(set) var nearer: Double?
    var backs: [Lens] { Lens.sorted(camera?.lenses ?? []).filter { !$0.front } }
    /// The widest the camera a clip is filmed with can show; nil on the front.
    private var leastWhileRolling: Double? { camera.flatMap { c in backs.first { $0.crop == 1 && $0.device == c.runs }?.zoom } }
    var hasMacro: Bool { camera?.macro != nil }

    func readLens() { lens = camera?.lens; zoom = lens?.zoom ?? 1; isMacro = false; nearer = nil; lensTurns += 1; clips?.look() }
    func choose(_ l: Lens) {
        guard let camera, isMacro || l != lens || zoom != l.zoom else { return }
        // A clip is one camera's from end to end: another lens is reached by zooming in, or not at all.
        if rolls {
            guard !l.front, l != camera.macro, let least = leastWhileRolling, l.zoom >= least else { return controls.refuse(ClipModel.filming) }
            feel(.fullStop)
            return move(Film.bead) { zoom(to: l.zoom, settled: true) }
        }
        feel(.fullStop)
        nearer = l.front || lens?.front != false || l.device == lens?.device ? nil : l.zoom / zoom
        camera.choose(l); clips?.look()
        move(Film.bead) { isMacro = l == camera.macro; lens = l; zoom = l.zoom; lensTurns += 1 }
    }
    func toggleMacro() {
        guard let macro = camera?.macro else { return }
        if isMacro { if let wide = Lens.nextBack(after: nil, in: backs) { choose(wide) } } else { choose(macro) }
    }
    func turnAround() {
        guard let camera, let next = lens?.front == true ? Lens.nextBack(after: nil, in: backs) : camera.lenses.first(where: \.front) else { return }
        choose(next)
    }
    /// Between two lenses; the camera that shows it best is taken when the finger lifts.
    func zoom(to z: Double, settled: Bool) {
        guard let camera, let low = backs.first?.zoom, let high = backs.last?.zoom, z.isFinite else { return }
        var z = min(max(z, rolls ? leastWhileRolling ?? low : low), high)
        if let near = backs.first(where: { abs(log2($0.zoom / z)) < 0.045 }) { z = near.zoom }          // a lens holds it a moment
        if z != zoom, let at = backs.first(where: { $0.zoom == z || ($0.zoom - z) * ($0.zoom - zoom) < 0 }) { feel(at.zoom == z ? .fullStop : .tick) }
        isMacro = false; zoom = z
        camera.zoom(to: z, settled: settled); clips?.look()
        if lens != camera.lens { lens = camera.lens }
        if settled { nearer = nil; lensTurns += 1 }
    }
    static func written(_ z: Double) -> String {
        let t = (z * 10).rounded() / 10
        return (t < 1 ? String(String(format: "%g", t).dropFirst()) : String(format: "%g", t)) + "×"
    }
    /// Where a zoom stands among the lenses (0 the first), and back.
    static func position(_ z: Double, among zooms: [Double]) -> Double {
        guard let next = zooms.firstIndex(where: { $0 > z }), next > 0 else { return z < (zooms.first ?? 0) ? 0 : Double(max(0, zooms.count - 1)) }
        return Double(next - 1) + log(z / zooms[next - 1]) / log(zooms[next] / zooms[next - 1])
    }
    static func zoom(at p: Double, among zooms: [Double]) -> Double {
        guard let first = zooms.first, let last = zooms.last else { return 1 }
        guard p > 0 else { return first }
        guard p < Double(zooms.count - 1) else { return last }
        let i = Int(p)
        return zooms[i] * pow(zooms[i + 1] / zooms[i], p - Double(i))
    }
}
