import AVFoundation
import LatitudeKit
import os
import SwiftUI

/// The six groups of a clip's bar: what only a moving picture has, then its light, colour and frame.
enum ClipTab: String, CaseIterable, BarGroup {
    case trim, speed, sound, light, colour, frame
    var title: String { rawValue.capitalized }
    var symbol: Mark {
        switch self { case .trim: .trim; case .speed: .pace; case .sound: .sound; case .light: .light; case .colour: .colour; case .frame: .crop }
    }
}

/// The edit under way, with its undo steps: one for each turn of a dial.
@MainActor @Observable final class ClipEditModel {
    private(set) var edit = ClipEdit()
    private(set) var saved = ClipEdit()
    private var undos: [ClipEdit] = []
    private var redos: [ClipEdit] = []
    private var from: ClipEdit?
    var changed: Bool { edit != saved }
    var canUndo: Bool { !undos.isEmpty }
    var canRedo: Bool { !redos.isEmpty }
    var turning: Bool { from != nil }

    func open(_ kept: ClipEdit) { edit = kept; saved = kept; undos = []; redos = []; from = nil }
    func begin() { if from == nil { from = edit } }
    func end() {
        guard let was = from else { return }
        from = nil
        if was != edit { undos.append(was); redos = [] }
    }
    /// Within a turn it is part of that step; alone it is a step of its own.
    func change(_ act: (inout ClipEdit) -> Void) {
        let alone = from == nil
        if alone { begin() }
        act(&edit)
        if alone { end() }
    }
    func undo() { end(); if let was = undos.popLast() { redos.append(edit); edit = was } }
    func redo() { end(); if let next = redos.popLast() { undos.append(edit); edit = next } }
}

/// One clip in the editor: the picture, its length of film to cut, and the photo editor's bar with a clip's own tools. The edit is kept
/// in Photos over what was filmed, so it can be taken up again, or taken off.
struct ClipEditor: View {
    let clip: Clip, library: PhotoLibrary, still: CGImage?
    /// True when something was saved.
    let onClose: (Bool) -> Void
    @State private var model = ClipEditModel()
    @State private var player = ClipPlayer()
    @State private var source: ClipSource?
    @State private var sound: AVAssetTrack?
    @State private var output = EditedPicture.output()
    @State private var tab: ClipTab?
    @State private var picked: [ClipTab: String] = [:]
    @State private var words: [String: Int] = [:]
    @State private var spin = DialSpin()
    @State private var comparing = false
    @State private var progress: Double?                 // saving
    @State private var job: Task<Void, Never>?
    @State private var failure: String?
    @State private var broken = false
    @State private var line: String?
    private var here: Bool { source != nil }        // the clip is open: its film, bar and keys come in
    @State private var hand = Preferences.hand
    @Environment(\.feel) private var feel
    @Environment(\.scenePhase) private var phase
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    init(clip: Clip, library: PhotoLibrary, still: CGImage? = nil, onClose: @escaping (Bool) -> Void) {
        self.still = still; self.clip = clip; self.library = library; self.onClose = onClose
        #if DEBUG
        // LAT2_EDITOR=trim, speed, … (debug builds) opens on that group.
        _tab = State(initialValue: ProcessInfo.processInfo.environment["LAT2_EDITOR"].flatMap(ClipTab.init))
        #endif
    }

    private var edit: ClipEdit { model.edit }
    private var length: Double { source?.seconds ?? 0 }
    private var ready: Bool { source != nil && progress == nil }

    var body: some View {
        // The insets come from a reader inside the safe area: one that ignores it reports zeros.
        GeometryReader { outer in
            let e = outer.safeAreaInsets
            GeometryReader { geo in
                let (fold, cutouts) = EditorScreen.reserved(geo)
                let resolve = { (aspect: CGFloat) in
                    EditorLayout.resolve(size: geo.size, safe: Insets(top: e.top, left: e.leading, bottom: e.bottom, right: e.trailing), fold: fold, cutouts: cutouts, pictureAspect: aspect, hand: hand)
                }
                // The whole room for a picture: as wide as the widest, as tall as the tallest.
                let layout = resolve(100), tall = resolve(0.01).picture
                screen(layout, room: CGRect(x: layout.picture.minX, y: tall.minY, width: layout.picture.width, height: tall.height))
                    .animation(Motion.of(Liquid.frame, reduceMotion), value: layout)
            }
            .ignoresSafeArea()
        }
        .background(Color.black.ignoresSafeArea())
        .tint(.accent)
        .task { await open() }
        .onChange(of: model.edit) { old, new in follow(old, new) }
        .onChange(of: tab) { spin.finish(); model.end() }
        .onChange(of: phase) { _, now in if now != .active { player.pause() } }
        .onDisappear { job?.cancel(); player.close() }
        .task(id: line) { if line != nil { try? await Task.sleep(for: .seconds(2.6)); if !Task.isCancelled { line = nil } } }
        .alert(failure ?? "", isPresented: Binding(get: { failure != nil }, set: { if !$0 { failure = nil } })) { Button("OK", role: .cancel) {} }
        .persistentSystemOverlays(.hidden)
    }

    // MARK: The clip

    private func open() async {
        guard source == nil else { return }
        do {
            let (asset, kept) = try await library.original(clip.id), made = try await ClipSource(asset)
            let item = AVPlayerItem(asset: made.asset)
            model.open(kept.flatMap { try? JSONDecoder().decode(ClipEdit.self, from: $0) } ?? ClipEdit())
            item.add(output)
            item.audioTimePitchAlgorithm = .spectral
            sound = try await made.asset.loadTracks(withMediaType: .audio).first
            guard !Task.isCancelled else { return }
            player.loops = true
            player.show(item, length: made.seconds)
            source = made
            if made.kind.isLog { tab = .trim; say("Log is kept as filmed: trim it here, colour it on your computer.") }
            feel(.lockBump)
            hold()
            player.seek(model.edit.kept(of: made.seconds).lowerBound)
        } catch { if !Task.isCancelled { broken = true } }
    }

    /// Length, speed and sound as the player has them.
    private func hold() {
        player.bounds = edit.kept(of: length); player.speed = edit.speed
        player.player.currentItem?.audioMix = edit.mix(sound, over: edit.kept(of: length), rate: edit.speed)
    }

    private func follow(_ old: ClipEdit, _ new: ClipEdit) {
        guard source != nil else { return }
        hold()
        let a = old.kept(of: length), b = new.kept(of: length)
        // An end being cut shows the frame it is cut at.
        if a.lowerBound != b.lowerBound { player.pause(); player.seek(b.lowerBound) }
        else if a.upperBound != b.upperBound { player.pause(); player.seek(b.upperBound - 0.04) }
    }

    private func save() {
        guard ready, let source else { return }
        guard model.changed else { return onClose(false) }
        spin.finish(); model.end(); player.pause()
        let edit = model.edit
        progress = 0
        job = Task {
            let file = URL.temporaryDirectory.appendingPathComponent("edit-\(UUID().uuidString).mov")
            defer { try? FileManager.default.removeItem(at: file); progress = nil }
            do {
                if edit == ClipEdit() { try await library.revert(clip: clip.id) } else {
                    try await source.write(edit, to: file) { if progress != nil { progress = $0 } }
                    try Task.checkCancellation()
                    try await library.replace(clip: clip.id, movie: file, edit: JSONEncoder().encode(edit))
                }
                feel(.shutterSnap)
                onClose(true)
            } catch {
                guard !Task.isCancelled else { return }
                Logger(subsystem: "com.latitude.cam.two", category: "clips").error("a clip's edit was not saved: \(error, privacy: .public)")
                feel(.refused)
                failure = error as? LibraryError == .refused ? "Photos access is off, so the edit could not be saved. Turn it on in iPhone Settings." : "The edit could not be saved. The clip is as it was."
            }
        }
    }

    // MARK: Layout

    private func screen(_ layout: EditorLayout, room: CGRect) -> some View {
        let all = source != nil ? items : [], now = all.first { $0.id == tab.flatMap { picked[$0] } } ?? all.first
        let i = now.map { min(words[$0.id] ?? 0, max(0, $0.parts.count - 1)) } ?? 0, part = now.flatMap { $0.parts.indices.contains(i) ? $0.parts[i] : nil }
        let film = CGRect(x: room.minX + max(12, (room.width - 640) / 2), y: room.maxY - ClipStrip.height - 6, width: min(640, room.width - 24), height: ClipStrip.height)
        return ZStack(alignment: .topLeading) {
            picture(part, all, now, in: CGSize(width: room.width, height: max(0, film.minY - 14 - room.minY))).place(CGRect(x: room.minX, y: room.minY, width: room.width, height: film.minY - 14 - room.minY))
            ClipStrip(asset: source?.asset, length: length, seconds: player.seconds, seek: { player.pause(); player.seek($0) }, trim: source != nil ? trim : nil)
                .disabled(!ready).arrives(here, from: CGSize(width: 0, height: 60)).place(film)
            if tab != nil, source != nil {
                ToolWords(item: now, part: i, pick: { n in if let now { words[now.id] = n } }, side: layout.standing ? (layout.words.midX < layout.strip.midX ? .trailing : .leading) : nil)
                    .disabled(!ready).place(layout.words).transition(.opacity)
                ToolStrip(items: all, selected: now?.id ?? "", choose: { id in if let tab { spin.finish(); picked[tab] = id } }, rolling: { _ in }, standing: layout.standing)
                    .id(tab).modifier(Quiet(spin: spin)).disabled(!ready).place(layout.strip)
                    .transition(.asymmetric(insertion: .identity, removal: reduceMotion ? .opacity : .offset(x: -70).combined(with: .opacity)))
            }
            // iOS shows Log flat and exports it lighter than that: only a cut, which copies the frames, leaves it as it was.
            LiquidBar(tabs: source?.kind.isLog == true ? [.trim] : ClipTab.allCases, tab: tab, inside: false, item: now, part: part, spin: spin,
                      side: BarSide(mark: player.isPlaying ? .pause : .play, name: player.isPlaying ? "Pause" : "Play", hint: "Plays what is kept.", lit: player.isPlaying) { player.toggle() },
                      changed: Set(ClipTab.allCases.filter(isChanged)), rise: EditorScreen.rise(layout), standing: layout.standing) { to in
                withAnimation(Motion.of(Liquid.open, reduceMotion)) { tab = to }
                if to == .sound, sound == nil { say("This clip has no sound.") }
            }
            .disabled(!ready).arrives(here, from: layout.standing ? CGSize(width: layout.bar.midX < room.midX ? -90 : 90, height: 0) : CGSize(width: 0, height: 90)).place(layout.bar)
            EditorKeys(standing: layout.standing, ready: ready, saving: progress != nil, canSave: ready, canClose: true, asks: model.changed, keeps: "The clip stays as it was.",
                       canUndo: model.canUndo, canRedo: model.canRedo, undo: { spin.finish(); model.undo() }, redo: { spin.finish(); model.redo() }, close: { job?.cancel(); onClose(false) }, done: save)
                .modifier(Quiet(spin: spin)).place(layout.keys)
        }
        .animation(Motion.of(Liquid.open, reduceMotion), value: tab)
        .animation(Motion.of(Liquid.key, reduceMotion), value: line)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    private func picture(_ part: BarPart?, _ all: [BarItem], _ now: BarItem?, in room: CGSize) -> some View {
        let size = source.map { edit.size(of: $0.size) } ?? clip.size, aspect = size.width > 0 && size.height > 0 ? size.width / size.height : 1
        let tall = min(room.width / aspect, room.height)
        return ZStack {
            if let source {
                EditedPicture(output: output, stands: source.stands, edit: comparing ? edit.framing : edit)
                PhotoTouch(spin: spin, dial: ready ? part?.dial : nil, hold: { comparing = $0 }, step: { d in
                    guard let tab, let now, let i = all.firstIndex(where: { $0.id == now.id }), all.indices.contains(i + d) else { return }
                    feel(.tick); picked[tab] = all[i + d].id
                }, tap: { _, _ in if ready { feel(.keyClick); player.toggle() } })
            } else if broken {
                Text("This clip could not be opened. If it is in iCloud, check the connection.").font(.system(size: 15)).foregroundStyle(GalleryStyle.labelColour).multilineTextAlignment(.center).padding(20)
            } else { Poster(clip: clip, library: library, still: still); ProgressView().tint(.white) }
        }
        .frame(width: tall * aspect, height: tall).animation(Motion.of(Liquid.frame, reduceMotion), value: edit.shape)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .modifier(Swing(turns: edit.turns, mirrored: edit.mirrored, aspect: aspect))
        .modifier(Leaning(spin: spin, on: tab != .frame))
        .scaleEffect(progress != nil && !reduceMotion ? 0.93 : 1).animation(Motion.of(Liquid.frame, reduceMotion), value: progress != nil)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .overlay(alignment: .bottom) {
            let said = progress.map { "Saving, \(Int($0 * 100))%" } ?? (comparing ? "As filmed" : line)
            if let said {
                Text(said).font(.system(size: 15, weight: .semibold)).monospacedDigit().foregroundStyle(.white).padding(.horizontal, 16).padding(.vertical, 10)
                    .glassEffect(.regular, in: .capsule).padding(12).allowsHitTesting(false)
                    .transition(reduceMotion ? .opacity : .offset(y: 14).combined(with: .opacity))
            }
        }
    }

    private func say(_ s: String) { line = s; AccessibilityNotification.Announcement(s).post() }

    // MARK: Tools

    private var trim: ClipStrip.Trim {
        ClipStrip.Trim(kept: edit.kept(of: length), begin: { spin.finish(); model.begin() }, start: cut(start:), finish: cut(end:), end: model.end)
    }
    /// Each end stops short of the other.
    private func cut(start s: Double) { let high = edit.kept(of: length).upperBound; model.change { $0.start = min(max(0, s), max(0, high - ClipEdit.least)) } }
    private func cut(end s: Double) { let low = edit.kept(of: length).lowerBound; model.change { $0.end = s >= length ? nil : max(s, low + ClipEdit.least) } }

    private func isChanged(_ t: ClipTab) -> Bool {
        let a = edit, b = ClipEdit()
        return switch t {
        case .trim: a.start != b.start || a.end != b.end
        case .speed: a.speed != b.speed
        case .sound: !a.keepsSound
        case .light: [a.exposure, a.contrast, a.highlights, a.shadows].contains { $0 != 0 }
        case .colour: [a.warmth, a.tint, a.saturation].contains { $0 != 0 }
        case .frame: a.turns % 4 != 0 || a.mirrored || a.shape != b.shape || a.zoom != 1
        }
    }

    private var items: [BarItem] {
        switch tab {
        case .trim?:
            let k = edit.kept(of: length)
            return [BarItem(id: "Start", label: "Start", icon: .mark(.cutStart), parts: [BarPart(label: "Start", dial: time("Start", k.lowerBound, home: 0) { cut(start: $0) })], changed: edit.start != 0),
                    BarItem(id: "End", label: "End", icon: .mark(.cutEnd), parts: [BarPart(label: "End", dial: time("End", k.upperBound, home: length) { cut(end: $0) })], changed: edit.end != nil)]
        case .speed?:
            let i = ClipEdit.speeds.firstIndex(of: edit.speed) ?? 2
            let d = Dial.list("Speed", ["¼×", "½×", "1×", "2×", "4×"], at: i, home: 2, begin: model.begin, end: model.end, isLive: { model.turning }) { j in if ClipEdit.speeds[j] != edit.speed { model.change { $0.speed = ClipEdit.speeds[j] } } }
            return [BarItem(id: "Speed", label: "Speed", icon: .mark(.pace), parts: [BarPart(label: "Speed", dial: d)], changed: edit.speed != 1)]
        case .sound?:
            guard sound != nil else { return [BarItem(id: "Volume", label: "No sound", icon: .mark(.sound), enabled: false, hint: "This clip has no sound.", word: "No sound")] }
            return [tool("Volume", .mark(.sound), \.volume, 0...1, home: 1),
                    tool("Fade in", .mark(.fadeIn), \.fadeIn, 0...3) { String(format: "%.1f s", $0) },
                    tool("Fade out", .mark(.fadeOut), \.fadeOut, 0...3) { String(format: "%.1f s", $0) }]
        case .light?:
            return [tool("Exposure", .glyph(.exposure, edit.exposure / 2), \.exposure, -2...2) { $0 == 0 ? "0" : String(format: "%+.1f", $0) },
                    tool("Contrast", .glyph(.contrast, edit.contrast), \.contrast), tool("Highlights", .glyph(.highlights, edit.highlights), \.highlights), tool("Shadows", .glyph(.shadows, edit.shadows), \.shadows)]
        case .colour?:
            return [tool("Warmth", .glyph(.temperature, edit.warmth), \.warmth), tool("Tint", .glyph(.tint, edit.tint), \.tint), tool("Saturation", .glyph(.saturation, edit.saturation), \.saturation)]
        case .frame?:
            let shapes = ClipEdit.Shape.allCases, own = source.map { $0.size.width / $0.size.height } ?? 1
            let shape = Dial.list("Shape", shapes.map(\.name), at: shapes.firstIndex(of: edit.shape) ?? 0, begin: model.begin, end: model.end, isLive: { model.turning }) { j in if shapes[j] != edit.shape { model.change { $0.shape = shapes[j] } } }
            let zoom = [("Zoom", dial("Zoom", \.zoom, 1...4, home: 1) { String(format: "%.1f×", $0) }), ("Across", dial("Across", \.across, -1...1)), ("Up", dial("Up", \.up, -1...1))]
            return [BarItem(id: "Shape", label: "Shape", icon: .glyph(.shape, edit.shape.ratio ?? (edit.turns % 2 == 0 ? own : 1 / own)), parts: [BarPart(label: "Shape", dial: shape)], changed: edit.shape != .whole),
                    BarItem(id: "Zoom", label: "Zoom", icon: .mark(.find), parts: zoom.map { BarPart(label: $0.0, dial: $0.1, on: $0.1.changed) }, changed: edit.zoom != 1),
                    BarItem(id: "Turn", label: "Turn", icon: .mark(.rotate), changed: edit.turns % 4 != 0, value: "\(edit.turns % 4 * 90) degrees") { model.change { $0.turns = ($0.turns + 1) % 4 } },
                    BarItem(id: "Mirror", label: "Mirror", icon: .mark(.flip), changed: edit.mirrored, value: edit.mirrored ? "On" : "Off") { model.change { $0.mirror() } }]
        case nil: return []
        }
    }

    private func tool(_ name: String, _ icon: BarItem.Icon, _ key: WritableKeyPath<ClipEdit, Double>, _ range: ClosedRange<Double> = -1...1, home: Double = 0, _ read: ((Double) -> String)? = nil) -> BarItem {
        let d = dial(name, key, range, home: home, read)
        return BarItem(id: name, label: name, icon: icon, parts: [BarPart(label: name, dial: d)], changed: d.changed)
    }
    private func dial(_ name: String, _ key: WritableKeyPath<ClipEdit, Double>, _ range: ClosedRange<Double>, home: Double = 0, _ read: ((Double) -> String)? = nil) -> Dial {
        let v = edit[keyPath: key], span = range.upperBound - range.lowerBound
        // Hundredths of the range's own hundred: what the figure shows is what is set.
        func set(_ x: Double) { let x = min(range.upperBound, max(range.lowerBound, (x * 100).rounded() / 100)); if x != edit[keyPath: key] { model.change { $0[keyPath: key] = x } } }
        return Dial(label: name, readout: read?(v) ?? "\(Int((v * 100).rounded()))", position: (v - range.lowerBound) / span, origin: (home - range.lowerBound) / span,
                    begin: model.begin, move: { set(range.lowerBound + $0 * span) }, end: model.end, reset: { model.end(); set(home) }, adjust: { set(v + Double($0) * span / 20) },
                    changed: v != home, isLive: { model.turning })
    }
    /// An end of the clip, to a hundredth of a second.
    private func time(_ name: String, _ v: Double, home: Double, _ cut: @escaping (Double) -> Void) -> Dial {
        let long = max(length, 0.01)
        return Dial(label: name, readout: Self.written(v), position: v / long, origin: home / long, begin: model.begin, move: { cut($0 * long) }, end: model.end, reset: { model.end(); cut(home) },
                    adjust: { cut(v + Double($0) * 0.5) }, changed: abs(v - home) > 0.005, isLive: { model.turning }, run: min(3000, max(500, long * 60)))
    }
    /// "0:07.25".
    static func written(_ s: Double) -> String { let c = Int((s * 100).rounded()); return String(format: "%d:%02d.%02d", c / 6000, c / 100 % 60, c % 100) }
}
