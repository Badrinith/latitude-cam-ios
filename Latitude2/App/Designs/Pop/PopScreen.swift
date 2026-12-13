import LatitudeKit
import SwiftUI

/// Pop, "the instant toy": a cream plastic camera. Three chunky keys (film, shutter, Pro), a flap of two thumbwheels for exposure,
/// film as a drawer of cartridge packs, and the last shot as a print coming up out of the slot under the finder.
struct PopScreen: View {
    let deck: CameraDeck
    @State private var flapOpen = false
    @State private var drawer = false
    @State private var recent: CaptureModel.Preview?   // the print: up, then kept a moment after it goes
    @State private var printUp = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let l = PopLayout.resolve(size: deck.size, safe: deck.safe, hand: deck.hand, flapOpen: flapOpen)
        let c = deck.controls
        ZStack(alignment: .topLeading) {
            LinearGradient(colors: [Pop.cream, Color(hex: 0xF3EAD6), Color(hex: 0xE6D9BF)], startPoint: .topLeading, endPoint: .bottomTrailing)
                .frame(width: deck.size.width, height: deck.size.height)
                .accessibilityHidden(true)
            finder(l)
            key(l.settings, face: Pop.cream, edge: Pop.creamEdge, label: "Settings", action: deck.openSettings) {
                Image(systemName: "gearshape.fill").font(.system(size: 20, weight: .bold))
            }
            key(l.gallery, face: Pop.cream, edge: Pop.creamEdge, label: "Photos", action: deck.openGallery) {
                Image(systemName: "photo.on.rectangle").font(.system(size: 20, weight: .bold))
            }
            lensKey.place(l.lens)
            flapTab.place(l.flap)
            filmKey.place(l.film)
            PopShutter(controls: c).place(l.shutter)
            proKey.place(l.pro)
            if c.isPro {
                key(l.reset, face: Pop.cream, edge: Pop.creamEdge, label: ControlsModel.resetSentence, clicks: false,   // the reset plays its own click
                    action: { c.resetToAutomatic() }) {
                    Image(systemName: "arrow.counterclockwise").font(.system(size: 20, weight: .bold))
                }
                .accessibilityHint("Sets every key back to automatic.")
            }
            if flapOpen {
                Leaf { flap(l) }.transition(reduceMotion ? .opacity : .move(edge: .bottom).combined(with: .opacity))
            }
            PopSticker(controls: c).place(CGRect(x: l.picture.minX + 12, y: l.picture.minY + 12, width: l.picture.width - 24, height: 64))
            printOut(l)
            if drawer {
                Color.black.opacity(0.25)
                    .frame(width: deck.size.width, height: deck.size.height)
                    .contentShape(.rect)
                    .onTapGesture { close() }
                    .accessibilityHidden(true)
                filmDrawer.place(CGRect(x: deck.safe.left + 8, y: l.gallery.maxY - 176, width: deck.size.width - deck.safe.left - deck.safe.right - 16,
                                        height: 176))
                    .transition(reduceMotion ? .opacity : .move(edge: .bottom).combined(with: .opacity))
            }
        }
        .foregroundStyle(Pop.ink)
        .frame(width: deck.size.width, height: deck.size.height, alignment: .topLeading)
        // Pop's print stays up for 5 s, longer than the 2 s quick preview, so it can be reached; the next shot tucks it away at once.
        .onChange(of: deck.preview?.shot?.id) { _, _ in
            guard let shot = deck.preview?.shot else { return }
            recent = shot
            withAnimation(reduceMotion ? nil : .easeOut(duration: 0.4)) { printUp = true }
            Task {
                try? await Task.sleep(for: .seconds(Self.printSeconds))
                guard recent?.id == shot.id else { return }
                withAnimation(reduceMotion ? nil : .easeOut(duration: 0.4)) { printUp = false }
                try? await Task.sleep(for: .seconds(Self.printGrace))
                if recent?.id == shot.id { recent = nil }
            }
        }
        .onChange(of: deck.controls.shots) { tuck() }
    }

    static let printSeconds = 5.0   // the print is up
    static let printGrace = 1.5     // and its spot still opens it after it goes

    private func tuck() { printUp = false; recent = nil }

    // MARK: - The finder

    /// The picture in a dark rounded rim on a cream ledge, with the print slot under it.
    private func finder(_ l: PopLayout) -> some View {
        let p = l.picture
        return ZStack(alignment: .topLeading) {
            RoundedRectangle(cornerRadius: 30)
                .fill(LinearGradient(colors: [Color(hex: 0x3A332D), Color(hex: 0x1D1916)], startPoint: .top, endPoint: .bottom))
                .shadow(color: Color(hex: 0xCDBF9F), radius: 0, y: 5)
                .shadow(color: Color(hex: 0x5A461E).opacity(0.35), radius: 12, y: 12)
                .place(p.insetBy(dx: -8, dy: -8))
                .accessibilityHidden(true)
            deck.picture
                .frame(width: p.width, height: p.height)
                .clipShape(.rect(cornerRadius: 22))
                .offset(x: p.minX, y: p.minY)
            Capsule().fill(Pop.recess)
                .overlay(Capsule().stroke(Pop.cream.opacity(0.8), lineWidth: 1).offset(y: 1.5))
                .place(CGRect(x: p.midX - p.width * 0.4, y: p.maxY + 17, width: p.width * 0.8, height: 8))
                .accessibilityHidden(true)
        }
    }

    /// The last shot, coming up out of the slot as a print at the picture's foot; a tap opens it in the gallery. For a moment after it
    /// goes, its spot still opens it: a tap aimed at a print just leaving (no longer hit-tested) would otherwise land on the picture,
    /// focus there and leave the focus mark where the print was.
    @ViewBuilder private func printOut(_ l: PopLayout) -> some View {
        if let shot = recent, !printUp {
            Color.clear.contentShape(.rect)
                .onTapGesture { tuck(); deck.openShot(shot) }
                .accessibilityHidden(true)
                .place(l.print)
        }
        if let shot = recent, printUp {
            Button { tuck(); deck.openShot(shot) } label: {
                VStack(spacing: 0) {
                    Image(decorative: shot.image, scale: 1).resizable().interpolation(.medium).scaledToFill()
                        .frame(width: 54, height: 54).clipped()
                        .padding(.top, 5)
                    Spacer(minLength: 0)
                }
                .frame(width: l.print.width, height: l.print.height)
                .background(LinearGradient(colors: [Color(hex: 0xFFFDF7), Color(hex: 0xF2ECDF)], startPoint: .top, endPoint: .bottom),
                            in: .rect(cornerRadius: 3))
                .shadow(color: Color(hex: 0x3C2D0F).opacity(0.5), radius: 10, y: 8)
                .rotationEffect(.degrees(deck.hand == .right ? 2 : -2))
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Last photo")
            .accessibilityHint("Opens it in the gallery")
            .place(l.print)
            .transition(reduceMotion ? .opacity : .move(edge: .bottom).combined(with: .opacity))
        }
    }

    // MARK: - Keys

    private func key<Label: View>(_ rect: CGRect, face: Color, edge: Color, label: String, clicks: Bool = true, action: @escaping () -> Void,
                                  @ViewBuilder content: () -> Label) -> some View {
        Button(action: action) { content() }
            .buttonStyle(PopKey(face: face, edge: edge, shape: Circle()) { if clicks { deck.controls.press() } })
            .accessibilityLabel(label)
            .accessibilityShowsLargeContentViewer { Text(label) }
            .place(rect)
    }

    /// The film key: the loaded film as a cartridge pack, with the frame. A tap opens the drawer of packs.
    private var filmKey: some View {
        let frame = deck.capture.flatMap { cap in cap.roll.map { "FRAME " + $0.frameLabel(cap.frame) } } ?? ""
        return Button { drawer = true } label: { PackFace(stock: deck.film, line: frame, size: 13) }
            .buttonStyle(PopKey(face: Pop.pack(deck.film.family).face, edge: Pop.pack(deck.film.family).edge,
                                shape: RoundedRectangle(cornerRadius: 18)) { deck.controls.press() })
            .accessibilityElement(children: .ignore)
            .accessibilityAddTraits(.isButton)
            .accessibilityLabel("Film")
            .accessibilityValue(deck.film.name + (frame.isEmpty ? "" : ", " + frame.lowercased()))
            .accessibilityHint("Opens the film packs. Swipe up or down to change film.")
            .accessibilityAction { drawer = true }
            .accessibilityAdjustableAction { direction in
                switch direction { case .increment: deck.stepFilm(1); case .decrement: deck.stepFilm(-1); @unknown default: break }
            }
            .accessibilityActions { Button("All films") { deck.openFilmSheet() } }
            .accessibilityShowsLargeContentViewer { Text(deck.film.name) }
    }

    /// Auto or Pro, with its A/M switch.
    private var proKey: some View {
        let pro = deck.controls.isPro
        return Button {
            withAnimation(reduceMotion ? nil : .spring(duration: 0.4, bounce: 0.2)) { deck.setPro(!pro) }
        } label: {
            VStack(spacing: 8) {
                Text(pro ? "PRO" : "AUTO").font(.system(size: 16, weight: .black, design: .rounded))
                ZStack(alignment: pro ? .trailing : .leading) {
                    Capsule().fill(Pop.recess).frame(width: 52, height: 24)
                    Text(pro ? "M" : "A").font(.system(size: 11, weight: .black, design: .rounded)).foregroundStyle(Pop.cream)
                        .frame(width: 26, height: 18).background(pro ? Pop.accent : Pop.teal, in: .capsule).padding(3)
                }
            }
            .dynamicTypeSize(...DynamicTypeSize.large)
        }
        .buttonStyle(PopKey(face: pro ? Color(hex: 0xFFB48F) : Pop.cream, edge: pro ? Color(hex: 0xA8380A) : Pop.creamEdge,
                            shape: RoundedRectangle(cornerRadius: 18)) { deck.controls.press() })
        .accessibilityLabel("Pro controls")
        .accessibilityValue(pro ? "on" : "off, automatic")
        .accessibilityHint("Shows the manual controls on the wheels. Off, the camera sets exposure, focus and white balance itself.")
        .accessibilityShowsLargeContentViewer { Text(pro ? "PRO" : "AUTO") }
    }

    /// The lens turret: the lens in use; a tap turns to the next, round every lens and the front camera.
    private var lensKey: some View {
        Button { deck.stepLens(1) } label: {
            Group {
                if deck.lens?.front == true { Image(systemName: "arrow.triangle.2.circlepath.camera").font(.system(size: 18, weight: .bold)) }
                else { Text(deck.lens?.label ?? "1×").font(.system(size: 15, weight: .black, design: .rounded)).lineLimit(1).minimumScaleFactor(0.6) }
            }
            .foregroundStyle(Pop.cream)
            .dynamicTypeSize(...DynamicTypeSize.large)
        }
        .buttonStyle(PopKey(face: Pop.teal, edge: Color(hex: 0x0B5F5A), shape: Circle()) { deck.controls.press() })
        .accessibilityLabel("Lens")
        .accessibilityValue(deck.lens?.spoken ?? "")
        .accessibilityHint("Turns to the next lens. Swipe up or down for every lens, the front camera too.")
        .accessibilityAdjustableAction { direction in
            switch direction { case .increment: deck.stepLens(1); case .decrement: deck.stepLens(-1); @unknown default: break }
        }
        .accessibilityShowsLargeContentViewer { Text(deck.lens?.spoken ?? "Lens") }
    }

    /// Opens and closes the flap of wheels.
    private var flapTab: some View {
        Button {
            withAnimation(reduceMotion ? nil : .spring(duration: 0.4, bounce: 0.15)) { flapOpen.toggle() }
        } label: {
            HStack(spacing: 6) {
                Image(systemName: "sun.max.fill").font(.system(size: 16, weight: .bold))
                Text("LIGHT").font(.system(size: 15, weight: .black, design: .rounded))
                Image(systemName: flapOpen ? "chevron.down" : "chevron.up").font(.system(size: 12, weight: .black))
            }
            .lineLimit(1).minimumScaleFactor(0.7)
            .dynamicTypeSize(...DynamicTypeSize.large)
        }
        .buttonStyle(PopKey(face: Pop.yellow, edge: Color(hex: 0xB8860F), shape: Capsule()) { deck.controls.press() })
        .accessibilityLabel("Exposure wheels")
        .accessibilityInputLabels(["Light", "Exposure wheels"])   // the hint says "Tap LIGHT"
        .accessibilityValue(flapOpen ? "open" : "closed")
        .accessibilityShowsLargeContentViewer { Text("Exposure wheels") }
    }

    // MARK: - The flap

    /// Two thumbwheels in a dark recess. Auto: the left sets exposure compensation and the right rests. Pro: the left turns the lit
    /// key, the right chooses which key is lit, in the dial's order (aperture only on a lens whose aperture varies).
    private func flap(_ l: PopLayout) -> some View {
        let c = deck.controls, keys = c.proKeys(Self.proKeys), lit = keys.contains(c.dial.lit) ? c.dial.lit : .shutter, face = c.keys[lit.rawValue]
        let panel = l.wheelLeft.union(l.wheelRight).insetBy(dx: -10, dy: -10)
        return ZStack(alignment: .topLeading) {
            RoundedRectangle(cornerRadius: 24)
                .fill(LinearGradient(colors: [Color(hex: 0x2E2823), Pop.recess], startPoint: .top, endPoint: .bottom))
                .overlay(RoundedRectangle(cornerRadius: 24).stroke(.black.opacity(0.6), lineWidth: 4).blur(radius: 3).clipShape(.rect(cornerRadius: 24)))
                .place(panel)
                .accessibilityHidden(true)
            if c.isPro {
                Thumbwheel(title: face.name, value: face.value, spoken: ControlStyle.fullName(face.name),
                           spokenValue: [ControlStyle.spoken(face.value, focus: face.name == "FOCUS"), ControlStyle.spoken(face.mark)]
                               .compactMap { $0 }.joined(separator: ", "),
                           hot: true, pitch: 24) { by in if c.dial.lit != lit { c.light(lit) }; c.step(by) }
                    .place(l.wheelLeft)
                Thumbwheel(title: "KEY", value: face.name, spoken: "Key", spokenValue: ControlStyle.fullName(face.name), hot: false, pitch: 36) { by in
                    let to = (keys.firstIndex(of: lit) ?? 0) + by
                    guard keys.indices.contains(to) else { return c.wall() }
                    c.light(keys[to])
                }
                .place(l.wheelRight)
            } else {
                Thumbwheel(title: "LIGHT", value: c.biasLabel, spoken: "Exposure compensation", spokenValue: c.biasLabel,
                           hot: c.bias != 0, pitch: 24) { c.nudgeBias($0) }
                    .place(l.wheelLeft)
                Thumbwheel(title: "PRO ONLY", value: "AUTO", spoken: "", spokenValue: "", hot: false, pitch: 36) { _ in }
                    .opacity(0.4).allowsHitTesting(false).accessibilityHidden(true)
                    .place(l.wheelRight)
            }
        }
    }

    /// The keys the KEY wheel turns through, in the dial's order; aperture only where the lens's varies (`ControlsModel.proKeys`).
    static let proKeys = ControlKey.allCases

    // MARK: - The film drawer

    /// Every film as a cartridge pack, in `FilmStock.all`'s order, the loaded one lifted; a tap loads one. The last pack opens the
    /// full film sheet.
    private var filmDrawer: some View {
        let all = FilmStock.all, at = all.firstIndex { $0.id == deck.film.id } ?? 0
        return VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text("FILM PACKS").font(.system(size: 12, weight: .black, design: .rounded)).tracking(1.4).foregroundStyle(Color(hex: 0xB9AD90))
                Spacer()
                Button("Done") { close() }
                    .font(.system(size: 15, weight: .heavy, design: .rounded)).foregroundStyle(Pop.cream)
                    .frame(minWidth: 44, minHeight: 44)
            }
            .padding(.horizontal, 16)
            ScrollViewReader { reader in
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 12) {
                        ForEach(Array(all.enumerated()), id: \.element.id) { i, stock in
                            let p = Pop.pack(stock.family), on = i == at
                            Button { if !on { deck.stepFilm(i - at) }; close() } label: {
                                PackFace(stock: stock, line: on ? "LOADED" : stock.family.rawValue.uppercased(), size: 12)
                            }
                            .buttonStyle(PopKey(face: p.face, edge: p.edge, shape: RoundedRectangle(cornerRadius: 16), ring: on) { deck.controls.press() })
                            .frame(width: 86, height: 96)
                            .offset(y: on ? -10 : 0)
                            .id(stock.id)
                            .accessibilityLabel(stock.name)
                            .accessibilityValue(on ? "loaded" : stock.character)
                            .accessibilityAddTraits(on ? .isSelected : [])
                        }
                        Button { close(); deck.openFilmSheet() } label: {
                            VStack(spacing: 6) {
                                Image(systemName: "square.grid.2x2.fill").font(.system(size: 20, weight: .bold))
                                Text("All films").font(.system(size: 13, weight: .black, design: .rounded))
                            }
                            .dynamicTypeSize(...DynamicTypeSize.large)
                        }
                        .buttonStyle(PopKey(face: Pop.cream, edge: Pop.creamEdge, shape: RoundedRectangle(cornerRadius: 16)) { deck.controls.press() })
                        .frame(width: 86, height: 96)
                        .accessibilityHint("Opens the film sheet.")
                    }
                    .padding(.horizontal, 16).padding(.top, 14).padding(.bottom, 10)
                }
                .onAppear { reader.scrollTo(deck.film.id, anchor: .center) }
            }
        }
        .padding(.top, 6)
        .background(LinearGradient(colors: [Color(hex: 0x2E2823), Pop.recess], startPoint: .top, endPoint: .bottom),
                    in: UnevenRoundedRectangle(topLeadingRadius: 30, bottomLeadingRadius: 44, bottomTrailingRadius: 44, topTrailingRadius: 30))
        .accessibilityElement(children: .contain)
        .accessibilityAddTraits(.isModal)
        .accessibilityAction(.escape) { close() }
    }

    private func close() { withAnimation(reduceMotion ? nil : .smooth(duration: 0.3)) { drawer = false } }
}

/// Pop's colours: ink on cream, the orange accent, teal, a sunny yellow and the dark recess of the flap and drawer.
enum Pop {
    static let ink = Color(hex: 0x2B2622), cream = Color(hex: 0xFFFAF0), creamEdge = Color(hex: 0xBFB294)
    static let accent = Color(hex: 0xFF7A3D), teal = Color(hex: 0x1FA39A), yellow = Color(hex: 0xFFC93C), recess = Color(hex: 0x1A1613)

    /// A cartridge's plastic for each family of film: its face, its edge and the ink that reads on it.
    static func pack(_ family: FilmFamily) -> (face: Color, edge: Color, ink: Color) {
        switch family {
        case .negative: (Color(hex: 0xFF8D57), Color(hex: 0xA8380A), ink)
        case .cinema: (Color(hex: 0x3D3A8C), Color(hex: 0x1F1D55), Color(hex: 0xFFD76A))
        case .slide: (Color(hex: 0x5FD6CC), Color(hex: 0x2F8F88), ink)
        case .blackAndWhite: (Color(hex: 0xF3ECDC), Color(hex: 0xA89A7A), ink)
        case .instant: (yellow, Color(hex: 0xB8860F), ink)
        }
    }
}

/// A chunky toy key: a coloured face on a darker edge that shows beneath it; pressed, the face sinks onto the edge, and `onPress`
/// fires as the finger lands. `ring` draws the cream ring of a chosen pack.
private struct PopKey<S: Shape>: ButtonStyle {
    let face: Color, edge: Color, shape: S
    var ring = false
    var onPress: () -> Void = {}
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    private let depth: CGFloat = 6

    func makeBody(configuration: Configuration) -> some View {
        let down = configuration.isPressed
        configuration.label
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background {
                shape.fill(face)
                    .overlay(shape.stroke(LinearGradient(colors: [.white.opacity(0.55), .clear], startPoint: .top, endPoint: .center), lineWidth: 3)
                        .clipShape(shape))
                    .overlay { if ring { shape.stroke(Pop.cream, lineWidth: 4).padding(-4) } }
            }
            .offset(y: down ? depth : 0)
            .background {
                shape.fill(edge).offset(y: depth)
                    .shadow(color: Color(hex: 0x3C3214).opacity(down ? 0.15 : 0.3), radius: down ? 3 : 8, y: depth + (down ? 1 : 5))
            }
            .padding(.bottom, depth)
            .contentShape(.rect)
            .animation(reduceMotion ? nil : .spring(response: 0.18, dampingFraction: 0.6), value: down)
            .onChange(of: down) { _, now in if now { onPress() } }
    }
}

/// A cartridge pack's face: the film's name in two lines, a small line under it, and the striped label band along its foot.
private struct PackFace: View {
    let stock: FilmStock
    let line: String
    let size: CGFloat

    var body: some View {
        let words = stock.name.uppercased().split(separator: " ", maxSplits: 1).map(String.init)
        VStack(alignment: .leading, spacing: 2) {
            ForEach(words, id: \.self) { Text($0) }
                .font(.system(size: size + 2, weight: .black, design: .rounded))
            Text(line).font(.system(size: size - 3, weight: .heavy, design: .rounded)).opacity(0.75)
            Spacer(minLength: 0)
        }
        .lineLimit(1).minimumScaleFactor(0.6)
        .foregroundStyle(Pop.pack(stock.family).ink)
        .padding(.horizontal, 10).padding(.top, 10)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .overlay(alignment: .bottom) {
            Canvas { context, s in
                let colours: [Color] = [Pop.yellow, Pop.teal, Pop.cream]
                var x: CGFloat = -s.height, i = 0
                while x < s.width {
                    var p = Path()
                    p.addLines([CGPoint(x: x, y: s.height), CGPoint(x: x + s.height * 0.5, y: 0), CGPoint(x: x + s.height * 0.5 + 10, y: 0),
                                CGPoint(x: x + 10, y: s.height)])
                    context.fill(p, with: .color(colours[i % 3]))
                    x += 10; i += 1
                }
            }
            .frame(height: 14)
            .clipShape(UnevenRoundedRectangle(bottomLeadingRadius: 14, bottomTrailingRadius: 14))
            .accessibilityHidden(true)
        }
        .dynamicTypeSize(...DynamicTypeSize.large)
    }
}

/// One thumbwheel: a ribbed drum that rolls under a vertical drag (up for more), a small window with the value, and its name.
/// A tap on its upper or lower half steps once; VoiceOver adjusts it.
private struct Thumbwheel: View {
    let title: String, value: String
    let spoken: String, spokenValue: String
    let hot: Bool
    let pitch: CGFloat                     // points of drag a step
    let step: (Int) -> Void
    @GestureState private var moved = 0    // steps already taken in the drag under the finger

    var body: some View {
        GeometryReader { geo in
            HStack(spacing: 10) {
                drum.frame(width: 44)
                VStack(alignment: .leading, spacing: 6) {
                    Text(value)
                        .font(.system(size: 17, weight: .bold, design: .monospaced)).monospacedDigit()
                        .lineLimit(1).minimumScaleFactor(0.5)
                        .foregroundStyle(Color(hex: 0x20261A))
                        .frame(maxWidth: .infinity, minHeight: 36)
                        .background(Color(hex: 0xDFE6C8), in: .rect(cornerRadius: 10))
                    Text(title).font(.system(size: 10, weight: .heavy, design: .rounded)).tracking(1.4)
                        .foregroundStyle(Color(hex: 0xB9AD90)).lineLimit(1).minimumScaleFactor(0.6)
                }
            }
            .dynamicTypeSize(...DynamicTypeSize.large)
            .contentShape(.rect)
            .onTapGesture { at in step(at.y < geo.size.height / 2 ? 1 : -1) }
            .gesture(DragGesture(minimumDistance: 6)
                .updating($moved) { g, applied, _ in
                    let now = Int(-g.translation.height / pitch)
                    if now != applied { step(now - applied); applied = now }
                })
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(spoken)
        .accessibilityValue(spokenValue)
        .accessibilityHint("Swipe up or down to change it.")
        .accessibilityAdjustableAction { direction in
            switch direction { case .increment: step(1); case .decrement: step(-1); @unknown default: break }
        }
        .accessibilityShowsLargeContentViewer { Text(title + " " + value) }
    }

    /// The drum's ribs, rolling a rib for each step taken, shaded dark at its top and foot as if curving away.
    private var drum: some View {
        Canvas { context, s in
            let rib: CGFloat = 9, shift = CGFloat(moved).truncatingRemainder(dividingBy: 2) * rib / 2
            var y = shift - rib
            while y < s.height {
                context.fill(Path(CGRect(x: 0, y: y, width: s.width, height: 5)), with: .color(hot ? Color(hex: 0xFFB48F) : Color(hex: 0xF4EAD4)))
                context.fill(Path(CGRect(x: 0, y: y + 5, width: s.width, height: 4)), with: .color(hot ? Color(hex: 0xE04E12) : Color(hex: 0xB9AD90)))
                y += rib
            }
        }
        .overlay(LinearGradient(stops: [.init(color: .black.opacity(0.6), location: 0), .init(color: .clear, location: 0.3),
                                        .init(color: .clear, location: 0.7), .init(color: .black.opacity(0.6), location: 1)],
                                startPoint: .top, endPoint: .bottom))
        .clipShape(.rect(cornerRadius: 12))
        .overlay(RoundedRectangle(cornerRadius: 12).stroke(Color(hex: 0x0D0B09), lineWidth: 3))
    }
}

/// The shutter: an orange dome in a cream well. Pressed it rests the lens (locking exposure and focus); lifted inside, it fires.
/// Its own view, so the refusal it reads (it changes with every exposure reading) redraws only the shutter.
private struct PopShutter: View {
    let controls: ControlsModel
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let c = controls, down = c.isLocked
        return ZStack {
            Circle().fill(Color(hex: 0xE2D3B2))
                .overlay(Circle().stroke(Color(hex: 0x785F28).opacity(0.4), lineWidth: 4).blur(radius: 3).clipShape(.circle))
            Circle().fill(Color(hex: 0xA8380A)).padding(10).offset(y: 4)
            Circle()
                .fill(RadialGradient(colors: [Color(hex: 0xFFC2A0), Color(hex: 0xFF6A2B), Color(hex: 0xE04E12)],
                                     center: UnitPoint(x: 0.36, y: 0.26), startRadius: 0, endRadius: 52))
                .overlay(Circle().inset(by: 1).stroke(LinearGradient(colors: [.white.opacity(0.5), .clear], startPoint: .top, endPoint: .center),
                                                      lineWidth: 2))
                .padding(10).offset(y: down ? 4 : -2)
        }
        .animation(reduceMotion ? nil : .spring(response: 0.2, dampingFraction: 0.6), value: down)
        .contentShape(.circle)
        .designShutter(c)
        .accessibilityElement(children: .ignore)
        .accessibilityAddTraits(.isButton)
        .accessibilityLabel("Shutter")
        .accessibilityValue(c.lensIsRefusing ?? (down ? "Exposure and focus locked." : ""))
        .accessibilityHint("Press to take the picture.")
        .accessibilityAction {
            if let why = c.lensIsRefusing { c.announce(why) }   // said first, as Loaded's shutter does
            c.lensRested(); c.lensLifted(fired: true)
        }
    }
}

/// Pop's word over the picture, in Classic's words: why the shutter refuses, a notice, a toast, the lock while the shutter rests,
/// or the value while a wheel turns. A cream sticker in ink; a refusal carries a red dot.
private struct PopSticker: View {
    let controls: ControlsModel
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let c = controls
        let said: (text: String, refused: Bool)? = if let why = c.lensIsRefusing ?? c.refusal { (why, true) }
            else if let notice = c.notice { (notice, false) }
            else if let toast = c.toast { (toast, false) }
            else if c.isLocked { ("AE · AF LOCK", false) }
            else if c.isTurning { (ScreenText.chip(c.keys[c.dial.lit.rawValue]), false) }
            else { nil }
        ZStack(alignment: .top) {
            if let said {
                HStack(spacing: 8) {
                    if said.refused { Circle().fill(Color(hex: 0xE5484D)).frame(width: 9, height: 9) }
                    Text(said.text).font(.system(size: 14, weight: .heavy, design: .rounded))
                        .lineLimit(2).minimumScaleFactor(0.7).multilineTextAlignment(.leading)
                }
                .foregroundStyle(Pop.ink)
                .padding(.horizontal, 14).padding(.vertical, 8)
                .background(Pop.cream, in: .rect(cornerRadius: 14))
                .shadow(color: .black.opacity(0.35), radius: 0, y: 4)
                .transition(reduceMotion ? .opacity : .scale(scale: 0.8).combined(with: .opacity))
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
        .animation(reduceMotion ? nil : .spring(response: 0.25, dampingFraction: 0.7), value: said?.text)
        .allowsHitTesting(false)
        .accessibilityHidden(true)   // each is announced where it is raised, or read by the shutter
    }
}
