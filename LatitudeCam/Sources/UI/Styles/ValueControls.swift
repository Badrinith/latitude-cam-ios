import SwiftUI

// Shapes and proportions follow design/controls-10.html ("knob", "linear", "rings"); light comes from the upper left.

/// A lens ring's look: stop pitch in degrees, label radius and size as fractions of the ring, fill and ink.
struct DialRing {
    let step: Double
    let radius: CGFloat
    let font: CGFloat
    let fill: Color
    let ink: Color
}

/// One value control drawn as its style asks. Knobs, fixed dials and wheels step the model; drums, slides and tabs set it.
struct ValueControlView: View {
    let kind: ValueControl
    let stops: [String]
    let index: Int
    let allowed: [Int]
    let name: String
    let materials: StyleMaterials
    let onStep: (Int) -> Void
    let onSet: (Int) -> Void
    var ring: DialRing? = nil
    var color: (face: Color, edge: Color)? = nil   // Signal's colour-coded encoders

    @State private var drag: Double?   // the finger's position in drawn stops, rubber-banded
    @State private var grab: Grab?
    @State private var coast: Task<Void, Never>?
    @GestureState private var touching = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private struct Grab {
        let start: CGPoint
        let base: Double
        var reported: Int   // a stop index, so a change to `allowed` mid-drag can't strand it
        var bumped = false
        var angle = 0.0
        var turned = 0.0
        var velocity = 0.0
    }

    private var stepping: Bool { kind == .knob || kind == .fixedDial || kind == .wheel }
    private var inertial: Bool { kind == .drum || kind == .wheel }
    /// Indices into `stops`, in drawn order; knobs, wheels and drums leave out the refused ones.
    private var shown: [Int] { kind == .knob || kind == .wheel || kind == .drum ? allowed.sorted() : Array(stops.indices) }
    /// Positions in `shown` the model will land on.
    private var live: [Int] { shown.indices.filter { allowed.contains(shown[$0]) } }
    private var current: Double {
        Double(shown.firstIndex(of: index) ?? ControlPhysics.nearest(Double(index), in: shown).flatMap { shown.firstIndex(of: $0) } ?? 0)
    }
    private var position: Double { drag ?? current }
    private var label: String { stops.indices.contains(index) ? stops[index] : "" }
    private var settle: Animation {
        if reduceMotion { return .easeOut(duration: 0.15) }
        return inertial ? .spring(response: 0.57, dampingFraction: 0.91) : .spring(response: 0.2, dampingFraction: 0.8)
    }

    var body: some View {
        GeometryReader { g in
            control(g.size).frame(width: g.size.width, height: g.size.height)
        }
        .animation(grab == nil ? settle : nil, value: position)
        .onChange(of: touching) {
            // A cancelled drag never reaches onEnded; deferred so a real end's onEnded always runs first.
            if !touching { DispatchQueue.main.async { finish(cancelled: true) } }
        }
        .onDisappear { coast?.cancel() }   // a coast must not keep turning the model after the control is gone
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(name.capitalized)
        .accessibilityValue(label)
        .accessibilityAdjustableAction { adjust($0 == .increment ? 1 : -1) }
    }

    @ViewBuilder private func control(_ size: CGSize) -> some View {
        switch kind {
        case .knob, .fixedDial: dial(size)
        case .wheel: wheel(size)
        case .drum: drum(size)
        case .slide, .tab: slide(size)
        }
    }

    // MARK: Gesture → model

    private func begin(_ start: CGPoint, base: Double, angle: Double = 0) -> Bool {
        guard let n = ControlPhysics.nearest(current, in: live) else { return false }
        coast?.cancel()
        grab = Grab(start: start, base: base, reported: shown[n], angle: angle)
        return true
    }

    private func follow(_ raw: Double) {
        guard var g = grab, let lo = live.first, let hi = live.last else { return }
        drag = ControlPhysics.rubberBand(raw, lower: Double(lo), upper: Double(hi))
        let past = raw < Double(lo) - 0.5 ? -1 : raw > Double(hi) + 0.5 ? 1 : 0
        if past != 0, !g.bumped, stepping { onStep(past) }   // the model answers with its end-stop haptic
        g.bumped = past != 0
        if let n = ControlPhysics.nearest(raw, in: live), shown[n] != g.reported {
            send(from: g.reported, to: shown[n])
            g.reported = shown[n]
        }
        grab = g
    }

    /// From one stop index to another.
    private func send(from a: Int, to b: Int) {
        guard stepping else { return onSet(b) }
        let steps = ControlPhysics.steps(from: a, to: b, allowed: allowed)
        for _ in 0..<abs(steps) { onStep(steps.signum()) }
    }

    /// Drums and wheels coast on, one stop at a time so the model ticks for each value passed.
    private func finish(cancelled: Bool) {
        guard let g = grab else { return }
        grab = nil
        guard !cancelled, inertial, !reduceMotion, let pos = drag,
              let n = ControlPhysics.nearest(ControlPhysics.landing(position: pos, velocity: g.velocity), in: live) else {
            drag = nil
            return
        }
        let target = shown[n]
        let passed = allowed.sorted().filter { min(g.reported, target) <= $0 && $0 <= max(g.reported, target) && $0 != g.reported }
        let path = target < g.reported ? passed.reversed() : passed
        coast = Task { @MainActor in
            var last = g.reported
            for (k, stop) in path.enumerated() {
                if Task.isCancelled { return }
                send(from: last, to: stop)
                last = stop
                if let p = shown.firstIndex(of: stop) { drag = Double(p) }
                try? await Task.sleep(for: .milliseconds(20 + 160 * (k + 1) / path.count))   // slowing, like the settle spring
            }
            if !Task.isCancelled { drag = nil }
        }
    }

    private func adjust(_ step: Int) {
        if stepping { return onStep(step) }
        let sorted = allowed.sorted()
        if let i = step > 0 ? sorted.first(where: { $0 > index }) : sorted.last(where: { $0 < index }) { onSet(i) }
    }

    private func rotaryDrag(d: CGFloat, step: Double, sign: Double) -> some Gesture {
        DragGesture(minimumDistance: 0)
            .updating($touching) { _, s, _ in s = true }
            .onChanged { g in
                let a = atan2(g.location.y - d / 2, g.location.x - d / 2) * 180 / .pi
                if grab?.start != g.startLocation, !begin(g.startLocation, base: current, angle: a) { return }
                grab!.turned += KnobMath.angleDelta(from: grab!.angle, to: a)
                grab!.angle = a
                follow(grab!.base + sign * grab!.turned / step)
            }
            .onEnded { _ in finish(cancelled: false) }
    }

    private func linearDrag(unit: CGFloat, vertical: Bool, jump: @escaping (CGPoint) -> Double? = { _ in nil }) -> some Gesture {
        DragGesture(minimumDistance: 0)
            .updating($touching) { _, s, _ in s = true }
            .onChanged { g in
                if grab?.start != g.startLocation, !begin(g.startLocation, base: jump(g.startLocation) ?? current) { return }
                grab!.velocity = Double(vertical ? -g.velocity.height : g.velocity.width) / unit
                follow(grab!.base + Double(vertical ? -g.translation.height : g.translation.width) / unit)
            }
            .onEnded { _ in finish(cancelled: false) }
    }

    // MARK: Drawing

    private func dial(_ size: CGSize) -> some View {
        let fixed = kind == .fixedDial
        let d = min(size.width, size.height) * (ring == nil ? 0.9 : 1)
        let step = ring?.step ?? min(34, 290 / Double(max(1, shown.count - 1)))
        let mid = Double(shown.count - 1) / 2
        let marks = shown.indices.map { i in
            DialMark(text: stops[shown[i]], angle: fixed ? (Double(i) - mid) * step : Double(i) * step,
                     on: shown[i] == index, live: live.contains(i))
        }
        return DialFace(d: d, marks: marks, turn: fixed ? (position - mid) * step : -position * step,
                        fixed: fixed, name: name, m: materials, ring: ring, color: color)
            .contentShape(Circle())
            .gesture(rotaryDrag(d: d, step: step, sign: fixed ? 1 : -1))
    }

    private func wheel(_ size: CGSize) -> some View {
        let w = min(size.width * 0.92, size.height * 0.7), h = size.height * 0.94
        return HStack(spacing: 0) {
            Color(hex: 0x262626)
                .overlay(alignment: .top) {
                    VStack(spacing: 0) {
                        ForEach(0..<(Int(h / 18) + shown.count + 3), id: \.self) { _ in
                            VStack(spacing: 0) {
                                Color.clear.frame(height: 5)
                                materials.knurl.frame(height: 2)
                                Color.black.opacity(0.35).frame(height: 2)
                                Color.clear.frame(height: 9)
                            }
                        }
                    }
                    .offset(y: -18 - position * 18)   // the ridges travel with the finger
                }
                .overlay(LinearGradient(stops: [.init(color: .black.opacity(0.9), location: 0), .init(color: .clear, location: 0.32),
                                                .init(color: .white.opacity(0.1), location: 0.5), .init(color: .clear, location: 0.68),
                                                .init(color: .black.opacity(0.9), location: 1)], startPoint: .top, endPoint: .bottom))
                .overlay(Sheen())
                .clipShape(RoundedRectangle(cornerRadius: 7))
                .shadow(color: .black.opacity(0.6), radius: 4, x: 2, y: 6)
                .frame(width: w * 0.44)
            Spacer(minLength: 0)
            VStack(spacing: 4) {
                Text(label).font(.mono(min(17, w * 0.13), .semibold)).foregroundStyle(materials.ink)
                // A narrow window gets the short name rather than a word broken across lines.
                ViewThatFits {
                    Text(name.replacingOccurrences(of: " ", with: "\n"))
                    ForEach(Array(ControlPhysics.names(name).dropFirst().enumerated()), id: \.offset) { Text($0.element) }
                }
                .font(.mono(6.5, .semibold)).tracking(0.8).multilineTextAlignment(.center).foregroundStyle(materials.muted)
            }
            .padding(.horizontal, 2)
            .frame(width: w * 0.5, height: min(h * 0.36, w * 0.46))
            .background(Color(hex: 0x0B0B0B), in: RoundedRectangle(cornerRadius: 6))
            .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(.black.opacity(0.8), lineWidth: 2))
        }
        .frame(width: w, height: h)
        .contentShape(Rectangle())
        .gesture(linearDrag(unit: 18, vertical: true))
    }

    private func drum(_ size: CGSize) -> some View {
        let w = min(size.width * 0.84, size.height * 0.58), h = size.height * 0.92, ih = h * 0.24
        // Clear under the name at the top, so a rolling number never shows through it.
        let fade = LinearGradient(stops: [.init(color: .clear, location: 0), .init(color: .clear, location: 0.13), .init(color: .black, location: 0.38),
                                          .init(color: .black, location: 0.62), .init(color: .clear, location: 0.87), .init(color: .clear, location: 1)],
                                  startPoint: .top, endPoint: .bottom)
        return RoundedRectangle(cornerRadius: 12).fill(materials.cap)
            .overlay {
                Color.clear.overlay(alignment: .top) {
                    VStack(spacing: 0) {
                        ForEach(shown, id: \.self) { i in
                            Text(stops[i]).font(.mono(ih * 0.44, .semibold))
                                .foregroundStyle(i == index ? materials.accent : materials.knurl)
                                .frame(width: w, height: ih)
                        }
                    }
                    .offset(y: h / 2 - ih / 2 - position * ih)
                }
                .mask(fade)
            }
            .overlay {
                VStack(spacing: ih - 1) { Rectangle().frame(height: 1); Rectangle().frame(height: 1) }
                    .foregroundStyle(materials.accent).padding(.horizontal, 6)
            }
            .overlay(LinearGradient(stops: [.init(color: .white.opacity(0.06), location: 0), .init(color: .clear, location: 0.3),
                                            .init(color: .clear, location: 0.7), .init(color: .white.opacity(0.06), location: 1)],
                                    startPoint: .leading, endPoint: .trailing))
            .overlay(alignment: .top) {
                Text(name).font(.mono(7, .semibold)).tracking(1.4).lineLimit(1).minimumScaleFactor(0.6).foregroundStyle(materials.muted)
                    .padding(.top, 5).padding(.horizontal, 5)
            }
            .clipShape(RoundedRectangle(cornerRadius: 12))
            .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(.white.opacity(0.08), lineWidth: 1))
            .shadow(color: .black.opacity(0.6), radius: 5, x: 2, y: 7)
            .frame(width: w, height: h)
            .contentShape(Rectangle())
            .gesture(linearDrag(unit: ih, vertical: true))
    }

    private func slide(_ size: CGSize) -> some View {
        let vertical = size.width <= size.height
        let w = vertical ? min(size.width * 0.8, size.height * 0.52) : size.width * 0.94
        let h = vertical ? size.height * 0.92 : min(size.height * 0.84, size.width * 0.4)
        let span = Double(max(1, shown.count - 1))
        let travel = vertical ? 0.78 : 0.84   // a vertical thumb stops short of the name printed above its slot
        let along = { (p: Double) in CGFloat(0.08 + p / span * travel) * (vertical ? h : w) }   // from the bottom, or the left
        let thumb = along(min(max(position, -0.08), span + 0.08))
        let tab = kind == .tab   // Film Box: a red pull tab in an ink slot
        let pitch = (vertical ? h : w) * travel / span
        let font: CGFloat = vertical ? 9.5 : min(9, max(7, pitch * 0.42))
        // Stacked labels need only their line height; side by side they need their width.
        let printed = ControlPhysics.printedLabels(count: shown.count, on: shown.firstIndex(of: index), pitch: pitch,
                                                   widest: vertical ? font * 0.4 : Double(shown.map { stops[$0].count }.max() ?? 1) * font * 0.62,
                                                   font: font)
        return ZStack(alignment: .topLeading) {
            RoundedRectangle(cornerRadius: 9).fill(tab ? materials.ink : Color(hex: 0x0B0B0B))
                .overlay(RoundedRectangle(cornerRadius: 9).strokeBorder(.black.opacity(0.9), lineWidth: 1.5))
                .shadow(color: .white.opacity(0.25), radius: 0, y: 1)
                .frame(width: vertical ? w * 0.12 : w * 0.9, height: vertical ? h * 0.85 : h * 0.16)
                .position(x: vertical ? w * 0.28 : w / 2, y: vertical ? h * 0.525 : h * 0.32)
            ForEach(shown.indices, id: \.self) { i in
                let p = along(Double(i))
                Group {
                    Rectangle().fill(materials.muted)
                        .frame(width: vertical ? w * 0.1 : 1, height: vertical ? 1 : h * 0.28)
                        .position(x: vertical ? w * 0.49 : p, y: vertical ? h - p : h * 0.64)
                    Text(stops[shown[i]]).font(.mono(font, .semibold)).fixedSize()
                        .foregroundStyle(shown[i] == index ? materials.accent : materials.ink)
                        .opacity(printed[i] ? 1 : 0)
                        .frame(width: vertical ? w * 0.44 : nil, alignment: .leading)
                        .position(x: vertical ? w * 0.78 : p, y: vertical ? h - p : h * 0.78 + 7)
                }
                .opacity(live.contains(i) ? 1 : 0.3)
            }
            RoundedRectangle(cornerRadius: 5).fill(tab ? AnyShapeStyle(materials.accent) : materials.cap)
                .overlay {
                    Rectangle().fill(tab ? .white : materials.accent)
                        .frame(width: vertical ? nil : 2, height: vertical ? 2 : nil)
                        .padding(vertical ? .horizontal : .vertical, (vertical ? w * 0.4 : h * 0.44) * 0.15)
                }
                .overlay(RoundedRectangle(cornerRadius: 5).strokeBorder(
                    LinearGradient(colors: [.white.opacity(0.25), .clear], startPoint: .top, endPoint: .center), lineWidth: 1))
                .shadow(color: .black.opacity(0.6), radius: 3, x: 2, y: 6)
                .frame(width: vertical ? w * 0.4 : 20, height: vertical ? 20 : h * 0.44)
                .position(x: vertical ? w * 0.28 : thumb, y: vertical ? h - thumb : h * 0.32)
            Text(name).font(.mono(7, .semibold)).tracking(1.4).foregroundStyle(materials.muted)
                .offset(x: vertical ? 0 : w * 0.05, y: vertical ? -3 : -2)
        }
        .frame(width: w, height: h)
        .contentShape(Rectangle())
        .gesture(linearDrag(unit: pitch, vertical: vertical) { s in
            let f = Double(vertical ? (h - s.y) / h : s.x / w)
            let target = min(max(((f - 0.08) / travel * span).rounded(), 0), span)
            return abs(target - current) > 0.6 ? target : nil   // a tap off the thumb jumps there
        })
    }
}

/// Continuous focus: the distances are printed markings, and AF sits one detent past ∞.
struct FocusKnobView: View {
    @ObservedObject var model: WaistLevelModel
    let materials: StyleMaterials
    var ring: DialRing? = nil
    var color: (face: Color, edge: Color)? = nil

    @State private var grab: (start: CGPoint, angle: Double)?
    @State private var push = 0.0   // degrees the model refused, drawn rubber-banded
    @GestureState private var touching = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private static let travel = WaistLevelModel.focusTravel
    /// Degrees of the focus scale under the index: 0 near, 300 ∞, 320 AF.
    private var angle: Double {
        switch model.focus {
        case .auto: Self.travel + WaistLevelModel.afDetentDegrees
        case .manual(let v): v * Self.travel
        }
    }

    var body: some View {
        GeometryReader { g in
            let d = min(g.size.width, g.size.height) * (ring == nil ? 0.9 : 1)
            let marks = FocusStop.allCases.map { s in
                DialMark(text: s.label, angle: s.lensPosition.map { $0 * Self.travel } ?? Self.travel + WaistLevelModel.afDetentDegrees,
                         on: s == model.focusStop, live: true)
            }
            DialFace(d: d, marks: marks, turn: -(angle + ControlPhysics.rubberBand(push, lower: 0, upper: 0)),
                     fixed: false, name: "FOCUS", m: materials, ring: ring, color: color)
                .contentShape(Circle())
                .gesture(DragGesture(minimumDistance: 0)
                    .updating($touching) { _, s, _ in s = true }
                    .onChanged { v in
                        let a = atan2(v.location.y - d / 2, v.location.x - d / 2) * 180 / .pi
                        if let grab, grab.start == v.startLocation {
                            let before = model.focus
                            let delta = KnobMath.angleDelta(from: grab.angle, to: a)
                            model.turnFocus(byDegrees: -delta)   // clockwise turns the face toward near
                            push = model.focus == before ? push - delta : 0
                        }
                        grab = (v.startLocation, a)
                    }
                    .onEnded { _ in release() })
                .frame(width: g.size.width, height: g.size.height)
        }
        .animation(grab == nil ? (reduceMotion ? .easeOut(duration: 0.15) : .spring(response: 0.2, dampingFraction: 0.8)) : nil,
                   value: angle + push)
        .onChange(of: touching) { if !touching { release() } }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Focus")
        .accessibilityValue(model.focusStop.label)
        .accessibilityAdjustableAction { dir in
            let all = FocusStop.allCases, i = all.firstIndex(of: model.focusStop)! + (dir == .increment ? 1 : -1)
            if all.indices.contains(i) { model.setFocus(all[i]) }
        }
    }

    private func release() {
        grab = nil
        push = 0
    }
}

/// The taking lens: focus, aperture and shutter rings on one index, with the release in the centre.
struct LensRingsView<Release: View>: View {
    @ObservedObject var model: WaistLevelModel
    let shutterStops: [String]
    let apertureStops: [String]
    var apertureName = "APERTURE"
    let materials: StyleMaterials
    @ViewBuilder let release: Release

    var body: some View {
        GeometryReader { g in
            let r = LensRingGeometry.fit(g.size)
            let (d, rel, b) = (r.diameter, r.release, r.band)
            // Each ring's scale sits in the middle of its band, sized to the band.
            let ring = { (outer: CGFloat) in (radius: (outer / 2 - b * 0.45) / outer, font: b * 0.36 / outer) }
            let (f, a, s) = (ring(d), ring(rel + 4 * b), ring(rel + 2 * b))
            let labels = [s, a, f].enumerated().map { i, x in (at: x.radius * (rel + CGFloat(2 * i + 2) * b), half: x.font * (rel + CGFloat(2 * i + 2) * b) * 0.75) }
            ZStack {
                FocusKnobView(model: model, materials: materials,
                              ring: DialRing(step: 22, radius: f.radius, font: f.font, fill: Color(hex: 0x121212), ink: Color(hex: 0xF2C230)))
                    .frame(width: d, height: d)
                ValueControlView(kind: .knob, stops: apertureStops, index: model.apertureIndex, allowed: model.landableApertureIndices,
                                 name: apertureName, materials: materials,
                                 onStep: { model.turnAperture(by: $0) }, onSet: { model.setAperture(index: $0) },
                                 ring: DialRing(step: 30, radius: a.radius, font: a.font, fill: Color(hex: 0x1A1A1A), ink: Color(hex: 0xFF9A3C)))
                    .frame(width: rel + 4 * b, height: rel + 4 * b)
                ValueControlView(kind: .knob, stops: shutterStops, index: model.shutterIndex, allowed: model.landableShutterIndices,
                                 name: "SHUTTER", materials: materials,
                                 onStep: { model.turnShutter(by: $0) }, onSet: { model.setShutter(index: $0) },
                                 ring: DialRing(step: 28, radius: s.radius, font: s.font, fill: Color(hex: 0x0F0F0F), ink: Color(hex: 0xF3F3F3)))
                    .frame(width: rel + 2 * b, height: rel + 2 * b)
                // One index, broken where it crosses each ring's scale so the set values stay readable.
                let ends = [rel / 2] + labels.flatMap { [$0.at - $0.half, $0.at + $0.half] } + [d / 2 + 2]
                ForEach(0..<4, id: \.self) { i in
                    Capsule().fill(materials.accent).frame(width: 2, height: max(0, ends[2 * i + 1] - ends[2 * i]))
                        .shadow(color: materials.accent, radius: 2)
                        .offset(y: -(ends[2 * i] + ends[2 * i + 1]) / 2)
                }
                .allowsHitTesting(false)
                release.frame(width: rel, height: rel)
            }
            .frame(width: d, height: d)
            .position(r.centre)
        }
    }
}

/// Lens Rings' touch bands: three equal rings around the release, each at least 44 pt wide where the cell allows.
enum LensRingGeometry {
    /// The rings may hang up to `overhang` below the cell, where the panel clips them, rather than thin a band under 44 pt.
    static func fit(_ cell: CGSize, overhang: CGFloat = 48) -> (diameter: CGFloat, release: CGFloat, band: CGFloat, centre: CGPoint) {
        let need: CGFloat = 7 * 44
        let d = min(cell.width, max(min(cell.width, cell.height), min(need, cell.height + overhang)))
        let release = min(56, max(44, (d - 6 * 44).rounded(.down)))
        return (d, release, (d - release) / 6, CGPoint(x: cell.width / 2, y: d > cell.height ? d / 2 : cell.height / 2))
    }
}

// MARK: - Shared drawing

private struct DialMark {
    let text: String
    let angle: Double
    let on: Bool
    let live: Bool
}

/// Base, knurled face and engraving of every round control.
private struct DialFace: View {
    let d: CGFloat
    let marks: [DialMark]
    let turn: Double   // the face of a knob, the pointer of a fixed dial
    let fixed: Bool
    let name: String
    let m: StyleMaterials
    let ring: DialRing?
    let color: (face: Color, edge: Color)?

    /// Labels read on the coloured faces of Signal's encoders only in white.
    private var ink: Color { color == nil ? ring?.ink ?? m.engraving ?? m.ink : .white.opacity(0.78) }

    var body: some View {
        let f = fixed ? d * 0.52 : d
        let capInset = f * (fixed ? 0.08 : m.glow ? 0.15 : 0.11)
        ZStack {
            Circle().fill(m.glow ? Color.clear : color?.edge ?? Color(hex: 0x1B1B1B))
                .overlay(Circle().strokeBorder(.white.opacity(0.07), lineWidth: 1))
                .shadow(color: .black.opacity(m.glow ? 0 : 0.6), radius: 4.5, x: 2, y: 7)
            ZStack {
                Circle().fill(m.glow ? Color.clear : color?.face ?? m.knurl)
                if color == nil {
                    Knurl(teeth: m.teeth.count, duty: m.teeth.duty).fill(m.teeth.color)
                        .mask { if m.glow { Circle().strokeBorder(lineWidth: f * 0.075) } else { Circle() } }
                }
                if let ring {
                    Circle().fill(ring.fill).padding(f * 0.075)
                } else if m.glow {
                    Circle().fill(.black).overlay(Circle().strokeBorder(m.accent.opacity(0.35), lineWidth: 1)).padding(capInset)
                } else {
                    Circle().fill(color.map { AnyShapeStyle($0.face) } ?? m.cap)
                        .overlay(Circle().strokeBorder(LinearGradient(colors: [.white.opacity(0.12), .black.opacity(0.6)],
                                                                      startPoint: .top, endPoint: .bottom), lineWidth: 2))
                        .overlay { if let c = m.capRing { Circle().strokeBorder(c, lineWidth: max(1, f * 0.01)).padding(f * 0.135) } }
                        .padding(capInset)
                }
                if fixed {
                    Capsule().fill(m.accent).frame(width: f * 0.09, height: f * 0.38)
                        .shadow(color: m.accent, radius: 3)
                        .offset(y: -f * 0.25)
                } else {
                    engraving(radius: ring?.radius ?? 0.33)
                }
            }
            .frame(width: f, height: f)
            .rotationEffect(.degrees(turn))
            if fixed { engraving(radius: 0.39) }
            if ring == nil && !fixed {
                Triangle().fill(m.accent).frame(width: d * 0.072, height: d * 0.06)
                    .shadow(color: .black.opacity(0.6), radius: 1, y: 1)
                    .offset(y: -d * 0.53)
                // A small face gets a short name rather than one shrunk past reading.
                ViewThatFits(in: .horizontal) {
                    ForEach(Array(ControlPhysics.names(name).enumerated()), id: \.offset) { Text($0.element) }
                }
                .font(.mono(max(6, d * 0.056), .semibold)).tracking(min(1.2, d * 0.009)).lineLimit(1)
                .frame(maxWidth: d * (m.glow ? 0.3 : 0.5))   // inside Safelight's inner scale
                .foregroundStyle(color == nil ? m.muted : .white.opacity(0.92))
            }
            if !m.glow { Sheen().clipShape(Circle()) }
        }
        .frame(width: d, height: d)
        .shadow(color: m.glow ? Color(red: 1, green: 0.16, blue: 0.08).opacity(0.45) : .clear, radius: 2.5)
    }

    private func engraving(radius: CGFloat) -> some View {
        let font = d * (ring?.font ?? 0.074)
        let r = m.glow && ring == nil && !fixed ? 0.27 : radius   // Safelight's scale sits inside the lit ring
        let pitch = d * r * (zip(marks, marks.dropFirst()).map { abs($1.angle - $0.angle) }.min() ?? 360) * .pi / 180
        let printed = ControlPhysics.printedLabels(count: marks.count, on: marks.firstIndex(where: \.on), pitch: pitch,
                                                   widest: Double(marks.map(\.text.count).max() ?? 1) * font * 0.62, font: font)
        return ZStack {
            ForEach(marks.indices, id: \.self) { i in
                let mark = marks[i]
                Group {
                    if printed[i] {
                        Text(mark.text).font(.mono(font, .semibold)).fixedSize()
                            .foregroundStyle(mark.on ? (color != nil || ring != nil ? .white : m.accent) : ink)
                            .shadow(color: mark.on && (ring != nil || m.glow) ? (m.glow ? m.accent : .white.opacity(0.6)) : .clear, radius: 3)
                    } else {
                        Capsule().fill(ink).frame(width: max(1, font * 0.16), height: font * 0.55)
                    }
                }
                .opacity(mark.live ? 1 : 0.3)
                .offset(y: -d * r)
                .rotationEffect(.degrees(mark.angle))
            }
        }
    }
}

/// The fixed light: a highlight upper left, shade lower right.
private struct Sheen: View {
    var body: some View {
        GeometryReader { g in
            let r = max(g.size.width, g.size.height)
            ZStack {
                RadialGradient(colors: [.white.opacity(0.42), .clear], center: UnitPoint(x: 0.32, y: 0.22), startRadius: 0, endRadius: r * 0.45)
                RadialGradient(colors: [.black.opacity(0.38), .clear], center: UnitPoint(x: 0.68, y: 0.78), startRadius: 0, endRadius: r * 0.62)
            }
        }
        .blendMode(.softLight)
        .allowsHitTesting(false)
    }
}

private struct Knurl: Shape {
    let teeth: Int
    let duty: Double

    func path(in rect: CGRect) -> Path {
        let c = CGPoint(x: rect.midX, y: rect.midY), r = min(rect.width, rect.height) / 2
        var p = Path()
        for i in 0..<teeth {
            let a = Double(i) / Double(teeth) * 2 * .pi
            p.move(to: c)
            p.addArc(center: c, radius: r, startAngle: .radians(a), endAngle: .radians(a + 2 * .pi * duty / Double(teeth)), clockwise: false)
            p.closeSubpath()
        }
        return p
    }
}

#Preview("Value controls") {
    @Previewable @State var shutter = 4
    @Previewable @StateObject var model = WaistLevelModel()
    let stops = ShutterStop.ladder.map(\.label)
    let allowed = Array(0..<(stops.count - 2))   // the two fastest refused
    let homes: [(ValueControl, CameraStyleID)] = [(.knob, .thumbArc), (.fixedDial, .hood), (.wheel, .rollei),
                                                  (.drum, .drums), (.slide, .leverSlide), (.tab, .filmBox)]
    let step = { (s: Int) in
        if let i = s > 0 ? allowed.first(where: { $0 > shutter }) : allowed.last(where: { $0 < shutter }) { shutter = i }
    }
    ScrollView {
        LazyVGrid(columns: [GridItem(), GridItem()], spacing: 8) {
            ForEach(homes, id: \.0) { kind, style in
                let m = CameraStyle.named(style.rawValue).materials
                ValueControlView(kind: kind, stops: stops, index: shutter, allowed: allowed, name: "SHUTTER", materials: m,
                                 onStep: step, onSet: { shutter = $0 })
                    .frame(height: 190).background(m.body)
            }
            FocusKnobView(model: model, materials: CameraStyle.named("instrument").materials)
                .frame(height: 190).background(CameraStyle.named("instrument").materials.body)
            LensRingsView(model: model, shutterStops: stops,
                          apertureStops: ApertureWheel.simulatedStops.map { $0 < 10 ? String(format: "%.1f", $0) : String(format: "%.0f", $0) },
                          materials: CameraStyle.named("lensRings").materials) {
                Circle().fill(CameraStyle.named("lensRings").materials.release)
            }
            .frame(height: 190).background(CameraStyle.named("lensRings").materials.body)
        }
        .padding(8)
    }
    .background(.black)
}
