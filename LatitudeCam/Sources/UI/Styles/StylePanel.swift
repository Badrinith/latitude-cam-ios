import SwiftUI

/// One camera style drawn into the control panel: every control in its area of the style's frames.
struct StylePanel: View {
    let style: CameraStyle
    @ObservedObject var model: WaistLevelModel
    let readout: ExposureReadout
    let size: CGSize
    let interactive: Bool
    let capture: () -> Bool
    var onSettings: (() -> Void)? = nil   // previews have no gear

    var body: some View {
        if size.width < 44 || size.height < 44 {   // a transient panel mid-unfold has no room for controls
            EmptyView()
        } else {
        let (frames, gear) = Self.cachedLayout(style: style, size: size)
        ZStack(alignment: .topLeading) {
            ForEach(PanelArea.allCases.filter { frames[$0] != nil }, id: \.self) { area in
                let f = frames[area]!
                control(area).frame(width: f.width, height: f.height).offset(x: f.minX, y: f.minY)
            }
            if let onSettings {
                Button(action: onSettings) {
                    Image(systemName: "gearshape").font(.system(size: 17)).foregroundStyle(style.materials.muted)
                        .frame(width: gear.width, height: gear.height).contentShape(Rectangle())
                }
                .offset(x: gear.minX, y: gear.minY)
                .accessibilityLabel("Settings")
            }
        }
        .frame(width: size.width, height: size.height, alignment: .topLeading)
        .background(style.materials.body)
        .overlay(alignment: .top) {
            if style.id == .rollei {   // the chrome strip where the body's top plate meets the leatherette
                VStack(spacing: 0) { Color(hex: 0x9CA1A6).frame(height: 2); Color(hex: 0x2A2A2A).frame(height: 2) }
                    .allowsHitTesting(false)
            }
        }
        .clipped()   // nothing draws past the panel, though the lens rings may hang over its bottom edge
        .allowsHitTesting(interactive)
        }
    }

    @ViewBuilder private func control(_ area: PanelArea) -> some View {
        let m = style.materials
        switch area {
        case .meter: MeterView(kind: style.meter, readout: readout, frozen: model.halfPressed, materials: m)
        case .roll: FrameCounterView(roll: model.roll, cocked: model.roll.cocked, stamp: style.id == .filmBox, materials: m)
        case .focus:
            if style.focus == .knob {
                FocusKnobView(model: model, materials: m, color: m.focusColor)
            } else {
                let all = FocusStop.allCases
                ValueControlView(kind: style.focus, stops: all.map(\.label), index: all.firstIndex(of: model.focusStop)!,
                                 allowed: Array(all.indices), name: "FOCUS", materials: m,
                                 onStep: { step in
                                     let i = all.firstIndex(of: model.focusStop)! + step
                                     if all.indices.contains(i) { model.setFocus(all[i]) }
                                 },
                                 onSet: { model.setFocus(all[$0]) }, color: m.focusColor)
            }
        case .shut:
            ValueControlView(kind: style.shutter, stops: Self.shutterStops, index: model.shutterIndex,
                             allowed: model.landableShutterIndices, name: "SHUTTER", materials: m,
                             onStep: { model.turnShutter(by: $0) }, onSet: { model.setShutter(index: $0) }, color: m.shutterColor)
        case .ap:
            ValueControlView(kind: style.aperture, stops: Self.apertureStops(model.wheel), index: model.apertureIndex,
                             allowed: model.landableApertureIndices, name: Self.apertureName(model.wheel), materials: m,
                             onStep: { model.turnAperture(by: $0) }, onSet: { model.setAperture(index: $0) }, color: m.apertureColor)
        case .wind: WindControlView(kind: style.wind, model: model, materials: m)
        case .rel: release
        case .rew: RewindKnobView(model: model, materials: m)
        case .loupe: LoupeButtonView(model: model, materials: m)
        case .rings:
            LensRingsView(model: model, shutterStops: Self.shutterStops, apertureStops: Self.apertureStops(model.wheel),
                          apertureName: Self.apertureName(model.wheel), materials: m) { release }
        }
    }

    private var release: some View {
        ReleaseView(model: model, capture: capture,
                    label: style.id == .signal ? "SHOOT" : style.id == .filmBox ? "PRESS" : nil,
                    materials: style.materials, bar: style.id == .signal, dot: style.id == .rollei ? Color(hex: 0xC3341A) : nil)
    }

    /// Short dial engravings, as on a real shutter dial: A, 1, 2 … 1000.
    static let shutterStops = ShutterStop.ladder.map { stop in
        if case .speed(let d) = stop { return "\(d)" }
        return "A"
    }

    static func apertureStops(_ wheel: ApertureWheel) -> [String] {
        switch wheel {
        case .real(let stops): stops.map { String(format: "%.1f", $0) }
        case .simulated(let stops): stops.map { String(format: $0 < 10 ? "%.1f" : "%.0f", $0) }
        }
    }

    /// The simulated wheel is the depth-matte blur, not an iris, so it says so.
    static func apertureName(_ wheel: ApertureWheel) -> String {
        if case .simulated = wheel { return "APERTURE SIM" }
        return "APERTURE"
    }

    // The body runs on every model publish (crank and focus ticks); the layout only depends on style and size.
    private static var layouts: [String: (frames: [PanelArea: CGRect], gear: CGRect)] = [:]
    private static func cachedLayout(style: CameraStyle, size: CGSize) -> (frames: [PanelArea: CGRect], gear: CGRect) {
        let key = "\(style.id) \(size.width)x\(size.height)"
        if let hit = layouts[key] { return hit }
        let l = layout(style: style, size: size)
        layouts[key] = l
        return l
    }

    /// The style's frames plus a 44 pt spot for the settings gear, clear of every control: the trailing-most free spot
    /// on the top edge, else a free corner, else room trimmed off the meter or counter.
    static func layout(style: CameraStyle, size: CGSize) -> (frames: [PanelArea: CGRect], gear: CGRect) {
        var frames = style.frames(in: size)
        let s: CGFloat = 44
        guard size.width >= s, size.height >= s else { return (frames, CGRect(x: max(0, size.width - s), y: 0, width: s, height: s)) }
        let spot = { (x: CGFloat, y: CGFloat) in CGRect(x: x, y: y, width: s, height: s) }
        let hits = { (r: CGRect) in frames.filter { overlaps($0.key, $0.value, r) }.map(\.key) }
        let spots = stride(from: size.width - s, through: 0, by: -4).map { spot($0, 0) } + [spot(0, size.height - s), spot(0, 0)]
        if let free = spots.first(where: { hits($0).isEmpty }) { return (frames, free) }
        // Grid styles fill every corner; the meter and counter are read-only, so they give up the room,
        // from the panel's edge or else from their own top-trailing corner.
        let inside = [PanelArea.meter, .roll].compactMap { frames[$0] }.filter { $0.width >= s && $0.height >= s }.map { spot($0.maxX - s, $0.minY) }
        guard let gear = (spots + inside).first(where: { Set(hits($0)).isSubset(of: [.meter, .roll]) }) else {
            return (frames, spot(max(0, size.width - s), 0))   // no free spot: the top-trailing corner
        }
        for area in hits(gear) {
            let f = frames[area]!
            let across = gear.midX > f.midX ? CGRect(x: f.minX, y: f.minY, width: gear.minX - f.minX, height: f.height)
                                            : CGRect(x: gear.maxX, y: f.minY, width: f.maxX - gear.maxX, height: f.height)
            let along = gear.midY > f.midY ? CGRect(x: f.minX, y: f.minY, width: f.width, height: gear.minY - f.minY)
                                           : CGRect(x: f.minX, y: gear.maxY, width: f.width, height: f.maxY - gear.maxY)
            frames[area] = across.width * across.height >= along.width * along.height ? across : along
        }
        return (frames, gear)
    }

    /// Whether `r` touches a control; the lens rings are round, so their cell's corners are free.
    static func overlaps(_ area: PanelArea, _ frame: CGRect, _ r: CGRect) -> Bool {
        guard area == .rings else { return frame.intersects(r) }
        let g = LensRingGeometry.fit(frame.size)
        let c = CGPoint(x: frame.minX + g.centre.x, y: frame.minY + g.centre.y)
        let near = CGPoint(x: min(max(c.x, r.minX), r.maxX), y: min(max(c.y, r.minY), r.maxY))
        return hypot(near.x - c.x, near.y - c.y) < g.diameter / 2
    }
}
